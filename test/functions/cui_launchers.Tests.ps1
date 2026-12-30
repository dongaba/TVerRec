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
		if (!$IsWindows) { Copy-Item -LiteralPath (Join-Path $script:repoRoot 'unix/common.sh') -Destination (Join-Path $root 'unix') }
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

	It 'winとunixに、同じ名前の起動ファイルがそろっていて、元の場所には残っていないこと' {
		$win = @(Get-ChildItem -LiteralPath (Join-Path $script:repoRoot 'win/cui') -File).BaseName | Sort-Object
		$unix = @(Get-ChildItem -LiteralPath (Join-Path $script:repoRoot 'unix/cui') -File).BaseName | Sort-Object
		$win.Count | Should -Be 7
		$unix | Should -Be $win
		foreach ($name in $win) {
			Join-Path $script:repoRoot ('win/{0}.cmd' -f $name) | Should -Not -Exist
			Join-Path $script:repoRoot ('unix/{0}.sh' -f $name) | Should -Not -Exist
		}
	}
}
