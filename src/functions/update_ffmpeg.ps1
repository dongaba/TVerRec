###################################################################################
#
#		Windows用ffmpeg最新化処理スクリプト
#
###################################################################################
<#
	.SYNOPSIS
		TVerRecで使用するffmpegを最新バージョンに更新するスクリプト

	.DESCRIPTION
		ffmpegの最新バージョンをダウンロードし、インストールします。
		Windows、Linux、macOSの各プラットフォームに対応しています。
		以下の処理を実行します：
		1. 現在のバージョン確認
		2. 最新バージョンの確認
		3. 必要に応じたダウンロードと更新
		4. インストール後の検証

	.NOTES
		前提条件:
		- Windows、Linux、またはmacOS環境で実行する必要があります
		- PowerShell 7.0以上を推奨です
		- インターネット接続が必要です
		- TVerRecの設定ファイルが正しく設定されている必要があります
		- 十分なディスク容量が必要です
		- 管理者権限が必要な場合があります
		- プラットフォームに応じたアーキテクチャのサポートが必要です

		対応プラットフォーム:
		1. Windows
		- x64, Arm64, x86アーキテクチャに対応
		- yt-dlp/FFmpeg-Buildsからダウンロード
		2. Linux
		- x64, Arm64アーキテクチャに対応
		- yt-dlp/FFmpeg-Buildsからダウンロード
		3. macOS
		- Intel(amd64), Apple Silicon(arm64)に対応
		- ffmpeg.martin-riedl.deからダウンロード

		処理の流れ:
		1. 現在の環境確認
		1.1 OSとアーキテクチャの判定
		1.2 現在のバージョン確認
		2. 最新版の確認
		2.1 リポジトリの確認
		2.2 最新バージョンの取得
		3. 更新処理
		3.1 ダウンロード
		3.2 アーカイブの展開
		3.3 実行ファイルの配置
		4. 検証
		4.1 実行権限の設定
		4.2 バージョン確認

	.EXAMPLE
		# スクリプトの実行（デフォルト）
		.\update_ffmpeg.ps1

	.OUTPUTS
		System.Void
		このスクリプトは以下の出力を行います：
		- 現在のffmpegのバージョン
		- 利用可能な最新バージョン
		- ダウンロードの進捗状況
		- 更新処理の結果
		- エラー発生時のエラーメッセージ
		- デバッグ情報（設定時）
		- プラットフォームとアーキテクチャの情報

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest
Add-Type -AssemblyName System.IO.Compression.FileSystem | Out-Null
# 単体で実行したときのために、ffmpegの配置先を決める関数(Get-FfmpegBinDir・Initialize-FfmpegBinDir)を読み込む
if (!(Get-Command -Name 'Initialize-FfmpegBinDir' -CommandType Function -ErrorAction Ignore)) { . (Join-Path $PSScriptRoot 'common_system_functions.ps1') }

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
# ffmpegの更新(Windows)
#----------------------------------------------------------------------
function Update-FfmpegWindows {
	<#
		.SYNOPSIS
			Windows向けのffmpegを最新版に更新します。

		.DESCRIPTION
			GitHub(yt-dlp/FFmpeg-Builds)から、アーキテクチャに合ったZipを取得し、展開・配置します。
			いずれかの手順に失敗した場合は、警告を表示して処理を中断します。

		.PARAMETER FfmpegPath
			配置先のffmpegのパスを指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。結果は標準出力と警告で通知します。
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][String]$FfmpegPath)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (!$PSCmdlet.ShouldProcess($FfmpegPath, 'Update ffmpeg')) { return }
	# 配置先(OS・アーキテクチャごとのディレクトリ)。ダウンロードや展開の作業もここで行う
	$binDir = Split-Path -Parent $FfmpegPath
	if (!(Test-Path -LiteralPath $binDir -PathType Container)) { New-Item -ItemType Directory -Path $binDir -Force | Out-Null }
	# 残っているかもしれない中間ファイルを削除
	Remove-Item -Path ('{0}/ffmpeg-*-gpl*' -f $binDir) -Force -Recurse -ErrorAction SilentlyContinue | Out-Null
	Remove-Item -LiteralPath (Join-Path $binDir 'ffmpeg.zip') -Force -ErrorAction SilentlyContinue | Out-Null
	# ffmpegのバージョン取得(想定外の形式のバージョン表記でも未設定にならないよう、先に空で初期化)
	$currentVersion = ''
	try {
		if (Test-Path $ffmpegPath -PathType Leaf) {
			$ffmpegFileVersion = (& $ffmpegPath -version)
			if ($ffmpegFileVersion[0] -cmatch 'ffmpeg version (\w*)-(\d+\.*\d*\.*\d*)') { $currentVersion = $matches[2] }
		} else { $currentVersion = '' }
	} catch { $currentVersion = '' }
	# ffmpegの最新バージョン取得
	$releases = 'https://github.com/yt-dlp/FFmpeg-Builds/wiki/Latest'
	try {
		$latestRelease = Invoke-RestMethod -Uri $releases -Method 'GET' -TimeoutSec $script:timeoutSec
		if ($latestRelease -cmatch 'https://github.com/yt-dlp/FFmpeg-Builds/releases/download/autobuild-(\d+)-(\d+)-(\d+)-(\d+)-(\d+)/ffmpeg-(\w*)-(\d+\.*\d*\.*\d*)(.*)(-win64-gpl).zip') { $latestVersion = $matches[7] }
	} catch { Write-Warning ($script:msg.ToolLatestNotIdentified -f 'ffmpeg') ; return }
	if ($currentVersion -eq $latestVersion) {
		Write-Output ('')
		Write-Output ($script:msg.ToolUpToDate -f 'ffmpeg')
		Write-Output ($script:msg.ToolLocalVersion -f $currentVersion)
		Write-Output ($script:msg.ToolRemoteVersion -f $latestVersion)
		return
	} else {
		Write-Output ('')
		Write-Warning ($script:msg.ToolOutdated -f 'ffmpeg')
		Write-Output ($script:msg.ToolLocalVersion -f $currentVersion)
		Write-Output ($script:msg.ToolRemoteVersion -f $latestVersion)
	}
	# アーキテクチャごとのURLパターン
	$arch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture
	$pattern = switch ($arch) {
		'X64' { '-win64-gpl' ; break }
		'Arm64' { '-winarm64-gpl' ; break }
		'X86' { '-win32-gpl' ; break }
		Default { '-win32-gpl' }
	}
	if ($latestRelease -cmatch "https://github.com/yt-dlp/FFmpeg-Builds/releases/download/autobuild-(.*)(${pattern}).zip") {
		$downloadURL = $matches[0]
		# ダウンロード
		Write-Output ($script:msg.ToolDownload -f 'ffmpeg', $arch)
		try { Invoke-WebRequest -Uri $downloadURL -OutFile (Join-Path $binDir 'ffmpeg.zip') -TimeoutSec $script:timeoutSec }
		catch { Write-Warning ($script:msg.ToolDownloadFailed -f 'ffmpeg') ; return }
		# 展開
		Write-Output ($script:msg.ToolExtract -f 'ffmpeg')
		try { Expand-Zip -Path (Join-Path $binDir 'ffmpeg.zip') -Destination $binDir }
		catch { Write-Warning ($script:msg.ToolExtractFailed -f 'ffmpeg') ; return }
		# 配置
		Write-Output ($script:msg.ToolDeploy -f 'ffmpeg')
		# * ワイルドカードが何にも一致しない場合、Move-Itemはエラーにならないため、先に対象があることを確認する
		try {
			$deployFiles = @(Get-Item -Path ('{0}/ffmpeg-*-gpl/bin/ff*.exe' -f $binDir) -ErrorAction Stop)
			if ($deployFiles.Count -eq 0) { throw 'ffmpeg to deploy was not found.' }
			Move-Item -LiteralPath $deployFiles.FullName -Destination $binDir -Force -ErrorAction Stop | Out-Null
		} catch { Write-Warning ($script:msg.ToolDeployFailed -f 'ffmpeg') ; return }
		# ゴミ掃除
		Write-Output $script:msg.ToolRemoveWorkingFiles
		Remove-Item -Path ('{0}/ffmpeg-*-gpl' -f $binDir) -Force -Recurse -ErrorAction SilentlyContinue | Out-Null
		Remove-Item -LiteralPath (Join-Path $binDir 'ffmpeg.zip') -Force -ErrorAction SilentlyContinue | Out-Null
		# バージョンチェック
		try {
			$ffmpegFileVersion = (& $ffmpegPath -version)
			if ($ffmpegFileVersion[0] -cmatch 'ffmpeg version (\w*)-(\d+\.*\d*\.*\d*)') { $currentVersion = $matches[2] }
			Write-Output ($script:msg.ToolUpdated -f 'ffmpeg', $currentVersion)
		} catch { Write-Warning $script:msg.ToolVersionCheckFailed ; return }
	}
}

#----------------------------------------------------------------------
# ffmpegの更新(Linux)
#----------------------------------------------------------------------
function Update-FfmpegLinux {
	<#
		.SYNOPSIS
			Linux向けのffmpegを最新版に更新します。

		.DESCRIPTION
			GitHub(yt-dlp/FFmpeg-Builds)から、アーキテクチャに合ったtar.xzを取得し、展開・配置して、実行権限を付与します。
			いずれかの手順に失敗した場合は、警告を表示して処理を中断します。

		.PARAMETER FfmpegPath
			配置先のffmpegのパスを指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。結果は標準出力と警告で通知します。
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][String]$FfmpegPath)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (!$PSCmdlet.ShouldProcess($FfmpegPath, 'Update ffmpeg')) { return }
	# 配置先(OS・アーキテクチャごとのディレクトリ)。ダウンロードや展開の作業もここで行う
	$binDir = Split-Path -Parent $FfmpegPath
	if (!(Test-Path -LiteralPath $binDir -PathType Container)) { New-Item -ItemType Directory -Path $binDir -Force | Out-Null }
	# 残っているかもしれない中間ファイルを削除
	Remove-Item -Path ('{0}/ffmpeg-*-gpl*' -f $binDir) -Force -Recurse -ErrorAction SilentlyContinue | Out-Null
	Remove-Item -LiteralPath (Join-Path $binDir 'ffmpeg.tar.xz') -Force -ErrorAction SilentlyContinue | Out-Null
	# ffmpegのバージョン取得(想定外の形式のバージョン表記でも未設定にならないよう、先に空で初期化)
	$currentVersion = ''
	try {
		if (Test-Path $ffmpegPath -PathType Leaf) {
			$ffmpegFileVersion = (& $ffmpegPath -version)
			if ($ffmpegFileVersion[0] -cmatch 'ffmpeg version (\w*)-(\d+\.*\d*\.*\d*)') { $currentVersion = $matches[2] }
		} else { $currentVersion = '' }
	} catch { $currentVersion = '' }
	# ffmpegの最新バージョン取得
	$releases = 'https://github.com/yt-dlp/FFmpeg-Builds/wiki/Latest'
	try {
		$latestRelease = Invoke-RestMethod -Uri $releases -Method 'GET' -TimeoutSec $script:timeoutSec
		if ($latestRelease -cmatch 'https://github.com/yt-dlp/FFmpeg-Builds/releases/download/autobuild-(\d+)-(\d+)-(\d+)-(\d+)-(\d+)/ffmpeg-(\w*)-(\d+\.*\d*\.*\d*)(.*)(-linux64-gpl).tar.xz') { $latestVersion = $matches[7] }
	} catch { Write-Warning ($script:msg.ToolLatestNotIdentified -f 'ffmpeg') ; return }
	if ($currentVersion -eq $latestVersion) {
		Write-Output ('')
		Write-Output ($script:msg.ToolUpToDate -f 'ffmpeg')
		Write-Output ($script:msg.ToolLocalVersion -f $currentVersion)
		Write-Output ($script:msg.ToolRemoteVersion -f $latestVersion)
		return
	} else {
		Write-Output ('')
		Write-Warning ($script:msg.ToolOutdated -f 'ffmpeg')
		Write-Output ($script:msg.ToolLocalVersion -f $currentVersion)
		Write-Output ($script:msg.ToolRemoteVersion -f $latestVersion)
	}
	# アーキテクチャごとのURLパターン
	$pattern = @{
		'arm64' = @('aarch64', 'armv8')
		'64'    = @('x86_64', 'ia64')
	}
	# アーキテクチャに対応するCPUタイプを取得
	$arch = (& uname -m).ToLower()
	$cpu = $pattern.GetEnumerator().where({ $_.Value -contains $arch }) | Select-Object -ExpandProperty Key
	# CPUタイプが見つからない場合のエラーメッセージ
	if (-not $cpu) {
		Write-Warning ($script:msg.ToolArchitectureNotIdentified1 -f 'ffmpeg')
		Write-Warning ($script:msg.ToolArchitectureNotIdentified2 -f $arch, 'ffmpeg')
		return
	}
	if ($latestRelease -cmatch "https://github.com/yt-dlp/FFmpeg-Builds/releases/download/autobuild-(.*)(-linux${cpu}-gpl).tar.xz") {
		$downloadURL = $matches[0]
		# ダウンロード
		Write-Output ($script:msg.ToolDownload -f 'ffmpeg', $arch )
		try { Invoke-WebRequest -Uri $downloadURL -OutFile (Join-Path $binDir 'ffmpeg.tar.xz') -TimeoutSec $script:timeoutSec }
		catch { Write-Warning ($script:msg.ToolDownloadFailed -f 'ffmpeg') ; return }
		# 展開
		Write-Output ($script:msg.ToolExtract -f 'ffmpeg')
		try { & tar Jxf (Join-Path $binDir 'ffmpeg.tar.xz') -C $binDir }
		catch { Write-Warning ($script:msg.ToolExtractFailed -f 'ffmpeg') ; return }
		# 配置
		Write-Output ($script:msg.ToolDeploy -f 'ffmpeg')
		# * ワイルドカードが何にも一致しない場合、Move-Itemはエラーにならないため、先に対象があることを確認する
		try {
			$deployFiles = @(Get-Item -Path ('{0}/ffmpeg-*-gpl/bin/ff*' -f $binDir) -ErrorAction Stop)
			if ($deployFiles.Count -eq 0) { throw 'ffmpeg to deploy was not found.' }
			Move-Item -LiteralPath $deployFiles.FullName -Destination $binDir -Force -ErrorAction Stop | Out-Null
		} catch { Write-Warning ($script:msg.ToolDeployFailed -f 'ffmpeg') ; return }
		# ゴミ掃除
		Write-Output $script:msg.ToolRemoveWorkingFiles
		Remove-Item -Path ('{0}/ffmpeg-*-gpl' -f $binDir) -Force -Recurse -ErrorAction SilentlyContinue | Out-Null
		Remove-Item -LiteralPath (Join-Path $binDir 'ffmpeg.tar.xz') -Force -ErrorAction SilentlyContinue | Out-Null
		# 実行権限の付与
		& chmod a+x $ffmpegPath
		& chmod a+x ($ffmpegPath).Replace('ffmpeg', 'ffprobe')
		# バージョンチェック
		try {
			$ffmpegFileVersion = (& $ffmpegPath -version)
			if ($ffmpegFileVersion[0] -cmatch 'ffmpeg version (\w*)-(\d+\.*\d*\.*\d*)') { $currentVersion = $matches[2] }
			Write-Output ($script:msg.ToolUpdated -f 'ffmpeg', $currentVersion)
		} catch { Write-Warning $script:msg.ToolVersionCheckFailed ; return }
	}
}

#----------------------------------------------------------------------
# ffmpegの更新(macOS)
#----------------------------------------------------------------------
function Update-FfmpegMac {
	<#
		.SYNOPSIS
			macOS向けのffmpegを最新版に更新します。

		.DESCRIPTION
			ffmpeg.martin-riedl.deから、ffmpeg・ffprobe・ffplayのZipを取得し、展開して、実行権限を付与します。
			いずれかの手順に失敗した場合は、警告を表示して処理を中断します。

		.PARAMETER FfmpegPath
			配置先のffmpegのパスを指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。結果は標準出力と警告で通知します。
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][String]$FfmpegPath)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (!$PSCmdlet.ShouldProcess($FfmpegPath, 'Update ffmpeg')) { return }
	# 配置先(OS・アーキテクチャごとのディレクトリ)。ダウンロードや展開の作業もここで行う
	$binDir = Split-Path -Parent $FfmpegPath
	if (!(Test-Path -LiteralPath $binDir -PathType Container)) { New-Item -ItemType Directory -Path $binDir -Force | Out-Null }
	# 残っているかもしれない中間ファイルを削除
	$downloadFiles = @('ffmpeg.zip', 'ffprobe.zip', 'ffplay.zip')
	foreach ($file in $downloadFiles) { Remove-Item -LiteralPath (Join-Path $binDir $file) -Force -ErrorAction SilentlyContinue | Out-Null }
	# ffmpegのバージョン取得
	try {
		if (Test-Path $ffmpegPath -PathType Leaf) {
			$ffmpegFileVersion = (& $ffmpegPath -version)
			if ($ffmpegFileVersion[0] -cmatch 'ffmpeg version (\d+\.*\d*\.*\d*)') { $currentVersion = $matches[1] }
			else { $currentVersion = '' }
		} else { $currentVersion = '' }
	} catch { $currentVersion = '' }
	# ffmpegの最新バージョン取得
	$arch = (& uname -m | tr '[:upper:]' '[:lower:]').Replace('x86_64', 'amd64')
	$ffmpegReleases = ('https://ffmpeg.martin-riedl.de/info/history/macos/{0}/release' -f $arch)
	$ffmpegReleaseInfo = ''
	$latestVersion = ''
	$latestBuild = ''
	try {
		$ffmpegReleaseInfo = (Invoke-WebRequest -Uri $ffmpegReleases -TimeoutSec $script:timeoutSec).links.href[0]
		if ($ffmpegReleaseInfo -cmatch ('{0}/(\d+)_(.+)' -f $arch)) { $latestBuild = $matches[1] ; $latestVersion = $matches[2] }
	} catch { Write-Warning ($script:msg.ToolLatestNotIdentified -f 'ffmpeg') ; return }
	if ($currentVersion -eq $latestVersion) {
		Write-Output ('')
		Write-Output ($script:msg.ToolUpToDate -f 'ffmpeg')
		Write-Output ($script:msg.ToolLocalVersion -f $currentVersion)
		Write-Output ($script:msg.ToolRemoteVersion -f $latestVersion)
		return
	} else {
		Write-Output ('')
		Write-Warning ($script:msg.ToolOutdated -f 'ffmpeg')
		Write-Output ($script:msg.ToolLocalVersion -f $currentVersion)
		Write-Output ($script:msg.ToolRemoteVersion -f $latestVersion)
	}
	# ダウンロード
	Write-Output ($script:msg.ToolDownload -f 'ffmpeg', 'Mac')
	try {
		$uriBase = 'https://ffmpeg.martin-riedl.de/'
		$uriBasePage = Invoke-WebRequest -Uri $uriBase -TimeoutSec $script:timeoutSec
		foreach ($file in $downloadFiles) {
			$downloadLink = $uriBasePage.links.where({
					$_.href -match $arch `
						-and $_.href -match $latestBuild `
						-and $_.outerHTML -match $file `
						-and $_.href -notmatch '.sha256'
				}) | Select-Object -First 1
			Invoke-WebRequest -Uri ('{0}{1}' -f $uriBase, $downloadLink.href) -OutFile (Join-Path $binDir $file) -TimeoutSec $script:timeoutSec
		}
	} catch { Write-Warning ($script:msg.ToolDownloadFailed -f 'ffmpeg') ; return }
	# 展開
	Write-Output ($script:msg.ToolExtract -f 'ffmpeg')
	try {
		foreach ($file in $downloadFiles) {
			Remove-Item -LiteralPath (Join-Path $binDir $file.Replace('.zip', '')) -Force -ErrorAction SilentlyContinue | Out-Null
			Expand-Zip -Path (Join-Path $binDir $file) -Destination $binDir
		}
	} catch { Write-Warning ($script:msg.ToolExtractFailed -f 'ffmpeg') ; return }
	# ゴミ掃除
	Write-Output $script:msg.ToolRemoveWorkingFiles
	foreach ($file in $downloadFiles) { Remove-Item -LiteralPath (Join-Path $binDir $file) -Force -ErrorAction SilentlyContinue | Out-Null }
	# 実行権限の付与
		(& chmod a+x $ffmpegPath)
		(& chmod a+x ($ffmpegPath).Replace('ffmpeg', 'ffprobe'))
	# バージョンチェック
	try {
		$ffmpegFileVersion = (& $ffmpegPath -version)
		if ($ffmpegFileVersion[0] -cmatch 'ffmpeg version (\d+\.*\d*\.*\d*)') { $currentVersion = $matches[1] }
		Write-Output ($script:msg.ToolUpdated -f 'ffmpeg', $currentVersion)
	} catch { Write-Warning $script:msg.ToolVersionCheckFailed ; return }
}

#----------------------------------------------------------------------
# ffmpegを最新版に更新します。
#----------------------------------------------------------------------
function Update-Ffmpeg {
	<#
		.SYNOPSIS
			ffmpegを最新版に更新します。

		.DESCRIPTION
			GitHub(Windows/Linux)またはffmpeg.martin-riedl.de(macOS)から最新のffmpegを確認し、
			ローカルのバージョンと異なる場合はダウンロードして、binディレクトリに配置します。
			OSごとの処理は、Update-FfmpegWindows、Update-FfmpegLinux、Update-FfmpegMacが行います。

		.OUTPUTS
			[Void]
			この関数は値を返しません。結果は標準出力と警告で通知します。

		.EXAMPLE
			Update-Ffmpeg

		.NOTES
			この関数は以下の処理を行います：
			1. OSごとに、残っている中間ファイルを削除
			2. ローカルと最新のffmpegのバージョンを取得して比較
			3. 異なる場合は、ダウンロード・展開・配置・実行権限の付与を行う
			4. 配置後のffmpegのバージョンを確認して表示
			いずれかの手順に失敗した場合は、警告を表示して処理を中断します。
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	[OutputType([Void])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# ffmpeg移動先相対Path
	# * macOSとLinuxは同じ名前の実行ファイルを使うため、OS・アーキテクチャごとの配置先(bin/<OS>-<アーキテクチャ>)に置く
	if ($IsWindows) { $ffmpegPath = Join-Path (Get-FfmpegBinDir) './ffmpeg.exe' }
	else { $ffmpegPath = Join-Path (Get-FfmpegBinDir) 'ffmpeg' }
	# -WhatIf指定時は、ダウンロード・展開・配置・中間ファイルの削除をすべて行わない
	if (!$PSCmdlet.ShouldProcess($ffmpegPath, 'Update ffmpeg')) { return }
	# 旧配置(bin直下)のffmpegがこの環境で動く場合は、先に引き継いでから更新の要否を判定する
	Initialize-FfmpegBinDir

	switch ($true) {
		$IsWindows { Update-FfmpegWindows -FfmpegPath $ffmpegPath ; break }
		$IsLinux { Update-FfmpegLinux -FfmpegPath $ffmpegPath ; break }
		$IsMacOS { Update-FfmpegMac -FfmpegPath $ffmpegPath ; break }
		default {
			$os = [String][System.Environment]::OSVersion
			Write-Warning ($script:msg.ToolArchitectureNotIdentified1 -f 'ffmpeg')
			Write-Warning ($script:msg.ToolArchitectureNotIdentified2 -f $os, 'ffmpeg')
			return
		}
	}

	Remove-Variable -Name ffmpegPath, os -ErrorAction SilentlyContinue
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
	if ($script:scriptRoot.Contains(' ')) { throw '❌️ TVerRecはスペースを含むディレクトリに配置できません。TVerRec cannot be placed in directories containing space' }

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

	Update-Ffmpeg
}
