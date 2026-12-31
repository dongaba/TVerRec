###################################################################################
#
#		ループ処理スクリプト
#
###################################################################################
<#
	.SYNOPSIS
		TVerRecのメインループ処理を実行するスクリプト

	.DESCRIPTION
		TVerRecの主要な処理を定期的に実行するループスクリプトです。
		以下の処理を順番に実行します：
		1. 一括ダウンロード処理
		2. ゴミ箱の削除処理
		3. 動画の検証処理
		4. 動画の移動処理
		各処理の間には指定された待機時間が設定されています。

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

		処理の流れ:
		1. 環境設定の読み込み
		2. メインループの開始
		3. 各処理の実行
		4. 待機時間のカウントダウン表示
		5. 次のループへ

	.EXAMPLE
		# 通常モードで実行
		.\loop.ps1

		# GUIモードで実行
		.\loop.ps1 gui

	.OUTPUTS
		System.Void
		このスクリプトは以下の出力を行います：
		- コンソールへの進捗状況の表示
		- トースト通知による進捗状況の表示
		- エラー発生時のエラーメッセージ
		- 処理完了時のサマリー情報
		- 各処理の実行結果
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
. (Convert-Path (Join-Path $script:scriptRoot '../src/functions/initialize.ps1')) 'loop'

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# メイン処理
#----------------------------------------------------------------------
while ($true) {
	& ('{0}/download_bulk.ps1' -f $script:scriptRoot) $script:guiMode
	& ('{0}/delete_trash.ps1' -f $script:scriptRoot) $script:guiMode
	& ('{0}/validate_video.ps1' -f $script:scriptRoot) $script:guiMode
	& ('{0}/move_video.ps1' -f $script:scriptRoot) $script:guiMode
	Invoke-GarbageCollection
	# 画面で「終わったらPCの電源を切る」が選ばれていれば、ここで終わる
	if (Test-WorkStopRequested) { break }
	Write-Output ('')
	Write-Output ($script:msg.SecWaiting -f $script:loopCycle)
	Set-WorkProgress -Text $script:msg.WebProgressWait -WaitSec $script:loopCycle
	$remainingWaitTime = $script:loopCycle
	while (($remainingWaitTime -ge 100) -and !(Test-WorkStopRequested)) {
		Wait-SaveRequest -Seconds 100
		$remainingWaitTime -= 100
		$progressRatio = [Int]($remainingWaitTime / $script:loopCycle * 100 / 2 )
		Write-Output ($script:msg.SecWaitRemaining -f $('█' * $(50 - $progressRatio)), $('▁' * $progressRatio), $remainingWaitTime)
		Invoke-GarbageCollection
	}
	# 100秒未満の端数(およびloopCycleが100秒未満の場合)を待機
	if (Test-WorkStopRequested) { break }
	if ($remainingWaitTime -gt 0) { Wait-SaveRequest -Seconds $remainingWaitTime }
	Set-WorkProgress -Text ''
	if (Test-WorkStopRequested) { break }
}
#----------------------------------------------------------------------

Remove-Variable -Name args, remainingWaitTime, progressRatio -ErrorAction SilentlyContinue

Invoke-GarbageCollection
