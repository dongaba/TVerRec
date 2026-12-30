Import-Module Pester -MinimumVersion 6.0

# * unix/cui/start_tverrec.sh と unix/cui/stop_tverrec.sh は、TVerRecと同じ並びの一時フォルダにコピーし、周回(loop.ps1)の代わりに
#   「止められるまで待つだけ」のスクリプトを置いて、実際に起動・停止して確認する。Windowsでは実行しない(-Skip:$IsWindows)
#   周回が起動するダウンロード(yt-dlp や ffmpeg)の代わりには、待つだけのシェルスクリプトを起動させる
# * win/cui/stop_tverrec.cmd が止める対象を決める src/find_loop_process.ps1 は、プロセスの一覧を渡して確認する(どのOSでも実行できる)。
#   Windowsでは、さらに、実際に起動したプロセスを stop_tverrec.cmd で停止して確認する(-Skip:(-not $IsWindows))
# * win/cui/start_tverrec.cmd は、タイトルを付けたコンソールのウィンドウがないと動かせないため、
#   ファイルの内容(PIDファイルの場所の指定と、周回を実行する行の位置)だけを確認する

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	Write-Host ('　テスト対象: {0}' -f (Join-Path $script:repoRoot 'unix/cui/start_tverrec.sh, stop_tverrec.sh'))
	Write-Host ('　テスト対象: {0}' -f (Join-Path $script:repoRoot 'win/cui/start_tverrec.cmd, stop_tverrec.cmd'))
	Write-Host ('　テスト対象: {0}' -f (Join-Path $script:repoRoot 'src/find_loop_process.ps1'))

	# 条件を満たすまで待つ(満たせば$true)
	function script:Wait-TestCondition {
		Param ([ScriptBlock]$Condition, [Int32]$TimeoutSec = 15)
		$limit = (Get-Date).AddSeconds($TimeoutSec)
		while ((Get-Date) -lt $limit) {
			if (& $Condition) { return $true }
			Start-Sleep -Milliseconds 100
		}
		return [Boolean](& $Condition)
	}
}

Describe 'unix/cui/start_tverrec.sh と unix/cui/stop_tverrec.sh のPIDファイル' -Skip:$IsWindows {
	BeforeAll {
		$script:hostName = ([String](& hostname)).Trim()

		# TVerRecと同じ並び(unix・log・src)の一時フォルダを作り、起動・停止のスクリプトをコピーする
		function script:New-TestLauncherRoot {
			$root = Join-Path $TestDrive ('launcher{0}' -f [Guid]::NewGuid().ToString('N'))
			foreach ($dir in 'unix/cui', 'log', 'src', 'bin') { New-Item -ItemType Directory -Path (Join-Path $root $dir) -Force | Out-Null }
			foreach ($file in 'cui/start_tverrec.sh', 'cui/stop_tverrec.sh', 'common.sh') {
				Copy-Item -LiteralPath (Join-Path $script:repoRoot ('unix/{0}' -f $file)) -Destination (Join-Path $root ('unix/{0}' -f $file))
			}
			# 周回(loop.ps1)の代わり。children.txt に名前のある bin のスクリプトを、TVerRecが yt-dlp を起動するのと同じ Start-Process で起動してから、
			# PowerShellのプロセスIDを書き出して、止められるまで待つ
			$loopScript = @(
				'$root = Split-Path $PSScriptRoot -Parent'
				'foreach ($name in @(Get-Content -LiteralPath (Join-Path $root ''children.txt'') -ErrorAction SilentlyContinue)) {'
				'	Start-Process -FilePath ''/bin/bash'' -ArgumentList (''"{0}"'' -f (Join-Path $root (''bin/{0}'' -f $name))), (''"{0}"'' -f $root)'
				'}'
				'Set-Content -LiteralPath (Join-Path $root ''pwsh.pid'') -Value $PID'
				'Start-Sleep -Seconds 300'
			)
			[System.IO.File]::WriteAllText((Join-Path $root 'src/loop.ps1'), (($loopScript -join "`n") + "`n"))
			# テスト用のシェルスクリプトを bin に作る。出力は、スクリプト自身がファイルに書く
			# (PowerShellに出力を受け取らせると、起動したシェルが終了したあとの出力で、テストを実行しているPowerShellが異常終了するため)
			$writeScript = {
				Param ([String]$Name, [String]$Body)
				[System.IO.File]::WriteAllText((Join-Path $root ('bin/{0}' -f $Name)), ("#!/bin/bash`nexec < /dev/null > `"`$1/{0}.out`" 2>&1`n" -f $Name) + $Body)
			}
			# start_tverrec.sh を実行する端末(シェル)の代わり
			& $writeScript 'terminal.sh' "cd / || exit 1`nbash `"`$1/unix/cui/start_tverrec.sh`"`nexit 0`n"
			# 起動したあとに閉じた端末の代わり。start_tverrec.sh を残して、すぐ終了する
			& $writeScript 'terminal_closed.sh' "cd / || exit 1`nbash `"`$1/unix/cui/start_tverrec.sh`" &`nexit 0`n"
			# ほかの子プロセスもある端末の代わり
			& $writeScript 'terminal_with_job.sh' "cd / || exit 1`nsleep 300 &`necho `$! > `"`$1/job.pid`"`nbash `"`$1/unix/cui/start_tverrec.sh`"`nexit 0`n"
			# TVerRecとは無関係なプロセスの代わり。子と孫を1つずつ持ち、止められるまで待つ
			& $writeScript 'bystander.sh' "bash -c 'sleep 300 & echo `"`$`$ `$!`" > `"`$0/bystander.pid`" ; wait' `"`$1`"`nexit 0`n"
			# ダウンロード(yt-dlp)の代わり。子(ffmpeg の代わり)を1つ起動して、止められるまで待つ
			& $writeScript 'downloader.sh' "sleep 300 &`necho `"`$`$ `$!`" > `"`$1/downloader.pid`"`nwait`nexit 0`n"
			# 動いている間、子を次々に起動するダウンロードの代わり(止めている途中で起動されたプロセスが残らないことの確認用)
			& $writeScript 'spawner.sh' "echo `$`$ > `"`$1/spawner.pid`"`nfor ((i = 0; i < 200; i++)) ; do`n`tsleep 300 &`n`techo `$! >> `"`$1/spawner.pid`"`n`tsleep 0.05`ndone`nwait`nexit 0`n"
			# 一時フォルダに展開したファイルを、終了するときに自分で片付ける、本物の yt-dlp の代わり
			& $writeScript 'yt-dlp' "touch `"`$1/extracted`"`ntrap 'rm -f `"`$1/extracted`" ; exit 143' TERM`nsleep 300 &`necho `"`$`$ `$!`" > `"`$1/yt-dlp.pid`"`nwait`nexit 0`n"
			# 終了の合図を無視する yt-dlp の代わり
			New-Item -ItemType Directory -Path (Join-Path $root 'bin/stuck') | Out-Null
			& $writeScript 'stuck/yt-dlp' "trap '' TERM`necho `$`$ > `"`$1/yt-dlp.pid`"`nwhile true ; do sleep 1 ; done`n"
			New-Item -ItemType Directory -Path (Join-Path $root 'stuck') | Out-Null
			return $root
		}

		# プロセスが動いているか(終了して回収を待っているだけのものは、動いていないものとする)
		function script:Test-TestProcessAlive {
			Param ([Int32]$Id)
			$state = (@(& ps -o stat= -p $Id 2>$null) -join '').Trim()
			return ($state -ne '' -and -not $state.StartsWith('Z'))
		}

		# プロセスが動いていて、一時停止もさせられていないか
		function script:Test-TestProcessRunning {
			Param ([Int32]$Id)
			$state = (@(& ps -o stat= -p $Id 2>$null) -join '').Trim()
			return ($state -ne '' -and $state -notmatch '^[ZT]')
		}

		# 一時フォルダの bin のスクリプトを起動する
		function script:Start-TestScript {
			Param ([String]$Root, [String]$Name)
			$process = Start-Process -FilePath '/bin/bash' -ArgumentList @(('"{0}"' -f (Join-Path $Root ('bin/{0}' -f $Name))), ('"{0}"' -f $Root)) -PassThru
			$script:testProcessIds.Add($process.Id)
			return $process
		}

		# start_tverrec.sh を起動し、周回の代わりのスクリプトをPowerShellが実行し始めるまで待つ
		function script:Start-TestLoop {
			Param ([String]$Root, [String]$Terminal = 'terminal.sh', [String[]]$Children = @())
			# 周回に起動させるスクリプト(ダウンロードの代わり)の名前を、周回の代わりのスクリプトに渡す
			if ($Children.Count -gt 0) { Set-Content -LiteralPath (Join-Path $Root 'children.txt') -Value $Children }
			$terminalProcess = Start-TestScript -Root $Root -Name $Terminal
			$idFile = Join-Path $Root 'pwsh.pid'
			$started = Wait-TestCondition -TimeoutSec 60 -Condition { (Test-Path -LiteralPath $idFile) -and ((Get-Content -LiteralPath $idFile -Raw) -match '^\d+\s*$') }
			if (-not $started) { throw ('start_tverrec.sh が、周回を起動しませんでした: {0}' -f (Get-Content -LiteralPath (Join-Path $Root ('{0}.out' -f $Terminal)) -Raw)) }
			$pwshId = [Int32](Get-Content -LiteralPath $idFile -Raw).Trim()
			# PowerShellを起動したのが、start_tverrec.sh
			$startId = [Int32](@(& ps -o ppid= -p $pwshId) -join '').Trim()
			$script:testProcessIds.Add($pwshId)
			$script:testProcessIds.Add($startId)
			return [PSCustomObject]@{ TerminalId = $terminalProcess.Id; StartId = $startId; PwshId = $pwshId }
		}

		# 周回が起動したプロセス(ダウンロードの代わり)が書き出したプロセスIDを読む
		function script:Read-TestChildId {
			Param ([String]$Root, [String]$Name)
			$idFile = Join-Path $Root ('{0}.pid' -f $Name)
			if (-not (Test-Path -LiteralPath $idFile)) { return @() }
			return @(([String](Get-Content -LiteralPath $idFile -Raw)) -split '\s+' | Where-Object { $_ -match '^\d+$' } | ForEach-Object { [Int32]$_ })
		}

		# 周回が起動したプロセスと、その子のプロセスIDを、指定した数が書き出されるまで待って返す
		function script:Get-TestChildId {
			Param ([String]$Root, [String]$Name, [Int32]$MinimumCount)
			$started = Wait-TestCondition -Condition { @(Read-TestChildId -Root $Root -Name $Name).Count -ge $MinimumCount }
			if (-not $started) { throw ('周回の代わりのスクリプトが、{0} を起動しませんでした' -f $Name) }
			$ids = @(Read-TestChildId -Root $Root -Name $Name)
			foreach ($id in $ids) { $script:testProcessIds.Add($id) }
			return $ids
		}

		# プロセスが、すべて止まったか
		function script:Test-TestProcessStopped {
			Param ([Int32[]]$Id)
			return (Wait-TestCondition -TimeoutSec 5 -Condition { @($Id | Where-Object { Test-TestProcessAlive -Id $_ }).Count -eq 0 })
		}

		# TVerRecとは無関係なプロセス(子と孫を1つずつ持つ)を起動する
		function script:Start-TestBystander {
			Param ([String]$Root)
			$bystanderProcess = Start-TestScript -Root $Root -Name 'bystander.sh'
			$idFile = Join-Path $Root 'bystander.pid'
			$started = Wait-TestCondition -Condition { (Test-Path -LiteralPath $idFile) -and ((Get-Content -LiteralPath $idFile -Raw) -match '^\d+ \d+\s*$') }
			if (-not $started) { throw '無関係なプロセスの代わりを、起動できませんでした' }
			$ids = (Get-Content -LiteralPath $idFile -Raw).Trim() -split ' '
			$script:testProcessIds.Add([Int32]$ids[0])
			$script:testProcessIds.Add([Int32]$ids[1])
			return [PSCustomObject]@{ Id = $bystanderProcess.Id; ChildId = [Int32]$ids[0]; GrandchildId = [Int32]$ids[1] }
		}

		# stop_tverrec.sh を、別の端末から実行する(表示された内容を返す)
		function script:Invoke-TestStop {
			Param ([String]$Root)
			return [String]((& /bin/bash (Join-Path $Root 'unix/cui/stop_tverrec.sh') 2>&1) -join "`n")
		}

		# 周回(start_tverrec.sh と、それが起動したPowerShell)が、どちらも止まったか
		function script:Test-TestLoopStopped {
			Param ($Loop)
			return (Wait-TestCondition -TimeoutSec 5 -Condition { -not (Test-TestProcessAlive -Id $Loop.PwshId) -and -not (Test-TestProcessAlive -Id $Loop.StartId) })
		}
	}

	BeforeEach {
		$script:testProcessIds = [System.Collections.Generic.List[Int32]]::new()
		$script:root = New-TestLauncherRoot
		$script:pidFile = Join-Path $script:root ('log/pid-{0}.txt' -f $script:hostName)
		$script:oldPidFile = Join-Path $script:root ('unix/pid-{0}.txt' -f $script:hostName)
	}

	AfterEach {
		# このテストが起動したプロセスが残っていれば、止める
		# (周回の代わりが起動したプロセスは、書き出されたプロセスIDからも探す。起動する側を止めたあとに増えた分のために、2回読む)
		foreach ($pass in 1, 2) {
			foreach ($name in 'downloader', 'spawner', 'yt-dlp') {
				foreach ($id in @(Read-TestChildId -Root $script:root -Name $name)) { $script:testProcessIds.Add($id) }
			}
			foreach ($id in $script:testProcessIds) {
				if (Test-TestProcessAlive -Id $id) { Stop-Process -Id $id -Force -ErrorAction SilentlyContinue }
			}
		}
	}

	It 'start_tverrec.sh は、PIDファイルを log フォルダに作り、自分のプロセスIDを書く(unix フォルダには作らない)' {
		$loop = Start-TestLoop -Root $script:root
		Test-Path -LiteralPath $script:pidFile | Should -BeTrue
		(Get-Content -LiteralPath $script:pidFile -Raw).Trim() | Should -Be ([String]$loop.StartId)
		Test-Path -LiteralPath $script:oldPidFile | Should -BeFalse
	}

	It 'stop_tverrec.sh は、log フォルダのPIDファイルを読んで停止し、PIDファイルを削除する' {
		$loop = Start-TestLoop -Root $script:root
		Test-Path -LiteralPath $script:pidFile | Should -BeTrue
		$output = Invoke-TestStop -Root $script:root
		Test-TestLoopStopped -Loop $loop | Should -BeTrue
		Test-Path -LiteralPath $script:pidFile | Should -BeFalse
		$output | Should -Match 'kill process'
	}

	It 'start_tverrec.sh は、旧バージョンが unix フォルダに作ったPIDファイルを削除する' {
		Set-Content -LiteralPath $script:oldPidFile -Value '1'
		$null = Start-TestLoop -Root $script:root
		Test-Path -LiteralPath $script:pidFile | Should -BeTrue
		Test-Path -LiteralPath $script:oldPidFile | Should -BeFalse
	}

	It 'stop_tverrec.sh は、旧バージョンで起動したもの(PIDファイルが unix フォルダにある)も停止し、そのPIDファイルを削除する' {
		$loop = Start-TestLoop -Root $script:root
		# 旧バージョンで起動した状態にする(PIDファイルは unix フォルダにあり、start_tverrec.sh を起動したシェルのプロセスIDが書かれている)
		Remove-Item -LiteralPath $script:pidFile
		Set-Content -LiteralPath $script:oldPidFile -Value $loop.TerminalId
		$null = Invoke-TestStop -Root $script:root
		Test-TestLoopStopped -Loop $loop | Should -BeTrue
		Test-Path -LiteralPath $script:oldPidFile | Should -BeFalse
		Test-Path -LiteralPath $script:pidFile | Should -BeFalse
	}

	It 'stop_tverrec.sh は、旧バージョンで起動したシェルに、ほかの子プロセスがあっても、周回だけを停止する' {
		$loop = Start-TestLoop -Root $script:root -Terminal 'terminal_with_job.sh'
		$jobId = [Int32](Get-Content -LiteralPath (Join-Path $script:root 'job.pid') -Raw).Trim()
		$script:testProcessIds.Add($jobId)
		# 旧バージョンで起動した状態にする
		Remove-Item -LiteralPath $script:pidFile
		Set-Content -LiteralPath $script:oldPidFile -Value $loop.TerminalId
		$null = Invoke-TestStop -Root $script:root
		Test-TestLoopStopped -Loop $loop | Should -BeTrue
		Test-TestProcessRunning -Id $jobId | Should -BeTrue -Because '同じシェルから起動した、ほかのプロセスは、止めも一時停止もさせない'
	}

	It 'stop_tverrec.sh は、log フォルダのPIDファイルの番号が、start_tverrec.sh を起動したシェルのものでも停止する' {
		$loop = Start-TestLoop -Root $script:root
		# PIDファイルの場所だけを log フォルダに変えた版で起動した状態にする(番号は、start_tverrec.sh を起動したシェルのプロセスID)
		Set-Content -LiteralPath $script:pidFile -Value $loop.TerminalId
		$null = Invoke-TestStop -Root $script:root
		Test-TestLoopStopped -Loop $loop | Should -BeTrue
		Test-Path -LiteralPath $script:pidFile | Should -BeFalse
	}

	It 'stop_tverrec.sh は、起動した端末(シェル)が終了していても停止する' {
		$loop = Start-TestLoop -Root $script:root -Terminal 'terminal_closed.sh'
		(Wait-TestCondition -Condition { -not (Test-TestProcessAlive -Id $loop.TerminalId) }) | Should -BeTrue -Because '端末(シェル)が終了した状態で確かめる'
		$null = Invoke-TestStop -Root $script:root
		Test-TestLoopStopped -Loop $loop | Should -BeTrue
		Test-Path -LiteralPath $script:pidFile | Should -BeFalse
	}

	It 'stop_tverrec.sh は、周回が起動したプロセス(yt-dlp など)と、そのプロセスが起動したプロセス(ffmpeg など)も停止する' {
		$loop = Start-TestLoop -Root $script:root -Children 'downloader.sh'
		$childIds = @(Get-TestChildId -Root $script:root -Name 'downloader' -MinimumCount 2)
		$output = Invoke-TestStop -Root $script:root
		Test-TestLoopStopped -Loop $loop | Should -BeTrue
		Test-TestProcessStopped -Id $childIds | Should -BeTrue -Because '周回が起動したプロセスと、その子も止める'
		foreach ($id in $childIds) { $output | Should -Match ('kill process:.* {0}\b' -f $id) -Because '止めたプロセスのIDを表示する' }
	}

	It 'stop_tverrec.sh は、yt-dlp には、一時フォルダのファイルを片付けさせてから終わらせる' {
		$loop = Start-TestLoop -Root $script:root -Children 'yt-dlp'
		$childIds = @(Get-TestChildId -Root $script:root -Name 'yt-dlp' -MinimumCount 2)
		Join-Path $script:root 'extracted' | Should -Exist
		$null = Invoke-TestStop -Root $script:root
		Test-TestLoopStopped -Loop $loop | Should -BeTrue
		Test-TestProcessStopped -Id $childIds | Should -BeTrue
		Join-Path $script:root 'extracted' | Should -Not -Exist
	}

	It 'stop_tverrec.sh は、yt-dlp が終わらなければ、強制終了する' {
		$loop = Start-TestLoop -Root $script:root -Children 'stuck/yt-dlp'
		$childIds = @(Get-TestChildId -Root $script:root -Name 'yt-dlp' -MinimumCount 1)
		$null = Invoke-TestStop -Root $script:root
		Test-TestLoopStopped -Loop $loop | Should -BeTrue
		Test-TestProcessStopped -Id $childIds | Should -BeTrue
	}

	It 'stop_tverrec.sh は、周回が起動したプロセスも停止するときに、同じシェルから起動した、ほかのプロセスは止めない' {
		$loop = Start-TestLoop -Root $script:root -Terminal 'terminal_with_job.sh' -Children 'downloader.sh'
		$jobId = [Int32](Get-Content -LiteralPath (Join-Path $script:root 'job.pid') -Raw).Trim()
		$script:testProcessIds.Add($jobId)
		$childIds = @(Get-TestChildId -Root $script:root -Name 'downloader' -MinimumCount 2)
		# 旧バージョンで起動した状態にする(起動したシェルの子が、すべて候補になる)
		Remove-Item -LiteralPath $script:pidFile
		Set-Content -LiteralPath $script:oldPidFile -Value $loop.TerminalId
		$null = Invoke-TestStop -Root $script:root
		Test-TestLoopStopped -Loop $loop | Should -BeTrue
		Test-TestProcessStopped -Id $childIds | Should -BeTrue
		Test-TestProcessRunning -Id $jobId | Should -BeTrue -Because '同じシェルから起動した、ほかのプロセスは、止めも一時停止もさせない'
	}

	It 'stop_tverrec.sh は、止めている途中で新しいプロセスが起動されても、残さずに停止する' {
		$loop = Start-TestLoop -Root $script:root -Children 'spawner.sh'
		# 子を次々に起動するプロセスが、動き出すまで待つ(1つ目の番号が、そのプロセス自身)
		$null = Get-TestChildId -Root $script:root -Name 'spawner' -MinimumCount 4
		$null = Invoke-TestStop -Root $script:root
		Test-TestLoopStopped -Loop $loop | Should -BeTrue
		# 止めたあとに読み直す(止めている途中で起動されたプロセスがあれば、ここに含まれる)
		$childIds = @(Get-TestChildId -Root $script:root -Name 'spawner' -MinimumCount 4)
		Test-TestProcessStopped -Id $childIds | Should -BeTrue -Because '止めている途中で起動されたプロセスも残さない'
	}

	It 'stop_tverrec.sh は、PIDファイルが残っていて、番号が別のプロセスに使い回されていても、そのプロセスを止めない' {
		$bystander = Start-TestBystander -Root $script:root
		Set-Content -LiteralPath $script:pidFile -Value $bystander.Id
		$output = Invoke-TestStop -Root $script:root
		Start-Sleep -Milliseconds 300
		Test-TestProcessRunning -Id $bystander.ChildId | Should -BeTrue -Because '無関係なプロセスは、止めも一時停止もさせない'
		Test-TestProcessRunning -Id $bystander.GrandchildId | Should -BeTrue -Because '無関係なプロセスは、止めも一時停止もさせない'
		Test-Path -LiteralPath $script:pidFile | Should -BeFalse
		$output | Should -Match 'not running'
	}

	It 'stop_tverrec.sh は、旧バージョンのPIDファイル(unix フォルダ)が残っていて、番号が別のプロセスに使い回されていても、そのプロセスを止めない' {
		$bystander = Start-TestBystander -Root $script:root
		Set-Content -LiteralPath $script:oldPidFile -Value $bystander.Id
		$output = Invoke-TestStop -Root $script:root
		Start-Sleep -Milliseconds 300
		Test-TestProcessRunning -Id $bystander.ChildId | Should -BeTrue -Because '無関係なプロセスは、止めも一時停止もさせない'
		Test-TestProcessRunning -Id $bystander.GrandchildId | Should -BeTrue -Because '無関係なプロセスは、止めも一時停止もさせない'
		Test-Path -LiteralPath $script:oldPidFile | Should -BeFalse
		$output | Should -Match 'not running'
	}

	It 'start_tverrec.sh は、すでに動いていれば、二重に起動せず、PIDファイルも書き換えない(先に起動したほうを、そのまま停止できる)' {
		$loop = Start-TestLoop -Root $script:root
		Remove-Item -LiteralPath (Join-Path $script:root 'pwsh.pid')
		$output = [String]((& /bin/bash (Join-Path $script:root 'unix/cui/start_tverrec.sh') 2>&1) -join "`n")
		$LASTEXITCODE | Should -Be 1
		$output | Should -Match ('already running\. \(PID: {0}\)' -f $loop.StartId)
		Test-Path -LiteralPath (Join-Path $script:root 'pwsh.pid') | Should -BeFalse -Because '周回を、もう1つ起動しない'
		(Get-Content -LiteralPath $script:pidFile -Raw).Trim() | Should -Be ([String]$loop.StartId)
		Test-TestProcessRunning -Id $loop.PwshId | Should -BeTrue -Because '先に起動したほうは、動いたままにする'
		$null = Invoke-TestStop -Root $script:root
		Test-TestLoopStopped -Loop $loop | Should -BeTrue
	}

	It 'start_tverrec.sh は、旧バージョンで起動したもの(PIDファイルが unix フォルダにある)が動いていても、二重に起動しない' {
		$loop = Start-TestLoop -Root $script:root
		Remove-Item -LiteralPath $script:pidFile
		Set-Content -LiteralPath $script:oldPidFile -Value $loop.TerminalId
		$output = [String]((& /bin/bash (Join-Path $script:root 'unix/cui/start_tverrec.sh') 2>&1) -join "`n")
		$LASTEXITCODE | Should -Be 1
		$output | Should -Match 'already running'
		Test-Path -LiteralPath $script:oldPidFile | Should -BeTrue -Because '停止に使うPIDファイルを、残しておく'
	}

	It 'start_tverrec.sh は、PIDファイルが残っていて、番号が別のプロセスに使い回されていても、起動する' {
		$bystander = Start-TestBystander -Root $script:root
		Set-Content -LiteralPath $script:pidFile -Value $bystander.Id
		$loop = Start-TestLoop -Root $script:root
		(Get-Content -LiteralPath $script:pidFile -Raw).Trim() | Should -Be ([String]$loop.StartId)
	}

	It 'start_tverrec.sh は、停止したあとに、もう一度起動できる' {
		$first = Start-TestLoop -Root $script:root
		$null = Invoke-TestStop -Root $script:root
		Test-TestLoopStopped -Loop $first | Should -BeTrue
		Remove-Item -LiteralPath (Join-Path $script:root 'pwsh.pid')
		$second = Start-TestLoop -Root $script:root
		Test-TestProcessRunning -Id $second.PwshId | Should -BeTrue
	}

	It 'stop_tverrec.sh は、PIDファイルがなければ、「not running」と表示する' {
		Invoke-TestStop -Root $script:root | Should -Match 'not running'
	}
}

Describe 'src/find_loop_process.ps1 (win/cui/stop_tverrec.cmd が止める対象)' {
	BeforeAll {
		$script:findScript = Join-Path $script:repoRoot 'src/find_loop_process.ps1'
		$script:loopCommandLine = 'pwsh  -NoProfile -ExecutionPolicy Unrestricted "..\src\loop.ps1"'
		# このTVerRecの start_tverrec.cmd と、それをダブルクリックで実行したときの cmd のコマンドライン
		$script:startScript = 'D:\TVerRec\win\cui\start_tverrec.cmd'
		$script:startCommandLine = 'C:\WINDOWS\system32\cmd.exe /c ""D:\TVerRec\win\cui\start_tverrec.cmd" "'

		# Windowsのプロセスの一覧(Win32_Process)の1件の代わり。CreatedAtMin は、作られた時刻(分)
		function script:New-TestProcess {
			Param ([Int32]$Id, [Int32]$ParentId, [String]$Name, [String]$CommandLine = '', [Int32]$CreatedAtMin = 0)
			return [PSCustomObject]@{
				ProcessId       = [UInt32]$Id
				ParentProcessId = [UInt32]$ParentId
				Name            = $Name
				CommandLine     = $CommandLine
				CreationDate    = [DateTime]::new(2026, 1, 1).AddMinutes($CreatedAtMin)
			}
		}

		# PIDファイルの中身と、プロセスの一覧を渡して、止める対象のプロセスIDを求める
		function script:Invoke-TestFindLoop {
			Param ([String]$PidFileContent, [Object[]]$ProcessList)
			$pidFile = Join-Path $TestDrive ('pid-{0}.txt' -f [Guid]::NewGuid().ToString('N'))
			[System.IO.File]::WriteAllText($pidFile, $PidFileContent)
			return @(& $script:findScript -PidFile $pidFile -StartScript $script:startScript -ProcessList $ProcessList)
		}
	}

	It 'PIDファイルの番号の cmd が、周回(loop.ps1)のPowerShellを実行していれば、その cmd を返す' {
		# cmd の画面から start_tverrec.cmd と入力して起動したときは、cmd のコマンドラインに start_tverrec.cmd が入らない
		$processList = @(
			(New-TestProcess -Id 100 -ParentId 4 -Name 'explorer.exe' -CommandLine 'C:\WINDOWS\Explorer.EXE'),
			(New-TestProcess -Id 1000 -ParentId 100 -Name 'cmd.exe' -CommandLine '"C:\WINDOWS\system32\cmd.exe"' -CreatedAtMin 10),
			(New-TestProcess -Id 1004 -ParentId 1000 -Name 'conhost.exe' -CommandLine '\??\C:\WINDOWS\system32\conhost.exe 0x4' -CreatedAtMin 10),
			(New-TestProcess -Id 1008 -ParentId 1000 -Name 'pwsh.exe' -CommandLine $script:loopCommandLine -CreatedAtMin 11)
		)
		Invoke-TestFindLoop -PidFileContent "1000 `r`n" -ProcessList $processList | Should -Be @(1000)
	}

	It 'PIDファイルの番号が、別のプロセスに使い回されていれば、何も返さない' {
		$processList = @(
			(New-TestProcess -Id 100 -ParentId 4 -Name 'explorer.exe' -CommandLine 'C:\WINDOWS\Explorer.EXE'),
			(New-TestProcess -Id 1000 -ParentId 100 -Name 'cmd.exe' -CommandLine '"C:\WINDOWS\system32\cmd.exe"' -CreatedAtMin 30),
			(New-TestProcess -Id 1012 -ParentId 1000 -Name 'pwsh.exe' -CommandLine '"C:\Program Files\PowerShell\7\pwsh.exe" -NoProfile -File D:\work\backup.ps1' -CreatedAtMin 31)
		)
		Invoke-TestFindLoop -PidFileContent "1000 `r`n" -ProcessList $processList | Should -BeNullOrEmpty
	}

	It 'PIDファイルの番号のプロセスがなければ、何も返さない' {
		$processList = @(
			(New-TestProcess -Id 100 -ParentId 4 -Name 'explorer.exe' -CommandLine 'C:\WINDOWS\Explorer.EXE')
		)
		Invoke-TestFindLoop -PidFileContent "1000 `r`n" -ProcessList $processList | Should -BeNullOrEmpty
	}

	It 'PIDファイルの番号が、複数の画面をまとめるプロセス(Windows Terminalなど)のものでも、周回を実行している cmd だけを返す' {
		$processList = @(
			(New-TestProcess -Id 100 -ParentId 4 -Name 'explorer.exe' -CommandLine 'C:\WINDOWS\Explorer.EXE'),
			(New-TestProcess -Id 2000 -ParentId 100 -Name 'WindowsTerminal.exe' -CommandLine '"C:\Program Files\WindowsApps\Microsoft.WindowsTerminal\WindowsTerminal.exe"' -CreatedAtMin 5),
			(New-TestProcess -Id 2004 -ParentId 2000 -Name 'OpenConsole.exe' -CreatedAtMin 5),
			(New-TestProcess -Id 2008 -ParentId 2000 -Name 'pwsh.exe' -CommandLine '"C:\Program Files\PowerShell\7\pwsh.exe"' -CreatedAtMin 6),
			(New-TestProcess -Id 2012 -ParentId 2000 -Name 'cmd.exe' -CommandLine '"C:\WINDOWS\system32\cmd.exe"' -CreatedAtMin 10),
			(New-TestProcess -Id 2016 -ParentId 2012 -Name 'pwsh.exe' -CommandLine $script:loopCommandLine -CreatedAtMin 11)
		)
		Invoke-TestFindLoop -PidFileContent "2000 `r`n" -ProcessList $processList | Should -Be @(2012)
	}

	It '周回のPowerShellを起動したのが cmd でなければ、そのPowerShellだけを返す' {
		$processList = @(
			(New-TestProcess -Id 100 -ParentId 4 -Name 'explorer.exe' -CommandLine 'C:\WINDOWS\Explorer.EXE'),
			(New-TestProcess -Id 2000 -ParentId 100 -Name 'WindowsTerminal.exe' -CreatedAtMin 5),
			(New-TestProcess -Id 2016 -ParentId 2000 -Name 'pwsh.exe' -CommandLine $script:loopCommandLine -CreatedAtMin 11)
		)
		Invoke-TestFindLoop -PidFileContent "2000 `r`n" -ProcessList $processList | Should -Be @(2016)
	}

	It '周回のPowerShellが、別のPowerShellを経由して起動されていても(scoopでインストールしたPowerShellなど)、cmd を1つだけ返す' {
		$processList = @(
			(New-TestProcess -Id 100 -ParentId 4 -Name 'explorer.exe' -CommandLine 'C:\WINDOWS\Explorer.EXE'),
			(New-TestProcess -Id 1000 -ParentId 100 -Name 'cmd.exe' -CommandLine '"C:\WINDOWS\system32\cmd.exe"' -CreatedAtMin 10),
			(New-TestProcess -Id 1008 -ParentId 1000 -Name 'pwsh.exe' -CommandLine $script:loopCommandLine -CreatedAtMin 11),
			(New-TestProcess -Id 1012 -ParentId 1008 -Name 'pwsh.exe' -CommandLine '"C:\Users\user\scoop\apps\pwsh\current\pwsh.exe" -NoProfile -ExecutionPolicy Unrestricted "..\src\loop.ps1"' -CreatedAtMin 11)
		)
		Invoke-TestFindLoop -PidFileContent "1000 `r`n" -ProcessList $processList | Should -Be @(1000)
	}

	It '親が終了して、同じ番号が別のプロセスに使い回されているときは、そのプロセスを親として扱わない' {
		# 番号 1000 の cmd(start_tverrec.cmd)は終了し、同じ番号を、あとから起動した別の cmd が使っている。
		# 終了した cmd が起動したPowerShell(周回)は残っていて、Windowsでは、親の番号が 1000 のまま変わらない
		$processList = @(
			(New-TestProcess -Id 100 -ParentId 4 -Name 'explorer.exe' -CommandLine 'C:\WINDOWS\Explorer.EXE'),
			(New-TestProcess -Id 1000 -ParentId 100 -Name 'cmd.exe' -CommandLine '"C:\WINDOWS\system32\cmd.exe"' -CreatedAtMin 60),
			(New-TestProcess -Id 1008 -ParentId 1000 -Name 'pwsh.exe' -CommandLine $script:loopCommandLine -CreatedAtMin 11)
		)
		Invoke-TestFindLoop -PidFileContent "1000 `r`n" -ProcessList $processList | Should -BeNullOrEmpty
	}

	It 'PowerShell以外のプロセスのコマンドラインに loop.ps1 があっても、対象にしない' {
		$processList = @(
			(New-TestProcess -Id 100 -ParentId 4 -Name 'explorer.exe' -CommandLine 'C:\WINDOWS\Explorer.EXE'),
			(New-TestProcess -Id 1000 -ParentId 100 -Name 'cmd.exe' -CommandLine '"C:\WINDOWS\system32\cmd.exe"' -CreatedAtMin 30),
			(New-TestProcess -Id 1016 -ParentId 1000 -Name 'notepad.exe' -CommandLine '"C:\WINDOWS\system32\notepad.exe" D:\TVerRec\src\loop.ps1' -CreatedAtMin 31)
		)
		Invoke-TestFindLoop -PidFileContent "1000 `r`n" -ProcessList $processList | Should -BeNullOrEmpty
	}

	It 'PIDファイルの番号が、周回とつながりのないプロセス(既定の端末にしたWindows Terminalなど)のものでも、この start_tverrec.cmd を実行している cmd を返す' {
		# Windows Terminalを既定の端末にしていると、タイトルが「TVerRec」のウィンドウはWindows Terminalのものになり、
		# start_tverrec.cmd を実行している cmd は、Windows Terminalの子にならない
		$processList = @(
			(New-TestProcess -Id 100 -ParentId 4 -Name 'explorer.exe' -CommandLine 'C:\WINDOWS\Explorer.EXE'),
			(New-TestProcess -Id 800 -ParentId 4 -Name 'svchost.exe' -CommandLine 'C:\WINDOWS\system32\svchost.exe -k DcomLaunch -p'),
			(New-TestProcess -Id 2000 -ParentId 800 -Name 'WindowsTerminal.exe' -CommandLine '"C:\Program Files\WindowsApps\Microsoft.WindowsTerminal\WindowsTerminal.exe" -Embedding' -CreatedAtMin 5),
			(New-TestProcess -Id 2008 -ParentId 2000 -Name 'pwsh.exe' -CommandLine '"C:\Program Files\PowerShell\7\pwsh.exe"' -CreatedAtMin 6),
			(New-TestProcess -Id 3000 -ParentId 100 -Name 'cmd.exe' -CommandLine $script:startCommandLine -CreatedAtMin 10),
			(New-TestProcess -Id 3004 -ParentId 3000 -Name 'pwsh.exe' -CommandLine $script:loopCommandLine -CreatedAtMin 11)
		)
		Invoke-TestFindLoop -PidFileContent "2000 `r`n" -ProcessList $processList | Should -Be @(3000)
	}

	It 'PIDファイルの番号が、ほかのフォルダのTVerRecのものでも、この start_tverrec.cmd を実行している cmd だけを返す' {
		# ウィンドウのタイトルは、どのフォルダのTVerRecも「TVerRec」なので、PIDファイルに、ほかのフォルダのTVerRecの番号が書かれることがある
		$processList = @(
			(New-TestProcess -Id 100 -ParentId 4 -Name 'explorer.exe' -CommandLine 'C:\WINDOWS\Explorer.EXE'),
			(New-TestProcess -Id 1000 -ParentId 100 -Name 'cmd.exe' -CommandLine 'C:\WINDOWS\system32\cmd.exe /c ""E:\Backup\TVerRec\win\cui\start_tverrec.cmd" "' -CreatedAtMin 5),
			(New-TestProcess -Id 1008 -ParentId 1000 -Name 'pwsh.exe' -CommandLine $script:loopCommandLine -CreatedAtMin 6),
			(New-TestProcess -Id 3000 -ParentId 100 -Name 'cmd.exe' -CommandLine $script:startCommandLine -CreatedAtMin 10),
			(New-TestProcess -Id 3004 -ParentId 3000 -Name 'pwsh.exe' -CommandLine $script:loopCommandLine -CreatedAtMin 11)
		)
		Invoke-TestFindLoop -PidFileContent "1000 `r`n" -ProcessList $processList | Should -Be @(3000)
	}

	It 'start_tverrec.cmd のパスは、大文字と小文字を区別しないで比べる' {
		$processList = @(
			(New-TestProcess -Id 100 -ParentId 4 -Name 'explorer.exe' -CommandLine 'C:\WINDOWS\Explorer.EXE'),
			(New-TestProcess -Id 3000 -ParentId 100 -Name 'cmd.exe' -CommandLine 'C:\WINDOWS\system32\cmd.exe /c ""d:\tverrec\WIN\START_TVERREC.CMD" "' -CreatedAtMin 10),
			(New-TestProcess -Id 3004 -ParentId 3000 -Name 'pwsh.exe' -CommandLine $script:loopCommandLine -CreatedAtMin 11)
		)
		Invoke-TestFindLoop -PidFileContent "2000 `r`n" -ProcessList $processList | Should -Be @(3000)
	}

	It 'ほかのフォルダのTVerRecの start_tverrec.cmd が実行している周回は、対象にしない' {
		$processList = @(
			(New-TestProcess -Id 100 -ParentId 4 -Name 'explorer.exe' -CommandLine 'C:\WINDOWS\Explorer.EXE'),
			(New-TestProcess -Id 2000 -ParentId 100 -Name 'notepad.exe' -CommandLine '"C:\WINDOWS\system32\notepad.exe"' -CreatedAtMin 5),
			(New-TestProcess -Id 3000 -ParentId 100 -Name 'cmd.exe' -CommandLine 'C:\WINDOWS\system32\cmd.exe /c ""E:\Backup\TVerRec\win\cui\start_tverrec.cmd" "' -CreatedAtMin 10),
			(New-TestProcess -Id 3004 -ParentId 3000 -Name 'pwsh.exe' -CommandLine $script:loopCommandLine -CreatedAtMin 11)
		)
		Invoke-TestFindLoop -PidFileContent "2000 `r`n" -ProcessList $processList | Should -BeNullOrEmpty
	}

	It 'PIDファイルの中身が番号でなくても、この start_tverrec.cmd を実行している cmd を返す' {
		$processList = @(
			(New-TestProcess -Id 100 -ParentId 4 -Name 'explorer.exe' -CommandLine 'C:\WINDOWS\Explorer.EXE'),
			(New-TestProcess -Id 1000 -ParentId 100 -Name 'cmd.exe' -CommandLine $script:startCommandLine -CreatedAtMin 10),
			(New-TestProcess -Id 1008 -ParentId 1000 -Name 'pwsh.exe' -CommandLine $script:loopCommandLine -CreatedAtMin 11)
		)
		# start_tverrec.cmd が、タイトルが「TVerRec」のウィンドウを見つけられなかったときは、番号でない内容が書かれる
		Invoke-TestFindLoop -PidFileContent "ECHO is off.`r`n" -ProcessList $processList | Should -Be @(1000)
	}

	It 'cuiフォルダに移す前の場所の start_tverrec.cmd を実行している cmd も、PIDファイルの中身が番号でなくても返す' {
		$processList = @(
			(New-TestProcess -Id 1000 -ParentId 100 -Name 'cmd.exe' -CommandLine 'C:\WINDOWS\system32\cmd.exe /c ""D:\TVerRec\win\start_tverrec.cmd" "'),
			(New-TestProcess -Id 1008 -ParentId 1000 -Name 'pwsh.exe' -CommandLine $script:loopCommandLine -CreatedAtMin 1)
		)
		Invoke-TestFindLoop -PidFileContent "ECHO is off.`r`n" -ProcessList $processList | Should -Be @(1000)
	}

	It 'PIDファイルの中身が番号でなく、この start_tverrec.cmd を実行している cmd もなければ、何も返さない' {
		# cmd の画面から start_tverrec.cmd と入力して起動したときは、cmd のコマンドラインに start_tverrec.cmd が入らない
		$processList = @(
			(New-TestProcess -Id 100 -ParentId 4 -Name 'explorer.exe' -CommandLine 'C:\WINDOWS\Explorer.EXE'),
			(New-TestProcess -Id 1000 -ParentId 100 -Name 'cmd.exe' -CommandLine '"C:\WINDOWS\system32\cmd.exe"' -CreatedAtMin 10),
			(New-TestProcess -Id 1008 -ParentId 1000 -Name 'pwsh.exe' -CommandLine $script:loopCommandLine -CreatedAtMin 11)
		)
		Invoke-TestFindLoop -PidFileContent "ECHO is off.`r`n" -ProcessList $processList | Should -BeNullOrEmpty
		Invoke-TestFindLoop -PidFileContent '' -ProcessList $processList | Should -BeNullOrEmpty
	}
}

Describe 'src/find_loop_process.ps1 -ExcludeOtherFolder (win/cui/start_tverrec.cmd の、二重に起動しないための確認)' {
	BeforeAll {
		# 同じWindows Terminal(番号 2000)の中で、cmd(番号 1000)が周回を実行している状態を作る
		function script:Invoke-TestFindRunning {
			Param ([String]$CmdCommandLine, [Switch]$ExcludeOtherFolder)
			$loopLine = 'pwsh  -NoProfile -ExecutionPolicy Unrestricted "..\src\loop.ps1"'
			$processList = @(
				[PSCustomObject]@{ ProcessId = 2000; ParentProcessId = 4; Name = 'WindowsTerminal.exe'; CommandLine = ''; CreationDate = [DateTime]::new(2026, 1, 1, 0, 0, 0) }
				[PSCustomObject]@{ ProcessId = 1000; ParentProcessId = 2000; Name = 'cmd.exe'; CommandLine = $CmdCommandLine; CreationDate = [DateTime]::new(2026, 1, 1, 0, 1, 0) }
				[PSCustomObject]@{ ProcessId = 1008; ParentProcessId = 1000; Name = 'pwsh.exe'; CommandLine = $loopLine; CreationDate = [DateTime]::new(2026, 1, 1, 0, 2, 0) }
			)
			$pidFile = Join-Path $TestDrive ('pid-{0}.txt' -f [Guid]::NewGuid().ToString('N'))
			[System.IO.File]::WriteAllText($pidFile, "2000 `r`n")
			return @(& (Join-Path $script:repoRoot 'src/find_loop_process.ps1') -PidFile $pidFile -StartScript 'D:\TVerRec\win\cui\start_tverrec.cmd' -ExcludeOtherFolder:$ExcludeOtherFolder -ProcessList $processList)
		}
	}

	It 'このフォルダの start_tverrec.cmd が動いていれば、その cmd を返す' {
		Invoke-TestFindRunning -ExcludeOtherFolder -CmdCommandLine 'C:\WINDOWS\system32\cmd.exe /c ""D:\TVerRec\win\cui\start_tverrec.cmd" "' | Should -Be @(1000)
	}

	It 'cuiフォルダに移す前の場所の start_tverrec.cmd で起動したまま更新されていても、その cmd を返す' {
		Invoke-TestFindRunning -ExcludeOtherFolder -CmdCommandLine 'C:\WINDOWS\system32\cmd.exe /c ""D:\TVerRec\win\start_tverrec.cmd" "' | Should -Be @(1000)
		Invoke-TestFindRunning -ExcludeOtherFolder -CmdCommandLine 'C:\WINDOWS\system32\cmd.exe /c ""E:\TVerRec\win\start_tverrec.cmd" "' | Should -BeNullOrEmpty -Because 'ほかのフォルダのもの'
	}

	It 'PIDファイルの番号の子孫でも、ほかのフォルダの start_tverrec.cmd が起動したものは、返さない: <line>' -ForEach @(
		@{ line = 'C:\WINDOWS\system32\cmd.exe /c ""E:\Backup 1\TVerRec\win\cui\start_tverrec.cmd" "' }
		@{ line = 'cmd /c E:\Backup\TVerRec\win\cui\start_tverrec.cmd' }
		@{ line = 'cmd /c ""\\nas\TVerRec\win\cui\start_tverrec.cmd" "' }
	) {
		Invoke-TestFindRunning -ExcludeOtherFolder -CmdCommandLine $line | Should -BeNullOrEmpty
		Invoke-TestFindRunning -CmdCommandLine $line | Should -Be @(1000) -Because '指定しなければ、これまでどおり返す'
	}

	It 'どのフォルダのものか分からなければ、PIDファイルの番号の子孫を返す: <line>' -ForEach @(
		@{ line = '"C:\WINDOWS\system32\cmd.exe"' }
		@{ line = 'C:\WINDOWS\system32\cmd.exe /c win\start_tverrec.cmd' }
		@{ line = '"C:\WINDOWS\system32\cmd.exe" /c start_tverrec.cmd' }
	) {
		Invoke-TestFindRunning -ExcludeOtherFolder -CmdCommandLine $line | Should -Be @(1000)
	}
}

Describe 'win/cui/stop_tverrec.cmd で、実際に停止する' -Skip:(-not $IsWindows) {
	BeforeAll {
		$script:winHostName = ([String](& hostname)).Trim()

		# TVerRecと同じ並び(win・log・src)の一時フォルダを作り、停止のスクリプトをコピーする
		function script:New-TestWinRoot {
			$root = Join-Path $TestDrive ('winlauncher{0}' -f [Guid]::NewGuid().ToString('N'))
			foreach ($dir in 'win/cui', 'log', 'src') { New-Item -ItemType Directory -Path (Join-Path $root $dir) -Force | Out-Null }
			# フォルダのパスを、stop_tverrec.cmd と同じ求め方(cd /d %~dp0.. のあとのカレントディレクトリ)でそろえる
			# (一時フォルダのパスが短い名前(RUNNER~1 など)を含むと、cmd が書き方を変えることがあり、
			# stop_tverrec.cmd が start_tverrec.cmd のパスを比べられないため)
			[System.IO.File]::WriteAllText((Join-Path $root 'win/print_cd.cmd'), "@echo off`r`ncd /d %~dp0`r`ncd`r`n")
			Push-Location -LiteralPath (Join-Path $root 'win')
			try { $cmdWin = ([String](& $env:ComSpec /d /c '.\print_cd.cmd')).Trim() } finally { Pop-Location }
			if (($cmdWin -eq '') -or -not (Test-Path -LiteralPath (Join-Path $cmdWin 'print_cd.cmd'))) { throw ('一時フォルダのパスを確認できませんでした: {0}' -f $cmdWin) }
			$root = Split-Path $cmdWin -Parent
			Copy-Item -LiteralPath (Join-Path $script:repoRoot 'win/cui/stop_tverrec.cmd') -Destination (Join-Path $root 'win/cui')
			Copy-Item -LiteralPath (Join-Path $script:repoRoot 'src/find_loop_process.ps1') -Destination (Join-Path $root 'src')
			foreach ($name in 'loop', 'other') {
				# 周回(loop.ps1)と、TVerRecとは無関係なスクリプトの代わり。PowerShellのプロセスIDを書き出して、止められるまで待つ
				[System.IO.File]::WriteAllText((Join-Path $root ('src/{0}.ps1' -f $name)), "Set-Content -LiteralPath (`$PSCommandPath + '.pid') -Value `$PID`r`nStart-Sleep -Seconds 300`r`n")
				# 起動する cmd ファイル
				[System.IO.File]::WriteAllText((Join-Path $root ('win/run_{0}.cmd' -f $name)), "@echo off`r`ncd /d %~dp0`r`npwsh -NoProfile -ExecutionPolicy Unrestricted `"..\src\$name.ps1`"`r`n")
			}
			# start_tverrec.cmd の代わり(本物は、タイトルが「TVerRec」のウィンドウを探すので、テストでは使わない。
			# 実行中のTVerRecのウィンドウがあると、そのプロセスIDをPIDファイルに書いてしまうため)
			[System.IO.File]::WriteAllText((Join-Path $root 'win/cui/start_tverrec.cmd'), "@echo off`r`ncd /d %~dp0..`r`npwsh -NoProfile -ExecutionPolicy Unrestricted `"..\src\loop.ps1`"`r`n")
			return $root
		}

		# cmd で、PowerShellのスクリプトを起動し、動き出すまで待つ(Launcher は、起動に使う cmd ファイル)
		# コマンドラインは、エクスプローラーからダブルクリックしたときと同じ形(cmd /c ""パス" ")にする
		function script:Start-TestWinScript {
			Param ([String]$Root, [String]$Name, [String]$Launcher = ('run_{0}.cmd' -f $Name))
			$cmdProcess = Start-Process -FilePath $env:ComSpec -ArgumentList '/c', ('""{0}" "' -f (Join-Path $Root ('win\{0}' -f $Launcher))) -PassThru -WindowStyle Hidden
			$script:testWinProcessIds.Add($cmdProcess.Id)
			$idFile = Join-Path $Root ('src\{0}.ps1.pid' -f $Name)
			$started = Wait-TestCondition -TimeoutSec 120 -Condition { (Test-Path -LiteralPath $idFile) -and ((Get-Content -LiteralPath $idFile -Raw) -match '^\d+\s*$') }
			if (-not $started) { throw ('{0}.ps1 を起動できませんでした' -f $Name) }
			$pwshId = [Int32](Get-Content -LiteralPath $idFile -Raw).Trim()
			$script:testWinProcessIds.Add($pwshId)
			return [PSCustomObject]@{ CmdId = $cmdProcess.Id; PwshId = $pwshId }
		}

		# stop_tverrec.cmd を実行する(表示された内容を返す。エラーの出力も含める)
		function script:Invoke-TestWinStop {
			Param ([String]$Root)
			$stopParams = @{
				FilePath               = $env:ComSpec
				ArgumentList           = @('/c', ('""{0}" "' -f (Join-Path $Root 'win\cui\stop_tverrec.cmd')))
				PassThru               = $true
				RedirectStandardOutput = (Join-Path $Root 'stop.out')
				RedirectStandardError  = (Join-Path $Root 'stop.err')
			}
			$stopProcess = Start-Process @stopParams
			if (-not $stopProcess.WaitForExit(180000)) {
				Stop-Process -Id $stopProcess.Id -Force -ErrorAction SilentlyContinue
				throw 'stop_tverrec.cmd が終了しませんでした'
			}
			return [String]((Get-Content -LiteralPath (Join-Path $Root 'stop.out') -Raw) + (Get-Content -LiteralPath (Join-Path $Root 'stop.err') -Raw))
		}

		function script:Test-TestWinProcessAlive {
			Param ([Int32]$Id)
			return ($null -ne (Get-Process -Id $Id -ErrorAction SilentlyContinue))
		}
	}

	BeforeEach {
		$script:testWinProcessIds = [System.Collections.Generic.List[Int32]]::new()
		$script:winRoot = New-TestWinRoot
		$script:winPidFile = Join-Path $script:winRoot ('log\pid-{0}.txt' -f $script:winHostName)
	}

	AfterEach {
		# このテストが起動したプロセスが残っていれば、止める
		foreach ($id in $script:testWinProcessIds) {
			if (Test-TestWinProcessAlive -Id $id) { Stop-Process -Id $id -Force -ErrorAction SilentlyContinue }
		}
	}

	It '周回を実行している cmd と、そのPowerShellを停止し、PIDファイルを削除する' {
		$loop = Start-TestWinScript -Root $script:winRoot -Name 'loop'
		[System.IO.File]::WriteAllText($script:winPidFile, ('{0} ' -f $loop.CmdId) + "`r`n")
		$output = Invoke-TestWinStop -Root $script:winRoot
		(Wait-TestCondition -Condition { -not (Test-TestWinProcessAlive -Id $loop.PwshId) -and -not (Test-TestWinProcessAlive -Id $loop.CmdId) }) | Should -BeTrue
		Test-Path -LiteralPath $script:winPidFile | Should -BeFalse
		$output | Should -Match ('kill process: {0}' -f $loop.CmdId)
	}

	It 'PIDファイルの中身が番号でなくても、start_tverrec.cmd を実行している cmd と、そのPowerShellを停止する' {
		$loop = Start-TestWinScript -Root $script:winRoot -Name 'loop' -Launcher 'cui\start_tverrec.cmd'
		[System.IO.File]::WriteAllText($script:winPidFile, "ECHO is off.`r`n")
		$output = Invoke-TestWinStop -Root $script:winRoot
		(Wait-TestCondition -Condition { -not (Test-TestWinProcessAlive -Id $loop.PwshId) -and -not (Test-TestWinProcessAlive -Id $loop.CmdId) }) | Should -BeTrue
		Test-Path -LiteralPath $script:winPidFile | Should -BeFalse
		$output | Should -Match ('kill process: {0}' -f $loop.CmdId)
	}

	It 'cuiフォルダに移す前の場所の start_tverrec.cmd で起動したものも、そのファイルが更新で削除されたあとに停止する' {
		$oldLauncher = Join-Path $script:winRoot 'win/start_tverrec.cmd'
		Copy-Item -LiteralPath (Join-Path $script:winRoot 'win/run_loop.cmd') -Destination $oldLauncher
		$loop = Start-TestWinScript -Root $script:winRoot -Name 'loop' -Launcher 'start_tverrec.cmd'
		Remove-Item -LiteralPath $oldLauncher
		# v3.4.9 までは、PIDファイルを win フォルダに作る
		$oldPidFile = Join-Path $script:winRoot ('win\pid-{0}.txt' -f $script:winHostName)
		[System.IO.File]::WriteAllText($oldPidFile, "ECHO is off.`r`n")
		$output = Invoke-TestWinStop -Root $script:winRoot
		(Wait-TestCondition -Condition { -not (Test-TestWinProcessAlive -Id $loop.PwshId) -and -not (Test-TestWinProcessAlive -Id $loop.CmdId) }) | Should -BeTrue
		Test-Path -LiteralPath $oldPidFile | Should -BeFalse
		$output | Should -Match ('kill process: {0}' -f $loop.CmdId)
	}

	It 'PIDファイルが残っていて、番号が別のプロセスに使い回されていても、そのプロセスを止めない' {
		$other = Start-TestWinScript -Root $script:winRoot -Name 'other'
		[System.IO.File]::WriteAllText($script:winPidFile, ('{0} ' -f $other.CmdId) + "`r`n")
		$output = Invoke-TestWinStop -Root $script:winRoot
		Start-Sleep -Milliseconds 500
		Test-TestWinProcessAlive -Id $other.CmdId | Should -BeTrue
		Test-TestWinProcessAlive -Id $other.PwshId | Should -BeTrue
		Test-Path -LiteralPath $script:winPidFile | Should -BeFalse
		$output | Should -Match 'not running'
	}
}

Describe 'win/cui/start_tverrec.cmd と win/cui/stop_tverrec.cmd のPIDファイル' {
	It 'どちらも、log フォルダの同じPIDファイルを使う' {
		foreach ($name in 'start_tverrec.cmd', 'stop_tverrec.cmd') {
			$text = Get-Content -LiteralPath (Join-Path $script:repoRoot ('win/cui/{0}' -f $name)) -Raw
			# 最初の「set PIDFile=」が、PIDファイルの場所の指定
			[Regex]::Match($text, '(?m)^set PIDFile=(.*?)\r?$').Groups[1].Value | Should -Be '..\log\pid-%HostName%.txt' -Because $name
		}
	}

	It 'start_tverrec.cmd は、旧バージョンで起動したまま更新されても、周回をもう一度起動しない' {
		# cmd.exe は、バッチファイルを1行実行するたびに開き直し、覚えておいたバイト位置から続きを読む。
		# v3.4.9 までの start_tverrec.cmd で起動した cmd.exe は、周回(loop.ps1)が終わると、882バイト目から続きを読む。
		# 起動したまま更新されると、新しいファイルの882バイト目から読むので、そこが周回の行より前だと、
		# 周回がもう一度(PIDファイルなしで)起動してしまう。周回の行の途中で、残りがコマンドとして実行できない位置なら、
		# エラーを1行出して pause に進む。このため、周回の行より前に行を足すときは、バイト数に注意する
		# (v3.4.9 以前から直接更新する人がいなくなれば、このテストは不要)
		$resumeAt = 882
		$bytes = [System.IO.File]::ReadAllBytes((Join-Path $script:repoRoot 'win/cui/start_tverrec.cmd'))
		$text = [System.Text.Encoding]::GetEncoding('iso-8859-1').GetString($bytes)	#文字の位置を、バイト位置と同じにする
		$loopLine = [Regex]::Match($text, '(?m)^pwsh [^\r\n]*loop\.ps1[^\r\n]*')
		$loopLine.Success | Should -BeTrue
		$loopLine.Index | Should -BeLessThan $resumeAt -Because '882バイト目が、周回の行より前にあると、周回がもう一度起動する'
		($loopLine.Index + $loopLine.Length) | Should -BeGreaterThan $resumeAt
		$rest = $text.Substring($resumeAt, $loopLine.Index + $loopLine.Length - $resumeAt)
		$rest | Should -Match '^ ?(-?NoProfile|-?ExecutionPolicy|Unrestricted) |^\.ps1"$' -Because '882バイト目からの残りが、実行できるコマンドになってはいけない'
	}

	It 'start_tverrec.cmd の周回の行は、これまでの版と同じ位置にある(起動したまま更新されても、周回の行の次の行から続く)' {
		# 位置が変わったら、start_tverrec.cmd の2行目の # の数で合わせる
		$bytes = [System.IO.File]::ReadAllBytes((Join-Path $script:repoRoot 'win/cui/start_tverrec.cmd'))
		$text = [System.Text.Encoding]::GetEncoding('iso-8859-1').GetString($bytes)	#文字の位置を、バイト位置と同じにする
		$loopLine = [Regex]::Match($text, '(?m)^pwsh [^\r\n]*loop\.ps1[^\r\n]*')
		$loopLine.Index | Should -Be 876
		$loopLine.Length | Should -Be 63
		$text.Substring(939) | Should -Match '^\r\n\r\npause\r\nexit\r\n'
	}

	It 'start_tverrec.cmd の、周回の行までに、日本語を書かない(cmd.exe が読む位置を間違えて、途中からコマンドとして実行することがある)' {
		$bytes = [System.IO.File]::ReadAllBytes((Join-Path $script:repoRoot 'win/cui/start_tverrec.cmd'))
		@($bytes[0..938] | Where-Object { $_ -gt 127 }).Count | Should -Be 0
	}

	It 'start_tverrec.cmd は、PIDファイルを書く前に、すでに動いているかを確かめる' {
		$text = Get-Content -LiteralPath (Join-Path $script:repoRoot 'win/cui/start_tverrec.cmd') -Raw
		$check = [Regex]::Match($text, '(?m)^for /f [^\r\n]*find_loop_process\.ps1" "%PIDFile%" "%CD%\\cui\\start_tverrec\.cmd" -ExcludeOtherFolder[^\r\n]*& exit\r?$')
		$check.Success | Should -BeTrue
		$check.Index | Should -BeLessThan $text.IndexOf('> %PIDFile%')
	}
}
