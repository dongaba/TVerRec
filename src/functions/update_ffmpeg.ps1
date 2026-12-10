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
# ffmpegのバージョンの取得
#----------------------------------------------------------------------
function Get-FfmpegBinaryVersion {
	<#
		.SYNOPSIS
			ffmpegを-versionで起動し、バージョンを返します。

		.DESCRIPTION
			指定したffmpegを起動し、終了コードが0で、1行目が「ffmpeg version」で始まる場合に、
			Patternに一致した部分(Group番目)をバージョンとして返します。Patternに一致しない場合は空文字を返します。
			起動できない、終了コードが0でない、「ffmpeg version」の行がない場合は$nullを返します。

		.PARAMETER Path
			ffmpegのパスを指定します。

		.PARAMETER Pattern
			1行目からバージョンを取り出す正規表現を指定します。

		.PARAMETER Group
			バージョンとして返す、正規表現のグループの番号を指定します。

		.OUTPUTS
			[String]
			バージョン。起動できなければ$null。
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][String]$Pattern,
		[Parameter(Mandatory = $true)][Int]$Group
	)
	if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
	try {
		$output = @(& $Path -version 2>$null)
		if ($LASTEXITCODE -ne 0) { return $null }
	} catch { return $null }
	if (($output.Count -eq 0) -or ([String]$output[0] -notmatch '^ffmpeg version ')) { return $null }
	if ([String]$output[0] -cmatch $Pattern) { return $matches[$Group] }
	return ''
}

#----------------------------------------------------------------------
# 展開したffmpegの確認と配置
#----------------------------------------------------------------------
function Install-FfmpegFromWorkDir {
	<#
		.SYNOPSIS
			作業ディレクトリに展開したffmpeg・ffprobe・ffplayを確認してから、配置先のものと入れ替えます。

		.DESCRIPTION
			1. 展開したffmpegが見つからなければ、配置の失敗を警告して終了します。
			2. 展開したffmpegが起動できない(バージョンを取得できない)か、ffprobeがなければ、バージョン確認の失敗を警告して終了します。
			3. 入れ替えの直前に、配置先のffmpegのバージョンをもう一度確認し、すでに最新(他のマシンが更新済み)なら、入れ替えずに終了します。
			4. ffprobe→ffplay→ffmpegの順に、Install-ToolFileで入れ替えます(ffmpegを最後にします)。失敗したら配置の失敗を警告して終了します。
			どの段階で終了しても、配置先の動くffmpegはそのまま残ります。

		.PARAMETER SourceDir
			展開したffmpeg・ffprobe・ffplayがあるディレクトリを指定します。

		.PARAMETER FfmpegPath
			配置先のffmpegのパスを指定します。

		.PARAMETER LatestVersion
			最新のバージョンを指定します。

		.PARAMETER Pattern
			ffmpegの-versionの1行目からバージョンを取り出す正規表現を指定します。

		.PARAMETER Group
			バージョンとして使う、正規表現のグループの番号を指定します。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$SourceDir,
		[Parameter(Mandatory = $true)][String]$FfmpegPath,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$LatestVersion,
		[Parameter(Mandatory = $true)][String]$Pattern,
		[Parameter(Mandatory = $true)][Int]$Group
	)
	$ext = if ($IsWindows) { '.exe' } else { '' }
	$binDir = Split-Path -Parent $FfmpegPath
	$newFfmpeg = Join-Path $SourceDir ('ffmpeg{0}' -f $ext)
	if (!(Test-Path -LiteralPath $newFfmpeg -PathType Leaf)) { Write-Warning ($script:msg.ToolDeployFailed -f 'ffmpeg') ; return }
	# 展開したffmpegが起動できることと、ffprobeがあることを、配置先と入れ替える前に確認する
	if (!$IsWindows) { foreach ($file in @(Get-ChildItem -LiteralPath $SourceDir -Filter 'ff*' -File)) { & chmod a+x $file.FullName } }
	$newVersion = Get-FfmpegBinaryVersion -Path $newFfmpeg -Pattern $Pattern -Group $Group
	if (($null -eq $newVersion) -or !(Test-Path -LiteralPath (Join-Path $SourceDir ('ffprobe{0}' -f $ext)) -PathType Leaf)) {
		Write-Warning $script:msg.ToolVersionCheckFailed
		return
	}
	# 入れ替えの直前に、他のマシンがすでに最新にしていないか確認する
	$currentVersion = Get-FfmpegBinaryVersion -Path $FfmpegPath -Pattern $Pattern -Group $Group
	if (($null -ne $currentVersion) -and ($currentVersion -ne '') -and ($currentVersion -eq $LatestVersion)) {
		Write-Output ($script:msg.ToolUpToDate -f 'ffmpeg')
		return
	}
	# 配置(ffmpegを最後に入れ替える)
	Write-Output ($script:msg.ToolDeploy -f 'ffmpeg')
	try {
		foreach ($name in @('ffprobe', 'ffplay', 'ffmpeg')) {
			$source = Join-Path $SourceDir ('{0}{1}' -f $name, $ext)
			if (!(Test-Path -LiteralPath $source -PathType Leaf)) { continue }
			Install-ToolFile -Source $source -Destination (Join-Path $binDir ('{0}{1}' -f $name, $ext))
		}
	} catch { Write-Warning ($script:msg.ToolDeployFailed -f 'ffmpeg') ; return }
	Write-Output ($script:msg.ToolUpdated -f 'ffmpeg', $newVersion)
}

#----------------------------------------------------------------------
# ffmpegの更新(Windows)
#----------------------------------------------------------------------
function Update-FfmpegWindows {
	<#
		.SYNOPSIS
			Windows向けのffmpegを最新版に更新します。

		.DESCRIPTION
			GitHub(yt-dlp/FFmpeg-Builds)から、アーキテクチャに合ったZipを、OSの一時ディレクトリの作業ディレクトリに取得・展開し、
			展開したffmpegが起動できることを確認してから、配置先のものと入れ替えます。
			いずれかの手順に失敗した場合は、警告を表示して処理を中断します(配置先のffmpegは変わりません)。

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
	$versionPattern = 'ffmpeg version (\w*)-(\d+\.*\d*\.*\d*)'
	# 配置先(OS・アーキテクチャごとのディレクトリ)。ダウンロードや展開の作業は、OSの一時ディレクトリで行う
	$binDir = Split-Path -Parent $FfmpegPath
	if (!(Test-Path -LiteralPath $binDir -PathType Container)) { New-Item -ItemType Directory -Path $binDir -Force | Out-Null }
	# 入れ替えの途中で残った一時ファイルのうち、1日以上前のものだけを削除(他のマシンの入れ替え中のファイルは消さない)
	Remove-StaleToolTempFile -Path $binDir -Filter 'ff*.tmp'
	# ffmpegのバージョン取得(想定外の形式のバージョン表記でも未設定にならないよう、空にそろえる)
	$currentVersion = [String](Get-FfmpegBinaryVersion -Path $FfmpegPath -Pattern $versionPattern -Group 2)
	# ffmpegの最新バージョン取得
	$releases = 'https://github.com/yt-dlp/FFmpeg-Builds/wiki/Latest'
	$latestVersion = ''
	try {
		$latestRelease = Invoke-RestMethod -Uri $releases -Method 'GET' -TimeoutSec $script:timeoutSec
		if ($latestRelease -cmatch 'https://github.com/yt-dlp/FFmpeg-Builds/releases/download/autobuild-(\d+)-(\d+)-(\d+)-(\d+)-(\d+)/ffmpeg-(\w*)-(\d+\.*\d*\.*\d*)(.*)(-win64-gpl).zip') { $latestVersion = $matches[7] }
	} catch { Write-Warning ($script:msg.ToolLatestNotIdentified -f 'ffmpeg') ; return }
	# * 取得はできても形式が変わって最新バージョンを読み取れなかった場合も、取得失敗として中断する(未導入だと現在のバージョンも空のため「最新です」と誤表示し、導入されないため)
	if ([String]::IsNullOrWhiteSpace($latestVersion)) { Write-Warning ($script:msg.ToolLatestNotIdentified -f 'ffmpeg') ; return }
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
		try { $workDir = New-ToolWorkDir -Prefix 'tverrec-ffmpeg' }
		catch { Write-Warning ($script:msg.ToolDownloadFailed -f 'ffmpeg') ; return }
		try {
			# ダウンロード
			Write-Output ($script:msg.ToolDownload -f 'ffmpeg', $arch)
			$archivePath = Join-Path $workDir 'ffmpeg.zip'
			try { Invoke-WebRequest -Uri $downloadURL -OutFile $archivePath -TimeoutSec $script:timeoutSec }
			catch { Write-Warning ($script:msg.ToolDownloadFailed -f 'ffmpeg') ; return }
			# 展開
			Write-Output ($script:msg.ToolExtract -f 'ffmpeg')
			$extractDir = Join-Path $workDir 'extract'
			try { Expand-Zip -Path $archivePath -Destination $extractDir }
			catch { Write-Warning ($script:msg.ToolExtractFailed -f 'ffmpeg') ; return }
			# 確認と配置
			$sourceDir = @(Get-Item -Path ('{0}/ffmpeg-*-gpl/bin' -f $extractDir) -ErrorAction SilentlyContinue | Select-Object -First 1)
			$sourceDir = if ($sourceDir.Count -gt 0) { $sourceDir[0].FullName } else { $extractDir }
			Install-FfmpegFromWorkDir -SourceDir $sourceDir -FfmpegPath $FfmpegPath -LatestVersion $latestVersion -Pattern $versionPattern -Group 2
		} finally {
			# 作業ディレクトリは、成功・失敗にかかわらず削除する
			Write-Output $script:msg.ToolRemoveWorkingFiles
			Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
		}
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
			GitHub(yt-dlp/FFmpeg-Builds)から、アーキテクチャに合ったtar.xzを、OSの一時ディレクトリの作業ディレクトリに取得・展開し、
			展開したffmpegが起動できることを確認してから、配置先のものと入れ替えます(実行権限を付けます)。
			いずれかの手順に失敗した場合は、警告を表示して処理を中断します(配置先のffmpegは変わりません)。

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
	$versionPattern = 'ffmpeg version (\w*)-(\d+\.*\d*\.*\d*)'
	# 配置先(OS・アーキテクチャごとのディレクトリ)。ダウンロードや展開の作業は、OSの一時ディレクトリで行う
	$binDir = Split-Path -Parent $FfmpegPath
	if (!(Test-Path -LiteralPath $binDir -PathType Container)) { New-Item -ItemType Directory -Path $binDir -Force | Out-Null }
	# 入れ替えの途中で残った一時ファイルのうち、1日以上前のものだけを削除(他のマシンの入れ替え中のファイルは消さない)
	Remove-StaleToolTempFile -Path $binDir -Filter 'ff*.tmp'
	# ffmpegのバージョン取得(想定外の形式のバージョン表記でも未設定にならないよう、空にそろえる)
	$currentVersion = [String](Get-FfmpegBinaryVersion -Path $FfmpegPath -Pattern $versionPattern -Group 2)
	# ffmpegの最新バージョン取得
	$releases = 'https://github.com/yt-dlp/FFmpeg-Builds/wiki/Latest'
	$latestVersion = ''
	try {
		$latestRelease = Invoke-RestMethod -Uri $releases -Method 'GET' -TimeoutSec $script:timeoutSec
		if ($latestRelease -cmatch 'https://github.com/yt-dlp/FFmpeg-Builds/releases/download/autobuild-(\d+)-(\d+)-(\d+)-(\d+)-(\d+)/ffmpeg-(\w*)-(\d+\.*\d*\.*\d*)(.*)(-linux64-gpl).tar.xz') { $latestVersion = $matches[7] }
	} catch { Write-Warning ($script:msg.ToolLatestNotIdentified -f 'ffmpeg') ; return }
	# * 取得はできても形式が変わって最新バージョンを読み取れなかった場合も、取得失敗として中断する(未導入だと現在のバージョンも空のため「最新です」と誤表示し、導入されないため)
	if ([String]::IsNullOrWhiteSpace($latestVersion)) { Write-Warning ($script:msg.ToolLatestNotIdentified -f 'ffmpeg') ; return }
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
		try { $workDir = New-ToolWorkDir -Prefix 'tverrec-ffmpeg' }
		catch { Write-Warning ($script:msg.ToolDownloadFailed -f 'ffmpeg') ; return }
		try {
			# ダウンロード
			Write-Output ($script:msg.ToolDownload -f 'ffmpeg', $arch )
			$archivePath = Join-Path $workDir 'ffmpeg.tar.xz'
			try { Invoke-WebRequest -Uri $downloadURL -OutFile $archivePath -TimeoutSec $script:timeoutSec }
			catch { Write-Warning ($script:msg.ToolDownloadFailed -f 'ffmpeg') ; return }
			# 展開(tarの失敗は例外にならないため、終了コードも確認する)
			Write-Output ($script:msg.ToolExtract -f 'ffmpeg')
			$extractDir = Join-Path $workDir 'extract'
			try {
				New-Item -ItemType Directory -Path $extractDir -Force -ErrorAction Stop | Out-Null
				& tar Jxf $archivePath -C $extractDir
				if ($LASTEXITCODE -ne 0) { throw 'tar failed' }
			} catch { Write-Warning ($script:msg.ToolExtractFailed -f 'ffmpeg') ; return }
			# 確認と配置
			$sourceDir = @(Get-Item -Path ('{0}/ffmpeg-*-gpl/bin' -f $extractDir) -ErrorAction SilentlyContinue | Select-Object -First 1)
			$sourceDir = if ($sourceDir.Count -gt 0) { $sourceDir[0].FullName } else { $extractDir }
			Install-FfmpegFromWorkDir -SourceDir $sourceDir -FfmpegPath $FfmpegPath -LatestVersion $latestVersion -Pattern $versionPattern -Group 2
		} finally {
			# 作業ディレクトリは、成功・失敗にかかわらず削除する
			Write-Output $script:msg.ToolRemoveWorkingFiles
			Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
		}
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
			ffmpeg.martin-riedl.deから、ffmpeg・ffprobe・ffplayのZipを、OSの一時ディレクトリの作業ディレクトリに取得・展開し、
			展開したffmpegが起動できることを確認してから、配置先のものと入れ替えます(実行権限を付けます)。
			いずれかの手順に失敗した場合は、警告を表示して処理を中断します(配置先のffmpegは変わりません)。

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
	$versionPattern = 'ffmpeg version (\d+\.*\d*\.*\d*)'
	# 配置先(OS・アーキテクチャごとのディレクトリ)。ダウンロードや展開の作業は、OSの一時ディレクトリで行う
	$binDir = Split-Path -Parent $FfmpegPath
	if (!(Test-Path -LiteralPath $binDir -PathType Container)) { New-Item -ItemType Directory -Path $binDir -Force | Out-Null }
	# 入れ替えの途中で残った一時ファイルのうち、1日以上前のものだけを削除(他のマシンの入れ替え中のファイルは消さない)
	Remove-StaleToolTempFile -Path $binDir -Filter 'ff*.tmp'
	$downloadFiles = @('ffmpeg.zip', 'ffprobe.zip', 'ffplay.zip')
	# ffmpegのバージョン取得
	$currentVersion = [String](Get-FfmpegBinaryVersion -Path $FfmpegPath -Pattern $versionPattern -Group 1)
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
	# * 取得はできても形式が変わって最新バージョンを読み取れなかった場合も、取得失敗として中断する(未導入だと現在のバージョンも空のため「最新です」と誤表示し、導入されないため)
	# * ビルド番号が空だと、ダウンロードリンクの絞り込みが全件に一致して古いビルドを拾うおそれがあるため、ビルド番号も確認する
	if ([String]::IsNullOrWhiteSpace($latestVersion) -or [String]::IsNullOrWhiteSpace($latestBuild)) { Write-Warning ($script:msg.ToolLatestNotIdentified -f 'ffmpeg') ; return }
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
	try { $workDir = New-ToolWorkDir -Prefix 'tverrec-ffmpeg' }
	catch { Write-Warning ($script:msg.ToolDownloadFailed -f 'ffmpeg') ; return }
	try {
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
				Invoke-WebRequest -Uri ('{0}{1}' -f $uriBase, $downloadLink.href) -OutFile (Join-Path $workDir $file) -TimeoutSec $script:timeoutSec
			}
		} catch { Write-Warning ($script:msg.ToolDownloadFailed -f 'ffmpeg') ; return }
		# 展開(配置先のffmpegは、確認が済むまで消さない)
		Write-Output ($script:msg.ToolExtract -f 'ffmpeg')
		$extractDir = Join-Path $workDir 'extract'
		try { foreach ($file in $downloadFiles) { Expand-Zip -Path (Join-Path $workDir $file) -Destination $extractDir } }
		catch { Write-Warning ($script:msg.ToolExtractFailed -f 'ffmpeg') ; return }
		# 確認と配置
		Install-FfmpegFromWorkDir -SourceDir $extractDir -FfmpegPath $FfmpegPath -LatestVersion $latestVersion -Pattern $versionPattern -Group 1
	} finally {
		# 作業ディレクトリは、成功・失敗にかかわらず削除する
		Write-Output $script:msg.ToolRemoveWorkingFiles
		Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
	}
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
			ローカルのバージョンと異なる場合はダウンロードして、OS・アーキテクチャごとの配置先に配置します。
			OSごとの処理は、Update-FfmpegWindows、Update-FfmpegLinux、Update-FfmpegMacが行います。

		.OUTPUTS
			[Void]
			この関数は値を返しません。結果は標準出力と警告で通知します。

		.EXAMPLE
			Update-Ffmpeg

		.NOTES
			この関数は以下の処理を行います：
			1. 配置先に残った、1日以上前の入れ替えの途中ファイル(ff*.tmp)を削除
			2. ローカルと最新のffmpegのバージョンを取得して比較
			3. 異なる場合は、OSの一時ディレクトリでダウンロード・展開し、展開したffmpegが起動できることを確認
			4. 入れ替えの直前に、他のマシンが更新済みでないかを確認してから、配置先のffmpegと入れ替える
			いずれかの手順に失敗した場合は、警告を表示して処理を中断します(配置先のffmpegは変わりません)。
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
