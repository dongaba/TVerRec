###################################################################################
#
#		TVerRec固有関数スクリプト(ダウンロードの記録)
#
###################################################################################
<#
	.SYNOPSIS
		ブラウザー版GUIの「統計」で使う、ダウンロードと検証の記録の関数を定義します。

	.DESCRIPTION
		ダウンロードの開始と検証の結果を、1件につき1行ずつ、統計用のファイル(db/download_stats.csv)に追記します。
		ダウンロード履歴(history.csv)は、保存期間を過ぎた番組と、検証に失敗した番組が消えるため、統計には使えません。
		記録は、このファイルに残すだけで、外部には送りません(利用状況を送信するInvoke-StatisticsCheckとは別のものです)。

		列の意味:
		- time ....... 日時
		- event ...... download(ダウンロードを開始)、ok(検証で問題なし)、ng(壊れていたので削除)、missing(ファイルがなかった)
		- videoPage .. エピソードページのURL
		- keyword, series, title, media .. 番組の情報。downloadの行だけに入る
		- size, duration .. ファイルの大きさ(バイト)と、番組の長さ(秒)。okの行だけに入る

	.NOTES
		このファイルはtverrec_functions.ps1から読み込まれます。
		単体で読み込まず、tverrec_functions.ps1を読み込んでください。
		統計は、ダウンロードや検証の本来の処理ではないため、記録に失敗しても警告だけを出し、例外にはしません。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#----------------------------------------------------------------------
# 記録するかどうかの判定
#----------------------------------------------------------------------
function Test-DownloadStatsEnabled {
	<#
		.SYNOPSIS
			統計用のファイルのパスが決まっていて、記録できる状態かを返します。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ()
	return [Boolean]((Test-Path Variable:Script:statsFilePath) -and $script:statsFilePath)
}

#----------------------------------------------------------------------
# 統計用のレコードの作成
#----------------------------------------------------------------------
function New-DownloadStatsRecord {
	<#
		.SYNOPSIS
			ダウンロード履歴のレコードから、統計用のレコードを作ります。

		.PARAMETER Hist
			ダウンロード履歴のレコード。

		.PARAMETER EventName
			記録する出来事(download、ok、ng、missing)。

		.PARAMETER Size
			ファイルの大きさ(バイト)。

		.PARAMETER Duration
			番組の長さ(秒)。

		.OUTPUTS
			[PSCustomObject]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'オブジェクトを作って返すだけで、システムの状態は変更しない')]
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)]$Hist,
		[Parameter(Mandatory = $true)][ValidateSet('download', 'ok', 'ng', 'missing')][String]$EventName,
		[String]$Size = '',
		[String]$Duration = ''
	)
	$text = @{}
	# 番組の情報は、downloadの行にだけ入れる(検証の結果は、videoPageで結び付ける。ファイルを小さくするため)
	foreach ($name in 'downloadDate', 'videoPage', 'genre', 'series', 'title', 'media') {
		$text[$name] = if ($Hist.PSObject.Properties[$name] -and (($EventName -eq 'download') -or ($name -in @('downloadDate', 'videoPage')))) { [String]$Hist.$name } else { '' }
	}
	return [PSCustomObject]@{
		time      = $text.downloadDate
		event     = $EventName
		videoPage = $text.videoPage
		keyword   = $text.genre
		series    = $text.series
		title     = $text.title
		media     = $text.media
		size      = $Size
		duration  = $Duration
	}
}

#----------------------------------------------------------------------
# 統計用のファイルの用意
#----------------------------------------------------------------------
function Initialize-DownloadStats {
	<#
		.SYNOPSIS
			統計用のファイルがなければ、いまのダウンロード履歴から作ります。

		.DESCRIPTION
			すでにファイルがあれば、何もしません。
			これまでにダウンロードした番組を、download(検証済みの番組は、続けてok)として書き出します。
			次のものは引き継ぎません。
			- ダウンロード対象外の番組と、ファイルがすでにあってダウンロードしなかった番組
			- 検証に失敗した番組(履歴からは、壊れていたのか、ファイルがなかったのかを区別できないため)

		.OUTPUTS
			[Void]

		.NOTES
			履歴を書き換える前に呼び出してください。後で呼び出すと、書き換えた番組を、履歴からの引き継ぎとその後の記録とで、二重に数えてしまいます。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Statsは「統計」の意味で、複数形ではない')]
	[OutputType([Void])]
	Param ()
	if (!(Test-DownloadStatsEnabled) -or (Test-Path -LiteralPath $script:statsFilePath -PathType Leaf)) { return }
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$tempPath = '{0}.{1}.tmp' -f $script:statsFilePath, [Guid]::NewGuid().ToString('N')
	try {
		if (!(Test-Path -LiteralPath $script:statsLockFilePath -PathType Leaf)) { New-Item -ItemType File -Path $script:statsLockFilePath -ErrorAction SilentlyContinue | Out-Null }
		Wait-FileLock $script:statsLockFilePath
		# 待っている間に、ほかの処理が作っていれば終わり
		if (Test-Path -LiteralPath $script:statsFilePath -PathType Leaf) { return }
		$records = [System.Collections.Generic.List[Object]]::new()
		if (Test-Path -LiteralPath $script:histFilePath -PathType Leaf) {
			foreach ($hist in (@(Get-LatestHistoryCached) | Sort-Object -Property downloadDate -Stable)) {
				if (($hist.videoPath -eq '-- IGNORED --') -or ($hist.videoName -in @('-- IGNORED --', '-- SKIPPED --')) -or ($hist.videoValidated -eq '3')) { continue }
				$records.Add((New-DownloadStatsRecord -Hist $hist -EventName 'download'))
				if ($hist.videoValidated -eq '1') { $records.Add((New-DownloadStatsRecord -Hist $hist -EventName 'ok')) }
			}
		}
		# 途中で止まっても、半端なファイルを残さないように、別名で書いてから置き換える
		if ($records.Count -gt 0) { $records | Export-Csv -LiteralPath $tempPath -Encoding UTF8 -ErrorAction Stop }
		else { [System.IO.File]::WriteAllText($tempPath, ('"time","event","videoPage","keyword","series","title","media","size","duration"' + [Environment]::NewLine)) }
		[System.IO.File]::Move($tempPath, $script:statsFilePath)
	} catch {
		Write-Warning ($script:msg.StatsUpdateFailed -f $_.Exception.Message)
		Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
	} finally { Unlock-File $script:statsLockFilePath | Out-Null }
}

#----------------------------------------------------------------------
# 統計用のファイルへの追記
#----------------------------------------------------------------------
function Add-DownloadStats {
	<#
		.SYNOPSIS
			ダウンロードの開始や検証の結果を、統計用のファイルに追記します。

		.PARAMETER Hist
			ダウンロード履歴のレコード。複数を渡すと、まとめて追記します。

		.PARAMETER EventName
			記録する出来事(download、ok、ng、missing)。

		.PARAMETER VideoPath
			番組ファイルのパス。指定すると、ファイルの大きさと番組の長さも記録します。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'スクリプトブロックの中で使っている(EventName)')]
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Statsは「統計」の意味で、複数形ではない')]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][Object[]]$Hist,
		[Parameter(Mandatory = $true)][ValidateSet('download', 'ok', 'ng', 'missing')][String]$EventName,
		[String]$VideoPath = ''
	)
	if (!(Test-DownloadStatsEnabled) -or ($Hist.Count -eq 0)) { return }
	# ファイルがないのは、Initialize-DownloadStatsが失敗したとき(警告は表示済み)。ここで作ると、履歴からの引き継ぎが二度と行われないので、記録しない
	if (!(Test-Path -LiteralPath $script:statsFilePath -PathType Leaf)) { return }
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	try {
		$size = '' ; $duration = ''
		if ($VideoPath) {
			$size = [String](Get-Item -LiteralPath $VideoPath -Force -ErrorAction Stop).Length
			$duration = Get-VideoDuration -VideoPath $VideoPath
		}
		$records = @($Hist.ForEach({ New-DownloadStatsRecord -Hist $_ -EventName $EventName -Size $size -Duration $duration }))
		Wait-FileLock $script:statsLockFilePath
		try { $records | Add-CsvRecordWithRetry -Path $script:statsFilePath }
		finally { Unlock-File $script:statsLockFilePath | Out-Null }
	} catch { Write-Warning ($script:msg.StatsUpdateFailed -f $_.Exception.Message) }
}

#----------------------------------------------------------------------
# 番組の長さの取得
#----------------------------------------------------------------------
function Get-VideoDuration {
	<#
		.SYNOPSIS
			番組ファイルの長さ(秒)を、ffprobeで調べます。

		.PARAMETER VideoPath
			番組ファイルのパス。

		.OUTPUTS
			[String]
			秒数(整数)。調べられなければ空文字。
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][String]$VideoPath)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (!(Test-Path -LiteralPath $script:ffprobePath -PathType Leaf)) { return '' }
	$probeOutPath = Join-Path ([IO.Path]::GetTempPath()) ('tverrec_duration_{0}.txt' -f [Guid]::NewGuid().ToString('N'))
	try {
		$probeArgs = ('-v error -show_entries format=duration -of csv=p=0 "{0}"' -f $VideoPath)
		$probe = Start-Process -FilePath $script:ffprobePath -ArgumentList $probeArgs -RedirectStandardOutput $probeOutPath -NoNewWindow -Wait -PassThru
		if ($probe.ExitCode -ne 0) { return '' }
		$seconds = 0.0
		$text = ([String](Get-Content -LiteralPath $probeOutPath -Raw -Encoding UTF8)).Trim()
		# 小数点が「,」の地域の設定でも、「.」を小数点として読む
		if (![Double]::TryParse($text, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [Ref]$seconds)) { return '' }
		return [String][Int64][Math]::Round($seconds)
	} catch { Write-Debug $_ ; return '' }
	finally { Remove-Item -LiteralPath $probeOutPath -Force -ErrorAction SilentlyContinue }
}
