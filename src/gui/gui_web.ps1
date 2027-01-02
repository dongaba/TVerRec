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
		各処理は、スレッドジョブで起動し、出力を実行ログとして表示します。

		1. 起動中の画面の開き直し
		- このTVerRecのGUIが、すでに起動しているときは、2つ目を起動せずに、起動中の画面をブラウザーで開き直して終了します
		  (ブラウザーを閉じてしまったときは、TVerRecをもう一度起動すると、画面に戻れます)

		2. 待ち受けの開始
		- 127.0.0.1(このPCからだけ開けるアドレス)で待ち受けます
		- 起動ごとに変わる合言葉を付けたURLを表示し、ブラウザーで開きます
		- WindowsとmacOSでは、画面がブラウザーに表示されたら、起動したウィンドウを最小化します($script:guiMinimizeWindow)

		3. 要求の処理と、処理の監視
		- 画面からの要求(処理の開始・強制停止、設定の読み書きなど)に応えます
		- 実行中の処理の出力を取り込み、画面に実行ログとして返します

		4. 終了
		- 画面の終了ボタンか、Ctrl+Cで終了します
		- 実行中の処理と、その子プロセス(yt-dlp、ffmpegなど)を止めてから終了します

	.PARAMETER Port
		待ち受けるポート番号。使用中の場合は、空いている番号を順に探します。
		すでに起動しているときは、使いません(起動中の画面を開き直します)。

	.PARAMETER NoBrowser
		ブラウザーを自動で開きません(URLを表示するだけにします)。

	.PARAMETER StartLoop
		起動したら、無限一括ダウンロードを自動で始めます(PCの起動時に、自動で処理を始めたいときに使います)。
		エラーで止まったときは、1分後に始め直します。画面で強制停止したときは、始め直しません。
		ダウンロード先などがまだ設定されていないときと、すでに起動しているときは、始めません。
		設定画面の「起動時の「ループ実行」の自動開始」($script:guiStartLoop)で、このPCを選んでいるときは、指定しなくても始めます。

	.PARAMETER Container
		Dockerのコンテナの中で動かすときに指定します(resources/docker/start_container.sh が指定します)。
		-StartLoop と -NoBrowser の動きに加えて、コンテナの外からの接続を受け付け、処理の出力を標準出力にも出します。
		コンテナの外では、指定しないでください(ほかのPCからの接続を受け付けてしまいます)。

	.PARAMETER RemotePort
		ほかの端末から開くための中継が、待ち受けるポート番号。画面の「ほかの端末で開く」で使えるようにしたときか、設定($script:guiRemoteHost)に名前を書いたときだけ使います。

	.EXAMPLE
		pwsh -NoProfile ./gui_web.ps1
		pwsh -NoProfile ./gui_web.ps1 -Port 8800 -NoBrowser
		pwsh -NoProfile ./gui_web.ps1 -StartLoop

	.NOTES
		前提条件:
		- PowerShell 7.0以上が必要です(追加のモジュールは使いません)
		- Windowsでは win/TVerRec.cmd、macOS・Linuxでは unix/TVerRec.sh から起動します
		- 画面は、同じPCのブラウザーで開きます。ほかの端末からは、「ほかの端末で開く」で使えるようにしたときか、$script:guiRemoteHostを設定したときだけ、Tailscaleを通して開けます
		- ユーザー設定ファイル(user_setting.ps1)が無くても起動します。その場合は、最初に設定画面を表示します

	.LINK
		https://github.com/dongaba/TVerRec
#>
Param (
	[Int]$Port = 8765,
	[Switch]$NoBrowser,
	[Switch]$StartLoop,
	[Switch]$Container,
	[Int]$RemotePort = 8764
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

#----------------------------------------------------------------------
# 起動中の画面の開き直し
# * すでに起動しているときは、2つ目を起動せずに、起動中の画面を開き直して終了する
#   開き直すだけなので、初期化(設定の読み込み、更新の確認など)より前に確かめて、すぐに開く
try { . (Convert-Path (Join-Path $script:scriptRoot '../src/gui/gui_web_instance_functions.ps1')) }
catch { throw '❌️ 外部関数ファイル(gui_web_instance_functions.ps1)の読み込みに失敗しました。Failed to load external function file (gui_web_instance_functions.ps1).' }
$runningGui = Find-WebRunningInstance
if ($null -ne $runningGui) {
	# メッセージは、起動中のGUIと同じ言語で表示する。ブラウザーを開く関数(Open-WebBrowser)も、gui_web_functions.ps1から読み込む
	$script:msg = Get-WebInstanceMessage -Language $runningGui.Language
	. (Convert-Path (Join-Path $script:scriptRoot '../src/gui/gui_web_functions.ps1'))
	Write-Output ($script:msg.WebGuiAlreadyRunning)
	Write-Output ('TVerRec GUI: {0}' -f $runningGui.Url)
	if ($NoBrowser -or !(Open-WebBrowser -Url $runningGui.Url)) { Write-Output ($script:msg.WebGuiOpenManually) }
	return
}

# * ブラウザー版GUIからの読み込みであることを伝える(ユーザー設定ファイルが無くても、起動後の設定画面で作成できるようにするため)
. (Convert-Path (Join-Path $script:scriptRoot '../src/functions/initialize.ps1')) 'webgui'

# 外部関数ファイルの読み込み
try {
	. (Convert-Path (Join-Path $script:scriptRoot '../src/gui/user_setting_functions.ps1'))
	. (Convert-Path (Join-Path $script:scriptRoot '../src/gui/gui_web_functions.ps1'))
	. (Convert-Path (Join-Path $script:scriptRoot '../src/gui/gui_web_keyword_functions.ps1'))
	. (Convert-Path (Join-Path $script:scriptRoot '../src/gui/gui_web_stats_functions.ps1'))
	. (Convert-Path (Join-Path $script:scriptRoot '../src/gui/gui_web_video_functions.ps1'))
	. (Convert-Path (Join-Path $script:scriptRoot '../src/gui/gui_web_remote_functions.ps1'))
	. (Convert-Path (Join-Path $script:scriptRoot '../src/gui/gui_web_process_functions.ps1'))
	. (Convert-Path (Join-Path $script:scriptRoot '../src/gui/gui_web_tailscale_functions.ps1'))
	. (Convert-Path (Join-Path $script:scriptRoot '../src/gui/gui_web_mcp_functions.ps1'))
	. (Convert-Path (Join-Path $script:scriptRoot '../src/gui/gui_web_assist_functions.ps1'))
	. (Convert-Path (Join-Path $script:scriptRoot '../src/gui/gui_web_library_functions.ps1'))
	. (Convert-Path (Join-Path $script:scriptRoot '../src/gui/gui_web_player_functions.ps1'))
	. (Convert-Path (Join-Path $script:scriptRoot '../src/gui/gui_web_launcher_functions.ps1'))
} catch { throw ($script:msg.LoadWebGuiFuncFailed) }

#endregion 環境設定

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# メイン処理

#----------------------------------------------------------------------
#region 待ち受けの開始

Initialize-WebGuiState
Update-WebLanguage
$script:webContainer = [Boolean]$Container
if ($Container) {
	Show-Logo
	Initialize-WebContainerToken -Path (Join-Path $script:containerDir 'gui_token.txt')
}
try { $webGui = Start-WebListener -Port $Port }
catch {
	# コンテナでは、画面を使えなくても、ダウンロードは続ける
	if (!$Container) { throw }
	Write-Warning $_.Exception.Message
	$webGui = $null
}
if ($StartLoop -or $Container -or (Test-WebStartLoop)) {
	$script:webKeepLoop = $true
	if (Test-WebSettingRequired) { Write-Warning ($script:msg.WebGuiLoopNotStarted) }
	else { $script:webLoopStartAt = [DateTime]::UtcNow }
}
# もう一度起動されたときに、この画面を開き直せるよう、待ち受けの情報を残す(このPCのユーザー専用のフォルダに置く)
$canReopen = ($null -ne $webGui) -and (Save-WebInstanceInfo -Port $webGui.Port -Token $script:webToken -Language $script:webLanguage)

# このウィンドウを、画面がブラウザーに表示されてから最小化するかどうか(ブラウザーを自動で開けなかったときは、URLを読めるように、最小化しない)
$minimizeWindow = $false
$isMinimized = $false
$isFailed = $false
Write-Output ('')
if ($null -ne $webGui) {
	Write-Output ('TVerRec GUI: {0}' -f $webGui.Url)
	if ($Container) {
		# ほかの端末から開けるようにしてあれば、イメージに入れてあるTailscaleを動かす(URLは、つながってから表示する)
		Start-WebRemote -Port $RemotePort -TargetPort $webGui.Port | Out-Null
		$useTailnet = Test-WebTailnetWanted
		Write-Output $(if ($useTailnet) { $script:msg.WebGuiOpenContainerTailnet } else { $script:msg.WebGuiOpenContainer })
		if ($useTailnet) { Start-WebTailnet }
	}
	else {
		Write-Output ($script:msg.WebGuiHowToExit)
		if ($canReopen) { Write-Output ($script:msg.WebGuiHowToReopen) }
		if (Start-WebRemote -Port $RemotePort -TargetPort $webGui.Port) { Write-Output ($script:msg.WebGuiRemoteReady) }
		# ブラウザーを開けないとき(画面の無いLinuxなど)は、表示したURLを開いてもらう
		if ($NoBrowser -or !(Open-WebBrowser -Url $webGui.Url)) { Write-Output ($script:msg.WebGuiOpenManually) }
		else { $minimizeWindow = Test-WebWindowMinimizable }
	}
}

#endregion 待ち受けの開始

#----------------------------------------------------------------------
#region 要求の処理と、処理の監視

try {
	while (!$script:webExitRequested) {
		# 実行中の処理の出力を取り込み、終了していれば片付ける
		Update-WebJobState
		# 無限一括ダウンロードを自動で始める予定があれば、始める
		Start-WebLoopIfDue
		# 先に保存するよう頼まれた番組があれば、保存を始める
		Start-WebSaveIfDue
		# 番組の移動が終わっていれば、結果を実行ログに残す(画面を閉じていても残す)
		Test-WebVideoMoving | Out-Null
		# 「終わったらPCの電源を切る」が選ばれていて、時間になっていれば、電源を切る
		Invoke-WebPowerOffIfDue
		# コンテナの中のTailscaleの、起動やログインを進める
		Update-WebTailnet
		# 届いている要求を処理する(届いていなければ、少しだけ待つ)
		if ($null -ne $webGui) { Invoke-WebPendingRequest -Listener $webGui.Listener | Out-Null }
		else { Start-Sleep -Milliseconds 500 }
		if ($minimizeWindow -and $script:webPageShown) {
			[Console]::Write((Get-WebWindowSequence))
			$minimizeWindow = $false
			$isMinimized = $true
		}
	}
} catch {
	$isFailed = $true
	throw
} finally {
	# 終了処理(画面の終了ボタン・Ctrl+C・ターミナルを閉じたとき、のどれでも実行する)
	# * 先に、待ち受けの情報を消す(終了の途中で、もう一度起動されたときに、終了するほうの画面を開こうとしないため)
	Remove-WebInstanceInfo -Token $script:webToken
	Stop-SleepPrevention
	Stop-WebTailnet
	Stop-WebGui -Listener $(if ($null -ne $webGui) { $webGui.Listener })
	# エラーで止まったときは、内容を読めるように、ウィンドウを元に戻す
	# macOSのターミナルは、終了してもウィンドウが残るので、Dockに溜まらないように、いつも元に戻す
	if ($isMinimized -and ($isFailed -or $IsMacOS)) { [Console]::Write((Get-WebWindowSequence -Restore)) }
	Write-Output ($script:msg.WebGuiExited)
}

#endregion 要求の処理と、処理の監視
