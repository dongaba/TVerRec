###################################################################################
#
#		TVerRecを起動するアイコンを作るための関数
#
###################################################################################
<#
	.SYNOPSIS
		TVerRecの起動ファイルを開く、ロゴの付いたアイコンを作る関数を定義します。

	.DESCRIPTION
		起動ファイル(TVerRec.cmd、TVerRec.command、TVerRec.sh)そのものには、アイコンを付けられないため、起動ファイルを開く入り口を、TVerRecのフォルダの外に作ります。
		- Windows: デスクトップのショートカット
		- macOS: ホームの「アプリケーション」フォルダの、小さなアプリ
		- Linux: アプリの一覧に出る.desktopファイル
		利用者が、画面のボタンを押したときだけ作ります。起動ファイルの場所を書き込むため、TVerRecのフォルダを動かしたときは、作り直します。

	.NOTES
		このファイルは、gui_web.ps1から読み込まれます。読み込んだだけでは、何も実行しません。
#>

Set-StrictMode -Version Latest

# このスクリプトが作ったアプリを見分ける名前
$script:webLauncherId = 'com.github.dongaba.tverrec.launcher'

#----------------------------------------------------------------------
# アイコンの場所
#----------------------------------------------------------------------
function Get-WebLauncherPath {
	<#
		.SYNOPSIS
			起動用のアイコンを作る場所を返します。

		.OUTPUTS
			[String]
			ファイル(macOSではアプリのフォルダ)のパス。場所が分からないときは空文字。
	#>
	[OutputType([String])]
	Param ()
	if ($IsWindows) {
		$desktop = [Environment]::GetFolderPath('DesktopDirectory')
		return $(if ($desktop) { Join-Path $desktop 'TVerRec.lnk' } else { '' })
	}
	$userDir = [Environment]::GetFolderPath('UserProfile')
	if (!$userDir) { return '' }
	if ($IsMacOS) { return (Join-Path $userDir 'Applications/TVerRec.app') }
	$dataDir = if ($env:XDG_DATA_HOME) { $env:XDG_DATA_HOME } else { Join-Path $userDir '.local/share' }
	return (Join-Path $dataDir 'applications/tverrec.desktop')
}

#----------------------------------------------------------------------
# アイコンの状態
#----------------------------------------------------------------------
function Get-WebLauncherData {
	<#
		.SYNOPSIS
			起動用のアイコンの場所と、すでにあるかどうかを返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			path(アイコンの場所)、exists(同じ場所に、同じ名前のものがあるか)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$path = Get-WebLauncherPath
	return [Ordered]@{ path = $path ; exists = [Boolean]$path -and (Test-Path -LiteralPath $path) }
}

#----------------------------------------------------------------------
# アイコンを作る
#----------------------------------------------------------------------
function New-WebLauncher {
	<#
		.SYNOPSIS
			起動用のアイコンを作ります。すでにあれば、作り直します。

		.OUTPUTS
			[String]
			作れなかった理由。作れたら空文字。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面のボタンを押したときだけ呼び出す')]
	[OutputType([String])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$path = Get-WebLauncherPath
	if (!$path) { return [String]$script:msg.WebLauncherNoFolder }
	$appDir = [System.IO.Path]::GetFullPath((Join-Path $script:scriptRoot '..'))
	try {
		[System.IO.Directory]::CreateDirectory((Split-Path -Parent $path)) | Out-Null
		if ($IsWindows) { Save-WebLauncherShortcut -Path $path -AppDir $appDir }
		elseif ($IsMacOS) {
			if ((Test-Path -LiteralPath $path) -and !(Test-WebLauncherApp -Path $path)) { return ($script:msg.WebLauncherOtherApp -f $path) }
			Save-WebLauncherApp -Path $path -AppDir $appDir
		} else { Save-WebLauncherDesktopEntry -Path $path -AppDir $appDir }
	} catch { return ($script:msg.WebLauncherFailed -f $_.Exception.Message) }
	return ''
}

#----------------------------------------------------------------------
# Windowsのショートカット
#----------------------------------------------------------------------
function Save-WebLauncherShortcut {
	<#
		.SYNOPSIS
			TVerRec.cmdを開くショートカットを作ります。

		.PARAMETER Path
			作るショートカットのパスを指定します。

		.PARAMETER AppDir
			TVerRecのフォルダを指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][String]$AppDir
	)
	$target = Join-Path $AppDir 'win\TVerRec.cmd'
	$shell = New-Object -ComObject 'WScript.Shell'
	try {
		$shortcut = $shell.CreateShortcut($Path)
		try {
			$shortcut.TargetPath = $target
			$shortcut.WorkingDirectory = Split-Path -Parent $target
			$shortcut.IconLocation = '{0},0' -f (Join-Path $AppDir 'resources\img\TVerRec-Icon.ico')
			$isUsable = !([String]$shortcut.TargetPath).Contains('?')
		} catch { $isUsable = $false }
		# * Windowsの言語の設定で使えない文字(英語の設定での日本語など)は、エラーになるか、「?」に置き換わるため、開けないショートカットを作らないように確かめる
		if (!$isUsable) { throw ($script:msg.WebLauncherBadPath -f $AppDir) }
		$shortcut.Description = 'TVerRec'
		$shortcut.Save()
	} finally { [System.Runtime.InteropServices.Marshal]::ReleaseComObject($shell) | Out-Null }
}

#----------------------------------------------------------------------
# macOSのアプリ
#----------------------------------------------------------------------
function Test-WebLauncherApp {
	<#
		.SYNOPSIS
			指定したアプリが、この画面で作った起動用のアプリかどうかを返します。

		.PARAMETER Path
			アプリのパスを指定します。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	$infoPath = Join-Path $Path 'Contents/Info.plist'
	return ((Test-Path -LiteralPath $infoPath -PathType Leaf) -and [System.IO.File]::ReadAllText($infoPath).Contains(('<string>{0}</string>' -f $script:webLauncherId)))
}

function Save-WebLauncherApp {
	<#
		.SYNOPSIS
			TVerRec.commandを開く、小さなアプリを作ります。

		.DESCRIPTION
			アプリは、TVerRec.commandをいつものターミナルで開くだけです。見つからないときは、作り直し方を表示します。

		.PARAMETER Path
			作るアプリのパスを指定します。

		.PARAMETER AppDir
			TVerRecのフォルダを指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][String]$AppDir
	)
	# シェルの中で、どの文字もそのまま扱われるように、「'」で囲む
	$quote = { Param ([String]$Text) "'{0}'" -f $Text.Replace("'", "'\''") }
	$target = Join-Path $AppDir 'unix/TVerRec.command'
	$binDir = Join-Path $Path 'Contents/MacOS'
	$resourceDir = Join-Path $Path 'Contents/Resources'
	foreach ($dir in $binDir, $resourceDir) { [System.IO.Directory]::CreateDirectory($dir) | Out-Null }
	[System.IO.File]::WriteAllText((Join-Path $Path 'Contents/Info.plist'), (@(
				'<?xml version="1.0" encoding="UTF-8"?>'
				'<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
				'<plist version="1.0">'
				'<dict>'
				"`t<key>CFBundleExecutable</key>`n`t<string>launch</string>"
				"`t<key>CFBundleIconFile</key>`n`t<string>AppIcon</string>"
				("`t<key>CFBundleIdentifier</key>`n`t<string>{0}</string>" -f $script:webLauncherId)
				"`t<key>CFBundleName</key>`n`t<string>TVerRec</string>"
				"`t<key>CFBundlePackageType</key>`n`t<string>APPL</string>"
				"`t<key>CFBundleShortVersionString</key>`n`t<string>1.0</string>"
				"`t<key>LSUIElement</key>`n`t<true/>"
				'</dict>'
				'</plist>'
				'') -join "`n"))
	$launchPath = Join-Path $binDir 'launch'
	[System.IO.File]::WriteAllText($launchPath, (@(
				'#!/bin/bash'
				('target={0}' -f (& $quote $target))
				'[ -f "$target" ] && exec /usr/bin/open "$target"'
				('/usr/bin/osascript -e ''on run argv'' -e ''display alert "TVerRec" message (item 1 of argv)'' -e ''end run'' {0}' -f (& $quote ($script:msg.WebLauncherMissing -f $target)))
				'') -join "`n"))
	if (!$IsWindows) { & chmod 755 $launchPath }
	[System.IO.File]::Copy((Join-Path $AppDir 'resources/img/TVerRec-Icon.icns'), (Join-Path $resourceDir 'AppIcon.icns'), $true)
	# 作り直したときに、Finderが古いアイコンを表示し続けないようにする
	[System.IO.Directory]::SetLastWriteTimeUtc($Path, [DateTime]::UtcNow)
}

#----------------------------------------------------------------------
# Linuxの.desktopファイル
#----------------------------------------------------------------------
function Save-WebLauncherDesktopEntry {
	<#
		.SYNOPSIS
			TVerRec.shを開く.desktopファイルを作ります。

		.PARAMETER Path
			作るファイルのパスを指定します。

		.PARAMETER AppDir
			TVerRecのフォルダを指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][String]$AppDir
	)
	# * Execの値は、引数としての「\」と、ファイルの値としての「\」の、2回分を書く。「%」は、ファイル名などに置き換わる印なので、2つ重ねる
	$target = [Regex]::Replace((Join-Path $AppDir 'unix/TVerRec.sh'), '["`$\\]', '\$0').Replace('\', '\\').Replace('%', '%%')
	[System.IO.File]::WriteAllText($Path, (@(
				'[Desktop Entry]'
				'Type=Application'
				'Name=TVerRec'
				('Exec=/bin/bash "{0}"' -f $target)
				('Icon={0}' -f (Join-Path $AppDir 'resources/img/TVerRec-Icon.png').Replace('\', '\\'))
				'Terminal=true'
				'Categories=AudioVideo;'
				'') -join "`n"))
}
