Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	$script:repoRoot = Convert-Path (Join-Path $PSScriptRoot '../..')
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:msg = (Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json).'ja-JP'
	. (Join-Path $script:repoRoot 'src/gui/gui_web_launcher_functions.ps1')
	Write-Host ('　テスト対象の関数を読み込みました')
}

Describe 'TVerRecを起動するアイコン' {
	BeforeEach {
		# シェルやショートカットで特別な意味を持つ文字を、フォルダの名前に入れる
		$script:launcherRoot = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		$script:launcherApp = Join-Path $script:launcherRoot $(if ($IsWindows) { "rec it's 100% `$x" } else { "録画 it's 100% `$x \n `"q`" ``" })
		foreach ($name in 'src', 'win', 'unix', 'resources/img') { [System.IO.Directory]::CreateDirectory((Join-Path $script:launcherApp $name)) | Out-Null }
		foreach ($name in 'TVerRec-Icon.icns', 'TVerRec-Icon.ico', 'TVerRec-Icon.png') { [System.IO.File]::Copy((Join-Path $script:repoRoot "resources/img/$name"), (Join-Path $script:launcherApp "resources/img/$name")) }
		foreach ($name in 'win/TVerRec.cmd', 'unix/TVerRec.command', 'unix/TVerRec.sh') { [System.IO.File]::WriteAllText((Join-Path $script:launcherApp $name), "#!/bin/bash`necho started`n") }
		$script:scriptRoot = Join-Path $script:launcherApp 'src'
		$script:launcherPath = Join-Path $script:launcherRoot $(if ($IsWindows) { 'desk/TVerRec.lnk' } elseif ($IsMacOS) { 'Applications/TVerRec.app' } else { 'applications/tverrec.desktop' })
		Mock Get-WebLauncherPath { $script:launcherPath }
	}

	It '作る前と後の状態を返し、もう一度作っても失敗しないこと' {
		(Get-WebLauncherData).exists | Should -BeFalse
		New-WebLauncher | Should -BeExactly ''
		(Get-WebLauncherData).exists | Should -BeTrue
		(Get-WebLauncherData).path | Should -BeExactly $script:launcherPath
		New-WebLauncher | Should -BeExactly ''
	}

	It '作る場所が分からないときと、書き込めないときは、理由を返すこと' {
		Mock Get-WebLauncherPath { '' }
		New-WebLauncher | Should -BeExactly $script:msg.WebLauncherNoFolder
		(Get-WebLauncherData).exists | Should -BeFalse
		$file = Join-Path $script:launcherRoot 'file'
		[System.IO.File]::WriteAllText($file, 'x')
		$script:launcherPath = Join-Path $file 'TVerRec.lnk'
		Mock Get-WebLauncherPath { $script:launcherPath }
		New-WebLauncher | Should -Match '^アイコンを作れませんでした'
	}

	It 'Windowsでは、TVerRec.cmdを開くショートカットを作ること' -Skip:(!$IsWindows) {
		New-WebLauncher | Should -BeExactly ''
		$shortcut = (New-Object -ComObject 'WScript.Shell').CreateShortcut($script:launcherPath)
		# * 一時フォルダは、短い名前(RUNNER~1など)と長い名前の、どちらで返るか分からないため、TVerRecのフォルダより後ろだけを比べる
		$appName = Split-Path -Leaf $script:launcherApp
		$shortcut.TargetPath.EndsWith(('\{0}\win\TVerRec.cmd' -f $appName)) | Should -BeTrue -Because $shortcut.TargetPath
		$shortcut.WorkingDirectory.EndsWith(('\{0}\win' -f $appName)) | Should -BeTrue -Because $shortcut.WorkingDirectory
		$shortcut.IconLocation.EndsWith(('\{0}\resources\img\TVerRec-Icon.ico,0' -f $appName)) | Should -BeTrue -Because $shortcut.IconLocation
	}

	It 'Windowsの言語の設定で使えない文字がフォルダの名前にあれば、開けないショートカットを作らず、理由を返すこと' -Skip:(!$IsWindows) {
		$appDir = Join-Path $script:launcherRoot '録画'
		[System.IO.Directory]::CreateDirectory((Join-Path $appDir 'src')) | Out-Null
		$script:scriptRoot = Join-Path $appDir 'src'
		# 日本語のWindowsでは作れて、英語のWindowsでは作れない
		$result = New-WebLauncher
		if ($result) {
			$result | Should -BeExactly ($script:msg.WebLauncherFailed -f ($script:msg.WebLauncherBadPath -f $appDir))
			Test-Path -LiteralPath $script:launcherPath | Should -BeFalse
		} else { (New-Object -ComObject 'WScript.Shell').CreateShortcut($script:launcherPath).TargetPath.EndsWith('\録画\win\TVerRec.cmd') | Should -BeTrue }
	}

	It 'macOSでは、TVerRec.commandを開くアプリを作り、起動ファイルがなければ、作り直し方を表示すること' -Skip:([Boolean]$IsWindows) {
		$path = Join-Path $script:launcherRoot 'Applications/TVerRec.app'
		Save-WebLauncherApp -Path $path -AppDir $script:launcherApp
		Test-WebLauncherApp -Path $path | Should -BeTrue
		$info = [Xml][System.IO.File]::ReadAllText((Join-Path $path 'Contents/Info.plist'))
		$info.DocumentElement.dict.key | Should -Contain 'CFBundleExecutable'
		[System.IO.File]::ReadAllBytes((Join-Path $path 'Contents/Resources/AppIcon.icns'))[0..3] | Should -Be ([Byte[]][Char[]]'icns')
		$launch = Join-Path $path 'Contents/MacOS/launch'
		(Get-Item -LiteralPath $launch).UnixMode | Should -Be '-rwxr-xr-x'
		# 本物のopenとosascriptの代わりに、受け取った引数を表示する
		$fake = Join-Path $script:launcherRoot 'fake.sh'
		[System.IO.File]::WriteAllText($fake, "#!/bin/bash`nprintf '%s' `"`${@: -1}`"`n")
		& chmod 755 $fake
		$text = [System.IO.File]::ReadAllText($launch).Replace('/usr/bin/open', "'$fake'").Replace('/usr/bin/osascript', "'$fake'")
		[System.IO.File]::WriteAllText($launch, $text)
		$target = Join-Path $script:launcherApp 'unix/TVerRec.command'
		(& $launch) -join "`n" | Should -BeExactly $target
		Remove-Item -LiteralPath $target
		(& $launch) -join "`n" | Should -BeExactly ($script:msg.WebLauncherMissing -f $target)
	}

	It '同じ名前の別のアプリは、上書きしないこと' -Skip:([Boolean]$IsWindows) {
		$path = Join-Path $script:launcherRoot 'Other.app'
		[System.IO.Directory]::CreateDirectory((Join-Path $path 'Contents')) | Out-Null
		Test-WebLauncherApp -Path $path | Should -BeFalse
		[System.IO.File]::WriteAllText((Join-Path $path 'Contents/Info.plist'), '<plist><dict><key>CFBundleIdentifier</key><string>com.example.other</string></dict></plist>')
		Test-WebLauncherApp -Path $path | Should -BeFalse
		if ($IsMacOS) {
			$script:launcherPath = $path
			New-WebLauncher | Should -Match '同じ名前の別のアプリ'
			[System.IO.File]::Exists((Join-Path $path 'Contents/MacOS/launch')) | Should -BeFalse
		}
	}

	It 'Linuxでは、TVerRec.shをターミナルで開く項目を、アプリの一覧に作ること' -Skip:([Boolean]$IsWindows) {
		$path = Join-Path $script:launcherRoot 'tverrec.desktop'
		Save-WebLauncherDesktopEntry -Path $path -AppDir $script:launcherApp
		$lines = [System.IO.File]::ReadAllLines($path)
		$lines[0] | Should -BeExactly '[Desktop Entry]'
		$lines | Should -Contain 'Terminal=true'
		# デスクトップ環境と同じ順に戻す(ファイルの値の「\」、「%%」、引数の「\」)
		$exec = $lines.Where({ $_.StartsWith('Exec=') })[0].Substring(5).Replace('\\', '\').Replace('%%', '%')
		$exec | Should -Match '^/bin/bash "(.+)"$'
		[Regex]::Replace($exec.Substring(11, $exec.Length - 12), '\\(.)', '$1') | Should -BeExactly (Join-Path $script:launcherApp 'unix/TVerRec.sh')
	}
}

Describe 'アイコンのファイル' {
	It 'Windows用とmacOS用のアイコンが、それぞれの形式であること' {
		[System.IO.File]::ReadAllBytes((Join-Path $script:repoRoot 'resources/img/TVerRec-Icon.ico'))[0..3] | Should -Be @(0, 0, 1, 0)
		[System.IO.File]::ReadAllBytes((Join-Path $script:repoRoot 'resources/img/TVerRec-Icon.icns'))[0..3] | Should -Be ([Byte[]][Char[]]'icns')
	}
}
