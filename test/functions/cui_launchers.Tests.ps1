Import-Module Pester -MinimumVersion 6.0

# * win/cui・unix/cui の起動ファイルを、一時フォルダに写して、本物のpwshで実行する
#   呼び出される src のスクリプトは、呼び出されたことを記録するだけの代わりのものにする

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	Write-Host ('　テスト対象: {0}' -f (Join-Path $script:repoRoot 'win/cui, unix/cui'))
	$script:osDir = if ($IsWindows) { 'win' } else { 'unix' }

	# 指定した起動ファイルと、代わりの src のスクリプトだけがあるフォルダを作る
	function script:New-TestLauncher {
		Param ([String]$Name, [String]$Folder)
		$root = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N')) $Folder
		foreach ($dir in ('{0}/cui' -f $script:osDir), 'src', 'log') { New-Item -ItemType Directory -Path (Join-Path $root $dir) -Force | Out-Null }
		$launcher = '{0}/cui/{1}.{2}' -f $script:osDir, $Name, $(if ($IsWindows) { 'cmd' } else { 'sh' })
		Copy-Item -LiteralPath (Join-Path $script:repoRoot $launcher) -Destination (Join-Path $root $launcher)
		$common = if ($IsWindows) { 'win/common.cmd' } else { 'unix/common.sh' }
		Copy-Item -LiteralPath (Join-Path $script:repoRoot $common) -Destination (Join-Path $root $common)
		$record = '[System.IO.File]::WriteAllText((Join-Path $PSScriptRoot "../log/called"), ("{0}|{1}" -f (Split-Path -Leaf $PSCommandPath), (Split-Path -Leaf (Get-Location).Path)))'
		[System.IO.File]::WriteAllText((Join-Path $root ('src/{0}.ps1' -f ($Name -replace '^[a-z]\.'))), $record)
		return [PSCustomObject]@{ Root = $root ; Path = Join-Path $root $launcher ; Called = Join-Path $root 'log/called' }
	}
}

Describe 'cuiフォルダの起動ファイル' {
	It '<name> を、別のフォルダから実行しても、src のスクリプトを呼び出すこと' -ForEach @(
		@{ name = 'a.download_bulk' }
		@{ name = 'b.delete_trash' }
		@{ name = 'c.validate_video' }
		@{ name = 'd.move_video' }
		@{ name = 'e.repair_subtitle' }
		@{ name = 'x.generate_list' }
		@{ name = 'y.download_list' }
		@{ name = 'z.download_single' }
	) {
		$scriptName = '{0}.ps1' -f ($name -replace '^[a-z]\.')
		Join-Path $script:repoRoot 'src' $scriptName | Should -Exist
		$launcher = New-TestLauncher -Name $name -Folder 'TVer Rec'
		Push-Location -LiteralPath $TestDrive
		try {
			# * Windowsの起動ファイルは、最後にキー入力を待つため、空の入力を渡す
			if ($IsWindows) { $null | & $launcher.Path | Out-Null }
			else { & bash $launcher.Path | Out-Null }
		} finally { Pop-Location }
		# 実行するときのフォルダは、cuiフォルダに移す前と同じ(win または unix)
		$launcher.Called | Should -Exist
		Get-Content -LiteralPath $launcher.Called -Raw | Should -Be ('{0}|{1}' -f $scriptName, $script:osDir)
	}

	It 'シンボリックリンクから実行しても、src のスクリプトを呼び出すこと' -Skip:$IsWindows {
		$launcher = New-TestLauncher -Name 'a.download_bulk' -Folder 'TVerRec'
		$link = Join-Path $TestDrive 'link.sh'
		New-Item -ItemType SymbolicLink -Path $link -Target $launcher.Path | Out-Null
		& bash $link | Out-Null
		Get-Content -LiteralPath $launcher.Called -Raw | Should -Be 'download_bulk.ps1|unix'
	}

	It 'PowerShellもwingetもなければ、案内を表示して、src のスクリプトを呼び出さずに終了すること' -Skip:(-not $IsWindows) {
		$launcher = New-TestLauncher -Name 'a.download_bulk' -Folder 'TVer Rec'
		$path = $env:PATH
		try {
			$env:PATH = Join-Path $env:SystemRoot 'System32'
			$output = ($null | & $launcher.Path) -join "`n"
		} finally { $env:PATH = $path }
		$output | Should -Match 'App Installer is required'
		$launcher.Called | Should -Not -Exist
	}

	It 'winとunixに、同じ名前の起動ファイルがそろっていて、元の場所には残っていないこと' {
		$win = @(Get-ChildItem -LiteralPath (Join-Path $script:repoRoot 'win/cui') -File).BaseName | Sort-Object
		$unix = @(Get-ChildItem -LiteralPath (Join-Path $script:repoRoot 'unix/cui') -File).BaseName | Sort-Object
		$win.Count | Should -Be 10
		$unix | Should -Be $win
		foreach ($name in $win) {
			Join-Path $script:repoRoot ('win/{0}.cmd' -f $name) | Should -Not -Exist
			Join-Path $script:repoRoot ('unix/{0}.sh' -f $name) | Should -Not -Exist
		}
	}
}

Describe 'win/common.cmd(Windowsの起動ファイルの共通処理)' {
	BeforeAll {
		$script:winText = @{}
		foreach ($file in Get-ChildItem -LiteralPath (Join-Path $script:repoRoot 'win') -Filter '*.cmd' -File -Recurse) {
			$script:winText[$file.Name] = [System.IO.File]::ReadAllText($file.FullName)
		}
	}

	It 'PowerShellのインストールは、common.cmd と、単体で更新される update_tverrec.cmd だけに書かれていること' {
		@($script:winText.Keys).Where({ $script:winText[$_] -match 'winget install' }) | Sort-Object | Should -Be @('common.cmd', 'update_tverrec.cmd')
		$script:winText['update_tverrec.cmd'] | Should -Not -Match '(?m)^\s*call '
	}

	It '呼び出している処理が、すべて common.cmd にあること' {
		$calls = @($script:winText.Values).ForEach({ [Regex]::Matches($_, '(?m)^call \.\\common\.cmd (\w+)').ForEach({ $_.Groups[1].Value }) })
		$calls.Count | Should -Be 11
		foreach ($name in $calls | Sort-Object -Unique) {
			$script:winText['common.cmd'] | Should -Match ('(?m)^if "%~1"=="{0}" goto :{0}\r?$' -f $name)
			$script:winText['common.cmd'] | Should -Match ('(?m)^:{0}\r?$' -f $name)
		}
	}

	It 'winの起動ファイルは、すべて、改行がCRLFだけであること(LFが混ざると、コマンドプロンプトが正しく読めない)' {
		$script:winText.Count | Should -BeGreaterThan 10
		@($script:winText.Keys).Where({ $script:winText[$_] -match "(?<!`r)`n" }) | Should -BeNullOrEmpty
	}

	It '改行がすべてCRLFで、実行される範囲のコメントに、日本語を書かないこと' {
		$text = $script:winText['common.cmd']
		[Regex]::Matches($text, "(?<!`r)`n").Count | Should -Be 0
		$executed = $text.Substring(0, $text.LastIndexOf("`texit`r`n"))
		@(($executed -split "`r`n") -match '^\s*rem .*[^\x00-\x7F]') | Should -BeNullOrEmpty
	}

	It '利用者のPowerShellのプロファイルを読み込まないこと(-NoProfileを付けて、PowerShellを起動する)' {
		$files = @(Get-ChildItem -Path (Join-Path $script:repoRoot 'win'), (Join-Path $script:repoRoot 'unix') -Recurse -File -Include '*.cmd', '*.sh', '*.command')
		$lines = @($files | Select-String -Pattern "(?:^|[\s('])pwsh\s+(?:-|[`"'])").Where({ $_.Line -notmatch '^\s*(rem|#)' })
		$lines.Count | Should -BeGreaterThan 10
		@($lines.Where({ $_.Line -notmatch 'pwsh -NoProfile ' }).ForEach({ '{0}: {1}' -f $_.Filename, $_.Line })) | Should -BeNullOrEmpty
		# yt-dlpが、ダウンロードのあとに呼び出すもの
		[System.IO.File]::ReadAllText((Join-Path $script:repoRoot 'src/functions/tverrec_ytdl_functions.ps1')) | Should -Match "'pwsh -NoProfile -Command "
	}

	It 'スクリプトの実行と、呼び出し元に戻る処理が、同じ行にあること(実行中に更新されても、置き換わったファイルの続きを読まない)' {
		@(($script:winText['common.cmd'] -split "`r`n") -match '%~2').Trim() | Should -Be @('pwsh -NoProfile -ExecutionPolicy Unrestricted "%~2" %3 %4 %5 %6 %7 %8 %9 & exit /b')
	}
}
