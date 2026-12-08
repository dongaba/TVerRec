###################################################################################
#
#		関数読み込みスクリプト
#
###################################################################################
<#
	.SYNOPSIS
		TVerRecの子プロセス用初期化処理を行うスクリプトです。

	.DESCRIPTION
		TVerRecアプリケーションの子プロセスで必要な初期化処理を実行します。
		メインの初期化処理よりも軽量な処理を行い、主に以下の4つのカテゴリの初期化を実行します：

		1. 基本設定の初期化
		- 言語設定の読み込み
		- メッセージリソースの初期化
		- 設定ディレクトリの設定

		2. 設定ファイルの読み込み
		- システム設定ファイルの読み込み
		- ユーザー設定ファイルの読み込み
		- 開発環境用設定の読み込み

		3. パスの初期化
		- 各種設定ファイルのパス設定
		- ログファイルのパス設定
		- 実行ファイルのパス設定

		4. 環境設定の初期化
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
		- 子プロセス用の軽量な初期設定
		- 必要最小限の設定ファイル読み込み
		- パス設定の初期化
		- 実行環境の基本設定

		特徴：
		- メイン処理（initialize.ps1）より軽量
		- アップデートチェックなどの重い処理を省略
		- 子プロセスに必要な最小限の設定のみを実行

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest
Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)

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
# 設定ファイル読み込み
$script:confDir = Convert-Path (Join-Path $script:scriptRoot '../conf')
$script:devDir = Join-Path $script:scriptRoot '../dev'

if ( Test-Path (Join-Path $script:confDir 'system_setting.ps1') ) {
	try { . (Convert-Path (Join-Path $script:confDir 'system_setting.ps1')) }
	catch { throw ($script:msg.LoadSystemSettingFailed) }
} else { throw ($script:msg.SystemSettingNotFound) }

if ( Test-Path (Join-Path $script:confDir 'user_setting.ps1') ) {
	try { . (Convert-Path (Join-Path $script:confDir 'user_setting.ps1')) }
	catch { throw ($script:msg.LoadUserSettingFailed) }
} else { throw ($script:msg.UserSettingNotCompleted) }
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
try {
	$devFunctionFile = Join-Path $script:devDir 'dev_functions.ps1'
	$devConfFile = Join-Path $script:devDir 'dev_setting.ps1'
	if (Test-Path $devConfFile) { . $devConfFile ; Write-Output ($script:msg.DevConfLoaded) }
	if (Test-Path $devFunctionFile) { . $devFunctionFile ; Write-Output ($script:msg.DevFuncLoaded) }
	Remove-Variable -Name devFunctionFile, devConfFile -ErrorAction SilentlyContinue
} catch { throw ($script:msg.LoadDevFilesFailed) }

#----------------------------------------------------------------------
# ダウンロード対象キーワードのパス
$script:keywordFileSamplePath = Join-Path $script:sampleDir 'keyword.sample.conf'
$script:keywordFilePath = Join-Path $script:confDir 'keyword.conf'

# ダウンロード対象外番組のパス
$script:ignoreFileSamplePath = Join-Path $script:sampleDir 'ignore.sample.conf'
$script:ignoreFilePath = Join-Path $script:confDir 'ignore.conf'
$script:ignoreLockFilePath = Join-Path $script:lockDir 'ignore.lock'

# ダウンロード履歴のパス
$script:histFilePath = Join-Path $script:dbDir 'history.csv'
$script:histFileSamplePath = Join-Path $script:sampleDir 'history.sample.csv'
$script:histLockFilePath = Join-Path $script:lockDir 'history.lock'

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
# * ffmpegと同じく、OS・アーキテクチャごとの配置先(bin/<OS>-<アーキテクチャ>)を使う
if ($IsWindows) { $script:ytdlPath = Join-Path (Get-YtdlBinDir) 'yt-dlp.exe' }
else { $script:ytdlPath = Join-Path (Get-YtdlBinDir) 'yt-dlp' }

# ffmpegのパス
# * macOSとLinuxは同じ名前の実行ファイルを使うため、OS・アーキテクチャごとの配置先(bin/<OS>-<アーキテクチャ>)を使う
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
