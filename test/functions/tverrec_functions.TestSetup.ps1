#----------------------------------------------------------------------
# tverrec_*_functions.Tests.ps1 の共通の準備
# * 各テストファイルのBeforeAllから読み込む(このファイルは、テストとしては実行されない)
#----------------------------------------------------------------------
# * パスに「test」「src」を含むディレクトリ配下でも正しく解決できるよう、リポジトリルートから組み立てる
$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$targetFile = Join-Path $script:repoRoot 'src/functions/tverrec_functions.ps1'
Write-Host ('　テスト対象: {0}' -f $targetFile)
$script:scriptRoot = Convert-Path (Join-Path $script:repoRoot 'src')
Set-Location $script:scriptRoot
$script:confDir = Convert-Path (Join-Path $script:repoRoot 'conf')
$script:msg = (Get-Content -Path (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json).'ja-JP'
# common_functions.ps1は読み込み時(Windowsのトースト通知の初期化)にこれらを参照するため、読み込む前に定義する
$script:libDir = Join-Path $script:repoRoot 'resources/lib'
$script:disableToastNotification = $false
. (Join-Path $script:scriptRoot 'functions/common_functions.ps1')
. (Join-Path $script:confDir 'system_setting.ps1')
# user_setting.ps1がない環境(クローン直後やCI)では一時的に作成し、テスト後に削除する
$script:userSettingPath = Join-Path $script:confDir 'user_setting.ps1'
$script:cleanupUserSetting = -not (Test-Path $script:userSettingPath)
if ($script:cleanupUserSetting) {
	@(
		'$script:downloadBaseDir = "./download"'
		'$script:downloadWorkDir = "./work"'
		'$script:saveBaseDir = "./save"'
	) | Set-Content -LiteralPath $script:userSettingPath
}
. $script:userSettingPath
# * 利用者のuser_setting.ps1の値に左右されないよう、テストに影響する設定を固定する(ランダムIPが有効だと、未設定のjpIPを参照して失敗するため)
$script:ytdlRandomIp = $false
. $targetFile
Write-Host ('　テスト対象の読み込みを行いました')
$script:downloadBaseDir = Join-Path $TestDrive 'download'
$script:sortVideoByMedia = $false
$script:sortVideoBySeries = $false
$script:addSeriesIdToDir = $false
$script:addSeriesName = $false
$script:addSeasonName = $false
$script:addBroadcastDate = $false
$script:addEpisodeNumber = $false
$script:videoContainerFormat = 'mp4'
$script:fileNameLengthMax = 255
New-Item -ItemType Directory -Path $script:downloadBaseDir -Force | Out-Null
