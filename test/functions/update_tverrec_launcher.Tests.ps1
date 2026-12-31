Import-Module Pester -MinimumVersion 6.0

# * unix/update_tverrec.sh の、終わったあとにEnterを待つ処理を確認する。Windowsでは実行しない
#   疑似端末(scriptコマンド)の中で実行し、pwshとpsは、同じ名前の仮のコマンドに差し替える(更新も通信もしない)

BeforeDiscovery { $script:skipLauncherTest = $IsWindows -or !(Get-Command script -CommandType Application -ErrorAction SilentlyContinue) }

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	Write-Host ('　テスト対象: {0}' -f (Join-Path $script:repoRoot 'unix/update_tverrec.sh'))

	# 仮のコマンドを用意して update_tverrec.sh を実行する。戻り値は、画面の表示と、終了コード
	function script:Invoke-UpdateLauncher {
		Param (
			[AllowEmptyString()][String]$ParentName,	# psが返す、親プロセスの名前
			[Switch]$NoTerminal,
			[Switch]$NoPwsh
		)
		$dir = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($name in 'unix', 'bin') { New-Item -ItemType Directory -Path (Join-Path $dir $name) -Force | Out-Null }
		Copy-Item -LiteralPath (Join-Path $script:repoRoot 'unix/update_tverrec.sh') -Destination (Join-Path $dir 'unix')
		[System.IO.File]::WriteAllText((Join-Path $dir 'bin/ps'), "#!/bin/bash`necho '$ParentName'`n")
		if (!$NoPwsh) { [System.IO.File]::WriteAllText((Join-Path $dir 'bin/pwsh'), "#!/bin/bash`necho 'fake pwsh'`n") }
		# * PATHを仮のコマンドだけにするため、ほかに使うコマンドはリンクを置く
		foreach ($name in 'bash', 'dirname', 'readlink') { New-Item -ItemType SymbolicLink -Path (Join-Path $dir "bin/$name") -Target (Get-Command $name -CommandType Application)[0].Source | Out-Null }
		$run = Join-Path $dir 'run.sh'
		[System.IO.File]::WriteAllText($run, "PATH='$dir/bin' bash '$dir/unix/update_tverrec.sh'`necho `"status=`$?`"`n")
		& chmod -R +x (Join-Path $dir 'bin')
		$output = if ($NoTerminal) { '' | & bash $run 2>&1 }
		elseif ($IsMacOS) { '' | & script -q /dev/null bash $run 2>&1 }
		else { '' | & script -qec "bash '$run'" /dev/null 2>&1 }
		return ($output -join "`n")
	}
}

Describe 'update_tverrec.sh(終わったあとにEnterを待つ)' -Skip:$script:skipLauncherTest {
	It '親プロセスが <_> なら(ダブルクリックで開いた端末)、Enterを待つこと' -ForEach @('gnome-terminal-', 'x-terminal-emul', 'konsole') {
		$output = Invoke-UpdateLauncher -ParentName $_
		$output | Should -Match 'Completed \.\.\.'
		$output | Should -Match 'Press Enter to close'
		$output | Should -Match 'status=0'
	}

	It '親プロセスが「<_>」なら、待たないこと' -ForEach @('bash', '-bash', '/bin/zsh', 'fish', 'pwsh', 'sh', 'sshd-session', 'sudo', '') {
		$output = Invoke-UpdateLauncher -ParentName $_
		$output | Should -Match 'Completed \.\.\.'
		$output | Should -Not -Match 'Press Enter to close'
		$output | Should -Match 'status=0'
	}

	It '入力できる端末がなければ(自動の実行など)、待たないこと' {
		$output = Invoke-UpdateLauncher -ParentName 'cron' -NoTerminal
		$output | Should -Match 'Completed \.\.\.'
		$output | Should -Not -Match 'Press Enter to close'
		$output | Should -Match 'status=0'
	}

	It 'PowerShellがないときも、案内を読めるようにEnterを待ち、終了コードは127のままにすること' {
		$output = Invoke-UpdateLauncher -ParentName 'gnome-terminal-' -NoPwsh
		$output | Should -Match 'PowerShell \(pwsh\) is not installed'
		$output | Should -Match 'Press Enter to close'
		$output | Should -Match 'status=127'
	}
}
