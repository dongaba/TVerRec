###################################################################################
#
#		保存済み番組の字幕修復処理スクリプト
#
###################################################################################
<#
	.SYNOPSIS
		保存済みの番組の「0秒字幕」をまとめて直すスクリプト

	.DESCRIPTION
		表示時間が0秒のため、再生しても表示されない字幕を探して、次の字幕とまとめて表示されるように直します。
		番組の整合性検証でも同じ修復をしますが、このスクリプトは、検証が済んだ番組や、保存先に移した番組も対象にします。
		以下の処理を順番に実行します：
		1. ダウンロード先と移動先のフォルダから、mp4の番組を探す
		2. 番組に埋め込まれた字幕と、番組の隣に保存した字幕ファイル(.srt)を調べて、直す

	.PARAMETER guiMode
		オプションのパラメータ。GUIモードで実行するかどうかを指定します。
		- 指定なし: 通常モードで実行
		- 'gui'、'web': GUIから実行
		- その他の値: 調べるフォルダのパス(複数可)。指定すると、ダウンロード先と移動先の代わりに、そのフォルダを調べます

	.NOTES
		- 0秒字幕がない番組は、変更しません
		- 直した番組も、映像と音声はそのままで、ファイルの更新日時も変えません
		- 番組の数が多いと、時間がかかります。途中で止めても、直し終えた番組はそのまま使えます

	.EXAMPLE
		# ダウンロード先と移動先の番組を直す
		.\repair_subtitle.ps1

		# 指定したフォルダの番組を直す
		.\repair_subtitle.ps1 'D:\Video\番組'

	.OUTPUTS
		System.Void
		処理の進行状況と、直した番組の数を表示します。
#>

Set-StrictMode -Version Latest
$script:guiMode = if ($args -and ([String]$args[0] -in 'gui', 'web')) { [String]$args[0] } else { '' }
$script:argumentDirs = @(if (!$script:guiMode) { @($args).Where({ ![String]::IsNullOrWhiteSpace([String]$_) }).ForEach({ $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath([String]$_) }) })

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# 環境設定
#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
try {
	if ($myInvocation.MyCommand.CommandType -ne 'ExternalScript') { $script:scriptRoot = Convert-Path . }
	else { $script:scriptRoot = Split-Path -Parent -Path $myInvocation.MyCommand.Definition }
	Set-Location $script:scriptRoot
} catch { throw '❌️ カレントディレクトリの設定に失敗しました。Failed to set current directory.' }
. (Convert-Path (Join-Path $script:scriptRoot '../src/functions/initialize.ps1'))

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# メイン処理
Invoke-RequiredFileCheck
Write-Output ($script:msg.ProcessStartedAt -f (Get-TimeStamp))

Write-Output ('')
Write-Output ($script:msg.LongBoldBorder)
Write-Output ($script:msg.RepairSubtitleSearching)

$toastShowParams = @{
	Text1      = $script:msg.RepairSubtitle
	Text2      = $script:msg.RepairSubtitleSearching
	WorkDetail = ''
	Tag        = $script:appName
	Silent     = $false
	Group      = 'Repair'
}
Show-ProgressToast @toastShowParams

# 番組を探すフォルダ
$targetDirs = if ($script:argumentDirs.Count -ne 0) { $script:argumentDirs }
else { @($script:downloadBaseDir) + @(if ($script:saveBaseDir) { $script:saveBaseDir.Split(';').Trim() }) }

# * 移動先がダウンロード先の中にあると、同じ番組が2回見つかるため、重複を除く
$videoPaths = [Collections.Generic.SortedSet[String]]::new([StringComparer]::Ordinal)
$enumOptions = [IO.EnumerationOptions]::new()
$enumOptions.RecurseSubdirectories = $true
$enumOptions.IgnoreInaccessible = $true
foreach ($targetDir in @($targetDirs).Where({ $_ })) {
	if (!(Test-Path -LiteralPath $targetDir -PathType Container)) { Write-Warning ($script:msg.RepairSubtitleDirNotFound -f $targetDir) ; continue }
	Write-Output ('　{0}' -f $targetDir)
	foreach ($path in [IO.Directory]::EnumerateFiles((Convert-Path -LiteralPath $targetDir), '*.mp4', $enumOptions)) {
		# * エピソードIDだけの名前のファイルは、ダウンロードの途中のため除く。退避したファイルも除く
		if (!(Test-TrashPath -Path $path) -and [IO.Path]::GetFileName($path) -cnotmatch '^ep(?!isode)[a-z0-9]{8,9}\.mp4$') { $videoPaths.Add($path) | Out-Null }
	}
}

#----------------------------------------------------------------------
Write-Output ('')
Write-Output ($script:msg.MediumBoldBorder)
Write-Output ($script:msg.RepairSubtitleChecking -f $videoPaths.Count)
$toastShowParams.Text2 = $script:msg.RepairSubtitleChecking -f $videoPaths.Count
Show-ProgressToast @toastShowParams

$totalStartTime = Get-Date
$videoNum = 0
$repairedNum = 0
foreach ($videoPath in $videoPaths) {
	$minRemaining = Get-RemainingTimeText -StartTime $totalStartTime -Current $videoNum -Total $videoPaths.Count
	$progressRate = [Float]($videoNum / $videoPaths.Count)
	$videoNum++
	$toastUpdateParams = @{
		Title     = [IO.Path]::GetFileName($videoPath)
		Rate      = $progressRate
		LeftText  = ('{0}/{1}' -f $videoNum, $videoPaths.Count)
		RightText = $minRemaining
		Tag       = $script:appName
		Group     = 'Repair'
	}
	Update-ProgressToast @toastUpdateParams
	Suspend-Process
	# 処理の間に、移動や削除をされた番組は飛ばす
	if (!(Test-Path -LiteralPath $videoPath -PathType Leaf)) { continue }
	$videoDate = [IO.File]::GetLastWriteTime($videoPath)
	$isVideoRepaired = Repair-SubtitleTiming -VideoPath $videoPath
	# 番組の並び順が変わらないように、更新日時を元に戻す
	if ($isVideoRepaired) { try { [IO.File]::SetLastWriteTime($videoPath, $videoDate) } catch { Write-Debug $_.Exception.Message } }
	$isFileRepaired = Repair-SubtitleFile -VideoPath $videoPath
	if ($isVideoRepaired -or $isFileRepaired) {
		$repairedNum++
		Write-Output ('{0}/{1} - {2}' -f $videoNum, $videoPaths.Count, $videoPath)
		Write-Output ($script:msg.SubtitleTimingRepaired)
	} elseif (($videoNum % 100) -eq 0) { Write-Output ('{0}/{1}' -f $videoNum, $videoPaths.Count) }
}
#----------------------------------------------------------------------

$toastUpdateParams = @{
	Title     = $script:msg.RepairSubtitle
	Rate      = 1
	LeftText  = ''
	RightText = $script:msg.Completed
	Tag       = $script:appName
	Group     = 'Repair'
}
Update-ProgressToast @toastUpdateParams

Write-Output ('')
Write-Output ($script:msg.LongBoldBorder)
Write-Output ($script:msg.RepairSubtitleCompleted -f $videoPaths.Count, $repairedNum)
Write-Output ($script:msg.ProcessEndedAt -f (Get-TimeStamp))
Write-Output ($script:msg.LongBoldBorder)

Remove-Variable -Name args, toastShowParams, toastUpdateParams, targetDirs, targetDir, videoPaths, videoPath, enumOptions, path, totalStartTime, videoNum, repairedNum, videoDate, isVideoRepaired, isFileRepaired, minRemaining, progressRate -ErrorAction SilentlyContinue

Invoke-GarbageCollection
