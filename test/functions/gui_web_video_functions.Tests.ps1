Import-Module Pester -MinimumVersion 6.0

# * ほかのブラウザー版GUIのテストと同じ理由で、Windowsでは実行しない(gui_web_functions.Tests.ps1の先頭を参照)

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
	foreach ($name in 'gui_web_instance_functions', 'gui_web_functions', 'gui_web_video_functions', 'gui_web_remote_functions') { . (Join-Path $script:repoRoot ('src/gui/{0}.ps1' -f $name)) }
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
		$script:watchLockFilePath = Join-Path $script:tvRoot 'watch.lock'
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

Describe '番組の一覧' -Skip:$IsWindows {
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
		$text = [System.IO.File]::ReadAllText($script:tvCache)
		$text | Should -Match '"full":\d+'
		[System.IO.File]::WriteAllText($script:tvCache, ($text -replace '"full":\d+', ('"full":{0}' -f [DateTimeOffset]::UtcNow.AddDays(-8).ToUnixTimeSeconds())))
		(Wait-TestVideoList -Refresh).items.name | Should -Contain '気づかない'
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

		It '一覧を、自分だけが読めるファイルに残すこと' {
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
			@{ Name = '壊れている' ; Change = { [System.IO.File]::WriteAllText($script:tvCache, '{"format":2,') } }
			@{ Name = '保存先が変わった' ; Change = { $script:saveBaseDir = '' } }
			@{ Name = 'ファイルがない' ; Change = { Remove-Item -LiteralPath $script:tvCache } }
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

	It '一覧を残せなくても、一覧は返すこと' {
		[System.IO.File]::WriteAllText((Join-Path $script:tvRoot 'private'), 'フォルダを作れないようにする')
		(Wait-TestVideoList).items.Count | Should -Be 2
	}
}

Describe '番組の長さと説明文' -Skip:$IsWindows {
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
		$cache = $script:tvCache -replace 'json\z', 'tsv'
		(Get-Item -LiteralPath $cache).UnixFileMode | Should -Be ([System.IO.UnixFileMode]'UserRead, UserWrite')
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

	It '番組を分けているフォルダを返すこと(番組のフォルダそのものは、含めない)' {
		New-Item -ItemType Directory -Path (Join-Path $script:tvRoot 'save/ドラマ/2025年/番組B') -Force | Out-Null
		[System.IO.File]::WriteAllText((Join-Path $script:tvRoot 'save/ドラマ/2025年/番組B/番組B.mp4'), 'x')
		$items = (Wait-TestVideoList).items
		$items.Where({ $_.name -eq '番組B' })[0].group | Should -Be 'ドラマ'
		$items.Where({ $_.name -eq '番組A 第1話' })[0].group | Should -Be ''
		$items.Where({ $_.name -eq '新しい番組' })[0].group | Should -Be ''
	}
}

Describe '番組を見た記録' -Skip:$IsWindows {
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

Describe '保存先の見分け' -Skip:$IsWindows {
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

Describe 'Get-WebByteRange' -Skip:$IsWindows {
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

Describe '番組の送信' -Skip:$IsWindows {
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

Describe 'ほかの端末から開く' -Skip:$IsWindows {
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

		It '合言葉は、起動し直しても変わらず、自分だけが読めるファイルに残すこと' {
			$token = $script:webRemoteToken
			[String][System.IO.File]::GetUnixFileMode($script:trTokenPath) | Should -Be 'UserWrite, UserRead'
			Stop-WebRemote
			Start-TestRemote | Should -BeTrue
			$script:webRemoteToken | Should -BeExactly $token
		}
	}
}

Describe 'ConvertTo-WebRemoteHead' -Skip:$IsWindows {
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
