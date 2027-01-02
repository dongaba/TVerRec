###################################################################################
#
#		リストダウンロード処理スクリプト
#
###################################################################################
<#
	.SYNOPSIS
		TVerRecのダウンロードリストから番組をダウンロードするスクリプト

	.DESCRIPTION
		list.csvに記載された番組URLを順次ダウンロードします。
		以下の処理を順番に実行します：
		1. ダウンロードリストの読み込み
		2. ダウンロード履歴との照合
		3. 番組の一括ダウンロード
		4. 一時ファイルの削除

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
		- list.csvにダウンロードしたい番組のURLが記載されている必要があります
		- 十分なディスク容量が必要です
		- インターネット接続が必要です
		- TVerのアカウントが必要な場合があります

		処理の流れ:
		1. 初期設定
		1.1 環境チェック
		1.2 トークンの取得
		2. ダウンロードリストの処理
		2.1 リストファイルの読み込み
		2.2 ダウンロード履歴との照合
		2.3 ダウンロード対象の特定
		3. ダウンロード処理
		3.1 空き容量のチェック
		3.2 並列ダウンロードの制御
		3.3 個別番組のダウンロード
		4. 後処理
		4.1 ダウンロード完了の待機
		4.2 一時ファイルの削除

	.EXAMPLE
		# 通常モードで実行
		.\download_list.ps1

		# GUIモードで実行
		.\download_list.ps1 gui

	.OUTPUTS
		System.Void
		このスクリプトは以下の出力を行います：
		- コンソールへの進捗状況の表示
		- トースト通知による進捗状況の表示
		- エラー発生時のエラーメッセージ
		- 処理完了時のサマリー情報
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
#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
try {
	# 必須ファイルのチェックとトークンの取得
	Invoke-RequiredFileCheck
	Write-Output ($script:msg.ProcessStartedAt -f (Get-TimeStamp))
	Suspend-Process
	Get-Token

	# ダウンロードリストを読み込み
	$resultLinks = @(Get-LinkFromDownloadList)
	if ($script:endedEpisodeCount -gt 0) { Write-Output ($script:msg.EndedEpisodeSkipped -f $script:endedEpisodeCount) }
	$resultLinks = $resultLinks -ne ''
	if ($resultLinks.Count -eq 0) { Write-Warning ($script:msg.DownloadListZero) }

	# 履歴チェックと重複排除
	if ($resultLinks.Count -ne 0) { $episodeIDs, $processedCount = Invoke-HistoryMatchCheck $resultLinks }
	else { $episodeIDs = @() ; $processedCount = 0 }
	$videoTotal = $episodeIDs.Count
	Write-Output ('')
	if ($videoTotal -eq 0) { Write-Output ($script:msg.VideoCountWhenZero -f $videoTotal, $processedCount) }
	else { Write-Output ($script:msg.VideoCountNonZero -f $videoTotal, $processedCount) }

	$totalStartTime = Get-Date

	$toastShowParams = @{
		Text1      = $script:msg.ListDownloading
		Text2      = $script:msg.ExtractAndDownloadVideoFromLists
		WorkDetail = $script:msg.Loading
		Tag        = $script:appName
		Silent     = $false
		Group      = 'List'
	}
	Show-ProgressToast @toastShowParams

	# ジョブを管理
	# スクリプト終了時にジョブを停止
	Register-JobCleanup

	# 配信終了が近いものから順にダウンロード(終了日時はまとめて並列取得し、ダウンロード時にも再利用する)
	$episodeIDs = @(Get-EpisodeIDSortedByEndAt -EpisodeIDs @($episodeIDs) -FetchUnknown)
	Invoke-EpisodeDownload -EpisodeID $episodeIDs -Keyword $script:msg.KeywordForListDownload -DestinationMap (Get-ListDestination) -StartTime $totalStartTime -ToastTitle $script:msg.ListDownloading -ToastGroup 'List'

	$toastUpdateParams = @{
		Title     = $script:msg.ListDownloading
		Rate      = '1'
		LeftText  = ''
		RightText = $script:msg.Completed
		Tag       = $script:appName
		Group     = 'List'
	}
	Update-ProgressToast @toastUpdateParams

	Write-Output ('')
	Write-Output ($script:msg.LongBoldBorder)
	Write-Output ($script:msg.ListDownloadCompleted)
	Write-Output ($script:msg.ProcessEndedAt -f (Get-TimeStamp))
	Write-Output ($script:msg.LongBoldBorder)
} catch {
	# 直し方つきのエラーは、throwで表示されるメッセージだけで対処できるため、スタックトレースを表示しない
	if (!(Test-GuidedError $_)) {
		Write-Error "Error occurred: $($_.Exception.Message)"
		Write-Error "Stack trace: $($_.ScriptStackTrace)"
	}
	throw
} finally {
	# 変数のクリーンアップ
	Remove-Variable -Name args, resultLinks, episodeIDs, processedCount, videoTotal, totalStartTime, toastShowParams, toastUpdateParams -ErrorAction SilentlyContinue

	# ガベージコレクション
	Invoke-GarbageCollection
}
