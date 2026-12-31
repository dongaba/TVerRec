###################################################################################
#
#		テストを実行して、カバレッジを計測するスクリプト
#
###################################################################################
<#
	.SYNOPSIS
		すべてのテストを実行し、src配下のスクリプトのカバレッジ(coverage.xml)を作ります。

	.DESCRIPTION
		処理ごとのスクリプト(src直下のdelete_trash.ps1など)は、設定やデータのフォルダを自分の場所から決めるため、テストはTVerRecの写しの中で実行します。
		このスクリプトは、決まった場所に計測用の写しを作り、テストにその場所を知らせます(環境変数 TVERREC_COVERAGE_APP)。
		写しの中のスクリプトも計測の対象にし、終わったあとで、写しの結果を元のファイルの結果に合わせます(どちらかで実行された行を、実行済みとします)。

	.PARAMETER OutputPath
		coverage.xml(JaCoCo形式)の出力先を指定します。省略時は、リポジトリ直下のcoverage.xmlです。

	.PARAMETER TestPath
		実行するテストを指定します。省略時は、test/functionsのすべてです。

	.PARAMETER Threshold
		カバー率がこの値(%)以下のファイルを、最後に一覧で表示します。省略時は、80です。

	.EXAMPLE
		./test/run_coverage.ps1
		./test/run_coverage.ps1 -TestPath ./test/functions/cleanup_scripts.Tests.ps1
#>
[CmdletBinding()]
Param (
	[String]$OutputPath = '',
	[String[]]$TestPath = @(),
	[Double]$Threshold = 80
)

Set-StrictMode -Version Latest
Import-Module Pester -MinimumVersion 6.0

$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $OutputPath) { $OutputPath = Join-Path $repoRoot 'coverage.xml' }
if (-not $TestPath) { $TestPath = @(Join-Path $repoRoot 'test/functions') }
$rawPath = '{0}.raw' -f $OutputPath

#----------------------------------------------------------------------
# 計測用の写しを作る
#----------------------------------------------------------------------
$copyName = 'tverrec_coverage_app'
$copyDir = Join-Path ([IO.Path]::GetTempPath()) $copyName
if (Test-Path -LiteralPath $copyDir) { Remove-Item -LiteralPath $copyDir -Recurse -Force }
New-Item -ItemType Directory -Path $copyDir | Out-Null
foreach ($dir in 'src', 'conf', 'resources', 'win', 'unix') { Copy-Item -LiteralPath (Join-Path $repoRoot $dir) -Destination (Join-Path $copyDir $dir) -Recurse }
Copy-Item -LiteralPath (Join-Path $repoRoot 'VERSION') -Destination $copyDir
$copyDir = Convert-Path -LiteralPath $copyDir
# 更新処理(update_tverrec.ps1)は、自分のいるTVerRecを書き換えるので、別の写しで実行する
$updaterDir = '{0}_updater' -f $copyDir
if (Test-Path -LiteralPath $updaterDir) { Remove-Item -LiteralPath $updaterDir -Recurse -Force }
New-Item -ItemType Directory -Path (Join-Path $updaterDir 'src/functions') -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $repoRoot 'src/functions/update_tverrec.ps1') -Destination (Join-Path $updaterDir 'src/functions')

#----------------------------------------------------------------------
# テストを実行する
#----------------------------------------------------------------------
$config = New-PesterConfiguration
$config.Run.Path = $TestPath
$config.Run.PassThru = $true
$config.Output.Verbosity = 'Detailed'
$config.CodeCoverage.Enabled = $true
$config.CodeCoverage.Path = @(
	@(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'src') -Recurse -Filter '*.ps1').FullName
	@(Get-ChildItem -LiteralPath (Join-Path $copyDir 'src') -Recurse -Filter '*.ps1').FullName
	(Join-Path $updaterDir 'src/functions/update_tverrec.ps1')
)
# * テストがSet-Locationで作業ディレクトリを変えるため、出力先は絶対パスで指定する
$config.CodeCoverage.OutputPath = $rawPath
$config.CodeCoverage.OutputFormat = 'JaCoCo'
$env:TVERREC_COVERAGE_APP = $copyDir
try { $result = Invoke-Pester -Configuration $config }
finally { $env:TVERREC_COVERAGE_APP = $null }

#----------------------------------------------------------------------
# 写しの結果を、元のファイルの結果に合わせる
#----------------------------------------------------------------------
# ファイル(srcからの相対パス)ごとに、行番号 → @(実行していない命令の数, 実行した命令の数)
$files = [Ordered]@{}
$xml = [Xml]::new()
$xml.Load($rawPath)
foreach ($package in $xml.DocumentElement.package) {
	# パッケージの名前は「…/src」「…/tverrec_coverage_app/src/functions」など。src以下だけを使う
	$packageName = ([String]$package.name).Replace('\', '/')
	if ($packageName -notmatch '(?:^|/)(src(?:/(?:functions|gui))?)$') { continue }
	$relativeDir = $Matches[1]
	foreach ($sourceFile in $package.sourcefile) {
		$key = '{0}/{1}' -f $relativeDir, $sourceFile.name
		if (-not $files.Contains($key)) { $files[$key] = [Collections.Generic.SortedDictionary[Int, Int[]]]::new() }
		foreach ($line in $sourceFile.line) {
			$number = [Int]$line.nr
			$missed = [Int]$line.mi
			$covered = [Int]$line.ci
			if ($files[$key].ContainsKey($number)) {
				$known = $files[$key][$number]
				# 同じ行は、多く実行できたほうの結果を使う
				if ($covered -gt $known[1]) { $files[$key][$number] = @($missed, $covered) }
			} else { $files[$key][$number] = @($missed, $covered) }
		}
	}
}

$report = [Text.StringBuilder]::new()
[Void]$report.AppendLine('<?xml version="1.0" encoding="utf-8" standalone="no"?>')
[Void]$report.AppendLine('<!DOCTYPE report PUBLIC "-//JACOCO//DTD Report 1.1//EN" "report.dtd"[]>')
[Void]$report.AppendLine('<report name="Pester">')
[Void]$report.AppendLine($xml.DocumentElement.SelectSingleNode('sessioninfo').OuterXml)
$summary = [Collections.Generic.List[PSCustomObject]]::new()
$total = @{ InstructionMissed = 0 ; InstructionCovered = 0 ; LineMissed = 0 ; LineCovered = 0 ; ClassMissed = 0 ; ClassCovered = 0 }
function Get-CounterXml {
	Param ([Hashtable]$Count)
	return @(
		('<counter type="INSTRUCTION" missed="{0}" covered="{1}" />' -f $Count.InstructionMissed, $Count.InstructionCovered)
		('<counter type="LINE" missed="{0}" covered="{1}" />' -f $Count.LineMissed, $Count.LineCovered)
		('<counter type="CLASS" missed="{0}" covered="{1}" />' -f $Count.ClassMissed, $Count.ClassCovered)
	) -join ''
}
foreach ($group in ($files.Keys | Group-Object { $_.Substring(0, $_.LastIndexOf('/')) } | Sort-Object Name)) {
	$packageCount = @{ InstructionMissed = 0 ; InstructionCovered = 0 ; LineMissed = 0 ; LineCovered = 0 ; ClassMissed = 0 ; ClassCovered = 0 }
	$classXml = [Text.StringBuilder]::new()
	$sourceXml = [Text.StringBuilder]::new()
	foreach ($key in ($group.Group | Sort-Object)) {
		$fileName = $key.Substring($key.LastIndexOf('/') + 1)
		$count = @{ InstructionMissed = 0 ; InstructionCovered = 0 ; LineMissed = 0 ; LineCovered = 0 ; ClassMissed = 0 ; ClassCovered = 0 }
		[Void]$sourceXml.AppendLine(('<sourcefile name="{0}">' -f $fileName))
		foreach ($number in $files[$key].Keys) {
			$missed, $covered = $files[$key][$number]
			[Void]$sourceXml.AppendLine(('<line nr="{0}" mi="{1}" ci="{2}" mb="0" cb="0" />' -f $number, $missed, $covered))
			$count.InstructionMissed += $missed
			$count.InstructionCovered += $covered
			if ($covered -gt 0) { $count.LineCovered++ } else { $count.LineMissed++ }
		}
		if ($count.InstructionCovered -gt 0) { $count.ClassCovered = 1 } else { $count.ClassMissed = 1 }
		[Void]$sourceXml.AppendLine((Get-CounterXml -Count $count))
		[Void]$sourceXml.AppendLine('</sourcefile>')
		[Void]$classXml.AppendLine(('<class name="{0}" sourcefilename="{1}">{2}</class>' -f ($key -replace '\.ps1$', ''), $fileName, (Get-CounterXml -Count $count)))
		foreach ($name in @($count.Keys)) { $packageCount[$name] += $count[$name] ; $total[$name] += $count[$name] }
		$instructionTotal = $count.InstructionMissed + $count.InstructionCovered
		$summary.Add([PSCustomObject]@{
				File    = $key
				Covered = $count.InstructionCovered
				Missed  = $count.InstructionMissed
				Percent = if ($instructionTotal -gt 0) { [Math]::Round($count.InstructionCovered * 100 / $instructionTotal, 1) } else { 100.0 }
			})
	}
	[Void]$report.AppendLine(('<package name="{0}">' -f $group.Name))
	[Void]$report.Append($classXml.ToString())
	[Void]$report.Append($sourceXml.ToString())
	[Void]$report.AppendLine((Get-CounterXml -Count $packageCount))
	[Void]$report.AppendLine('</package>')
}
[Void]$report.AppendLine((Get-CounterXml -Count $total))
[Void]$report.AppendLine('</report>')
Set-Content -LiteralPath $OutputPath -Value $report.ToString() -Encoding UTF8
Remove-Item -LiteralPath $rawPath -Force
foreach ($dir in $copyDir, $updaterDir) { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }

#----------------------------------------------------------------------
# 結果を表示する
#----------------------------------------------------------------------
$instructionTotal = $total.InstructionMissed + $total.InstructionCovered
$percent = if ($instructionTotal -gt 0) { [Math]::Round($total.InstructionCovered * 100 / $instructionTotal, 2) } else { 0 }
Write-Host ''
Write-Host ('カバレッジ(写しの結果を合わせたもの): {0}% ({1} / {2} 命令、{3} ファイル)' -f $percent, $total.InstructionCovered, $instructionTotal, $summary.Count)
$low = @($summary.Where({ $_.Percent -le $Threshold }) | Sort-Object Percent, File)
if ($low.Count -gt 0) {
	Write-Host ('カバー率が {0}% 以下のファイル: {1} 件(OSごとの処理は、ほかのOSの結果と合わせると上がります)' -f $Threshold, $low.Count)
	foreach ($item in $low) { Write-Host ('  {0,6}%  {1} ({2} / {3})' -f $item.Percent, $item.File, $item.Covered, ($item.Covered + $item.Missed)) }
}
if ($result.FailedCount -gt 0) { exit 1 }
exit 0
