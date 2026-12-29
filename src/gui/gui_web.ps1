###################################################################################
#
#		GUIメインスクリプト(ブラウザー版)
#
###################################################################################
<#
	.SYNOPSIS
		TVerRecのGUIを、ブラウザーで表示します。

	.DESCRIPTION
		このPCの中だけで待ち受ける小さなWebサーバーを起動し、ブラウザーにGUIを表示します。
		各処理は、WPF版のGUI(gui_main.ps1)と同じく、スレッドジョブで起動し、出力を実行ログとして表示します。

		1. 待ち受けの開始
		- 127.0.0.1(このPCからだけ開けるアドレス)で待ち受けます
		- 起動ごとに変わる合言葉を付けたURLを表示し、ブラウザーで開きます

		2. 要求の処理と、処理の監視
		- 画面からの要求(処理の開始・強制停止、設定の読み書きなど)に応えます
		- 実行中の処理の出力を取り込み、画面に実行ログとして返します

		3. 終了
		- 画面の終了ボタンか、Ctrl+Cで終了します
		- 実行中の処理と、その子プロセス(yt-dlp、ffmpegなど)を止めてから終了します

	.PARAMETER Port
		待ち受けるポート番号。使用中の場合は、空いている番号を順に探します。

	.PARAMETER NoBrowser
		ブラウザーを自動で開きません(URLを表示するだけにします)。

	.EXAMPLE
		pwsh -NoProfile ./gui_web.ps1
		pwsh -NoProfile ./gui_web.ps1 -Port 8800 -NoBrowser

	.NOTES
		前提条件:
		- PowerShell 7.0以上が必要です(追加のモジュールは使いません)
		- Windowsでは win/TVerRec.cmd、macOS・Linuxでは unix/TVerRec.sh から起動します
		  (Windowsでは、これまでの専用のウィンドウで表示するGUI(gui_main.ps1)も、win/TVerRec_Legacy.cmd から使えます)
		- 画面は、同じPCのブラウザーで開きます。ほかのPCからは開けません
		- ユーザー設定ファイル(user_setting.ps1)が無くても起動します。その場合は、最初に設定画面を表示します

	.LINK
		https://github.com/dongaba/TVerRec
#>
Param (
	[Int]$Port = 8765,
	[Switch]$NoBrowser
)

Set-StrictMode -Version Latest

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 環境設定

try {
	if ($myInvocation.MyCommand.CommandType -ne 'ExternalScript') { $script:scriptRoot = Convert-Path . }
	else { $script:scriptRoot = Split-Path -Parent -Path $myInvocation.MyCommand.Definition }
	$script:scriptRoot = Convert-Path (Join-Path $script:scriptRoot '../')
	Set-Location $script:scriptRoot
} catch { throw '❌️ カレントディレクトリの設定に失敗しました。Failed to set current directory.' }
# * ブラウザー版GUIからの読み込みであることを伝える(ユーザー設定ファイルが無くても、起動後の設定画面で作成できるようにするため)
. (Convert-Path (Join-Path $script:scriptRoot '../src/functions/initialize.ps1')) 'webgui'

# 外部関数ファイルの読み込み
try {
	. (Convert-Path (Join-Path $script:scriptRoot '../src/gui/user_setting_functions.ps1'))
	. (Convert-Path (Join-Path $script:scriptRoot '../src/gui/gui_web_functions.ps1'))
	. (Convert-Path (Join-Path $script:scriptRoot '../src/gui/gui_web_keyword_functions.ps1'))
} catch { throw ($script:msg.LoadWebGuiFuncFailed) }

#endregion 環境設定

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# メイン処理

#----------------------------------------------------------------------
#region 待ち受けの開始

Initialize-WebGuiState
Update-WebLanguage
$webGui = Start-WebListener -Port $Port

Write-Output ('')
Write-Output ('TVerRec GUI: {0}' -f $webGui.Url)
Write-Output ($script:msg.WebGuiHowToExit)
# ブラウザーを開けないとき(画面の無いLinuxなど)は、表示したURLを開いてもらう
if ($NoBrowser -or !(Open-WebBrowser -Url $webGui.Url)) { Write-Output ($script:msg.WebGuiOpenManually) }

#endregion 待ち受けの開始

#----------------------------------------------------------------------
#region 要求の処理と、処理の監視

try {
	while (!$script:webExitRequested) {
		# 実行中の処理の出力を取り込み、終了していれば片付ける
		Update-WebJobState
		# 届いている要求を処理する(届いていなければ、少しだけ待つ)
		Invoke-WebPendingRequest -Listener $webGui.Listener | Out-Null
	}
} finally {
	# 終了処理(画面の終了ボタン・Ctrl+C・ターミナルを閉じたとき、のどれでも実行する)
	Stop-WebGui -Listener $webGui.Listener
	Write-Output ($script:msg.WebGuiExited)
}

#endregion 要求の処理と、処理の監視
