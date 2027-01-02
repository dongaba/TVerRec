###################################################################################
#
#		番組移動処理スクリプト
#
###################################################################################
<#
	.SYNOPSIS
		TVerRecでダウンロードした番組を指定のディレクトリに移動するスクリプト

	.DESCRIPTION
		ダウンロードした番組を指定の保存先ディレクトリに移動し、空のディレクトリを削除します。
		保存先($script:namedSaveDir)を選んだキーワードの番組は、先に、その保存先に移動します。
		以下の処理を順番に実行します：
		1. 移動先ディレクトリの一覧取得
		2. ダウンロードディレクトリの一覧取得
		3. 番組ファイルの移動
		4. 空ディレクトリの削除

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
		- 保存先ディレクトリが設定されている必要があります
		- 十分なディスク容量が必要です
		- インターネット接続が必要です

		処理の流れ:
		1. 移動先ディレクトリの処理
		1.1 保存先ディレクトリ配下のディレクトリ一覧を取得
		1.2 ジャンクションやシンボリックリンクを解決
		2. ダウンロードディレクトリの処理
		2.1 動画ファイルを含むディレクトリを特定
		2.2 移動先ディレクトリと名前が一致するものを抽出
		2.3 移動先に同名のディレクトリが複数ある場合は、番組のジャンルで移動先を選択
		3. ファイル移動の処理
		3.1 同名ディレクトリ間でファイルを移動
		3.2 エラー発生時は警告を表示
		4. クリーンアップ処理
		4.1 空ディレクトリを特定
		4.2 並列処理による空ディレクトリの削除

	.EXAMPLE
		# 通常モードで実行
		.\move_video.ps1

		# GUIモードで実行
		.\move_video.ps1 gui

	.OUTPUTS
		System.Void
		このスクリプトは以下の出力を行います：
		- コンソールへの進捗状況の表示
		- トースト通知による進捗状況の表示
		- エラー発生時のエラーメッセージ
		- 処理完了時のサマリー情報
		- 移動したファイルの一覧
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
Suspend-Process

#======================================================================
# 1/3移動先ディレクトリを起点として、配下のディレクトリを取得
$namedSaveDirs = @(@(Get-NamedSaveDir).ForEach({ $_.Path }))
$toastShowParams = @{
	Text1      = $script:msg.MoveVideos
	Text2      = if ($script:saveBaseDir -or $namedSaveDirs) { $script:msg.MoveVideosStep1 } else { $script:msg.MoveVideosSkipped }
	WorkDetail = ''
	Tag        = $script:appName
	Silent     = $false
	Group      = 'Move'
}
Show-ProgressToast @toastShowParams

# 保存先を選んだキーワードの番組を、その保存先に移動
# * 保存先に接続できないなどで残した番組は、いつもの移動先に移動しないように覚えておく
$heldPaths = [System.Collections.Generic.HashSet[String]]::new([StringComparer]::OrdinalIgnoreCase)
if ($namedSaveDirs) {
	Write-Output ('')
	Write-Output ($script:msg.MediumBoldBorder)
	Write-Output ($script:msg.MovingVideosToNamedDir)
	Move-VideoToNamedDir -HeldPath $heldPaths
}

if ($script:saveBaseDir -or !$namedSaveDirs) {
	Write-Output ('')
	Write-Output ($script:msg.MediumBoldBorder)
	if ($script:saveBaseDir) { Write-Output ($script:msg.ListUpDestinationDirs) }
	else { Write-Output ($script:msg.MoveVideosSkipped) }
}

#----------------------------------------------------------------------
# プラットフォームに応じたディレクトリ一覧を取得
#----------------------------------------------------------------------
function Get-DirectoriesWithPlatformCheck {
	<#
		.SYNOPSIS
			指定したパス配下のディレクトリを、サブディレクトリを含めてすべて取得します。

		.DESCRIPTION
			Windowsでは、PowerShellがジャンクションを展開できないため、cmd.exeのdirコマンドでジャンクションを解決して取得します。
			Linux/Macでは、findコマンドで取得します。

		.PARAMETER Paths
			検索するディレクトリのパスを配列で指定します。

		.OUTPUTS
			[Collections.Generic.List[String]]
			取得したディレクトリのフルパスの一覧。

		.EXAMPLE
			$dirs = Get-DirectoriesWithPlatformCheck -Paths @($script:downloadBaseDir)
	#>
	Param ([String[]]$Paths)
	$results = New-Object System.Collections.Generic.List[String]
	if ($IsWindows) {
		# PowerShellではジャンクションの展開ができないので、cmd.exeを使ってジャンクションを解決する
		foreach ($path in $Paths) {
			$dirCmd = "dir `"$path`" /s /b /a:d"
			$resultTemp = [String[]](& cmd /c $dirCmd)
			if ($resultTemp) { $results.AddRange($resultTemp ) }
		}
	} else {
		# 念の為、Linux/Macでもfindを使う
		foreach ($path in $Paths) {
			# * シェルを通すと、パスの中の「$」などが展開されてしまうため、findを直接呼ぶ。「-H」は、指定したパス自体がシンボリックリンクの場合に、リンク先を調べる指定
			$resultTemp = [String[]](& find -H $path -type d)
			if ($resultTemp) { $results.AddRange($resultTemp ) }
		}
	}
	return $results
}

# 移動先ディレクトリ配下のディレクトリ一覧
# * 同名のフォルダが複数ある場合もすべて保持する(キー: フォルダ名、値: パスの配列)
$moveToPathsHash = @{}
if ($script:saveBaseDir) {
	$script:saveBaseDirArray = @($script:saveBaseDir.Split(';').Trim().Where({ $_ }))
	$saveBaseDirs = @(@(Get-DirectoriesWithPlatformCheck -Paths $script:saveBaseDirArray).Where({ !(Test-TrashPath -Path $_) }))
	$moveToPathsHash = Group-DirectoryPathByLeaf -Path @($saveBaseDirs)
}

# ダウンロードディレクトリ配下のディレクトリ一覧
$moveFromPathsHash = @{}
if ($script:saveBaseDir) {
	Write-Output ('')
	Write-Output ($script:msg.MediumBoldBorder)
	Write-Output ($script:msg.ListUpSourceDirs)
	$moveFromFiles = @(Get-ChildItem -LiteralPath $script:downloadBaseDir -Include @('*.mp4', '*.ts') -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object { !(Test-TrashPath -Path $_.FullName) })
	# * 保存先がダウンロード先の中にあるときに、移動済みの番組を、いつもの移動先に移動しない
	if ($namedSaveDirs) { $moveFromFiles = @($moveFromFiles.Where({ !(Test-PathInDirectory -Path $_.FullName -Directory $namedSaveDirs) })) }
	$moveFromPathsHash = Group-DirectoryPathByLeaf -Path @($moveFromFiles.ForEach({ $_.Directory.FullName }))
}

# 移動先ディレクトリとダウンロードディレクトリの一致を抽出
if ($script:saveBaseDir) {
	Write-Output ('')
	Write-Output ($script:msg.MediumBoldBorder)
	Write-Output ($script:msg.MatchingTargetAndSource)
}
if ($moveToPathsHash.Count -gt 0) {
	$moveDirs = New-Object System.Collections.Generic.List[Object]
	# * Compare-Objectは、「Ⅱ」と「II」のような見た目の似た別の文字を同じとみなすため、使わない
	foreach ($dirName in $moveToPathsHash.Keys) { if ($moveFromPathsHash.ContainsKey($dirName)) { $moveDirs.Add($dirName) } }
} else { $moveDirs = $null }

#======================================================================
# 2/3移動先ディレクトリと同名のディレクトリ配下の番組を移動
if ($script:saveBaseDir) {
	Write-Output ('')
	Write-Output ($script:msg.MediumBoldBorder)
	Write-Output ($script:msg.MovingVideos)

	$toastShowParams.Text2 = $script:msg.MoveVideosStep2
	Show-ProgressToast @toastShowParams
}

#----------------------------------------------------------------------
$totalStartTime = Get-Date
if ($moveDirs) {
	$moveGenreRules = @(ConvertFrom-GenreMoveSetting -Setting $script:moveDirByGenre)
	$dirNum = 0
	$dirTotal = $moveDirs.Count
	foreach ($dir in $moveDirs) {
		# 処理時間の推計
		$minRemaining = Get-RemainingTimeText -StartTime $totalStartTime -Current $dirNum -Total $dirTotal
		$progressRate = [Float]($dirNum / $dirTotal)
		$dirNum++

		$toastUpdateParams = @{
			Title     = $dir
			Rate      = $progressRate
			LeftText  = ('{0}/{1}' -f $dirNum, $dirTotal)
			RightText = $minRemaining
			Tag       = $script:appName
			Group     = 'Move'
		}
		Update-ProgressToast @toastUpdateParams

		$moveFromPaths = @($moveFromPathsHash[$dir])
		$moveToPaths = @($moveToPathsHash[$dir])

		# 同名ディレクトリが存在する場合は配下のファイルを移動(移動元に同名のフォルダが複数ある場合はすべて対象)
		# * 移動先に同名のフォルダが複数ある場合は、番組のジャンルで移動先を選ぶ。選べない番組は、どれに移動すべきか判断できないため移動しない
		$moveGroups = @(Get-MoveFileGroup -SourceDir $moveFromPaths -DestinationDir $moveToPaths -Rule $moveGenreRules)
		if ($moveGroups.Where({ !$_.Destination })) { Write-Warning ($script:msg.MoveDestAmbiguous -f $dir, ($moveToPaths -join ' , ')) }
		foreach ($moveGroup in $moveGroups.Where({ $_.Destination })) {
			$moveFromPath = $moveGroup.Source
			$moveToPath = $moveGroup.Destination
			# * 移動先がダウンロード先の中にあると、移動済みの番組も移動元として見つかる。同じフォルダへの移動は不要で、「別名で保存」の設定では実行のたびに名前が変わってしまう
			if ([String]::Equals($moveFromPath, $moveToPath, $(if ($IsLinux) { 'Ordinal' } else { 'OrdinalIgnoreCase' }))) { continue }
			if ((Test-Path -LiteralPath $moveFromPath) -and (Test-Path -LiteralPath $moveToPath)) {
				Write-Output ('　{0}\* -> {1}' -f $moveFromPath, $moveToPath)
				foreach ($moveFile in $moveGroup.Files) {
					if ($heldPaths.Contains($moveFile.FullName)) { continue }
					try {
						$moveResult = Move-VideoFileToDestination -Path $moveFile.FullName -DestinationDir $moveToPath -ConflictAction $script:moveConflictAction -DeleteSubtitleLess:([Boolean]$script:deleteSubtitleLessOnMove)
						Show-MoveResult -Result $moveResult -Name $moveFile.Name
					} catch { Write-Warning ($script:msg.MoveFileFailed -f $moveFile.FullName) }
				}
			} else { Write-Warning ($script:msg.MoveFileNotAccessible -f $moveFromPath) }
		}
	}
}
#----------------------------------------------------------------------

#======================================================================
# 3/3空ディレクトリと隠しファイルしか入っていないディレクトリを一気に削除
Write-Output ('')
Write-Output ($script:msg.MediumBoldBorder)
if ($script:emptyDownloadBaseDir) {
	Write-Output ($script:msg.DeleteEmptyDirs)
	$toastShowParams.Text2 = $script:msg.MoveVideosStep3
	Show-ProgressToast @toastShowParams
	Remove-EmptyDownloadDirectory -ToastGroup 'Move'
} else { Write-Output ($script:msg.DeleteEmptyDirsSkipped) }

$toastUpdateParams = @{
	Title     = $script:msg.MoveVideo
	Rate      = 1
	LeftText  = ''
	RightText = $script:msg.Completed
	Tag       = $script:appName
	Group     = 'Move'
}
Update-ProgressToast @toastUpdateParams

Remove-Variable -Name args, toastShowParams, moveToPathsHash, moveFromPathsHash, moveDirs, moveDir, dirName, totalStartTime, dirNum, dirTotal, dir, minRemaining, progressRate, toastUpdateParams, targetFolderName, moveFromPath, moveToPath, moveFromPaths, moveToPaths, moveFromFiles, saveBaseDirs, moveGenreRules, moveGroups, moveGroup, moveFile, moveResult, namedSaveDirs, heldPaths -ErrorAction SilentlyContinue

Invoke-GarbageCollection

Write-Output ('')
Write-Output ($script:msg.LongBoldBorder)
Write-Output ($script:msg.MoveVideoCompleted)
Write-Output ($script:msg.ProcessEndedAt -f (Get-TimeStamp))
Write-Output ($script:msg.LongBoldBorder)
