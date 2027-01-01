###################################################################################
#  TVerRec : TVerダウンローダ
#
#		日本のIPアドレスの一覧(resources/geoip/jp.csv)を作り直すスクリプト(GitHub Actions用)
#
###################################################################################
<#
	.SYNOPSIS
		日本のIPアドレスの一覧を、最新の割り当てから作り直します。

	.DESCRIPTION
		1. APNICの最新の割り当てから、日本のIPv4アドレスの範囲を取り出す(/20 より小さい割り当ては除く)
		2. 範囲を最大 /18 に区切り、ip-api.comで国を調べて、海外と判定された区切りを外す
		3. 隣り合う範囲をつなげて、一覧を書き出す
		一覧が急に大きく減るときや、データを正しく取得できないときは、一覧を変えずに失敗します。

	.PARAMETER ListPath
		一覧のファイル

	.PARAMETER SummaryPath
		変更の内容(Markdown)を書き出すファイル。省略すると書き出しません。

	.NOTES
		ip-api.comの無料版は、非商用で、まとめての問い合わせが1分15回・1回100件まで。HTTPSは使えない。
		https://ip-api.com/docs/api:batch
#>
[CmdletBinding()]
param (
	[string]$ListPath = (Join-Path $PSScriptRoot '../../resources/geoip/jp.csv'),
	[string]$SummaryPath = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:apnicUri = 'https://ftp.apnic.net/stats/apnic/delegated-apnic-latest'
$script:ipApiUri = 'http://ip-api.com/batch?fields=status,countryCode,query' # DevSkim: ignore DS137138
$script:minRecordSize = 4096	# 一覧に入れる割り当ての最小の大きさ(/20。これまでの一覧と同じ)
$script:blockSize = 16384	# 国を調べるときの区切りの大きさ(/18)
$script:batchSize = 100	# 1回にまとめて調べる件数
$script:maxDecreaseRatio = 0.05	# 一覧のアドレス数が、これより大きい割合で減ったら失敗にする
$script:maxUnknownRatio = 0.05	# 国がわからない区切りが、これより多かったら失敗にする

#----------------------------------------------------------------------
# IPアドレスと数値の変換
#----------------------------------------------------------------------
function ConvertTo-IPNumber {
	[OutputType([Int64])]
	param ([Parameter(Mandatory)][string]$Address)
	$bytes = [System.Net.IPAddress]::Parse($Address).GetAddressBytes()
	return ([Int64]$bytes[0] -shl 24) + ([Int64]$bytes[1] -shl 16) + ([Int64]$bytes[2] -shl 8) + [Int64]$bytes[3]
}

function ConvertFrom-IPNumber {
	[OutputType([string])]
	param ([Parameter(Mandatory)][Int64]$Number)
	return '{0}.{1}.{2}.{3}' -f (($Number -shr 24) -band 255), (($Number -shr 16) -band 255), (($Number -shr 8) -band 255), ($Number -band 255)
}

#----------------------------------------------------------------------
# APNICの割り当てから、日本のIPv4アドレスの範囲を取り出す
#----------------------------------------------------------------------
function ConvertFrom-ApnicDelegation {
	[OutputType([PSCustomObject[]])]
	param ([Parameter(Mandatory)][AllowEmptyString()][string[]]$Line)
	$expected = -1
	$count = 0
	$ranges = foreach ($text in $Line) {
		$fields = $text.Split('|')
		if (($fields.Count -lt 6) -or ($fields[2] -cne 'ipv4')) { continue }
		if ($fields[5] -ceq 'summary') { $expected = [int]$fields[4] ; continue }
		$count++
		if (($fields[1] -cne 'JP') -or ([Int64]$fields[4] -lt $script:minRecordSize)) { continue }
		$start = ConvertTo-IPNumber $fields[3]
		[PSCustomObject]@{ Start = $start ; End = $start + [Int64]$fields[4] - 1 }
	}
	# * 途中で切れたファイルを使わないように、件数を、ファイルに書かれた合計と比べる
	if ($count -ne $expected) { throw ('APNICのデータの件数が合いません(合計の行: {0}件、実際: {1}件)' -f $expected, $count) }
	return @($ranges)
}

#----------------------------------------------------------------------
# 重なる範囲と隣り合う範囲をつなげて、小さい順に並べる
#----------------------------------------------------------------------
function Merge-IPRange {
	[OutputType([PSCustomObject[]])]
	param ([Parameter(Mandatory)][AllowEmptyCollection()][PSCustomObject[]]$Range)
	$merged = [System.Collections.Generic.List[PSCustomObject]]::new()
	foreach ($item in ($Range | Sort-Object -Property Start)) {
		if (($merged.Count -gt 0) -and ($item.Start -le ($merged[-1].End + 1))) { $merged[-1].End = [Math]::Max($merged[-1].End, $item.End) }
		else { $merged.Add([PSCustomObject]@{ Start = $item.Start ; End = $item.End }) }
	}
	return $merged.ToArray()
}

#----------------------------------------------------------------------
# 範囲を、/18 の境目で区切る
#----------------------------------------------------------------------
function Split-IPRange {
	[OutputType([PSCustomObject[]])]
	param ([Parameter(Mandatory)][PSCustomObject[]]$Range)
	return @(foreach ($item in $Range) {
			$start = $item.Start
			while ($start -le $item.End) {
				$end = [Math]::Min($item.End, $start - ($start % $script:blockSize) + $script:blockSize - 1)
				[PSCustomObject]@{ Start = $start ; End = $end }
				$start = $end + 1
			}
		})
}

#----------------------------------------------------------------------
# IPアドレスの国を、ip-api.comでまとめて調べる(わからなかったものは、空の文字列にする)
#----------------------------------------------------------------------
function Get-IPCountry {
	[OutputType([Hashtable])]
	param ([Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Address)
	$countries = @{}
	$targets = @($Address | Select-Object -Unique)
	for ($i = 0 ; $i -lt $targets.Count ; $i += $script:batchSize) {
		$batch = @($targets[$i..([Math]::Min($i + $script:batchSize, $targets.Count) - 1)])
		for ($attempt = 1 ; ; $attempt++) {
			try {
				$response = Invoke-WebRequest -Uri $script:ipApiUri -Method Post -Body (ConvertTo-Json -InputObject $batch -Compress) -ContentType 'application/json' -TimeoutSec 30
				break
			} catch {
				# * 回数の制限は1分で元に戻るので、1分あまり待ってからやり直す
				if ($attempt -ge 4) { throw ('ip-api.comで国を調べられません: {0}' -f $_.Exception.Message) }
				Write-Host ('ip-api.comの応答がないため、待ってからやり直します: {0}' -f $_.Exception.Message)
				Start-Sleep -Seconds 65
			}
		}
		foreach ($result in @(ConvertFrom-Json -InputObject $response.Content)) {
			$countries[$result.query] = if ($result.status -ceq 'success') { [string]$result.countryCode } else { '' }
		}
		# * 残りの回数が0になったら、応答に書かれた秒数だけ待つ
		if ([int]@($response.Headers['X-Rl'])[0] -le 0) { Start-Sleep -Seconds ([int]@($response.Headers['X-Ttl'])[0] + 1) }
	}
	return $countries
}

#----------------------------------------------------------------------
# 区切りごとに国を調べて、残す区切りと、外す区切りに分ける
#	毎回同じ結果になりやすいように、調べる場所は、区切りの中の決まった位置にする
#	1か所目が日本以外のときは、別の2か所も調べて、どちらも日本以外のときだけ外す
#----------------------------------------------------------------------
function Split-ForeignBlock {
	[OutputType([PSCustomObject])]
	param ([Parameter(Mandatory)][PSCustomObject[]]$Block)
	$probe = { param($item, $quarter) ConvertFrom-IPNumber ($item.Start + [Math]::Floor(($item.End - $item.Start + 1) * $quarter / 4)) }
	$isForeign = { param($country) $country -and ($country -cne 'JP') }

	$first = Get-IPCountry -Address @($Block.ForEach({ & $probe $_ 2 }))
	$unknown = @($Block.Where({ !$first[(& $probe $_ 2)] })).Count
	if ($unknown -gt ($Block.Count * $script:maxUnknownRatio)) { throw ('国がわからない区切りが多すぎます({0}個のうち{1}個)' -f $Block.Count, $unknown) }

	$suspects = @($Block.Where({ & $isForeign $first[(& $probe $_ 2)] }))
	$second = Get-IPCountry -Address @($suspects.ForEach({ & $probe $_ 1 ; & $probe $_ 3 }))
	$foreign = @($suspects.Where({ (& $isForeign $second[(& $probe $_ 1)]) -and (& $isForeign $second[(& $probe $_ 3)]) }))
	$foreignStarts = [System.Collections.Generic.HashSet[Int64]]::new([Int64[]]@($foreign.ForEach({ $_.Start })))
	return [PSCustomObject]@{
		Japan   = @($Block.Where({ !$foreignStarts.Contains($_.Start) }))
		Foreign = $foreign
	}
}

#----------------------------------------------------------------------
# 一覧の読み書きと、アドレスの数
#----------------------------------------------------------------------
function Read-IPList {
	[OutputType([PSCustomObject[]])]
	param ([Parameter(Mandatory)][string]$Path)
	return @((Import-Csv -LiteralPath $Path).ForEach({ [PSCustomObject]@{ Start = ConvertTo-IPNumber $_.start ; End = ConvertTo-IPNumber $_.end } }))
}

function Write-IPList {
	param ([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][PSCustomObject[]]$Range)
	$lines = @('start,end') + @($Range.ForEach({ '{0},{1}' -f (ConvertFrom-IPNumber $_.Start), (ConvertFrom-IPNumber $_.End) }))
	[System.IO.File]::WriteAllText($Path, (($lines -join "`n") + "`n"), [System.Text.UTF8Encoding]::new($false))
}

function Measure-IPRange {
	[OutputType([Int64])]
	param ([Parameter(Mandatory)][AllowEmptyCollection()][PSCustomObject[]]$Range)
	$total = [Int64]0
	foreach ($item in $Range) { $total += $item.End - $item.Start + 1 }
	return $total
}

#----------------------------------------------------------------------
# 一覧を作り直す
#----------------------------------------------------------------------
function Update-JpIPList {
	param ([Parameter(Mandatory)][string]$ListPath, [string]$SummaryPath = '')
	$ListPath = Convert-Path -LiteralPath $ListPath
	$old = @(Read-IPList -Path $ListPath)

	$content = (Invoke-WebRequest -Uri $script:apnicUri -TimeoutSec 120 -MaximumRetryCount 3 -RetryIntervalSec 30).Content
	if ($content -is [byte[]]) { $content = [System.Text.Encoding]::UTF8.GetString($content) }
	$assigned = @(Merge-IPRange -Range (ConvertFrom-ApnicDelegation -Line ($content -split '\r?\n')))
	$blocks = @(Split-IPRange -Range $assigned)
	Write-Host ('割り当て: {0}範囲。{1}個に区切って、国を調べます' -f $assigned.Count, $blocks.Count)
	$result = Split-ForeignBlock -Block $blocks
	$new = @(Merge-IPRange -Range $result.Japan)

	$oldTotal = Measure-IPRange -Range $old
	$newTotal = Measure-IPRange -Range $new
	$summary = @(
		'| | 変更前 | 変更後 |'
		'|---|---:|---:|'
		'| 範囲の数 | {0:N0} | {1:N0} |' -f $old.Count, $new.Count
		'| アドレスの数 | {0:N0} | {1:N0} |' -f $oldTotal, $newTotal
		''
		'海外と判定されて外した区切り: {0:N0}個(アドレス {1:N0}個)' -f $result.Foreign.Count, (Measure-IPRange -Range $result.Foreign)
	) -join "`n"
	Write-Host $summary
	if ($SummaryPath) { [System.IO.File]::WriteAllText($SummaryPath, $summary + "`n") }

	if ($newTotal -lt ($oldTotal * (1 - $script:maxDecreaseRatio))) {
		throw ('アドレスの数が{0:P0}より大きく減るため、一覧を変えません({1:N0}個 → {2:N0}個)。内容を確かめてください' -f $script:maxDecreaseRatio, $oldTotal, $newTotal)
	}
	Write-IPList -Path $ListPath -Range $new
}

# * テストでは、関数だけを読み込む
if ($MyInvocation.InvocationName -ne '.') { Update-JpIPList -ListPath $ListPath -SummaryPath $SummaryPath }
