###################################################################################
#
#		無限一括ダウンロードのプロセス確認スクリプト
#
###################################################################################
<#
	.SYNOPSIS
		動いている無限一括ダウンロードを探し、止める対象のプロセスIDを出力するスクリプト

	.DESCRIPTION
		win/cui/stop_tverrec.cmd(停止するとき)と、win/cui/start_tverrec.cmd(二重に起動しないための確認)から呼び出されます(Windows用)。
		無限一括ダウンロード(周回。loop.ps1 を実行しているPowerShell)を探し、それを起動した cmd のプロセスIDを出力します。
		周回は、次の順に探します。
		1. このTVerRecの win/cui/start_tverrec.cmd を実行している cmd が起動したもの
		2. 1が見つからなければ、win/cui/start_tverrec.cmd が記録したPIDファイルの番号のプロセスか、その子孫
		PIDファイルは、stop_tverrec.cmd を使わずに終了すると残ります。そのあと同じ番号が別のプロセスに
		使い回されていても、そのプロセスを止めないための確認です。
		PIDファイルの番号は、タイトルが「TVerRec」のウィンドウを持つプロセスのものなので、複数の画面をまとめる
		プロセス(Windows Terminalなど)や、ほかのフォルダのTVerRecの番号になることがあります。
		そのため、番号のプロセスをそのまま止めるのではなく、周回を起動した cmd を探して、それだけを止めます。

	.PARAMETER PidFile
		PIDファイルのパス。

	.PARAMETER StartScript
		このTVerRecの win/cui/start_tverrec.cmd のフルパス。指定しなければ、PIDファイルの番号だけで探します。
		cuiフォルダに移す前の場所(win/start_tverrec.cmd)で起動したものも、同じTVerRecのものとして探します。

	.PARAMETER ExcludeOtherFolder
		ほかのフォルダのTVerRecの start_tverrec.cmd が起動したものを、PIDファイルの番号の子孫でも、対象から外します。
		二重に起動しないための確認で使います(同じWindows Terminalの中で、ほかのフォルダのTVerRecが動いているときに、
		起動できなくならないように)。

	.PARAMETER ProcessList
		プロセスの一覧(テスト用)。指定しなければ、実行中のプロセスを調べます。
		ProcessId・ParentProcessId・Name・CommandLine・CreationDate を持つオブジェクトの配列です。

	.OUTPUTS
		止める対象のプロセスID(1行に1つ)。無限一括ダウンロードが見つからなければ、何も出力しません。

	.EXAMPLE
		pwsh -NoProfile -File .\find_loop_process.ps1 ..\log\pid-MYPC.txt C:\TVerRec\win\cui\start_tverrec.cmd

	.LINK
		https://github.com/dongaba/TVerRec
#>

Param (
	[Parameter(Mandatory = $true)][String]$PidFile,
	[String]$StartScript = '',
	[Switch]$ExcludeOtherFolder,
	[Object[]]$ProcessList
)

Set-StrictMode -Version Latest

if (-not $PSBoundParameters.ContainsKey('ProcessList')) {
	$ProcessList = @(Get-CimInstance -ClassName Win32_Process -Property ProcessId, ParentProcessId, Name, CommandLine, CreationDate)
}
$processById = @{}
foreach ($process in $ProcessList) { $processById[[Int64]$process.ProcessId] = $process }

# プロセスの親を返す(親が終了していれば $null)
# Windowsは、親が終了しても、子に記録された親の番号を書き換えない。子より後に作られたプロセスは、
# 終了した親の番号が、別のプロセスに使い回されただけなので、親として扱わない
function Get-ParentProcess {
	Param ($Process)
	$parent = $processById[[Int64]$Process.ParentProcessId]
	if ($null -eq $parent) { return $null }
	if (($null -ne $Process.CreationDate) -and ($null -ne $parent.CreationDate) -and ($Process.CreationDate -lt $parent.CreationDate)) { return $null }
	return $parent
}

# PIDファイルの番号のプロセスと、その子孫を集める
# PIDファイルの1行目が番号でなければ、なし(start_tverrec.cmd が、タイトルが「TVerRec」のウィンドウを
# 見つけられなかったときは、番号でない内容が書かれている)
$familyIds = [System.Collections.Generic.List[Int64]]::new()
$recorded = (@(Get-Content -LiteralPath $PidFile -TotalCount 1 -ErrorAction SilentlyContinue) -join '').Trim()
if (($recorded -match '^\d{1,10}$') -and $processById.ContainsKey([Int64]$recorded)) { $familyIds.Add([Int64]$recorded) }
for ($i = 0; $i -lt $familyIds.Count; $i++) {
	foreach ($process in $ProcessList) {
		$id = [Int64]$process.ProcessId
		if (([Int64]$process.ParentProcessId -ne $familyIds[$i]) -or $familyIds.Contains($id) -or ($null -eq (Get-ParentProcess -Process $process))) { continue }
		$familyIds.Add($id)
	}
}

# start_tverrec.cmd のフルパス(引用符で囲まれたものか、空白で区切られたもの)。相対パスは、どのフォルダのものか分からないので含めない
$startScriptPathPattern = '"([A-Za-z]:|\\\\)[^"]*\\start_tverrec\.cmd|\s([A-Za-z]:|\\\\)[^"\s]*\\start_tverrec\.cmd'

# このTVerRecの start_tverrec.cmd のフルパス。起動したまま更新されたものも見つけられるように、
# cuiフォルダに移す前の場所(v3.4.9以前)も含める
$startScripts = @($StartScript, ($StartScript -replace '\\cui(\\start_tverrec\.cmd)$', '$1')).Where({ $_ -ne '' })

# 周回(loop.ps1)を実行しているPowerShellを探し、それを起動した cmd を止める対象にする
$startScriptTargetIds = [System.Collections.Generic.List[Int64]]::new()
$familyTargetIds = [System.Collections.Generic.List[Int64]]::new()
foreach ($process in $ProcessList) {
	if (($process.Name -notmatch '^pwsh') -or ([String]$process.CommandLine -notmatch 'loop\.ps1')) { continue }
	$id = [Int64]$process.ProcessId
	$parent = Get-ParentProcess -Process $process
	$isParentCmd = ($null -ne $parent) -and ($parent.Name -eq 'cmd.exe')
	if ($isParentCmd -and $startScripts.Where({ ([String]$parent.CommandLine).IndexOf($_, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 })) {
		# このTVerRecの start_tverrec.cmd を実行している cmd が起動したもの
		if (-not $startScriptTargetIds.Contains([Int64]$parent.ProcessId)) { $startScriptTargetIds.Add([Int64]$parent.ProcessId) }
	} elseif ($ExcludeOtherFolder -and $isParentCmd -and ([String]$parent.CommandLine -match $startScriptPathPattern)) {
		# ほかのフォルダのTVerRecの start_tverrec.cmd が起動したもの
		continue
	} elseif ($familyIds.Contains($id)) {
		# PIDファイルの番号のプロセスか、その子孫
		if ($isParentCmd -and $familyIds.Contains([Int64]$parent.ProcessId)) { $id = [Int64]$parent.ProcessId }
		if (-not $familyTargetIds.Contains($id)) { $familyTargetIds.Add($id) }
	}
}
# このTVerRecの start_tverrec.cmd が起動したものが見つかれば、それだけを止める
# (PIDファイルの番号は、ほかのフォルダのTVerRecのものになることがある。ウィンドウのタイトルが同じ「TVerRec」のため)
$targetIds = $familyTargetIds
if ($startScriptTargetIds.Count -gt 0) { $targetIds = $startScriptTargetIds }

# 止める対象の子孫は、一緒に止まるので、対象から外す
foreach ($id in $targetIds) {
	$isDescendant = $false
	$seenIds = [System.Collections.Generic.List[Int64]]::new()
	$parent = Get-ParentProcess -Process $processById[$id]
	while (($null -ne $parent) -and (-not $seenIds.Contains([Int64]$parent.ProcessId))) {
		if ($targetIds.Contains([Int64]$parent.ProcessId)) { $isDescendant = $true ; break }
		$seenIds.Add([Int64]$parent.ProcessId)
		$parent = Get-ParentProcess -Process $parent
	}
	if (-not $isDescendant) { $id }
}
