###################################################################################
#
#		関数読み込みスクリプト
#
###################################################################################
<#
	.SYNOPSIS
		TVerRecの初期化処理を行うスクリプトです。

	.DESCRIPTION
		TVerRecアプリケーションの起動時に必要な初期化処理を実行します。
		主に以下の5つのカテゴリの初期化を行います：

		1. 基本設定の初期化
		- ロゴデータの設定
		- 言語設定の読み込み
		- メッセージリソースの初期化

		2. 設定ファイルの読み込み
		- システム設定ファイルの読み込み
		- ユーザー設定ファイルの読み込み
		- 開発環境用設定の読み込み

		3. 関数ファイルの読み込み
		- 共通関数の読み込み
		- TVer固有関数の読み込み
		- TVerRec固有関数の読み込み

		4. パスの初期化
		- 各種設定ファイルのパス設定
		- ログファイルのパス設定
		- 実行ファイルのパス設定

		5. 環境設定の初期化
		- HTTPヘッダーの設定
		- GeoIP情報の設定
		- ロックファイル用変数の初期化

	.NOTES
		前提条件:
		- Windows、Linux、またはmacOS環境で実行する必要があります
		- PowerShell 7.0以上を推奨します
		- TVerRecの設定ファイルが正しく設定されている必要があります
		- 十分なディスク容量が必要です
		- インターネット接続が必要です
		- TVerのアカウントが必要な場合があります

		主要な機能：
		- アプリケーションの初期設定
		- 設定ファイルの管理
		- 関数ライブラリの読み込み
		- パス設定の初期化
		- 実行環境の設定

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest
Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
try { $launchMode = [String]$args[0] } catch { $launchMode = '' }

# ロゴデータ({g}から灰色、{r}から赤、{0}から元の色。色はShow-Logoで付ける)
$script:logoLines = @(
	'{g}⢀⣴⣾⣿⣿⣿⣿⣿⣿{0}⣿⣿⣿⣿⣿⣿⣿⣿⣷⣦⡀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀',
	'{g}⣾⣿⡟⠉⠉⠉⠉⠉⠉{0}⠉⠉⠉⠉⠉⠉⠉⠉⢻⣿⣷⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀',
	'{g}⣿⣿⡇{0}⠀⠀⠀⠀{r}⣤⣾⣿⣿⣷⣤{0}⠀⠀⠀⠀⢸⣿⣿⠀⠀⣤⣤⣤⣤⣤⣤⣤⣤⠠⣤⣤⠀⠀⠀⠀⢠⣤⡤⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢠⣤⣤⣤⣤⣤⣀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀',
	'{g}⣿⣿⡇{0}⠀⠀⠀{r}⣼⣿⣿⣿⣿⣿⣿⣧{0}⠀⠀⠀⢸⣿⣿⠀⠀⠛⠛⠛⣿⣿⠛⠛⠛⠀⢻⣿⣧⠀⠀⢀⣿⣿⠃⠀⠀⣀⣤⣤⣀⠀⠀⠀⣀⣀⢀⣠⣤⠀⢸⣿⡟⠛⠛⢻⣿⣧⠀⠀⠀⣀⣤⣤⣀⠀⠀⠀⠀⢀⣠⣤⣤⣀⠀',
	'⣿⣿⡇⠀⠀⠀{r}⢻⣿⣿⣿⣿⣿⣿⡟{0}⠀⠀⠀⢸⣿⣿⠀⠀⠀⠀⠀⣿⣿⠀⠀⠀⠀⠀⢿⣿⡆⠀⣼⣿⠇⠀⢀⣾⣿⠛⠛⢿⣷⡄⠀⣿⣿⡿⠿⠏⠀⢸⣿⣧⣀⣀⣼⣿⡟⠀⢀⣾⣿⠛⠛⢿⣷⡄⠀⣰⣿⡿⠛⠛⠿⠃',
	'⣿⣿⡇⠀⠀⠀⠀{r}⠙⠿⠿⠿⠿⠋{0}⠀⠀⠀⠀⢸⣿⣿⠀⠀⠀⠀⠀⣿⣿⠀⠀⠀⠀⠀⠈⣿⣿⣼⣿⡏⠀⠀⢸⣿⣿⠿⠿⠿⠿⠇⠀⣿⣿⠁⠀⠀⠀⢸⣿⡿⠛⣿⣿⣏⠀⠀⢸⣿⣿⠿⠿⠿⠿⠇⠀⣿⣿⡀⠀⠀⠀⠀',
	'⢿⣿⣧⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣀⣼⣿⡿⠀⠀⠀⠀⠀⣿⣿⠀⠀⠀⠀⠀⠀⠘⣿⣿⡟⠀⠀⠀⠈⠻⣿⣶⣶⣶⣧⠀⠀⣿⣿⠀⠀⠀⠀⢸⣿⡇⠀⠈⢿⣿⣆⠀⠈⠻⣿⣶⣶⣶⣧⠀⠀⠙⢿⣷⣶⣶⣿⠄',
	'⠀⠛⠿⢿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡿⠿⠛⠀⠀⠀⠀⠀⠀⠉⠉⠀⠀⠀⠀⠀⠀⠀⠉⠉⠁⠀⠀⠀⠀⠀⠈⠉⠉⠉⠀⠀⠀⠉⠉⠀⠀⠀⠀⠈⠉⠁⠀⠀⠈⠉⠉⠀⠀⠀⠈⠉⠉⠉⠀⠀⠀⠀⠀⠉⠉⠉⠁⠀',
	'⠀⠀⠀⠀⠀⣠⣤⣤⣤⣤⣤⣤⣤⣤⣄⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀',
	'⠀⠀⠀⠀⠀⠛⠻⠿⠿⠿⠿⠿⠿⠟⠛⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀'
)

$script:confDir = Convert-Path (Join-Path $script:scriptRoot '../conf')
$script:devDir = Join-Path $script:scriptRoot '../dev'

#----------------------------------------------------------------------
# メッセージファイル読み込み
$script:langDir = Convert-Path (Join-Path $scriptRoot '../resources/lang')
$script:uiCulture = [System.Globalization.CultureInfo]::CurrentUICulture.Name
Write-Debug "Current Language: $script:uiCulture"
$script:langFile = Get-Content -Path (Join-Path $script:langDir 'messages.json') | ConvertFrom-Json
$script:msg = if (($script:langFile | Get-Member -MemberType NoteProperty | Select-Object -ExpandProperty Name).Contains($script:uiCulture)) { $script:langFile.$script:uiCulture }
else { $defaultLang = 'en-US'; $script:langFile.$defaultLang }
Write-Debug "Message Table Loaded: $script:uiCulture"

#----------------------------------------------------------------------
# 直し方つきのエラーを出す関数の読み込み
. (Convert-Path (Join-Path $script:scriptRoot 'functions/common_error_functions.ps1'))

#----------------------------------------------------------------------
# 設定ファイル読み込み
if ( Test-Path (Join-Path $script:confDir 'system_setting.ps1') ) {
	try { . (Convert-Path (Join-Path $script:confDir 'system_setting.ps1')) }
	catch {
		Write-Error $_
		Write-Error $_.ScriptStackTrace
		throw ($script:msg.LoadSystemSettingFailed)
	}
} else { throw ($script:msg.SystemSettingNotFound) }

if ( Test-Path (Join-Path $script:confDir 'user_setting.ps1') ) {
	# v4.0.0で廃止した設定の行が残っていると、読み込みに失敗するため、先に削除する(書き込めないときは、そのまま読み込む)
	try {
		. (Convert-Path (Join-Path $script:scriptRoot 'functions/setting_migration_functions.ps1'))
		$userSettingPath = Convert-Path (Join-Path $script:confDir 'user_setting.ps1')
		$currentSetting = [IO.File]::ReadAllText($userSettingPath)
		$newSetting = ConvertTo-CurrentUserSetting -Text $currentSetting
		if ($newSetting -cne $currentSetting) { [IO.File]::WriteAllText($userSettingPath, $newSetting, [Text.UTF8Encoding]::new($false)) }
	} catch { Write-Debug ('Could not update the user setting file: {0}' -f $_) }
	Remove-Variable -Name userSettingPath, currentSetting, newSetting -ErrorAction SilentlyContinue
	try { . (Convert-Path (Join-Path $script:confDir 'user_setting.ps1')) }
	catch {
		Write-Error $_
		Write-Error $_.ScriptStackTrace
		throw ($script:msg.LoadUserSettingFailed)
	}
} elseif ($launchMode -eq 'webgui') {
	# ブラウザー版GUI(gui_web.ps1)は、ユーザ設定ファイルがなくても起動する(起動後に表示する設定画面で作成する)
	Write-Debug ('User setting file not found. Continue for web GUI.')
} else {
	$userHome = [Environment]::GetFolderPath('UserProfile')
	$fix = if ($IsWindows) { $script:msg.FixUserSettingWindows } else { $script:msg.FixUserSettingUnix -f (Join-Path $userHome 'TVer'), (Join-Path $userHome 'TVer-work') }
	throw (New-GuidedError -Message $script:msg.UserSettingNotCompleted -Location (Join-Path $script:confDir 'user_setting.ps1') -Fix $fix -WikiPage '基本的な設定')
}
if ($script:preferredLanguage) {
	$script:msg = if (($script:langFile | Get-Member -MemberType NoteProperty | Select-Object -ExpandProperty Name).Contains($script:preferredLanguage)) { $script:langFile.$script:preferredLanguage }
	else { $defaultLang = 'en-US'; $script:langFile.$defaultLang }
}

#----------------------------------------------------------------------
# 外部関数ファイルの読み込み
try { . (Convert-Path (Join-Path $script:scriptRoot 'functions/common_functions.ps1')) }
catch { throw ($script:msg.LoadCommonFuncFailed) }
try { . (Convert-Path (Join-Path $script:scriptRoot 'functions/tver_functions.ps1')) }
catch { throw ($script:msg.LoadTVerFuncFailed) }
try { . (Convert-Path (Join-Path $script:scriptRoot 'functions/tverrec_functions.ps1')) }
catch { throw ($script:msg.LoadTVerRecFuncFailed) }

#----------------------------------------------------------------------
# 開発環境用に設定上書き
# 連続実行(loop)では、読み込んだことを表示しない(loop.ps1が呼び出す各処理が、それぞれの読み込みで表示するので、ここでも表示すると、同じメッセージが2回続く)
try {
	$devFunctionFile = Join-Path $script:devDir 'dev_functions.ps1'
	$devConfFile = Join-Path $script:devDir 'dev_setting.ps1'
	if (Test-Path $devConfFile) { . $devConfFile ; if ($launchMode -ne 'loop') { Write-Output ($script:msg.DevConfLoaded) } }
	if (Test-Path $devFunctionFile) { . $devFunctionFile ; if ($launchMode -ne 'loop') { Write-Output ($script:msg.DevFuncLoaded) } }
	# 秒で書かれた、以前のループ処理の間隔($script:loopCycle)を引き継ぐ
	Update-LoopInterval -SettingFile (Join-Path $script:confDir 'user_setting.ps1'), $devConfFile
	Remove-Variable -Name devFunctionFile, devConfFile -ErrorAction SilentlyContinue
} catch { throw ($script:msg.LoadDevFilesFailed) }

#----------------------------------------------------------------------
# コンソールで実行したときの、実行ログの保存とスリープの防止
# * ブラウザー版GUIでは、処理を始めるとき(Start-WebJob)に行う
if (($launchMode -ne 'webgui') -and !(Test-GuiScriptPath -ScriptPath $myInvocation.ScriptName) -and !$script:guiMode) {
	if ($script:saveExecLog) { Start-ExecLog }
	if ($script:preventSleep) { Start-SleepPrevention }
}

#----------------------------------------------------------------------
# 連続実行時は以降の処理は不要なのでexit
# 不要な理由はloop.ps1は「.」ではなく「&」で各処理を呼び出ししているので各種変数が不要なため
if ($launchMode -eq 'loop') { Remove-Variable -Name launchMode -ErrorAction SilentlyContinue ; exit 0 }

#----------------------------------------------------------------------
# アップデータのアップデート(アップデート後の実行時にアップデータを更新)
if (Test-Path (Join-Path $script:scriptRoot '../log/updater_update.txt')) {
	try {
		Invoke-WebRequest `
			-Uri 'https://raw.githubusercontent.com/dongaba/TVerRec/master/unix/update_tverrec.sh' `
			-OutFile (Join-Path $script:scriptRoot '../unix/update_tverrec.sh') `
			-TimeoutSec $script:timeoutSec
		Invoke-WebRequest `
			-Uri 'https://raw.githubusercontent.com/dongaba/TVerRec/master/win/update_tverrec.cmd' `
			-OutFile (Join-Path $script:scriptRoot '../win/update_tverrec.cmd') `
			-TimeoutSec $script:timeoutSec
		Remove-Item (Join-Path $script:scriptRoot '../log/updater_update.txt') -Force | Out-Null
	} catch { Write-Warning ($script:msg.UpdateUpdaterFailed) }
}

# TVerRecの最新化チェック(確認した最新の版と、画面で閉じた版の控えのパス)
$script:updateCheckFilePath = Join-Path $script:dbDir 'update_check.json'
Invoke-TVerRecUpdateCheck
if (!$?) { Write-Warning ($script:msg.TVerRecVersionCheckFailed) }

# 続けて失敗したダウンロードの本数の控えのパス
$script:downloadFailureFilePath = Join-Path $script:dbDir 'download_failure.json'

# 運営からのお知らせ(取得した結果と、閉じたお知らせの控えのパス)
$script:noticeFilePath = Join-Path $script:dbDir 'notice.json'
Show-TVerRecNotice

#----------------------------------------------------------------------
# ダウンロード対象キーワードのパス
$script:keywordFileSamplePath = Join-Path $script:sampleDir 'keyword.sample.conf'
$script:keywordFilePath = Join-Path $script:confDir 'keyword.conf'
# 番組が見つからないキーワードの記録のパス
$script:keywordMissingFilePath = Join-Path $script:dbDir 'keyword_missing.csv'
$script:keywordMissingLockFilePath = Join-Path $script:lockDir 'keyword.lock'

# ダウンロード対象外番組のパス
$script:ignoreFileSamplePath = Join-Path $script:sampleDir 'ignore.sample.conf'
$script:ignoreFilePath = Join-Path $script:confDir 'ignore.conf'
$script:ignoreLockFilePath = Join-Path $script:lockDir 'ignore.lock'

# ダウンロード履歴のパス
$script:histFilePath = Join-Path $script:dbDir 'history.csv'
$script:histFileSamplePath = Join-Path $script:sampleDir 'history.sample.csv'
$script:histLockFilePath = Join-Path $script:lockDir 'history.lock'

# ダウンロードの記録(統計)のパス
$script:statsFilePath = Join-Path $script:dbDir 'download_stats.csv'
$script:statsLockFilePath = Join-Path $script:lockDir 'stats.lock'

# 番組のジャンルの記録のパス(番組の移動先を選ぶために使う)
$script:genreFilePath = Join-Path $script:dbDir 'series_genre.csv'
$script:genreLockFilePath = Join-Path $script:lockDir 'genre.lock'

# 番組ごとの保存先の記録のパス(キーワードごとの保存先に移すために使う)
$script:destinationFilePath = Join-Path $script:dbDir 'save_destination.csv'
$script:destinationLockFilePath = Join-Path $script:lockDir 'save_destination.lock'

# 保存した番組の一覧のパス(再配信された同じ話を飛ばすために使う)
$script:savedEpisodeFilePath = Join-Path $script:dbDir 'saved_episode.csv'
$script:savedEpisodeLockFilePath = Join-Path $script:lockDir 'saved_episode.lock'

# 番組を見た記録のパス(ブラウザー版のGUIで使う)
$script:watchFilePath = Join-Path $script:dbDir 'watch_history.csv'
$script:watchLockFilePath = Join-Path $script:lockDir 'watch.lock'

# 番組の一覧と、番組の長さ・説明文の控えのパス(ブラウザー版のGUIで使う。消しても、次に開いたときに作り直される)
$script:videoIndexFilePath = Join-Path $script:dbDir 'video_index.json.gz'
$script:videoDetailFilePath = Join-Path $script:dbDir 'video_detail.tsv'
$script:subtitleIndexFilePath = Join-Path $script:dbDir 'subtitle_index.tsv'

# 番組の目次のパス(AIに頼んで作ったもの。「番組を見る」の画面に出す)
$script:chapterFilePath = Join-Path $script:dbDir 'chapters.tsv'
# 同じように、AIに頼んで作った、見どころの場面、見るリスト、翻訳した字幕のパス
$script:highlightFilePath = Join-Path $script:dbDir 'highlights.tsv'
$script:watchListFilePath = Join-Path $script:dbDir 'watch_list.json'
$script:translationDir = Join-Path $script:dbDir 'translations'

# ダウンロードリストのパス
$script:listFilePath = Join-Path $script:listDir 'list.csv'
$script:listFileSamplePath = Join-Path $script:sampleDir 'list.sample.csv'
$script:listLockFilePath = Join-Path $script:lockDir 'list.lock'

# ffmpegで番組検証時のエラーファイルのパス
$script:ffmpegErrorLogPath = Join-Path $script:logDir ('ffmpeg_err_{0}.log' -f $PID)

# youtube-dlでダウンロードするときのログファイルのパス
$script:ytdlStdOutLogPath = Join-Path $script:logDir ('ytdl_out_{0}.log' -f $PID)
$script:ytdlStdErrLogPath = Join-Path $script:logDir ('ytdl_err_{0}.log' -f $PID)

# youtube-dlのパス
# * ffmpegと同じく、OS・アーキテクチャごとの配置先(bin/<OS>-<アーキテクチャ>)を使う(旧配置からの引き継ぎは、ffmpegの後でInitialize-YtdlBinDirが行う)
if ($IsWindows) { $script:ytdlPath = Join-Path (Get-YtdlBinDir) 'yt-dlp.exe' }
else { $script:ytdlPath = Join-Path (Get-YtdlBinDir) 'yt-dlp' }

# ffmpegのパス
# * macOSとLinuxは同じ名前の実行ファイルを使うため、OS・アーキテクチャごとの配置先(bin/<OS>-<アーキテクチャ>)を使う
Initialize-FfmpegBinDir
Initialize-YtdlBinDir
Remove-ObsoleteYtdlPlugin
$script:ffmpegBinDir = Get-FfmpegBinDir
if ($IsWindows) { $script:ffmpegPath = Join-Path $script:ffmpegBinDir 'ffmpeg.exe' }
else { $script:ffmpegPath = Join-Path $script:ffmpegBinDir 'ffmpeg' }

# ffprobeのパス
if ($IsWindows) { $script:ffprobePath = Join-Path $script:ffmpegBinDir 'ffprobe.exe' }
else { $script:ffprobePath = Join-Path $script:ffmpegBinDir 'ffprobe' }

# 進捗表示
if ($script:detailedProgress) { $InformationPreference = 'Continue' }
else { $InformationPreference = 'SilentlyContinue' }

# Geo IPのパス
$script:jpIPList = Join-Path $script:geoIPDir 'jp.csv'

# GUI起動を判定
# * スクリプトのファイル名で判定する(パスのどこかに「gui」を含むだけで判定すると、フォルダ名やユーザー名に「gui」を含む環境で、以下の確認がすべて行われなくなる)
if (Test-GuiScriptPath -ScriptPath $myInvocation.ScriptName) {
} else {
	# Logo表示
	if (!$script:guiMode) { Show-Logo }
	# youtube-dl/ffmpegの最新化チェック
	# * サポートをやめたytdl-patchedが設定されていれば、yt-dlpに切り替える(自動アップデートが無効のときは、入っているytdl-patchedをそのまま使うので、切り替えない)
	if (!$script:disableUpdateYoutubedl -and (Get-YtdlKind -Kind $script:preferredYoutubedl) -ne $script:preferredYoutubedl) {
		Write-Warning ($script:msg.YtdlKindUnsupported -f $script:preferredYoutubedl)
		$script:preferredYoutubedl = Get-YtdlKind -Kind $script:preferredYoutubedl
	}
	try { if (!$script:disableUpdateYoutubedl) { Invoke-ToolUpdateCheck -ScriptName 'update_youtube-dl.ps1' -TargetName $script:preferredYoutubedl } }
	catch { Write-Warning ($script:msg.YoutubeDLVersionCheckFailed) }
	try { if (!$script:disableUpdateFfmpeg) { Invoke-ToolUpdateCheck -ScriptName 'update_ffmpeg.ps1' -TargetName 'ffmpeg' } }
	catch { Write-Warning ($script:msg.FfmpegVersionCheckFailed) }
	# PowerShellの最新化チェック(案内のみ)
	try { Invoke-PowerShellUpdateCheck }
	catch { Write-Debug $_ }
	# pycryptodomexの導入確認(macOS/Linux)
	try { Test-YtdlCryptoModule }
	catch { Write-Debug $_ }
}

# ffmpegが使う証明書の一覧の指定(macOSのみ)
if ($IsMacOS) { Initialize-FfmpegCertificate }

# 共通HTTPヘッダ
$script:jpIP = Get-JpIP
Write-Output ('')
Write-Output ($script:msg.JpIPFound -f $script:jpIP)
$script:commonHttpHeader = @{
	'x-tver-platform-type' = 'web'
	'Origin'               = 'https://tver.jp'
	'Referer'              = 'https://tver.jp/'
	'Forwarded'            = $script:jpIP
	'Forwarded-For'        = $script:jpIP
	'X-Forwarded'          = $script:jpIP
	'X-Forwarded-For'      = $script:jpIP
	'X-Originating-IP'     = $script:jpIP
}

# ロックファイル用
$script:fileInfo = @{}
$script:fileStream = @{}

Remove-Variable -Name launchMode -ErrorAction SilentlyContinue
