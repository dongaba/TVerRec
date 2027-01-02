Import-Module Pester -MinimumVersion 6.0

# * ブラウザー版GUIのテストは、Windowsでも実行する。Windowsにない道具(chmod、sh、ファイルの権限など)を使うテストだけ、個別に -Skip:$IsWindows を付けている

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$script:scriptRoot = Convert-Path (Join-Path $script:repoRoot 'src')
	$script:msg = (Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json).'ja-JP'
	$script:appVersion = '0.0.0'
	$script:confDir = $TestDrive
	. (Join-Path $script:repoRoot 'src/functions/common_system_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/common_file_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/tverrec_stats_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/tverrec_destination_functions.ps1')
	foreach ($name in 'instance', 'server', 'video', 'remote', 'process', 'tailscale', 'keyword', 'stats', 'mcp', 'assist', 'library', 'player') {
		$path = Join-Path $script:repoRoot ('src/gui/gui_web_{0}_functions.ps1' -f $name)
		if (Test-Path -LiteralPath $path) { . $path }
	}
	. (Join-Path $script:repoRoot 'src/gui/gui_web_functions.ps1')
	Write-Host ('　テスト対象の関数を読み込みました')

	# AI専用の窓口に届いた要求。Metaを付けると、2026-07-28版の要求になる
	function script:Invoke-TestMcp {
		Param ([String]$Method, [Hashtable]$Params = @{}, [Switch]$Modern, [Hashtable]$Change = @{}, $Id = 1)
		$body = [Ordered]@{ jsonrpc = '2.0' ; id = $Id ; method = $Method ; params = $Params.Clone() }
		$request = @{
			Method = 'POST' ; Path = '/mcp' ; Query = @{} ; Host = '127.0.0.1:8000' ; Origin = '' ; FetchSite = '' ; ClientHeader = '' ; Token = '' ; BodyTooLarge = $false
			Authorization = 'Bearer {0}' -f $script:webToken ; ContentType = 'application/json' ; McpVersion = '' ; McpMethod = '' ; McpName = '' ; RemoteHost = '' ; Peer = '' ; IsFunnel = $false
		}
		if ($Modern) {
			$body.params._meta = @{ 'io.modelcontextprotocol/protocolVersion' = '2026-07-28' ; 'io.modelcontextprotocol/clientCapabilities' = @{} }
			$request.McpVersion = '2026-07-28'
			$request.McpMethod = $Method
			$request.McpName = [String]$Params['name']
		}
		$request.Body = ConvertTo-Json -InputObject $body -Depth 8 -Compress
		foreach ($key in $Change.Keys) { $request[$key] = $Change[$key] }
		$response = Invoke-WebRequestHandler -Request ([PSCustomObject]$request)
		$text = if ($null -ne $response.Bytes) { [System.Text.Encoding]::UTF8.GetString($response.Bytes) } else { '' }
		return [PSCustomObject]@{ Status = $response.Status ; Text = $text ; Data = $(if ($text.StartsWith('{')) { $text | ConvertFrom-Json }) }
	}
	# 操作を行い、結果の文字を返す。JSONなら、読み取って返す
	function script:Invoke-TestTool {
		Param ([String]$Name, [Hashtable]$Arguments = @{})
		$result = (Invoke-TestMcp -Method 'tools/call' -Params @{ name = $Name ; arguments = $Arguments }).Data.result
		$text = $result.content[0].text
		return [PSCustomObject]@{ IsError = $result.isError ; Text = $text ; Data = $(if ($text.StartsWith('{')) { $text | ConvertFrom-Json }) }
	}
}

Describe 'AI専用の窓口' {
	BeforeEach {
		$script:mcpRoot = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($dir in 'save/番組A', 'dl', 'work') { New-Item -ItemType Directory -Path (Join-Path $script:mcpRoot $dir) -Force | Out-Null }
		$script:saveBaseDir = Join-Path $script:mcpRoot 'save'
		$script:downloadBaseDir = Join-Path $script:mcpRoot 'dl'
		$script:downloadWorkDir = Join-Path $script:mcpRoot 'work'
		$script:guiRemoteHost = ''
		$script:fileInfo = @{}
		$script:fileStream = @{}
		foreach ($name in 'ytdl', 'ffmpeg', 'ffprobe') { Set-Variable -Scope Script -Name ('{0}Path' -f $name) -Value ('/opt/tverrec/bin/{0}' -f $name) }
		$script:watchFilePath = Join-Path $script:mcpRoot 'watch_history.csv'
		$script:chapterFilePath = Join-Path $script:mcpRoot 'chapters.tsv'
		$script:highlightFilePath = Join-Path $script:mcpRoot 'highlights.tsv'
		$script:watchListFilePath = Join-Path $script:mcpRoot 'watch_list.json'
		$script:translationDir = Join-Path $script:mcpRoot 'translations'
		$script:watchLockFilePath = Join-Path $script:mcpRoot 'watch.lock'
		$script:videoIndexFilePath = Join-Path $script:mcpRoot 'video_index.json.gz'
		$script:videoDetailFilePath = Join-Path $script:mcpRoot 'video_detail.tsv'
		$script:statsFilePath = Join-Path $script:mcpRoot 'download_stats.csv'
		$script:keywordFilePath = Join-Path $script:mcpRoot 'keyword.conf'
		$script:histFilePath = Join-Path $script:mcpRoot 'history.csv'
		$script:ignoreFilePath = Join-Path $script:mcpRoot 'ignore.conf'
		$script:subtitleIndexFilePath = Join-Path $script:mcpRoot 'subtitle_index.tsv'
		$script:keywordFileSamplePath = Join-Path $script:repoRoot 'resources/sample/keyword.sample.conf'
		Mock Get-WebInstanceFilePath { Join-Path $script:mcpRoot 'private/TVerRec/gui-0123456789abcdef.json' }
		Mock Initialize-DownloadStats {}
		Initialize-WebGuiState
		$script:webAllowedHosts = @('127.0.0.1:8000')
		$script:webAllowedOrigins = @('http://127.0.0.1:8000')
	}

	Context '相手の確認' {
		It '合言葉があれば受け付け、<Name>は断ること' -ForEach @(
			@{ Name = '合言葉のない要求' ; Change = @{ Authorization = '' } }
			@{ Name = '違う合言葉の要求' ; Change = @{ Authorization = 'Bearer x' } }
			@{ Name = '別のサイトからの要求' ; Change = @{ Origin = 'https://evil.example' } }
			@{ Name = '別のサイトに埋め込まれた要求' ; Change = @{ FetchSite = 'cross-site' } }
			@{ Name = '違う宛先の要求' ; Change = @{ Host = 'evil.example' } }
		) {
			(Invoke-TestMcp -Method 'ping').Status | Should -Be 200
			(Invoke-TestMcp -Method 'ping' -Change $Change).Status | Should -Be 403
		}

		It 'Cookieの合言葉だけでは、受け付けないこと' {
			(Invoke-TestMcp -Method 'ping' -Change @{ Authorization = '' ; Token = $script:webToken }).Status | Should -Be 403
		}

		It '<Name>には、<Status>を返すこと' -ForEach @(
			@{ Name = 'POST以外' ; Change = @{ Method = 'GET' } ; Status = 405 }
			@{ Name = 'JSONでない種類' ; Change = @{ ContentType = 'text/plain' } ; Status = 415 }
			@{ Name = '大きすぎる要求' ; Change = @{ BodyTooLarge = $true } ; Status = 413 }
			@{ Name = '壊れたJSON' ; Change = @{ Body = '{' } ; Status = 400 }
			@{ Name = 'まとめた要求' ; Change = @{ Body = '[]' } ; Status = 400 }
			@{ Name = 'methodのない要求' ; Change = @{ Body = '{"jsonrpc":"2.0","id":1}' } ; Status = 400 }
			@{ Name = '返事のいらない知らせ' ; Change = @{ Body = '{"jsonrpc":"2.0","method":"notifications/initialized"}' } ; Status = 202 }
		) { (Invoke-TestMcp -Method 'ping' -Change $Change).Status | Should -Be $Status }
	}

	Context '手順' {
		It '前の版では、initializeで、求められた版(<Requested>)に対して<Expected>を返すこと' -ForEach @(
			@{ Requested = '2025-06-18' ; Expected = '2025-06-18' }
			@{ Requested = '2099-01-01' ; Expected = '2025-11-25' }
		) {
			$data = (Invoke-TestMcp -Method 'initialize' -Params @{ protocolVersion = $Requested ; capabilities = @{} }).Data
			$data.result.protocolVersion | Should -Be $Expected
			$data.result.serverInfo.name | Should -Be 'tverrec'
			$data.result.PSObject.Properties.Name | Should -Not -Contain 'resultType'
		}

		It '番号(<Id>)を、受け取った形のまま返すこと' -ForEach @(@{ Id = 7 } ; @{ Id = 'abc"1' }) {
			$answer = Invoke-TestMcp -Method 'ping' -Id $Id
			$answer.Data.id | Should -BeExactly $Id
			$answer.Data.id.GetType() -eq [String] | Should -Be ($Id -is [String])
		}

		It '2026-07-28版では、initializeなしで答えること' {
			$data = (Invoke-TestMcp -Method 'server/discover' -Modern).Data.result
			$data.supportedVersions[0] | Should -Be '2026-07-28'
			$data.resultType | Should -Be 'complete'
			$list = (Invoke-TestMcp -Method 'tools/list' -Modern).Data.result
			$list.tools.Count | Should -Be 34
			$list.cacheScope | Should -Be 'private'
			$list._meta.'io.modelcontextprotocol/serverInfo'.name | Should -Be 'tverrec'
		}

		It '2026-07-28版で、<Name>には、<Code>を返すこと' -ForEach @(
			@{ Name = 'ヘッダーの操作が違う要求' ; Change = @{ McpMethod = 'ping' } ; Code = -32020 }
			@{ Name = 'ヘッダーの名前が違う要求' ; Change = @{ McpName = 'x' } ; Code = -32020 }
			@{ Name = 'ヘッダーの版が違う要求' ; Change = @{ McpVersion = '2025-11-25' } ; Code = -32020 }
		) {
			$answer = Invoke-TestMcp -Method 'tools/call' -Params @{ name = 'list_keywords' } -Modern -Change $Change
			$answer.Status | Should -Be 400
			$answer.Data.error.code | Should -Be $Code
		}

		It '知らない版には、使える版を返し、知らない操作は断ること' {
			$answer = Invoke-TestMcp -Method 'tools/list' -Change @{ McpVersion = '2099-01-01' }
			$answer.Status | Should -Be 400
			$answer.Data.error.code | Should -Be -32022
			$answer.Data.error.data.supported | Should -Contain '2026-07-28'
			(Invoke-TestMcp -Method 'nope' -Modern).Status | Should -Be 404
			(Invoke-TestMcp -Method 'nope').Data.error.code | Should -Be -32601
			(Invoke-TestMcp -Method 'tools/call' -Params @{ name = 'delete_video' }).Data.error.code | Should -Be -32602
		}

		It '英数字以外を含む名前のヘッダーを、元に戻して比べること' {
			ConvertFrom-WebMcpHeader -Text ('=?base64?{0}?=' -f [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes('番組'))) | Should -BeExactly '番組'
			ConvertFrom-WebMcpHeader -Text '=?base64?***?=' | Should -Be ''
		}
	}

	Context '操作の一覧' {
		It 'どの操作も、題名と説明を両方の言語で持ち、引数がなくても、propertiesがオブジェクトであること' {
			$all = Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json
			foreach ($language in 'ja-JP', 'en-US') {
				$script:msg = $all.$language
				$answer = Invoke-TestMcp -Method 'tools/list'
				$answer.Text | Should -Not -Match '"properties":(\[\]|null)'
				foreach ($tool in $answer.Data.result.tools) {
					$tool.title | Should -Not -BeNullOrEmpty -Because $tool.name
					$tool.description | Should -Not -BeNullOrEmpty -Because $tool.name
					$tool.inputSchema.properties.PSObject.Properties.ForEach({ $_.Value.description }) | Should -Not -Contain ''
				}
			}
			$script:msg = $all.'ja-JP'
		}

		It '内容を変える操作は、キーワードの2つと、ダウンロードの開始・停止、1本だけの保存、番組を見る画面に出すもの(目次、見どころ、翻訳、見るリスト)、3つの提案だけであること' {
			$tools = (Invoke-TestMcp -Method 'tools/list').Data.result.tools
			$tools.Where({ !$_.annotations.readOnlyHint }).name | Should -Be @('set_chapters', 'set_highlights', 'save_translation', 'set_watch_list', 'save_video', 'enable_keyword', 'disable_keyword', 'start_download', 'stop_download', 'propose_cleanup', 'propose_ignore', 'propose_settings')
			$tools.Where({ $_.annotations.destructiveHint }).name | Should -Be 'stop_download'
		}

		It '「基本だけ」では、決めた13個だけを見せ、それ以外は、頼まれても断ること' {
			$basic = @{ Path = '/mcp/basic' }
			$names = @('get_status', 'search_saved_videos', 'search_subtitles', 'suggest_videos', 'get_problems', 'search_tver', 'list_episodes', 'find_expiring', 'save_video', 'list_keywords', 'enable_keyword', 'start_download', 'stop_download')
			$script:webMcpBasicTools.Count | Should -Be $names.Count
			(Invoke-TestMcp -Method 'tools/list' -Change $basic).Data.result.tools.name | Should -Be $names
			(Invoke-TestMcp -Method 'tools/list' -Change $basic -Modern).Data.result.tools.name | Should -Be $names
			(Invoke-TestMcp -Method 'tools/call' -Params @{ name = 'list_keywords' } -Change $basic).Data.result.isError | Should -BeFalse
			(Invoke-TestMcp -Method 'tools/call' -Params @{ name = 'disable_keyword' ; arguments = @{ keyword = 'series/sr1' } } -Change $basic).Data.error.code | Should -Be -32602
		}

		It '「基本だけ」の案内と説明は、見せていない操作に触れないこと(<Language>)' -ForEach @(@{ Language = 'ja-JP' } ; @{ Language = 'en-US' }) {
			$all = Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json
			$hidden = @((Get-WebMcpTool).ForEach({ $_.name })).Where({ $_ -cnotin $script:webMcpBasicTools })
			$script:msg = $all.$Language
			try {
				$text = (Invoke-TestMcp -Method 'tools/list' -Change @{ Path = '/mcp/basic' }).Text
				$answer = (Invoke-TestMcp -Method 'initialize' -Params @{ protocolVersion = '2025-06-18' } -Change @{ Path = '/mcp/basic' }).Data.result
				$answer.instructions | Should -Be $script:msg.McpInstructionsBasic
				(Invoke-TestMcp -Method 'server/discover' -Modern -Change @{ Path = '/mcp/basic' }).Data.result.instructions | Should -Be $script:msg.McpInstructionsBasic
				foreach ($name in $hidden) { ($text + $answer.instructions) | Should -Not -CMatch ('(?<![a-z_]){0}(?![a-z_])' -f $name) }
			} finally { $script:msg = $all.'ja-JP' }
		}

		It '「基本だけ」でも、合言葉がなければ断り、ブラウザーの別のページからの要求も断ること' {
			(Invoke-TestMcp -Method 'ping' -Change @{ Path = '/mcp/basic' ; Authorization = '' }).Status | Should -Be 403
			(Invoke-TestMcp -Method 'ping' -Change @{ Path = '/mcp/basic' ; FetchSite = 'cross-site' }).Status | Should -Be 403
		}
	}

	Context '状況と記録' {
		It '状況に、認証情報とフォルダの場所を含めないこと' {
			$script:myPlatformUID = 'secret-uid-1'
			$script:myPlatformToken = 'secret-token-2'
			try {
				Add-WebLog -Type 'Information' -Text ('uid=secret-uid-1 token=secret-token-2 {0} {1}' -f $script:webToken, (Join-Path $script:saveBaseDir '番組A/a.mp4'))
				$answer = Invoke-TestTool -Name 'get_status'
				$answer.IsError | Should -BeFalse
				$answer.Data.running | Should -BeFalse
				$answer.Data.log[-1] | Should -Be ('uid=*** token=*** *** …{0}番組A{0}a.mp4' -f [System.IO.Path]::DirectorySeparatorChar)
				$answer.Text | Should -Not -Match ([Regex]::Escape($script:mcpRoot))
				(Invoke-TestTool -Name 'get_status' -Arguments @{ log_lines = 0 }).Data.log | Should -BeNullOrEmpty
				# 「基本だけ」では、指定がなければ、ログを5行だけ返す
				foreach ($number in 1..8) { Add-WebLog -Type 'Information' -Text ('line {0}' -f $number) }
				((Invoke-TestMcp -Method 'tools/call' -Params @{ name = 'get_status' } -Change @{ Path = '/mcp/basic' }).Data.result.content[0].text | ConvertFrom-Json).log.Count | Should -Be 5
			} finally { Remove-Variable -Scope Script -Name 'myPlatformUID', 'myPlatformToken' }
		}

		It '進み具合に、終わる予定までの残りの分を付けること。過ぎていれば0にすること' {
			$progress = @{ text = 'a' ; count = '1/2' ; rate = 0.5 ; waiting = $true ; endAt = [DateTimeOffset]::UtcNow.AddSeconds(570).ToUnixTimeMilliseconds() }
			(Get-WebMcpProgress -Progress $progress).minutes_left | Should -Be 10
			$progress.endAt = [DateTimeOffset]::UtcNow.AddMinutes(-3).ToUnixTimeMilliseconds()
			(Get-WebMcpProgress -Progress $progress).minutes_left | Should -Be 0
			$progress.endAt = $null
			(Get-WebMcpProgress -Progress $progress).Contains('minutes_left') | Should -BeFalse
		}

		It 'ダウンロードの記録を、日付・結果・言葉で絞り込んで、新しい順に返すこと' {
			[System.IO.File]::WriteAllText($script:statsFilePath, (@(
						'"time","event","videoPage","keyword","series","title","media","size","duration"'
						'"2026-12-01 10:00:00","download","https://tver.jp/episodes/e1","k","番組A","第1話","局","1","60"'
						'"2026-12-02 23:59:00","download","https://tver.jp/episodes/e2","k","番組B","第2話","局","1","60"'
						'"2026-12-03 10:00:00","ng","https://tver.jp/episodes/e1","","","","","",""'
						'"2026-12-04 10:00:00","download","https://tver.jp/episodes/e3","k","番組A","第3話","局","1","60"'
					) -join "`n") + "`n")
			$all = (Invoke-TestTool -Name 'list_downloads').Data
			$all.total | Should -Be 3
			$all.downloads.title | Should -Be @('第3話', '第2話', '第1話')
			$all.downloads[0].result | Should -Be 'not_checked'
			(Invoke-TestTool -Name 'list_downloads' -Arguments @{ result = 'failed' }).Data.downloads.title | Should -Be '第1話'
			(Invoke-TestTool -Name 'list_downloads' -Arguments @{ from = '2026-12-02' ; to = '2026-12-02' }).Data.downloads.title | Should -Be '第2話'
			(Invoke-TestTool -Name 'list_downloads' -Arguments @{ query = '番組a' ; limit = 1 ; offset = 1 }).Data.downloads.title | Should -Be '第1話'
			(Invoke-TestTool -Name 'list_downloads' -Arguments @{ from = '昨日' }).IsError | Should -BeTrue
			(Invoke-TestTool -Name 'get_statistics' -Arguments @{ period = 'all' }).Data.total | Should -Be 3
		}
	}

	Context '見守り' {
		BeforeEach {
			$script:minDownloadWorkDirCapacity = 1000
			$script:minDownloadBaseDirCapacity = 1000
			$script:testFree = 50 * 1024
			Mock Get-RemainingCapacity { $script:testFree }
		}

		It '動いていて、空き容量が足りていれば、okを返し、フォルダの場所を含めないこと' {
			$script:webRunning = 'btnLoop'
			$script:webActiveAt = [DateTime]::UtcNow.AddMinutes(-5)
			$answer = Invoke-TestTool -Name 'check_health'
			$answer.Data.result | Should -Be 'ok'
			$answer.Data.reasons | Should -BeNullOrEmpty
			$answer.Data.minutes_since_output | Should -Be 5
			$answer.Data.disks.name | Should -Be @('work', 'download', 'save1')
			$answer.Data.disks[0].free_gb | Should -Be 50
			$answer.Text | Should -Not -Match ([Regex]::Escape($script:mcpRoot))
		}

		It '<Case>とき、<Result>と、理由(<Reason>)を返すこと' -ForEach @(
			@{ Case = '動いていない' ; Change = { $script:webRunning = '' } ; Result = 'attention' ; Reason = 'not_running' }
			@{ Case = '利用者が止めた' ; Change = { $script:webRunning = '' ; $script:webStatusKind = 'stopped' } ; Result = 'attention' ; Reason = 'stopped_on_request' }
			@{ Case = 'エラーで終わった' ; Change = { $script:webRunning = '' ; $script:webStatusKind = 'failed' } ; Result = 'problem' ; Reason = 'process_failed' }
			@{ Case = '90分の間、出力がない' ; Change = { $script:webActiveAt = [DateTime]::UtcNow.AddMinutes(-91) } ; Result = 'problem' ; Reason = 'no_output_for_90_minutes' }
			@{ Case = '空き容量が、止まる容量より少ない' ; Change = { $script:testFree = 999 } ; Result = 'problem' ; Reason = 'disk_full:work' }
			@{ Case = '空き容量が、残り少ない' ; Change = { $script:testFree = 11000 } ; Result = 'attention' ; Reason = 'disk_low:download' }
			@{ Case = 'フォルダが見つからない' ; Change = { Remove-Item -LiteralPath $script:saveBaseDir -Recurse } ; Result = 'problem' ; Reason = 'disk_unavailable:save1' }
			@{ Case = '空き容量を調べられない' ; Change = { Mock Get-RemainingCapacity { [CmdletBinding()] Param ($TargetDir) Write-Information 'unknown' ; 9536 } } ; Result = 'attention' ; Reason = 'disk_unknown:work' }
		) {
			$script:webRunning = 'btnLoop'
			$script:webActiveAt = [DateTime]::UtcNow
			. $Change
			$data = (Invoke-TestTool -Name 'check_health').Data
			$data.result | Should -Be $Result
			$data.reasons | Should -Contain $Reason
		}

		It '24時間の間の本数と、検証に失敗した本数を数えること' {
			$now = [DateTime]::Now	# 途中で分が変わっても、記録と期待する値がずれないように、1回だけ調べる
			$line = { Param ($Hours, $Kind, $Id) '"{0}","{1}","https://tver.jp/episodes/{2}","k","番組A","第1話","局","1","60"' -f $now.AddHours(-$Hours).ToString('yyyy-MM-dd HH:mm:ss'), $Kind, $Id }
			[System.IO.File]::WriteAllText($script:statsFilePath, ((@('"time","event","videoPage","keyword","series","title","media","size","duration"', (& $line 30 'download' 'e1'), (& $line 3 'download' 'e2'), (& $line 2 'download' 'e3'), (& $line 1 'ng' 'e2')) -join "`n") + "`n"))
			$script:webRunning = 'btnLoop'
			$script:webActiveAt = [DateTime]::UtcNow
			$data = (Invoke-TestTool -Name 'check_health').Data
			$data.downloads_24h | Should -Be 2
			$data.validation_failed_24h | Should -Be 1
			$data.last_download | Should -Be ($now.AddHours(-2).ToString('yyyy-MM-dd HH:mm'))
			$data.reasons | Should -Be 'validation_failed_in_24h'
		}
	}

	Context '警告とエラー' {
		It '警告とエラーだけを、認証情報を取り除いて返すこと' {
			$script:logDir = Join-Path $script:mcpRoot 'log'
			New-Item -ItemType Directory -Path $script:logDir | Out-Null
			Add-WebLog -Text 'ふつうの出力'
			Add-WebLog -Type 'Warning' -Text ('警告 {0}' -f (Join-Path $script:saveBaseDir 'a.mp4'))
			[System.IO.File]::WriteAllText((Join-Path $script:logDir 'ytdl_err_1.log'), "WARNING: x`n`nERROR: HTTP Error 403 https://cdn.example/SECRET1/a.m3u8?hdnts=SECRET2`nAuthorization: Bearer SECRET3`nproxy http://me:SECRET4@proxy.example:8080 platform_token=SECRET5 `"member_sid`": `"SECRET6`"`nhttps://tver.jp/episodes/ep1?x=SECRET7`nhttps://cdn.example?k=SECRET8`nhttps://github.com/dongaba/TVerRec/wiki/x`n")
			[System.IO.File]::WriteAllText((Join-Path $script:logDir 'ffmpeg_err_1.log'), '')
			[System.IO.File]::WriteAllText((Join-Path $script:logDir 'ytdl_err_2.log'), 'ERROR: old')
			(Get-Item -LiteralPath (Join-Path $script:logDir 'ytdl_err_2.log')).LastWriteTime = [DateTime]::Now.AddDays(-5)
			$answer = Invoke-TestTool -Name 'get_problems'
			$answer.Data.log.text | Should -Be ('警告 …{0}a.mp4' -f [System.IO.Path]::DirectorySeparatorChar)
			$answer.Data.tool_error_files | Should -Be 1
			$answer.Data.tool_errors[0].lines | Should -Contain 'ERROR: HTTP Error 403 https://cdn.example/…'
			$answer.Data.tool_errors[0].lines | Should -Contain 'https://tver.jp/episodes/ep1'
			$answer.Data.tool_errors[0].lines | Should -Contain 'https://github.com/dongaba/TVerRec/wiki/x'
			$answer.Text | Should -Not -MatchExactly 'SECRET'
			(Invoke-TestTool -Name 'get_problems' -Arguments @{ days = 30 }).Data.tool_error_files | Should -Be 2
		}
	}

	Context '開始と停止' {
		BeforeEach {
			$script:testStarted = [System.Collections.Generic.List[String]]::new()
			Mock Start-WebJob { if ($script:webRunning) { return 'busy' } ; $script:testStarted.Add($Name) ; $script:webRunning = $Name ; 'started' }
			Mock Stop-WebJob { [Boolean]$script:webRunning }
		}

		It '始められるのは、無限一括ダウンロードと、1回だけの一括ダウンロードだけであること' {
			(Invoke-TestTool -Name 'start_download').Data.mode | Should -Be 'loop'
			$script:webLog[-1].m | Should -Be $script:msg.McpStartLog
			(Invoke-TestTool -Name 'start_download').Text | Should -Be $script:msg.McpStartBusy
			$script:webRunning = ''
			(Invoke-TestTool -Name 'start_download' -Arguments @{ mode = 'once' }).Data.mode | Should -Be 'once'
			$script:webRunning = ''
			(Invoke-TestTool -Name 'start_download' -Arguments @{ mode = 'btnDelete' }).IsError | Should -BeTrue
			$script:testStarted | Should -Be @('btnLoop', 'btnBulk')
		}

		It 'ダウンロードと、始め直しの予定だけを止めること' {
			(Invoke-TestTool -Name 'stop_download').Text | Should -Be $script:msg.McpStopNone
			$script:webRunning = 'btnMove'
			(Invoke-TestTool -Name 'stop_download').Text | Should -Be $script:msg.McpStopOther
			Should -Invoke Stop-WebJob -Times 1 -Exactly
			$script:webRunning = 'btnLoop'
			(Invoke-TestTool -Name 'stop_download').Data.result | Should -Be 'stopping'
			$script:webRunning = ''
			$script:webLoopStartAt = [DateTime]::UtcNow.AddMinutes(1)
			(Invoke-TestTool -Name 'stop_download').Data.result | Should -Be 'stopping'
			$script:webLoopStartAt | Should -BeNullOrEmpty
		}
	}

	Context '保存した番組' {
		It '見た記録で絞り込むこと' {
			foreach ($name in 'a', 'b', 'c') { [System.IO.File]::WriteAllText((Join-Path $script:saveBaseDir ('{0}.mp4' -f $name)), 'x') }
			foreach ($i in 1..200) { if (!(Get-WebVideoState).scanning) { break } ; Start-Sleep -Milliseconds 50 }
			Mock Get-WebWatchRecord { @{ a = @{ at = 60 ; of = 60 ; done = $true } ; b = @{ at = 5 ; of = 60 ; done = $false } } }
			foreach ($pair in @('no', 'c'), @('partly', 'b'), @('yes', 'a')) {
				$data = (Invoke-TestTool -Name 'search_saved_videos' -Arguments @{ watched = $pair[0] }).Data
				$data.total | Should -Be 1
				$data.videos.title | Should -Be $pair[1]
			}
			(Invoke-TestTool -Name 'search_saved_videos' -Arguments @{ watched = 'any' }).Data.total | Should -Be 3
		}

		It '名前で探して、場所を含めずに返すこと' {
			[System.IO.File]::WriteAllText((Join-Path $script:saveBaseDir '番組A/番組A 第1話.mp4'), 'x')
			[System.IO.File]::WriteAllText((Join-Path $script:saveBaseDir '別の番組.mp4'), 'x')
			foreach ($i in 1..200) { if (!(Get-WebVideoState).scanning) { break } ; Start-Sleep -Milliseconds 50 }
			(Invoke-TestTool -Name 'search_saved_videos').Data.total | Should -Be 2
			$answer = Invoke-TestTool -Name 'search_saved_videos' -Arguments @{ query = '第1話 番組a' }
			$answer.Data.videos.title | Should -Be '番組A 第1話'
			$answer.Data.videos.series | Should -Be '番組A'
			$answer.Data.videos.watched | Should -Be 'no'
			$answer.Text | Should -Not -Match ([Regex]::Escape($script:mcpRoot))
			(Invoke-TestTool -Name 'search_saved_videos' -Arguments @{ query = 'ない' }).Data.total | Should -Be 0
		}
	}

	Context 'キーワード' {
		BeforeEach {
			[System.IO.File]::WriteAllText($script:keywordFilePath, "series/srabc #番組A`n#tag/anime #アニメ`n")
			Mock Find-WebKeyword {
				if ($Url -match 'srnew') { return @{ error = '' ; keyword = 'series/srnew' ; name = '新番組' } }
				if ($Url -match 'srabc') { return @{ error = '' ; keyword = 'series/srabc' ; name = '番組A' } }
				if ($Url -match 'down') { return @{ error = 'failed' ; keyword = '' ; name = '' } }
				return @{ error = 'notFound' ; keyword = '' ; name = '' }
			}
		}

		It '有効なものと無効なものを分けて返すこと' {
			$data = (Invoke-TestTool -Name 'list_keywords').Data
			$data.enabled.keyword | Should -Contain 'series/srabc'
			$data.enabled.keyword | Should -Not -Contain 'tag/anime'
			$data.disabled.keyword | Should -Contain 'tag/anime'
			$data.enabled_count | Should -Be @($data.enabled).Count
			$data.disabled_count | Should -Be @($data.disabled).Count
			# 全角と半角、大文字と小文字は区別しない。件数は、絞り込む前のもの
			$found = (Invoke-TestTool -Name 'list_keywords' -Arguments @{ query = '番組Ａ' }).Data
			$found.enabled.keyword | Should -Be 'series/srabc'
			@($found.disabled).Count | Should -Be 0
			$found.disabled_count | Should -Be $data.disabled_count
		}

		It '「基本だけ」では、無効なものは件数だけを返し、言葉を指定したときだけ、合うものを返すこと' {
			$read = { Param ($Arguments) (Invoke-TestMcp -Method 'tools/call' -Params @{ name = 'list_keywords' ; arguments = $Arguments } -Change @{ Path = '/mcp/basic' }).Data.result.content[0].text | ConvertFrom-Json -AsHashtable }
			$data = & $read @{}
			$data.enabled.keyword | Should -Contain 'series/srabc'
			$data.disabled_count | Should -BeGreaterThan 0
			$data.Contains('disabled') | Should -BeFalse
			$data.note | Should -Match 'query'
			$found = & $read @{ query = 'アニメ' }
			$found.disabled.keyword | Should -Contain 'tag/anime'
			$found.disabled.Count | Should -BeLessOrEqual 20
			$found.Contains('note') | Should -BeFalse
		}

		It '無効にしても行は残り、有効に戻せて、実行ログに残ること' {
			(Invoke-TestTool -Name 'disable_keyword' -Arguments @{ keyword = 'series/srabc' }).Data.changed | Should -BeTrue
			[System.IO.File]::ReadAllText($script:keywordFilePath) | Should -Match '(?m)^#\s?series/srabc'
			(Get-WebStateData -Since 0 -Generation $script:webLogGeneration).logs[-1].m | Should -Match 'series/srabc'
			(Invoke-TestTool -Name 'disable_keyword' -Arguments @{ keyword = 'series/srabc' }).Data.changed | Should -BeFalse
			(Invoke-TestTool -Name 'enable_keyword' -Arguments @{ keyword = 'https://tver.jp/series/srabc' }).Data.changed | Should -BeTrue
			[System.IO.File]::ReadAllText($script:keywordFilePath) | Should -Match '(?m)^series/srabc'
			(Invoke-TestTool -Name 'enable_keyword' -Arguments @{ keyword = 'tag/anime' }).Data.changed | Should -BeTrue
		}

		It '新しい番組は、TVerで確かめた名前で足すこと' {
			$answer = Invoke-TestTool -Name 'enable_keyword' -Arguments @{ keyword = 'series/srnew' }
			$answer.Data.name | Should -Be '新番組'
			[System.IO.File]::ReadAllText($script:keywordFilePath) | Should -Match '(?m)^series/srnew.*新番組'
		}

		It '確かめられないキーワード(<Text>)は、足さないこと' -ForEach @(@{ Text = 'series/srnone' } ; @{ Text = 'series/down' } ; @{ Text = 'なんでも' } ; @{ Text = '' } ; @{ Text = 'https://evil.example/series/srnew' }) {
			$before = [System.IO.File]::ReadAllText($script:keywordFilePath)
			(Invoke-TestTool -Name 'enable_keyword' -Arguments @{ keyword = $Text }).IsError | Should -BeTrue
			(Invoke-TestTool -Name 'disable_keyword' -Arguments @{ keyword = $Text }).IsError | Should -BeTrue
			[System.IO.File]::ReadAllText($script:keywordFilePath) | Should -BeExactly $before
		}

		It 'TVerの検索結果に、登録してあるかどうかを付けること' {
			Mock Search-WebKeyword { return @{ error = '' ; more = $false ; items = @(@{ keyword = 'series/srabc' ; name = '番組A' ; note = '局' }, @{ keyword = 'series/srnew' ; name = '新番組' ; note = '局' }) } }
			$data = (Invoke-TestTool -Name 'search_tver' -Arguments @{ query = '番組' }).Data
			$data.programs.enabled | Should -Be @($true, $false)
			(Invoke-TestTool -Name 'search_tver').IsError | Should -BeTrue
		}
	}

	Context '安全のための制限' {
		It '1分間の操作が多すぎれば、断ること' {
			foreach ($i in 1..$script:webMcpMaxCall) { $script:webMcpCalls.Enqueue([DateTime]::UtcNow) }
			(Invoke-TestTool -Name 'list_keywords').Text | Should -Be $script:msg.McpTooMany
			$script:webMcpCalls.Clear()
			foreach ($i in 1..$script:webMcpMaxCall) { $script:webMcpCalls.Enqueue([DateTime]::UtcNow.AddSeconds(-61)) }
			(Invoke-TestTool -Name 'list_keywords').IsError | Should -BeFalse
		}

		It 'どの操作の結果に紛れていても、認証情報と合言葉を返さないこと' {
			$script:myPlatformToken = 'token-"SECRET"-1'
			$before = $script:webRemoteSaved
			$script:webRemoteSaved = @{ Secret = 'path-SECRET-2' ; Host = '' ; Devices = @() }
			try {
				Mock Invoke-WebMcpTool { New-WebMcpToolResult -Data @{ a = $script:myPlatformToken ; b = @($script:webToken, 'path-SECRET-2', '番組A') } }
				$text = (Invoke-TestTool -Name 'list_keywords').Text
				$text | Should -Not -Match 'SECRET'
				$text | Should -Not -Match $script:webToken
				$text | Should -Match '番組A'
			} finally {
				Remove-Variable -Scope Script -Name 'myPlatformToken'
				$script:webRemoteSaved = $before
			}
		}

		It '問題が起きても、例外の内容を返さないこと' {
			Mock Get-WebKeyword { throw '/secret/path' }
			$answer = Invoke-TestTool -Name 'list_keywords' 3>$null
			$answer.IsError | Should -BeTrue
			$answer.Text | Should -Be $script:msg.McpFailed
		}

		It '診断は、1回目で始め、終わってから結果を返すこと' {
			$script:diagnosis = @{ running = $false ; error = '' ; summary = '前の結果' ; items = @() }
			Mock Get-WebDiagnosis { $script:diagnosis.Clone() }
			Mock Start-WebDiagnosis { $script:diagnosis.running = $true }
			(Invoke-TestTool -Name 'run_diagnosis').Data.finished | Should -BeFalse
			(Invoke-TestTool -Name 'run_diagnosis').Data.finished | Should -BeFalse
			$script:diagnosis = @{ running = $false ; error = '' ; summary = '問題なし' ; items = @(@{ name = 'x' ; status = 'ok' ; detail = $script:saveBaseDir ; fix = '' ; wiki = '' }) }
			$data = (Invoke-TestTool -Name 'run_diagnosis').Data
			$data.finished | Should -BeTrue
			$data.items[0].detail | Should -Be '…'
			Should -Invoke Start-WebDiagnosis -Exactly 1
		}
	}

	Context 'このPCのAIのアプリとの橋渡し' {
		It '設定には、版の番号を含まない、PATHにあるPowerShellの場所を書き、なければ、動いているものの場所を書くこと' {
			Mock Get-WebRemoteState { @{ url = '' } }
			# PowerShellは、自分の場所をPATHの先頭に加えるので、それが先に見つかる
			Mock Get-Command { foreach ($path in (Join-Path $PSHOME 'pwsh'), '/opt/homebrew/bin/pwsh') { [PSCustomObject]@{ Source = $path } } } -ParameterFilter { $Name -eq 'pwsh' }
			$state = Get-WebMcpState
			($state.config | ConvertFrom-Json).mcpServers.tverrec.command | Should -Be '/opt/homebrew/bin/pwsh'
			$state.command | Should -BeLike '/opt/homebrew/bin/pwsh -NoProfile *'
			Mock Get-Command { [PSCustomObject]@{ Source = Join-Path $PSHOME 'pwsh' } } -ParameterFilter { $Name -eq 'pwsh' }
			((Get-WebMcpState).config | ConvertFrom-Json).mcpServers.tverrec.command | Should -Be ([Environment]::ProcessPath)
			# 「基本だけ」は、引数を1つ足すだけで、ほかは同じ
			$allArgs = @(($state.config | ConvertFrom-Json).mcpServers.tverrec.args)
			@(($state.basic.config | ConvertFrom-Json).mcpServers.tverrec.args) | Should -Be ($allArgs + '-Basic')
			$state.basic.command | Should -Be ('{0} -Basic' -f $state.command)
			$state.toolCount.all | Should -Be @(Get-WebMcpTool).Count
			$state.toolCount.basic | Should -Be $script:webMcpBasicTools.Count
		}

		It 'コンテナでは、画面を開いているアドレスと、合言葉の入った設定を返すこと' {
			Set-StrictMode -Version Latest
			$data = Get-WebMcpState -ContainerHost '127.0.0.1:9000'
			$data.container | Should -BeTrue
			$data.url | Should -BeNullOrEmpty
			foreach ($item in @($data, '/mcp'), @($data.basic, '/mcp/basic')) {
				$server = ($item[0].config | ConvertFrom-Json).mcpServers.tverrec
				$server.url | Should -BeExactly ('http://127.0.0.1:9000{0}' -f $item[1])
				$server.headers.Authorization | Should -BeExactly ('Bearer {0}' -f $script:webToken)
				$item[0].command | Should -BeExactly ('claude mcp add --transport http --scope user tverrec {0} --header "Authorization: {1}"' -f $server.url, $server.headers.Authorization)
			}
			# Claudeのデスクトップアプリ用のファイルにも、同じURLと合言葉が入る
			$bytes = New-WebMcpBundle -Url 'http://127.0.0.1:9000/mcp/basic' -Token $script:webToken -Basic
			$zip = [System.IO.Compression.ZipArchive]::new([System.IO.MemoryStream]::new([Byte[]]$bytes))
			try { $config = [System.IO.StreamReader]::new($zip.GetEntry('config.json').Open()).ReadToEnd() | ConvertFrom-Json }
			finally { $zip.Dispose() }
			$config.url | Should -BeExactly 'http://127.0.0.1:9000/mcp/basic'
			$config.token | Should -BeExactly $script:webToken
		}

		It 'ほかの端末から開けるようにしていなければ、ほかの端末のClaude用の配布ファイルは作らず、理由を返すこと' {
			Mock Get-WebRemoteState { @{ url = '' } }
			Mock Test-WebRequestAuthorized { $true }
			$answer = Invoke-TestMcp -Method 'ping' -Change @{ Method = 'GET' ; Path = '/api/mcp/bundle' ; Body = '' }
			$answer.Status | Should -Be 409
			$answer.Data.error | Should -Be $script:msg.McpRemoteOff
		}

		It '「基本だけ」の配布ファイルでは、つながらないときの一覧も絞ること' {
			$zip = [System.IO.Compression.ZipArchive]::new([System.IO.MemoryStream]::new((New-WebMcpBundle -Basic)))
			$files = @{}
			try { foreach ($entry in $zip.Entries) { $files[$entry.FullName] = [System.IO.StreamReader]::new($entry.Open()).ReadToEnd() } } finally { $zip.Dispose() }
			($files['config.json'] | ConvertFrom-Json).args[-1] | Should -Be '-Basic'
			($files['manifest.json'] | ConvertFrom-Json).tools.Count | Should -Be $script:webMcpBasicTools.Count
			$offline = $files['offline.json'] | ConvertFrom-Json -AsHashtable
			foreach ($kind in 'old', 'modern') { $offline[$kind]['tools/list'].tools.Count | Should -Be $script:webMcpBasicTools.Count }
		}

		It 'Claude用の配布ファイルに、中継と、つながらないときの応答を入れ、合言葉は入れないこと' {
			$zip = [System.IO.Compression.ZipArchive]::new([System.IO.MemoryStream]::new((New-WebMcpBundle -Url 'https://mini.example.ts.net/mcp')))
			$files = @{}
			try { foreach ($entry in $zip.Entries) { $files[$entry.FullName] = [System.IO.StreamReader]::new($entry.Open()).ReadToEnd() } } finally { $zip.Dispose() }
			@($files.Keys | Sort-Object) | Should -Be @('config.json', 'icon.png', 'manifest.json', 'offline.json', 'server.js')
			$files.Values -join '' | Should -Not -Match ([Regex]::Escape($script:webToken))
			$manifest = $files['manifest.json'] | ConvertFrom-Json
			$manifest.version | Should -Be $script:appVersion
			$manifest.server.mcp_config.args | Should -Be @('${__dirname}/server.js')
			$manifest.tools.Count | Should -Be @(Get-WebMcpTool).Count
			foreach ($tool in $manifest.tools) { $tool.description | Should -Not -BeNullOrEmpty -Because $tool.name }
			$offline = $files['offline.json'] | ConvertFrom-Json -AsHashtable
			foreach ($kind in 'old', 'modern') {
				$offline[$kind]['tools/list'].tools.Count | Should -Be @(Get-WebMcpTool).Count
				$offline[$kind]['tools/call'].isError | Should -BeTrue
			}
			$offline.old.initialize.serverInfo.name | Should -Be 'tverrec'
			$offline.modern['server/discover'].supportedVersions | Should -Contain '2026-07-28'
		}

		It 'GUIが起動していなくても、一覧(<Count>個)を返し、操作には起動していないことを知らせること' -ForEach @(@{ Count = 34 ; Option = @() } ; @{ Count = 13 ; Option = @('-Basic') }) {
			# 起動中の、本当のGUIにつながないように、写しで試す(GUIの情報のファイル名は、TVerRecの場所から決まる)
			$copy = Join-Path $script:mcpRoot 'TVerRec'
			foreach ($dir in 'src/gui', 'resources/lang') { New-Item -ItemType Directory -Path (Join-Path $copy $dir) -Force | Out-Null }
			foreach ($file in 'VERSION', 'resources/lang/messages.json', 'src/gui/mcp_bridge.ps1', 'src/gui/gui_web_instance_functions.ps1', 'src/gui/gui_web_server_functions.ps1', 'src/gui/gui_web_mcp_functions.ps1') {
				[System.IO.File]::Copy((Join-Path $script:repoRoot $file), (Join-Path $copy $file))
			}
			$start = [System.Diagnostics.ProcessStartInfo]::new([Environment]::ProcessPath)
			foreach ($argument in '-NoProfile', '-File', (Join-Path $copy 'src/gui/mcp_bridge.ps1') + $Option) { $start.ArgumentList.Add($argument) }
			$start.RedirectStandardInput = $true
			$start.RedirectStandardOutput = $true
			$process = [System.Diagnostics.Process]::Start($start)
			try {
				$process.StandardInput.WriteLine('{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}')
				$process.StandardInput.WriteLine('{"jsonrpc":"2.0","method":"notifications/initialized"}')
				$process.StandardInput.WriteLine('{"jsonrpc":"2.0","id":"b","method":"tools/list"}')
				$process.StandardInput.WriteLine('{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"list_keywords"}}')
				$process.StandardInput.Close()
				$lines = @($process.StandardOutput.ReadToEnd().TrimEnd().Split("`n") | ConvertFrom-Json)
				$lines.Count | Should -Be 3
				$lines[0].result.serverInfo.version | Should -Not -BeNullOrEmpty
				$lines[1].id | Should -Be 'b'
				$lines[1].result.tools.Count | Should -Be $Count
				$lines[2].result.isError | Should -BeTrue
			} finally { if (!$process.HasExited) { $process.Kill() } ; $process.Dispose() }
		}
	}
}
