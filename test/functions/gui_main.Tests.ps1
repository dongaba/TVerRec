Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$targetFile = Join-Path $script:repoRoot 'src/gui/gui_main.ps1'
	Write-Host ('　テスト対象: {0}' -f $targetFile)
	# gui_main.ps1は読み込むとGUI(WPF)を起動するスクリプトのため、dot-sourceせず、関数の定義だけを取り出して使う
	$tokens = $null ; $parseErrors = $null
	$ast = [System.Management.Automation.Language.Parser]::ParseFile($targetFile, [ref]$tokens, [ref]$parseErrors)
	$funcAst = $ast.Find({ param ($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq 'Stop-JobChildProcess' }, $true)
	if (-not $funcAst) { throw 'Stop-JobChildProcess の定義が見つかりません' }
	. ([ScriptBlock]::Create($funcAst.Extent.Text))
	Write-Host ('　テスト対象の関数を読み込みました')
	# ウィンドウ表示後のループ処理も、関数と同じように、その部分だけを取り出して使う
	$loopAst = $ast.Find({ param ($a) $a -is [System.Management.Automation.Language.WhileStatementAst] -and $a.Condition.Extent.Text -eq '$mainWindow.IsVisible' }, $true)
	if (-not $loopAst) { throw 'ウィンドウ表示後のループ処理が見つかりません' }
	$script:guiMainLoopText = $loopAst.Extent.Text
	Write-Host ('　テスト対象のループ処理を読み込みました')
}

#----------------------------------------------------------------------
# ジョブが起動した子プロセスの強制終了
#----------------------------------------------------------------------
Describe 'Stop-JobChildProcess' {
	BeforeAll {
		$script:jcSaved = @{}
		foreach ($n in 'ytdlPath', 'ffmpegPath', 'ffprobePath') {
			$script:jcSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		# プロセスの代わりのオブジェクト(終了させられたプロセスの名前と、Killの引数を記録する)
		function script:New-TestProcess {
			Param ([String]$Name, $ParentId)
			$parent = if ($null -ne $ParentId) { [PSCustomObject]@{ Id = $ParentId } } else { $null }
			$process = [PSCustomObject]@{ Name = $Name ; Parent = $parent }
			$process | Add-Member -MemberType ScriptMethod -Name Kill -Value { Param ($entireProcessTree) $script:jcKilled.Add(('{0}:{1}' -f $this.Name, $entireProcessTree)) }
			return $process
		}
	}
	AfterAll {
		foreach ($n in $script:jcSaved.Keys) {
			if ($script:jcSaved[$n] -eq '__unset__') { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:jcSaved[$n] }
		}
	}
	BeforeEach {
		$script:ytdlPath = Join-Path $TestDrive 'bin/yt-dlp.exe'
		$script:ffmpegPath = Join-Path $TestDrive 'bin/ffmpeg.exe'
		$script:ffprobePath = Join-Path $TestDrive 'bin/ffprobe.exe'
		$script:jcKilled = [System.Collections.Generic.List[String]]::new()
	}
	It 'GUIのプロセスから起動されたプロセスだけを、プロセスツリーごと終了すること' {
		Set-StrictMode -Version Latest
		Mock Get-Process { @((New-TestProcess 'yt-dlp' $PID), (New-TestProcess 'ffmpeg' ($PID + 1)), (New-TestProcess 'pwsh' $PID)) }
		Stop-JobChildProcess
		$script:jcKilled | Should -Be @('yt-dlp:True', 'pwsh:True')
	}
	It '親プロセスを取得できないプロセスがあっても、例外にならず、GUIのプロセスから起動されたプロセスを終了すること' {
		# * gui_main.ps1と同じStrictModeで確認する(親プロセスがすでに終了しているプロセスは、Parentが$nullになる)
		Set-StrictMode -Version Latest
		Mock Get-Process { @((New-TestProcess 'pwsh' $null), (New-TestProcess 'yt-dlp' $PID)) }
		{ Stop-JobChildProcess } | Should -Not -Throw
		$script:jcKilled | Should -Be @('yt-dlp:True')
	}
	It 'youtube-dl・ffmpeg・ffprobe・pwshだけを対象にすること' {
		Set-StrictMode -Version Latest
		Mock Get-Process { @() }
		Stop-JobChildProcess
		Should -Invoke Get-Process -Times 1 -Exactly -ParameterFilter { ($Name -join ',') -eq 'yt-dlp,ffmpeg,ffprobe,pwsh' }
	}
}

#----------------------------------------------------------------------
# ウィンドウ表示後のループ処理(ジョブの出力の表示と、終了したジョブの削除)
#----------------------------------------------------------------------
Describe 'ウィンドウ表示後のループ処理' {
	BeforeAll {
		$script:loopSaved = @{}
		foreach ($n in 'msg', 'forceStopRequested') {
			$script:loopSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		# ループ処理を、画面の部品の代わりのオブジェクトと関数で実行する(対象のジョブが削除されたら、ウィンドウが閉じられたことにして終える)
		#	OnLog: 実行ログに1件表示するたびに呼び出す処理(表示している間にジョブが進む状況を作るために使う)
		#	BeforeReceive: ジョブの出力を受け取る直前に呼び出す処理(終了を確かめた後、出力を受け取るまでの間にジョブが進む状況を作るために使う)
		function script:Invoke-TestGuiMainLoop {
			[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = '取り出したループ処理が参照する変数を定義している')]
			Param (
				[Parameter(Mandatory = $true)]$TargetJob,
				[Parameter(Mandatory = $false)][ScriptBlock]$OnLog = $null,
				[Parameter(Mandatory = $false)][ScriptBlock]$BeforeReceive = $null
			)
			# gui_main.ps1がループ処理より前に定義している変数
			$jobTerminationStates = @('Completed', 'Failed', 'Stopped')
			$msgTypes = @('Output', 'Error', 'Warning', 'Verbose', 'Debug', 'Information')
			$guiRefreshIntervalMs = 1
			# 画面の部品の代わりのオブジェクト
			$mainWindow = [PSCustomObject]@{ IsVisible = $true }
			$btns = @([PSCustomObject]@{ IsEnabled = $false }, [PSCustomObject]@{ IsEnabled = $false })
			$btnExit = [PSCustomObject]@{ IsEnabled = $false }
			$btnKillAll = [PSCustomObject]@{ IsEnabled = $true }
			$lblStatus = [PSCustomObject]@{ Content = '' }
			$shown = [System.Collections.Generic.List[String]]::new()
			$loopState = @{ Count = 0 }
			# ループ処理が呼び出す関数の代わり(Get-Jobは、ほかのテストのジョブを巻き込まないよう、対象のジョブだけを返す)
			function Get-Job { Microsoft.PowerShell.Core\Get-Job -Id $TargetJob.Id -ErrorAction SilentlyContinue }
			function Out-ExecutionLog {
				Param ([String]$message = '', [String]$type = 'Output')
				$shown.Add(('{0}:{1}' -f $type, $message))
				if ($OnLog) { & $OnLog $message }
			}
			if ($BeforeReceive) {
				function Receive-Job {
					& $BeforeReceive
					Microsoft.PowerShell.Core\Receive-Job @args
				}
			}
			function Invoke-GarbageCollection { }
			function Sync-WpfEvent {
				# * ジョブが削除されない不具合があってもテストが終わるよう、回数にも上限を設ける
				$loopState.Count++
				if ((-not (Get-Job)) -or ($loopState.Count -ge 3000)) { $mainWindow.IsVisible = $false }
			}
			. ([ScriptBlock]::Create($script:guiMainLoopText))
			return [PSCustomObject]@{
				Shown          = @($shown)
				JobRemoved     = (-not (Get-Job))
				ButtonsEnabled = @($btns.ForEach({ $_.IsEnabled }))
				ExitEnabled    = $btnExit.IsEnabled
				KillAllEnabled = $btnKillAll.IsEnabled
				Status         = $lblStatus.Content
			}
		}
	}
	AfterAll {
		foreach ($n in $script:loopSaved.Keys) {
			if ($script:loopSaved[$n] -eq '__unset__') { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:loopSaved[$n] }
		}
	}
	BeforeEach {
		$script:msg = [PSCustomObject]@{ ProcessCompleted = '処理を終了しました' ; ProcessForceStopped = '処理を強制停止しました' }
		$script:forceStopRequested = $false
		$script:loopTestJob = $null
	}
	AfterEach {
		# ループ処理がジョブを削除しなかった場合の後始末
		if ($script:loopTestJob) { Microsoft.PowerShell.Core\Get-Job -Id $script:loopTestJob.Id -ErrorAction SilentlyContinue | Remove-Job -Force }
	}
	It 'ジョブの出力を表示している間に、ジョブが残りを出力して終了しても、最後の出力まで表示すること' {
		Set-StrictMode -Version Latest
		# 1行目を表示している間に、ジョブが残りの2行を出力して終了する状況を作る
		$gate = [System.Threading.ManualResetEventSlim]::new($false)
		$script:loopTestJob = Start-ThreadJob -ArgumentList $gate -ScriptBlock { Param ($gate) 'first' ; $null = $gate.Wait(30000) ; 'last 1' ; 'last 2' }
		$result = Invoke-TestGuiMainLoop -TargetJob $script:loopTestJob -OnLog {
			Param ($message)
			if ($message -eq 'first') { $gate.Set() ; $null = Wait-Job $script:loopTestJob -Timeout 30 }
		}
		$result.Shown | Should -Be @('Output:first', 'Output:last 1', 'Output:last 2')
		$result.JobRemoved | Should -BeTrue
	}
	It '終了したジョブを削除し、処理ボタンを有効に戻して、終了を表示すること' {
		Set-StrictMode -Version Latest
		$script:loopTestJob = Start-ThreadJob -ScriptBlock { 'done' }
		$result = Invoke-TestGuiMainLoop -TargetJob $script:loopTestJob
		$result.Shown | Should -Be @('Output:done')
		$result.JobRemoved | Should -BeTrue
		$result.ButtonsEnabled | Should -Be @($true, $true)
		$result.ExitEnabled | Should -BeTrue
		$result.KillAllEnabled | Should -BeFalse
		$result.Status | Should -Be '処理を終了しました'
	}
	It '強制停止を要求したジョブが停止したら、ジョブを削除して、強制停止を表示すること' {
		Set-StrictMode -Version Latest
		$script:loopTestJob = Start-ThreadJob -ScriptBlock { 'running' ; Start-Sleep -Seconds 30 }
		# 強制停止ボタンと同じように、停止を非同期で要求する
		$script:forceStopRequested = $true
		$script:loopTestJob.StopJobAsync()
		$result = Invoke-TestGuiMainLoop -TargetJob $script:loopTestJob
		$result.JobRemoved | Should -BeTrue
		$result.ButtonsEnabled | Should -Be @($true, $true)
		$result.Status | Should -Be '処理を強制停止しました'
		$script:forceStopRequested | Should -BeFalse
	}
	It '終了を確かめた後、出力を受け取るまでの間に、ジョブが例外で終了しても、エラーを1回だけ表示すること' {
		Set-StrictMode -Version Latest
		# * 例外で終了したジョブでは、Receive-Jobが、呼び出すたびに、終了の理由(同じ例外)をエラーとして返す
		$gate = [System.Threading.ManualResetEventSlim]::new($false)
		$script:loopTestJob = Start-ThreadJob -ArgumentList $gate -ScriptBlock { Param ($gate) 'before' ; $null = $gate.Wait(30000) ; throw 'テスト用のエラー' }
		$script:loopTestReceived = 0
		$result = Invoke-TestGuiMainLoop -TargetJob $script:loopTestJob -BeforeReceive {
			# 最初に出力を受け取る直前に、ジョブを例外で終了させる(ループ処理は、この回のジョブを、まだ実行中と見ている)
			$script:loopTestReceived++
			if ($script:loopTestReceived -eq 1) { $gate.Set() ; $null = Wait-Job $script:loopTestJob -Timeout 30 }
		}
		$script:loopTestReceived | Should -BeGreaterThan 1
		@($result.Shown -like '*テスト用のエラー*').Count | Should -Be 1
		$result.Shown[0] | Should -Be 'Output:before'
		$result.JobRemoved | Should -BeTrue
		$result.Status | Should -Be '処理を終了しました'
	}
}
