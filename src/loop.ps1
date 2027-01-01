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
	$waitSec = [Int][Math]::Round([Double]$script:loopIntervalMin * 60)
	# 日付が変わるときは、次に始める時刻に日付も付ける
	$nextStart = (Get-Date).AddSeconds($waitSec)
	$nextStartText = $nextStart.ToString($(if ($nextStart.Date -eq (Get-Date).Date) { 'H:mm' } else { 'M/d H:mm' }), [CultureInfo]::InvariantCulture)
	Write-Output ($script:msg.LoopWaiting -f (Format-WaitMinute -Minutes ([Math]::Ceiling($waitSec / 60))), $nextStartText)
	Set-WorkProgress -Text $script:msg.WebProgressWait -WaitSec $waitSec
	# 残りがちょうど「何分」になるところで区切って待ち、残りが5分の倍数になるたびに残り時間を表示する
	$remainingWaitTime = $waitSec
	while (($remainingWaitTime -gt 0) -and !(Test-WorkStopRequested)) {
		$stepSec = if ($remainingWaitTime % 60) { $remainingWaitTime % 60 } else { 60 }
		Wait-SaveRequest -Seconds $stepSec
		$remainingWaitTime -= $stepSec
		if (($remainingWaitTime -gt 0) -and ($remainingWaitTime % 300 -eq 0)) {
			$progressRatio = [Int]($remainingWaitTime / $waitSec * 50)
			Write-Output ($script:msg.LoopWaitRemaining -f $('█' * $(50 - $progressRatio)), $('▁' * $progressRatio), (Format-WaitMinute -Minutes ($remainingWaitTime / 60)), $nextStartText)
		}
		Invoke-GarbageCollection
	}
	Set-WorkProgress -Text ''
	if (Test-WorkStopRequested) { break }
}
#----------------------------------------------------------------------

Remove-Variable -Name args, waitSec, nextStart, nextStartText, stepSec, remainingWaitTime, progressRatio -ErrorAction SilentlyContinue

Invoke-GarbageCollection
