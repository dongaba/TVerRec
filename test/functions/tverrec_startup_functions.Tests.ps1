Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	. (Join-Path $PSScriptRoot 'tverrec_functions.TestSetup.ps1')
}

AfterAll {
	if ($script:cleanupUserSetting) { Remove-Item -LiteralPath $script:userSettingPath -ErrorAction SilentlyContinue }
}

Describe 'Show-Logo' {
	BeforeAll {
		$script:tstAppVersion = Get-Variable -Name appVersion -Scope Script -ValueOnly -ErrorAction Ignore
		$script:logoLines = @('{g}⣿⣿{0}⣿{r}⣿{0}')
		$script:appVersion = '1.2.3'
	}
	AfterAll { $script:appVersion = $script:tstAppVersion ; Remove-Variable -Name logoLines -Scope Script }

	It '色を付ける場合は、灰色・赤・元の色の指定に置き換えること' {
		(Show-Logo -color $true)[0] | Should -Be "`e[38;5;244m⣿⣿`e[39m⣿`e[38;5;167m⣿`e[39m"
	}
	It '色を付けない場合は、点字の文字だけを表示すること' {
		(Show-Logo -color $false)[0] | Should -Be '⣿⣿⣿⣿'
	}
	It 'バージョンを表示すること' { (Show-Logo -color $false)[-1] | Should -BeLike '*Version. 1.2.3*' }
	It 'ロゴの各行は、色の指定を除いて80文字で、色の指定が行の中で元に戻ること' {
		$source = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../../src/functions/initialize.ps1') -Encoding UTF8
		$lines = @($source | Where-Object { $_ -match "^\t'((?:\{[gr0]\}|[\u2800-\u28FF])+)',?$" } | ForEach-Object { $_.Trim("`t", ',').Trim("'") })
		$lines.Count | Should -Be 10
		foreach ($line in $lines) {
			($line -replace '\{[gr0]\}', '').Length | Should -Be 80
			if ($line -match '\{') { ([Regex]::Matches($line, '\{[gr0]\}'))[-1].Value | Should -Be '{0}' }
		}
	}
}

Describe 'Initialize-FfmpegCertificate' {
	BeforeEach {
		$script:originalCertFile = $env:SSL_CERT_FILE
		$script:originalCertDir = $env:SSL_CERT_DIR
		$env:SSL_CERT_FILE = $null
		$env:SSL_CERT_DIR = $null
		$script:caPath = Join-Path $TestDrive 'cert.pem'
		Set-Content -LiteralPath $script:caPath -Value 'dummy'
	}
	AfterEach {
		$env:SSL_CERT_FILE = $script:originalCertFile
		$env:SSL_CERT_DIR = $script:originalCertDir
	}

	It '証明書の一覧があれば、SSL_CERT_FILEに設定すること' {
		Initialize-FfmpegCertificate -Path $script:caPath
		$env:SSL_CERT_FILE | Should -Be $script:caPath
	}
	It '証明書の一覧がなければ、何も設定しないこと' {
		Initialize-FfmpegCertificate -Path (Join-Path $TestDrive 'none.pem')
		$env:SSL_CERT_FILE | Should -BeNullOrEmpty
	}
	It '利用者が設定した<_>を優先すること' -ForEach @('SSL_CERT_FILE', 'SSL_CERT_DIR') {
		Set-Item -Path ('Env:{0}' -f $_) -Value '/custom/path'
		Initialize-FfmpegCertificate -Path $script:caPath
		(Get-Item -Path ('Env:{0}' -f $_)).Value | Should -Be '/custom/path'
		if ($_ -eq 'SSL_CERT_DIR') { $env:SSL_CERT_FILE | Should -BeNullOrEmpty }
	}
}

Describe 'Test-YtdlCryptoModule' -Skip:$IsWindows {
	BeforeAll {
		# * 実際のPythonに依存しないよう、終了コードだけを返す偽のPythonを用意する
		$script:fakeBinDir = Join-Path $TestDrive 'fakebin'
		New-Item -ItemType Directory -Path $script:fakeBinDir -Force | Out-Null
		foreach ($case in @{ fakepyok = 0; fakepyng = 1 }.GetEnumerator()) {
			$fakePython = Join-Path $script:fakeBinDir $case.Key
			Set-Content -LiteralPath $fakePython -Value ("#!/bin/sh`nexit {0}`n" -f $case.Value) -NoNewline
			& chmod +x $fakePython
		}
		$script:newYtdl = {
			Param ([String]$Shebang)
			$ytdl = Join-Path $TestDrive 'yt-dlp'
			Set-Content -LiteralPath $ytdl -Value ("{0}`nprint(1)`n" -f $Shebang) -NoNewline
			return $ytdl
		}
		$script:originalPath = $env:PATH
		$script:originalYoutubedl = $script:preferredYoutubedl
		$script:hadYtdlPath = Test-Path Variable:Script:ytdlPath
		if ($script:hadYtdlPath) { $script:originalYtdlPath = $script:ytdlPath }
	}
	BeforeEach { $script:preferredYoutubedl = 'yt-dlp' }
	AfterAll {
		$env:PATH = $script:originalPath
		$script:preferredYoutubedl = $script:originalYoutubedl
		if ($script:hadYtdlPath) { $script:ytdlPath = $script:originalYtdlPath }
		else { Remove-Variable -Name ytdlPath -Scope Script -ErrorAction SilentlyContinue }
	}

	It 'importに失敗するPythonでは警告し、Pythonのパスを含める(shebangが絶対パス)' {
		$script:ytdlPath = & $script:newYtdl ('#!{0}' -f (Join-Path $script:fakeBinDir 'fakepyng'))
		Test-YtdlCryptoModule -WarningVariable warn -WarningAction SilentlyContinue
		$warn | Should -HaveCount 1
		$warn[0].Message | Should -BeLike ('*{0}*' -f (Join-Path $script:fakeBinDir 'fakepyng'))
		$warn[0].Message | Should -BeLike '*pycryptodomex*'
	}
	It 'importに失敗するPythonでは警告する(shebangが/usr/bin/env形式)' {
		$env:PATH = '{0}:{1}' -f $script:fakeBinDir, $script:originalPath
		$script:ytdlPath = & $script:newYtdl '#!/usr/bin/env fakepyng'
		Test-YtdlCryptoModule -WarningVariable warn -WarningAction SilentlyContinue
		$warn | Should -HaveCount 1
	}
	It 'importに成功するPythonでは警告しない' {
		$script:ytdlPath = & $script:newYtdl ('#!{0}' -f (Join-Path $script:fakeBinDir 'fakepyok'))
		Test-YtdlCryptoModule -WarningVariable warn -WarningAction SilentlyContinue
		$warn | Should -HaveCount 0
	}
	It 'Pythonを特定できない場合は警告しない' {
		$script:ytdlPath = & $script:newYtdl '#!/usr/bin/env nosuchpython'
		Test-YtdlCryptoModule -WarningVariable warn -WarningAction SilentlyContinue
		$warn | Should -HaveCount 0
	}
	It 'shebangがない場合は警告しない' {
		$script:ytdlPath = & $script:newYtdl 'not a shebang'
		Test-YtdlCryptoModule -WarningVariable warn -WarningAction SilentlyContinue
		$warn | Should -HaveCount 0
	}
	It 'yt-dlpが存在しない場合は警告しない' {
		$script:ytdlPath = Join-Path $TestDrive 'not-exist'
		Test-YtdlCryptoModule -WarningVariable warn -WarningAction SilentlyContinue
		$warn | Should -HaveCount 0
	}
	It 'yt-dlp系以外のツールでは確認しない' {
		$script:ytdlPath = & $script:newYtdl ('#!{0}' -f (Join-Path $script:fakeBinDir 'fakepyng'))
		$script:preferredYoutubedl = 'ytdl-patched'
		Test-YtdlCryptoModule -WarningVariable warn -WarningAction SilentlyContinue
		$warn | Should -HaveCount 0
	}
}

Describe 'Test-GuiScriptPath' {
	It 'GUIのスクリプト(ファイル名がgui_で始まるもの)なら、$trueを返すこと' {
		Test-GuiScriptPath -ScriptPath '/opt/TVerRec/src/gui/gui_web.ps1' | Should -BeTrue
		Test-GuiScriptPath -ScriptPath 'C:\TVerRec\src\gui\gui_web.ps1' | Should -BeTrue
	}
	It 'GUI以外のスクリプトなら、$falseを返すこと' {
		Test-GuiScriptPath -ScriptPath '/opt/TVerRec/src/download_bulk.ps1' | Should -BeFalse
		Test-GuiScriptPath -ScriptPath 'C:\TVerRec\src\loop.ps1' | Should -BeFalse
	}
	It 'フォルダ名やユーザー名に「gui」が含まれていても、GUI以外のスクリプトなら、$falseを返すこと' {
		# * ここで$trueになると、起動時のロゴの表示と、youtube-dl・ffmpeg・PowerShellなどの確認が、すべて行われなくなる
		$paths = @(
			'/home/guido/TVerRec/src/download_bulk.ps1',
			'C:\Users\Miguel\TVerRec\src\loop.ps1',
			'/Volumes/gui_tools/TVerRec/src/validate_video.ps1',
			'D:\Apps\TVerRec-gui\src\move_video.ps1',
			'/opt/TVerRec/src/gui/../delete_trash.ps1'
		)
		foreach ($path in $paths) { Test-GuiScriptPath -ScriptPath $path | Should -BeFalse -Because $path }
	}
	It 'パスが空や$nullでも、例外にならず、$falseを返すこと' {
		Test-GuiScriptPath -ScriptPath '' | Should -BeFalse
		Test-GuiScriptPath -ScriptPath $null | Should -BeFalse
	}
}

Describe 'Test-WorkDirOverlap' {
	BeforeAll {
		$script:root = Join-Path ([IO.Path]::GetTempPath()) 'TVerRecOverlapTest'
		$script:base = Join-Path $script:root 'Video'
	}
	It '同じフォルダならtrue' {
		Test-WorkDirOverlap -BaseDir $script:base -WorkDir $script:base | Should -BeTrue
	}
	It '末尾の区切り文字の有無が違っても同じフォルダならtrue' {
		Test-WorkDirOverlap -BaseDir ($script:base + [IO.Path]::DirectorySeparatorChar) -WorkDir $script:base | Should -BeTrue
	}
	It '..を含む表記でも同じフォルダならtrue' {
		$indirect = Join-Path (Join-Path $script:base 'sub') '..'
		Test-WorkDirOverlap -BaseDir $script:base -WorkDir $indirect | Should -BeTrue
	}
	It '作業ディレクトリがダウンロード先を含むフォルダならtrue' {
		Test-WorkDirOverlap -BaseDir $script:base -WorkDir $script:root | Should -BeTrue
	}
	It '作業ディレクトリがダウンロード先の配下ならfalse' {
		Test-WorkDirOverlap -BaseDir $script:base -WorkDir (Join-Path $script:base 'work') | Should -BeFalse
	}
	It '別フォルダならfalse' {
		Test-WorkDirOverlap -BaseDir $script:base -WorkDir (Join-Path $script:root 'Work') | Should -BeFalse
	}
	It '名前の先頭が同じだけの別フォルダならfalse' {
		Test-WorkDirOverlap -BaseDir (Join-Path $script:root 'Video2') -WorkDir (Join-Path $script:root 'Video') | Should -BeFalse
	}
	It 'WindowsとmacOSでは大文字小文字を区別しない' -Skip:(-not ($IsWindows -or $IsMacOS)) {
		Test-WorkDirOverlap -BaseDir $script:base -WorkDir $script:base.ToUpper() | Should -BeTrue
	}
	It 'Linuxでは大文字小文字を区別する' -Skip:($IsWindows -or $IsMacOS) {
		Test-WorkDirOverlap -BaseDir $script:base -WorkDir $script:base.ToUpper() | Should -BeFalse
	}
}

Describe 'Get-PowerShellUpdateCommand' {
	It 'Windowsでは、wingetがあれば、そのコマンドを返す' {
		Mock Get-Command { [PSCustomObject]@{ Name = 'winget' } } -ParameterFilter { $Name -eq 'winget' }
		Get-PowerShellUpdateCommand -Platform 'Windows' | Should -Be 'winget upgrade --id Microsoft.PowerShell'
	}
	It 'Windowsで、wingetがなければ空文字を返す' {
		Mock Get-Command { } -ParameterFilter { $Name -eq 'winget' }
		Get-PowerShellUpdateCommand -Platform 'Windows' | Should -Be ''
	}
	It 'macOSで、「<pwshHome>」(caskの記録: <cask>)なら「<expected>」を返す' -ForEach @(
		@{ pwshHome = '/opt/homebrew/Cellar/powershell/7.7.0/libexec'; cask = $false; expected = 'brew upgrade powershell' }
		@{ pwshHome = '/usr/local/microsoft/powershell/7'; cask = $true; expected = 'brew upgrade powershell' }
		@{ pwshHome = '/usr/local/microsoft/powershell/7'; cask = $false; expected = '' }
	) {
		Mock Test-Path { $cask } -ParameterFilter { $LiteralPath -like '*/Caskroom/powershell' }
		Get-PowerShellUpdateCommand -Platform 'macOS' -PwshHome $pwshHome | Should -Be $expected
	}
	It 'Linuxで、配布元の登録が<repo>、パッケージが「<owner>」なら「<expected>」を返す' -ForEach @(
		@{ repo = $true; owner = 'powershell: /opt/microsoft/powershell/7/pwsh'; expected = 'sudo apt update && sudo apt install --only-upgrade powershell' }
		@{ repo = $false; owner = 'powershell: /opt/microsoft/powershell/7/pwsh'; expected = '' }
		@{ repo = $true; owner = ''; expected = '' }
	) {
		function dpkg-query { $owner }
		Mock Get-ChildItem { if ($repo) { 'microsoft-prod.list' } } -ParameterFilter { $Path -like '/etc/apt/*' }
		Get-PowerShellUpdateCommand -Platform 'Linux' -PwshHome '/opt/microsoft/powershell/7' | Should -Be $expected
	}
}

Describe 'Invoke-PowerShellUpdateCheck' {
	BeforeEach {
		$script:saveLogDir = if (Test-Path Variable:Script:logDir) { $script:logDir } else { $null }
		$script:saveDisable = if (Test-Path Variable:Script:disableCheckPowerShellUpdate) { $script:disableCheckPowerShellUpdate } else { $null }
		$script:logDir = Join-Path $TestDrive ('log{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:logDir | Out-Null
		$script:cacheFile = Join-Path $script:logDir 'powershell_update_check.txt'
		$script:disableCheckPowerShellUpdate = $false
		$script:timeoutSec = 5
		$script:restCalls = 0
		$script:restVersion = 'v99.0.0'
		Mock Invoke-RestMethod { $script:restCalls++ ; [PSCustomObject]@{ tag_name = $script:restVersion } }
	}
	AfterEach {
		$script:logDir = $script:saveLogDir
		$script:disableCheckPowerShellUpdate = $script:saveDisable
	}
	It '新しいバージョンがあれば案内を表示し、結果をキャッシュする' {
		$out = Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-String
		$out | Should -Match '99\.0\.0'
		$script:restCalls | Should -Be 1
		(Get-Content -LiteralPath $script:cacheFile)[1] | Should -Be '99.0.0'
	}
	It '更新のコマンドが分かるときは、それを表示する' {
		Mock Get-PowerShellUpdateCommand { 'brew upgrade powershell' }
		$out = Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-String -Width 500
		$out | Should -Match 'brew upgrade powershell'
		$out | Should -Not -Match 'github\.com/dongaba/TVerRec/wiki'
	}
	It '更新のコマンドが分からないときは、入れ方のページのURLを表示する' {
		Mock Get-PowerShellUpdateCommand { '' }
		$out = Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-String -Width 500
		$out | Should -Match 'github\.com/dongaba/TVerRec/wiki/PowerShell'
	}
	It '同じか古いバージョンなら案内を表示しない' {
		$script:restVersion = 'v1.0.0'
		$out = Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-String
		$out | Should -Not -Match 'PowerShell'
	}
	It '24時間以内ならGitHubに問い合わせずキャッシュで判定する' {
		Set-Content -LiteralPath $script:cacheFile -Value @([DateTime]::UtcNow.AddHours(-1).ToString('o'), '99.0.0')
		$out = Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-String
		$script:restCalls | Should -Be 0
		$out | Should -Match '99\.0\.0'
	}
	It '24時間を超えていたら再度問い合わせる' {
		Set-Content -LiteralPath $script:cacheFile -Value @([DateTime]::UtcNow.AddHours(-25).ToString('o'), '1.0.0')
		Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-Null
		$script:restCalls | Should -Be 1
	}
	It '無効化設定なら何もしない' {
		$script:disableCheckPowerShellUpdate = $true
		Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-Null
		$script:restCalls | Should -Be 0
	}
	It '取得に失敗しても例外にならず何も表示しない' {
		Mock Invoke-RestMethod { throw 'network error' }
		{ Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-Null } | Should -Not -Throw
	}
	It '壊れたキャッシュや想定外のバージョン文字列でも例外にならない' {
		Set-Content -LiteralPath $script:cacheFile -Value @('not-a-date', 'x.y.z')
		$script:restVersion = 'nightly'
		{ Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-Null } | Should -Not -Throw
	}
}

#----------------------------------------------------------------------
# バージョン比較
#----------------------------------------------------------------------
Describe 'Compare-Version' {
	It 'remote=<remote> と local=<local> を比較すると <expected>' -ForEach @(
		@{ remote = '1.2.3' ; local = '1.2.3' ; expected = 0 }
		@{ remote = '1.2.4' ; local = '1.2.3' ; expected = 1 }
		@{ remote = '1.2.3' ; local = '1.2.4' ; expected = -1 }
		@{ remote = '1.10' ; local = '1.9' ; expected = 1 }	# 文字列ではなく数値として比較する
		@{ remote = '1.9' ; local = '1.10' ; expected = -1 }
		@{ remote = '3.4.10' ; local = '3.4.9' ; expected = 1 }
		@{ remote = '2' ; local = '1.9.9' ; expected = 1 }
		@{ remote = '3.10.0' ; local = '3.9.9' ; expected = 1 }
		@{ remote = '10.0.0' ; local = '9.9.9' ; expected = 1 }
		@{ remote = '4.0.0' ; local = '3.4.9' ; expected = 1 }	# 先頭の区切りの大小が、後ろの区切りより優先
		@{ remote = '3.4.10' ; local = '4.0.0' ; expected = -1 }
		@{ remote = '1.2' ; local = '1.2.3' ; expected = -1 }	# 足りない区切りは0とみなす
		@{ remote = '1.2.3' ; local = '1.2' ; expected = 1 }
		@{ remote = '4.0.0' ; local = '4.0' ; expected = 0 }
		@{ remote = '4' ; local = '4.0.0' ; expected = 0 }
		@{ remote = '4.0.1' ; local = '4.0' ; expected = 1 }
		@{ remote = 'v4.0.0' ; local = '4.0.0' ; expected = 0 }	# 先頭のvは無視する
		@{ remote = '4.0.0' ; local = '4.0.0 beta 1' ; expected = 1 }	# betaなどの付いた版は、付いていない同じ番号の版より古い
		@{ remote = '4.0.0-beta.1' ; local = '4.0.0' ; expected = -1 }
		@{ remote = '4.0.1 beta 1' ; local = '4.0.0' ; expected = 1 }
		@{ remote = '3.4.9' ; local = '4.0.0 beta 1' ; expected = -1 }
		@{ remote = '4.0.0 Beta 10' ; local = '4.0.0 Beta 9' ; expected = 1 }	# betaの後ろの番号も、数値として比較する
		@{ remote = '4.0.0 rc 1' ; local = '4.0.0 beta 2' ; expected = 1 }
		@{ remote = '4.0.0 beta 1' ; local = '4.0.0-Beta1' ; expected = 0 }
		@{ remote = 'nightly' ; local = '4.0.0' ; expected = -1 }	# 番号のない版は、番号のある版より古いとみなす(例外にしない)
		@{ remote = '4.0.0' ; local = '' ; expected = 1 }
	) {
		Compare-Version -remote $remote -local $local | Should -Be $expected
	}
}

#----------------------------------------------------------------------
# ファイル・ディレクトリの存在チェック
#----------------------------------------------------------------------
Describe 'Invoke-TverrecPathCheck' {
	BeforeEach {
		Mock Write-Warning {}
		$script:pcDir = Join-Path $TestDrive ('pc{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:pcDir -Force | Out-Null
		$script:pcSample = Join-Path $script:pcDir 'sample.conf'
		Set-Content -LiteralPath $script:pcSample -Value 'sample' -NoNewline
	}
	It 'ディレクトリが存在すれば、何もしないこと' {
		{ Invoke-TverrecPathCheck -Path $script:pcDir -errorMessage 'ディレクトリ' } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '角かっこを含む名前のフォルダとファイルも、存在すると判定すること' {
		$dir = Join-Path $script:pcDir '[TV] 録画'
		[IO.Directory]::CreateDirectory($dir) | Out-Null
		$file = Join-Path $dir 'a[1].conf'
		[IO.File]::WriteAllText($file, 'mine')
		{ Invoke-TverrecPathCheck -Path $dir -errorMessage '保存先' } | Should -Not -Throw
		{ Invoke-TverrecPathCheck -Path $file -errorMessage '設定' -isFile } | Should -Not -Throw
	}
	It 'ファイルが存在すれば、サンプルがあっても上書きしないこと' {
		$target = Join-Path $script:pcDir 'target.conf'
		Set-Content -LiteralPath $target -Value 'mine' -NoNewline
		Invoke-TverrecPathCheck -Path $target -errorMessage 'ファイル' -isFile -sampleFilePath $script:pcSample
		[IO.File]::ReadAllText($target) | Should -Be 'mine'
	}
	It 'ディレクトリが存在せずサンプルもなければ、例外にすること' {
		{ Invoke-TverrecPathCheck -Path (Join-Path $script:pcDir 'nodir') -errorMessage '保存先' } | Should -Throw -ExpectedMessage ($script:msg.NotExist -f '保存先')
	}
	It 'ファイルが存在せずサンプルもなければ、例外にすること' {
		{ Invoke-TverrecPathCheck -Path (Join-Path $script:pcDir 'no.conf') -errorMessage '設定' -isFile } | Should -Throw -ExpectedMessage ($script:msg.NotExist -f '設定')
	}
	It 'サンプルのパスが指定されていても、サンプル自体がなければ例外にすること' {
		{ Invoke-TverrecPathCheck -Path (Join-Path $script:pcDir 'no.conf') -errorMessage '設定' -isFile -sampleFilePath (Join-Path $script:pcDir 'nosample') } | Should -Throw
	}
	It 'ファイルを指定したのにディレクトリしかなければ、存在しないものとして扱うこと' {
		{ Invoke-TverrecPathCheck -Path $script:pcDir -errorMessage '設定' -isFile } | Should -Throw
	}
	It '直し方を指定すると、探した場所と直し方とWikiのリンクを付けた例外にすること' {
		$target = Join-Path $script:pcDir 'nodir'
		$err = $null
		try { Invoke-TverrecPathCheck -Path $target -errorMessage '保存先' -fix '直し方の説明' -wikiPage '基本的な設定' } catch { $err = $_ }
		Test-GuidedError $err | Should -BeTrue
		$lines = $err.Exception.Message -split "`n"
		$lines[0] | Should -Be ($script:msg.NotExist -f '保存先')
		$lines[1] | Should -BeLike ('*{0}' -f $target)
		$lines[2] | Should -BeLike '*直し方の説明'
		$lines[3] | Should -BeLike '*https://github.com/dongaba/TVerRec/wiki/%*'
	}
	It '-continueを指定すると、存在しなくても警告だけで続行し、何も作らないこと' {
		$target = Join-Path $script:pcDir 'nodir'
		{ Invoke-TverrecPathCheck -Path $target -errorMessage '保存先' -continue $true } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 1 -Exactly
		Test-Path -LiteralPath $target | Should -BeFalse
	}
	It 'ファイルが存在せずサンプルがあれば、サンプルをコピーして作成すること' {
		$target = Join-Path $script:pcDir 'new.conf'
		Invoke-TverrecPathCheck -Path $target -errorMessage '設定' -isFile -sampleFilePath $script:pcSample
		[IO.File]::ReadAllText($target) | Should -Be 'sample'
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
}

#----------------------------------------------------------------------
# 設定で指定したファイル・ディレクトリの存在チェック
#----------------------------------------------------------------------
Describe 'Invoke-RequiredFileCheck' {
	BeforeAll {
		$script:rfNames = @('downloadBaseDir', 'downloadWorkDir', 'saveBaseDir', 'saveBaseDirArray', 'ytdlPath', 'ffmpegPath', 'ffprobePath', 'keywordFilePath', 'keywordFileSamplePath', 'ignoreFilePath', 'ignoreFileSamplePath', 'histFilePath', 'histFileSamplePath', 'listFilePath', 'listFileSamplePath', 'redownloadWhenSubtitleAdded')
		$script:rfSaved = @{}
		foreach ($n in $script:rfNames) {
			$script:rfSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
	}
	AfterAll {
		foreach ($n in $script:rfSaved.Keys) {
			if ('__unset__' -eq $script:rfSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:rfSaved[$n] }
		}
	}
	BeforeEach {
		Mock Write-Warning {}
		Mock Add-HistorySubtitleColumn { 'Exists' }
		$root = Join-Path $TestDrive ('rf{0}' -f [Guid]::NewGuid().ToString('N'))
		$script:rfRoot = $root
		foreach ($d in 'download', 'work', 'save1', 'save2') { New-Item -ItemType Directory -Path (Join-Path $root $d) -Force | Out-Null }
		foreach ($f in 'ytdl', 'ffmpeg', 'ffprobe', 'keyword.conf', 'ignore.conf', 'history.csv', 'list.csv', 'keyword.sample', 'ignore.sample', 'history.sample', 'list.sample') {
			Set-Content -LiteralPath (Join-Path $root $f) -Value ('content of {0}' -f $f) -NoNewline
		}
		$script:downloadBaseDir = Join-Path $root 'download'
		$script:downloadWorkDir = Join-Path $root 'work'
		$script:saveBaseDir = ''
		$script:ytdlPath = Join-Path $root 'ytdl'
		$script:ffmpegPath = Join-Path $root 'ffmpeg'
		$script:ffprobePath = Join-Path $root 'ffprobe'
		$script:keywordFilePath = Join-Path $root 'keyword.conf' ; $script:keywordFileSamplePath = Join-Path $root 'keyword.sample'
		$script:ignoreFilePath = Join-Path $root 'ignore.conf' ; $script:ignoreFileSamplePath = Join-Path $root 'ignore.sample'
		$script:histFilePath = Join-Path $root 'history.csv' ; $script:histFileSamplePath = Join-Path $root 'history.sample'
		$script:listFilePath = Join-Path $root 'list.csv' ; $script:listFileSamplePath = Join-Path $root 'list.sample'
		$script:redownloadWhenSubtitleAdded = $true
	}
	It '必要なファイルとディレクトリがそろっていれば、例外にならず警告も出ないこと' {
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It 'ダウンロード先と作業ディレクトリの末尾の区切り文字を取り除くこと' {
		$script:downloadBaseDir = (Join-Path $script:rfRoot 'download') + '/'
		$script:downloadWorkDir = (Join-Path $script:rfRoot 'work') + '/'
		Invoke-RequiredFileCheck | Out-Null
		$script:downloadBaseDir | Should -Be (Join-Path $script:rfRoot 'download')
		$script:downloadWorkDir | Should -Be (Join-Path $script:rfRoot 'work')
	}
	It 'ダウンロード先が未設定なら、例外にすること' {
		$script:downloadBaseDir = ''
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage (($script:msg.DirNotSpecified -f $script:msg.DownloadDir) + '*')
	}
	It 'ダウンロード先が存在しなければ、例外にすること' {
		$script:downloadBaseDir = Join-Path $script:rfRoot 'nodownload'
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage (($script:msg.NotExist -f $script:msg.DownloadDir) + '*')
	}
	It '作業ディレクトリが未設定なら、例外にすること' {
		$script:downloadWorkDir = ''
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage (($script:msg.DirNotSpecified -f $script:msg.WorkDir) + '*')
	}
	It '作業ディレクトリがダウンロード先と同じなら、例外にすること' {
		$script:downloadWorkDir = $script:downloadBaseDir
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage ($script:msg.WorkDirOverlap -f $script:downloadBaseDir, $script:downloadBaseDir)
	}
	It '作業ディレクトリがダウンロード先を含むフォルダなら、例外にすること' {
		$script:downloadWorkDir = $script:rfRoot
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage ($script:msg.WorkDirOverlap -f $script:rfRoot, $script:downloadBaseDir)
	}
	It '番組移動先は「;」区切りで複数指定でき、空白や末尾の区切り文字を取り除くこと' {
		$s1 = Join-Path $script:rfRoot 'save1' ; $s2 = Join-Path $script:rfRoot 'save2'
		$script:saveBaseDir = ('{0} ; {1}/' -f $s1, $s2)
		Invoke-RequiredFileCheck | Out-Null
		$script:saveBaseDirArray | Should -Be @($s1, $s2)
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '番組移動先の「;」が余っていても、空の移動先を除いて続行すること(<_>)' -ForEach @('{0};', ';{0}', '{0};;{0}', '{0}; ') {
		$s1 = Join-Path $script:rfRoot 'save1'
		$script:saveBaseDir = $_ -f $s1
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Not -Throw
		@($script:saveBaseDirArray | Sort-Object -Unique) | Should -Be @($s1)
	}
	It '番組移動先が存在しなくても、警告だけで続行すること' {
		$script:saveBaseDir = ('{0};{1}' -f (Join-Path $script:rfRoot 'save1'), (Join-Path $script:rfRoot 'nosave'))
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 1 -Exactly
	}
	It 'youtube-dlの実行ファイルがなければ、例外にすること' {
		$script:ytdlPath = Join-Path $script:rfRoot 'noytdl'
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage (($script:msg.NotExist -f 'youtube-dl') + '*')
	}
	It 'ffmpegまたはffprobeの実行ファイルがなければ、例外にすること' {
		$script:ffmpegPath = Join-Path $script:rfRoot 'noffmpeg'
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage (($script:msg.NotExist -f 'ffmpeg') + '*')
	}
	It 'ffprobeの実行ファイルがなければ、例外にすること' {
		$script:ffprobePath = Join-Path $script:rfRoot 'noffprobe'
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage (($script:msg.NotExist -f 'ffprobe') + '*')
	}
	It 'フォルダやツールがないときの例外には、探した場所と、直す設定またはファイル名を含めること' {
		$script:downloadBaseDir = Join-Path $script:rfRoot 'nodownload'
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage ('*{0}*$script:downloadBaseDir*' -f $script:downloadBaseDir)
		$script:downloadBaseDir = Join-Path $script:rfRoot 'download'
		$script:ffmpegPath = Join-Path $script:rfRoot 'noffmpeg'
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage ('*{0}*noffmpeg*' -f $script:ffmpegPath)
	}
	It 'キーワード・無視・履歴・リストのファイルがなければ、サンプルからコピーして作成すること' {
		foreach ($f in 'keyword.conf', 'ignore.conf', 'history.csv', 'list.csv') { Remove-Item -LiteralPath (Join-Path $script:rfRoot $f) }
		Invoke-RequiredFileCheck | Out-Null
		[IO.File]::ReadAllText($script:keywordFilePath) | Should -Be 'content of keyword.sample'
		[IO.File]::ReadAllText($script:ignoreFilePath) | Should -Be 'content of ignore.sample'
		[IO.File]::ReadAllText($script:histFilePath) | Should -Be 'content of history.sample'
		[IO.File]::ReadAllText($script:listFilePath) | Should -Be 'content of list.sample'
	}
	It '既存のキーワードファイルは、サンプルで上書きしないこと' {
		Invoke-RequiredFileCheck | Out-Null
		[IO.File]::ReadAllText($script:keywordFilePath) | Should -Be 'content of keyword.conf'
	}
	It 'ファイルもサンプルもなければ、例外にすること' {
		Remove-Item -LiteralPath $script:keywordFilePath
		Remove-Item -LiteralPath $script:keywordFileSamplePath
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage ($script:msg.NotExist -f $script:msg.KeywordFile)
	}
	It '履歴に字幕の列を追加したときは、そのメッセージを表示すること' {
		Mock Add-HistorySubtitleColumn { 'Added' }
		$out = @(Invoke-RequiredFileCheck)
		$out | Should -Contain $script:msg.HistorySubtitleColumnAdded
		$script:redownloadWhenSubtitleAdded | Should -BeTrue
	}
	It '履歴に字幕の列を追加できなかったときは、警告を出し、字幕追加時の再ダウンロードを無効にすること' {
		Mock Add-HistorySubtitleColumn { 'Failed' }
		Invoke-RequiredFileCheck | Out-Null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.HistorySubtitleColumnAddFailed }
		$script:redownloadWhenSubtitleAdded | Should -BeFalse
	}
}

Describe 'Test-YtdlCryptoModule(Windows)' -Skip:(-not $IsWindows) {
	BeforeAll {
		$script:tycSaved = @{}
		foreach ($n in 'preferredYoutubedl', 'ytdlPath') { $script:tycSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' } }
	}
	AfterAll {
		foreach ($n in $script:tycSaved.Keys) {
			if ('__unset__' -eq $script:tycSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:tycSaved[$n] }
		}
	}
	It 'Windowsでは確認せず、警告も出さないこと' {
		$script:preferredYoutubedl = 'yt-dlp'
		$script:ytdlPath = Join-Path $TestDrive 'yt-dlp'
		Set-Content -LiteralPath $script:ytdlPath -Value "#!nosuchpython`nprint(1)`n" -NoNewline
		Mock Get-Command {}
		Test-YtdlCryptoModule -WarningVariable warn -WarningAction SilentlyContinue
		$warn | Should -HaveCount 0
		Should -Invoke Get-Command -Times 0 -Exactly
	}
}

Describe 'Invoke-TVerRecUpdateCheck' {
	BeforeAll {
		$script:utc = @{}
		$script:utcDefinedUnblock = $false
		foreach ($n in 'timeoutSec', 'appVersion', 'scriptRoot', 'disableCheckTVerRecUpdate') { $script:utc[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' } }
		# * Linux/macOSにはUnblock-Fileがないため、モックできるよう関数を用意する
		if (!(Get-Command Unblock-File -ErrorAction SilentlyContinue)) { function global:Unblock-File { param($LiteralPath) } ; $script:utcDefinedUnblock = $true }
	}
	AfterAll {
		foreach ($n in $script:utc.Keys) {
			if ('__unset__' -eq $script:utc[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:utc[$n] }
		}
		if ($script:utcDefinedUnblock) { Remove-Item Function:\Unblock-File -ErrorAction SilentlyContinue }
	}
	BeforeEach {
		$script:timeoutSec = 5
		$script:appVersion = '3.5.0'
		$script:disableCheckTVerRecUpdate = $false
		$script:scriptRoot = Join-Path $TestDrive 'src'
		New-Item -ItemType Directory -Path (Join-Path $script:scriptRoot 'functions') -Force | Out-Null
		Mock Invoke-StatisticsCheck {}
		Mock Invoke-WebRequest {}
		Mock Unblock-File {}
		Mock Start-Sleep {}
		Mock Write-Warning {}
		function script:New-FakeRelease { param($Tag, $Body = 'body', [Boolean]$Pre = $false) [PSCustomObject]@{ Tag_Name = $Tag ; body = $Body ; prerelease = $Pre } }
	}
	It '最新リリースが現在と同じなら、警告も更新スクリプトの取得もしないこと' {
		Mock Invoke-RestMethod { @(New-FakeRelease 'v3.5.0') }
		$out = @(Invoke-TVerRecUpdateCheck)
		Should -Invoke Write-Warning -Times 0 -Exactly
		Should -Invoke Invoke-WebRequest -Times 0 -Exactly
		Should -Invoke Invoke-StatisticsCheck -Times 1 -Exactly -ParameterFilter { $Operation -eq 'launch' }
	}
	It '確認した最新の版を、画面の上に出すために残すこと。残せなくても、確認は続けること' {
		. (Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'src/functions/tverrec_notice_functions.ps1')
		Mock Invoke-RestMethod { @((New-FakeRelease 'v9.9.9' -Pre $true), (New-FakeRelease 'v3.6.0'), (New-FakeRelease 'v3.5.0')) }
		try {
			$script:updateCheckFilePath = Join-Path $TestDrive 'update_check.json'
			Invoke-TVerRecUpdateCheck | Out-Null
			(Read-TVerRecUpdateCheck -Path $script:updateCheckFilePath).tag | Should -Be 'v3.6.0'
			$script:updateCheckFilePath = Join-Path $TestDrive 'no-such-dir/update_check.json'
			{ Invoke-TVerRecUpdateCheck | Out-Null } | Should -Not -Throw
			Should -Invoke Write-Warning -ParameterFilter { $Message -eq ($script:msg.ToolRemoteVersion -f '3.6.0') } -Times 2 -Exactly
		} finally { $script:updateCheckFilePath = '' }
	}
	It '確認を無効にしていれば、GitHubに問い合わせず、新しいリリースがあっても何も表示しないこと(起動の統計は残す)' {
		$script:disableCheckTVerRecUpdate = $true
		Mock Invoke-RestMethod { @(New-FakeRelease 'v9.9.9') }
		Invoke-TVerRecUpdateCheck | Should -BeNullOrEmpty
		Should -Invoke Invoke-RestMethod -Times 0 -Exactly
		Should -Invoke Write-Warning -Times 0 -Exactly
		Should -Invoke Invoke-WebRequest -Times 0 -Exactly
		Should -Invoke Invoke-StatisticsCheck -Times 1 -Exactly -ParameterFilter { $Operation -eq 'launch' }
	}
	It '現在のバージョンのほうが新しい(開発版)なら、更新を促さないこと' {
		$script:appVersion = '3.6.0 beta 1'
		Mock Invoke-RestMethod { @(New-FakeRelease 'v3.5.0') }
		Invoke-TVerRecUpdateCheck | Out-Null
		Should -Invoke Write-Warning -Times 0 -Exactly
		Should -Invoke Invoke-WebRequest -Times 0 -Exactly
	}
	It 'プレリリースは無視して、正式リリースの最新と比較すること' {
		Mock Invoke-RestMethod { @((New-FakeRelease 'v9.9.9' -Pre $true), (New-FakeRelease 'v3.5.0')) }
		Invoke-TVerRecUpdateCheck | Out-Null
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '新しいリリースがあれば、バージョンを警告し、変更履歴を表示し、更新スクリプトを取得すること' {
		Mock Invoke-RestMethod { @((New-FakeRelease 'v3.6.0' '### 追加'), (New-FakeRelease 'v3.5.0' 'old')) }
		$out = (Invoke-TVerRecUpdateCheck) -join "`n"
		Should -Invoke Write-Warning -ParameterFilter { $Message -eq ($script:msg.ToolOutdated -f 'TVerRec') } -Times 1 -Exactly
		Should -Invoke Write-Warning -ParameterFilter { $Message -eq ($script:msg.ToolLocalVersion -f '3.5.0') } -Times 1 -Exactly
		Should -Invoke Write-Warning -ParameterFilter { $Message -eq ($script:msg.ToolRemoteVersion -f '3.6.0') } -Times 1 -Exactly
		$out | Should -Match ([regex]::Escape(($script:msg.ToolUpdateLog -f 'v3.6.0')))
		$out | Should -Match '■ 追加'
		$out | Should -Not -Match ([regex]::Escape(($script:msg.ToolUpdateLog -f 'v3.5.0')))
		Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -match 'master/src/functions/update_tverrec\.ps1$' -and $OutFile -match 'update_tverrec\.ps1$' -and $TimeoutSec -eq 5 }
		Should -Invoke Write-Warning -ParameterFilter { $Message -eq ($script:msg.ToolUpdateInstruction -f 'TVerRec', 'update_tverrec') } -Times 1 -Exactly
		Should -Invoke Start-Sleep -Times 10 -Exactly
	}
	It '現在より新しい複数のリリースがあれば、変更履歴をすべて表示すること' {
		Mock Invoke-RestMethod { @((New-FakeRelease 'v3.7.0'), (New-FakeRelease 'v3.6.0'), (New-FakeRelease 'v3.5.0')) }
		$out = (Invoke-TVerRecUpdateCheck) -join "`n"
		$out | Should -Match ([regex]::Escape(($script:msg.ToolUpdateLog -f 'v3.7.0')))
		$out | Should -Match ([regex]::Escape(($script:msg.ToolUpdateLog -f 'v3.6.0')))
	}
	It 'マイナーバージョンが2桁になっても、新しいリリースの変更履歴を表示すること(3.10.0 > 3.9.0)' {
		$script:appVersion = '3.9.0'
		Mock Invoke-RestMethod { @((New-FakeRelease 'v3.10.0'), (New-FakeRelease 'v3.9.0')) }
		$out = (Invoke-TVerRecUpdateCheck) -join "`n"
		$out | Should -Match ([regex]::Escape(($script:msg.ToolUpdateLog -f 'v3.10.0')))
	}
	It 'メジャーバージョンが上がったリリースがあれば、更新を促し、変更履歴を表示すること(4.0.0 > 3.4.9)' {
		$script:appVersion = '3.4.9'
		Mock Invoke-RestMethod { @((New-FakeRelease 'v4.0.0'), (New-FakeRelease 'v3.4.9')) }
		$out = (Invoke-TVerRecUpdateCheck) -join "`n"
		$out | Should -Match ([regex]::Escape(($script:msg.ToolUpdateLog -f 'v4.0.0')))
		$out | Should -Not -Match ([regex]::Escape(($script:msg.ToolUpdateLog -f 'v3.4.9')))
	}
	It 'betaを使っていて、同じ番号の正式版が公開されたら、更新を促し、変更履歴を表示すること' {
		$script:appVersion = '4.0.0 beta 1'
		Mock Invoke-RestMethod { @((New-FakeRelease 'v4.0.0'), (New-FakeRelease 'v3.4.9')) }
		$out = (Invoke-TVerRecUpdateCheck) -join "`n"
		$out | Should -Match ([regex]::Escape(($script:msg.ToolUpdateLog -f 'v4.0.0')))
		$out | Should -Not -Match ([regex]::Escape(($script:msg.ToolUpdateLog -f 'v3.4.9')))
		Should -Invoke Invoke-WebRequest -Times 1 -Exactly
	}
	It 'リリースが取得できなければ、警告して終了し、更新スクリプトは取得しないこと' {
		Mock Invoke-RestMethod { @() }
		Invoke-TVerRecUpdateCheck | Out-Null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ToolLatestNotIdentified -f 'TVerRec') }
		Should -Invoke Invoke-WebRequest -Times 0 -Exactly
	}
	It 'GitHubへの問い合わせが失敗したら、例外にならず警告して終了すること' {
		Mock Invoke-RestMethod { throw 'network down' }
		{ Invoke-TVerRecUpdateCheck | Out-Null } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ToolLatestNotRetrieved -f 'TVerRec') }
		Should -Invoke Invoke-WebRequest -Times 0 -Exactly
	}
	It '終了後は、進捗表示の設定を元に戻すこと(問い合わせ失敗時も)' {
		Mock Invoke-RestMethod { throw 'network down' }
		Invoke-TVerRecUpdateCheck | Out-Null
		$progressPreference | Should -Be 'Continue'
	}
}

Describe 'Invoke-ToolUpdateCheck' {
	BeforeAll {
		$script:tuc = if (Test-Path 'Variable:Script:scriptRoot') { $script:scriptRoot } else { '__unset__' }
	}
	AfterAll {
		if ('__unset__' -eq $script:tuc) { Remove-Variable -Name scriptRoot -Scope Script -ErrorAction SilentlyContinue }
		else { $script:scriptRoot = $script:tuc }
	}
	BeforeEach {
		$script:scriptRoot = Join-Path $TestDrive ('tuc{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path (Join-Path $script:scriptRoot 'functions') -Force | Out-Null
	}
	It '指定した更新スクリプトを実行し、成功すれば例外にならないこと' {
		$marker = Join-Path $TestDrive 'ran.txt'
		Set-Content -Path (Join-Path $script:scriptRoot 'functions/upd_ok.ps1') -Value "Set-Content -Path '$marker' -Value ran"
		{ Invoke-ToolUpdateCheck -scriptName 'upd_ok.ps1' -targetName 'ffmpeg' } | Should -Not -Throw
		Test-Path $marker | Should -BeTrue
	}
	It '更新スクリプトが失敗したら、更新失敗として例外にすること' {
		Set-Content -Path (Join-Path $script:scriptRoot 'functions/upd_ng.ps1') -Value 'exit 1'
		{ Invoke-ToolUpdateCheck -scriptName 'upd_ng.ps1' -targetName 'ffmpeg' } | Should -Throw -ExpectedMessage ($script:msg.ToolUpdateFailed -f 'ffmpeg')
	}
}
