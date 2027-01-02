Import-Module Pester -MinimumVersion 6.0

# * ブラウザー版GUIのテストは、Windowsでも実行する。Windowsにない道具(chmod、sh、ファイルの権限など)を使うテストだけ、個別に -Skip:$IsWindows を付けている

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$script:scriptRoot = Convert-Path (Join-Path $script:repoRoot 'src')
	$script:msg = (Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json).'ja-JP'
	$script:appVersion = '0.0.0'
	$script:confDir = $TestDrive
	foreach ($name in 'common_system', 'common_file', 'common_time', 'tver_format', 'tverrec_history', 'tverrec_ignore', 'tverrec_stats', 'tverrec_cleanup', 'tverrec_destination') { . (Join-Path $script:repoRoot ('src/functions/{0}_functions.ps1' -f $name)) }
	. (Join-Path $script:repoRoot 'src/gui/gui_web_functions.ps1')
	foreach ($name in 'instance', 'server', 'job', 'video', 'remote', 'tailscale', 'keyword', 'stats', 'mcp', 'assist', 'library', 'player') {
		$path = Join-Path $script:repoRoot ('src/gui/gui_web_{0}_functions.ps1' -f $name)
		if (Test-Path -LiteralPath $path) { . $path }
	}
	Write-Host ('　テスト対象の関数を読み込みました')

	# 字幕が3つ(1秒、5秒、12秒)だけ入ったmp4。gzipで圧縮したもの
	$gzip = [System.IO.Compression.GZipStream]::new([System.IO.MemoryStream]::new([Convert]::FromBase64String('H4sIAAAAAAACA51RT0tbQRCfF/HPIaAUb8aSQurJg9XaSxFiyaH3trde3nPfax6+TR5vJ6H1lA0iojlKQ6DQQrWlFf+BN8FTv4KfYJuQb5HOvpeYTQo9dNjZ38zO7G9ndgAg4+GH0BdlDpACjaSrPHz6BABmvMh1CUPObCRcUPJAyQtV31dyT8kjJT8quavkrZItCud+3xx0midKnrePf3Qumzq1Jjuta1VvKPmdklStrmnaF43219P21ZWSje63QyX3Ew4lzygMqTteLlfJCHi1yGBEJroAzy7BAr2GYo1mjft5+KekaOUwsrfJfovb8ZsTf7PRu0Yh//FuzmUoCDNuIHB4o88b37U+cebbZGQ5G+t99kUe7j7X3vyKvZUiC6JBSDgYmKmvKg76GLgv7RILXJ1mFbhf8shIl/g9b44lZxkWuZ7RQboSBdnEttICHc3NBApm5LzG92vvzK6tHm29sd+Y65GQ9cBD2yHfmtyMfFvzzTsYDf7geV/zAuP/0TIV39c96/k83K3F/tLjLzEWfib1Dc4TyVCNW0ZNWqf7uEKxHaO26WTusNjHpTF/XuBW2eBaJt2oMNSzWedujFoemXOg2UV2GI7MYsanYf8BFxmSgGkDAAA=')), [System.IO.Compression.CompressionMode]::Decompress)
	$memory = [System.IO.MemoryStream]::new()
	$gzip.CopyTo($memory)
	$script:taMp4 = $memory.ToArray()

	# TVerのトークンの取得(テストでは、通信しないように差し替える)
	function script:Get-Token {}

	# 番組のファイルを作る
	function script:New-TestVideo {
		Param ([String]$Name, [Int]$Size = 100, [Int]$DaysAgo = 0, [Switch]$Subtitle)
		$path = Join-Path $script:saveBaseDir $Name
		New-Item -ItemType Directory -Path (Split-Path $path) -Force | Out-Null
		[System.IO.File]::WriteAllBytes($path, $(if ($Subtitle) { $script:taMp4 } else { [Byte[]]::new($Size) }))
		(Get-Item -LiteralPath $path).LastWriteTime = [DateTime]::Now.AddDays(-$DaysAgo)
		return $path
	}
	# 番組の一覧を作る
	function script:Update-TestIndex {
		$script:webVideoIndex = New-WebVideoIndex -Root $script:saveBaseDir -CachePath '' -SharedPath (Join-Path $script:taRoot 'index.json.gz')
	}
	function script:Wait-TestSubtitle {
		Start-WebSubtitle
		$deadline = [DateTime]::UtcNow.AddSeconds(20)
		while (!$script:webSubtitle.Shared.IsDone -and ([DateTime]::UtcNow -lt $deadline)) { Start-Sleep -Milliseconds 20 }
		$script:webSubtitle.Shared.IsDone | Should -BeTrue
	}
}

Describe 'AIの便利機能' {
	BeforeEach {
		$script:taRoot = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($dir in 'save', 'dl', 'work') { New-Item -ItemType Directory -Path (Join-Path $script:taRoot $dir) -Force | Out-Null }
		$script:saveBaseDir = Join-Path $script:taRoot 'save'
		$script:downloadBaseDir = Join-Path $script:taRoot 'dl'
		$script:downloadWorkDir = Join-Path $script:taRoot 'work'
		$script:minDownloadBaseDirCapacity = 0
		$script:minDownloadWorkDirCapacity = 0
		$script:guiRemoteHost = ''
		$script:fileInfo = @{}
		$script:fileStream = @{}
		foreach ($name in 'ytdl', 'ffmpeg', 'ffprobe') { Set-Variable -Scope Script -Name ('{0}Path' -f $name) -Value ('/opt/tverrec/bin/{0}' -f $name) }
		foreach ($name in 'watch', 'stats', 'hist', 'ignore', 'keyword', 'subtitleIndex', 'videoIndex', 'videoDetail') { Set-Variable -Scope Script -Name ('{0}FilePath' -f $name) -Value (Join-Path $script:taRoot ('{0}.tsv' -f $name)) }
		foreach ($name in 'watch', 'stats', 'hist', 'ignore', 'keyword') { Set-Variable -Scope Script -Name ('{0}LockFilePath' -f $name) -Value (Join-Path $script:taRoot ('{0}.lock' -f $name)) }
		$script:commonHttpHeader = @{}
		$script:ignoreFileSamplePath = Join-Path $script:repoRoot 'resources/sample/ignore.sample.conf'
		Mock Initialize-DownloadStats {}
		Mock Import-WebStatsRecord {}
		Mock Test-WebSettingRequired { $false }
		$script:taWatch = @{}
		Mock Get-WebWatchRecord { $script:taWatch }
		Initialize-WebGuiState
		$script:webWatchStamp = ''
		Mock Get-WebVideoState { [Ordered]@{ scanning = $false } }
		Mock Get-LatestHistory {}
	}
	AfterEach { Stop-WebAssist }

	Context '1本だけの保存' {
		BeforeEach {
			Mock Invoke-RestMethod { [PSCustomObject]@{ series = [PSCustomObject]@{ title = '番組A' } ; episode = [PSCustomObject]@{ title = '第1話' } } }
			Mock Start-WebJob { $script:webRunning = 'btnSingle' ; $script:webBridge = @{ Pending = $false ; Queue = [System.Collections.Concurrent.ConcurrentQueue[String]]::new() } ; 'started' }
		}

		It '<Text>を、受け付けること' -ForEach @(@{ Text = 'epabc12345' } ; @{ Text = 'https://tver.jp/episodes/epabc12345' } ; @{ Text = 'https://tver.jp/lp/episodes/epabc12345?x=1' }) {
			$result = Add-WebMcpSave -Text $Text
			$result.result | Should -Be 'accepted'
			$result.starts | Should -Be 'now'
			$script:webSaveQueue.ToArray() | Should -Be 'epabc12345'
			Get-WebMcpWaiting | Should -Be '番組A 第1話'
		}

		It '「<Text>」は、断ること' -ForEach @(@{ Text = '' } ; @{ Text = 'series/srabc' } ; @{ Text = 'https://evil.example/episodes/epabc' } ; @{ Text = 'epabc --exec x' } ; @{ Text = "epabc`n" }) {
			Add-WebMcpSave -Text $Text | Should -BeOfType [String]
			$script:webSaveQueue.IsEmpty | Should -BeTrue
		}

		It 'TVerにない番組、保存済みの番組、もう待っている番組、待っている番組が多すぎるときは、加えないこと' {
			[System.IO.File]::WriteAllText($script:histFilePath, "videoPage`nhttps://tver.jp/episodes/epsaved`n")
			(Add-WebMcpSave -Text 'epsaved').result | Should -Be 'already_saved'
			Add-WebMcpSave -Text 'epone' | Out-Null
			(Add-WebMcpSave -Text 'epone').result | Should -Be 'already_waiting'
			$script:webSaveQueue.Count | Should -Be 1
			$script:webSaveMax = 1
			Add-WebMcpSave -Text 'eptwo' | Should -Match '1本'
			Mock Invoke-RestMethod { throw '404' }
			Add-WebMcpSave -Text 'epnone' | Should -Be $script:msg.McpSaveNotFound
			$script:webSaveQueue.Count | Should -Be 1
		}

		It '何も動いていなければ始め、検証などの実行中は待ち、個別ダウンロードの入力待ちなら渡すこと' {
			Start-WebSaveIfDue
			Should -Invoke Start-WebJob -Times 0 -Exactly
			$script:webSaveQueue.Enqueue('epone')
			$script:webRunning = 'btnValidate'
			Start-WebSaveIfDue
			Should -Invoke Start-WebJob -Times 0 -Exactly
			$script:webRunning = $null
			Start-WebSaveIfDue
			Should -Invoke Start-WebJob -Times 1 -Exactly -ParameterFilter { $Name -eq 'btnSingle' }
			# 頼まれた番組だけで終わるように、空の入力を渡す
			$script:webBridge.Queue.ToArray() | Should -Be @('')
			$script:webBridge.Queue.Clear()
			$script:webBridge.Pending = $true
			Start-WebSaveIfDue
			$script:webBridge.Queue.ToArray() | Should -Be 'https://tver.jp/episodes/epone'
			$script:webSaveQueue.IsEmpty | Should -BeTrue
		}
	}

	Context '番組の回の一覧' {
		BeforeEach {
			$script:platformUID = 'uid'
			$script:platformToken = 'token'
			Mock Get-Token { $script:platformToken = 'token2' }
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value 'videoPage', 'https://tver.jp/episodes/epsaved01'
			Mock Invoke-RestMethod {
				$contents = if ($Uri -match '/callSeriesSeasons/srabc\?') {
					@{ type = 'season' ; content = @{ id = 'ss1' } }, @{ type = 'season' ; content = @{ id = 'ss2' } }, @{ type = 'other' ; content = @{ id = 'x' } }
				} elseif ($Uri -match '/callSeasonEpisodes/ss1\?') {
					@{ type = 'episode' ; content = @{ id = 'epsaved01' ; title = '第1話' ; seriesTitle = '番組A' ; broadcastDateLabel = '1月1日(木)放送分' ; endAt = 1798729140 } }
				} elseif ($Uri -match '/callSeasonEpisodes/ss2\?') {
					@{ type = 'episode' ; content = @{ id = 'epwait001' ; title = '第2話' ; seriesTitle = '番組A' } }, @{ type = 'live' ; content = @{ id = 'live1' } }
				} else { throw '404' }
				ConvertTo-Json -InputObject @{ result = @{ contents = @($contents) } } -Depth 9 | ConvertFrom-Json
			}
		}

		It '「<Text>」で、すべての期の回と、保存済みか、待っているかを返すこと' -ForEach @(@{ Text = 'series/srabc' } ; @{ Text = 'https://tver.jp/series/srabc?x=1' } ; @{ Text = 'tver.jp/lp/series/srabc' }) {
			$script:webSaveQueue.Enqueue('epwait001')
			$data = Get-WebMcpEpisode -Text $Text
			$data.program | Should -Be '番組A'
			$data.more | Should -BeFalse
			$data.episodes.ForEach({ '{0}|{1}|{2}|{3}' -f $_.episode, $_.ends, $_.saved, $_.waiting }) | Should -Be @('epsaved01|2026-12-31 23:59|True|False', 'epwait001||False|True')
		}

		It '「<Text>」は、番組ではないと答え、TVerに問い合わせないこと' -ForEach @(@{ Text = '' } ; @{ Text = 'episodes/epabc' } ; @{ Text = 'https://evil.example/series/srabc' } ; @{ Text = 'series/sr abc' }) {
			Get-WebMcpEpisode -Text $Text | Should -Be $script:msg.McpEpisodeProgramInvalid
			Should -Invoke Invoke-RestMethod -Times 0 -Exactly
		}

		It '問い合わせに失敗したら、トークンを取り直して1回だけやり直し、それでもだめなら、失敗と答えること' {
			Get-WebMcpEpisode -Text 'series/srnone' | Should -Be $script:msg.WebKeywordSearchFailed
			Should -Invoke Invoke-RestMethod -Times 2 -Exactly
			Should -Invoke Get-Token -Times 1 -Exactly
		}
	}

	Context '操作の呼び出し' {
		It '一覧に載せた操作は、どれも、呼び出すと、内容か、できなかった理由を返すこと' {
			# 通信と、処理の開始・停止・診断は、別のテストで確かめる
			Mock Invoke-RestMethod { throw '404' }
			Mock Get-Token {}
			foreach ($name in 'Get-WebMcpDiagnosis', 'Start-WebMcpDownload', 'Stop-WebMcpDownload', 'Get-WebMcpKeyword', 'Set-WebMcpKeyword', 'Search-WebMcpTver', 'Get-WebStats', 'Get-WebMcpProblem', 'Get-WebMcpSetting', 'Add-WebMcpSetting', 'Get-WebMcpHealth', 'Get-WebMcpStatus') { Mock $name { 'mock' } }
			Mock Get-WebVideoState { [Ordered]@{ scanning = $false ; detailed = 0 ; detailTotal = 0 } }
			$script:webMcpMaxCall = 1000
			Update-TestIndex
			$names = @((Get-WebMcpTool).name)
			$names.Count | Should -BeGreaterThan 20
			foreach ($name in $names) {
				$result = Invoke-WebMcpTool -Name $name -Arguments @{}
				$text = [String]$result.content[0].text
				$text | Should -Not -BeNullOrEmpty -Because $name
				$text | Should -Not -Be 'null' -Because $name
				$text | Should -Not -Be $script:msg.McpFailed -Because $name
			}
		}
	}

	Context '見逃し防止' {
		It '調べている間はそう答え、終わったら、期限内で、まだ保存していない番組だけを返すこと' {
			$now = [DateTimeOffset]::UtcNow
			$make = { Param ($Id, $Hours, $Ignored) [PSCustomObject]@{ EpisodeID = $Id ; Series = '番組' ; Title = $Id ; Media = 'TBS' ; Keyword = 'k' ; EndAt = $now.AddHours($Hours).ToUnixTimeSeconds() ; Ignored = $Ignored } }
			$script:taData = [PSCustomObject]@{ Episodes = @((& $make 'epnear' 5 $false), (& $make 'epsaved' 6 $false), (& $make 'epignored' 7 $true), (& $make 'epfar' 100 $false), (& $make 'eppast' -1 $false)) }
			$script:realStart = Get-Command Start-ThreadJob
			Mock Start-ThreadJob { & $script:realStart -ArgumentList $script:taData -ScriptBlock { $args[0] } }
			[System.IO.File]::WriteAllText($script:histFilePath, "https://tver.jp/episodes/epsaved`n")
			(Get-WebMcpExpiring -Days 2).finished | Should -BeFalse
			$script:webExpiringJob | Wait-Job -Timeout 20 | Out-Null
			$result = Get-WebMcpExpiring -Days 2
			$result.finished | Should -BeTrue
			$result.episodes.episode | Should -Be 'epnear'
			$result.episodes[0].hours_left | Should -BeIn 4, 5
			$result.ignored | Should -Be 1
			# 2回目からは、調べ直さない
			(Get-WebMcpExpiring -Days 7).total | Should -Be 2
			Should -Invoke Start-ThreadJob -Times 1 -Exactly
		}

		It '調べられなかったら、失敗と答え、次は調べ直すこと' {
			$script:realStart = Get-Command Start-ThreadJob
			Mock Start-ThreadJob { & $script:realStart -ScriptBlock { throw 'x' } }
			Get-WebMcpExpiring -Days 2 | Out-Null
			$script:webExpiringJob | Wait-Job -Timeout 20 | Out-Null
			Get-WebMcpExpiring -Days 2 3>$null | Should -Be $script:msg.McpExpiringFailed
			(Get-WebMcpExpiring -Days 2).finished | Should -BeFalse
			$script:webExpiringJob | Wait-Job -Timeout 20 | Out-Null
		}
	}

	Context '場面さがし' {
		It 'SRTとWebVTTを、時刻と文字だけにすること' {
			ConvertFrom-WebSubtitle -Text "1`r`n00:00:01,000 --> 00:00:03,000`r`n<b>A &amp; B</b>`r`nC`r`n`r`n2`r`n00:00:03,000 --> 00:00:04,000`r`nA & B C`r`n" | Should -Be "1`tA & B C"
			ConvertFrom-WebSubtitle -Text "WEBVTT`n`n01:02.000 --> 01:03.000 align:start`nD`n`n01:02:03.000 --> 01:02:04.000`nE`n" | Should -Be "62`tD`n3723`tE"
			ConvertFrom-WebSubtitle -Text '' | Should -Be ''
		}

		It '終わりの時刻も読めること。同じ文字がすぐに続くときは延ばし、間が空けば分けること' {
			ConvertFrom-WebSubtitle -Timing -Text "1`n00:00:01,000 --> 00:00:03,500`nA`n`n2`n00:00:03,500 --> 00:00:04,000`nA`n`n3`n01:00:09.25 --> 01:00:10.000`nA`n" | Should -Be "1000`t4000`tA`n3609250`t3610000`tA"
		}

		It 'mp4の中の字幕を読み、隣に字幕のファイルがあれば、そちらを使うこと' {
			$path = New-TestVideo -Name '番組A/a.mp4' -Subtitle
			Read-WebSubtitle -Path $path | Should -Be "1`tおはようございます`n5`t今日の天気は、晴れです。`n12`t富士山が見えますね"
			foreach ($line in (Read-WebSubtitle -Path $path -Timing).Split("`n")) { $line | Should -Match '\A\d+\t\d+\t\S' ; [Int]$line.Split("`t")[1] | Should -BeGreaterThan ([Int]$line.Split("`t")[0]) }
			[System.IO.File]::WriteAllText([System.IO.Path]::ChangeExtension($path, '.srt'), "1`n00:00:09,000 --> 00:00:10,000`nX`n")
			Read-WebSubtitle -Path $path | Should -Be "9`tX"
			{ Read-WebSubtitle -Path (New-TestVideo -Name '番組A/b.mp4') } | Should -Throw
		}

		It '言葉のある番組と時刻を返し、続きを探せて、2回目は、ためた字幕を使うこと' {
			New-TestVideo -Name '番組A/新しい.mp4' -Subtitle | Out-Null
			New-TestVideo -Name '番組B/古い.mp4' -Subtitle -DaysAgo 3 | Out-Null
			New-TestVideo -Name '番組B/壊れた.mp4' | Out-Null
			Update-TestIndex
			Wait-TestSubtitle
			$result = Search-WebMcpSubtitle -Text '富士山' -Title '' -Limit 1 -Offset 0
			$result.with_subtitles | Should -Be 2
			$result.videos.title | Should -Be '新しい'
			$result.videos[0].scenes[0].time | Should -Be '0:00:12'
			(Search-WebMcpSubtitle -Text '富士山' -Title '' -Limit 5 -Offset $result.next_offset).videos.title | Should -Be '古い'
			(Search-WebMcpSubtitle -Text '天気 晴れ' -Title '番組b' -Limit 5 -Offset 0).videos.title | Should -Be '古い'
			(Search-WebMcpSubtitle -Text '海' -Title '' -Limit 5 -Offset 0).videos.Count | Should -Be 0
			Search-WebMcpSubtitle -Text ' ' -Title '' -Limit 5 -Offset 0 | Should -Be $script:msg.McpQueryRequired
			# 場所を書いたファイルは、2本ぶん。開けなかった番組は残さない
			$size = (Get-Item -LiteralPath $script:subtitleIndexFilePath).Length
			[System.IO.File]::ReadAllLines($script:subtitleIndexFilePath).Count | Should -Be 2
			Initialize-WebGuiState
			Update-TestIndex
			Wait-TestSubtitle
			(Search-WebMcpSubtitle -Text '富士山' -Title '' -Limit 5 -Offset 0).videos.Count | Should -Be 2
			(Get-Item -LiteralPath $script:subtitleIndexFilePath).Length | Should -Be $size
		}
	}

	Context '片付けの相談' {
		BeforeEach {
			$script:taWatch = @{ '見た' = @{ done = $true } ; '途中' = @{ done = $false } }
			$script:taSeen = New-TestVideo -Name '番組A/見た.mp4' -Size 300
			$script:taHalf = New-TestVideo -Name '番組A/途中.mp4' -Size 200
			$script:taNew = New-TestVideo -Name '番組B/まだ.mp4' -Size 100
			Update-TestIndex
			$script:getArgs = @{ OlderThanDays = 0 ; Sort = 'largest' ; Text = '' ; Limit = 20 ; Offset = 0 }
		}

		It '見終わった番組だけを返し、指定すれば、すべてを大きい順に返すこと' {
			$result = Get-WebMcpCleanup -Watched '' @script:getArgs
			$result.videos.title | Should -Be '見た'
			$result.watched.partly | Should -Be 1
			(Get-WebMcpCleanup -Watched 'any' @script:getArgs).videos.title | Should -Be @('見た', '途中', 'まだ')
			$script:getArgs.OlderThanDays = 30
			(Get-WebMcpCleanup -Watched 'any' @script:getArgs).total | Should -Be 0
		}

		It '提案しただけでは消さず、画面で選んだ番組だけを、字幕と一緒に消すこと' {
			[System.IO.File]::WriteAllText([System.IO.Path]::ChangeExtension($script:taSeen, '.srt'), 'x')
			$ids = @((Get-WebMcpCleanup -Watched 'any' @script:getArgs).videos.id)
			(Add-WebMcpCleanup -Id ($ids + 'none') -Reason '理由').not_found | Should -Be 1
			$script:taSeen | Should -Exist
			$proposal = $script:webProposals[0]
			$seen = $proposal.items.Where({ $_.title -eq '見た' })[0].id
			# 提案にない番組は、消さない
			$proposal.items = @($proposal.items.Where({ $_.title -ne 'まだ' }))
			$result = Complete-WebProposal -Id $proposal.id -Accept $true -Item @($seen, $ids[2])
			$result.ok | Should -BeTrue
			$script:taSeen | Should -Not -Exist
			[System.IO.Path]::ChangeExtension($script:taSeen, '.srt') | Should -Not -Exist
			$script:taHalf | Should -Exist
			$script:taNew | Should -Exist
			$script:webProposals.Count | Should -Be 0
			(Complete-WebProposal -Id $proposal.id -Accept $true -Item @($seen)).ok | Should -BeFalse
		}

		It '削除するファイルを残す日数を設定しているときは、消さずに、退避用のフォルダに移すこと' {
			$script:trashRetentionDays = 3
			$script:trashRunName = ''
			try {
				[System.IO.File]::WriteAllText([System.IO.Path]::ChangeExtension($script:taSeen, '.ja.srt'), 'x')
				$ids = @((Get-WebMcpCleanup -Watched '' @script:getArgs).videos.id)
				Add-WebMcpCleanup -Id $ids -Reason '' | Out-Null
				$result = Complete-WebProposal -Id $script:webProposals[0].id -Accept $true -Item $ids
				$result.message | Should -Be ($script:msg.WebProposalCleanupTrashed -f 1, 0, 3)
				$script:taSeen | Should -Not -Exist
				$trashed = @(Get-ChildItem -LiteralPath (Join-Path $script:saveBaseDir '.tverrec_trash') -Recurse -File -Force)
				@($trashed.Name | Sort-Object) | Should -Be @('見た.ja.srt', '見た.mp4')
				$trashed[0].Directory.Name | Should -Be '番組A'
				# 退避したものは、番組の一覧に出ない
				Update-TestIndex
				(Get-WebMcpCleanup -Watched 'any' @script:getArgs).videos.title | Should -Be @('途中', 'まだ')
			} finally { $script:trashRetentionDays = 0 }
		}

		It '断ったとき、大きさが変わった番組、検証が終わっていない番組は、消さないこと' {
			$ids = @((Get-WebMcpCleanup -Watched 'any' @script:getArgs).videos.id)
			Add-WebMcpCleanup -Id $ids -Reason '' | Out-Null
			Complete-WebProposal -Id $script:webProposals[0].id -Accept $false -Item $ids | Out-Null
			$script:taSeen | Should -Exist
			[System.IO.File]::WriteAllBytes($script:taSeen, [Byte[]]::new(301))
			Mock Get-LatestHistory { [PSCustomObject]@{ videoPath = '番組A/途中.mp4' ; videoValidated = '0' } }
			Add-WebMcpCleanup -Id $ids -Reason '' | Out-Null
			(Complete-WebProposal -Id $script:webProposals[0].id -Accept $true -Item $ids).message | Should -Match '2本'
			$script:taSeen | Should -Exist
			$script:taHalf | Should -Exist
			$script:taNew | Should -Not -Exist
		}

		It '空の番号や、知らない番号だけなら、提案しないこと' {
			$answer = Invoke-WebMcpTool -Name 'propose_cleanup' -Arguments @{ ids = @('', 5, 'none') ; reason = 'x' }
			$answer.isError | Should -BeTrue
			$answer.content[0].text | Should -Be $script:msg.McpCleanupNone
			$script:webProposals.Count | Should -Be 0
		}
	}

	Context '除外の提案' {
		BeforeEach {
			foreach ($i in 1..3) {
				New-TestVideo -Name ('見ない/見ない {0}.mp4' -f $i) -DaysAgo (30 + $i) | Out-Null
				New-TestVideo -Name ('見る/見る {0}.mp4' -f $i) -DaysAgo (30 + $i) | Out-Null
				New-TestVideo -Name ('最近/最近 {0}.mp4' -f $i) -DaysAgo $i | Out-Null
			}
			$script:taWatch = @{ '見る 1' = @{ done = $true } }
			Update-TestIndex
		}

		It '1本も見ていない番組だけを候補にし、もう対象外の番組は除くこと' {
			(Get-WebMcpIgnoreCandidate -MinCount 3).never_watched.name | Should -Be '見ない'
			(Get-WebMcpIgnoreCandidate -MinCount 4).never_watched.Count | Should -Be 0
			[System.IO.File]::WriteAllText($script:ignoreFilePath, ";コメント`n見ない`n")
			(Get-WebMcpIgnoreCandidate -MinCount 3).never_watched.Count | Should -Be 0
		}

		It '合う番組の数を示して提案し、画面で確かめたあとに、リストの最後に加えること' {
			[System.IO.File]::WriteAllText($script:ignoreFilePath, '前からの行')
			$result = Add-WebMcpIgnore -Text '見ない' -Reason '見ていない'
			$result.matching_saved_videos | Should -Be 3
			$result.matching_programs[0].series | Should -Be '見ない'
			Get-Content -LiteralPath $script:ignoreFilePath | Should -Be '前からの行'
			(Complete-WebProposal -Id $script:webProposals[0].id -Accept $true -Item @()).ok | Should -BeTrue
			Get-Content -LiteralPath $script:ignoreFilePath | Should -Be @('前からの行', '見ない')
			(Add-WebMcpIgnore -Text '見ない' -Reason '').result | Should -Be 'already_listed'
		}

		It '「<Text>」は、対象が広すぎるか、別の意味になるので、断ること' -ForEach @(@{ Text = '' } ; @{ Text = '*' } ; @{ Text = '* ? *' } ; @{ Text = '見' } ; @{ Text = 'regex:.*' } ; @{ Text = ';見ない' }) {
			Add-WebMcpIgnore -Text $Text -Reason '' | Should -Be $script:msg.McpIgnoreInvalid
		}

		It '改行を入れても、1行にしかならないこと' {
			Invoke-WebMcpTool -Name 'propose_ignore' -Arguments @{ text = "見ない`n*" ; reason = 'x' } | Out-Null
			foreach ($proposal in $script:webProposals) { $proposal.text | Should -Not -Match '[\r\n]' }
		}

		It '確認を待つ提案が多すぎるときは、断ること' {
			$script:webProposalMax = 1
			Add-WebMcpIgnore -Text '見ない' -Reason '' | Out-Null
			Add-WebMcpIgnore -Text '最近' -Reason '' | Should -Be $script:msg.McpProposalFull
		}
	}
}
