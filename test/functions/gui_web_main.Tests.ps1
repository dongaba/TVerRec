Import-Module Pester -MinimumVersion 6.0

#----------------------------------------------------------------------
# ブラウザー版GUIの起動スクリプト(src/gui/gui_web.ps1)を、最初から最後まで実行するテスト
# * 画面の代わりに、別のスレッドから要求を送って、終了させる
# * 通信・ツールの確認は、dev_functions.ps1で差し替える
#----------------------------------------------------------------------
BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	# 計測用の写し(test/run_coverage.ps1 が作る)があれば、その中のスクリプトを実行する
	$script:coverageApp = if ($env:TVERREC_COVERAGE_APP -and (Test-Path -LiteralPath (Join-Path $env:TVERREC_COVERAGE_APP 'src'))) { $env:TVERREC_COVERAGE_APP } else { '' }

	# 空いているポート番号を返す
	function Get-FreePort {
		$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
		$listener.Start()
		try { return $listener.LocalEndpoint.Port } finally { $listener.Stop() }
	}
	# TVerRecの写しを用意する
	function Initialize-GuiSandbox {
		Param ([Switch]$NoUserSetting, [String[]]$DevFunction = @())
		$script:sandbox = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($dir in 'down', 'work') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) -Force | Out-Null }
		$appDir = $script:appDir = if ($script:coverageApp) { $script:coverageApp } else { Join-Path $script:sandbox 'app' }
		if ($script:coverageApp) {
			foreach ($dir in 'conf', 'bin', 'db', 'log', 'dev') { if (Test-Path -LiteralPath (Join-Path $appDir $dir)) { Remove-Item -LiteralPath (Join-Path $appDir $dir) -Recurse -Force } }
			Copy-Item -LiteralPath (Join-Path $script:repoRoot 'conf') -Destination (Join-Path $appDir 'conf') -Recurse
		} else {
			New-Item -ItemType Directory -Path $appDir | Out-Null
			foreach ($dir in 'src', 'conf', 'resources', 'win', 'unix') { Copy-Item -LiteralPath (Join-Path $script:repoRoot $dir) -Destination (Join-Path $appDir $dir) -Recurse }
			Copy-Item -LiteralPath (Join-Path $script:repoRoot 'VERSION') -Destination $appDir
		}
		foreach ($dir in 'bin', 'db', 'log', 'dev') { New-Item -ItemType Directory -Path (Join-Path $appDir $dir) | Out-Null }
		Set-Content -LiteralPath (Join-Path $appDir 'dev/dev_functions.ps1') -Encoding UTF8 -Value (@(
			'function Get-JpIP { ''127.0.0.1'' }'
			'function Invoke-TVerRecUpdateCheck {}'
			'function Invoke-StatisticsCheck {}'
			'function Invoke-TverrecPathCheck {}'
			'function Get-TVerRecNoticeJson { throw ''offline'' }'
		) + $DevFunction)
		if (!$NoUserSetting) {
			Set-Content -LiteralPath (Join-Path $appDir 'conf/user_setting.ps1') -Encoding UTF8 -Value @(
				('$script:downloadBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'down'))
				('$script:downloadWorkDir = ''{0}''' -f (Join-Path $script:sandbox 'work'))
				'$script:disableUpdateYoutubedl = $true'
				'$script:disableUpdateFfmpeg = $true'
				'$script:disableToastNotification = $true'
			)
		}
		Copy-Item -LiteralPath (Join-Path $appDir 'resources/sample/ignore.sample.conf') -Destination (Join-Path $appDir 'conf/ignore.conf')
		Copy-Item -LiteralPath (Join-Path $appDir 'resources/sample/history.sample.csv') -Destination (Join-Path $appDir 'db/history.csv')
	}
	# GUIを起動し、画面の代わりに、別のスレッドから「終了」を送る。GUIが表示した内容と、スレッドが受け取った応答を返す
	function Invoke-GuiUntilExit {
		Param ([Hashtable]$Argument = @{}, [String]$WaitFile = '')
		$port = Get-FreePort
		$instanceDir = Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData, [Environment+SpecialFolderOption]::DoNotVerify)) 'TVerRec'
		$client = Start-ThreadJob -ArgumentList $port, $instanceDir, $WaitFile -ScriptBlock {
			Param ($port, $instanceDir, $waitFile)
			$result = [Ordered]@{ Page = 0 ; Exit = 0 ; InstanceFile = '' }
			$token = ''
			# GUIが、開き直すための情報(ポート番号と合言葉)を置くのを待つ
			for ($i = 0 ; ($i -lt 300) -and !$token ; $i++) {
				Start-Sleep -Milliseconds 200
				foreach ($file in @(Get-ChildItem -LiteralPath $instanceDir -Filter 'gui-*.json' -ErrorAction SilentlyContinue)) {
					try { $info = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json } catch { continue }
					if ([Int]$info.port -eq $port) { $token = [String]$info.token ; $result.InstanceFile = $file.FullName }
				}
			}
			if (!$token) { return [PSCustomObject]$result }
			$base = 'http://127.0.0.1:{0}' -f $port
			$page = Invoke-WebRequest -Uri ('{0}/?token={1}' -f $base, $token) -SessionVariable session -NoProxy -SkipHttpErrorCheck -TimeoutSec 20
			$result.Page = [Int]$page.StatusCode
			# 指定されたファイルができるまで、終了させずに待つ
			for ($i = 0 ; $waitFile -and ($i -lt 150) -and !(Test-Path -LiteralPath $waitFile) ; $i++) { Start-Sleep -Milliseconds 200 }
			# 処理の実行中は、終了を断られる(409)ので、終わるのを待つ
			for ($i = 0 ; $i -lt 100 ; $i++) {
				$exit = Invoke-WebRequest -Uri ('{0}/api/exit' -f $base) -Method Post -WebSession $session -Headers @{ 'X-TVerRec' = '1' } -ContentType 'application/json' -Body '{}' -NoProxy -SkipHttpErrorCheck -TimeoutSec 20
				$result.Exit = [Int]$exit.StatusCode
				if ($result.Exit -ne 409) { break }
				Start-Sleep -Milliseconds 200
			}
			return [PSCustomObject]$result
		}
		$pesterEnv = $env:PESTER
		$env:PESTER = '1'
		$location = Get-Location
		try {
			$output = @(& { try { & (Join-Path $script:appDir 'src/gui/gui_web.ps1') -Port $port -RemotePort (Get-FreePort) -NoBrowser @Argument } catch { Write-Output ('ERROR {0}' -f $_) } } *>&1 | ForEach-Object { [String]$_ })
		} finally { Set-Location -LiteralPath $location.Path ; $env:PESTER = $pesterEnv }
		$response = $client | Wait-Job -Timeout 60 | Receive-Job
		$client | Remove-Job -Force
		return [PSCustomObject]@{ Output = $output ; Port = $port ; Client = $response }
	}
}

Describe 'gui_web.ps1' {
	It '起動すると、開くURLを表示して待ち受け、画面の終了で終わって、開き直すための情報を消すこと' {
		Initialize-GuiSandbox
		$r = Invoke-GuiUntilExit
		$r.Output.Where({ $_ -cmatch '^ERROR ' }) | Should -BeNullOrEmpty
		($r.Output -join "`n") | Should -Match ('TVerRec GUI: http://127\.0\.0\.1:{0}/\?token=\S+' -f $r.Port)
		$r.Client.Page | Should -Be 200
		$r.Client.Exit | Should -Be 200
		$r.Client.InstanceFile | Should -Not -BeNullOrEmpty
		Test-Path -LiteralPath $r.Client.InstanceFile | Should -BeFalse
	}
	It '設定で選んだPCが<name>なら、起動時に無限一括ダウンロードを<result>こと' -ForEach @(
		@{ name = 'このPC' ; result = '始める' ; pc = [Environment]::MachineName ; expected = $true }
		@{ name = 'ほかのPC' ; result = '始めない' ; pc = 'other-pc' ; expected = $false }
	) {
		Initialize-GuiSandbox
		Add-Content -LiteralPath (Join-Path $script:appDir 'conf/user_setting.ps1') -Encoding UTF8 -Value ('$script:guiStartLoop = ''{0}''' -f $pc)
		# 本物の周回の代わりに、始まったことだけを記録する
		$mark = Join-Path $script:sandbox 'loop_started.txt'
		$loopPath = Join-Path $script:appDir 'src/loop.ps1'
		$loopScript = [System.IO.File]::ReadAllText($loopPath)
		Set-Content -LiteralPath $loopPath -Encoding UTF8 -Value ('Set-Content -LiteralPath ''{0}'' -Value ''started''' -f $mark)
		try { $r = Invoke-GuiUntilExit -WaitFile $(if ($expected) { $mark } else { '' }) } finally { [System.IO.File]::WriteAllText($loopPath, $loopScript) }
		$r.Output.Where({ $_ -cmatch '^ERROR ' }) | Should -BeNullOrEmpty
		$r.Client.Exit | Should -Be 200
		Test-Path -LiteralPath $mark | Should -Be $expected
	}
	It '設定がまだなら、周回を始める指定(-StartLoop)を付けても始めずに、設定が必要なことを知らせること' {
		Initialize-GuiSandbox -NoUserSetting
		$r = Invoke-GuiUntilExit -Argument @{ StartLoop = $true }
		$r.Output.Where({ $_ -cmatch '^ERROR ' }) | Should -BeNullOrEmpty
		$r.Client.Exit | Should -Be 200
		$messages = Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json
		$expected = @($messages.'ja-JP'.WebGuiLoopNotStarted, $messages.'en-US'.WebGuiLoopNotStarted)
		$r.Output.Where({ $_ -in $expected }).Count | Should -Be 1
	}
	It 'すでに起動しているときは、2つ目を起動せずに、起動中の画面のURLを表示して終わること' {
		Initialize-GuiSandbox
		$script:scriptRoot = Convert-Path (Join-Path $script:appDir 'src')
		. (Join-Path $script:appDir 'src/gui/gui_web_instance_functions.ps1')
		$instanceFile = Get-WebInstanceFilePath
		$port = Get-FreePort
		$token = 'b' * 64
		New-Item -ItemType Directory -Path (Split-Path $instanceFile) -Force | Out-Null
		Set-Content -LiteralPath $instanceFile -Value ([PSCustomObject]@{ port = $port ; token = $token ; language = 'ja-JP' } | ConvertTo-Json -Compress)
		# 起動中のGUIの代わりに、合言葉をCookieに移す応答を返す
		$running = Start-ThreadJob -ArgumentList $port, $token -ScriptBlock {
			Param ($port, $token)
			$listener = [System.Net.HttpListener]::new()
			$listener.Prefixes.Add(('http://127.0.0.1:{0}/' -f $port))
			$listener.Start()
			try {
				$context = $listener.GetContext()
				$context.Response.StatusCode = 302
				$context.Response.Headers.Add('Location', '/')
				$context.Response.Headers.Add('Set-Cookie', ('tverrec={0}; Path=/; HttpOnly' -f $token))
				$context.Response.Close()
			} finally { $listener.Stop() }
		}
		try {
			Start-Sleep -Milliseconds 500
			$location = Get-Location
			try { $output = @(& { try { & (Join-Path $script:appDir 'src/gui/gui_web.ps1') -Port (Get-FreePort) -NoBrowser } catch { Write-Output ('ERROR {0}' -f $_) } } *>&1 | ForEach-Object { [String]$_ }) }
			finally { Set-Location -LiteralPath $location.Path }
		} finally {
			$running | Wait-Job -Timeout 10 | Out-Null
			$running | Remove-Job -Force
			Remove-Item -LiteralPath $instanceFile -Force -ErrorAction SilentlyContinue
		}
		$messages = (Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json).'ja-JP'
		$output | Should -Be @($messages.WebGuiAlreadyRunning, ('TVerRec GUI: http://127.0.0.1:{0}/?token={1}' -f $port, $token), $messages.WebGuiOpenManually)
	}
	It 'コンテナでは、待ち受けを始められなくても、警告だけをして周回を始める予定にし、エラーで止まったら片付けて終わること' {
		# 画面を使えないコンテナは、自分では終わらないので、繰り返しの中の処理を差し替えて、2周目でエラーにする
		Initialize-GuiSandbox -DevFunction @(
			'function Stop-TestLoop { $global:tvTestLoopCount++ ; if ($global:tvTestLoopCount -ge 2) { throw ''テストを終わります'' } }'
			'Set-Alias -Name Invoke-WebPowerOffIfDue -Value Stop-TestLoop -Scope Script'
			'function Start-TestListenerFailure { throw ''待ち受けを始められません'' }'
			'Set-Alias -Name Start-WebListener -Value Start-TestListenerFailure -Scope Script'
			'function Skip-TestLoopStart { Write-Host (''LOOPDUE {0}'' -f ($null -ne $script:webLoopStartAt)) }'
			'Set-Alias -Name Start-WebLoopIfDue -Value Skip-TestLoopStart -Scope Script'
		)
		$containerDir = Join-Path $script:appDir 'container-data'
		New-Item -ItemType Directory -Path $containerDir -Force | Out-Null
		$global:tvTestLoopCount = 0
		$location = Get-Location
		try { $output = @(& { try { & (Join-Path $script:appDir 'src/gui/gui_web.ps1') -Port (Get-FreePort) -Container } catch { Write-Output ('ERROR {0}' -f $_) } } *>&1 | ForEach-Object { [String]$_ }) }
		finally {
			Set-Location -LiteralPath $location.Path
			Remove-Variable -Name tvTestLoopCount -Scope Global -ErrorAction SilentlyContinue
			$hasToken = Test-Path -LiteralPath (Join-Path $containerDir 'gui_token.txt')
			Remove-Item -LiteralPath $containerDir -Recurse -Force -ErrorAction SilentlyContinue
		}
		$hasToken | Should -BeTrue
		$output | Should -Contain '待ち受けを始められません'
		$output.Where({ $_ -cmatch '^(LOOPDUE|ERROR) ' }) | Should -Be @('LOOPDUE True', 'LOOPDUE True', 'ERROR テストを終わります')
		($output -join "`n") | Should -Not -Match 'TVerRec GUI: http'
	}
	It 'コンテナでは、Tailscaleを使うとき(<Tailnet>)は、ほかの端末から開くURLが後に出ることを知らせること' -ForEach @(
		@{ Tailnet = $true ; Expected = 'WebGuiOpenContainerTailnet' ; Other = 'WebGuiOpenContainer' }
		@{ Tailnet = $false ; Expected = 'WebGuiOpenContainer' ; Other = 'WebGuiOpenContainerTailnet' }
	) {
		Initialize-GuiSandbox -DevFunction @(
			'function Stop-TestLoop { throw ''テストを終わります'' }'
			'Set-Alias -Name Invoke-WebPowerOffIfDue -Value Stop-TestLoop -Scope Script'
			'function Show-TestTailnet { Write-Host ''TAILNET'' }'
			'Set-Alias -Name Start-WebTailnet -Value Show-TestTailnet -Scope Script'
			'function Skip-TestLoopStart { }'
			'Set-Alias -Name Start-WebLoopIfDue -Value Skip-TestLoopStart -Scope Script'
		)
		$containerDir = Join-Path $script:appDir 'container-data'
		New-Item -ItemType Directory -Path $containerDir -Force | Out-Null
		$location = Get-Location
		$env:TVERREC_TAILSCALE = $(if ($Tailnet) { '1' } else { $null })
		try { $output = @(& { try { & (Join-Path $script:appDir 'src/gui/gui_web.ps1') -Port (Get-FreePort) -RemotePort (Get-FreePort) -Container } catch { Write-Output ('ERROR {0}' -f $_) } } *>&1 | ForEach-Object { [String]$_ }) }
		finally {
			$env:TVERREC_TAILSCALE = $null
			Set-Location -LiteralPath $location.Path
			Remove-Item -LiteralPath $containerDir -Recurse -Force -ErrorAction SilentlyContinue
		}
		# 表示の言語は、動かしているパソコンに合わせて変わる
		$messages = Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json
		$output.Where({ $_ -cin $messages.'ja-JP'.$Expected, $messages.'en-US'.$Expected }) | Should -HaveCount 1
		$output.Where({ $_ -cin $messages.'ja-JP'.$Other, $messages.'en-US'.$Other }) | Should -BeNullOrEmpty
		($output -ccontains 'TAILNET') | Should -Be $Tailnet
		$output | Should -Contain 'ERROR テストを終わります'
	}
}

Describe 'mcp_bridge.ps1 (このPCのAIのアプリとの橋渡し)' -Skip:$IsWindows {
	BeforeAll {
		# 橋渡しは、プロセスの標準入力から要求を読み、標準出力に答えを書く。テストと同じプロセスで実行するために、標準入力と標準出力を、一時的にファイルに付け替える
		Add-Type -Namespace TVerRecTest -Name Libc -MemberDefinition @'
[DllImport("libc", SetLastError = true)] public static extern int dup(int fd);
[DllImport("libc", SetLastError = true)] public static extern int dup2(int oldfd, int newfd);
[DllImport("libc", SetLastError = true)] public static extern int close(int fd);
'@
		function Invoke-BridgeWithInput {
			Param ([String[]]$Line)
			$inputFile = Join-Path $TestDrive ('in-{0}.txt' -f [Guid]::NewGuid().ToString('N'))
			$outputFile = Join-Path $TestDrive ('out-{0}.txt' -f [Guid]::NewGuid().ToString('N'))
			[System.IO.File]::WriteAllText($inputFile, (($Line -join "`n") + "`n"), [System.Text.UTF8Encoding]::new($false))
			$inputStream = [System.IO.File]::OpenRead($inputFile)
			$outputStream = [System.IO.File]::Create($outputFile)
			$savedInput = [TVerRecTest.Libc]::dup(0)
			$savedOutput = [TVerRecTest.Libc]::dup(1)
			$location = Get-Location
			try {
				[TVerRecTest.Libc]::dup2($inputStream.SafeFileHandle.DangerousGetHandle().ToInt32(), 0) | Out-Null
				[TVerRecTest.Libc]::dup2($outputStream.SafeFileHandle.DangerousGetHandle().ToInt32(), 1) | Out-Null
				& (Join-Path $script:appDir 'src/gui/mcp_bridge.ps1') | Out-Null
			} finally {
				[TVerRecTest.Libc]::dup2($savedInput, 0) | Out-Null
				[TVerRecTest.Libc]::dup2($savedOutput, 1) | Out-Null
				[TVerRecTest.Libc]::close($savedInput) | Out-Null
				[TVerRecTest.Libc]::close($savedOutput) | Out-Null
				$inputStream.Dispose()
				$outputStream.Dispose()
				Set-Location -LiteralPath $location.Path
			}
			return @([System.IO.File]::ReadAllLines($outputFile).Where({ $_ -ne '' }) | ConvertFrom-Json)
		}
		# 起動中のGUIの情報のファイルの場所(TVerRecの場所から決まる)
		function Get-BridgeInstanceFile {
			$script:scriptRoot = Convert-Path (Join-Path $script:appDir 'src')
			. (Join-Path $script:appDir 'src/gui/gui_web_instance_functions.ps1')
			return (Get-WebInstanceFilePath)
		}
	}
	BeforeEach {
		Initialize-GuiSandbox
		$script:instanceFile = Get-BridgeInstanceFile
		Remove-Item -LiteralPath $script:instanceFile -Force -ErrorAction SilentlyContinue
	}
	AfterEach { Remove-Item -LiteralPath $script:instanceFile -Force -ErrorAction SilentlyContinue }

	It 'GUIが起動していなければ、一覧には自分で答え、操作には起動していないことを知らせ、空の行と知らせには答えないこと' {
		$lines = Invoke-BridgeWithInput -Line @(
			'{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}'
			''
			'{"jsonrpc":"2.0","method":"notifications/initialized"}'
			'{"jsonrpc":"2.0","id":"b","method":"tools/list"}'
			'{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"list_keywords"}}'
			'{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"list_keywords","_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}'
			'JSONではない行'
		)
		$lines.Count | Should -Be 5
		$lines[0].result.serverInfo.version | Should -Not -BeNullOrEmpty
		$lines[1].id | Should -Be 'b'
		$lines[1].result.tools.Count | Should -BeGreaterThan 10
		$lines[2].result.isError | Should -BeTrue
		# 新しい手順(2026-07-28版)の要求にも、同じ番号で答える
		$lines[3].id | Should -Be 4
		$lines[4].error | Should -Not -BeNullOrEmpty
	}
	It 'GUIが起動していれば、要求を合言葉と版のヘッダーを付けてGUIに渡し、GUIの答えを返すこと。合言葉が違うと言われたら、起動していないときと同じに答えること' {
		$port = Get-FreePort
		$token = 'a' * 64
		New-Item -ItemType Directory -Path (Split-Path $script:instanceFile) -Force | Out-Null
		Set-Content -LiteralPath $script:instanceFile -Value ([PSCustomObject]@{ port = $port ; token = $token ; language = 'ja-JP' } | ConvertTo-Json -Compress)
		# GUIの代わりに、1件目には答えを返し、2件目は合言葉が違うと断る
		$gui = Start-ThreadJob -ArgumentList $port -ScriptBlock {
			Param ($port)
			$listener = [System.Net.HttpListener]::new()
			$listener.Prefixes.Add(('http://127.0.0.1:{0}/' -f $port))
			$listener.Start()
			$seen = @()
			try {
				foreach ($number in 1, 2) {
					$context = $listener.GetContext()
					$seen += [PSCustomObject]@{
						Path          = $context.Request.Url.AbsolutePath
						Authorization = $context.Request.Headers['Authorization']
						Version       = $context.Request.Headers['MCP-Protocol-Version']
						Method        = $context.Request.Headers['Mcp-Method']
						Name          = $context.Request.Headers['Mcp-Name']
					}
					if ($number -eq 1) { $bytes = [System.Text.Encoding]::UTF8.GetBytes('{"jsonrpc":"2.0","id":7,"result":{"fromGui":true}}') }
					else { $context.Response.StatusCode = 403 ; $bytes = [System.Text.Encoding]::UTF8.GetBytes('Forbidden') }
					$context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
					$context.Response.Close()
				}
			} finally { $listener.Stop() }
			return $seen
		}
		Start-Sleep -Milliseconds 500
		$lines = Invoke-BridgeWithInput -Line @(
			'{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"list_keywords","_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}'
			'{"jsonrpc":"2.0","id":8,"method":"tools/list"}'
		)
		$seen = @($gui | Wait-Job -Timeout 30 | Receive-Job)
		$gui | Remove-Job -Force
		$seen.Count | Should -Be 2
		$seen[0].Path | Should -Be '/mcp'
		$seen[0].Authorization | Should -Be ('Bearer {0}' -f $token)
		$seen[0].Version | Should -Be '2026-07-28'
		$seen[0].Method | Should -Be 'tools/call'
		$seen[0].Name | Should -Be ('=?base64?{0}?=' -f [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes('list_keywords')))
		$seen[1].Version | Should -BeNullOrEmpty
		$lines.Count | Should -Be 2
		$lines[0].result.fromGui | Should -BeTrue
		$lines[1].id | Should -Be 8
		$lines[1].result.tools.Count | Should -BeGreaterThan 10
	}
}
