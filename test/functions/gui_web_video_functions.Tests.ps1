Import-Module Pester -MinimumVersion 6.0

# * ブラウザー版GUIのテストは、Windowsでも実行する。Windowsにない道具(chmod、sh、ファイルの権限など)を使うテストだけ、個別に -Skip:$IsWindows を付けている

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$script:scriptRoot = Convert-Path (Join-Path $script:repoRoot 'src')
	$script:langFile = Get-Content -Path (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json
	$script:msg = $script:langFile.'ja-JP'
	$script:appVersion = '0.0.0'
	$script:confDir = $TestDrive
	# 終了するときに使う、プロセスを終了する関数
	. (Join-Path $script:repoRoot 'src/functions/common_system_functions.ps1')
	# 見た記録を書くときに使う、ロックと追記の関数
	. (Join-Path $script:repoRoot 'src/functions/common_file_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/tverrec_destination_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/common_power_functions.ps1')
	$script:preventSleep = $false
	foreach ($name in 'gui_web_instance_functions', 'gui_web_functions', 'gui_web_process_functions', 'gui_web_video_functions', 'gui_web_remote_functions', 'gui_web_tailscale_functions', 'gui_web_assist_functions', 'gui_web_library_functions', 'gui_web_player_functions') { . (Join-Path $script:repoRoot ('src/gui/{0}.ps1' -f $name)) }
	Write-Host ('　テスト対象の関数を読み込みました')

	# 番組のフォルダを作り、状態を初期化する
	function script:Reset-TestVideo {
		$script:tvRoot = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($dir in 'save/番組A', 'dl', 'outside') { New-Item -ItemType Directory -Path (Join-Path $script:tvRoot $dir) -Force | Out-Null }
		$script:tvBytes = [Byte[]](0..255) * 2000
		$script:tvFile = Join-Path $script:tvRoot 'save/番組A/番組A 第1話.mp4'
		[System.IO.File]::WriteAllBytes($script:tvFile, $script:tvBytes)
		[System.IO.File]::WriteAllText((Join-Path $script:tvRoot 'dl/新しい番組.ts'), 'ts')
		[System.IO.File]::WriteAllText((Join-Path $script:tvRoot 'dl/メモ.txt'), 'memo')
		[System.IO.File]::WriteAllText((Join-Path $script:tvRoot 'save/._番組A.mp4'), 'hidden')
		[System.IO.File]::WriteAllText((Join-Path $script:tvRoot 'outside/秘密.mp4'), 'secret')
		New-Item -ItemType SymbolicLink -Path (Join-Path $script:tvRoot 'save/リンク.mp4') -Target (Join-Path $script:tvRoot 'outside/秘密.mp4') | Out-Null
		New-Item -ItemType SymbolicLink -Path (Join-Path $script:tvRoot 'save/リンクのフォルダ') -Target (Join-Path $script:tvRoot 'outside') | Out-Null
		[System.IO.File]::SetLastWriteTimeUtc($script:tvFile, [DateTime]::new(2026, 1, 1, 0, 0, 0, [DateTimeKind]::Utc))
		$script:saveBaseDir = '{0};{1}' -f (Join-Path $script:tvRoot 'save'), (Join-Path $script:tvRoot 'つながっていない')
		$script:downloadBaseDir = Join-Path $script:tvRoot 'dl'
		$script:downloadWorkDir = $script:tvRoot
		$script:fileInfo = @{}
		$script:fileStream = @{}
		$script:watchFilePath = Join-Path $script:tvRoot 'watch_history.csv'
		$script:chapterFilePath = Join-Path $script:tvRoot 'chapters.tsv'
		$script:highlightFilePath = Join-Path $script:tvRoot 'highlights.tsv'
		$script:watchListFilePath = Join-Path $script:tvRoot 'watch_list.json'
		$script:translationDir = Join-Path $script:tvRoot 'translations'
		$script:watchLockFilePath = Join-Path $script:tvRoot 'watch.lock'
		$script:videoIndexFilePath = Join-Path $script:tvRoot 'video_index.json.gz'
		$script:videoDetailFilePath = Join-Path $script:tvRoot 'video_detail.tsv'
		$script:guiRemoteHost = ''
		$script:ytdlPath = '/opt/tverrec/bin/yt-dlp'
		$script:ffmpegPath = '/opt/tverrec/bin/ffmpeg'
		$script:ffprobePath = '/opt/tverrec/bin/ffprobe'
		Initialize-WebGuiState
		# 残した一覧を、テストごとに別の場所に置く(本当のユーザー専用のフォルダには書かない)
		$script:tvCache = Join-Path $script:tvRoot 'private/TVerRec/videos-0123456789abcdef.json'
		Mock Get-WebInstanceFilePath { Join-Path $script:tvRoot 'private/TVerRec/gui-0123456789abcdef.json' }
	}

	# 番組を探し終わるまで待って、一覧を返す
	function script:Wait-TestVideoList {
		Param ([Switch]$Refresh)
		$state = Get-WebVideoState -Refresh:$Refresh
		foreach ($i in 1..200) { if (!$state.scanning) { break } ; Start-Sleep -Milliseconds 50 ; $state = Get-WebVideoState }
		return [PSCustomObject]@{ hasFolder = $state.hasFolder ; version = $state.version ; items = @(Get-TestVideoItem) }
	}

	# ほかのPCとも共有する結果を読む・書く
	function script:Get-TestShared {
		$reader = [System.IO.StreamReader]::new([System.IO.Compression.GZipStream]::new([System.IO.File]::OpenRead($script:videoIndexFilePath), [System.IO.Compression.CompressionMode]::Decompress))
		try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
	}
	function script:Set-TestShared {
		Param ([String]$Text)
		$writer = [System.IO.StreamWriter]::new([System.IO.Compression.GZipStream]::new([System.IO.File]::Create($script:videoIndexFilePath), [System.IO.Compression.CompressionMode]::Compress))
		try { $writer.Write($Text) } finally { $writer.Dispose() }
	}

	# 画面に送る一覧を、圧縮を戻して読む
	function script:Get-TestVideoItem {
		$response = New-WebVideoListResponse
		$response.Headers['Content-Encoding'] | Should -Be 'gzip'
		$reader = [System.IO.StreamReader]::new([System.IO.Compression.GZipStream]::new($response.Stream, [System.IO.Compression.CompressionMode]::Decompress))
		try { return ($reader.ReadToEnd() | ConvertFrom-Json) } finally { $reader.Dispose() }
	}

	# 要求を送り、応答が返るまで、待ち受けのループの代わりに処理する
	function script:Invoke-TestHttp {
		Param ($Gui, [Int]$Port = $Gui.Port, [String]$Path = '/', [Hashtable]$Headers = @{}, [String]$Method = 'GET')
		$handler = [System.Net.Http.HttpClientHandler]@{ UseProxy = $false ; UseCookies = $false ; AllowAutoRedirect = $false }
		$client = [System.Net.Http.HttpClient]::new($handler)
		$request = [System.Net.Http.HttpRequestMessage]::new($Method, ('http://127.0.0.1:{0}{1}' -f $Port, $Path))
		if ($Method -eq 'POST') { $request.Content = [System.Net.Http.StringContent]::new('{}') }
		foreach ($key in $Headers.Keys) { $request.Headers.TryAddWithoutValidation($key, [String]$Headers[$key]) | Out-Null }
		try {
			$task = $client.SendAsync($request)
			$limit = [DateTime]::UtcNow.AddSeconds(20)
			while (!$task.IsCompleted) { if ([DateTime]::UtcNow -gt $limit) { throw 'timeout' } ; Invoke-WebPendingRequest -Listener $Gui.Listener -WaitMs 10 | Out-Null }
			$response = $task.GetAwaiter().GetResult()
			$values = $null
			return [PSCustomObject]@{
				Status = [Int]$response.StatusCode
				Bytes  = $response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
				Range  = [String]$response.Content.Headers.ContentRange
				Cookie = if ($response.Headers.TryGetValues('Set-Cookie', [Ref]$values)) { [String]@($values)[0] } else { '' }
			}
		} finally { $client.Dispose() }
	}
}

Describe '番組の一覧' {
	BeforeEach { Reset-TestVideo }
	AfterEach { Stop-WebVideo }

	It '移動先とダウンロード先の番組を、新しい順に返すこと' {
		$list = Wait-TestVideoList
		$list.hasFolder | Should -BeTrue
		@($list.items.name) | Should -Be @('新しい番組', '番組A 第1話')
		@($list.items.series) | Should -Be @('', '番組A')
		@($list.items.playable) | Should -Be @($false, $true)
		$list.items[1].size | Should -Be $script:tvBytes.Length
	}

	It 'ファイルの場所を、画面に渡さないこと' {
		(ConvertTo-Json -InputObject (Wait-TestVideoList) -Depth 5) | Should -Not -Match ([Regex]::Escape($script:tvRoot))
	}

	It '保存先の場所は、求めたときだけ返すこと' {
		Wait-TestVideoList | Out-Null
		(Get-WebVideoState).roots | Should -BeNullOrEmpty
		(Get-WebVideoState -WithRoot).roots | Should -Be $script:webVideoRoots
	}

	It '番組のフォルダが入っているフォルダを、保存先の中での場所で返すこと' {
		foreach ($path in 'ジャンル/2026/番組B/番組B.mp4', 'ジャンル/番組C/番組C.mp4', '直下.mp4') {
			New-Item -ItemType Directory -Path (Split-Path -Parent (Join-Path $script:tvRoot "save/$path")) -Force | Out-Null
			[System.IO.File]::WriteAllText((Join-Path $script:tvRoot "save/$path"), 'x')
		}
		$items = (Wait-TestVideoList).items
		$items.Where({ $_.name -eq '番組B' })[0].parent | Should -Be 'ジャンル/2026'
		$items.Where({ $_.name -eq '番組C' })[0].parent | Should -Be 'ジャンル'
		$items.Where({ $_.name -eq '番組A 第1話' })[0].parent | Should -Be ''
		$items.Where({ $_.name -eq '直下' })[0].parent | Should -Be ''
	}

	It '更新するまでは前の一覧を返し、更新すると、増えた番組が入ること' {
		(Wait-TestVideoList).items.Count | Should -Be 2
		[System.IO.File]::WriteAllText((Join-Path $script:tvRoot 'dl/追加.mp4'), 'x')
		(Wait-TestVideoList).items.Count | Should -Be 2
		(Wait-TestVideoList -Refresh).items.Count | Should -Be 3
	}

	It 'ダウンロード先が移動先の中にあっても、同じ番組を1度だけ返し、深いフォルダの中も探すこと' {
		$script:downloadBaseDir = Join-Path $script:tvRoot 'save/番組A'
		New-Item -ItemType Directory -Path (Join-Path $script:tvRoot 'save/ジャンル/番組B') -Force | Out-Null
		[System.IO.File]::WriteAllText((Join-Path $script:tvRoot 'save/ジャンル/番組B/番組B 第1話.mp4'), 'x')
		$list = Wait-TestVideoList
		@($list.items.name) | Should -Be @('番組B 第1話', '番組A 第1話')
		$list.items[0].series | Should -Be '番組B'
	}

	It '保存先を開けないときは、hasFolderが$falseになること' {
		$script:saveBaseDir = '' ; $script:downloadBaseDir = Join-Path $script:tvRoot 'ない'
		$list = Wait-TestVideoList
		$list.hasFolder | Should -BeFalse
		$list.items.Count | Should -Be 0
	}

	It '番組が1本でも、画面には配列で渡すこと' {
		Remove-Item -LiteralPath $script:tvFile
		(Wait-TestVideoList).items.Count | Should -Be 1
		$reader = [System.IO.StreamReader]::new([System.IO.Compression.GZipStream]::new((New-WebVideoListResponse).Stream, [System.IO.Compression.CompressionMode]::Decompress))
		$reader.ReadToEnd() | Should -Match '\A\[\{.*\}\]\z'
	}

	It '変わっていないフォルダは調べ直さず、変わったフォルダと、増えたフォルダだけを調べ直すこと' {
		$old = [DateTime]::UtcNow.AddDays(-2)
		$folder = Join-Path $script:tvRoot 'save/番組A'
		[System.IO.Directory]::SetLastWriteTimeUtc($folder, $old)
		(Wait-TestVideoList).items.Count | Should -Be 2
		# 日時を元に戻して、フォルダが変わっていないように見せる
		[System.IO.File]::WriteAllText((Join-Path $folder '気づかない.mp4'), 'x')
		[System.IO.Directory]::SetLastWriteTimeUtc($folder, $old)
		New-Item -ItemType Directory -Path (Join-Path $script:tvRoot 'save/番組C') | Out-Null
		[System.IO.File]::WriteAllText((Join-Path $script:tvRoot 'save/番組C/番組C.mp4'), 'x')
		(Wait-TestVideoList -Refresh).items.name | Sort-Object | Should -Be (@('新しい番組', '番組A 第1話', '番組C') | Sort-Object)
		# 日時が変われば、調べ直す
		[System.IO.Directory]::SetLastWriteTimeUtc($folder, $old.AddHours(1))
		(Wait-TestVideoList -Refresh).items.name | Should -Contain '気づかない'
		# 番組が消えたフォルダと、フォルダごと消えたものは、一覧からも消える
		Remove-Item -LiteralPath (Join-Path $script:tvRoot 'save/番組C') -Recurse
		[System.IO.File]::Delete((Join-Path $folder '気づかない.mp4'))
		(Wait-TestVideoList -Refresh).items.Count | Should -Be 2
	}

	It '前にすべて調べてから1週間たっていれば、変わっていないフォルダも調べ直すこと' {
		$old = [DateTime]::UtcNow.AddDays(-2)
		$folder = Join-Path $script:tvRoot 'save/番組A'
		[System.IO.Directory]::SetLastWriteTimeUtc($folder, $old)
		Wait-TestVideoList | Out-Null
		[System.IO.File]::WriteAllText((Join-Path $folder '気づかない.mp4'), 'x')
		[System.IO.Directory]::SetLastWriteTimeUtc($folder, $old)
		$text = Get-TestShared
		$text | Should -Match '"full":\d+'
		Set-TestShared -Text ($text -replace '"full":\d+', ('"full":{0}' -f [DateTimeOffset]::UtcNow.AddDays(-8).ToUnixTimeSeconds()))
		(Wait-TestVideoList -Refresh).items.name | Should -Contain '気づかない'
	}

	It '最初から作り直すと、変わっていないように見えるフォルダも調べ直し、終わるまでは前の一覧を返すこと' {
		$old = [DateTime]::UtcNow.AddDays(-2)
		$folder = Join-Path $script:tvRoot 'save/番組A'
		[System.IO.Directory]::SetLastWriteTimeUtc($folder, $old)
		$before = Wait-TestVideoList
		[System.IO.File]::WriteAllText((Join-Path $folder '気づかない.mp4'), 'x')
		[System.IO.Directory]::SetLastWriteTimeUtc($folder, $old)
		(Wait-TestVideoList -Refresh).items.name | Should -Not -Contain '気づかない'
		$state = Get-WebVideoState -Rebuild
		$state.rebuilding | Should -BeTrue
		$state.version | Should -Be $before.version
		(Wait-TestVideoList).items.name | Should -Contain '気づかない'
		$state = Get-WebVideoState
		$state.rebuilding | Should -BeFalse
		$state.scanning | Should -BeFalse
	}

	It '探している途中や、起動した直後に頼んでも、そのあとで最初から作り直すこと' {
		$old = [DateTime]::UtcNow.AddDays(-2)
		$folder = Join-Path $script:tvRoot 'save/番組A'
		[System.IO.Directory]::SetLastWriteTimeUtc($folder, $old)
		Wait-TestVideoList | Out-Null
		[System.IO.File]::WriteAllText((Join-Path $folder '気づかない.mp4'), 'x')
		[System.IO.Directory]::SetLastWriteTimeUtc($folder, $old)
		Stop-WebVideo
		Initialize-WebGuiState
		(Get-WebVideoState).rebuilding | Should -BeFalse
		(Get-WebVideoState -Rebuild).rebuilding | Should -BeTrue
		(Wait-TestVideoList).items.name | Should -Contain '気づかない'
		(Get-WebVideoState).rebuilding | Should -BeFalse
	}

	It '同じ日時の番組が並んでいても、一覧の番号が変わらないこと' {
		$same = [DateTime]::new(2026, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
		foreach ($i in 1..30) {
			$path = Join-Path $script:tvRoot ('save/番組A/同じ日時{0}.mp4' -f $i)
			[System.IO.File]::WriteAllText($path, 'x')
			[System.IO.File]::SetLastWriteTimeUtc($path, $same)
		}
		$version = (Wait-TestVideoList).version
		foreach ($i in 1..3) { (Wait-TestVideoList -Refresh).version | Should -Be $version }
	}

	Context '起動し直したとき' {
		BeforeEach {
			$script:tvBefore = Wait-TestVideoList
			Stop-WebVideo
			Initialize-WebGuiState
			[System.IO.File]::WriteAllText((Join-Path $script:tvRoot 'dl/追加.mp4'), 'x')
		}

		It '一覧を、自分だけが読めるファイルに残すこと' -Skip:$IsWindows {
			(Get-Item -LiteralPath $script:tvCache).UnixMode | Should -Be '-rw-------'
			Test-Path -LiteralPath ('{0}.tmp' -f $script:tvCache) | Should -BeFalse
		}

		It '前の一覧を先に返し、そのまま探して、新しい一覧に変えること' {
			(Get-WebVideoState).version | Should -Be ''
			$script:webVideoScan.Handle.AsyncWaitHandle.WaitOne(10000) | Should -BeTrue
			$state = Get-WebVideoState
			$state.version | Should -Be $script:tvBefore.version
			$state.scanning | Should -BeTrue
			@(Get-TestVideoItem).Count | Should -Be 2
			(New-WebVideoResponse -Id $script:tvBefore.items[1].id).Stream.Dispose()
			$list = Wait-TestVideoList
			$list.items.Count | Should -Be 3
			$list.version | Should -Not -Be $script:tvBefore.version
		}

		It '<Name>ときは、残した一覧を使わないこと' -ForEach @(
			@{ Name = '壊れている' ; Change = { foreach ($path in $script:tvCache, $script:videoIndexFilePath) { [System.IO.File]::WriteAllText($path, '{"format":4,') } } }
			@{ Name = '保存先が変わった' ; Change = { $script:saveBaseDir = '' ; $script:downloadBaseDir = Join-Path $script:tvRoot 'save' ; Rename-Item -LiteralPath $script:downloadBaseDir -NewName '別の場所' ; $script:downloadBaseDir = Join-Path $script:tvRoot '別の場所' ; [System.IO.File]::WriteAllText((Join-Path $script:downloadBaseDir '追加.mp4'), 'x') } }
			@{ Name = 'ファイルがない' ; Change = { Remove-Item -LiteralPath $script:tvCache, $script:videoIndexFilePath } }
		) {
			. $Change
			Get-WebVideoState | Out-Null
			$script:webVideoScan.Handle.AsyncWaitHandle.WaitOne(10000) | Should -BeTrue
			$state = Get-WebVideoState
			$state.version | Should -Be ''
			$state.scanning | Should -BeTrue
			(Wait-TestVideoList).items.name | Should -Contain '追加'
		}
	}

	Context 'TVerRecのフォルダを、保存先の場所が違うほかのPCと共有しているとき' {
		BeforeEach {
			$script:tvOld = [DateTime]::UtcNow.AddDays(-2)
			$script:tvName = 'ガンバ 第1話'
			New-Item -ItemType Directory -Path (Join-Path $script:tvRoot 'save/ドラマ/ガンバ') -Force | Out-Null
			[System.IO.File]::WriteAllText((Join-Path $script:tvRoot ('save/ドラマ/ガンバ/{0}.mp4' -f $script:tvName)), 'x')
			foreach ($dir in 'save/ドラマ/ガンバ', 'save/ドラマ', 'save/番組A', 'save', 'dl') { [System.IO.Directory]::SetLastWriteTimeUtc((Join-Path $script:tvRoot $dir), $script:tvOld) }
			$script:tvBefore = Wait-TestVideoList
			Stop-WebVideo
			# ほかのPCでは、保存先の場所が違い、このPCだけのファイルもない
			Remove-Item -LiteralPath $script:tvCache
			$script:tvOther = Join-Path $script:tvRoot 'Volumes/別のPC'
			New-Item -ItemType Directory -Path $script:tvOther -Force | Out-Null
			foreach ($dir in 'save', 'dl') { Move-Item -LiteralPath (Join-Path $script:tvRoot $dir) -Destination $script:tvOther }
			$script:saveBaseDir = Join-Path $script:tvOther 'save'
			$script:downloadBaseDir = Join-Path $script:tvOther 'dl'
			Initialize-WebGuiState
		}

		It 'フォルダの場所を、保存先の名前と、その中の場所に分けて残すこと' {
			$text = Get-TestShared
			$text | Should -Not -Match ([Regex]::Escape($script:tvRoot))
			@(($text | ConvertFrom-Json -AsHashtable)['folders'].Keys | Sort-Object) | Should -Be @(@('dl', 'save', 'save/ドラマ', 'save/ドラマ/ガンバ', 'save/番組A') | Sort-Object)
		}

		It '探し終わる前に、ほかのPCの結果から一覧を返し、番組の番号も同じで、開けること' {
			Get-WebVideoState | Out-Null
			$script:webVideoScan.Handle.AsyncWaitHandle.WaitOne(10000) | Should -BeTrue
			$state = Get-WebVideoState
			$state.version | Should -Be $script:tvBefore.version
			$state.scanning | Should -BeTrue
			foreach ($id in $script:tvBefore.items.Where({ $_.playable }).id) {
				$response = New-WebVideoResponse -Id $id
				$response.Status | Should -BeIn 200, 206
				$response.Stream.Dispose()
			}
			(Wait-TestVideoList).version | Should -Be $script:tvBefore.version
		}

		It '日時の細かさがOSで違っても、変わっていないフォルダは調べ直さないこと' {
			$folder = Join-Path $script:tvOther 'save/番組A'
			[System.IO.File]::WriteAllText((Join-Path $folder '気づかない.mp4'), 'x')
			[System.IO.Directory]::SetLastWriteTimeUtc($folder, $script:tvOld.AddMilliseconds(-900))
			(Wait-TestVideoList).items.name | Should -Not -Contain '気づかない'
		}

		It '濁点が別の文字に分かれた名前でも、同じ番組として扱い、開けること' {
			$form = [System.Text.NormalizationForm]::FormD
			$genre = Join-Path $script:tvOther ('save/{0}' -f 'ドラマ'.Normalize($form))
			$series = Join-Path $genre 'ガンバ'.Normalize($form)
			# macOSでは、濁点の形だけが違う名前には直接変えられないので、別の名前を経由する
			$temp = Join-Path $script:tvOther 'temp'
			[System.IO.Directory]::Move((Join-Path $script:tvOther 'save/ドラマ'), $temp)
			[System.IO.Directory]::Move($temp, $genre)
			[System.IO.Directory]::Move((Join-Path $genre 'ガンバ'), $temp)
			[System.IO.Directory]::Move($temp, $series)
			[System.IO.File]::Move((Join-Path $series ('{0}.mp4' -f $script:tvName)), (Join-Path $series ('{0}.mp4' -f $script:tvName.Normalize($form))))
			foreach ($dir in $series, $genre, (Join-Path $script:tvOther 'save')) { [System.IO.Directory]::SetLastWriteTimeUtc($dir, $script:tvOld) }
			$shared = Get-TestShared
			foreach ($i in 1..2) {
				$list = Wait-TestVideoList -Refresh:($i -eq 2)
				@($list.items.id) | Should -Be @($script:tvBefore.items.id)
				$response = New-WebVideoResponse -Id $list.items.Where({ $_.name -ceq $script:tvName })[0].id
				$response.Status | Should -BeIn 200, 206
				$response.Stream.Dispose()
			}
			Get-TestShared | Should -BeExactly $shared
		}

		It 'このPCから開けない保存先の結果は、消さずに残すこと' {
			$script:saveBaseDir = ''
			[System.IO.File]::WriteAllText((Join-Path $script:tvOther 'dl/追加.mp4'), 'x')
			(Wait-TestVideoList).items.Count | Should -Be 2
			$folders = (Get-TestShared | ConvertFrom-Json -AsHashtable)['folders']
			$folders.Keys | Should -Contain 'save/番組A'
			$folders['dl']['files'].Count | Should -Be 2
		}

		It '変わっていなければ、書き直さないこと' {
			$time = [DateTime]::new(2026, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
			[System.IO.File]::SetLastWriteTimeUtc($script:videoIndexFilePath, $time)
			Wait-TestVideoList | Out-Null
			[System.IO.File]::GetLastWriteTimeUtc($script:videoIndexFilePath) | Should -Be $time
			@(Get-ChildItem -LiteralPath $script:tvRoot -Filter '*.tmp').Count | Should -Be 0
		}
	}

	It '「<Path>」の名前は「<Expected>」になること' -ForEach @(
		@{ Path = 'V:\' ; Expected = 'Video' }
		@{ Path = 'v:' ; Expected = 'Video' }
		@{ Path = 'C:\' ; Expected = '' }
		@{ Path = 'X:\' ; Expected = '' }
		@{ Path = 'V:\ドラマ\' ; Expected = 'ドラマ' }
		@{ Path = '\\192.168.1.20\Video\' ; Expected = 'Video' }
		@{ Path = '/Volumes/Video/' ; Expected = 'Video' }
		@{ Path = '/' ; Expected = '' }
	) {
		Mock Get-PSDrive { if ($Name -ne 'X') { [PSCustomObject]@{ DisplayRoot = $(if ($Name -eq 'V') { '\\192.168.1.20\Video' }) } } }
		Get-WebVideoRootName -Path $Path | Should -BeExactly $Expected
	}

	It '見つかる順がOSやディスクで違っても、フォルダと番組を名前の順にそろえること' {
		$root = Join-Path $script:tvRoot '順番'
		$names = 'ち', 'b', 'い', 'B', 'a10', 'あ', 'a2', 'う'
		foreach ($name in $names) { New-Item -ItemType Directory -Path (Join-Path $root ('dir_{0}' -f [Array]::IndexOf($names, $name))) -Force | Out-Null }
		foreach ($name in $names) { [System.IO.File]::WriteAllText((Join-Path $root ('{0}_{1}.mp4' -f $name, [Array]::IndexOf($names, $name))), 'x') }
		$folder = (Find-WebVideoFile -Root $root -RootKey 'root')['root']
		$folder['folders'] -join ',' | Should -BeExactly ((0..7).ForEach({ 'dir_{0}' -f $_ }) -join ',')
		$folder['files'].ForEach({ $_[0] }) -join ',' | Should -BeExactly 'B_3.mp4,a10_4.mp4,a2_6.mp4,b_1.mp4,あ_5.mp4,い_2.mp4,う_7.mp4,ち_0.mp4'
	}

	It '保存先がドライブの一番上(「V:\」や「/」)でも、保存先とフォルダが分かること' -Skip:$IsWindows {
		Mock Find-WebVideoFile { @{ ':/ドラマ/番組D' = @{ path = '/ドラマ/番組D' ; time = 1 ; folders = @() ; files = @(, @('番組D.mp4', 1, 1)) } } }
		$index = New-WebVideoIndex -Root '/' -CachePath '' -SharedPath $script:videoIndexFilePath
		$reader = [System.IO.StreamReader]::new([System.IO.Compression.GZipStream]::new([System.IO.MemoryStream]::new($index.Bytes), [System.IO.Compression.CompressionMode]::Decompress))
		$item = ($reader.ReadToEnd() | ConvertFrom-Json)[0]
		$item.place | Should -Be 0
		$item.parent | Should -Be 'ドラマ'
	}

	It '保存先がドライブの一番上(「V:\」)でも、保存先とフォルダが分かること(Windows)' -Skip:(-not $IsWindows) {
		$drive = [System.IO.Path]::GetPathRoot($script:tvRoot)
		$key = '{0}/ドラマ/番組D' -f $drive.Replace('\', ':')
		Mock Find-WebVideoFile { @{ $key = @{ path = (Join-Path $drive 'ドラマ\番組D') ; time = 1 ; folders = @() ; files = @(, @('番組D.mp4', 1, 1)) } } }
		$index = New-WebVideoIndex -Root $drive -CachePath '' -SharedPath $script:videoIndexFilePath
		$reader = [System.IO.StreamReader]::new([System.IO.Compression.GZipStream]::new([System.IO.MemoryStream]::new($index.Bytes), [System.IO.Compression.CompressionMode]::Decompress))
		$item = ($reader.ReadToEnd() | ConvertFrom-Json)[0]
		$item.place | Should -Be 0
		$item.parent | Should -Be 'ドラマ'
	}

	It '一覧を残せなくても、一覧は返すこと' {
		$script:videoIndexFilePath = Join-Path $script:tvRoot 'ない/video_index.json.gz'
		[System.IO.File]::WriteAllText((Join-Path $script:tvRoot 'private'), 'フォルダを作れないようにする')
		(Wait-TestVideoList).items.Count | Should -Be 2
	}
}

Describe '番組の長さと説明文' {
	BeforeAll {
		# 必要なボックスだけの、小さなmp4を作る
		function script:New-TestBox { Param ([String]$Name, [Byte[]]$Data) $size = [BitConverter]::GetBytes([UInt32]($Data.Length + 8)) ; [Array]::Reverse($size) ; return [Byte[]]($size + [System.Text.Encoding]::GetEncoding(28591).GetBytes($Name) + $Data) }
		function script:New-TestNumber { Param ([UInt32]$Value) $bytes = [BitConverter]::GetBytes($Value) ; [Array]::Reverse($bytes) ; return [Byte[]]$bytes }
		function script:New-TestMp4 {
			Param ([String]$Path, [Int]$Seconds, [String]$Text, [String]$Date, [Switch]$IsLast, [Switch]$IsLong)
			$text4 = { Param ($Name, $Value) New-TestBox $Name (New-TestBox 'data' ([Byte[]]((New-TestNumber 1) + (New-TestNumber 0) + [System.Text.Encoding]::UTF8.GetBytes($Value)))) }
			$ilst = [Byte[]]((& $text4 'desc' '短い') + (& $text4 'ldes' $Text) + (& $text4 "$([Char]0xA9)day" $Date))
			$mvhd = if ($IsLong) { [Byte[]](@([Byte]1) + [Byte[]]::new(19) + (New-TestNumber 1000) + (New-TestNumber 0) + (New-TestNumber ($Seconds * 1000)) + [Byte[]]::new(80)) } else { [Byte[]]([Byte[]]::new(12) + (New-TestNumber 1000) + (New-TestNumber ($Seconds * 1000)) + [Byte[]]::new(80)) }
			$moov = New-TestBox 'moov' ([Byte[]]((New-TestBox 'mvhd' $mvhd) + (New-TestBox 'trak' ([Byte[]]::new(50))) + (New-TestBox 'udta' (New-TestBox 'meta' ([Byte[]]([Byte[]]::new(4) + (New-TestBox 'ilst' $ilst)))))))
			$mdat = New-TestBox 'mdat' ([Byte[]]::new(5000))
			[System.IO.File]::WriteAllBytes($Path, [Byte[]]((New-TestBox 'ftyp' ([Byte[]]::new(8))) + $(if ($IsLast) { $mdat + $moov } else { $moov + $mdat })))
		}
		function script:Wait-TestDetail {
			Wait-TestVideoList | Out-Null
			foreach ($i in 1..200) { if ((Get-WebVideoState).detailed -lt 0) { return } ; Start-Sleep -Milliseconds 50 }
			throw '調べ終わらない'
		}
		$script:tvDetailId = { Param ($Name) (Get-TestVideoItem).Where({ $_.name -eq $Name })[0].id }
	}
	BeforeEach { Reset-TestVideo ; New-TestMp4 -Path $script:tvFile -Seconds 1500 -Text '港町の食堂。ゲスト: 山田花子' -Date '20250206' }
	AfterEach { Stop-WebVideo }

	It '長さ、放送日の年、長いほうの説明文を読むこと(<Name>)' -ForEach @(
		@{ Name = '情報が先頭' ; Option = @{} }
		@{ Name = '情報が末尾' ; Option = @{ IsLast = $true } }
		@{ Name = '長い番組の形式' ; Option = @{ IsLong = $true } }
	) {
		New-TestMp4 -Path $script:tvFile -Seconds 1500 -Text '港町の食堂' -Date '20250206' @Option
		Read-WebVideoDetail -Path $script:tvFile | Should -Be 1500, 2025, '港町の食堂'
	}

	It 'mp4でない内容でも、例外にも、終わらない処理にもならないこと(<Name>)' -ForEach @(
		@{ Name = '空' ; Bytes = @() }
		@{ Name = '大きさが0の並び' ; Bytes = [Byte[]]::new(100) }
		@{ Name = '大きさがファイルより大きい' ; Bytes = [Byte[]](0x7F, 0xFF, 0xFF, 0xFF, 0x6D, 0x6F, 0x6F, 0x76, 0, 0) }
		@{ Name = '大きさが見出しより小さい' ; Bytes = [Byte[]](0, 0, 0, 2, 0x6D, 0x6F, 0x6F, 0x76, 0, 0) }
	) {
		[System.IO.File]::WriteAllBytes($script:tvFile, [Byte[]]$Bytes)
		Read-WebVideoDetail -Path $script:tvFile | Should -Be 0, 0, ''
	}

	It '名前と説明文のどちらからも探せて、すべての言葉が入っている番組だけを返すこと' {
		Wait-TestDetail
		$id = & $script:tvDetailId '番組A 第1話'
		Find-WebVideoText -Text '山田花子' | Should -Be $id
		Find-WebVideoText -Text '番組a　食堂' | Should -Be $id -Because '全角の空白で区切れて、大文字と小文字を区別しない'
		Find-WebVideoText -Text '山田花子 いない人' | Should -BeNullOrEmpty
		Find-WebVideoText -Text ' ' | Should -BeNullOrEmpty
	}

	It '長さと年を、番組の番号ごとに返すこと' {
		Wait-TestDetail
		$response = New-WebVideoDetailResponse
		$reader = [System.IO.StreamReader]::new([System.IO.Compression.GZipStream]::new($response.Stream, [System.IO.Compression.CompressionMode]::Decompress))
		$details = $reader.ReadToEnd() | ConvertFrom-Json -AsHashtable
		$details.Count | Should -Be 1 -Because '分からない番組は送らない'
		$details[(& $script:tvDetailId '番組A 第1話')] | Should -Be 1500, 2025
	}

	It '調べた結果を残し、番組を移しても、読み直さないこと' {
		Wait-TestDetail
		Stop-WebVideo
		$cache = $script:videoDetailFilePath
		# 書きかけの行があっても、ほかの行は使えること
		[System.IO.File]::AppendAllText($cache, "123`t書きかけ")
		# 中身を壊した同じ大きさのファイルに替える。読み直していれば、長さが0になる
		$size = (Get-Item -LiteralPath $script:tvFile).Length
		Remove-Item -LiteralPath $script:tvFile
		New-Item -ItemType Directory -Path (Join-Path $script:tvRoot 'save/ドラマ/番組A') -Force | Out-Null
		[System.IO.File]::WriteAllBytes((Join-Path $script:tvRoot 'save/ドラマ/番組A/番組A 第1話.mp4'), [Byte[]]::new($size))
		Initialize-WebGuiState
		Wait-TestDetail
		$script:webVideoDetail.Found[(& $script:tvDetailId '番組A 第1話')][0] | Should -Be 1500
	}

	It '前の版がこのPCだけに残した結果を、共有のファイルに移すこと' {
		$old = $script:tvCache -replace 'json\z', 'tsv'
		New-Item -ItemType Directory -Path (Split-Path $old -Parent) -Force | Out-Null
		$name = "{0}`t番組A 第1話.mp4" -f (Get-Item -LiteralPath $script:tvFile).Length
		[System.IO.File]::WriteAllText($script:videoDetailFilePath, "1`tほかのPC.mp4`t60`t2024`t説明`t`n5`t書きかけ")
		[System.IO.File]::WriteAllText($old, "$name`t777`t2020`t前の版`t`n1`tほかのPC.mp4`t60`t2024`t説明`t`n")
		Wait-TestDetail
		$script:webVideoDetail.Background.Handle.AsyncWaitHandle.WaitOne(10000) | Should -BeTrue
		$script:webVideoDetail.Found[(& $script:tvDetailId '番組A 第1話')][0] | Should -Be 777
		Test-Path -LiteralPath $old | Should -BeFalse
		$lines = [System.IO.File]::ReadAllLines($script:videoDetailFilePath)
		$lines | Should -Contain "$name`t777`t2020`t前の版`t" -Because '書きかけの行と、つながらない'
		$lines.Where({ $_ -like '*ほかのPC*' }).Count | Should -Be 1
	}

	It 'ほかのPCが書いている間は待ち、結果を失わないこと' {
		$lock = [System.IO.File]::Open($script:videoDetailFilePath, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
		try { Wait-TestDetail } finally { $lock.Dispose() }
		$script:webVideoDetail.Found[(& $script:tvDetailId '番組A 第1話')][0] | Should -Be 1500
	}
}

Describe '番組を見た記録' {
	BeforeEach {
		Reset-TestVideo
		$script:tvId = (Wait-TestVideoList).items.Where({ $_.name -eq '番組A 第1話' })[0].id
	}

	It '記録がなければ、空を返すこと' { (Get-WebWatchRecord).Count | Should -Be 0 }

	It '番組の名前ごとに、最後の記録を返すこと' {
		Save-WebWatchRecord -Data @{ id = $script:tvId ; status = 'watching' ; at = 10 ; of = 300 } | Should -Be 200
		(Get-WebWatchRecord)['番組A 第1話'].at | Should -Be 10
		Save-WebWatchRecord -Data @{ id = $script:tvId ; status = 'watching' ; at = 120 ; of = 300 } | Should -Be 200
		$seen = (Get-WebWatchRecord)['番組A 第1話']
		$seen.at | Should -Be 120
		$seen.of | Should -Be 300
		$seen.done | Should -BeFalse
		Save-WebWatchRecord -Data @{ id = $script:tvId ; status = 'watched' ; at = 0 ; of = 300 } | Should -Be 200
		(Get-WebWatchRecord)['番組A 第1話'].done | Should -BeTrue
	}

	It '記録を消せること' {
		Save-WebWatchRecord -Data @{ id = $script:tvId ; status = 'watched' ; at = 0 ; of = 300 } | Should -Be 200
		Save-WebWatchRecord -Data @{ id = $script:tvId ; status = 'none' ; at = 0 ; of = 0 } | Should -Be 200
		(Get-WebWatchRecord).Count | Should -Be 0
	}

	It 'ほかのPCのTVerRecが書いた記録も、読み直すこと' {
		(Get-WebWatchRecord).Count | Should -Be 0
		Set-Content -LiteralPath $script:watchFilePath -Encoding UTF8 -Value '"updateDate","videoName","position","duration","status"', '"2026-01-01 00:00:00","番組B","5","60","watching"'
		(Get-WebWatchRecord)['番組B'].at | Should -Be 5
	}

	It '濁点が分かれているファイル名も、同じ名前として記録すること' {
		$name = 'ドラマ「が」'
		[System.IO.File]::WriteAllText((Join-Path $script:tvRoot ('save/{0}.mp4' -f $name.Normalize([System.Text.NormalizationForm]::FormD))), 'x')
		$id = (Wait-TestVideoList -Refresh).items.Where({ $_.name.Normalize() -ceq $name })[0].id
		Save-WebWatchRecord -Data @{ id = $id ; status = 'watched' ; at = 0 ; of = 1 } | Should -Be 200
		(Get-WebWatchRecord).ContainsKey($name) | Should -BeTrue
	}

	It '一覧にない番組は404、正しくない内容は400にして、何も書かないこと(<Name>)' -ForEach @(
		@{ Name = '番号がない' ; Data = @{ status = 'watched' ; at = 0 ; of = 1 } ; Expected = 404 }
		@{ Name = '知らない番号' ; Data = @{ id = 'ffffffffffffffff' ; status = 'watched' ; at = 0 ; of = 1 } ; Expected = 404 }
		@{ Name = '知らない状態' ; Data = @{ id = '*' ; status = 'x' ; at = 0 ; of = 1 } ; Expected = 400 }
		@{ Name = '負の位置' ; Data = @{ id = '*' ; status = 'watching' ; at = -1 ; of = 1 } ; Expected = 400 }
		@{ Name = '数字でない長さ' ; Data = @{ id = '*' ; status = 'watching' ; at = 1 ; of = '=1+1' } ; Expected = 400 }
	) {
		if ($Data['id'] -eq '*') { $Data['id'] = $script:tvId }
		Save-WebWatchRecord -Data $Data | Should -Be $Expected
		Test-Path -LiteralPath $script:watchFilePath | Should -BeFalse
	}

	It 'ほかの処理が書き込んでいるときは、409にして、記録を変えないこと' {
		New-Item -ItemType File -Path $script:watchLockFilePath | Out-Null
		Mock Wait-WebFileLock { $false }
		Save-WebWatchRecord -Data @{ id = $script:tvId ; status = 'watched' ; at = 0 ; of = 1 } | Should -Be 409
		Test-Path -LiteralPath $script:watchFilePath | Should -BeFalse
	}

	It 'まとめて視聴済みにでき、取り消せること。見た記録がある番組と、一覧にない番組は、変えないこと' {
		$other = (Wait-TestVideoList).items.Where({ $_.name -eq '新しい番組' })[0].id
		Save-WebWatchRecord -Data @{ id = $script:tvId ; status = 'watching' ; at = 120 ; of = 300 } | Should -Be 200
		$result = Save-WebWatchImport -Id $script:tvId, $other, $other, 'ffffffffffffffff' -Status 'watched'
		$result.status | Should -Be 200
		$result.count | Should -Be 1
		(Get-WebWatchRecord)['番組A 第1話'].at | Should -Be 120 -Because '途中まで見た位置を消さない'
		(Get-WebWatchRecord)['新しい番組'].done | Should -BeTrue
		(Save-WebWatchImport -Id $other -Status 'none').count | Should -Be 1
		(Get-WebWatchRecord).ContainsKey('新しい番組') | Should -BeFalse
	}

	It 'まとめて視聴済みにするとき、正しくない内容は400、書き込み中は409にして、何も書かないこと' {
		(Save-WebWatchImport -Id @() -Status 'watched').status | Should -Be 400
		(Save-WebWatchImport -Id $script:tvId -Status 'watching').status | Should -Be 400
		Mock Wait-WebFileLock { $false }
		(Save-WebWatchImport -Id $script:tvId -Status 'watched').status | Should -Be 409
		Test-Path -LiteralPath $script:watchFilePath | Should -BeFalse
	}

	It '整理すると、番組ごとの最後の行だけが残ること' {
		foreach ($at in 1..6) { Save-WebWatchRecord -Data @{ id = $script:tvId ; status = 'watching' ; at = $at ; of = 300 } | Out-Null }
		Compress-WebWatchRecord -MinRows 7
		@(Import-Csv -LiteralPath $script:watchFilePath).Count | Should -Be 6 -Because '行が少ないうちは、何もしない'
		Compress-WebWatchRecord -MinRows 5
		$rows = @(Import-Csv -LiteralPath $script:watchFilePath)
		$rows.Count | Should -Be 1
		$rows[0].position | Should -Be '6'
		(Get-WebWatchRecord)['番組A 第1話'].at | Should -Be 6
		@(Get-ChildItem -LiteralPath $script:tvRoot -Filter '*.tmp').Count | Should -Be 0
	}
}

Describe '視聴済みの番組の移動' {
	BeforeAll {
		. (Join-Path $script:repoRoot 'src/functions/tverrec_move_functions.ps1')
		function script:Get-LatestHistory {}

		# 視聴済みの番組をダウンロード先に作る
		function script:Add-TestWatched {
			Param ([String]$Path, [String]$Status = 'watched')
			$file = Join-Path $script:downloadBaseDir $Path
			New-Item -ItemType Directory -Path (Split-Path -Parent $file) -Force | Out-Null
			[System.IO.File]::WriteAllText($file, $Path)
			$name = [System.IO.Path]::GetFileNameWithoutExtension($file)
			[PSCustomObject]@{ updateDate = '2027-01-01 00:00:00' ; videoName = $name ; position = 0 ; duration = 0 ; status = $Status } | Export-Csv -LiteralPath $script:watchFilePath -Append -Encoding UTF8
		}
		function script:Wait-TestMove {
			foreach ($i in 1..200) { $state = Get-WebMoveState ; if (!$state.moving) { return $state } ; Start-Sleep -Milliseconds 50 }
			throw '移動が終わらない'
		}
	}

	BeforeEach {
		Reset-TestVideo
		$script:tvSave = (Get-Item -LiteralPath (Join-Path $script:tvRoot 'save')).FullName
		$script:histFilePath = Join-Path $script:tvRoot 'history.csv'
		[System.IO.File]::WriteAllText($script:histFilePath, '')
		Mock Get-LatestHistory { [PSCustomObject]@{ videoPath = '番組A/番組A 検証前.mp4' ; videoValidated = '0' }, [PSCustomObject]@{ videoPath = '番組A/番組A 第2話.mp4' ; videoValidated = '1' } }
	}

	AfterEach { Stop-WebVideo }

	It '視聴済みの番組だけを、フォルダごとにまとめ、移動できない番組を理由ごとに分けること' {
		New-Item -ItemType Directory -Path (Join-Path $script:tvSave 'ドラマ/2026/番組B'), (Join-Path $script:tvSave 'アニメ/番組B') -Force | Out-Null
		foreach ($path in '番組A/番組A 第1話.mp4', '番組A/番組A 第2話.mp4', '番組A/番組A 検証前.mp4', '番組B/番組B.mp4', '番組C/番組C.ts', '直下.mp4') { Add-TestWatched -Path $path }
		Add-TestWatched -Path '番組A/番組A 途中.mp4' -Status 'watching'
		Wait-TestVideoList | Out-Null
		$plan = Get-WebMovePlan
		$plan.groups.name | Should -Be '番組A', '番組B', '番組C'
		$plan.groups[0].videos.name | Should -Be '番組A 第2話'
		$plan.groups[0].matches.path | Should -Be (Join-Path $script:tvSave '番組A')
		$plan.groups[0].matches.text | Should -Be 'save/番組A'
		$plan.groups[1].matches.text | Sort-Object | Should -Be 'save/アニメ/番組B', 'save/ドラマ/2026/番組B' -Because '空のフォルダも候補にする'
		$plan.groups[2].matches.Count | Should -Be 0
		$plan.parents.text | Should -Be 'save', 'save/アニメ', 'save/ドラマ', 'save/ドラマ/2026'
		$plan.groups[0].source | Should -Be (Join-Path $script:downloadBaseDir '番組A')
		$plan.blocked.exists.name | Should -Be '番組A 第1話'
		$plan.blocked.exists.source | Should -Be (Join-Path $script:downloadBaseDir '番組A')
		$plan.blocked.exists.target | Should -Be (Join-Path $script:tvSave '番組A')
		$plan.blocked.unchecked.name | Should -Be '番組A 検証前'
		$plan.blocked.noFolder.name | Should -Be '直下'
		$plan.blocked.noFolder.source | Should -Be $script:downloadBaseDir
	}

	It '履歴のファイルがまだなくても、移動できる番組を返すこと' {
		Add-TestWatched -Path '番組A/番組A 第2話.mp4'
		Remove-Item -LiteralPath $script:histFilePath
		Mock Get-LatestHistory { throw '履歴がない' }
		Wait-TestVideoList | Out-Null
		(Get-WebMovePlan).groups[0].videos.name | Should -Be '番組A 第2話'
	}

	It '字幕と一緒に移動し、フォルダがなければ作ること。見た記録は残り、移動元からはなくなること' {
		Add-TestWatched -Path '番組A/番組A 第2話.mp4'
		Add-TestWatched -Path '番組C/番組C.ts'
		foreach ($name in '番組A 第2話.srt', '番組A 第2話.ja.vtt', '番組A 第20話.srt') { [System.IO.File]::WriteAllText((Join-Path $script:downloadBaseDir ('番組A/{0}' -f $name)), 'x') }
		Wait-TestVideoList | Out-Null
		$plan = Get-WebMovePlan
		$items = @(@{ id = $plan.groups[0].videos[0].id ; folder = $plan.groups[0].matches[0].path }, @{ id = $plan.groups[1].videos[0].id ; folder = $plan.parents[0].path })
		Start-WebVideoMove -Item $items | Should -Be 200
		$state = Wait-TestMove
		$state.moved | Should -Be 2
		$state.failed | Should -BeNullOrEmpty
		$state.bytes | Should -BeGreaterThan 0
		$state.doneBytes | Should -Be $state.bytes
		@(Get-ChildItem -LiteralPath (Join-Path $script:tvSave '番組A') -Name) | Sort-Object | Should -Be (@('番組A 第1話.mp4', '番組A 第2話.ja.vtt', '番組A 第2話.mp4', '番組A 第2話.srt') | Sort-Object)
		[System.IO.File]::ReadAllText((Join-Path $script:tvSave '番組C/番組C.ts')) | Should -Be '番組C/番組C.ts'
		@(Get-ChildItem -LiteralPath (Join-Path $script:downloadBaseDir '番組A') -Name) | Should -Be '番組A 第20話.srt'
		(Wait-TestVideoList -Refresh).items.Where({ $_.name -eq '番組C' }).series | Should -Be '番組C'
		(Get-WebWatchRecord)['番組C'].done | Should -BeTrue
		(Get-WebMovePlan).groups.Count | Should -Be 0
	}

	It '止めるよう頼んだら、次の番組から移動しないこと。使用中のファイルは、待ってやり直すこと' {
		Add-TestWatched -Path '番組A/番組A 第2話.mp4'
		Wait-TestVideoList | Out-Null
		$video = (Get-WebMovePlan).groups[0].videos[0]
		$shared = @{ Stop = $true ; Done = 0 ; Moved = 0 ; Bytes = 1 ; DoneBytes = 0 ; Exists = [System.Collections.ArrayList]::new() ; Failed = [System.Collections.ArrayList]::new() }
		$item = [PSCustomObject]@{ name = $video.name ; path = [String]$script:webVideoIndex.Paths[$video.id] ; folder = (Join-Path $script:tvSave '番組A') ; size = 1 }
		Move-WebVideoFile -Item $item -Shared $shared
		$shared.Done | Should -Be 0
		# 移動先の親がファイルなら、フォルダを作れない。待っている間に直れば、そのまま続ける
		$blocker = Join-Path $script:tvSave 'ふさぐ'
		[System.IO.File]::WriteAllText($blocker, 'x')
		$item.folder = Join-Path $blocker '番組A'
		$shared.Stop = $false
		$script:moveWait = 0
		Mock Start-Sleep { $script:moveWait++ ; [System.IO.File]::Delete($blocker) } -ParameterFilter { $Seconds -eq 2 }
		Move-WebVideoFile -Item $item -Shared $shared
		$script:moveWait | Should -Be 1
		$shared.Failed | Should -BeNullOrEmpty
		$shared.Moved | Should -Be 1
	}

	It '移動の停止は、移動している途中だけ受け付け、画面に伝えること' {
		{ Stop-WebVideoMove } | Should -Not -Throw
		$shared = @{ Total = 2 ; Done = 0 ; Moved = 0 ; Current = '' ; Source = '' ; Target = '' ; Temp = '' ; Bytes = [Int64]1 ; DoneBytes = [Int64]0 ; Exists = [System.Collections.ArrayList]::new() ; Failed = [System.Collections.ArrayList]::new() ; Stop = $false }
		$script:webVideoMove = @{ Shared = $shared ; StartedAt = [DateTimeOffset]::UtcNow ; Background = @{ Handle = @{ IsCompleted = $false } } }
		try {
			(Get-WebMoveState).stopping | Should -BeFalse
			Stop-WebVideoMove
			(Get-WebMoveState).stopping | Should -BeTrue
		} finally { $script:webVideoMove = $null }
	}

	It '移動が終わるまで、スリープを防ぐこと。ほかの処理が動いていれば、移動が終わっても続けること' {
		Mock Start-SleepPrevention {}
		Mock Stop-SleepPrevention {}
		$script:preventSleep = $true
		$script:webRunning = 'btnBulk'
		try {
			Add-TestWatched -Path '番組A/番組A 第2話.mp4'
			Add-TestWatched -Path '番組C/番組C.ts'
			Wait-TestVideoList | Out-Null
			$plan = Get-WebMovePlan
			Start-WebVideoMove -Item @(@{ id = $plan.groups[0].videos[0].id ; folder = $plan.groups[0].matches[0].path }) | Should -Be 200
			Should -Invoke Start-SleepPrevention -Times 1 -Exactly
			Wait-TestMove | Out-Null
			Should -Invoke Stop-SleepPrevention -Times 0 -Exactly
			$script:webRunning = ''
			Start-WebVideoMove -Item @(@{ id = $plan.groups[1].videos[0].id ; folder = $plan.parents[0].path }) | Should -Be 200
			Wait-TestMove | Out-Null
			Should -Invoke Stop-SleepPrevention -Times 1 -Exactly
		} finally { $script:preventSleep = $false ; $script:webRunning = '' }
	}

	It '一覧を作ったあとで、同じ名前のファイルが移動先にできていたら、上書きしないこと' {
		Add-TestWatched -Path '番組A/番組A 第2話.mp4'
		Wait-TestVideoList | Out-Null
		$group = (Get-WebMovePlan).groups[0]
		$target = Join-Path $script:tvSave '番組A/番組A 第2話.mp4'
		[System.IO.File]::WriteAllText($target, '先にあった番組')
		Start-WebVideoMove -Item @(@{ id = $group.videos[0].id ; folder = $group.matches[0].path }) | Should -Be 200
		$state = Wait-TestMove
		$state.moved | Should -Be 0
		$state.exists.name | Should -Be '番組A 第2話'
		$state.exists.target | Should -Be (Join-Path $script:tvSave '番組A')
		$state.bytes | Should -Be 0 -Because '移動しなかった番組は、全体の大きさに入れない'
		[System.IO.File]::ReadAllText($target) | Should -Be '先にあった番組'
		Test-Path -LiteralPath (Join-Path $script:downloadBaseDir '番組A/番組A 第2話.mp4') | Should -BeTrue
	}

	It '元のファイルがなくなっていたら、理由を返し、書きかけを残さないこと' {
		Add-TestWatched -Path '番組A/番組A 第2話.mp4'
		Wait-TestVideoList | Out-Null
		$group = (Get-WebMovePlan).groups[0]
		Remove-Item -LiteralPath (Join-Path $script:downloadBaseDir '番組A/番組A 第2話.mp4')
		Start-WebVideoMove -Item @(@{ id = $group.videos[0].id ; folder = $group.matches[0].path }) | Should -Be 200
		(Wait-TestMove).failed.name | Should -BeLike '番組A 第2話: *'
		@(Get-ChildItem -LiteralPath (Join-Path $script:tvSave '番組A') -Name) | Should -Be '番組A 第1話.mp4'
	}

	It '移動している途中は、書きかけのファイルの大きさまで数え、終わる見込みを返すこと' -Skip:$IsWindows {
		$temp = Join-Path $script:tvSave '途中.mp4.moving'
		[System.IO.File]::WriteAllBytes($temp, [Byte[]]::new(50))
		$shared = @{ Total = 2 ; Done = 1 ; Moved = 1 ; Current = '途中' ; Source = 'a' ; Target = 'b' ; Temp = $temp ; Bytes = [Int64]400 ; DoneBytes = [Int64]150 ; Exists = [System.Collections.ArrayList]::new() ; Failed = [System.Collections.ArrayList]::new() ; Stop = $false }
		$script:webVideoMove = @{ Shared = $shared ; StartedAt = [DateTimeOffset]::UtcNow.AddSeconds(-60) ; Background = @{ Handle = @{ IsCompleted = $false } } }
		try {
			$state = Get-WebMoveState
			$state.moving | Should -BeTrue
			$state.doneBytes | Should -Be 200
			($state.endAt - [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()) / 1000 | Should -BeGreaterThan 55
			($state.endAt - [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()) / 1000 | Should -BeLessThan 65
			(Get-WebStateData).moving | Should -BeTrue -Because 'どの画面でも、移動中と分かるようにする'
			$script:webVideoMove.StartedAt = [DateTimeOffset]::UtcNow
			(Get-WebMoveState).endAt | Should -Be 0 -Because '始めてすぐは、見込みがあてにならない'
		} finally { $script:webVideoMove = $null }
	}

	It '候補にない移動先と、移動できない番組は、断ること。移動している途中は409にすること' {
		Add-TestWatched -Path '番組A/番組A 第2話.mp4'
		Add-TestWatched -Path '番組A/番組A 検証前.mp4'
		$items = (Wait-TestVideoList).items
		$id = $items.Where({ $_.name -eq '番組A 第2話' })[0].id
		$matched = Join-Path $script:tvSave '番組A'
		Start-WebVideoMove -Item @() | Should -Be 400
		Start-WebVideoMove -Item @(@{ id = $id ; folder = (Join-Path $script:tvRoot 'outside') }) | Should -Be 400
		Start-WebVideoMove -Item @(@{ id = $id ; folder = $script:tvSave }) | Should -Be 400 -Because '同じ名前のフォルダがあれば、そこにしか移動しない'
		Start-WebVideoMove -Item @(@{ id = $items.Where({ $_.name -eq '番組A 検証前' })[0].id ; folder = $matched }) | Should -Be 400
		Test-Path -LiteralPath (Join-Path $script:downloadBaseDir '番組A/番組A 第2話.mp4') | Should -BeTrue
		Mock Test-WebVideoMoving { $true }
		Start-WebVideoMove -Item @(@{ id = $id ; folder = $matched }) | Should -Be 409
	}
}

Describe '保存先の見分け' {
	BeforeEach { Reset-TestVideo }

	It '番組ごとに、どの保存先にあるかを返すこと' {
		$items = (Wait-TestVideoList).items
		(Get-WebVideoState).places | Should -Be 'save', 'dl'
		$items.Where({ $_.name -eq '番組A 第1話' })[0].place | Should -Be 0
		$items.Where({ $_.name -eq '新しい番組' })[0].place | Should -Be 1
	}

	It '保存先が入れ子になっているときは、内側の保存先の番組にすること' {
		$script:downloadBaseDir = Join-Path $script:tvRoot 'save/番組A'
		(Wait-TestVideoList).items.Where({ $_.name -eq '番組A 第1話' })[0].place | Should -Be 1
	}

	It '同じ名前の保存先は、場所で見分けられること' {
		New-Item -ItemType Directory -Path (Join-Path $script:tvRoot 'outside/dl') | Out-Null
		$script:saveBaseDir = Join-Path $script:tvRoot 'outside/dl'
		Wait-TestVideoList | Out-Null
		(Get-WebVideoState).places | Should -Be $script:saveBaseDir, $script:downloadBaseDir
	}
}

Describe 'Get-WebByteRange' {
	It '「<Range>」は、<Status>で、<Offset>から<Length>バイト' -ForEach @(
		@{ Range = '' ; Status = 200 ; Offset = 0 ; Length = 1000 }
		@{ Range = 'bytes=0-1' ; Status = 206 ; Offset = 0 ; Length = 2 }
		@{ Range = 'bytes=100-' ; Status = 206 ; Offset = 100 ; Length = 900 }
		@{ Range = 'bytes=990-5000' ; Status = 206 ; Offset = 990 ; Length = 10 }
		@{ Range = 'bytes=-10' ; Status = 206 ; Offset = 990 ; Length = 10 }
		@{ Range = 'bytes=-5000' ; Status = 206 ; Offset = 0 ; Length = 1000 }
		@{ Range = 'bytes=1000-' ; Status = 416 ; Offset = 0 ; Length = 0 }
		@{ Range = 'bytes=-0' ; Status = 416 ; Offset = 0 ; Length = 0 }
		@{ Range = 'bytes=5-2' ; Status = 200 ; Offset = 0 ; Length = 1000 }
		@{ Range = 'bytes=0-1,5-6' ; Status = 200 ; Offset = 0 ; Length = 1000 }
		@{ Range = 'bytes=-' ; Status = 200 ; Offset = 0 ; Length = 1000 }
	) {
		$part = Get-WebByteRange -Range $Range -Size 1000
		$part.Status | Should -Be $Status
		$part.Offset | Should -Be $Offset
		$part.Length | Should -Be $Length
	}
}

Describe '番組の送信' {
	BeforeEach {
		Reset-TestVideo
		$script:tvGui = Start-WebListener -Port 18900 -MaxTry 100
		$script:tvPath = '/api/video/{0}' -f (Wait-TestVideoList).items[1].id
		$script:tvCookie = @{ Cookie = '{0}={1}' -f $script:webCookieName, $script:webToken }
	}
	AfterEach { Stop-WebGui -Listener $script:tvGui.Listener }

	It '全体と、途中の範囲を、そのまま送ること' {
		$whole = Invoke-TestHttp -Gui $script:tvGui -Path $script:tvPath -Headers $script:tvCookie
		$whole.Status | Should -Be 200
		[Convert]::ToBase64String($whole.Bytes) | Should -BeExactly ([Convert]::ToBase64String($script:tvBytes))
		$part = Invoke-TestHttp -Gui $script:tvGui -Path $script:tvPath -Headers ($script:tvCookie + @{ Range = 'bytes=300000-300099' })
		$part.Status | Should -Be 206
		$part.Range | Should -Be 'bytes 300000-300099/512000'
		$part.Bytes | Should -Be $script:tvBytes[300000..300099]
	}

	It '合言葉がないとき、一覧にない番号、移動されたファイルは、送らないこと' {
		(Invoke-TestHttp -Gui $script:tvGui -Path $script:tvPath).Status | Should -Be 401
		(Invoke-TestHttp -Gui $script:tvGui -Path '/api/video/0000000000000000' -Headers $script:tvCookie).Status | Should -Be 404
		Remove-Item -LiteralPath $script:tvFile
		(Invoke-TestHttp -Gui $script:tvGui -Path $script:tvPath -Headers $script:tvCookie).Status | Should -Be 404
	}

	It '受け取りが止まっている再生があっても、ほかの要求に応えること' {
		$big = [System.IO.File]::Create((Join-Path $script:tvRoot 'dl/大きい番組.mp4')) ; $big.SetLength(200MB) ; $big.Dispose()
		$id = (Wait-TestVideoList -Refresh).items.Where({ $_.name -eq '大きい番組' })[0].id
		$socket = [System.Net.Sockets.TcpClient]::new('127.0.0.1', $script:tvGui.Port)
		try {
			$bytes = [System.Text.Encoding]::ASCII.GetBytes(("GET /api/video/{0} HTTP/1.1`r`nHost: 127.0.0.1:{1}`r`nCookie: {2}`r`n`r`n" -f $id, $script:tvGui.Port, $script:tvCookie.Cookie))
			$socket.GetStream().Write($bytes, 0, $bytes.Length)
			(Invoke-TestHttp -Gui $script:tvGui -Path $script:tvPath -Headers $script:tvCookie).Bytes.Length | Should -Be $script:tvBytes.Length
		} finally { $socket.Dispose() }
	}
}

Describe 'ほかの端末から開く' {
	BeforeAll {
		$script:trName = 'mini.example.ts.net'
		function script:Start-TestRemote {
			foreach ($port in 19100..19150) { if (Start-WebRemote -Port $port -TargetPort $script:tvGui.Port -TokenPath $script:trTokenPath 3>$null) { $script:trPort = $port ; return $true } }
			return $false
		}
	}
	BeforeEach {
		Reset-TestVideo
		$script:trTokenPath = Join-Path $script:tvRoot 'token/remote.txt'
		$script:tvGui = Start-WebListener -Port 18900 -MaxTry 100
	}
	AfterEach { Stop-WebGui -Listener $script:tvGui.Listener }

	It '設定が空なら、中継を始めないこと' {
		Start-WebRemote -Port 19100 -TargetPort $script:tvGui.Port -TokenPath $script:trTokenPath | Should -BeFalse
		$script:webRemoteRelay | Should -BeNullOrEmpty
		Get-WebRemoteUrl | Should -BeNullOrEmpty
		Test-Path -LiteralPath $script:trTokenPath | Should -BeFalse
	}

	It '設定から、名前だけを取り出すこと' {
		Get-WebRemoteHost -Text ' https://Mini.Example.ts.net/ ; pc.example.ts.net:8443;;http://bad/;a b;*' | Should -Be @('mini.example.ts.net', 'pc.example.ts.net:8443')
	}

	Context '名前を設定したとき' {
		BeforeEach {
			$script:guiRemoteHost = $script:trName
			Start-TestRemote | Should -BeTrue
			$script:trCookie = @{ Host = $script:trName ; Cookie = 'tverrec_remote={0}' -f $script:webRemoteToken }
		}

		It '合言葉付きのURLを開くと、長く残るCookieを渡し、番組も送れること' {
			$login = Invoke-TestHttp -Gui $script:tvGui -Port $script:trPort -Path ('/?token={0}' -f $script:webRemoteToken) -Headers @{ Host = $script:trName }
			$login.Status | Should -Be 302
			$login.Cookie | Should -Match '; HttpOnly; Secure; SameSite=Strict; Max-Age=\d+'
			$id = (Wait-TestVideoList).items[1].id
			$part = Invoke-TestHttp -Gui $script:tvGui -Port $script:trPort -Path ('/api/video/{0}' -f $id) -Headers ($script:trCookie + @{ Range = 'bytes=10-19' })
			$part.Status | Should -Be 206
			$part.Bytes | Should -Be $script:tvBytes[10..19]
		}

		It '合言葉がないときは、入力する画面を返すこと' {
			$page = Invoke-TestHttp -Gui $script:tvGui -Port $script:trPort -Headers @{ Host = $script:trName }
			$page.Status | Should -Be 401
			$html = [System.Text.Encoding]::UTF8.GetString($page.Bytes)
			$html | Should -Match 'name="token"'
			$html | Should -Not -Match '\{Web'
		}

		It '<Name>は、断ること' -ForEach @(
			@{ Name = '違う名前' ; Add = @{ Host = 'evil.example' } }
			@{ Name = 'このPCの名前' ; Add = @{ Host = '127.0.0.1' } }
			@{ Name = '別のサイトからの要求' ; Add = @{ Origin = 'https://evil.example' } }
			@{ Name = 'インターネットへの公開を通った要求' ; Add = @{ 'Tailscale-Funnel-Request' = '?1' } }
		) {
			$headers = $script:trCookie.Clone()
			foreach ($key in $Add.Keys) { $headers[$key] = $Add[$key] }
			(Invoke-TestHttp -Gui $script:tvGui -Port $script:trPort -Headers $headers).Status | Should -Be 403
		}

		It 'このPCの合言葉は、ほかの端末では使えず、逆も使えないこと' {
			(Invoke-TestHttp -Gui $script:tvGui -Port $script:trPort -Path '/api/init' -Headers @{ Host = $script:trName ; Cookie = 'tverrec_remote={0}' -f $script:webToken }).Status | Should -Be 401
			(Invoke-TestHttp -Gui $script:tvGui -Path '/api/init' -Headers @{ Cookie = '{0}={1}' -f $script:webCookieName, $script:webRemoteToken }).Status | Should -Be 401
		}

		It '中継を通ったふりをした要求は、このPCからの要求として扱うこと' {
			$headers = @{ Cookie = $script:trCookie.Cookie ; 'X-TVerRec-Host' = $script:trName ; 'X-TVerRec-Gate' = 'x' }
			(Invoke-TestHttp -Gui $script:tvGui -Path '/api/init' -Headers $headers).Status | Should -Be 401
		}

		It 'ほかの端末からは、終了できず、合言葉付きのURLも見られないこと' {
			(Invoke-TestHttp -Gui $script:tvGui -Port $script:trPort -Path '/api/exit' -Method 'POST' -Headers ($script:trCookie + @{ 'X-TVerRec' = '1' })).Status | Should -Be 403
			$script:webExitRequested | Should -BeFalse
			(Invoke-TestHttp -Gui $script:tvGui -Port $script:trPort -Path '/api/remote' -Headers $script:trCookie).Status | Should -Be 403
		}

		It '合言葉は、起動し直しても変わらず、自分だけが読めるファイルに残すこと' -Skip:$IsWindows {
			$token = $script:webRemoteToken
			[String][System.IO.File]::GetUnixFileMode($script:trTokenPath) | Should -Be 'UserWrite, UserRead'
			Stop-WebRemote
			Start-TestRemote | Should -BeTrue
			$script:webRemoteToken | Should -BeExactly $token
		}
	}
}

Describe 'ConvertTo-WebRemoteHead' {
	It '宛先を書き換え、外から届いた合図を捨てること' {
		$head = ConvertTo-WebRemoteHead -Head "GET /a?b=1 HTTP/1.1`r`nhost: mini.example`r`nConnection: keep-alive`r`nx-tverrec-gate: fake`r`nX-TVerRec-Host: fake`r`nCookie: a=b`r`n`r`n" -TargetPort 8765 -Gate 'g'
		$head | Should -BeExactly "GET /a?b=1 HTTP/1.1`r`nCookie: a=b`r`nHost: 127.0.0.1:8765`r`nX-TVerRec-Host: mini.example`r`nX-TVerRec-Gate: g`r`nConnection: close`r`n`r`n"
	}

	It '正しくない要求は、空文字列にすること(<Head>)' -ForEach @(
		@{ Head = "GET http://evil/ HTTP/1.1`r`nHost: a`r`n`r`n" }
		@{ Head = "GET / HTTP/1.1`r`n`r`n" }
		@{ Head = "GET / HTTP/1.1`r`nHost: a`r`nHost: b`r`n`r`n" }
		@{ Head = "GET / HTTP/1.1`r`nHost: a`r`n folded`r`n`r`n" }
		@{ Head = "GET / HTTP/1.1`r`nHost: a`nX-TVerRec-Gate: x`r`n`r`n" }
	) { ConvertTo-WebRemoteHead -Head $Head -TargetPort 1 -Gate 'g' | Should -BeExactly '' }
}

Describe 'Invoke-WebRemoteRelay (ほかの端末からの要求の中継)' {
	It '届いた要求を書き換えてGUIに渡して、GUIの応答を返し、正しくない要求と、先頭が届かない接続は切ること' {
		$relayListener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
		$relayListener.Start()
		$guiListener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
		$guiListener.Start()
		$shared = [Hashtable]::Synchronized(@{ Stop = $false ; Received = '' ; Answer = '' ; BadClosed = $false ; SilentClosed = $false })
		# GUIの代わりと、ほかの端末の代わりを、別のスレッドで動かす(中継は、テストと同じスレッドで動かす)
		$peer = Start-ThreadJob -ArgumentList $relayListener.LocalEndpoint.Port, $guiListener, $shared -ScriptBlock {
			Param ($relayPort, $guiListener, $shared)
			$latin1 = [System.Text.Encoding]::GetEncoding(28591)
			function Read-ToEnd {
				Param ($Stream)
				$buffer = [Byte[]]::new(65536)
				$text = ''
				while (($count = $Stream.Read($buffer, 0, $buffer.Length)) -gt 0) { $text += $latin1.GetString($buffer, 0, $count) }
				return $text
			}
			try {
				# 正しい要求(本文の始まりも、先頭と一緒に送る)
				$client = [System.Net.Sockets.TcpClient]::new('127.0.0.1', $relayPort)
				$client.ReceiveTimeout = 10000
				$bytes = $latin1.GetBytes("POST /abc/api/x HTTP/1.1`r`nHost: mini.example`r`nX-Forwarded-For: 100.64.0.2`r`nContent-Length: 4`r`n`r`nBODY")
				$client.GetStream().Write($bytes, 0, $bytes.Length)
				$gui = $guiListener.AcceptTcpClient()
				$gui.ReceiveTimeout = 10000
				$buffer = [Byte[]]::new(65536)
				$count = $gui.GetStream().Read($buffer, 0, $buffer.Length)
				$shared.Received = $latin1.GetString($buffer, 0, $count)
				$bytes = $latin1.GetBytes("HTTP/1.1 200 OK`r`nContent-Length: 2`r`nConnection: close`r`n`r`nOK")
				$gui.GetStream().Write($bytes, 0, $bytes.Length)
				$gui.Close()
				$shared.Answer = Read-ToEnd -Stream $client.GetStream()
				$client.Close()
				# 正しくない要求(宛先がない)
				$client = [System.Net.Sockets.TcpClient]::new('127.0.0.1', $relayPort)
				$client.ReceiveTimeout = 10000
				$bytes = $latin1.GetBytes("GET /abc/ HTTP/1.1`r`n`r`n")
				$client.GetStream().Write($bytes, 0, $bytes.Length)
				$shared.BadClosed = ((Read-ToEnd -Stream $client.GetStream()) -eq '')
				$client.Close()
				# 何も送らない接続(待つ時間を過ぎたら切られる)
				$client = [System.Net.Sockets.TcpClient]::new('127.0.0.1', $relayPort)
				$client.ReceiveTimeout = 10000
				$shared.SilentClosed = ((Read-ToEnd -Stream $client.GetStream()) -eq '')
				$client.Close()
			} catch { $shared.Error = [String]$_ }
			finally { $shared.Stop = $true }
		}
		# 相手のスレッドが止まっても、テストが終わるようにする
		$watchdog = Start-ThreadJob -ArgumentList $shared -ScriptBlock { Param ($shared) ; for ($i = 0 ; ($i -lt 300) -and !$shared.Stop ; $i++) { Start-Sleep -Milliseconds 100 } ; $shared.Stop = $true }
		try { Invoke-WebRemoteRelay -Listener $relayListener -TargetPort $guiListener.LocalEndpoint.Port -Gate 'gate' -Secret 'abc' -Shared $shared -HeadSec 1 }
		finally {
			$guiListener.Stop()
			$peer, $watchdog | Wait-Job -Timeout 10 | Out-Null
			$peer, $watchdog | Remove-Job -Force
		}
		$shared['Error'] | Should -BeNullOrEmpty
		$shared.Received | Should -Match '(?s)^POST /api/x HTTP/1\.1\r\n.*X-TVerRec-Peer: 100\.64\.0\.2\r\n.*X-TVerRec-Host: mini\.example\r\n.*X-TVerRec-Gate: gate\r\n.*\r\n\r\nBODY$'
		$shared.Answer | Should -Match '(?s)^HTTP/1\.1 200 OK.*\r\n\r\nOK$'
		$shared.BadClosed | Should -BeTrue
		$shared.SilentClosed | Should -BeTrue
	}
}

Describe 'Update-WebVideoDetail (番組の長さと説明文を調べる処理)' {
	BeforeEach {
		$script:detailDir = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:detailDir | Out-Null
		$script:detailPath = Join-Path $script:detailDir 'video_detail.tsv'
		$script:detailOldPath = Join-Path $script:detailDir 'old_detail.tsv'
		$root = Join-Path $script:detailDir '番組'
		$script:detailIndex = [PSCustomObject]@{
			Order = @(0, 1, 2, 3, 4)
			Paths = @((Join-Path $root 'a.mp4'), (Join-Path $root 'b.mp4'), (Join-Path $root 'c.mkv'), (Join-Path $root 'd.mp4'), (Join-Path $root 'e.mp4'))
			Sizes = @(10, 20, 30, 40, 50)
		}
		Mock Resolve-WebVideoPath { $Path }
		Mock Read-WebVideoDetail { if ($Path -like '*e.mp4') { throw '開けません' } ; , @(30, 2026, "説明`n  D") }
	}
	It '前に調べた結果と、前の版がこのPCに残した結果を使い、まだの番組(mp4)だけを調べて、結果をファイルに書き足すこと' {
		[System.IO.File]::WriteAllText($script:detailPath, "10`ta.mp4`t60`t2025`t説明A`t`n書きかけの行")
		[System.IO.File]::WriteAllText($script:detailOldPath, "20`tb.mp4`t120`t2024`t説明B`t`n")
		$known = @{}
		$found = @{}
		$shared = @{ Checked = 0 ; IsDone = $false ; Stop = $false }
		Update-WebVideoDetail -Index $script:detailIndex -Path $script:detailPath -OldPath $script:detailOldPath -Known $known -Found $found -Shared $shared
		$shared.IsDone | Should -BeTrue
		$shared.Checked | Should -Be 5
		$found[0][0..2] | Should -Be @(60, 2025, '説明A')
		$found[0][3] | Should -Be '番組 a 説明a'
		$found[1][0..2] | Should -Be @(120, 2024, '説明B')
		# mp4ではない番組と、開けなかった番組は、長さなしにする
		$found[2][0..2] | Should -Be @(0, 0, '')
		$found[4][0..2] | Should -Be @(0, 0, '')
		# 説明文の改行と続いた空白は、1つの空白にする
		$found[3][0..2] | Should -Be @(30, 2026, '説明 D')
		Should -Invoke Read-WebVideoDetail -Times 2 -Exactly
		# 前の版のファイルの結果は、共有のファイルに移して、消す
		Test-Path -LiteralPath $script:detailOldPath | Should -BeFalse
		$lines = @([System.IO.File]::ReadAllLines($script:detailPath))
		$lines | Should -Contain "20`tb.mp4`t120`t2024`t説明B`t"
		$lines | Should -Contain "40`td.mp4`t30`t2026`t説明 D`t"
		$lines.Where({ $_ -like "50`t*" }).Count | Should -Be 0
		# 書きかけの行とは、つなげない
		$lines | Should -Contain '書きかけの行'
	}
	It '止める合図があれば、調べずに終わること' {
		$found = @{}
		$shared = @{ Checked = 0 ; IsDone = $false ; Stop = $true }
		Update-WebVideoDetail -Index $script:detailIndex -Path $script:detailPath -Known @{} -Found $found -Shared $shared
		$shared.Checked | Should -Be 0
		$shared.IsDone | Should -BeFalse
		Should -Invoke Read-WebVideoDetail -Times 0 -Exactly
	}
}

Describe 'Invoke-WebStreamPump (番組を少しずつ送る処理)' {
	It '渡されたファイルを、指定した大きさずつ読んで最後まで送り、途中で短くなったファイルと、受け取られないままの送信は打ち切ること' {
		$shared = [Hashtable]::Synchronized(@{ Queue = [System.Collections.Concurrent.ConcurrentQueue[Object]]::new() ; Signal = [System.Threading.SemaphoreSlim]::new(0) ; Stop = $false ; Done = 0 })
		# ブラウザーへの応答の代わり。閉じたか、打ち切ったかを覚える
		function New-FakeContext {
			Param ($Shared, $OutputStream)
			$response = [PSCustomObject]@{ OutputStream = $OutputStream ; State = '' ; Shared = $Shared }
			$response | Add-Member -MemberType ScriptMethod -Name Close -Value { $this.State = 'closed' ; $this.Shared.Done++ ; if ($this.Shared.Done -ge 3) { $this.Shared.Stop = $true } }
			$response | Add-Member -MemberType ScriptMethod -Name Abort -Value { if ($this.State -eq '') { $this.State = 'aborted' ; $this.Shared.Done++ ; if ($this.Shared.Done -ge 3) { $this.Shared.Stop = $true } } }
			return [PSCustomObject]@{ Response = $response }
		}
		$whole = New-FakeContext -Shared $shared -OutputStream ([System.IO.MemoryStream]::new())
		$short = New-FakeContext -Shared $shared -OutputStream ([System.IO.MemoryStream]::new())
		# 受け取らないブラウザーの代わりに、書き込みが終わらない出力先を使う
		$stuckTask = [System.Threading.Tasks.TaskCompletionSource[Object]]::new()
		$stuckStream = [PSCustomObject]@{ Task = $stuckTask.Task }
		$stuckStream | Add-Member -MemberType ScriptMethod -Name WriteAsync -Value { $this.Task }
		$stuck = New-FakeContext -Shared $shared -OutputStream $stuckStream
		$shared.Queue.Enqueue(@{ Context = $whole ; Stream = [System.IO.MemoryStream]::new([Byte[]](1..10)) ; Length = 10 })
		$shared.Queue.Enqueue(@{ Context = $short ; Stream = [System.IO.MemoryStream]::new([Byte[]](1..3)) ; Length = 10 })
		$shared.Queue.Enqueue(@{ Context = $stuck ; Stream = [System.IO.MemoryStream]::new([Byte[]](1..4)) ; Length = 4 })
		$shared.Signal.Release() | Out-Null
		# 止まらなくなっても、テストが終わるようにする
		$watchdog = Start-ThreadJob -ArgumentList $shared -ScriptBlock { Param ($shared) ; for ($i = 0 ; ($i -lt 200) -and !$shared.Stop ; $i++) { Start-Sleep -Milliseconds 100 } ; $shared.Stop = $true ; $shared.Signal.Release() | Out-Null }
		Invoke-WebStreamPump -Shared $shared -ChunkBytes 4 -IdleSec 1
		$watchdog | Wait-Job -Timeout 5 | Out-Null
		$watchdog | Remove-Job -Force
		$whole.Response.State | Should -Be 'closed'
		$whole.Response.OutputStream.ToArray() | Should -Be ([Byte[]](1..10))
		$short.Response.State | Should -Be 'aborted'
		$short.Response.OutputStream.ToArray() | Should -Be ([Byte[]](1..3))
		$stuck.Response.State | Should -Be 'aborted'
	}
}
