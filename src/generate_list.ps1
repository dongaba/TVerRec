###################################################################################
#
#		番組リストファイル出力処理スクリプト
#
###################################################################################
<#
	.SYNOPSIS
		TVerRecのダウンロードリストを生成するスクリプト

	.DESCRIPTION
		キーワードリストから番組を検索し、ダウンロードリストを生成します。
		以下の処理を順番に実行します：
		1. キーワードリストの読み込み
		2. 各キーワードでの番組検索
		3. ダウンロード履歴との照合
		4. ダウンロードリストの生成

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
		- keyword.confにキーワードが記載されている必要があります
		- インターネット接続が必要です
		- TVerのアカウントが必要な場合があります

		処理の流れ:
		1. 初期設定
		1.1 環境チェック
		1.2 キーワードリストの読み込み
		1.3 トークンの取得
		2. キーワード処理
		2.1 各キーワードでの番組検索
		2.2 ダウンロード履歴との照合
		2.3 重複チェック
		3. 並列処理
		3.1 マルチスレッド有効時は処理を分割
		3.2 子プロセスでの番組情報取得
		3.3 結果の統合
		4. リスト生成
		4.1 番組情報の整理
		4.2 ダウンロードリストの出力

	.EXAMPLE
		# 通常モードで実行
		.\generate_list.ps1

		# GUIモードで実行
		.\generate_list.ps1 gui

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

	# キーワードリストの読み込み
	$keywords = @(Read-KeywordList)
	if ($keywords.Count -eq 0) { throw (New-GuidedError -Message $script:msg.KeywordListEmpty -Location $script:keywordFilePath -Fix $script:msg.FixKeywordListEmpty -WikiPage 'ダウンロード対象番組の設定') }
	else { $keywordTotal = $keywords.Count }
	$keywordNum = 0

	# 履歴ファイルと無視リストは最初に1回だけ読み込んで使い回す(キーワードごと・番組ごとの全件読み込みを避けるため)
	# * 他のPCや別の処理が実行中に履歴ファイルを更新した場合は、更新日時とサイズの変化を検知して読み直す
	if ($script:listGenHistoryCheck) {
		$script:histCacheStamp = Get-HistoryFileStamp
		$script:histCache = @(Get-LatestHistory)
	}
	$script:ignoreCache = @(Read-IgnoreList)
	# シリーズ・シーズン・タレントのAPI結果も実行中だけ使い回す
	$script:searchCache = @{}

	# 進捗表示の初期化
	$toastShowParams = @{
		Text1      = $script:msg.ListCreation
		Text2      = $script:msg.ExtractAndCreateListFromKeywords
		WorkDetail = $script:msg.Loading
		Tag        = $script:appName
		Silent     = $false
		Group      = 'ListGen'
	}
	Show-ProgressToast @toastShowParams

	#======================================================================
	# ビデオリンクの収集
	#======================================================================
	$totalStartTime = Get-Date
	$uniqueEpisodeIDs = [System.Collections.Generic.HashSet[string]]::new()
	$videoKeywordMap = @{}

	foreach ($keyword in $keywords) {
		$keywordNum++
		$keyword = Remove-TabSpace($keyword)

		Write-Output ('')
		Write-Output ($script:msg.MediumBoldBorder)
		Write-Output ('{0}' -f $keyword)

		# 進捗情報の更新
		$secElapsed = (Get-Date) - $totalStartTime
		if ($keywordNum -ne 0) {
			$secRemaining = [Int][Math]::Ceiling(($secElapsed.TotalSeconds / $keywordNum) * ($keywordTotal - $keywordNum))
			$minRemaining = ($script:msg.MinRemaining -f ([Int][Math]::Ceiling($secRemaining / 60)))
		} else { $minRemaining = '' }

		$toastUpdateParams = @{
			Title     = (Remove-TabSpace ($keyword))
			Rate      = [Float]($keywordNum / $keywordTotal)
			LeftText  = ('{0}/{1}' -f $keywordNum, $keywordTotal)
			RightText = $minRemaining
			Tag       = $script:appName
			Group     = 'ListGen'
		}
		Update-ProgressToast @toastUpdateParams

		$keyword = Get-ContentWoComment($keyword.Replace('https://tver.jp/', '').Trim())
		$resultLinks = @(Get-VideoLinksFromKeyword $keyword)

		# 履歴チェックと重複排除
		if ($resultLinks.Count -ne 0) {
			if ($script:listGenHistoryCheck) { $episodeIDs, $processedCount = Invoke-HistoryAndListMatchCheck $resultLinks }
			else { $episodeIDs, $processedCount = Invoke-ListMatchCheck $resultLinks }
		} else { $episodeIDs = @() ; $processedCount = 0 }

		$videoCount = $episodeIDs.Count
		Write-Output (Get-VideoCountMessage -EpisodeIDs $episodeIDs -ProcessedCount $processedCount)

		# エピソードごとに抽出元キーワードを対応付け(重複は最初のキーワードを保持)
		foreach ($link in $episodeIDs) { if ($uniqueEpisodeIDs.Add($link)) { $videoKeywordMap[$link] = $keyword } }
	}

	#======================================================================
	# 個々の番組の情報の取得
	#======================================================================
	# 番組情報はAPIの応答待ちが大半のため、並列処理が有効なら同時ダウンロードファイル数ずつ並列で先読みしておき、リストへの追加は順番に行う
	# * 同時アクセス数は、APIへの過剰なアクセスによるBANを避けるため、ダウンロードと同じ同時ダウンロードファイル数に揃える
	$listGenStartTime = Get-Date
	$episodeIDList = @($uniqueEpisodeIDs)
	$videoTotal = $episodeIDList.Count			# * #269
	$prefetchSize = if ($script:enableMultithread) { [Math]::Max([Int]$script:parallelDownloadFileNum, 1) } else { 0 }
	$videoNum = 0
	foreach ($episodeID in $episodeIDList) {
		# 同時ダウンロードファイル数ごとに、次のまとまりの番組情報を並列で先読み
		if ($prefetchSize -and (($videoNum % $prefetchSize) -eq 0)) {
			Request-VideoInfoBatch -episodeIDs $episodeIDList[$videoNum..([Math]::Min($videoNum + $prefetchSize, $videoTotal) - 1)]
		}
		$videoNum++

		# 進捗率の計算
		$secElapsed = (Get-Date) - $listGenStartTime
		if ($videoNum -ne 0) {
			$secRemaining = [Int][Math]::Ceiling(($secElapsed.TotalSeconds / $videoNum) * ($videoTotal - $videoNum))
			$minRemaining = ($script:msg.MinRemaining -f ([Int][Math]::Ceiling($secRemaining / 60)))
		} else { $minRemaining = '' }

		$toastUpdateParams = @{
			Title     = $episodeID
			Rate      = [Float]($videoNum / $videoTotal)
			LeftText  = ('{0}/{1}' -f $videoNum, $videoTotal)
			RightText = $minRemaining
			Tag       = $script:appName
			Group     = 'ListGen'
		}
		Update-ProgressToast @toastUpdateParams

		Write-Output ('　{0}/{1} - {2}' -f $videoNum, $videoTotal, $episodeID)
		# TVer番組ダウンロードのメイン処理
		$keyword = $videoKeywordMap[$episodeID]
		Update-VideoList -Keyword $keyword -EpisodeID $episodeID
	}
	#----------------------------------------------------------------------


	#======================================================================
	# 後処理
	#======================================================================
	$toastUpdateParams = @{
		Title     = $script:msg.ExtractingVideoFromKeywords
		Rate      = 1
		LeftText  = ''
		RightText = $script:msg.Completed
		Tag       = $script:appName
		Group     = 'ListGen'
	}
	Update-ProgressToast @toastUpdateParams

	Write-Output ('')
	Write-Output ($script:msg.LongBoldBorder)
	Write-Output ($script:msg.ListCreationCompleted)
	Write-Output ($script:msg.ProcessEndedAt -f (Get-TimeStamp))
	Write-Output ($script:msg.ListCreationCompletionMessage1)
	Write-Output ($script:msg.ListCreationCompletionMessage2 -f $script:listFilePath)
	Write-Output ($script:msg.LongBoldBorder)
} catch {
	# 直し方つきのエラーは、throwで表示されるメッセージだけで対処できるため、スタックトレースを表示しない
	if (!(Test-GuidedError $_)) {
		Write-Error "Error occurred: $($_.Exception.Message)"
		Write-Error "Stack trace: $($_.ScriptStackTrace)"
	}
	throw
} finally {
	# キャッシュの破棄
	Remove-Variable -Name histCache, histIndex, histCacheStamp, histIdSet, ignoreCache, searchCache -Scope Script -ErrorAction SilentlyContinue
	Clear-VideoInfoPrefetch

	# 変数のクリーンアップ
	Remove-Variable -Name args, keywords, keywordNum, keywordTotal, toastShowParams, totalStartTime, keyword, listLinks, videoLinks, processedCount, videoTotal, secElapsed, secRemaining1, toastUpdateParams, episodeIDList, prefetchSize, videoNum, videoLink -ErrorAction SilentlyContinue

	# ガベージコレクション
	Invoke-GarbageCollection
}
