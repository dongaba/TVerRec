Import-Module Pester -MinimumVersion 6.0

# * 代わりのtailscaleコマンドをシェルスクリプトで作るので、Windowsでは実行しない

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$script:scriptRoot = Convert-Path (Join-Path $script:repoRoot 'src')
	$script:msg = (Get-Content -Path (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json).'ja-JP'
	$script:appVersion = '0.0.0'
	$script:confDir = $TestDrive
	$script:ytdlPath = '/opt/tverrec/bin/yt-dlp'
	$script:ffmpegPath = '/opt/tverrec/bin/ffmpeg'
	$script:ffprobePath = '/opt/tverrec/bin/ffprobe'
	. (Join-Path $script:repoRoot 'src/functions/common_system_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/setting_migration_functions.ps1')
	. (Join-Path $script:repoRoot 'src/gui/user_setting_functions.ps1')
	# 設定画面の項目の定義が、本編ではない番組の種類(選択肢)を読むために使う
	. (Join-Path $script:repoRoot 'src/functions/tverrec_ignore_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/tverrec_destination_functions.ps1')
	foreach ($name in 'gui_web_instance_functions', 'gui_web_functions', 'gui_web_process_functions', 'gui_web_video_functions', 'gui_web_remote_functions', 'gui_web_tailscale_functions', 'gui_web_mcp_functions', 'gui_web_assist_functions', 'gui_web_library_functions', 'gui_web_player_functions') { . (Join-Path $script:repoRoot ('src/gui/{0}.ps1' -f $name)) }
	Write-Host ('　テスト対象の関数を読み込みました')

	# Tailscaleのコマンドの代わり。serveの設定は、本物と同じ形のJSONで、ファイルに残す
	function script:New-TestTailscale {
		$script:tsDir = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:tsDir | Out-Null
		[System.IO.File]::WriteAllText((Join-Path $script:tsDir 'serve.json'), '{}')
		[System.IO.File]::WriteAllText((Join-Path $script:tsDir 'status.json'), '{"BackendState":"Running","Self":{"DNSName":"Mini.example.ts.net."}}')
		$script:tsPath = Join-Path $script:tsDir 'tailscale'
		[System.IO.File]::WriteAllText($script:tsPath, @'
#!/bin/sh
cd "$(dirname "$0")" || exit 1
printf '%s|%s\n' "$TAILSCALE_BE_CLI" "$*" >> calls.txt
case "$1" in --socket=*) shift ;; esac
case "$1 $2" in
	'status --json') cat status.json ;;
	'up --hostname='*) echo '{"BackendState":"NeedsLogin","AuthURL":"https://login.tailscale.com/a/abc"}' > status.json; exec sleep 30 ;;
	'serve status') cat serve.json ;;
	'serve --bg')
		if [ -f consent ]; then echo 'To enable, visit:'; echo; echo '  https://login.tailscale.com/f/serve?node=abc'; exec sleep 30; fi
		if [ -f denied ]; then echo "Access denied: $4" >&2; exit 0; fi
		port="${3#--https=}"
		name=$(sed -n 's/.*"DNSName":"\([^"]*\)\."}.*/\1/p' status.json | tr 'A-Z' 'a-z')
		# 名前を変えても、前の名前の設定は残る(old.json)
		printf '{"TCP":{"%s":{"HTTPS":true}},"Web":{%s"%s:%s":{"Handlers":{"/":{"Proxy":"%s"}}}}}' "$port" "$(cat old.json 2>/dev/null)" "$name" "$port" "$4" > serve.json ;;
	'serve --https='*) if [ -f old.json ]; then grep -q '"new\.example' serve.json || echo 'error: failed to remove web serve: handler does not exist' >&2; printf '{"Web":{%s}}' "$(sed 's/,$//' old.json)" > serve.json; else echo '{}' > serve.json; fi ;;
	'whois --json') if [ -f "whois-$3.json" ]; then cat "whois-$3.json"; else echo 'peer not found' >&2; exit 1; fi ;;
esac
'@)
		& chmod 755 $script:tsPath
		# iPadなどは、端末が名乗る名前がlocalhostになる。タグを付けた端末は、利用者がtagged-devicesになる
		[System.IO.File]::WriteAllText((Join-Path $script:tsDir 'whois-100.64.0.2.json'), '{"Node":{"StableID":"nPad","Name":"ipad.example.ts.net.","ComputedName":"localhost","Tags":["tag:tablet"],"Hostinfo":{"OS":"iOS","Hostname":"localhost"}},"UserProfile":{"LoginName":"tagged-devices"}}')
		[System.IO.File]::WriteAllText((Join-Path $script:tsDir 'whois-100.64.0.3.json'), '{"Node":{"StableID":"nOther","Name":"other.example.ts.net.","Hostinfo":{"OS":"linux"}},"UserProfile":{"LoginName":"tagged-devices"}}')
	}
	function script:Set-TestServe { Param ([String]$Json) ; [System.IO.File]::WriteAllText((Join-Path $script:tsDir 'serve.json'), $Json) }
	# TailscaleでのこのPCの名前を変える。serveの設定は、前の名前のまま残る
	function script:Rename-TestTailscale {
		[System.IO.File]::WriteAllText((Join-Path $script:tsDir 'status.json'), '{"BackendState":"Running","Self":{"DNSName":"New.example.ts.net."}}')
		[System.IO.File]::WriteAllText((Join-Path $script:tsDir 'old.json'), ('"mini.example.ts.net:443":{{"Handlers":{{"/":{{"Proxy":"{0}"}}}}}},' -f (Get-WebRemoteTarget)))
	}
	function script:Get-TestCall { return @([System.IO.File]::ReadAllLines((Join-Path $script:tsDir 'calls.txt'))) }

	# 要求を送り、GUIの側で処理して、応答を返す
	function script:Invoke-TestHttp {
		Param ([Int]$Port, [String]$Path = '/', [Hashtable]$Headers = @{}, [String]$Method = 'GET', [String]$Body = '{}', [Switch]$NoClientHeader)
		$handler = [System.Net.Http.HttpClientHandler]@{ UseProxy = $false ; UseCookies = $false ; AllowAutoRedirect = $false }
		$client = [System.Net.Http.HttpClient]::new($handler)
		$request = [System.Net.Http.HttpRequestMessage]::new($Method, ('http://127.0.0.1:{0}{1}' -f $Port, $Path))
		if ($Method -eq 'POST') { $request.Content = [System.Net.Http.StringContent]::new($Body, [System.Text.Encoding]::UTF8, 'application/json') ; if (!$NoClientHeader) { $request.Headers.Add('X-TVerRec', '1') } }
		foreach ($key in $Headers.Keys) { $request.Headers.TryAddWithoutValidation($key, [String]$Headers[$key]) | Out-Null }
		try {
			$task = $client.SendAsync($request)
			$limit = [DateTime]::UtcNow.AddSeconds(20)
			while (!$task.IsCompleted) { if ([DateTime]::UtcNow -gt $limit) { throw 'timeout' } ; Invoke-WebPendingRequest -Listener $script:tsGui.Listener -WaitMs 10 | Out-Null }
			$response = $task.GetAwaiter().GetResult()
			$text = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
			return [PSCustomObject]@{ Status = [Int]$response.StatusCode ; Text = $text ; Data = $(if ($text.StartsWith('{')) { $text | ConvertFrom-Json }) ; HasCookie = $response.Headers.Contains('Set-Cookie') }
		} finally { $client.Dispose() }
	}
	# Tailscaleを通って届いた要求
	function script:Invoke-TestPeer {
		Param ([String]$Path = '/', [String]$Address = '100.64.0.2', [Hashtable]$Headers = @{}, [String]$Method = 'GET', [String]$Body = '{}', [Switch]$NoClientHeader)
		return (Invoke-TestHttp -Port $script:webRemotePort -Path ('/{0}{1}' -f $script:webRemoteSaved.Secret, $Path) -Headers (@{ Host = 'mini.example.ts.net' ; 'X-Forwarded-For' = $Address } + $Headers) -Method $Method -Body $Body -NoClientHeader:$NoClientHeader)
	}
}

Describe 'Tailscaleを使った、ほかの端末からの利用' -Skip:$IsWindows {
	BeforeEach {
		$script:guiRemoteHost = ''
		Initialize-WebGuiState
		New-TestTailscale
		Mock Get-WebInstanceFilePath { Join-Path $script:tsDir 'private/TVerRec/gui-0123456789abcdef.json' }
		Mock Get-WebTailscalePath { $script:tsPath }
		$script:tsGui = Start-WebListener -Port 18900 -MaxTry 100
		$probe = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0) ; $probe.Start()
		$script:tsPort = $probe.LocalEndpoint.Port ; $probe.Stop()
		Start-WebRemote -Port $script:tsPort -TargetPort $script:tsGui.Port | Should -BeFalse
		$script:tsLocal = @{ Cookie = '{0}={1}' -f $script:webCookieName, $script:webToken }
	}
	AfterEach { Stop-WebGui -Listener $script:tsGui.Listener }

	Context '使えるようにする' {
		It 'このPCの名前を調べて、秘密のパス付きで設定し、起動し直しても続くこと' {
			$state = (Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/remote' -Method 'POST' -Body '{"enable":true}' -Headers $script:tsLocal).Data
			$state.status | Should -Be 'on'
			$state.url | Should -Be 'https://mini.example.ts.net/'
			$state.urls | Should -BeNullOrEmpty
			Get-TestCall | Should -Contain ('1|serve --bg --https=443 http://127.0.0.1:{0}/{1}' -f $script:tsPort, $script:webRemoteSaved.Secret)
			[String][System.IO.File]::GetUnixFileMode((Get-WebRemoteSavedPath)) | Should -Be 'UserWrite, UserRead'
			$secret = $script:webRemoteSaved.Secret
			Stop-WebRemote
			Start-WebRemote -Port $script:tsPort -TargetPort $script:tsGui.Port | Should -BeTrue
			$script:webRemoteSaved.Secret | Should -BeExactly $secret
			(Get-WebRemoteState).status | Should -Be 'on'
		}

		It '443を<Name>のときは、<Expected>を使うこと' -ForEach @(
			@{ Name = 'ほかの用途に使っている' ; Expected = '8443' ; Serve = '{"TCP":{"443":{"HTTPS":true}},"Web":{"mini.example.ts.net:443":{"Handlers":{"/":{"Proxy":"http://127.0.0.1:3000"}}}}}' }
			@{ Name = 'ほかの用途にも使っている' ; Expected = '8443' ; Serve = '{"TCP":{"443":{"HTTPS":true}},"Web":{"mini.example.ts.net:443":{"Handlers":{"/":{"Proxy":"http://127.0.0.1:PORT"},"/x":{"Text":"x"}}}}}' }
			@{ Name = 'インターネットに公開している' ; Expected = '8443' ; Serve = '{"TCP":{"443":{"HTTPS":true}},"Web":{"mini.example.ts.net:443":{"Handlers":{"/":{"Proxy":"http://127.0.0.1:PORT"}}}},"AllowFunnel":{"mini.example.ts.net:443":true}}' }
			@{ Name = '手作業でTVerRecに使っている' ; Expected = '443' ; Serve = '{"TCP":{"443":{"HTTPS":true}},"Web":{"mini.example.ts.net:443":{"Handlers":{"/":{"Proxy":"http://127.0.0.1:PORT"}}}}}' }
		) {
			Set-TestServe -Json $Serve.Replace('PORT', [String]$script:tsPort)
			(Enable-WebRemote).Count | Should -Be 0
			(Get-TestCall) -match ('serve --bg --https={0} ' -f $Expected) | Should -HaveCount 1
		}

		It '管理画面での許可が必要なら、待ち続けずに、そのURLを返し、元に戻すこと' {
			New-Item -ItemType File -Path (Join-Path $script:tsDir 'consent') | Out-Null
			$time = [System.Diagnostics.Stopwatch]::StartNew()
			$result = Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/remote' -Method 'POST' -Body '{"enable":true}' -Headers $script:tsLocal
			$time.Elapsed.TotalSeconds | Should -BeLessThan 10
			$result.Status | Should -Be 400
			$result.Data.link | Should -Be 'https://login.tailscale.com/f/serve?node=abc'
			$script:webRemoteHosts | Should -BeNullOrEmpty
			$script:webRemoteRelay | Should -BeNullOrEmpty
			(Get-WebRemoteSaved).Host | Should -Be ''
		}

		It '終了コードが0でも、設定されていなければ失敗とし、秘密のパスを画面に出さないこと' {
			New-Item -ItemType File -Path (Join-Path $script:tsDir 'denied') | Out-Null
			$result = Enable-WebRemote
			$result.error | Should -Match 'Access denied'
			$result.error | Should -Not -Match $script:webRemoteSaved.Secret
		}

		It 'Tailscaleが<Name>ときは、<Expected>を返すこと' -ForEach @(
			@{ Name = '入っていない' ; Expected = 'missing' }
			@{ Name = '動いていない' ; Expected = 'stopped' }
		) {
			if ($Expected -eq 'missing') { Mock Get-WebTailscalePath { '' } }
			else { [System.IO.File]::WriteAllText((Join-Path $script:tsDir 'status.json'), '{"BackendState":"Stopped"}') }
			(Get-WebRemoteState).status | Should -Be $Expected
			(Enable-WebRemote).error | Should -Be $script:msg.WebRemoteStopped
		}

		It 'TailscaleでのこのPCの名前が変わったら、開けないURLを出さずに知らせ、もう一度設定すると新しい名前で使えること' {
			(Enable-WebRemote).Count | Should -Be 0
			$script:webRemoteSaved.Devices = @(@{ id = 'nPad' ; name = 'ipad' ; os = 'iOS' ; added = '2027-01-02' ; video = $true ; ai = $false ; all = $true })
			Rename-TestTailscale
			$state = Get-WebRemoteState
			$state.status | Should -Be 'renamed'
			$state.url | Should -Be ''
			$state.oldUrl | Should -Be 'https://mini.example.ts.net/'
			$state = (Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/remote' -Method 'POST' -Body '{"enable":true}' -Headers $script:tsLocal).Data
			$state.status | Should -Be 'on'
			$state.url | Should -Be 'https://new.example.ts.net/'
			$state.devices.id | Should -Be 'nPad'
			$script:webRemoteHosts | Should -Be 'new.example.ts.net'
			(Get-TestCall) -match 'serve --bg --https=443 ' | Should -HaveCount 2
			# 前の名前の設定が残っていても、やめられること
			(Disable-WebRemote).Count | Should -Be 0
			(Get-WebRemoteState).status | Should -Be 'off'
		}

		It '名前が変わったあとで、やめるを押しても、失敗にせず、そのあと新しい名前で使えること' {
			(Enable-WebRemote).Count | Should -Be 0
			Rename-TestTailscale
			$state = (Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/remote' -Method 'POST' -Body '{"enable":false}' -Headers $script:tsLocal).Data
			$state.status | Should -Be 'off'
			$script:webRemoteRelay | Should -BeNullOrEmpty
			(Enable-WebRemote).Count | Should -Be 0
			(Get-WebRemoteState).url | Should -Be 'https://new.example.ts.net/'
		}

		It '名前が変わったあと、新しい名前で設定できなければ、前の名前の設定が残っていても失敗とすること' {
			(Enable-WebRemote).Count | Should -Be 0
			Rename-TestTailscale
			New-Item -ItemType File -Path (Join-Path $script:tsDir 'denied') | Out-Null
			(Enable-WebRemote).error | Should -Match 'Access denied'
			(Get-WebRemoteState).status | Should -Be 'renamed'
		}

		It 'やめると、中継を止め、許可した端末の一覧は残すこと' {
			Enable-WebRemote | Out-Null
			Invoke-TestPeer | Out-Null
			Set-WebRemoteDevice -Id 'nPad' -Right 'all' | Should -BeTrue
			(Disable-WebRemote).Count | Should -Be 0
			(Get-TestCall)[-2] | Should -Be '1|serve --https=443 off'
			$script:webRemoteRelay | Should -BeNullOrEmpty
			(Get-WebRemoteSaved).Devices.id | Should -Be 'nPad'
			(Get-WebRemoteState).status | Should -Be 'off'
		}
	}

	Context '端末の許可' {
		BeforeEach { (Enable-WebRemote).Count | Should -Be 0 }

		It '許可するまでは待つ画面を返し、許可すると、合言葉もCookieもなしで開けること' {
			$page = Invoke-TestPeer
			$page.Status | Should -Be 401
			$page.Text | Should -Match 'ipad'
			$page.Text | Should -Match 'http-equiv="refresh"'
			$page.Text | Should -Not -Match '\{(name|text)\}'
			(Invoke-TestPeer -Path '/api/init').Status | Should -Be 401
			$state = (Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/remote?devices=1' -Headers $script:tsLocal).Data
			@($state.pending).name | Should -Be 'ipad'
			$state = (Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/remote/device' -Method 'POST' -Body '{"id":"nPad","all":true}' -Headers $script:tsLocal).Data
			@($state.devices).id | Should -Be 'nPad'
			$state.pending | Should -BeNullOrEmpty
			$page = Invoke-TestPeer
			$page.Status | Should -Be 200
			$page.HasCookie | Should -BeFalse
			(Invoke-TestPeer -Path '/api/init').Data.canRemote | Should -BeTrue
			(Invoke-TestPeer -Address '100.64.0.3').Status | Should -Be 401
		}

		It '取り消すと、すぐに開けなくなること' {
			Invoke-TestPeer | Out-Null
			Set-WebRemoteDevice -Id 'nPad' -Right 'all' | Should -BeTrue
			(Invoke-TestPeer -Path '/api/init').Status | Should -Be 200
			Set-WebRemoteDevice -Id 'nPad' | Should -BeTrue
			(Invoke-TestPeer -Path '/api/init').Status | Should -Be 401
		}

		It '許可済みの端末から、ほかの端末を許可できるが、Tailscaleの設定は変えられないこと' {
			Invoke-TestPeer | Out-Null
			Set-WebRemoteDevice -Id 'nPad' -Right 'all' | Should -BeTrue
			Invoke-TestPeer -Address '100.64.0.3' | Out-Null
			$state = (Invoke-TestPeer -Path '/api/remote').Data
			$state.canChange | Should -BeFalse
			$state.urls | Should -BeNullOrEmpty
			(Invoke-TestPeer -Path '/api/remote/device' -Method 'POST' -Body '{"id":"nOther","video":true}').Status | Should -Be 200
			(Invoke-TestPeer -Address '100.64.0.3').Status | Should -Be 200
			(Invoke-TestPeer -Path '/api/remote' -Method 'POST' -Body '{"enable":false}').Status | Should -Be 403
		}

		It '待っていない端末は、許可できないこと' {
			Set-WebRemoteDevice -Id 'nPad' -Right 'all' | Should -BeFalse
			Set-WebRemoteDevice -Id '' -Right 'all' | Should -BeFalse
		}

		It '許可していない端末は、合言葉を知っていても開けないこと' {
			(Invoke-TestPeer -Headers @{ Cookie = 'tverrec_remote={0}' -f $script:webRemoteToken }).Status | Should -Be 401
			(Invoke-TestPeer -Path ('/?token={0}' -f $script:webRemoteToken)).HasCookie | Should -BeFalse
		}

		It 'どの端末か分からないときは、待つ端末に入れず、開けないこと' {
			$page = Invoke-TestPeer -Address '100.64.0.9'
			$page.Status | Should -Be 401
			$page.Text | Should -Match ([Regex]::Escape($script:msg.WebRemoteUnknown.Substring(0, 10)))
			(Get-WebRemoteDeviceList).pending | Should -BeNullOrEmpty
		}

		It '秘密のパスを通らずに、許可した端末のふりをした要求は、開けないこと(<Name>)' -ForEach @(
			@{ Name = '中継' ; UseGui = $false }
			@{ Name = 'GUI' ; UseGui = $true }
		) {
			Invoke-TestPeer | Out-Null
			Set-WebRemoteDevice -Id 'nPad' -Right 'all' | Should -BeTrue
			$headers = @{ 'X-Forwarded-For' = '100.64.0.2' ; 'X-TVerRec-Peer' = '100.64.0.2' ; 'Tailscale-User-Login' = 'a@example.com' }
			if (!$UseGui) { $headers.Host = 'mini.example.ts.net' }
			(Invoke-TestHttp -Port $(if ($UseGui) { $script:tsGui.Port } else { $script:tsPort }) -Path '/api/init' -Headers $headers).Status | Should -Be 401
		}

		It '許可した端末からでも、<Name>は、断ること' -ForEach @(
			@{ Name = 'インターネットへの公開を通った要求' ; Add = @{ 'Tailscale-Funnel-Request' = '?1' } }
			@{ Name = '別のサイトからの要求' ; Add = @{ Origin = 'https://evil.example' } }
			@{ Name = '別のサイトに埋め込まれた要求' ; Add = @{ 'Sec-Fetch-Site' = 'cross-site' } }
		) {
			Invoke-TestPeer | Out-Null
			Set-WebRemoteDevice -Id 'nPad' -Right 'all' | Should -BeTrue
			(Invoke-TestPeer -Path '/api/init' -Headers $Add).Status | Should -Be 403
		}
	}

	Context '端末ごとに選ぶ許可' {
		BeforeEach {
			(Enable-WebRemote).Count | Should -Be 0
			$script:tsMcp = @{ Path = '/mcp' ; Method = 'POST' ; Body = '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' }
			$script:tsVideoPaths = '/api/init', '/api/videos', '/api/videos/list', '/api/videos/details', '/api/videos/search?text=a', '/api/videos/detail?id=a', '/api/videos/watch'
			# このPCの画面から、許可することを決める
			function script:Set-TestRight {
				Param ([String]$Body)
				return (Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/remote/device' -Method 'POST' -Body $Body -Headers $script:tsLocal)
			}
		}

		It 'AI専用の窓口につなぎに来た端末は、AIの印を付けて待たせ、あとで画面を開いても、印を残すこと' {
			$answer = Invoke-TestPeer @script:tsMcp
			$answer.Status | Should -Be 403
			$answer.Data.error.message | Should -Match 'ipad'
			Invoke-TestPeer | Out-Null
			$pending = @((Get-WebRemoteDeviceList).pending)
			$pending.Count | Should -Be 1
			$pending[0].ai | Should -BeTrue
		}

		It '「AIとつなぐ」だけの端末は、AI専用の窓口だけを使えて、画面・操作・ファイルには届かないこと' {
			Invoke-TestPeer @script:tsMcp | Out-Null
			(Set-TestRight -Body '{"id":"nPad","ai":true}').Data.devices[0].ai | Should -BeTrue
			(Invoke-TestPeer @script:tsMcp).Data.result.tools.Count | Should -Be 34
			$page = Invoke-TestPeer
			$page.Status | Should -Be 401
			$page.Text | Should -Match '「AIとつなぐ」だけ'
			foreach ($path in $script:tsVideoPaths + '/api/state', '/api/file?name=user_setting', '/api/remote') { (Invoke-TestPeer -Path $path).Status | Should -Be 401 -Because $path }
			(Invoke-TestPeer -Path '/api/remote/device' -Method 'POST' -Body '{"id":"nPad","all":true}').Status | Should -Be 401
			(Get-WebRemoteDeviceList).pending | Should -BeNullOrEmpty
		}

		It '「番組を見る」だけの端末は、番組を見るための要求だけが通ること' {
			Mock Get-WebVideoState { @{ version = '' } }
			$script:watchFilePath = Join-Path $TestDrive 'watch.json'
			$script:chapterFilePath = Join-Path $TestDrive 'chapters.tsv'
			$script:highlightFilePath = Join-Path $TestDrive 'highlights.tsv'
			$script:watchListFilePath = Join-Path $TestDrive 'watch_list.json'
			$script:translationDir = Join-Path $TestDrive 'translations'
			Invoke-TestPeer | Out-Null
			(Set-TestRight -Body '{"id":"nPad","video":true}').Status | Should -Be 200
			(Invoke-TestPeer).Status | Should -Be 200
			$init = (Invoke-TestPeer -Path '/api/init').Data
			$init.videoOnly | Should -BeTrue
			$init.canRemote | Should -BeFalse
			# 一覧がまだないときの /api/videos/list は、404
			foreach ($path in $script:tsVideoPaths) { (Invoke-TestPeer -Path $path).Status | Should -BeIn 200, 404 -Because $path }
			(Invoke-TestPeer -Path '/api/video/0123456789abcdef').Status | Should -Be 404
			(Invoke-TestPeer -Path '/api/videos/watch' -Method 'POST').Status | Should -Not -Be 403
			foreach ($name in 'chapters', 'highlights', 'playlist') { (Invoke-TestPeer -Path ('/api/videos/{0}/clear' -f $name) -Method 'POST').Status | Should -Be 403 }
			(Invoke-TestPeer -Path '/api/videos/playlist').Status | Should -Be 200
			(Invoke-TestPeer -Path '/api/videos/subtitles').Status | Should -Be 404
			(Invoke-TestPeer -Path '/api/videos/now' -Method 'POST').Status | Should -Be 400
			(Invoke-TestPeer @script:tsMcp).Status | Should -Be 403
		}

		It '「番組を見る」だけの端末からは、ソースにあるほかの要求が、すべて断られること' {
			Invoke-TestPeer | Out-Null
			(Set-TestRight -Body '{"id":"nPad","video":true}').Status | Should -Be 200
			$source = [System.IO.File]::ReadAllText((Join-Path $script:repoRoot 'src/gui/gui_web_server_functions.ps1'))
			$routes = @([Regex]::Matches($source, "(?m)^\t\t'(GET|POST) (/api/[a-z/]+)' \{").Where({ $_.Groups[2].Value -notmatch '\A/api/(init|videos.*)\z' }))
			$routes.Count | Should -BeGreaterThan 25
			foreach ($route in $routes) { (Invoke-TestPeer -Path $route.Groups[2].Value -Method $route.Groups[1].Value).Status | Should -Be 403 -Because $route.Value }
			$script:webExitRequested | Should -BeFalse
		}

		It '「番組を見る」だけの端末からは、一覧を最初から作り直せないこと' {
			Mock Get-WebVideoState { @{ rebuild = [Boolean]$Rebuild } }
			Invoke-TestPeer | Out-Null
			(Set-TestRight -Body '{"id":"nPad","video":true}').Status | Should -Be 200
			(Invoke-TestPeer -Path '/api/videos?rebuild=1').Data.rebuild | Should -BeFalse
			(Set-TestRight -Body '{"id":"nPad","all":true}').Status | Should -Be 200
			(Invoke-TestPeer -Path '/api/videos?rebuild=1').Data.rebuild | Should -BeTrue
		}

		It '「番組を見る」だけの端末には、保存先の場所を渡さないこと' {
			Mock Get-WebVideoState { @{ withRoot = [Boolean]$WithRoot } }
			Invoke-TestPeer | Out-Null
			(Set-TestRight -Body '{"id":"nPad","video":true}').Status | Should -Be 200
			(Invoke-TestPeer -Path '/api/videos').Data.withRoot | Should -BeFalse
			(Set-TestRight -Body '{"id":"nPad","all":true}').Status | Should -Be 200
			(Invoke-TestPeer -Path '/api/videos').Data.withRoot | Should -BeTrue
		}

		It '許可したあとも変えられて、すぐに反映され、許可した日は変わらないこと' {
			Invoke-TestPeer @script:tsMcp | Out-Null
			(Set-TestRight -Body '{"id":"nPad","ai":true}').Status | Should -Be 200
			$script:webRemoteSaved.Devices[0].added = '2026-01-02'
			$device = (Set-TestRight -Body '{"id":"nPad","ai":true,"video":true}').Data.devices[0]
			$device.added | Should -Be '2026-01-02'
			(Invoke-TestPeer -Path '/api/init').Status | Should -Be 200
			(Invoke-TestPeer -Path '/api/state').Status | Should -Be 403
			(Invoke-TestPeer @script:tsMcp).Status | Should -Be 200
			# 「操作と設定」は番組を見ることを含み、AIとつなぐことは含まない
			$device = (Set-TestRight -Body '{"id":"nPad","all":true}').Data.devices[0]
			$device.video, $device.ai, $device.all | Should -Be @($true, $false, $true)
			(Invoke-TestPeer -Path '/api/state').Status | Should -Be 200
			(Invoke-TestPeer @script:tsMcp).Status | Should -Be 403
			# 何も選ばなければ、取り消し
			(Set-TestRight -Body '{"id":"nPad"}').Data.devices | Should -BeNullOrEmpty
			(Invoke-TestPeer -Path '/api/init').Status | Should -Be 401
		}

		It '保存した記録では、「操作と設定」のない端末を別の項目に分け、読み直しても、許可が変わらないこと' {
			Invoke-TestPeer | Out-Null
			Invoke-TestPeer -Address '100.64.0.3' | Out-Null
			Set-WebRemoteDevice -Id 'nPad' -Right 'video', 'ai' | Should -BeTrue
			Set-WebRemoteDevice -Id 'nOther' -Right 'all' | Should -BeTrue
			$data = [System.IO.File]::ReadAllText((Get-WebRemoteSavedPath)) | ConvertFrom-Json
			$data.devices.id | Should -Be 'nOther'
			$data.limitedDevices.id | Should -Be 'nPad'
			$script:webRemoteSaved = Get-WebRemoteSaved
			(Invoke-TestPeer -Path '/api/init').Data.videoOnly | Should -BeTrue
			(Invoke-TestPeer @script:tsMcp).Status | Should -Be 200
			(Invoke-TestPeer -Path '/api/state').Status | Should -Be 403
			(Invoke-TestPeer -Path '/api/state' -Address '100.64.0.3').Status | Should -Be 200
		}

		It '「操作と設定」を許可した端末にも、認証情報を隠して送り、そのまま保存しても、認証情報が変わらないこと' {
			Mock Update-WebSetting {}
			$script:webUserSettingFile = Join-Path $TestDrive 'user_setting.ps1'
			$setting = "`$script:myPlatformUID = 'uid-SECRET-1'`n`$script:myPlatformToken = if (`$IsMacOS) { 'token-SECRET-2' } else { 'token-SECRET-3' }`n#`$script:myMemberSID = 'sid-SECRET-4'`n`$script:loopIntervalMin = 60`n"
			[System.IO.File]::WriteAllText($script:webUserSettingFile, $setting)
			Invoke-TestPeer | Out-Null
			(Set-TestRight -Body '{"id":"nPad","all":true}').Status | Should -Be 200
			$local = (Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/file?name=btnUserSettingOpen' -Headers $script:tsLocal).Data
			$local.text | Should -Be $setting
			$file = (Invoke-TestPeer -Path '/api/file?name=btnUserSettingOpen').Data
			$file.text | Should -Not -MatchExactly 'SECRET'
			$file.text | Should -Match 'loopIntervalMin = 60'
			(Invoke-TestPeer -Path '/api/settings').Text | Should -Not -MatchExactly 'SECRET'
			# 実行ログに紛れたとき
			$script:myPlatformToken = 'token-SECRET-2'
			try {
				Mock Get-WebStateData { @{ logs = @(@{ m = 'x token-SECRET-2 y' }) } }
				(Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/state' -Headers $script:tsLocal).Text | Should -Match 'SECRET'
				(Invoke-TestPeer -Path '/api/state').Text | Should -Match 'x \*\*\* y'
			} finally { Remove-Variable -Scope Script -Name 'myPlatformToken' }
			# 隠したまま、ほかの行だけを変えて保存する
			$body = @{ name = 'btnUserSettingOpen' ; stamp = $file.stamp ; text = $file.text.Replace('loopIntervalMin = 60', 'loopIntervalMin = 90') } | ConvertTo-Json
			(Invoke-TestPeer -Path '/api/file' -Method 'POST' -Body $body).Status | Should -Be 200
			[System.IO.File]::ReadAllText($script:webUserSettingFile) | Should -Be $setting.Replace('loopIntervalMin = 60', 'loopIntervalMin = 90')
			# 戻せない印があれば、保存しない
			$body = @{ name = 'btnUserSettingOpen' ; stamp = $file.stamp ; text = "`$script:myPlatformUID = '*hidden-000000000000*'" } | ConvertTo-Json
			(Invoke-TestPeer -Path '/api/file' -Method 'POST' -Body $body).Status | Should -Be 409
			(Invoke-TestPeer -Path '/api/settings' -Method 'POST' -Body '{"values":{"myPlatformUID":"*hidden-000000000000*"}}').Status | Should -Be 409
			[System.IO.File]::ReadAllText($script:webUserSettingFile) | Should -Match 'uid-SECRET-1'
			# 印の一部だけを消したとき(残った文字を、認証情報として保存しない)
			$mark = [Regex]::Match($file.text, '\*hidden-[0-9a-f]{12}\*').Value
			foreach ($broken in $mark.Substring(0, $mark.Length - 1), $mark.Substring(1), $mark.Substring(0, 12), ($mark.Substring(3) + 'x')) {
				$answer = Invoke-TestPeer -Path '/api/settings' -Method 'POST' -Body (@{ values = @{ myPlatformUID = $broken } } | ConvertTo-Json)
				$answer.Status | Should -Be 409
				$answer.Data.error | Should -Be $script:msg.WebSecretBroken
				$body = @{ name = 'btnUserSettingOpen' ; stamp = $file.stamp ; text = $file.text.Replace($mark, $broken) } | ConvertTo-Json
				(Invoke-TestPeer -Path '/api/file' -Method 'POST' -Body $body).Status | Should -Be 409
			}
			[System.IO.File]::ReadAllText($script:webUserSettingFile) | Should -Match 'uid-SECRET-1'
			# 印を全部消して、新しい値を入れたときは、その値で保存する
			(Invoke-TestPeer -Path '/api/settings' -Method 'POST' -Body '{"values":{"myPlatformUID":"uid-NEW-9"}}').Status | Should -Be 200
			[System.IO.File]::ReadAllText($script:webUserSettingFile) | Should -Match 'uid-NEW-9'
			(Invoke-TestPeer -Path '/api/settings' -Method 'POST' -Body '{"values":{"myPlatformUID":"uid-SECRET-1"}}').Status | Should -Be 200
			# 設定画面でも、隠した値のまま保存すると、元の値が残る
			$items = (Invoke-TestPeer -Path '/api/settings').Data.items
			$values = @{}
			foreach ($item in $items) { $values[$item.name] = $item.value }
			$values.myPlatformUID | Should -Match '\A\*hidden-'
			(Invoke-TestPeer -Path '/api/settings' -Method 'POST' -Body (@{ values = $values } | ConvertTo-Json)).Status | Should -Be 200
			$after = [System.IO.File]::ReadAllText($script:webUserSettingFile)
			$after | Should -Match 'uid-SECRET-1'
			$after | Should -Match 'token-SECRET-3'
			$after | Should -Not -Match '\*hidden-'
		}

		It 'つなぎ方には、ほかの端末ではURLだけを、このPCでは設定も返すこと' {
			$local = (Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/mcp' -Headers $script:tsLocal).Data
			$local.url | Should -Be 'https://mini.example.ts.net/mcp'
			($local.config | ConvertFrom-Json).mcpServers.tverrec.args[-1] | Should -Be (Join-Path $script:scriptRoot 'gui/mcp_bridge.ps1')
			Invoke-TestPeer | Out-Null
			Set-WebRemoteDevice -Id 'nPad' -Right 'all' | Should -BeTrue
			$remote = (Invoke-TestPeer -Path '/api/mcp').Data
			$remote.url | Should -Be 'https://mini.example.ts.net/mcp'
			$remote.config | Should -BeNullOrEmpty
			$remote.command | Should -BeNullOrEmpty
			$remote.basic.url | Should -Be 'https://mini.example.ts.net/mcp/basic'
			$remote.basic.config | Should -BeNullOrEmpty
			$remote.basic.command | Should -BeNullOrEmpty
		}

		It 'ほかの端末のAIごとに、URLを入れた設定を返すこと' {
			$url = 'https://mini.example.ts.net/mcp'
			$messages = Get-Content -Path (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json
			$remotes = (Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/mcp' -Headers $script:tsLocal).Data.remotes
			foreach ($item in $remotes) {
				# Claudeのデスクトップアプリには、設定する内容の代わりに、配布ファイルを渡す
				if ($item.id -eq 'Claude') { $item.text | Should -BeNullOrEmpty } else { $item.text | Should -Match ('{0}("|\s|\z)' -f [Regex]::Escape($url)) -Because $item.id }
				foreach ($lang in 'ja-JP', 'en-US') { foreach ($key in 'McpAi', 'McpHint') { $messages.$lang.($key + $item.id) | Should -Not -BeNullOrEmpty -Because $item.id } }
			}
			$mac = ($remotes.Where({ $_.id -eq 'ClaudeMac' })[0].text | ConvertFrom-Json).mcpServers.tverrec
			$mac.command | Should -Be '/bin/zsh'
			$mac.args | Should -Be @('-lc', ('export PATH=$PATH:/opt/homebrew/bin:/usr/local/bin; exec npx -y mcp-remote@0.1.38 {0}' -f $url))
			$windows = ($remotes.Where({ $_.id -eq 'ClaudeWindows' })[0].text | ConvertFrom-Json).mcpServers.tverrec
			$windows.command | Should -Be 'cmd'
			$windows.args | Should -Be @('/c', 'npx', '-y', 'mcp-remote@0.1.38', $url)
			$remotes.Where({ $_.id -eq 'GrokBuild' })[0].text | Should -Be ('grok mcp add --transport http tverrec {0}' -f $url)
			($remotes.Where({ $_.id -eq 'LmStudio' })[0].text | ConvertFrom-Json).mcpServers.tverrec.url | Should -Be $url
			$basic = (Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/mcp' -Headers $script:tsLocal).Data.basic.remotes
			$basic.id | Should -Be $remotes.id
			foreach ($item in $basic.Where({ $_.id -ne 'Claude' })) { $item.text | Should -Match ('{0}/basic("|\s|\z)' -f [Regex]::Escape($url)) -Because $item.id }
		}

		It 'Claude用の配布ファイルに、ほかの端末ではURLを、このPCではコマンドを入れること' {
			$readConfig = {
				Param ($Response)
				$Response.Status | Should -Be 200
				$Response.Headers['Content-Disposition'] | Should -Be 'attachment; filename="TVerRec.mcpb"'
				$zip = [System.IO.Compression.ZipArchive]::new([System.IO.MemoryStream]::new([Byte[]]$Response.Bytes))
				try { return ([System.IO.StreamReader]::new($zip.GetEntry('config.json').Open()).ReadToEnd() | ConvertFrom-Json) } finally { $zip.Dispose() }
			}
			$request = @{ Method = 'GET' ; Path = '/api/mcp/bundle' ; Query = @{} ; Host = 'mini.example.ts.net' ; Origin = '' ; FetchSite = '' ; ClientHeader = '' ; Token = '' ; Authorization = '' ; BodyTooLarge = $false ; RemoteHost = 'mini.example.ts.net' ; Peer = '100.64.0.2' ; IsFunnel = $false }
			Mock Test-WebRequestAllowed { $true }
			Mock Test-WebRequestAuthorized { $true }
			Mock Test-WebRemoteDevice { $true }
			(& $readConfig (Invoke-WebRequestHandler -Request ([PSCustomObject]$request))).url | Should -Be 'https://mini.example.ts.net/mcp'
			$request.Query = @{ tools = 'basic' }
			(& $readConfig (Invoke-WebRequestHandler -Request ([PSCustomObject]$request))).url | Should -Be 'https://mini.example.ts.net/mcp/basic'
			# このPCで使うファイルには、フォルダの場所が入るので、ほかの端末には渡さない
			$request.Query = @{ for = 'local' }
			(Invoke-WebRequestHandler -Request ([PSCustomObject]$request)).Status | Should -Be 403
			$request.RemoteHost = ''
			$request.Peer = ''
			$local = & $readConfig (Invoke-WebRequestHandler -Request ([PSCustomObject]$request))
			$local.args[-1] | Should -Be (Join-Path $script:scriptRoot 'gui/mcp_bridge.ps1')
			$local.PSObject.Properties.Name | Should -Not -Contain 'url'
		}

		It 'Claude用の配布ファイルも、許可していない端末と、「番組を見る」だけの端末には渡さないこと' {
			(Invoke-TestPeer -Path '/api/mcp/bundle').Status | Should -Be 401
			Invoke-TestPeer | Out-Null
			Set-WebRemoteDevice -Id 'nPad' -Right 'video' | Should -BeTrue
			(Invoke-TestPeer -Path '/api/mcp/bundle').Status | Should -Be 403
		}

		It 'AIに設定したURLの最後の「/mcp」が抜けていたら、<Path>への要求に、直し方を返すこと' -ForEach @(
			@{ Path = '/' }
			@{ Path = '/mcp/' }
		) {
			$answer = Invoke-TestPeer -Path $Path -Method 'POST' -NoClientHeader
			$answer.Status | Should -Be 403
			$answer.Data.error.message | Should -Be $script:msg.McpPathMissing
			(Get-WebRemoteDeviceList).pending | Should -BeNullOrEmpty
		}
	}

	Context 'つないでいる端末とAIの表示' {
		BeforeEach {
			(Enable-WebRemote).Count | Should -Be 0
			function script:Get-TestConnection { return (Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/connections' -Headers $script:tsLocal).Data }
			function script:Get-TestCount { return (Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/state' -Headers $script:tsLocal).Data.connections }
		}

		It 'このPCの画面は数えず、許可を待っている端末は、つないでいる端末とは別に数えること' {
			(Get-TestCount).known | Should -Be 0
			(Get-TestConnection).connections | Should -BeNullOrEmpty
			Invoke-TestPeer | Out-Null
			$count = Get-TestCount
			$count.pending | Should -Be 1
			$count.known | Should -Be 0
			$data = Get-TestConnection
			$data.pending.name | Should -Be 'ipad'
			$data.connections | Should -BeNullOrEmpty
		}

		It '見ている番組と位置、一時停止を示し、見るのをやめたら、画面を開いているだけにすること' {
			Mock Get-WebVideoPath { if ($Id -eq '0123456789abcdef') { '/save/番組/番組 第1話.mp4' } else { '' } }
			Invoke-TestPeer | Out-Null
			Set-WebRemoteDevice -Id 'nPad' -Right 'video' | Should -BeTrue
			Invoke-TestPeer -Path '/api/videos/now' -Method 'POST' -Body '{"id":"0123456789abcdef","at":754}' | Out-Null
			$item = (Get-TestConnection).connections
			$item | Should -HaveCount 1
			$item.name | Should -Be 'ipad'
			$item.os | Should -Be 'iOS'
			$item.active | Should -BeTrue
			$item.title | Should -Be '番組 第1話'
			$item.position | Should -Be 754
			$item.paused | Should -BeFalse
			# 番組を送る要求では、位置を消さない
			Invoke-TestPeer -Path '/api/video/0123456789abcdef' | Out-Null
			(Get-TestConnection).connections.position | Should -Be 754
			Invoke-TestPeer -Path '/api/videos/now' -Method 'POST' -Body '{"id":"0123456789abcdef","at":760,"paused":true}' | Out-Null
			(Get-TestConnection).connections.paused | Should -BeTrue
			# 一覧にない番組の番号では、見ている番組を変えない
			Invoke-TestPeer -Path '/api/video/ffffffffffffffff' | Out-Null
			(Get-TestConnection).connections.title | Should -Be '番組 第1話'
			$script:webConnections['screen:nPad'].VideoAt = [DateTime]::UtcNow.AddSeconds(-71)
			$item = (Get-TestConnection).connections
			$item.active | Should -BeTrue
			$item.title | Should -Be ''
			(Get-TestCount).active | Should -Be 1
		}

		It '要求が届かなくなったら、最近つないだ端末にして、24時間で消すこと。またつないだら、つなぎ始めた時刻を改めること' {
			Invoke-TestPeer | Out-Null
			Set-WebRemoteDevice -Id 'nPad' -Right 'video' | Should -BeTrue
			Invoke-TestPeer -Path '/api/videos' | Out-Null
			$entry = $script:webConnections['screen:nPad']
			$entry.Since = [DateTime]::UtcNow.AddHours(-1)
			Invoke-TestPeer -Path '/api/videos' | Out-Null
			(Get-TestConnection).connections.forSec | Should -BeGreaterThan 3500
			$entry.Seen = [DateTime]::UtcNow.AddSeconds(-71)
			(Get-TestConnection).connections.active | Should -BeFalse
			$count = Get-TestCount
			$count.active | Should -Be 0
			$count.known | Should -Be 1
			Invoke-TestPeer -Path '/api/videos' | Out-Null
			(Get-TestConnection).connections.forSec | Should -BeLessThan 60
			$entry.Seen = [DateTime]::UtcNow.AddHours(-25)
			(Get-TestCount).known | Should -Be 0
			$script:webConnections.Count | Should -Be 0
		}

		It '2台でつなぐと、どの画面から見ても、一覧と同じ2と数え、自分の端末にだけ印を付けること' {
			foreach ($address in '100.64.0.2', '100.64.0.3') { Invoke-TestPeer -Address $address | Out-Null }
			foreach ($id in 'nPad', 'nOther') { Set-WebRemoteDevice -Id $id -Right 'all' | Should -BeTrue }
			Invoke-TestPeer -Path '/api/state' | Out-Null
			(Invoke-TestPeer -Path '/api/state' -Address '100.64.0.3').Data.connections.active | Should -Be 2
			(Invoke-TestPeer -Path '/api/state').Data.connections.active | Should -Be 2
			(Get-TestCount).active | Should -Be 2
			$items = (Invoke-TestPeer -Path '/api/connections').Data.connections
			$items | Should -HaveCount 2
			$items.Where({ $_.self }).name | Should -Be 'ipad'
			(Get-TestConnection).connections.self | Should -Not -Contain $true
		}

		It '「番組を見る」だけの端末には、ほかの端末の様子を見せないこと' {
			Invoke-TestPeer | Out-Null
			Set-WebRemoteDevice -Id 'nPad' -Right 'video' | Should -BeTrue
			(Invoke-TestPeer -Path '/api/connections').Status | Should -Be 403
		}

		It 'AIは、名乗った名前と最後の操作を示し、画面とは分けて、操作から5分はつないでいるものとすること' {
			Invoke-TestPeer -Path '/mcp' -Method 'POST' -Body '{"jsonrpc":"2.0","id":1,"method":"ping"}' | Out-Null
			(Get-TestConnection).connections | Should -BeNullOrEmpty -Because '許可していないAIは、つないでいることにしない'
			Set-WebRemoteDevice -Id 'nPad' -Right 'ai' | Should -BeTrue
			Invoke-TestPeer -Path '/mcp' -Method 'POST' -Body '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","clientInfo":{"name":"claude\u0007-ai","version":"1"}}}' | Out-Null
			$item = (Get-TestConnection).connections
			$item.kind | Should -Be 'ai'
			$item.name | Should -Be 'ipad'
			$item.app | Should -Be 'claude-ai'
			$item.tool | Should -Be ''
			Invoke-TestPeer -Path '/mcp' -Method 'POST' -Body '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"list_keywords","arguments":{}}}' | Out-Null
			Invoke-TestPeer -Path '/mcp' -Method 'POST' -Body '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"no_such_tool"}}' | Out-Null
			$item = (Get-TestConnection).connections
			$item.tool | Should -Be $script:msg.McpKeywordsTitle
			$item.app | Should -Be 'claude-ai'
			$script:webConnections['ai:nPad'].Seen = [DateTime]::UtcNow.AddSeconds(-290)
			(Get-TestCount).active | Should -Be 1
			$script:webConnections['ai:nPad'].Seen = [DateTime]::UtcNow.AddSeconds(-310)
			(Get-TestCount).active | Should -Be 0
		}

		It 'このPCのAIは、このPCの印を付けること' {
			$headers = @{ Authorization = 'Bearer {0}' -f $script:webToken }
			Invoke-TestHttp -Port $script:tsGui.Port -Path '/mcp' -Method 'POST' -Headers $headers -Body '{"jsonrpc":"2.0","id":1,"method":"ping"}' | Out-Null
			$item = (Get-TestConnection).connections
			$item.local | Should -BeTrue
			$item.name | Should -Be ''
		}

		It '控えが上限を超えたら、最後に届いたのが古いものから消すこと' {
			Mock Get-WebRemoteDevice { @{ id = $Address ; name = $Address ; os = '' } }
			foreach ($i in 1..$script:webConnectionMax) { Add-WebConnection -Kind screen -Address ('100.64.1.{0}' -f $i) }
			$script:webConnections['screen:100.64.1.7'].Seen = [DateTime]::UtcNow.AddSeconds(-30)
			Add-WebConnection -Kind screen -Address '100.64.2.1'
			$script:webConnections.Count | Should -Be $script:webConnectionMax
			$script:webConnections.ContainsKey('screen:100.64.1.7') | Should -BeFalse
			$script:webConnections.ContainsKey('screen:100.64.2.1') | Should -BeTrue
		}
	}

	Context '操作の記録' {
		BeforeEach {
			(Enable-WebRemote).Count | Should -Be 0
			$script:logDir = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
			New-Item -ItemType Directory -Path $script:logDir | Out-Null
			$script:myMemberSID = 'SECRET-SID-123'
			function script:Get-TestActivity { Param ([String]$Query = '') return @((Invoke-TestHttp -Port $script:tsGui.Port -Path ('/api/activity{0}' -f $Query) -Headers $script:tsLocal).Data.items) }
			function script:Set-TestDevice { Param ([String]$Right) $script:webRemotePending['nPad'] = @{ Device = @{ id = 'nPad' ; name = 'ipad' ; os = 'iOS' ; ai = $false } ; Seen = [DateTime]::UtcNow } ; Set-WebRemoteDevice -Id 'nPad' -Right $Right | Should -BeTrue }
			function script:Get-TestActivityText { return (@(Get-ChildItem -LiteralPath $script:logDir -Filter '*.jsonl').ForEach({ [System.IO.File]::ReadAllText($_.FullName) }) -join '') }
			function script:Invoke-TestAi { Param ([String]$Name, [String]$Arguments = '{}') Invoke-TestPeer -Path '/mcp' -Method 'POST' -Body ('{{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{{"name":"{0}","arguments":{1}}}}}' -f $Name, $Arguments) | Out-Null }
		}
		AfterEach { $script:logDir = '' ; $script:myMemberSID = '' }

		It '許可していない端末がつなごうとしたことを、同じ端末は続けて記録しないこと' {
			foreach ($i in 1..3) { Invoke-TestPeer | Out-Null }
			$items = Get-TestActivity
			$items | Should -HaveCount 1
			$items[0].result | Should -Be 'blocked'
			$items[0].name | Should -Be 'ipad'
			$items[0].count | Should -Be 1
		}

		It '許可した端末の、画面を開いたこと、見た番組、変更した操作を、結果と一緒に新しい順で返すこと' {
			Mock Get-WebVideoPath { if ($Id -eq '0123456789abcdef') { '/save/番組/番組 第1話.mp4' } else { '' } }
			Mock Start-WebJob { 'busy' }
			Set-TestDevice -Right 'all'
			foreach ($at in 1..3) { Invoke-TestPeer -Path '/api/videos/now' -Method 'POST' -Body ('{{"id":"0123456789abcdef","at":{0}}}' -f $at) | Out-Null }
			Invoke-TestPeer -Path '/api/state' | Out-Null
			Invoke-TestPeer -Path '/api/run' -Method 'POST' -Body '{"name":"btnBulk"}' | Out-Null
			$items = Get-TestActivity
			$items.action | Should -Be @('run', 'watch', 'open')
			$items[0].target | Should -Be '一括ダウンロード'
			$items[0].result | Should -Be 'failed'
			$items[0].change | Should -BeTrue
			$items[1].target | Should -Be '番組 第1話'
			(Get-TestActivity -Query '?filter=change').action | Should -Be 'run'
			(Get-TestActivity -Query '?filter=ai') | Should -BeNullOrEmpty
			(Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/state' -Headers $script:tsLocal).Data.connections.logged | Should -BeTrue
		}

		It 'このPCのブラウザーの操作は、記録しないこと' {
			Mock Start-WebJob { 'started' }
			Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/run' -Method 'POST' -Headers $script:tsLocal -Body '{"name":"btnBulk"}' | Out-Null
			Get-TestActivityText | Should -Be ''
		}

		It '設定は、変えた項目の名前だけを残し、値や認証情報は残さないこと' {
			Set-TestDevice -Right 'all'
			Mock Get-WebSettingSchema { @{ items = @(@{ name = 'rateLimit' ; value = '0' }, @{ name = 'myMemberSID' ; value = 'SECRET-SID-123' }, @{ name = 'ytdlOption' ; value = 'same' }) } }
			Mock Save-WebUserSetting { '' }
			Mock Update-WebSetting { }
			Invoke-TestPeer -Path '/api/settings' -Method 'POST' -Body '{"values":{"rateLimit":"VALUE-987","myMemberSID":"NEW-SECRET-9","ytdlOption":"same"}}' | Out-Null
			$item = @(Get-TestActivity).Where({ $_.action -eq 'setting' })[0]
			$item.target | Should -Be ('{0}, {1}' -f $script:msg.rateLimitHeader, $script:msg.myMemberSIDHeader)
			Get-TestActivityText | Should -Not -Match 'SECRET|VALUE-987'
		}

		It '入力されたURLは、「?」より後ろと、利用者の名前やパスワードを残さないこと' {
			(Get-WebActivityNote -Route 'POST /api/input' -Body @{ text = "https://tver.jp/episodes/ep1?x=SECRET1`nhttps://me:SECRET2@example.com/a SECRET3" }).Target | Should -Be 'https://tver.jp/episodes/ep1'
			(Get-WebActivityNote -Route 'POST /api/input' -Body @{ text = '' }).Action | Should -Be 'inputEnd'
		}

		It 'AIの操作を、名乗った名前と対象を付けて記録し、続けた同じ操作は1件にまとめること' {
			Set-TestDevice -Right 'ai'
			Invoke-TestPeer -Path '/mcp' -Method 'POST' -Body '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","clientInfo":{"name":"Claude","version":"1"}}}' | Out-Null
			Mock Invoke-WebMcpTool { New-WebMcpToolResult -Data $(if ($Name -eq 'save_video') { [Ordered]@{ result = 'accepted' ; title = '番組A 第1話' } } else { 'だめ' }) -IsError:($Name -ne 'save_video') }
			foreach ($i in 1..3) { Invoke-TestAi -Name 'search_subtitles' -Arguments '{"query":"犯人 SECRET-SID-123"}' }
			Invoke-TestAi -Name 'save_video' -Arguments '{"episode":"ep123"}'
			Invoke-TestAi -Name 'propose_settings' -Arguments '{"changes":[{"name":"rateLimit","value":"VALUE-987"},{"name":"no_such","value":"x"}],"reason":"REASON-1"}'
			$items = Get-TestActivity
			$items | Should -HaveCount 3
			$items[0].target | Should -Be $script:msg.rateLimitHeader
			$items[1].tool | Should -Be $script:msg.McpSaveTitle
			$items[1].target | Should -Be '番組A 第1話'
			$items[1].change | Should -BeTrue
			$items[1].app | Should -Be 'Claude'
			$items[2].count | Should -Be 3
			$items[2].target | Should -Be '犯人 ***'
			$items[2].result | Should -Be 'failed'
			$items[2].change | Should -BeFalse
			Get-TestActivityText | Should -Not -Match 'SECRET|VALUE-987|REASON-1|no_such'
		}

		It '「番組を見る」だけの端末と、AIには、記録を見せないこと' {
			Set-TestDevice -Right 'video'
			(Invoke-TestPeer -Path '/api/activity').Status | Should -Be 403
			@(Get-WebMcpTool).ForEach({ $_.name }) -match 'activity|record|log' | Should -BeNullOrEmpty
		}

		It '100件ずつ、日付をまたいで、抜けも重なりもなく続きを読めること。壊れた行は飛ばすこと' {
			$machine = [Environment]::MachineName -replace '[^\p{L}\p{N}._-]', '_'
			foreach ($day in 1, 2) {
				$lines = foreach ($i in 1..80) { '{{"at":"2027-01-0{0} 01:00:{1:00}","kind":"ai","name":"","os":"","local":true,"app":"A","action":"tool:search_tver","target":"{0}-{2}","result":"ok","change":false}}' -f $day, ($i % 60), $i }
				[System.IO.File]::WriteAllText((Join-Path $script:logDir ('remote_{0}_2027010{1}.jsonl' -f $machine, $day)), (($lines + '{"at":"2027') -join "`n"))
			}
			[System.IO.File]::WriteAllText((Join-Path $script:logDir 'remote_otherpc_20270103.jsonl'), $lines[0])
			$first = Get-WebActivityData
			$first.items | Should -HaveCount 100
			$second = Get-WebActivityData -Before $first.next
			$second.next | Should -Be ''
			$targets = @($first.items.target) + @($second.items.target)
			$targets | Should -HaveCount 160
			@($targets | Sort-Object -Unique) | Should -HaveCount 160
			$targets[0] | Should -Be '2-80'
			$targets[-1] | Should -Be '1-1'
			$first.items[0].at | Should -Be ([DateTimeOffset]::new(2027, 1, 2, 1, 0, 20, [TimeSpan]::Zero).ToUnixTimeMilliseconds())
		}

		It '90日を過ぎた記録だけを消し、大きくなりすぎたら、その日は書き足さないこと' {
			$machine = [Environment]::MachineName -replace '[^\p{L}\p{N}._-]', '_'
			$name = { Param ($Days) 'remote_{0}_{1}.jsonl' -f $machine, [DateTime]::Now.AddDays(-$Days).ToString('yyyyMMdd') }
			foreach ($days in 91, 89) { [System.IO.File]::WriteAllText((Join-Path $script:logDir (& $name $days)), "x`n") }
			Add-WebActivity -Kind ai -Action 'tool:get_status'
			@((Get-ChildItem -LiteralPath $script:logDir).Name | Sort-Object) | Should -Be @(@((& $name 89), (& $name 0)) | Sort-Object)
			$path = Join-Path $script:logDir (& $name 0)
			$size = (Get-Item -LiteralPath $path).Length
			$script:webActivityMaxByte = $size
			try { Add-WebActivity -Kind ai -Action 'tool:get_status' } finally { $script:webActivityMaxByte = 5MB }
			(Get-Item -LiteralPath $path).Length | Should -Be $size
		}

		It '記録できなくても、操作は続けて、知らせるのは1回だけにすること' {
			$script:logDir = Join-Path $TestDrive 'no_such_folder'
			Add-WebActivity -Kind ai -Action 'tool:get_status' -WarningVariable warnings -WarningAction SilentlyContinue
			$warnings | Should -HaveCount 1
			Add-WebActivity -Kind ai -Action 'tool:get_status' -WarningVariable warnings -WarningAction SilentlyContinue
			$warnings | Should -BeNullOrEmpty
		}
	}
}

Describe '秘密のパスの取り除き方' -Skip:$IsWindows {
	It '<Path>は、<Expected>として扱うこと' -ForEach @(
		@{ Path = '/abc/api/x?q=1' ; Expected = '/api/x?q=1' ; Peer = $true }
		@{ Path = '/abc/' ; Expected = '/' ; Peer = $true }
		@{ Path = '/abc' ; Expected = '/' ; Peer = $true }
		@{ Path = '/abc?x=1' ; Expected = '/?x=1' ; Peer = $true }
		@{ Path = '/abc/abc/x' ; Expected = '/abc/x' ; Peer = $true }
		@{ Path = '/abcd/x' ; Expected = '/abcd/x' ; Peer = $false }
		@{ Path = '/ABC/x' ; Expected = '/ABC/x' ; Peer = $false }
		@{ Path = '/x' ; Expected = '/x' ; Peer = $false }
	) {
		$head = ConvertTo-WebRemoteHead -Head ("GET {0} HTTP/1.1`r`nHost: a`r`nX-Forwarded-For: 100.64.0.2`r`nX-TVerRec-Peer: fake`r`n`r`n" -f $Path) -TargetPort 1 -Gate 'g' -Secret 'abc'
		$head | Should -Match ('\AGET {0} HTTP/1\.1\r\n' -f [Regex]::Escape($Expected))
		$head | Should -Not -Match 'fake|X-Forwarded-For'
		($head -match "\r\nX-TVerRec-Peer: 100\.64\.0\.2\r\n") | Should -Be $Peer
	}

	It 'アドレスが<Name>なら、断ること' -ForEach @(
		@{ Name = 'ない' ; Add = '' }
		@{ Name = '2つある' ; Add = "X-Forwarded-For: 100.64.0.2`r`nX-Forwarded-For: 100.64.0.3`r`n" }
		@{ Name = '正しくない' ; Add = "X-Forwarded-For: --help`r`n" }
	) { ConvertTo-WebRemoteHead -Head ("GET /abc/ HTTP/1.1`r`nHost: a`r`n{0}`r`n" -f $Add) -TargetPort 1 -Gate 'g' -Secret 'abc' | Should -BeExactly '' }
}

#----------------------------------------------------------------------
# コンテナの中のTailscale
#----------------------------------------------------------------------
Describe 'コンテナの中のTailscale' -Skip:$IsWindows {
	BeforeEach {
		$script:guiRemoteHost = ''
		Initialize-WebGuiState
		New-TestTailscale
		[System.IO.File]::WriteAllText((Join-Path $script:tsDir 'tailscaled'), ("#!/bin/sh`necho `"`$*`" >> '{0}/service.txt'`nexec sleep 60`n" -f $script:tsDir))
		& chmod 755 (Join-Path $script:tsDir 'tailscaled')
		$script:webContainer = $true
		$script:containerDir = Join-Path $script:tsDir 'container-data'
		New-Item -ItemType Directory -Path $script:containerDir | Out-Null
		Mock Get-WebTailscalePath { $script:tsPath }
		$script:tsGui = Start-WebListener -Port 18900 -MaxTry 100
		$probe = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0) ; $probe.Start()
		$script:tsPort = $probe.LocalEndpoint.Port ; $probe.Stop()
		Start-WebRemote -Port $script:tsPort -TargetPort $script:tsGui.Port | Should -BeFalse
		$script:tsLocal = @{ Cookie = '{0}={1}' -f $script:webCookieName, $script:webToken }
		$script:tsOut = [System.Console]::Out
		$script:tsLog = [System.IO.StringWriter]::new()
		[System.Console]::SetOut($script:tsLog)
		# 待つ時刻を待たずに、続きを進める
		function script:Step-TestTailnet { $script:webTailnet.NextAt = [DateTime]::MinValue ; Update-WebTailnet ; return $script:webTailnet.Status }
	}
	AfterEach {
		[System.Console]::SetOut($script:tsOut)
		Stop-WebTailnet
		Stop-WebGui -Listener $script:tsGui.Listener
		$env:TVERREC_TAILSCALE = $null
	}

	It '画面のボタンで始め、ログインのURLを出し、ログインすると使えるようになり、やめると止めること' {
		[System.IO.File]::WriteAllText((Join-Path $script:tsDir 'status.json'), '{"BackendState":"NeedsLogin","AuthURL":""}')
		(Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/remote' -Headers $script:tsLocal).Data.status | Should -Be 'off'
		(Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/remote' -Method 'POST' -Body '{"enable":true}' -Headers $script:tsLocal).Data.status | Should -Be 'starting'
		Step-TestTailnet | Should -Be 'starting'
		$serviceId = $script:webTailnet.Service.Id
		Step-TestTailnet | Should -Be 'starting'
		$limit = [DateTime]::UtcNow.AddSeconds(10)
		while (((Step-TestTailnet) -ne 'login') -and ([DateTime]::UtcNow -lt $limit)) { Start-Sleep -Milliseconds 100 }
		$data = (Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/remote' -Headers $script:tsLocal).Data
		$data.status | Should -Be 'login'
		$data.link | Should -Be 'https://login.tailscale.com/a/abc'
		$login = $script:webTailnet.Login
		$login.HasExited | Should -BeFalse
		# 同じURLは、ログに1回だけ出す
		Step-TestTailnet | Should -Be 'login'
		([Regex]::Matches($script:tsLog.ToString(), 'login\.tailscale\.com')).Count | Should -Be 1

		[System.IO.File]::WriteAllText((Join-Path $script:tsDir 'status.json'), '{"BackendState":"Running","Self":{"DNSName":"Mini.example.ts.net."}}')
		Step-TestTailnet | Should -Be 'on'
		$script:webTailnet.Login | Should -BeNullOrEmpty
		(Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/remote' -Headers $script:tsLocal).Data.url | Should -Be 'https://mini.example.ts.net/'
		$script:tsLog.ToString() | Should -Match ([Regex]::Escape('https://mini.example.ts.net/?token={0}' -f $script:webToken))
		Test-Path -LiteralPath (Join-Path $script:containerDir 'remote.json') | Should -BeTrue
		# 偽のtailscaledが、引数を書き終わるまで待つ
		$servicePath = Join-Path $script:tsDir 'service.txt'
		$limit = [DateTime]::UtcNow.AddSeconds(10)
		while (!(Get-Content -LiteralPath $servicePath -Raw -ErrorAction SilentlyContinue) -and ([DateTime]::UtcNow -lt $limit)) { Start-Sleep -Milliseconds 50 }
		[System.IO.File]::ReadAllText($servicePath) | Should -Match ('--tun=userspace-networking --statedir={0}' -f [Regex]::Escape((Join-Path $script:containerDir 'tailscale')))
		@(Get-TestCall).Where({ $_ -notmatch '^1?\|--socket=' }).Count | Should -Be 0
		Test-WebTailnetWanted | Should -BeTrue

		# 期限が切れたら、もう一度ログインのURLを出す
		[System.IO.File]::WriteAllText((Join-Path $script:tsDir 'status.json'), '{"BackendState":"NeedsLogin","AuthURL":"https://login.tailscale.com/a/def"}')
		Step-TestTailnet | Should -Be 'login'
		# ログインした直後に、URLだけが先に消えても、ログインをやり直さない
		[System.IO.File]::WriteAllText((Join-Path $script:tsDir 'status.json'), '{"BackendState":"NeedsLogin","AuthURL":""}')
		Step-TestTailnet | Should -Be 'starting'
		$script:webTailnet.Login | Should -BeNullOrEmpty
		(Invoke-TestHttp -Port $script:tsGui.Port -Path '/api/remote' -Method 'POST' -Body '{"enable":false}' -Headers $script:tsLocal).Data.status | Should -Be 'off'
		$script:webTailnet | Should -BeNullOrEmpty
		{ [System.Diagnostics.Process]::GetProcessById($serviceId) } | Should -Throw
		Test-WebTailnetWanted | Should -BeFalse
	}

	It '状態が<State>のときは、<Expected>を出すこと' -ForEach @(
		@{ State = 'NeedsMachineAuth' ; File = '' ; Expected = 'approval' ; Link = '' }
		@{ State = 'Running' ; File = 'consent' ; Expected = 'consent' ; Link = 'https://login.tailscale.com/f/serve?node=abc' }
		@{ State = 'Running' ; File = 'denied' ; Expected = 'failed' ; Link = '' }
		@{ State = 'Starting' ; File = '' ; Expected = 'starting' ; Link = '' }
	) {
		if ($File) { New-Item -ItemType File -Path (Join-Path $script:tsDir $File) | Out-Null }
		[System.IO.File]::WriteAllText((Join-Path $script:tsDir 'status.json'), ('{{"BackendState":"{0}","Self":{{"DNSName":"mini.example.ts.net."}}}}' -f $State))
		Start-WebTailnet
		Step-TestTailnet | Should -Be 'starting'
		Step-TestTailnet | Should -Be $Expected
		$state = Get-WebRemoteState
		$state.link | Should -Be $Link
		$state.url | Should -Be ''
		$script:tsLog.ToString() | Should -Not -Match 'token='
	}

	It '環境変数が<Value>のときは、起動時に始めるかどうか: <Expected>' -ForEach @(
		@{ Value = '1' ; Expected = $true }
		@{ Value = 'true' ; Expected = $true }
		@{ Value = '0' ; Expected = $false }
		@{ Value = '' ; Expected = $false }
	) {
		$env:TVERREC_TAILSCALE = $Value
		Test-WebTailnetWanted | Should -Be $Expected
	}

	It 'ログに出したURLを開いた端末だけを許可し、合言葉が違えば許可しないこと。コンテナでなければ、合言葉では許可しないこと' {
		Start-WebTailnet
		Step-TestTailnet | Out-Null
		Step-TestTailnet | Should -Be 'on'
		$answer = Invoke-TestPeer
		$answer.Status | Should -Be 401
		$answer.Text | Should -Match 'docker compose logs'
		(Invoke-TestPeer -Path '/?token=wrong').Status | Should -Be 302
		(Invoke-TestPeer -Path ('/?token={0}' -f $script:webRemoteToken)).Status | Should -Be 302
		(Get-WebRemoteDeviceList).devices.Count | Should -Be 0
		$script:webContainer = $false
		(Invoke-TestPeer -Path ('/?token={0}' -f $script:webToken)).Status | Should -Be 302
		(Get-WebRemoteDeviceList).devices.Count | Should -Be 0
		$script:webContainer = $true
		(Invoke-TestPeer -Path ('/?token={0}' -f $script:webToken)).Status | Should -Be 302
		$devices = @((Get-WebRemoteDeviceList).devices)
		$devices.Count | Should -Be 1
		$devices[0].all | Should -BeTrue
		$devices[0].ai | Should -BeFalse
		(Invoke-TestPeer).Status | Should -Be 200
		# ほかの端末からは、「AIとつなぐ」も開けるが、コンテナの合言葉は渡さない
		$mcp = Invoke-TestPeer -Path '/api/mcp'
		$mcp.Data.url | Should -Be 'https://mini.example.ts.net/mcp'
		$mcp.Data.container | Should -BeFalse
		$mcp.Text | Should -Not -Match $script:webToken
		(Invoke-TestPeer -Path '/api/remote' -Method 'POST' -Body '{"enable":false}').Status | Should -Be 403
		# 許可していない端末は、開けないまま
		(Invoke-TestPeer -Address '100.64.0.3').Status | Should -Be 401
	}

	It '名前が変わったら、押し直さなくても、新しい名前で設定し直すこと' {
		Start-WebTailnet
		Step-TestTailnet | Should -Be 'starting'
		Step-TestTailnet | Should -Be 'on'
		Rename-TestTailscale
		Step-TestTailnet | Should -Be 'on'
		(Get-WebRemoteState).url | Should -Be 'https://new.example.ts.net/'
	}

	It '作り直すたびに変わる名前は、使わないこと' {
		Get-WebTailnetName | Should -Not -Match '\A[0-9a-f]{12}\z'
	}
}
