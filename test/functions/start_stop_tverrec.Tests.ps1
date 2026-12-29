Import-Module Pester -MinimumVersion 6.0

# * unix/start_tverrec.sh と unix/stop_tverrec.sh は、TVerRecと同じ並びの一時フォルダにコピーし、PowerShellの代わりに
#   「止められるまで待つだけ」のpwshを置いて、実際に起動・停止して確認する。Windowsでは実行しない(-Skip:$IsWindows)
# * win/start_tverrec.cmd と win/stop_tverrec.cmd は、タイトルを付けたコンソールのウィンドウがないと動かせないため、
#   ファイルの内容(PIDファイルの場所の指定と、周回を実行する行の位置)だけを確認する

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	Write-Host ('　テスト対象: {0}' -f (Join-Path $script:repoRoot 'unix/start_tverrec.sh, stop_tverrec.sh'))
	Write-Host ('　テスト対象: {0}' -f (Join-Path $script:repoRoot 'win/start_tverrec.cmd, stop_tverrec.cmd'))
}

Describe 'unix/start_tverrec.sh と unix/stop_tverrec.sh のPIDファイル' -Skip:$IsWindows {
	BeforeAll {
		$script:hostName = ([String](& hostname)).Trim()

		# TVerRecと同じ並び(unix・log・src)の一時フォルダを作り、起動・停止のスクリプトをコピーする
		function script:New-TestLauncherRoot {
			$root = Join-Path $TestDrive ('launcher{0}' -f [Guid]::NewGuid().ToString('N'))
			foreach ($dir in 'unix', 'log', 'src', 'bin') { New-Item -ItemType Directory -Path (Join-Path $root $dir) -Force | Out-Null }
			foreach ($file in 'start_tverrec.sh', 'stop_tverrec.sh', 'common.sh') {
				Copy-Item -LiteralPath (Join-Path $script:repoRoot ('unix/{0}' -f $file)) -Destination (Join-Path $root 'unix')
			}
			# PowerShellの代わり。自分と親(start_tverrec.sh)のプロセスIDを書き出して、止められるまで待つ
			[System.IO.File]::WriteAllText((Join-Path $root 'bin/pwsh'), "#!/bin/bash`necho `"`$`$ `$PPID`" > `"`$(dirname `"`$0`")/../pwsh.pid`"`nexec sleep 300`n")
			# start_tverrec.sh を実行する端末(シェル)の代わり。このプロセスのIDが、PIDファイルに書かれる
			[System.IO.File]::WriteAllText((Join-Path $root 'bin/terminal.sh'), "#!/bin/bash`nexport PATH=`"`$1/bin:`$PATH`"`ncd / || exit 1`nbash `"`$1/unix/start_tverrec.sh`"`nexit 0`n")
			& chmod +x (Join-Path $root 'bin/pwsh')
			return $root
		}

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

		# プロセスが動いているか(終了して回収を待っているだけのものは、動いていないものとする)
		function script:Test-TestProcessAlive {
			Param ([Int32]$Id)
			$state = (@(& ps -o stat= -p $Id 2>$null) -join '').Trim()
			return ($state -ne '' -and -not $state.StartsWith('Z'))
		}

		# start_tverrec.sh を起動し、PowerShellの代わりのプロセスが動き出すまで待つ
		function script:Start-TestLoop {
			Param ([String]$Root)
			$startParams = @{
				FilePath               = '/bin/bash'
				ArgumentList           = @(('"{0}"' -f (Join-Path $Root 'bin/terminal.sh')), ('"{0}"' -f $Root))
				PassThru               = $true
				RedirectStandardOutput = (Join-Path $Root 'start.out')
				RedirectStandardError  = (Join-Path $Root 'start.err')
			}
			$terminal = Start-Process @startParams
			$script:testProcessIds.Add($terminal.Id)
			$idFile = Join-Path $Root 'pwsh.pid'
			$started = Wait-TestCondition { (Test-Path -LiteralPath $idFile) -and ((Get-Content -LiteralPath $idFile -Raw) -match '^\d+ \d+\s*$') }
			if (-not $started) { throw ('start_tverrec.sh が、PowerShellの代わりのプロセスを起動しませんでした: {0}' -f (Get-Content -LiteralPath (Join-Path $Root 'start.err') -Raw)) }
			$ids = (Get-Content -LiteralPath $idFile -Raw).Trim() -split ' '
			$script:testProcessIds.Add([Int32]$ids[0])
			$script:testProcessIds.Add([Int32]$ids[1])
			return [PSCustomObject]@{ TerminalId = $terminal.Id; StartId = [Int32]$ids[1]; PwshId = [Int32]$ids[0] }
		}

		# stop_tverrec.sh を、別の端末から実行する
		function script:Invoke-TestStop {
			Param ([String]$Root)
			& /bin/bash (Join-Path $Root 'unix/stop_tverrec.sh') *> $null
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
		foreach ($id in $script:testProcessIds) {
			if (Test-TestProcessAlive -Id $id) { Stop-Process -Id $id -Force -ErrorAction SilentlyContinue }
		}
	}

	It 'start_tverrec.sh は、PIDファイルを log フォルダに作る(unix フォルダには作らない)' {
		$loop = Start-TestLoop -Root $script:root
		Test-Path -LiteralPath $script:pidFile | Should -BeTrue
		(Get-Content -LiteralPath $script:pidFile -Raw).Trim() | Should -Be ([String]$loop.TerminalId)
		Test-Path -LiteralPath $script:oldPidFile | Should -BeFalse
	}

	It 'stop_tverrec.sh は、log フォルダのPIDファイルを読んで停止し、PIDファイルを削除する' {
		$loop = Start-TestLoop -Root $script:root
		Test-Path -LiteralPath $script:pidFile | Should -BeTrue
		Invoke-TestStop -Root $script:root
		(Wait-TestCondition { -not (Test-TestProcessAlive -Id $loop.PwshId) -and -not (Test-TestProcessAlive -Id $loop.StartId) }) | Should -BeTrue
		Test-Path -LiteralPath $script:pidFile | Should -BeFalse
	}

	It 'start_tverrec.sh は、旧バージョンが unix フォルダに作ったPIDファイルを削除する' {
		Set-Content -LiteralPath $script:oldPidFile -Value '1'
		$null = Start-TestLoop -Root $script:root
		Test-Path -LiteralPath $script:pidFile | Should -BeTrue
		Test-Path -LiteralPath $script:oldPidFile | Should -BeFalse
	}

	It 'stop_tverrec.sh は、旧バージョンで起動したもの(PIDファイルが unix フォルダにある)も停止し、そのPIDファイルを削除する' {
		$loop = Start-TestLoop -Root $script:root
		Test-Path -LiteralPath $script:pidFile | Should -BeTrue
		# 旧バージョンで起動した状態にする
		Move-Item -LiteralPath $script:pidFile -Destination $script:oldPidFile
		Invoke-TestStop -Root $script:root
		(Wait-TestCondition { -not (Test-TestProcessAlive -Id $loop.PwshId) -and -not (Test-TestProcessAlive -Id $loop.StartId) }) | Should -BeTrue
		Test-Path -LiteralPath $script:oldPidFile | Should -BeFalse
		Test-Path -LiteralPath $script:pidFile | Should -BeFalse
	}
}

Describe 'win/start_tverrec.cmd と win/stop_tverrec.cmd のPIDファイル' {
	It 'どちらも、log フォルダの同じPIDファイルを使う' {
		foreach ($name in 'start_tverrec.cmd', 'stop_tverrec.cmd') {
			$text = Get-Content -LiteralPath (Join-Path $script:repoRoot ('win/{0}' -f $name)) -Raw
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
		$bytes = [System.IO.File]::ReadAllBytes((Join-Path $script:repoRoot 'win/start_tverrec.cmd'))
		$text = [System.Text.Encoding]::GetEncoding('iso-8859-1').GetString($bytes)	#文字の位置を、バイト位置と同じにする
		$loopLine = [Regex]::Match($text, '(?m)^pwsh [^\r\n]*loop\.ps1[^\r\n]*')
		$loopLine.Success | Should -BeTrue
		$loopLine.Index | Should -BeLessThan $resumeAt -Because '882バイト目が、周回の行より前にあると、周回がもう一度起動する'
		($loopLine.Index + $loopLine.Length) | Should -BeGreaterThan $resumeAt
		$rest = $text.Substring($resumeAt, $loopLine.Index + $loopLine.Length - $resumeAt)
		$rest | Should -Match '^ ?(-?NoProfile|-?ExecutionPolicy|Unrestricted) |^\.ps1"$' -Because '882バイト目からの残りが、実行できるコマンドになってはいけない'
	}
}
