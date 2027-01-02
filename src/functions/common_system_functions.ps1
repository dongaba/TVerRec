###################################################################################
#
#		共通関数スクリプト(メモリ・ディスク・その他)
#
###################################################################################
<#
	.SYNOPSIS
		ガベージコレクションとディスク容量の確認の関数を定義します。

	.NOTES
		このファイルはcommon_functions.ps1から読み込まれます。
		単体で読み込まず、common_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#region ガーベッジコレクション
#----------------------------------------------------------------------
# ガーベッジコレクション
#----------------------------------------------------------------------
function Invoke-GarbageCollection() {
	<#
		.SYNOPSIS
			強制的にガベージコレクション (GC) を実行し、不要なメモリを解放します。

		.DESCRIPTION
			この関数は、.NET のガベージコレクタ ([System.GC]) を手動で実行し、
			メモリ管理を最適化するために 2 回の GC サイクルを実施します。
			1 回目の GC 実行後、保留中のファイナライザを処理し、
			再度 GC を実行することで、不要なメモリを最大限解放します。

		.INPUTS
			なし

		.OUTPUTS
			なし

		.EXAMPLE
			PS> Invoke-GarbageCollection
			強制的にガベージコレクションを実行し、不要なメモリを解放します。

		.LINK
			https://learn.microsoft.com/en-us/dotnet/standard/garbage-collection/

		.NOTES
			- この関数は通常の PowerShell スクリプト実行時には不要です。
			- 高メモリ使用状態が続くアプリケーションなど、明示的に GC を実行する必要がある場合に使用してください。
			- [System.GC]::Collect() は、.NET のメモリ管理によって自動的に実行されるため、過度に使用しないよう注意してください。
	#>
	[CmdletBinding()]
	[OutputType([Void])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	Write-Verbose -Message 'Starting garbage collection ...' ; [System.GC]::Collect()
	Write-Verbose -Message 'Waiting for pending finalizers ...' ; [System.GC]::WaitForPendingFinalizers()
	Write-Verbose -Message 'Performing a final pass of garbage collection ...' ; [System.GC]::Collect()
	Write-Verbose -Message 'Garbage collection completed.'
}
#endregion ガーベッジコレクション

#region ディスク監視
#----------------------------------------------------------------------
# ディレクトリの空き容量確認(MB)
#----------------------------------------------------------------------
function Get-RemainingCapacity {
	<#
		.SYNOPSIS
			指定したディレクトリの空き容量を取得する。

		.DESCRIPTION
			指定したディレクトリのあるドライブやファイルシステムの空き容量をMB単位で返す。

		.PARAMETER TargetDir
			空き容量を取得する対象ディレクトリ。

		.INPUTS
			System.String
			- チェックするディレクトリのパス。

		.OUTPUTS
			System.Int64
			- 指定したディレクトリのあるドライブの空き容量（MB単位）。

		.EXAMPLE
			PS> Get-RemainingCapacity -TargetDir "C:\Users"

			`C:\Users` のあるドライブの空き容量を取得。

		.EXAMPLE
			PS> Get-RemainingCapacity -TargetDir "/home/user"

			`/home/user` のあるファイルシステムの空き容量を取得。

		.NOTES
			- Windows では `Get-CimInstance` を使用。
			- Linux/macOS では `df` コマンドを実行。
			- UNC パス (`\\server\share`) の場合は `dir` コマンドを利用。
	#>
	[CmdletBinding()]
	[OutputType([Int64])]
	Param (
		[Parameter(Mandatory = $true, ValueFromPipeline = $true)][String]$TargetDir
	)
	process {
		Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $TargetDir)
		if ($IsWindows) {
			try {
				switch -Regex ($TargetDir) {
					'^[a-zA-Z]:' {
						# ローカルディスクまたはマウントされたネットワークドライブ (例: "C:\", "Z:\")
						$targetDrive = $TargetDir.Substring(0, 2)  # "C:" or "Z:"
						$freeSpace = (Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$targetDrive'").FreeSpace
						break
					}
					'^\\\\' {
						# UNC パス (例: "\\server\share")
						$targetRoot = ($TargetDir -replace '(^\\\\[^\\]+\\[^\\]+).*', '$1')  # \\server\share
						$freeSpace = (& cmd /c dir $targetRoot) | Select-Object -Last 1 | ForEach-Object { $_ -replace ',' -split '\s+' } | Select-Object -Index 3
						break
					}
					default { Write-Information ($script:msg.CapacityUnknown -f $TargetDir) ; $freeSpace = 9999999999 }
				}
			} catch { Write-Information ($script:msg.CapacityUnknown -f $TargetDir) ; $freeSpace = 9999999999 }
		} else {
			try {
				# * macOSのdfは、-Pだけだと512バイト単位で返すため、-kで1024バイト単位を指定する
				$freeSpace = [Int64](((& df -Pk $TargetDir) | Select-Object -Skip 1) -split '\s+')[3] * 1024
			} catch { Write-Information ($script:msg.CapacityUnknown -f $TargetDir) ; $freeSpace = 9999999999 }
		}
		return [Int64]($freeSpace / 1MB)
	}
}
#endregion ディスク監視

#region ffmpegの配置先
#----------------------------------------------------------------------
# ffmpegの配置先ディレクトリの取得
#----------------------------------------------------------------------
function Get-FfmpegBinDir {
	<#
		.SYNOPSIS
			ffmpeg・ffprobeを配置するディレクトリのパスを返します。

		.DESCRIPTION
			TVerRecのディレクトリを複数のマシンから共有すると、同じ名前の実行ファイルを互いに上書きし合い、別のマシンで起動できなくなります。
			(macOSとLinuxはどちらも「ffmpeg」「ffprobe」を使い、Windowsもx64とarm64で同じ「ffmpeg.exe」「ffprobe.exe」を使います)
			これを避けるため、すべてのOSで「bin/<OS>-<アーキテクチャ>」(例: bin/windows-x64、bin/macos-arm64、bin/linux-x64)をffmpegの配置先にします。
			アーキテクチャは、実行中のPowerShellのプロセスのアーキテクチャ(Rosetta 2で動かしている場合はx64)を使います。

		.PARAMETER BaseDir
			binディレクトリのパスを指定します。省略時は$script:binDirを使います。

		.OUTPUTS
			[String]
			ffmpegの配置先ディレクトリのパス。

		.EXAMPLE
			Get-FfmpegBinDir
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $false)][String]$BaseDir = $script:binDir)
	$os = if ($IsWindows) { 'windows' } elseif ($IsMacOS) { 'macos' } elseif ($IsLinux) { 'linux' } else { 'unknown' }
	$arch = ([String][System.Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture).ToLowerInvariant()
	return (Join-Path $BaseDir ('{0}-{1}' -f $os, $arch))
}

#----------------------------------------------------------------------
# ffmpegの配置先ディレクトリの準備(旧配置からの引き継ぎ)
#----------------------------------------------------------------------
function Initialize-FfmpegBinDir {
	<#
		.SYNOPSIS
			ffmpegの配置先ディレクトリを作成し、旧配置(bin直下)のffmpegがこの環境で動く場合は引き継ぎます。

		.DESCRIPTION
			Get-FfmpegBinDirが返すディレクトリがなければ作成します。
			配置先にffmpegがなく、bin直下に旧配置のffmpegがある場合は、そのffmpegをこの環境で起動できるか(-versionが成功するか)を確認し、
			起動できたときだけ、ffmpeg・ffprobe・ffplayを配置先にコピーします。
			起動できない(別のOSやアーキテクチャ用の)ffmpegは引き継がず、ffmpegの更新処理でこの環境用のものをダウンロードさせます。
			コピーは一時ファイルに書いてから名前を変えるため、途中で失敗しても壊れたファイルは残りません。
			ファイル名は、Windowsではffmpeg.exe・ffprobe.exe・ffplay.exe、それ以外ではffmpeg・ffprobe・ffplayです。
			引き継いだあと(すでに引き継ぎ済みの場合も含む)、配置先のffmpegが起動できることを確認できたときだけ、旧配置(bin直下)のffmpeg・ffprobe・ffplayを削除します。
			削除は1ファイルずつ試し、失敗したもの(Windowsで別のマシンが実行中の場合など)は警告せずに残して、次回の起動でやり直します。
			旧配置がすべてなくなったときだけ、削除したことを表示します。
			旧配置のffmpegがこの環境で起動できないとき(別のOS・アーキテクチャ用のとき)は、そのOS・アーキテクチャの環境が引き継ぐまで、削除せずに残します。
			同じOS・アーキテクチャの別のマシンが、まだ引き継いでいない場合は、そのマシンのffmpegの更新処理がダウンロードします。

		.PARAMETER BaseDir
			binディレクトリのパスを指定します。省略時は$script:binDirを使います。

		.OUTPUTS
			[Void]
			この関数は値を返しません。配置先のパスはGet-FfmpegBinDirで取得してください。

		.EXAMPLE
			Initialize-FfmpegBinDir
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $false)][String]$BaseDir = $script:binDir)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$ffmpegBinDir = Get-FfmpegBinDir -BaseDir $BaseDir
	$ext = if ($IsWindows) { '.exe' } else { '' }
	try {
		if (!(Test-Path -LiteralPath $ffmpegBinDir -PathType Container)) { New-Item -ItemType Directory -Path $ffmpegBinDir -Force -ErrorAction Stop | Out-Null }
	} catch {
		Write-Warning ($script:msg.FfmpegBinDirInitFailed -f $ffmpegBinDir, $_.Exception.Message)
		return
	}
	$legacyFfmpeg = Join-Path $BaseDir ('ffmpeg{0}' -f $ext)
	if (!(Test-Path -LiteralPath $legacyFfmpeg -PathType Leaf)) { return }
	# 旧配置のffmpegが、このOS・アーキテクチャで起動できるか確認(起動できなければ、別のOS・アーキテクチャ用なので、触らない)
	$runnable = $false
	try {
		& $legacyFfmpeg -version *> $null
		$runnable = ($LASTEXITCODE -eq 0)
	} catch { $runnable = $false }
	if (!$runnable) { return }
	$legacyNames = @('ffmpeg', 'ffprobe', 'ffplay').ForEach({ '{0}{1}' -f $_, $ext })
	try {
		if (!(Test-Path -LiteralPath (Join-Path $ffmpegBinDir ('ffmpeg{0}' -f $ext)) -PathType Leaf)) {
			foreach ($name in $legacyNames) {
				$source = Join-Path $BaseDir $name
				if (!(Test-Path -LiteralPath $source -PathType Leaf)) { continue }
				$destination = Join-Path $ffmpegBinDir $name
				$tempPath = ('{0}.{1}.tmp' -f $destination, [Guid]::NewGuid().ToString('N'))
				try {
					Copy-Item -LiteralPath $source -Destination $tempPath -Force -ErrorAction Stop
					if (!$IsWindows) { & chmod a+x $tempPath }
					Move-Item -LiteralPath $tempPath -Destination $destination -Force -ErrorAction Stop
				} finally { Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue }
			}
			Write-Output ($script:msg.FfmpegLegacyMigrated -f $ffmpegBinDir)
		}
		# 配置先のffmpegが起動できること、旧配置にffprobeがあれば配置先にもあることを確認できたときだけ、旧配置を削除する
		# * 起動できないファイルを&で起動すると例外になるため、旧配置の確認と同じく、例外も起動できないものとして扱う(警告は出さない)
		$newRunnable = $false
		try {
			& (Join-Path $ffmpegBinDir ('ffmpeg{0}' -f $ext)) -version *> $null
			$newRunnable = ($LASTEXITCODE -eq 0)
		} catch { $newRunnable = $false }
		if (!$newRunnable) { return }
		$ffprobeName = 'ffprobe{0}' -f $ext
		if ((Test-Path -LiteralPath (Join-Path $BaseDir $ffprobeName) -PathType Leaf) -and !(Test-Path -LiteralPath (Join-Path $ffmpegBinDir $ffprobeName) -PathType Leaf)) { return }
		# * 1ファイルずつ削除を試す。Windowsでは別のマシンが実行中だと削除できないことがあるため、失敗しても警告せず、次回の起動でやり直す
		# * ffplayなど、旧配置にないファイルは削除しない
		$remaining = 0
		foreach ($name in $legacyNames) {
			$legacyPath = Join-Path $BaseDir $name
			if (!(Test-Path -LiteralPath $legacyPath -PathType Leaf)) { continue }
			try { Remove-Item -LiteralPath $legacyPath -Force -ErrorAction Stop }
			catch { $remaining++ }
		}
		if ($remaining -eq 0) { Write-Output ($script:msg.FfmpegLegacyRemoved -f $BaseDir) }
	} catch { Write-Warning ($script:msg.FfmpegBinDirInitFailed -f $ffmpegBinDir, $_.Exception.Message) }
}
#endregion ffmpegの配置先

#region yt-dlpの配置先
#----------------------------------------------------------------------
# yt-dlpの配置先ディレクトリの取得
#----------------------------------------------------------------------
function Get-YtdlBinDir {
	<#
		.SYNOPSIS
			yt-dlpを配置するディレクトリのパスを返します。

		.DESCRIPTION
			ffmpegと同じく、TVerRecのディレクトリを複数のマシンから共有したときに、同じ名前の実行ファイルを上書きし合わないよう、
			「bin/<OS>-<アーキテクチャ>」(例: bin/windows-x64、bin/macos-arm64、bin/linux-x64)をyt-dlpの配置先にします。
			配置先はGet-FfmpegBinDirと同じディレクトリです。
			yt-dlpのプラグイン(bin/yt-dlp-plugins)は全OS共通のため、配置先には移さず、Get-YtdlPluginDirが返すbin直下のディレクトリを使います。

		.PARAMETER BaseDir
			binディレクトリのパスを指定します。省略時は$script:binDirを使います。

		.OUTPUTS
			[String]
			yt-dlpの配置先ディレクトリのパス。

		.EXAMPLE
			Get-YtdlBinDir
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $false)][String]$BaseDir = $script:binDir)
	return (Get-FfmpegBinDir -BaseDir $BaseDir)
}

#----------------------------------------------------------------------
# yt-dlpの種類の読み替え
#----------------------------------------------------------------------
function Get-YtdlKind {
	<#
		.SYNOPSIS
			設定されたyt-dlpの種類から、実際に使う種類を返します。

		.DESCRIPTION
			サポートをやめたytdl-patched(2024年9月を最後に更新されていない)は、yt-dlpに読み替えます。それ以外は、そのまま返します。

		.PARAMETER Kind
			yt-dlpの種類($script:preferredYoutubedl)を指定します。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Kind)
	if ($Kind -eq 'ytdl-patched') { return 'yt-dlp' }
	return $Kind
}

#----------------------------------------------------------------------
# OSとCPUの種類を表す名前
#----------------------------------------------------------------------
function Get-RuntimeIdentifierName {
	<#
		.SYNOPSIS
			実行中の環境の、OSとCPUの種類を表す名前(linux-x64、osx-arm64など)を返します。

		.DESCRIPTION
			.NETが返す名前を使います。
			PowerShell 7.0(.NET Core 3.1)には、名前を返す機能がないので、OSとCPUの種類から、同じ形の名前を作ります。

		.PARAMETER Legacy
			.NETが返す名前を使わずに、OSとCPUの種類から名前を作ります(テスト用)。

		.OUTPUTS
			[String] OSとCPUの種類を表す名前
	#>
	[OutputType([String])]
	Param ([Switch]$Legacy)
	$property = [System.Runtime.InteropServices.RuntimeInformation].GetProperty('RuntimeIdentifier')
	if (!$Legacy -and ($null -ne $property)) { return [String]$property.GetValue($null) }
	# Alpine Linuxは、ほかのLinuxとは違うライブラリ(musl)を使う
	$os = if ($IsWindows) { 'win' } elseif ($IsMacOS) { 'osx' } elseif (Test-Path -LiteralPath '/etc/alpine-release') { 'linux-musl' } else { 'linux' }
	return ('{0}-{1}' -f $os, ([String][System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture).ToLowerInvariant())
}

#----------------------------------------------------------------------
# Pythonを内蔵したyt-dlpのファイル名
#----------------------------------------------------------------------
function Get-YtdlStandaloneName {
	<#
		.SYNOPSIS
			この環境で動く、Pythonを内蔵したyt-dlpの、配布元でのファイル名を返します。

		.PARAMETER Kind
			yt-dlpの種類($script:preferredYoutubedl)を指定します。

		.PARAMETER RuntimeIdentifier
			OSとアーキテクチャを表す名前を指定します。省略時は、実行中の環境のものを使います。

		.OUTPUTS
			[String] ファイル名。この環境用のものが配布されていない場合は空文字
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Kind,
		[Parameter(Mandatory = $false)][String]$RuntimeIdentifier = (Get-RuntimeIdentifierName)
	)
	if ($Kind -notin @('yt-dlp', 'yt-dlp-nightly')) { return '' }
	switch -Regex ($RuntimeIdentifier) {
		'^osx.*-(x64|arm64)$' { return 'yt-dlp_macos' }
		'^(linux-musl|alpine.*)-x64$' { return 'yt-dlp_musllinux' }
		'^(linux-musl|alpine.*)-arm64$' { return 'yt-dlp_musllinux_aarch64' }
		'^(linux|ubuntu.*|debian.*)-x64$' { return 'yt-dlp_linux' }
		'^(linux|ubuntu.*|debian.*)-arm64$' { return 'yt-dlp_linux_aarch64' }
	}
	return ''
}

#----------------------------------------------------------------------
# Pythonを内蔵したyt-dlpかどうか
#----------------------------------------------------------------------
function Test-YtdlStandalone {
	<#
		.SYNOPSIS
			yt-dlpが、Pythonを内蔵した実行ファイルかどうかを、先頭の「#!」の有無で確認します。

		.PARAMETER Path
			yt-dlpのパスを指定します。

		.OUTPUTS
			[Boolean] ファイルを読めない場合は$false
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	try {
		$stream = [System.IO.File]::OpenRead($Path)
		try { return !($stream.ReadByte() -eq 0x23 -and $stream.ReadByte() -eq 0x21) }
		finally { $stream.Dispose() }
	} catch { return $false }
}

#----------------------------------------------------------------------
# yt-dlpのプラグインのディレクトリの取得
#----------------------------------------------------------------------
function Get-YtdlPluginDir {
	<#
		.SYNOPSIS
			yt-dlpのプラグインを置くディレクトリ(bin/yt-dlp-plugins)のパスを返します。

		.DESCRIPTION
			yt-dlpは、実行ファイルと同じディレクトリのyt-dlp-pluginsを自動で読み込みますが、
			yt-dlpはOS・アーキテクチャごとの配置先(bin/<OS>-<アーキテクチャ>)に置くため、bin直下のプラグインは自動では読み込まれません。
			プラグインはPythonで書かれていて全OS共通のため、bin直下に置いたまま、yt-dlpの起動時に--plugin-dirsでこのディレクトリを渡します。

		.PARAMETER BaseDir
			binディレクトリのパスを指定します。省略時は$script:binDirを使います。

		.OUTPUTS
			[String]
			プラグインのディレクトリのパス。

		.EXAMPLE
			Get-YtdlPluginDir
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $false)][String]$BaseDir = $script:binDir)
	return (Join-Path $BaseDir 'yt-dlp-plugins')
}

#----------------------------------------------------------------------
# yt-dlpにプラグインのディレクトリを渡す引数の生成
#----------------------------------------------------------------------
function Get-YtdlPluginArgument {
	<#
		.SYNOPSIS
			yt-dlpにプラグインのディレクトリ(bin/yt-dlp-plugins)を読み込ませる引数を生成します。

		.DESCRIPTION
			yt-dlpはOS・アーキテクチャごとの配置先に置くため、bin直下の共通のプラグインは自動では読み込まれません。
			そのため「--plugin-dirs <bin>/yt-dlp-plugins」を渡します。
			--plugin-dirsだけでは、既定の探索先(ホームフォルダなど、TVerRecのフォルダの外)のプラグインも読み込まれるため、先に--no-plugin-dirsを渡して外します。
			--plugin-dirsに対応しているのはyt-dlpとyt-dlp-nightlyだけのため、それ以外では何も返しません。

		.PARAMETER AsCommandLine
			指定すると、Start-Processに渡すコマンドラインの形式(「--no-plugin-dirs」「--plugin-dirs "<パス>"」の2要素)で返します。
			省略時は、&演算子に渡す形式(「--no-plugin-dirs」「--plugin-dirs」「<パス>」の3要素)で返します。

		.OUTPUTS
			[String[]]
			yt-dlpの引数の配列。対象外の場合は空の配列。

		.EXAMPLE
			$ytdlArgs += Get-YtdlPluginArgument
	#>
	[OutputType([String[]])]
	Param ([Switch]$AsCommandLine)
	if ($script:preferredYoutubedl -notin @('yt-dlp', 'yt-dlp-nightly')) { return @() }
	$pluginDir = Get-YtdlPluginDir
	if ($AsCommandLine) { return @('--no-plugin-dirs', ('--plugin-dirs "{0}"' -f $pluginDir)) }
	return @('--no-plugin-dirs', '--plugin-dirs', $pluginDir)
}

#----------------------------------------------------------------------
# TVerRecに同梱していた、古いyt-dlpのプラグインの削除
#----------------------------------------------------------------------
function Remove-ObsoleteYtdlPlugin {
	<#
		.SYNOPSIS
			以前のTVerRecに同梱していた、TVer用のyt-dlpのプラグイン(tver.py)が残っていれば、削除します。

		.DESCRIPTION
			v3.3.9に同梱し、yt-dlpがTVerの仕様変更に対応したため、v3.4.0でなくしたものです。
			残っていると、yt-dlpに入っている新しい処理の代わりに使われ、ダウンロードできなくなります。
			中身が、TVerRecで配布したものと同じときだけ削除します(改行コードの違いは無視します)。利用者が自分で置いたり、書き換えたりしたものは、削除しません。
			削除に失敗した場合は、警告せずに残して、次回の起動でやり直します。

		.PARAMETER BaseDir
			binディレクトリのパスを指定します。省略時は$script:binDirを使います。

		.OUTPUTS
			[String]
			削除したときだけ、そのことを知らせるメッセージ。

		.EXAMPLE
			Remove-ObsoleteYtdlPlugin
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $false)][String]$BaseDir = $script:binDir)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$pluginPath = Join-Path (Get-YtdlPluginDir -BaseDir $BaseDir) 'tver/yt_dlp_plugins/extractor/tver.py'
	if (!(Test-Path -LiteralPath $pluginPath -PathType Leaf)) { return }
	# 配布したtver.pyのSHA256(改行コードをLFにそろえたもの)。v3.3.9に入っていたものと、その前にmasterブランチに入っていたもの
	$distributedHashes = @(
		'd2a48f9d85a42b8d823785f62e18fdebd0d8bec37d72dffdaa268d7d10c0f596'
		'cfe1a35a997d247c221ff203d02c5b4f804eaa04e25a447904046179f3b3850c'
	)
	try {
		$text = [IO.File]::ReadAllText($pluginPath).Replace("`r`n", "`n")
		$sha256 = [System.Security.Cryptography.SHA256]::Create()
		try { $hash = [BitConverter]::ToString($sha256.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($text))).Replace('-', '').ToLowerInvariant() }
		finally { $sha256.Dispose() }
		if ($hash -notin $distributedHashes) { return }
		Remove-Item -LiteralPath $pluginPath -Force -ErrorAction Stop
		Write-Output ($script:msg.YtdlPluginRemoved -f $pluginPath)
	} catch { Write-Debug ('Failed to remove {0}: {1}' -f $pluginPath, $_.Exception.Message) }
}

#----------------------------------------------------------------------
# yt-dlpの配置先ディレクトリの準備(旧配置からの引き継ぎ)
#----------------------------------------------------------------------
function Initialize-YtdlBinDir {
	<#
		.SYNOPSIS
			yt-dlpの配置先ディレクトリを作成し、旧配置(bin直下)のyt-dlpがこの環境で動く場合は引き継ぎます。

		.DESCRIPTION
			Get-YtdlBinDirが返すディレクトリがなければ作成します。
			bin直下に旧配置のyt-dlp(Windowsではyt-dlp.exe)があり、この環境で起動できる(--versionが成功する)ときだけ、次の処理をします。
			配置先にyt-dlpがなければ、一時ファイルに書いてから名前を変える方法で配置先にコピーします(途中で失敗しても壊れたファイルは残りません)。
			引き継いだあと(すでに引き継ぎ済みの場合も含む)、配置先のyt-dlpが起動できることを確認できたときだけ、旧配置のyt-dlpを削除します。
			削除に失敗した場合(Windowsで別のマシンが実行中の場合など)は、警告せずに残して、次回の起動でやり直します。
			旧配置のyt-dlpがこの環境で起動できないとき(別のOS・アーキテクチャ用のとき)は、そのOS・アーキテクチャの環境が引き継ぐまで、削除せずに残します。
			同じOS・アーキテクチャの別のマシンが、まだ引き継いでいない場合は、そのマシンのyt-dlpの更新処理がダウンロードします。
			プラグイン(bin/yt-dlp-plugins)は全OS共通のため、移動しません。

		.PARAMETER BaseDir
			binディレクトリのパスを指定します。省略時は$script:binDirを使います。

		.OUTPUTS
			[Void]
			この関数は値を返しません。配置先のパスはGet-YtdlBinDirで取得してください。

		.EXAMPLE
			Initialize-YtdlBinDir
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $false)][String]$BaseDir = $script:binDir)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$ytdlBinDir = Get-YtdlBinDir -BaseDir $BaseDir
	$ytdlName = if ($IsWindows) { 'yt-dlp.exe' } else { 'yt-dlp' }
	try {
		if (!(Test-Path -LiteralPath $ytdlBinDir -PathType Container)) { New-Item -ItemType Directory -Path $ytdlBinDir -Force -ErrorAction Stop | Out-Null }
	} catch {
		Write-Warning ($script:msg.YtdlBinDirInitFailed -f $ytdlBinDir, $_.Exception.Message)
		return
	}
	$legacyYtdl = Join-Path $BaseDir $ytdlName
	if (!(Test-Path -LiteralPath $legacyYtdl -PathType Leaf)) { return }
	# 旧配置のyt-dlpが、このOS・アーキテクチャで起動できるか確認(起動できなければ、別のOS・アーキテクチャ用なので、触らない)
	$runnable = $false
	try {
		& $legacyYtdl --version *> $null
		$runnable = ($LASTEXITCODE -eq 0)
	} catch { $runnable = $false }
	if (!$runnable) { return }
	$newYtdl = Join-Path $ytdlBinDir $ytdlName
	try {
		if (!(Test-Path -LiteralPath $newYtdl -PathType Leaf)) {
			$tempPath = ('{0}.{1}.tmp' -f $newYtdl, [Guid]::NewGuid().ToString('N'))
			try {
				Copy-Item -LiteralPath $legacyYtdl -Destination $tempPath -Force -ErrorAction Stop
				if (!$IsWindows) { & chmod a+x $tempPath }
				Move-Item -LiteralPath $tempPath -Destination $newYtdl -Force -ErrorAction Stop
			} finally { Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue }
			Write-Output ($script:msg.YtdlLegacyMigrated -f $ytdlBinDir)
		}
	} catch {
		Write-Warning ($script:msg.YtdlBinDirInitFailed -f $ytdlBinDir, $_.Exception.Message)
		return
	}
	# 配置先のyt-dlpが起動できることを確認できたときだけ、旧配置を削除する
	# * 起動できないファイルを&で起動すると例外になるため、例外も起動できないものとして扱う(警告は出さない)
	$newRunnable = $false
	try {
		& $newYtdl --version *> $null
		$newRunnable = ($LASTEXITCODE -eq 0)
	} catch { $newRunnable = $false }
	if (!$newRunnable) { return }
	# * Windowsでは別のマシンが実行中だと削除できないことがあるため、失敗しても警告せず、次回の起動でやり直す
	try {
		Remove-Item -LiteralPath $legacyYtdl -Force -ErrorAction Stop
		Write-Output ($script:msg.YtdlLegacyRemoved -f $BaseDir)
	} catch { Write-Debug ('Failed to remove {0}: {1}' -f $legacyYtdl, $_.Exception.Message) }
}
#endregion yt-dlpの配置先

#region ツールの更新の作業
#----------------------------------------------------------------------
# ツールの更新用の作業ディレクトリの作成
#----------------------------------------------------------------------
function New-ToolWorkDir {
	<#
		.SYNOPSIS
			ffmpeg・yt-dlpの更新で、ダウンロードと展開に使う作業ディレクトリを、OSの一時ディレクトリに作成します。

		.DESCRIPTION
			共有フォルダ上で作業すると、他のマシンの更新中のファイルと取り合いになるため、マシンごとのOSの一時ディレクトリの下に、
			「<Prefix>-<ランダムな文字列>」という名前のディレクトリを作ります。使い終わったら、呼び出し元で削除してください。
			作成できない場合は例外になります。

		.PARAMETER Prefix
			ディレクトリ名の先頭に付ける文字列を指定します(例: tverrec-ffmpeg)。

		.OUTPUTS
			[String]
			作成したディレクトリのパス。

		.EXAMPLE
			$workDir = New-ToolWorkDir -Prefix 'tverrec-ffmpeg'
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'OSの一時ディレクトリに作業用のディレクトリを作るだけの内部関数のため')]
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][String]$Prefix)
	$workDir = Join-Path ([System.IO.Path]::GetTempPath()) ('{0}-{1}' -f $Prefix, [Guid]::NewGuid().ToString('N'))
	New-Item -ItemType Directory -Path $workDir -Force -ErrorAction Stop | Out-Null
	return $workDir
}

#----------------------------------------------------------------------
# 確認済みのツールの実行ファイルを、配置先に入れ替え
#----------------------------------------------------------------------
function Install-ToolFile {
	<#
		.SYNOPSIS
			確認済みの実行ファイルを、配置先のファイルと入れ替えます。

		.DESCRIPTION
			作業ディレクトリ(OSの一時ディレクトリ)と配置先(共有フォルダ)は別のボリュームのため、直接移動するとコピーになり、
			途中で失敗すると壊れたファイルが配置先に残ります。
			そのため、配置先と同じディレクトリに「<名前>.<ランダムな文字列>.tmp」としてコピーしてから(Windows以外は実行権限を付けて)、
			同じボリューム内の名前の変更で、配置先のファイルと入れ替えます。
			失敗した場合は、途中のファイルを削除してから例外にします(配置先のファイルは変わりません)。

		.PARAMETER Source
			配置する実行ファイルのパスを指定します。

		.PARAMETER Destination
			配置先のファイルのパスを指定します。

		.OUTPUTS
			[Void]

		.EXAMPLE
			Install-ToolFile -Source $newFfmpeg -Destination $script:ffmpegPath
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$Source,
		[Parameter(Mandatory = $true)][String]$Destination
	)
	$tempPath = ('{0}.{1}.tmp' -f $Destination, [Guid]::NewGuid().ToString('N'))
	try {
		Copy-Item -LiteralPath $Source -Destination $tempPath -Force -ErrorAction Stop
		if (!$IsWindows) {
			& chmod a+x $tempPath
			if ($LASTEXITCODE -ne 0) { throw ('chmod failed: {0}' -f $tempPath) }
		}
		Move-Item -LiteralPath $tempPath -Destination $Destination -Force -ErrorAction Stop
	} finally { Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue }
}

#----------------------------------------------------------------------
# 入れ替えの途中で残った一時ファイルの削除
#----------------------------------------------------------------------
function Remove-StaleToolTempFile {
	<#
		.SYNOPSIS
			配置先のディレクトリに残った、入れ替えの途中の一時ファイル(*.tmp)のうち、1日以上前のものだけを削除します。

		.DESCRIPTION
			他のマシンが入れ替えている最中の一時ファイルを消さないよう、更新日時が1日以上前のものだけを削除します。
			削除に失敗しても、何もしません。

		.PARAMETER Path
			配置先のディレクトリのパスを指定します。

		.PARAMETER Filter
			対象のファイル名のパターンを指定します(例: ff*.tmp)。

		.OUTPUTS
			[Void]

		.EXAMPLE
			Remove-StaleToolTempFile -Path $binDir -Filter 'ff*.tmp'
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '古い一時ファイルを削除するだけの内部関数のため')]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][String]$Filter
	)
	if (!(Test-Path -LiteralPath $Path -PathType Container)) { return }
	$threshold = (Get-Date).AddDays(-1)
	foreach ($file in @(Get-ChildItem -LiteralPath $Path -Filter $Filter -File -ErrorAction SilentlyContinue)) {
		if ($file.LastWriteTime -lt $threshold) { Remove-Item -LiteralPath $file.FullName -Force -ErrorAction SilentlyContinue }
	}
}
#endregion ツールの更新の作業

#region プロセスの起動
#----------------------------------------------------------------------
# 最小化して起動するための部品の用意(Windows)
#----------------------------------------------------------------------
function Initialize-MinimizedLauncher {
	<#
		.SYNOPSIS
			Windowsで、最小化したウィンドウを、アクティブにしないで起動するための部品([TVerRec.MinimizedLauncher])を用意します。

		.DESCRIPTION
			WindowsのCreateProcessを直接呼び出す小さなクラスを、初回だけコンパイルします。

		.OUTPUTS
			[Boolean]
			使える場合は$true、コンパイルが禁止されているなどの理由で使えない場合は$falseを返します。
	#>
	[OutputType([Boolean])]
	Param ()
	if ('TVerRec.MinimizedLauncher' -as [Type]) { return $true }
	try {
		Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

namespace TVerRec {
	public static class MinimizedLauncher {
		[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
		private struct STARTUPINFO {
			public int cb;
			public string lpReserved, lpDesktop, lpTitle;
			public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
			public short wShowWindow, cbReserved2;
			public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
		}
		[StructLayout(LayoutKind.Sequential)]
		private struct PROCESS_INFORMATION {
			public IntPtr hProcess, hThread;
			public int dwProcessId, dwThreadId;
		}
		private const int STARTF_USESHOWWINDOW = 0x1, STARTF_USESTDHANDLES = 0x100;
		private const int CREATE_SUSPENDED = 0x4, CREATE_NEW_CONSOLE = 0x10;
		private const short SW_SHOWMINNOACTIVE = 7;

		[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
		private static extern bool CreateProcessW(string applicationName, StringBuilder commandLine, IntPtr processAttributes, IntPtr threadAttributes, bool inheritHandles, int creationFlags, IntPtr environment, string currentDirectory, ref STARTUPINFO startupInfo, out PROCESS_INFORMATION processInformation);
		[DllImport("kernel32.dll", SetLastError = true)]
		private static extern uint ResumeThread(IntPtr thread);
		[DllImport("kernel32.dll")]
		private static extern bool TerminateProcess(IntPtr process, uint exitCode);
		[DllImport("kernel32.dll")]
		private static extern bool CloseHandle(IntPtr handle);
		[DllImport("kernel32.dll")]
		private static extern IntPtr GetStdHandle(int stdHandle);

		public static Process Start(string filePath, string arguments, string workingDirectory, string standardErrorPath) {
			var startupInfo = new STARTUPINFO();
			startupInfo.cb = Marshal.SizeOf(typeof(STARTUPINFO));
			startupInfo.dwFlags = STARTF_USESHOWWINDOW;
			startupInfo.wShowWindow = SW_SHOWMINNOACTIVE;
			var commandLine = new StringBuilder("\"" + filePath + "\" " + arguments);
			PROCESS_INFORMATION processInformation;
			bool redirect = !string.IsNullOrEmpty(standardErrorPath);
			using (var errorStream = redirect ? new FileStream(standardErrorPath, FileMode.Create, FileAccess.Write, FileShare.ReadWrite | FileShare.Inheritable) : null) {
				if (redirect) {
					startupInfo.dwFlags |= STARTF_USESTDHANDLES;
					startupInfo.hStdInput = GetStdHandle(-10);
					startupInfo.hStdOutput = GetStdHandle(-11);
					startupInfo.hStdError = errorStream.SafeFileHandle.DangerousGetHandle();
				}
				// すぐに終了するプロセスでも、終了コードを取得できるように、止めた状態で起動し、プロセスのハンドルを開いてから動かす
				if (!CreateProcessW(null, commandLine, IntPtr.Zero, IntPtr.Zero, redirect, CREATE_SUSPENDED | CREATE_NEW_CONSOLE, IntPtr.Zero, workingDirectory, ref startupInfo, out processInformation)) throw new Win32Exception(Marshal.GetLastWin32Error());
			}
			try {
				var process = Process.GetProcessById(processInformation.dwProcessId);
				GC.KeepAlive(process.SafeHandle);
				if (ResumeThread(processInformation.hThread) == uint.MaxValue) throw new Win32Exception(Marshal.GetLastWin32Error());
				return process;
			} catch {
				TerminateProcess(processInformation.hProcess, 1);
				throw;
			} finally {
				CloseHandle(processInformation.hThread);
				CloseHandle(processInformation.hProcess);
			}
		}
	}
}
'@
		return $true
	} catch { Write-Debug ('MinimizedLauncher unavailable: {0}' -f $_.Exception.Message) ; return $false }
}

#----------------------------------------------------------------------
# アクティブにしないで、最小化したウィンドウでプロセスを起動(Windows)
#----------------------------------------------------------------------
function Start-MinimizedProcess {
	<#
		.SYNOPSIS
			Windowsで、入力中のウィンドウからフォーカスを移さないように、最小化したウィンドウでプロセスを起動します。

		.DESCRIPTION
			Start-Processの「-WindowStyle Minimized」は、最小化したウィンドウをアクティブにする表示方法(SW_SHOWMINIMIZED)で起動するため、入力中のウィンドウからフォーカスが移ります。
			アクティブにしない表示方法(SW_SHOWMINNOACTIVE)は、Start-Processでは指定できないので、WindowsのCreateProcessを直接呼び出します。
			終了は待ちません。

		.PARAMETER FilePath
			起動するプログラムのパスを指定します。

		.PARAMETER ArgumentList
			プログラムに渡す引数の文字列を指定します。

		.PARAMETER RedirectStandardError
			標準エラーを書き出すファイルのパスを指定します。省略すると、起動したウィンドウに表示されます。

		.OUTPUTS
			[System.Diagnostics.Process]
			起動したプロセス。起動できなかったときは、例外を発生させます。

		.NOTES
			Windows以外では使えません。
			Add-Typeが使えない環境では、フォーカスは移りますが、これまでと同じStart-Processで起動します。

		.EXAMPLE
			$process = Start-MinimizedProcess -FilePath $script:ytdlPath -ArgumentList '--version'
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'yt-dlpとffmpegの起動の処理からのみ呼び出す')]
	[OutputType([System.Diagnostics.Process])]
	Param (
		[Parameter(Mandatory = $true)][String]$FilePath,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$ArgumentList,
		[Parameter(Mandatory = $false)][String]$RedirectStandardError = ''
	)
	if (!(Initialize-MinimizedLauncher)) {
		$startProcessParams = @{ FilePath = $FilePath ; ArgumentList = $ArgumentList ; WindowStyle = 'Minimized' ; PassThru = $true }
		if ($RedirectStandardError) { $startProcessParams.RedirectStandardError = $RedirectStandardError }
		return (Start-Process @startProcessParams)
	}
	$currentDir = (Get-Location -PSProvider FileSystem).ProviderPath
	return [TVerRec.MinimizedLauncher]::Start($FilePath, $ArgumentList, $currentDir, $RedirectStandardError)
}

#----------------------------------------------------------------------
# 優先度を下げてプロセスを起動するための準備(Mac・Linux)
#----------------------------------------------------------------------
function Get-LowPriorityCommand {
	<#
		.SYNOPSIS
			Mac・Linuxで、優先度を下げてプログラムを起動するためのコマンドと引数を返します。

		.DESCRIPTION
			yt-dlpやffmpegが動いている間も、ほかのアプリが先にCPUを使えるように、niceコマンドを通して起動します。
			ほかに動いているものがなければ、処理の速さはほとんど変わりません。yt-dlpから起動されるffmpegにも引き継がれます。
			niceは、指定したプログラムに置き換わるので、プロセスIDと終了コードは、直接起動したときと同じです。
			設定(lowerToolPriority)が無効のときと、Windowsと、niceコマンドがない環境では、指定したまま返します(Windowsでは、起動したあとにSet-LowPriorityを使います)。

		.PARAMETER FilePath
			起動するプログラムのパスを指定します。

		.PARAMETER ArgumentList
			プログラムに渡す引数の文字列を指定します。

		.OUTPUTS
			[PSCustomObject]
			FilePath(起動するコマンド)、ArgumentList(引数の文字列)。

		.EXAMPLE
			$command = Get-LowPriorityCommand -FilePath $script:ytdlPath -ArgumentList '--version'
	#>
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][String]$FilePath,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$ArgumentList
	)
	# * プログラムがないときは、niceのエラーではなく、これまでどおりの起動の失敗になるように、そのまま返す
	if (!$script:lowerToolPriority -or $IsWindows -or !(Test-Path -LiteralPath '/usr/bin/nice' -PathType Leaf) -or !(Test-Path -LiteralPath $FilePath -PathType Leaf)) { return [PSCustomObject]@{ FilePath = $FilePath ; ArgumentList = $ArgumentList } }
	return [PSCustomObject]@{ FilePath = '/usr/bin/nice' ; ArgumentList = ('-n 10 "{0}" {1}' -f ($FilePath -replace '(["\\])', '\$1'), $ArgumentList).Trim() }
}

#----------------------------------------------------------------------
# 起動したプロセスの優先度を下げる(Windows)
#----------------------------------------------------------------------
function Set-LowPriority {
	<#
		.SYNOPSIS
			Windowsで、起動したプロセスの優先度を「通常以下」にします。下げられなくても、処理を続けます。

		.DESCRIPTION
			このあとに、そのプロセスから起動されるプロセス(yt-dlpから起動されるffmpegなど)にも引き継がれます。
			設定(lowerToolPriority)が無効のときは、何もしません。Mac・Linuxでも、起動するときに下げるので(Get-LowPriorityCommand)、何もしません。

		.PARAMETER Process
			起動したプロセスを指定します。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'yt-dlpとffmpegの起動の処理からのみ呼び出す')]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][AllowNull()][Object]$Process)
	if (!$script:lowerToolPriority -or !$IsWindows -or ($null -eq $Process)) { return }
	# * すぐに終了したプロセスには設定できない
	try { $Process.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::BelowNormal }
	catch { Write-Debug ('PriorityClass unavailable: {0}' -f $_.Exception.Message) }
}
#endregion プロセスの起動

#region プロセスの終了
#----------------------------------------------------------------------
# プロセスを、子孫ごと、後片付けさせてから終了
#----------------------------------------------------------------------
function Stop-ProcessTree {
	<#
		.SYNOPSIS
			macOS・Linuxで、プロセスを子孫ごと終了します。終了の合図を送って待ち、終わらなければ強制終了します。

		.DESCRIPTION
			Pythonを内蔵したyt-dlpは、起動のたびに、一時フォルダに約85MBのファイルを展開します。
			強制終了すると、そのファイルが残るため、自分で片付けて終わらせます。

		.PARAMETER Id
			終了するプロセスのIDを指定します。

		.PARAMETER TimeoutSec
			強制終了するまでに待つ秒数を指定します。

		.OUTPUTS
			[Void]

		.NOTES
			タイムアウトの監視ジョブは、この関数の中身だけを渡されて実行します。ほかの関数や、$script:の変数を使わないでください。
			Windowsでは使えません。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '停止ボタンとタイムアウトの処理からのみ呼び出す')]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][Int[]]$Id,
		[Parameter(Mandatory = $false)][Int]$TimeoutSec = 5
	)
	# 親が先に終わると、子孫をたどれなくなるので、先にすべて調べる(コンテナなど、psやkillのコマンドがない環境でも動くようにする)
	$parentIds = @{}
	foreach ($process in Get-Process) { $parentProcess = $process.Parent ; if ($null -ne $parentProcess) { $parentIds[$process.Id] = $parentProcess.Id } }
	$targetIds = [System.Collections.Generic.List[Int]]::new([Int[]]$Id)
	for ($i = 0 ; $i -lt $targetIds.Count ; $i++) {
		foreach ($childId in @($parentIds.Keys)) { if (($parentIds[$childId] -eq $targetIds[$i]) -and !$targetIds.Contains($childId)) { $targetIds.Add($childId) } }
	}
	$processes = @(foreach ($targetId in $targetIds) { try { [System.Diagnostics.Process]::GetProcessById($targetId) } catch { Write-Debug $_ } })
	& /bin/sh -c 'kill -TERM "$@" 2> /dev/null' sh @targetIds
	$limit = [DateTime]::UtcNow.AddSeconds($TimeoutSec)
	while (([DateTime]::UtcNow -lt $limit) -and (@($processes.Where({ !$_.HasExited })).Count -gt 0)) { Start-Sleep -Milliseconds 100 }
	# * GitHubのmacOSで、Kill($true)を使うと処理が戻らなくなったため、調べておいたIDを指定して強制終了する
	$remainingIds = @($processes.Where({ !$_.HasExited }).ForEach({ $_.Id }))
	if ($remainingIds.Count -gt 0) { & /bin/sh -c 'kill -KILL "$@" 2> /dev/null' sh @remainingIds }
}
#endregion プロセスの終了
