###################################################################################
#
#		Windows用youtube-dl最新化処理スクリプト
#
###################################################################################
<#
	.SYNOPSIS
		TVerRecで使用するyt-dlpを最新バージョンに更新するスクリプト

	.DESCRIPTION
		yt-dlpの最新バージョンをダウンロードし、インストールします。
		複数のソースから選択してダウンロードできます：
		- yt-dlp（標準版）
		- ytdl-patched（パッチ適用版）
		- yt-dlp-nightly（開発版）

	.NOTES
		前提条件:
		- Windows、Linux、またはmacOS環境で実行する必要があります
		- PowerShell 7.0以上を推奨です
		- インターネット接続が必要です
		- TVerRecの設定ファイルが正しく設定されている必要があります
		- 設定ファイルでpreferredYoutubedlが正しく設定されている必要があります
		- 十分なディスク容量が必要です
		- 管理者権限が必要な場合があります

		対応ソース:
		1. yt-dlp (yt-dlp/yt-dlp)
		- 安定版
		- 一般利用向け
		2. ytdl-patched (ytdl-patched/ytdl-patched)
		- パッチ適用版
		- 追加機能対応
		3. yt-dlp-nightly (yt-dlp/yt-dlp-nightly-builds)
		- 開発版
		- 最新機能テスト用

		処理の流れ:
		1. 現在の環境確認
		1.1 設定の読み込み
		1.2 現在のバージョン確認
		2. 最新版の確認
		2.1 ソースの選択
		2.2 最新バージョンの取得
		3. 更新処理
		3.1 ダウンロード
		3.2 実行ファイルの配置
		4. 検証
		4.1 実行権限の設定
		4.2 バージョン確認

	.EXAMPLE
		# スクリプトの実行（デフォルトのソース）
		.\update_youtube-dl.ps1

	.OUTPUTS
		System.Void
		このスクリプトは以下の出力を行います：
		- 現在のyt-dlpのバージョン
		- 利用可能な最新バージョン
		- ダウンロードの進捗状況
		- 更新処理の結果
		- エラー発生時のエラーメッセージ
		- デバッグ情報（設定時）

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest
Add-Type -AssemblyName System.IO.Compression.FileSystem | Out-Null
# 単体で実行したときのために、yt-dlpの配置先を決める関数(Get-YtdlBinDir・Initialize-YtdlBinDir)を読み込む
if (!(Get-Command -Name 'Initialize-YtdlBinDir' -CommandType Function -ErrorAction Ignore)) { . (Join-Path $PSScriptRoot 'common_system_functions.ps1') }

#----------------------------------------------------------------------
# Zipファイルを解凍
#----------------------------------------------------------------------
function Expand-Zip {
	<#
		.SYNOPSIS
			Zipファイルを解凍します。

		.DESCRIPTION
			指定したZipファイルを、指定したディレクトリに解凍します。
			解凍先に同名のファイルがある場合は上書きします。

		.PARAMETER path
			解凍するZipファイルのパスを指定します。

		.PARAMETER destination
			解凍先のディレクトリのパスを指定します。

		.OUTPUTS
			[Void]

		.EXAMPLE
			Expand-Zip -Path "./ffmpeg.zip" -Destination "./bin"

		.NOTES
			Zipファイルが存在しない場合は例外を発生させます。
	#>
	[CmdletBinding()]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$path,
		[Parameter(Mandatory = $true)][String]$destination
	)
	Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $path)
	if (Test-Path -Path $path) {
		Write-Verbose ('Extracting {0} into {1}' -f $path, $destination)
		[System.IO.Compression.ZipFile]::ExtractToDirectory($path, $destination, $true)
		Write-Verbose ('Extracted {0}' -f $path)
	} else { throw ($script:msg.FileNotFound -f $path) }
	Remove-Variable -Name path, destination -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# youtube-dl(yt-dlp)を最新版に更新します。
#----------------------------------------------------------------------
function Update-Ytdl {
	<#
		.SYNOPSIS
			youtube-dl(yt-dlp)を最新版に更新します。

		.DESCRIPTION
			$script:preferredYoutubedlで指定されたyt-dlp/ytdl-patched/yt-dlp-nightlyの最新リリースをGitHubで確認し、
			ローカルのバージョンと異なる場合はダウンロードして、OS・アーキテクチャごとの配置先(Get-YtdlBinDir)に配置します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。結果は標準出力と警告で通知します。

		.EXAMPLE
			Update-Ytdl

		.NOTES
			この関数は以下の処理を行います：
			1. 指定されたyoutube-dlの種類からGitHubのリポジトリを特定
			2. ローカルと最新のバージョンを取得して比較
			   macOS・Linuxでは、Pythonを内蔵したyt-dlpを使う。Pythonのスクリプトのyt-dlpが入っていれば、バージョンが同じでも入れ替える
			3. 異なる場合は、OSの一時ディレクトリにダウンロードし、起動できることを確認してから、配置先のyt-dlpと入れ替える(Windows以外は実行権限を付与)
			4. 配置後のバージョンを確認して表示
			いずれかの手順に失敗した場合は、警告を表示して処理を中断します。
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	[OutputType([Void])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# youtube-dl移動先相対Path
	# * ffmpegと同じく、OS・アーキテクチャごとの配置先(bin/<OS>-<アーキテクチャ>)に置く
	$ytdlBinDir = Get-YtdlBinDir
	if ($IsWindows) { $ytdlPath = Join-Path $ytdlBinDir 'yt-dlp.exe' }
	else { $ytdlPath = Join-Path $ytdlBinDir 'yt-dlp' }
	# -WhatIf指定時は、ダウンロード・配置をすべて行わない
	if (!$PSCmdlet.ShouldProcess($ytdlPath, 'Update yt-dlp')) { return }
	# 旧配置(bin直下)のyt-dlpがこの環境で動く場合は、先に引き継いでから更新の要否を判定する
	Initialize-YtdlBinDir
	if (!(Test-Path -LiteralPath $ytdlBinDir -PathType Container)) { New-Item -ItemType Directory -Path $ytdlBinDir -Force | Out-Null }
	# 入れ替えの途中で残った一時ファイルのうち、1日以上前のものだけを削除(他のマシンの入れ替え中のファイルは消さない)
	Remove-StaleToolTempFile -Path $ytdlBinDir -Filter 'yt-dlp*.tmp'

	# githubの設定
	$lookupTable = @{
		'yt-dlp'         = 'yt-dlp/yt-dlp'
		'ytdl-patched'   = 'ytdl-patched/ytdl-patched'
		'yt-dlp-nightly' = 'yt-dlp/yt-dlp-nightly-builds'
	}
	if ($lookupTable.ContainsKey($script:preferredYoutubedl)) { $repo = $lookupTable[$script:preferredYoutubedl] }
	else { Write-Warning ($script:msg.ToolInvalidSource -f $script:preferredYoutubedl) ; return }
	$releases = ('https://api.github.com/repos/{0}/releases' -f $repo)

	# youtube-dlのバージョン取得
	try {
		if (Test-Path $ytdlPath -PathType Leaf) { $currentVersion = (& $ytdlPath --version 2>$null) }
		else { $currentVersion = '' }
	} catch { $currentVersion = '' }

	# youtube-dlの最新バージョン取得
	try { $latestVersion = (Invoke-RestMethod -Uri $releases -Method 'GET' -TimeoutSec $script:timeoutSec)[0].Tag_Name }
	catch { Write-Warning ($script:msg.ToolLatestNotIdentified -f $script:preferredYoutubedl) ; return }
	# * 応答にタグ名がなかった場合も取得失敗として中断する(未導入だと現在のバージョンも空のため「最新です」と誤表示し、導入されないため)
	if ([String]::IsNullOrWhiteSpace($latestVersion)) { Write-Warning ($script:msg.ToolLatestNotIdentified -f $script:preferredYoutubedl) ; return }

	# macOS・Linuxでは、Pythonのインストールが要らないように、Pythonを内蔵したyt-dlpを使う(この環境用のものが配布されていなければ、Pythonのスクリプトを使う)
	# * Pythonのスクリプトのyt-dlpが入っている場合は、最新バージョンでも入れ替える
	$standaloneName = if ($IsWindows) { '' } else { Get-YtdlStandaloneName -Kind $script:preferredYoutubedl }
	$replaceScript = $standaloneName -and (Test-Path -LiteralPath $ytdlPath -PathType Leaf) -and !(Test-YtdlStandalone -Path $ytdlPath)

	# youtube-dlのダウンロード
	if ($latestVersion -eq $currentVersion -and !$replaceScript) {
		Write-Output ('')
		Write-Output ($script:msg.ToolUpToDate -f $script:preferredYoutubedl)
		Write-Output ($script:msg.ToolLocalVersion -f $currentVersion)
		Write-Output ($script:msg.ToolRemoteVersion -f $latestVersion)
	} else {
		Write-Output ('')
		if ($replaceScript) { Write-Output $script:msg.YtdlStandalone }
		else { Write-Warning ($script:msg.ToolOutdated -f $script:preferredYoutubedl) }
		Write-Output ($script:msg.ToolLocalVersion -f $currentVersion)
		Write-Output ($script:msg.ToolRemoteVersion -f $latestVersion)
		if ($script:preferredYoutubedl -eq 'yt-dlp-nightly') { $downloadFileName = 'yt-dlp' }
		else { $downloadFileName = $script:preferredYoutubedl }
		if (!$IsWindows) { $fileBeforeRename = $downloadFileName ; $fileAfterRename = 'yt-dlp' }
		else { $fileBeforeRename = ('{0}.exe' -f $downloadFileName) ; $fileAfterRename = 'yt-dlp.exe' }
		if ($standaloneName) { $fileBeforeRename = $standaloneName }
		Write-Output ($script:msg.ToolDownload -f $script:preferredYoutubedl, [String]([System.Runtime.InteropServices.RuntimeInformation]::OSDescription).split()[0..1])
		$ytdlFileLocation = Join-Path $ytdlBinDir $fileAfterRename
		# * ダウンロードと確認は、共有フォルダではなく、OSの一時ディレクトリの作業ディレクトリで行う(途中で失敗しても、配置先のyt-dlpは変わらない)
		try { $ytdlWorkDir = New-ToolWorkDir -Prefix 'tverrec-ytdl' }
		catch { Write-Warning ($script:msg.ToolDownloadFailed -f $script:preferredYoutubedl) ; return }
		try {
			$ytdlTempFile = Join-Path $ytdlWorkDir $fileAfterRename
			try {
				#ダウンロード
				$tag = (Invoke-RestMethod -Uri $releases -Method 'GET' -TimeoutSec $script:timeoutSec)[0].Tag_Name
				$downloadURL = ('https://github.com/{0}/releases/download/{1}/{2}' -f $repo, $tag, $fileBeforeRename)
				Invoke-WebRequest -Uri $downloadURL -Out $ytdlTempFile -TimeoutSec $script:timeoutSec
				# 空のファイルや、ファイルができていない場合は失敗とする
				if (!(Test-Path -LiteralPath $ytdlTempFile -PathType Leaf) -or ((Get-Item -LiteralPath $ytdlTempFile).Length -eq 0)) { throw 'empty download' }
			} catch { Write-Warning ($script:msg.ToolDownloadFailed -f $script:preferredYoutubedl) ; return }
			# ダウンロードしたyt-dlpが起動できる(--versionが成功し、空でない出力が取れる)ことを、配置先と入れ替える前に確認する
			if (!$IsWindows) { (& chmod a+x $ytdlTempFile) }
			$newVersion = ''
			try {
				$newVersion = (@(& $ytdlTempFile --version 2>$null) -join '').Trim()
				if ($LASTEXITCODE -ne 0) { $newVersion = '' }
			} catch { $newVersion = '' }
			if (!$newVersion) { Write-Warning $script:msg.ToolVersionCheckFailed ; return }
			# 配置先と同じディレクトリに一時ファイルとしてコピーしてから、名前の変更で入れ替える
			try { Install-ToolFile -Source $ytdlTempFile -Destination $ytdlFileLocation }
			catch { Write-Warning ($script:msg.ToolDeployFailed -f $script:preferredYoutubedl) ; return }
		} finally {
			# 作業ディレクトリは、成功・失敗にかかわらず削除する
			Remove-Item -LiteralPath $ytdlWorkDir -Recurse -Force -ErrorAction SilentlyContinue | Out-Null
		}

		# バージョンチェック
		try {
			$currentVersion = (& $ytdlPath --version)
			Write-Output ($script:msg.ToolUpdated -f $script:preferredYoutubedl, $currentVersion)
		} catch { Write-Warning $script:msg.ToolVersionCheckFailed ; return }

	}

	Remove-Variable -Name lookupTable, releases, ytdlPath, currentVersion, latestVersion, file, fileAfterRename, fileBeforeRename, tag, downloadURL, ytdlFileLocation, ytdlTempFile, ytdlBinDir, ytdlWorkDir, newVersion, standaloneName, replaceScript -ErrorAction SilentlyContinue
}

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# 環境設定と実行
#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# ドット読み込み(テストなど)のときは、関数の定義だけを行い、更新処理は実行しない
if ($MyInvocation.InvocationName -ne '.') {
	try {
		if ($myInvocation.MyCommand.CommandType -eq 'ExternalScript') { $scriptRoot = Split-Path -Parent -Path (Split-Path -Parent -Path $myInvocation.MyCommand.Definition) }
		else { $scriptRoot = Convert-Path .. }
		Set-Location $script:scriptRoot
	} catch { throw '❌️ カレントディレクトリの設定に失敗しました。Failed to set current directory.' }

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
	if ( Test-Path (Join-Path $script:confDir 'system_setting.ps1') ) {
		try { . (Convert-Path (Join-Path $script:confDir 'system_setting.ps1')) }
		catch { throw ($script:msg.LoadSystemSettingFailed) }
	} else { throw ($script:msg.SystemSettingNotFound) }
	if ( Test-Path (Join-Path $script:confDir 'user_setting.ps1') ) {
		try { . (Convert-Path (Join-Path $script:confDir 'user_setting.ps1')) }
		catch { throw ($script:msg.LoadUserSettingFailed) }
	} elseif ($IsWindows) {
		Write-Output ($script:msg.UserSettingNeedsToBeCreated)
		try { & 'gui/gui_setting.ps1' }
		catch { throw ($script:msg.LoadSettingGUIFailed) }
		if ( Test-Path (Join-Path $script:confDir 'user_setting.ps1') ) {
			try { . (Convert-Path (Join-Path $script:confDir 'user_setting.ps1')) }
			catch { throw ($script:msg.LoadUserSettingFailed) }
		} else { throw ($script:msg.UserSettingNotCompleted) }
	} else { throw ($script:msg.UserSettingNotCompleted) }
	if ($script:preferredLanguage) {
		$script:msg = if (($script:langFile | Get-Member -MemberType NoteProperty | Select-Object -ExpandProperty Name).Contains($script:preferredLanguage)) { $script:langFile.$script:preferredLanguage }
		else { $defaultLang = 'en-US'; $script:langFile.$defaultLang }
	}

	Update-Ytdl
}
