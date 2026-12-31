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

Describe 'Test-WorkStopRequested' {
	AfterEach { Remove-Variable -Name guiProgress -Scope Global -ErrorAction SilentlyContinue }
	It '画面から求められたときだけ、連続実行を止めること' {
		Set-StrictMode -Version Latest
		Test-WorkStopRequested | Should -BeFalse
		Set-Variable -Name guiProgress -Value @{ StopAfterRound = $true } -Scope Global
		Test-WorkStopRequested | Should -BeTrue
	}
}
