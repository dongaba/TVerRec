Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	foreach ($name in 'common_system_functions', 'common_progress_functions', 'common_log_functions', 'common_power_functions') { . (Join-Path $script:repoRoot ('src/functions/{0}.ps1' -f $name)) }
	$script:msg = (Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json).'ja-JP'
}

Describe '実行ログの保存' {
	BeforeEach {
		$script:logDir = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:logDir | Out-Null
		$script:execLogRetentionDays = 30
	}
	It '日数を過ぎた実行ログだけを削除すること' {
		foreach ($name in 'exec_PC_20260101.log', 'exec_PC_20260101_123.log', 'exec_PC_20261231.log', 'exec_memo.log', 'ytdl_out_1.log') { Set-Content -LiteralPath (Join-Path $script:logDir $name) -Value 'x' }
		foreach ($name in 'exec_PC_20260101.log', 'exec_PC_20260101_123.log', 'exec_memo.log', 'ytdl_out_1.log') { [IO.File]::SetLastWriteTime((Join-Path $script:logDir $name), [DateTime]::Now.AddDays(-31)) }
		Remove-OldExecLog
		(Get-ChildItem -LiteralPath $script:logDir).Name | Sort-Object | Should -Be @('exec_memo.log', 'exec_PC_20261231.log', 'ytdl_out_1.log')
	}
	It '日数が0なら、削除しないこと' {
		$script:execLogRetentionDays = 0
		$path = Join-Path $script:logDir 'exec_PC_20000101.log'
		Set-Content -LiteralPath $path -Value 'x'
		[IO.File]::SetLastWriteTime($path, [DateTime]'2000-01-01')
		Remove-OldExecLog
		Test-Path -LiteralPath $path | Should -BeTrue
	}
	It '空の行も含めて、順に追記すること' {
		Add-ExecLog -Line '一行目', ''
		Add-ExecLog -Line '二行目'
		Add-ExecLog -Line @()
		$lines = @(Get-Content -LiteralPath (Get-ExecLogPath) -Encoding UTF8)
		$lines.Count | Should -Be 3
		$lines[2] | Should -Match '^\d\d:\d\d:\d\d 二行目$'
	}
	It 'コンソールの表示を保存し、2回呼んでも続けて保存し、同じファイルを使っていても別のファイルに保存すること' {
		# * テストの出力を巻き込まないように、別のPowerShellで動かす
		$code = @'
Set-StrictMode -Version Latest
$script:logDir = $args[0] ; $script:execLogRetentionDays = 30
. $args[1]
Start-ExecLog ; Write-Output 'line-1' ; Start-ExecLog ; Write-Warning 'line-2'
if ($args.Count -gt 2) { & $args[2] -NoProfile -File $PSCommandPath $args[0] $args[1] | Out-Null ; Add-ExecLog -Line 'gui-line' ; Write-Output 'line-3' }
'@
		$scriptPath = Join-Path $TestDrive 'log.ps1'
		Set-Content -LiteralPath $scriptPath -Value $code -Encoding UTF8
		$pwshPath = (Get-Process -Id $PID).Path
		$logPath = Get-ExecLogPath
		& $pwshPath -NoProfile -File $scriptPath $script:logDir (Join-Path $script:repoRoot 'src/functions/common_log_functions.ps1') | Out-Null
		$text = Get-Content -LiteralPath $logPath -Raw -Encoding UTF8
		$text | Should -Match '(?s)line-1.*line-2'
		# 3つ目の引数を渡すと、保存している間に、もう1つの処理を動かす
		& $pwshPath -NoProfile -File $scriptPath $script:logDir (Join-Path $script:repoRoot 'src/functions/common_log_functions.ps1') $pwshPath | Out-Null
		$files = @(Get-ChildItem -LiteralPath $script:logDir)
		$files.Count | Should -Be 3
		$text = Get-Content -LiteralPath $logPath -Raw -Encoding UTF8
		[Regex]::Matches($text, 'line-1').Count | Should -Be 2
		$text | Should -Match 'line-3'
		$text | Should -Not -Match 'gui-line'
	}
	It '保存の途中でファイルが変わったら(日付が変わったときなど)切り替え、保存している間のGUIからの追記は別のファイルに書き、保存できないときは警告して続けること' {
		# * テストと同じプロセスで動かす。保存している間のテストの表示もファイルに入るので、終わったら必ず保存をやめる
		Remove-Variable -Name tverrecExecLog -Scope Global -ErrorAction SilentlyContinue
		$firstDir = $script:logDir
		$secondDir = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $secondDir | Out-Null
		try {
			Start-ExecLog
			$firstPath = Get-ExecLogPath
			$global:tverrecExecLog.Path | Should -Be $firstPath
			# 保存している間は、画面(GUI)からの追記を、プロセスIDを付けた別のファイルに書く
			Add-ExecLog -Line 'gui-line'
			Get-Content -LiteralPath (Get-ExecLogPath -Suffix ('_{0}' -f $PID)) -Raw -Encoding UTF8 | Should -Match 'gui-line'
			# 同じファイルなら、何もしない
			$mutex = $global:tverrecExecLog.Mutex
			Start-ExecLog
			[Object]::ReferenceEquals($global:tverrecExecLog.Mutex, $mutex) | Should -BeTrue
			# ファイルが変わったら、切り替える
			$script:logDir = $secondDir
			Start-ExecLog
			$global:tverrecExecLog.Path | Should -Be (Get-ExecLogPath)
			$global:tverrecExecLog.Path | Should -Not -Be $firstPath
			Test-Path -LiteralPath (Get-ExecLogPath) | Should -BeTrue
			# 保存できない場所なら、警告して、前の保存先を覚えたままにする
			$script:logDir = Join-Path $TestDrive 'missing-dir'
			$warnings = @(Start-ExecLog 3>&1)
			$warnings.Count | Should -Be 1
			[String]$warnings[0] | Should -Be ($script:msg.ExecLogSaveFailed -f (Get-ExecLogPath))
		} finally {
			try { Stop-Transcript | Out-Null } catch { Write-Debug $_.Exception.Message }
			$current = Get-Variable -Name tverrecExecLog -Scope Global -ValueOnly -ErrorAction SilentlyContinue
			if ($current) { $current.Mutex.Dispose() }
			Remove-Variable -Name tverrecExecLog -Scope Global -ErrorAction SilentlyContinue
			$script:logDir = $firstDir
		}
	}
}

Describe 'スリープの防止' {
	AfterEach { Stop-SleepPrevention }
	It 'コマンドを1回だけ起動し、やめたら終了すること' -Skip:$IsWindows {
		Mock Get-SleepPreventionCommand { [PSCustomObject]@{ FilePath = '/bin/sleep' ; Arguments = '60' } }
		Start-SleepPrevention
		$process = Get-Variable -Name tverrecSleepPrevention -Scope Global -ValueOnly
		Start-SleepPrevention
		Should -Invoke Get-SleepPreventionCommand -Times 1 -Exactly
		$process.HasExited | Should -BeFalse
		Stop-SleepPrevention
		$process.WaitForExit(5000) | Should -BeTrue
	}
	It 'コマンドがなくても、エラーにならないこと' -Skip:$IsWindows {
		Mock Get-SleepPreventionCommand { $null }
		{ Start-SleepPrevention ; Stop-SleepPrevention } | Should -Not -Throw
	}
	It 'Windowsで、エラーにならないこと' -Skip:(!$IsWindows) {
		{ Set-WindowsSleepState -Prevent $true ; Set-WindowsSleepState -Prevent $false } | Should -Not -Throw
	}
}

Describe 'Invoke-ComputerPowerOff' {
	# * 本当に電源を切らないように、コマンドは必ず差し替える
	It '成功したら空文字、失敗したら理由を返すこと' -Skip:$IsWindows {
		Mock Get-PowerOffCommand { [PSCustomObject]@{ FilePath = '/bin/sh' ; Arguments = @('-c', 'exit 0') } }
		Invoke-ComputerPowerOff | Should -BeExactly ''
		Mock Get-PowerOffCommand { [PSCustomObject]@{ FilePath = '/bin/sh' ; Arguments = @('-c', 'echo denied >&2; exit 3') } }
		Invoke-ComputerPowerOff | Should -BeExactly 'denied (3)'
		Mock Get-PowerOffCommand { $null }
		Invoke-ComputerPowerOff | Should -Not -BeNullOrEmpty
		Test-PowerOffAvailable | Should -BeFalse
	}
}
Describe 'OSごとのコマンド(スリープの防止と、電源を切る処理)' {
	It 'スリープを防ぐコマンドは、OSに合ったコマンドを、このプロセスが終わるまで動くように返し、なければ$nullを返すこと' -Skip:$IsWindows {
		Mock Get-Command { [PSCustomObject]@{ Source = '/fake/{0}' -f $Name } } -ParameterFilter { $CommandType -eq 'Application' }
		$command = Get-SleepPreventionCommand
		$command.FilePath | Should -Be $(if ($IsMacOS) { '/fake/caffeinate' } else { '/fake/systemd-inhibit' })
		$command.Arguments | Should -Match ('\b{0}\b' -f $PID)
		Mock Get-Command { } -ParameterFilter { $CommandType -eq 'Application' }
		Get-SleepPreventionCommand | Should -BeNullOrEmpty
	}
	It '電源を切るコマンドは、管理者の権限がいらない、OSに合ったコマンドを返し、なければ$nullを返すこと' {
		Mock Get-Command { [PSCustomObject]@{ Source = '/fake/{0}' -f $Name } } -ParameterFilter { $CommandType -eq 'Application' }
		$command = Get-PowerOffCommand
		$expected = if ($IsWindows) { 'shutdown.exe' } elseif ($IsMacOS) { 'osascript' } else { 'systemctl' }
		$command.FilePath | Should -Be ('/fake/{0}' -f $expected)
		$command.Arguments.Count | Should -BeGreaterThan 0
		Mock Get-Command { } -ParameterFilter { $CommandType -eq 'Application' }
		Get-PowerOffCommand | Should -BeNullOrEmpty
		Test-PowerOffAvailable | Should -BeFalse
		Invoke-ComputerPowerOff | Should -Be 'command not found'
	}
	It '電源を切れるかどうかは、Linuxではsystemdの答えで決め、ほかのOSではコマンドがあれば切れるとすること' {
		Mock Get-PowerOffCommand { [PSCustomObject]@{ FilePath = '/fake/poweroff' ; Arguments = @() } }
		# Linuxでの問い合わせ(busctl)の代わり
		$script:busctlAnswer = 's "yes"'
		function busctl { $script:busctlAnswer }
		Test-PowerOffAvailable | Should -BeTrue
		$script:busctlAnswer = 's "challenge"'
		Test-PowerOffAvailable | Should -Be (!$IsLinux)
	}
	It 'macOSでだけ、電源を切るための許可の確認画面を、先に出しておくこと' {
		# * 本当に確認画面を出さないように、必ず差し替える
		Mock Start-Process { }
		Request-PowerOffPermission
		Should -Invoke Start-Process -Times $(if ($IsMacOS) { 1 } else { 0 }) -Exactly
		Mock Start-Process { throw '起動できません' }
		{ Request-PowerOffPermission } | Should -Not -Throw
	}
	It 'スリープを防ぐコマンドを起動できなくても、エラーにならず、あとでやめても何も起きないこと' -Skip:$IsWindows {
		Mock Get-SleepPreventionCommand { [PSCustomObject]@{ FilePath = (Join-Path $TestDrive 'no-such-command') ; Arguments = 'x' } }
		{ Start-SleepPrevention ; Stop-SleepPrevention } | Should -Not -Throw
		Get-Variable -Name tverrecSleepPrevention -Scope Global -ValueOnly -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
	}
	It 'Windowsでは、スリープの防止を始めて、やめられること' -Skip:(!$IsWindows) {
		Start-SleepPrevention
		Get-Variable -Name tverrecSleepPrevention -Scope Global -ValueOnly | Should -Be 'windows'
		Start-SleepPrevention
		Stop-SleepPrevention
		Get-Variable -Name tverrecSleepPrevention -Scope Global -ValueOnly | Should -BeNullOrEmpty
	}
}

Describe 'Test-WorkStopRequested' {
	AfterEach { Remove-Variable -Name guiProgress -Scope Global -ErrorAction SilentlyContinue }
	It '画面から求められたときだけ、連続実行を止めること' {
		Set-StrictMode -Version Latest
		Test-WorkStopRequested | Should -BeFalse
		Set-Variable -Name guiProgress -Value @{ StopAfterRound = $true } -Scope Global
		Test-WorkStopRequested | Should -BeTrue
	}
}
