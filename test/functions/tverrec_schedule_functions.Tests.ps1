Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	. (Join-Path $PSScriptRoot 'tverrec_functions.TestSetup.ps1')
}

AfterAll {
	if ($script:cleanupUserSetting) { Remove-Item -LiteralPath $script:userSettingPath -ErrorAction SilentlyContinue }
}

#----------------------------------------------------------------------
# ダウンロードスケジュールに合わせた一時停止
#----------------------------------------------------------------------
Describe 'Suspend-Process' {
	BeforeAll {
		$script:spSaved = @{}
		foreach ($n in 'scheduleStop', 'stopSchedule') {
			$script:spSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
	}
	AfterAll {
		foreach ($n in $script:spSaved.Keys) {
			if ('__unset__' -eq $script:spSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:spSaved[$n] }
		}
	}
	BeforeEach {
		$script:scheduleStop = $true
		$script:stopSchedule = @{ 'Mon' = @(10) ; 'Sat' = @(23) }
		$script:spNow = [DateTime]'2026-10-26 10:30:00'	# 月曜日
		Mock Get-Date { $script:spNow }
		Mock Start-Sleep { $script:spNow = $script:spNow.AddSeconds($Seconds) }	# 待機した分だけ時刻を進める
	}
	It 'スケジュール停止が無効なら、待機しない' {
		$script:scheduleStop = $false
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 0 -Exactly
	}
	It '停止時間帯なら、次の正時まで待機し、停止時間外になったら戻ること' {
		$out = @(Suspend-Process)
		Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 1800 }
		$out.Count | Should -Be 1	# 待機中のメッセージを1回表示
		$script:spNow | Should -Be ([DateTime]'2026-10-26 11:00:00')
	}
	It '停止時間帯でなければ、待機しない' {
		$script:stopSchedule = @{ 'Mon' = @(9) }
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 0 -Exactly
	}
	It '曜日が停止スケジュールになければ、待機しない' {
		$script:stopSchedule = @{ 'Tue' = @(10) }
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 0 -Exactly
	}
	It '停止時間帯が連続する場合は、停止時間外になるまで1時間ずつ待機すること' {
		$script:stopSchedule = @{ 'Mon' = @(10, 11) }
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 2 -Exactly
		Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 1800 }
		Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 3600 }
	}
	It '正時ちょうどなら、1時間待機すること' {
		$script:spNow = [DateTime]'2026-10-26 10:00:00'
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 3600 }
	}
	It '待機秒数は切り上げること' {
		$script:spNow = [DateTime]'2026-10-26 10:59:30.5'
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 30 }
	}
	It '23時台が停止時間帯でも、翌日0時までの時間だけ待機すること' {
		$script:spNow = [DateTime]'2026-10-24 23:30:00'	# 土曜日
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 1800 }
		$script:spNow | Should -Be ([DateTime]'2026-10-25 00:00:00')
	}
	It '日をまたいで停止時間帯が続く場合は、翌日の停止時間帯も考慮すること' {
		$script:stopSchedule = @{ 'Sat' = @(23) ; 'Sun' = @(0, 1) }
		$script:spNow = [DateTime]'2026-10-24 23:30:00'
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 3 -Exactly
		$script:spNow | Should -Be ([DateTime]'2026-10-25 02:00:00')
	}
	It '週をまたいで停止時間帯が続く場合は、日曜の次の月曜の停止時間帯も考慮すること' {
		$script:stopSchedule = @{ 'Sun' = @(23) ; 'Mon' = @(0) }
		$script:spNow = [DateTime]'2026-10-25 23:30:00'	# 日曜日
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 2 -Exactly
		Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 1800 }
		Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 3600 }
		$script:spNow | Should -Be ([DateTime]'2026-10-26 01:00:00')
	}
	It '停止スケジュールが空のハッシュテーブルなら、待機しない' {
		$script:stopSchedule = @{}
		{ Suspend-Process | Out-Null } | Should -Not -Throw
		Should -Invoke Start-Sleep -Times 0 -Exactly
	}
	It '該当曜日の停止時間帯が空配列なら、待機しない' {
		$script:stopSchedule = @{ 'Mon' = @() }
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 0 -Exactly
	}
	It '24時間すべてが停止時間帯でも、1時間ずつ待機を続け、最終的に停止時間外の曜日で戻ること' {
		$script:stopSchedule = @{ 'Mon' = @(0..23) }
		$script:spNow = [DateTime]'2026-10-26 22:00:00'
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 2 -Exactly
		$script:spNow | Should -Be ([DateTime]'2026-10-27 00:00:00')	# 火曜日は停止対象外
	}
}
