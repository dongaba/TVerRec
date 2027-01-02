###################################################################################
#
#		不要ファイル削除処理スクリプト
#
###################################################################################
<#
	.SYNOPSIS
		TVerRecの不要ファイルとディレクトリを削除するスクリプト

	.DESCRIPTION
		ダウンロード処理で生成された不要ファイルやディレクトリを削除します。
		以下の処理を順番に実行します：
		1. 中断されたダウンロードで生成された一時ファイルの削除
		2. ダウンロード対象外の番組の削除
		3. 空ディレクトリの削除

	.PARAMETER guiMode
		オプションのパラメータ。GUIモードで実行するかどうかを指定します。
		- 指定なし: 通常モードで実行
		- 'gui': GUIモードで実行
		- その他の値: 通常モードで実行

	.NOTES
		前提条件:
		- Windows、Linux、またはmacOS環境で実行する必要があります
		- PowerShell 7.0以上を推奨します
		- TVerRecの設定ファイルが正しく設定されている必要があります
		- 十分なディスク容量が必要です
		- インターネット接続が必要です
		- TVerのアカウントが必要な場合があります

		削除対象:
		1. 一時ファイル
		- ログファイル（1日以上前のもの）
		- 実行ログのファイル（$script:execLogRetentionDaysで指定した日数より古いもの）
		- ダウンロード中断ファイル（*.ytdl, *.part*）
		- サムネイル画像（*.jpg, *.webp）
		- 字幕ファイル（*.srt, *.vtt）
		- その他の一時ファイル
		2. ダウンロード対象外番組
		- ignore.confに記載された番組
		3. 空ディレクトリ
		- 隠しファイルのみのディレクトリを含む

		処理の流れ:
		1. 一時ファイルの削除
		1.1 ログディレクトリのクリーンアップ
		1.2 作業ディレクトリのクリーンアップ
		1.3 ダウンロードディレクトリのクリーンアップ
		1.4 保存先ディレクトリのクリーンアップ（設定時）
		2. 対象外番組の削除
		2.1 ignore.confの読み込み
		2.2 対象ディレクトリの特定
		2.3 並列処理による削除
		3. 空ディレクトリの削除
		3.1 空ディレクトリの特定
		3.2 並列処理による削除

	.EXAMPLE
		# 通常モードで実行
		.\delete_trash.ps1

		# GUIモードで実行
		.\delete_trash.ps1 gui

	.OUTPUTS
		System.Void
		このスクリプトは以下の出力を行います：
		- コンソールへの進捗状況の表示
		- トースト通知による進捗状況の表示
		- エラー発生時のエラーメッセージ
		- 処理完了時のサマリー情報
		- 削除されたファイルとディレクトリの一覧
#>

Set-StrictMode -Version Latest
$script:guiMode = if ($args) { [String]$args[0] } else { '' }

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

#======================================================================
# 1/3古いログと、ダウンロードの途中で残ったファイルを削除
Write-Output ('')
Write-Output ($script:msg.LongBoldBorder)
Write-Output ($script:msg.DeleteTrashFiles)

$toastShowParams = @{
	Text1      = $script:msg.DeleteTrashes
	Text2      = $script:msg.DeleteTrashesStep1
	WorkDetail = ''
	Tag        = $script:appName
	Silent     = $false
	Group      = 'Delete'
}
Show-ProgressToast @toastShowParams

if ($script:cleanupDownloadBaseDir -and $script:cleanupSaveBaseDir ) { $totalCleanupSteps = 4 }
elseif ($script:cleanupDownloadBaseDir -or $script:cleanupSaveBaseDir ) { $totalCleanupSteps = 3 }
else { $totalCleanupSteps = 2 }

# 1日以上前のログファイル・ロックファイルを削除
$toastUpdateParams = @{
	Title     = $script:logDir
	Rate      = [Float]( 1 / $totalCleanupSteps )
	LeftText  = ''
	RightText = ''
	Tag       = $script:appName
	Group     = 'Delete'
}
Update-ProgressToast @toastUpdateParams
$getChildItemParams = @{
	Path        = $script:logDir
	Include     = @('ffmpeg_error_*.log', 'ffmpeg_err_*.log', 'ytdl_out_*.log', 'ytdl_err_*.log')
	File        = $true
	Recurse     = $true
	ErrorAction = 'SilentlyContinue'
}
Get-ChildItem @getChildItemParams -ErrorAction SilentlyContinue | Remove-File -DelPeriod 1
# 残す日数(execLogRetentionDays)を過ぎた実行ログを削除
# * 処理を始めるときにも削除しているが、連続実行を止めずに続けると、始めるときの削除が行われないため、ここでも削除する
Remove-OldExecLog

# 前に退避したもののうち、残す日数を過ぎたものを削除
$cleanupDirs = @($script:downloadWorkDir, $script:downloadBaseDir) + @(if ($script:saveBaseDir) { $script:saveBaseDirArray })
if ([Int]$script:trashRetentionDays -gt 0) { Write-Output ($script:msg.TrashRetention -f $script:trashRetentionDays, $script:trashDirName) }
Remove-ExpiredTrash -BaseDir $cleanupDirs

# ダウンロードが中断したときに残るファイルの名前
$trashFileNames = @('*.ytdl', '*.jpg', '*.webp', '*.srt', '*.vtt', '*.part*', '*.m4a-Frag*',
	'*.live_chat.json', '*.temp.mp4', '*.temp.ts', '*.mp4-Frag*', '*.ts-Frag*')

# 作業ディレクトリ
$toastUpdateParams.Title = $script:downloadWorkDir
$toastUpdateParams.Rate = [Float]( 2 / $totalCleanupSteps )
Update-ProgressToast @toastUpdateParams
# リネームに失敗したファイルを削除
Write-Output ($script:msg.DeleteFilesFailedToDownload)
Remove-UnMovedTempFile
$workDirParams = @{
	LiteralPath = $script:downloadWorkDir
	Include     = $trashFileNames
	File        = $true
	Recurse     = $true
}
Get-ChildItem @workDirParams -ErrorAction SilentlyContinue | Remove-LeftoverFile -BaseDir $script:downloadWorkDir

# ダウンロード先
$toastUpdateParams.Title = $script:downloadBaseDir
$toastUpdateParams.Rate = [Float]([Math]::Min(3 / $totalCleanupSteps, 1))	# * 進捗率は1が上限
Update-ProgressToast @toastUpdateParams
# リネームに失敗したファイルを削除
Remove-UnRenamedTempFile
if ($script:cleanupDownloadBaseDir) {
	$downloadDirParams = @{
		LiteralPath = $script:downloadBaseDir
		Include     = $trashFileNames
		File        = $true
		Recurse     = $true
		ErrorAction = 'SilentlyContinue'
	}
	# * 番組と一緒に保存した字幕ファイルは、残す
	Get-ChildItem @downloadDirParams -ErrorAction SilentlyContinue | Where-Object { !(Test-SubtitleFileHasVideo -Path $_.FullName) } | Remove-LeftoverFile -BaseDir $script:downloadBaseDir
}

# 移動先
$toastUpdateParams.Title = $script:saveBaseDir
$toastUpdateParams.Rate = 1
Update-ProgressToast @toastUpdateParams
if ($script:cleanupSaveBaseDir -and $script:saveBaseDir) {
	# * 移動先が1つのときは$script:saveBaseDirArrayが配列ではなく文字列になるため、@()で包んで列挙する
	foreach ($saveDir in @($script:saveBaseDirArray)) {
		$saveDirParams = @{
			LiteralPath = $saveDir
			Include     = $trashFileNames
			File        = $true
			Recurse     = $true
		}
		Get-ChildItem @saveDirParams | Where-Object { !(Test-SubtitleFileHasVideo -Path $_.FullName) } | Remove-LeftoverFile -BaseDir $saveDir
	}
}

#======================================================================
# 2/3ダウンロード対象外に入っている番組は削除
Write-Output ('')
Write-Output ($script:msg.MediumBoldBorder)
Write-Output ($script:msg.DeleteExcludeFiles)

$toastShowParams.Text2 = $script:msg.DeleteTrashesStep2
Show-ProgressToast @toastShowParams

# 個別ダウンロードが強制モードの場合にはスキップ
if ($script:forceSingleDownload) {
	Write-Warning ($script:msg.DisclaimerForForceDownloadFlag)
} else {
	# ダウンロード先にディレクトリがない場合や、ダウンロード対象外番組が登録されていない場合は、この処理(2/3)だけをスキップ
	# * ここでreturnすると、以降の空ディレクトリの削除(3/3)と完了処理まで実行されなくなる
	$workDirEntities = @(Get-ChildItem -LiteralPath $script:downloadBaseDir | Where-Object { !(Test-TrashPath -Path $_.FullName) })
	$ignoreTitles = @(if ($workDirEntities.Count -ne 0) { Read-IgnoreList })
	$ignoreDirs = New-Object System.Collections.Generic.List[Object]

	if ($ignoreTitles.Count -ne 0) {
		# 削除対象の特定(Test-IgnoreMatchを行数 x フォルダ数回呼ぶと数分かかるため、一括判定する)
		$matchResult = Find-IgnoreMatchedIndex -Name $workDirEntities.Name -IgnoreTitle $ignoreTitles
		foreach ($i in $matchResult.Index) { $ignoreDirs.Add($workDirEntities[$i]) }
		# 使用した番組のリスト並べ替えは、タイトルごとに1回だけ行う
		foreach ($usedTitle in $matchResult.UsedTitle) { Update-IgnoreList $usedTitle }
	}

	Remove-DirectoryWithProgress -Directory $ignoreDirs -FailureMessage $script:msg.FileCannotBeDeleted -ToastGroup 'Delete' -NameOnly -TrashBaseDir $script:downloadBaseDir
}

#======================================================================
# 3/3空ディレクトリと隠しファイルしか入っていないディレクトリを一気に削除
Write-Output ('')
Write-Output ($script:msg.MediumBoldBorder)
if ($script:emptyDownloadBaseDir) {
	Write-Output ($script:msg.DeleteEmptyDirs)
	$toastShowParams.Text2 = $script:msg.DeleteTrashesStep3
	Show-ProgressToast @toastShowParams
	Remove-EmptyDownloadDirectory -ToastGroup 'Delete'
} else { Write-Output ($script:msg.DeleteEmptyDirsSkipped) }

$toastUpdateParams.Title = $script:msg.DeleteTrash
$toastUpdateParams.Rate = 1
$toastUpdateParams.LeftText = ''
$toastUpdateParams.RightText = $script:msg.Completed
Update-ProgressToast @toastUpdateParams

Remove-Variable -Name args, toastShowParams, toastUpdateParams, saveDir, workDirEntities, ignoreTitles, ignoreDirs, matchResult, usedTitle, trashFileNames, cleanupDirs -ErrorAction SilentlyContinue

Invoke-GarbageCollection

Write-Output ('')
Write-Output ($script:msg.LongBoldBorder)
Write-Output ($script:msg.DeleteTrashCompleted)
Write-Output ($script:msg.ProcessEndedAt -f (Get-TimeStamp))
Write-Output ($script:msg.LongBoldBorder)
