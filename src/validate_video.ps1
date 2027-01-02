###################################################################################
#
#		番組整合性チェック処理スクリプト
#
###################################################################################
<#
	.SYNOPSIS
		TVerRecでダウンロードした番組の整合性をチェックするスクリプト

	.DESCRIPTION
		ダウンロードした番組ファイルの整合性チェックとダウンロード履歴の管理を行います。
		以下の処理を順番に実行します：
		1. ダウンロード履歴のクリーンアップ
		2. 古い履歴レコードの削除
		3. 重複レコードの削除
		4. 番組ファイルの整合性チェック
		5. 未検証ファイルの再チェック
		検証の途中で止まって「チェック中」のまま残っている番組は、検証を始めてから6時間が過ぎると、もう一度検証します。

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
		- ffmpegがインストールされている必要があります
		- ダウンロード履歴ファイルが存在する必要があります
		- 十分なディスク容量が必要です
		- インターネット接続が必要です

		処理の流れ:
		1. 履歴ファイルの管理
		1.1 破損レコードの削除
		1.2 古いレコードの削除（設定された保持期間に基づく）
		1.3 重複レコードの削除
		2. 整合性チェック
		2.1 未検証ファイルの特定
		2.2 ffmpegによる動画ファイルの検証
		2.3 検証結果の記録
		3. 再検証処理
		3.1 検証中断ファイルの状態リセット
		3.2 未検証ファイルの再チェック
		4. 最終クリーンアップ
		4.1 履歴ファイルの最適化
		4.2 結果の確認

		検証内容:
		- 動画ファイルの存在確認
		- ffmpegによる動画ファイルのデコード確認
		- ファイルサイズの確認
		- 動画の再生時間確認

	.EXAMPLE
		# 通常モードで実行
		.\validate_video.ps1

		# GUIモードで実行
		.\validate_video.ps1 gui

	.OUTPUTS
		System.Void
		このスクリプトは以下の出力を行います：
		- コンソールへの進捗状況の表示
		- トースト通知による進捗状況の表示
		- エラー発生時のエラーメッセージ
		- 処理完了時のサマリー情報
		- 検証結果の詳細レポート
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
# ダウンロード履歴ファイルのクリーンアップ
Write-Output ('')
Write-Output ($script:msg.MediumBoldBorder)
Write-Output ($script:msg.DeleteCorruptedRecords)

$toastShowParams = @{
	Text1      = $script:msg.CheckingIntegrity
	Text2      = $script:msg.IntegrityCheckStep1
	WorkDetail = ''
	Tag        = $script:appName
	Silent     = $false
	Group      = 'Validate'
}
Show-ProgressToast @toastShowParams

# ダウンロード履歴の破損レコード削除
Optimize-HistoryFile

Write-Output ('')
Write-Output ($script:msg.MediumBoldBorder)
Write-Output ($script:msg.DeleteOldRecords)

$toastShowParams.Text2 = ($script:msg.IntegrityCheckStep2 -f $script:histRetentionPeriod)
Show-ProgressToast @toastShowParams

# 指定日以上前に処理したものはダウンロード履歴から削除
Limit-HistoryFile -RetentionPeriod $script:histRetentionPeriod

Write-Output ('')
Write-Output ($script:msg.MediumBoldBorder)
Write-Output ($script:msg.RemoveDuplicates)

$toastShowParams.Text2 = $script:msg.IntegrityCheckStep3
Show-ProgressToast @toastShowParams

# ダウンロード履歴の重複削除
Repair-HistoryFile

if ($script:disableValidation) { Write-Warning ($script:msg.DisclaimerForNotValidating) ; Write-Output ($script:msg.ProcessEndedAt -f (Get-TimeStamp)) ; exit 0 }

#======================================================================
# 前回までの検証の途中で止まった番組を、検証の対象に戻す
Reset-StalledValidation

#======================================================================
# 未検証のファイルが0になるまでループ
if (Test-Path -LiteralPath $script:histFilePath -PathType Leaf) {
	# videoPageごとに最新のdownloadDateを持つレコードを取得
	$latestHists = Get-LatestHistory
	# videoValidatedが「0:未チェック」のものをカウント
	$videoNotValidatedNum = ($latestHists.Where({ ($_.videoPath -ne '-- IGNORED --') -and ($_.videoValidated -eq '0') })).Count
} else { $videoNotValidatedNum = 0 }

$validationAborted = $false
# この実行でチェックを試みた番組(同じ番組を、同じ実行の中で繰り返しチェックしないために記録する)
# * チェックNGなのに削除できなかった番組は「0:未チェック」に戻すため、記録しないと未チェックが0件にならず、処理が終わらなくなる(次回の実行で再チェックする)
$attemptedVideoPages = [System.Collections.Generic.HashSet[String]]::new()
while ($videoNotValidatedNum -ne 0) {
	#======================================================================
	# ダウンロード履歴から番組チェックが終わっていないものを読み込み
	Write-Output ('')
	Write-Output ($script:msg.MediumBoldBorder)
	Write-Output ($script:msg.IntegrityCheck)

	$latestHists = Get-LatestHistory
	$videoHists = @(Select-UnvalidatedHistory -Hist $latestHists -ExcludeVideoPage $attemptedVideoPages)

	# ファイルが存在しない番組はffprobe/ffmpegで検証せず、まとめて「3:チェック失敗」にする
	$videoHists = @(Update-MissingVideoHistory -VideoHists @($videoHists))

	if (($null -eq $videoHists) -or ($videoHists.Count -eq 0)) {
		# チェックする番組なし
		Write-Output ($script:msg.AllValidated)
		Write-Output ('')
	} else {
		# ダウンロードファイルをチェック
		$validateTotal = 0
		$validateTotal = $videoHists.Count
		# ffmpegのデコードオプションの設定
		if ($script:forceSoftwareDecodeFlag) { $decodeOption = '' }
		else {
			if ($script:ffmpegDecodeOption) {
				Write-Output ($script:msg.MediumBoldBorder)
				Write-Output ($script:msg.NotifyFfmpegOptions1)
				Write-Output ('　　　{0}' -f $ffmpegDecodeOption)
				Write-Output ($script:msg.NotifyFfmpegOptions2)
				Write-Output ($script:msg.NotifyFfmpegOptions3)
				Write-Output ($script:msg.NotifyFfmpegOptions4)
				Write-Output ($script:msg.MediumBoldBorder)
			}
			$decodeOption = $script:ffmpegDecodeOption
		}

		$toastShowParams.Text2 = $script:msg.IntegrityCheckStep4
		$toastShowParams.WorkDetail = $script:msg.CalculatingRemainingTime
		Show-ProgressToast @toastShowParams

		#----------------------------------------------------------------------
		$totalStartTime = Get-Date
		$validateNum = 0
		foreach ($videoHist in $videoHists) {
			# 処理時間の推計
			$minRemaining = Get-RemainingTimeText -StartTime $totalStartTime -Current $validateNum -Total $validateTotal
			$progressRate = [Float]($validateNum / $validateTotal)
			$validateNum++

			$toastUpdateParams = @{
				Title     = $videoHist.videoName
				Rate      = $progressRate
				LeftText  = ('{0}/{1}' -f $validateNum, $validateTotal)
				RightText = $minRemaining
				Tag       = $script:appName
				Group     = 'Validate'
			}
			Update-ProgressToast @toastUpdateParams

			if (!(Test-Path -LiteralPath $script:downloadBaseDir -PathType Container)) { throw ($script:msg.DownloadDirNotAccessible) }
			# 番組の整合性チェック
			Write-Output ('{0}/{1} - {2}' -f $validateNum, $validateTotal, $videoHist.videoPath)
			# 埋め込み字幕の「0秒字幕」を修復(整合性チェック前に実施)
			if ($script:embedSubtitle -and ($videoHist.videoPath -like '*.mp4')) {
				if (Repair-SubtitleTiming -VideoPath (Resolve-ExistingPath -Path (Join-Path (Convert-Path -LiteralPath $script:downloadBaseDir) $videoHist.videoPath))) { Write-Output ($script:msg.SubtitleTimingRepaired) }
			}
			# 番組の隣に保存した字幕ファイルの「0秒字幕」も修復
			if ($script:saveSubtitleFile) { Repair-SubtitleFile -VideoPath (Resolve-ExistingPath -Path (Join-Path (Convert-Path -LiteralPath $script:downloadBaseDir) $videoHist.videoPath)) | Out-Null }
			# 字幕ありと記録されているが実際には字幕が含まれていない場合(ダウンロードの失敗など)は、字幕なしに訂正して次回以降の再確認の対象にする
			# * 字幕の追加で再ダウンロード済み(2)の番組は、訂正しない(訂正すると、字幕が入らない番組を、毎回再ダウンロードし続けてしまう)
			if ((Test-SubtitleTrackingEnabled) -and $videoHist.PSObject.Properties['subtitle'] -and ($videoHist.subtitle -eq '1') -and ($videoHist.videoPath -like '*.mp4')) {
				if ((Test-VideoFileHasSubtitle -VideoPath (Resolve-ExistingPath -Path (Join-Path (Convert-Path -LiteralPath $script:downloadBaseDir) $videoHist.videoPath))) -eq $false) { Set-HistorySubtitleStatus -VideoHist $videoHist -Status '0' }
			}
			$attemptedVideoPages.Add([String]$videoHist.videoPage) | Out-Null
			try { Invoke-IntegrityCheck -VideoHist $videoHist -DecodeOption $decodeOption }
			catch {
				# ffprobe/ffmpegを起動できない場合は、残りの番組も検証できないため中断する(番組ファイルは削除しない)
				if ($_.FullyQualifiedErrorId -like 'TVerRecValidationToolUnavailable*') {
					Write-Warning $_.Exception.Message
					$validationAborted = $true
					break
				}
				throw
			}
			Suspend-Process
			Start-Sleep -Seconds 1
		}
		#----------------------------------------------------------------------
	}

	#======================================================================
	# ダウンロード履歴から整合性検証が終わっていないもののステータスを初期化
	Write-Output ('')
	Write-Output ($script:msg.MediumBoldBorder)
	Write-Output ($script:msg.ClearValidationStatus)

	$toastShowParams.Text2 = $script:msg.IntegrityCheckStep5
	$toastShowParams.WorkDetail = ''
	Show-ProgressToast @toastShowParams

	if (Test-Path -LiteralPath $script:histFilePath -PathType Leaf) {
		# videoPageごとに最新のdownloadDateを持つレコードを取得
		$latestHists = Get-LatestHistory
		# videoValidatedが「2:チェック中」のものをフィルタリングして、「0:未チェック」のレコード追加
		$newRecords = $latestHists.Where({ $_.videoValidated -eq '2' }).ForEach({
				$_.videoValidated = '0'
				$_.downloadDate = Get-TimeStamp
				$_
			})
		Wait-FileLock $script:histLockFilePath
		try { $newRecords | Add-CsvRecordWithRetry -Path $script:histFilePath ; Start-Sleep -Seconds 1 }
		catch { throw ($script:msg.UpdateFailed -f $script:msg.HistFile) }
		finally { Unlock-File $script:histLockFilePath | Out-Null }
		# videoPageごとに最新のdownloadDateを持つレコードを取得
		$latestHists = Get-LatestHistory
		# videoValidatedが「0:未チェック」のものをカウント(この実行でチェックを試みた番組は数えない)
		$videoNotValidatedNum = @(Select-UnvalidatedHistory -Hist $latestHists -ExcludeVideoPage $attemptedVideoPages).Count
	} else { $videoNotValidatedNum = 0 }
	# ffprobe/ffmpegを起動できずに中断した場合は、未チェックの番組が残っていても繰り返さない(次回の実行で再検証する)
	if ($validationAborted) { break }
}

# ダウンロード履歴の重複削除
Repair-HistoryFile

#======================================================================
# 完了処理
$toastUpdateParams = @{
	Title     = $script:msg.ValidateVideo
	Rate      = '1'
	LeftText  = ''
	RightText = $script:msg.Completed
	Tag       = $script:appName
	Group     = 'Validate'
}
Update-ProgressToast @toastUpdateParams

Remove-Variable -Name args, toastShowParams, videoNotValidatedNum, videoHists, videoHist, uncheckedVideo, validateTotal, decodeOption, totalStartTime, validateNum, minRemaining, progressRate, toastUpdateParams, attemptedVideoPages -ErrorAction SilentlyContinue

Invoke-GarbageCollection

Write-Output ('')
Write-Output ($script:msg.LongBoldBorder)
Write-Output ($script:msg.IntegrityCheckCompleted)
Write-Output ($script:msg.ProcessEndedAt -f (Get-TimeStamp))
Write-Output ($script:msg.LongBoldBorder)
