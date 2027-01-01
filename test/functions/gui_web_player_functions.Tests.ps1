Import-Module Pester -MinimumVersion 6.0

# * ブラウザー版GUIのテストは、Windowsでも実行する。Windowsにない道具(chmod、sh、ファイルの権限など)を使うテストだけ、個別に -Skip:$IsWindows を付けている

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$script:scriptRoot = Convert-Path (Join-Path $script:repoRoot 'src')
	$script:msg = (Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json).'ja-JP'
	$script:appVersion = '0.0.0'
	$script:confDir = Join-Path $script:repoRoot 'conf'
	foreach ($name in 'common_system', 'common_file', 'common_time', 'tver_format', 'tverrec_history', 'tverrec_ignore', 'tverrec_stats') { . (Join-Path $script:repoRoot ('src/functions/{0}_functions.ps1' -f $name)) }
	. (Join-Path $script:repoRoot 'src/functions/setting_migration_functions.ps1')
	. (Join-Path $script:repoRoot 'src/gui/user_setting_functions.ps1')
	. (Join-Path $script:repoRoot 'src/gui/gui_web_functions.ps1')
	foreach ($name in 'instance', 'server', 'job', 'video', 'remote', 'tailscale', 'keyword', 'stats', 'mcp', 'assist', 'library', 'player') { . (Join-Path $script:repoRoot ('src/gui/gui_web_{0}_functions.ps1' -f $name)) }
	Write-Host ('　テスト対象の関数を読み込みました')

	# 番組のファイル(中身は空)と、同じ名前の字幕のファイルを作る
	function script:New-TestVideo {
		Param ([String]$Name, [Int]$DaysAgo = 0, [String]$Subtitle = '')
		$path = Join-Path $script:saveBaseDir $Name
		New-Item -ItemType Directory -Path (Split-Path $path) -Force | Out-Null
		[System.IO.File]::WriteAllBytes($path, [Byte[]]::new(100))
		(Get-Item -LiteralPath $path).LastWriteTime = [DateTime]::Now.AddDays(-$DaysAgo)
		if ($Subtitle) { [System.IO.File]::WriteAllText([System.IO.Path]::ChangeExtension($path, '.srt'), $Subtitle) }
	}
	function script:Update-TestIndex {
		$script:webVideoIndex = New-WebVideoIndex -Root $script:saveBaseDir -CachePath '' -SharedPath (Join-Path $script:tlRoot 'index.json.gz')
	}
	function script:Get-TestId {
		Param ([String]$Name)
		@($script:webVideoIndex.Order).Where({ [System.IO.Path]::GetFileNameWithoutExtension($script:webVideoIndex.Paths[$_]) -ceq $Name })[0]
	}
	# 番組の長さ(分)と説明文を、調べ終わったことにする
	function script:Set-TestDetail {
		Param ([String]$Name, [Int]$Minutes, [String]$Description = '')
		$script:webVideoDetail.Found[(Get-TestId $Name)] = @(($Minutes * 60), 0, $Description, ('{0} {1}' -f $Name, $Description).ToLowerInvariant())
	}
}

Describe 'AIと「番組を見る」の画面をつなぐ機能' {
	BeforeEach {
		$script:tlRoot = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		$script:saveBaseDir = Join-Path $script:tlRoot 'save'
		New-Item -ItemType Directory -Path $script:saveBaseDir -Force | Out-Null
		$script:downloadBaseDir = Join-Path $script:tlRoot 'dl'
		$script:guiRemoteHost = ''
		foreach ($store in 'watch', 'stats', 'hist', 'subtitleIndex', 'videoIndex', 'videoDetail', 'chapter', 'highlight', 'watchList') { Set-Variable -Scope Script -Name ('{0}FilePath' -f $store) -Value (Join-Path $script:tlRoot ('{0}.tsv' -f $store)) }
		$script:translationDir = Join-Path $script:tlRoot 'translations'
		$script:tlWatch = @{}
		Mock Get-WebWatchRecord { $script:tlWatch }
		Initialize-WebGuiState
		$script:webWatchStamp = ''
		Mock Get-WebVideoState { [Ordered]@{ scanning = $false } }

		$srt = (0..29).ForEach({ "{0}`n00:{1:00}:00,500 --> 00:{1:00}:02,750`nせりふ{0}`n" -f ($_ + 1), $_ }) -join "`n"
		New-TestVideo -Name 'ガイド/ガイド 第1話.mp4' -Subtitle $srt
		New-TestVideo -Name 'ガイド/ガイド 第2話.ts'
		Update-TestIndex
		Set-TestDetail -Name 'ガイド 第1話' -Minutes 30 -Description '町のガイドの話'
		$script:tlId = Get-TestId 'ガイド 第1話'
		$script:tlOther = Get-TestId 'ガイド 第2話'
	}

	Context '見るリスト' {
		It '見る順番のまま保存して画面に返し、番組を移動しても使えること。空にすると消えること' {
			(Set-WebMcpWatchList -Title '今夜の2本' -Id @($script:tlOther, $script:tlId, $script:tlOther)).count | Should -Be 2
			$list = Get-WebWatchList
			$list.title | Should -Be '今夜の2本'
			$list.names | Should -Be @('ガイド 第2話', 'ガイド 第1話')
			(Set-WebMcpWatchList -Title '' -Id @()).result | Should -Be 'cleared'
			@((Get-WebWatchList).names).Count | Should -Be 0
			@(Get-ChildItem $script:tlRoot -Filter '*.tmp').Count | Should -Be 0
		}

		It '知らない番組が混ざっていれば、前のリストを変えないこと。壊れたファイルは、空として扱うこと' {
			Set-WebMcpWatchList -Title 'a' -Id @($script:tlId) | Out-Null
			Set-WebMcpWatchList -Title 'b' -Id @($script:tlOther, 'none') | Should -Be $script:msg.McpVideoUnknown
			Set-WebMcpWatchList -Title 'b' -Id @('') | Should -Be $script:msg.McpVideoUnknown
			(Get-WebWatchList).title | Should -Be 'a'
			[System.IO.File]::WriteAllText($script:watchListFilePath, '{"title":')
			@((Get-WebWatchList -WarningAction SilentlyContinue).names).Count | Should -Be 0
		}
	}

	Context '見ている場面' {
		It '見ている位置までの字幕だけを返し、その先は返さないこと' {
			Get-WebMcpNowPlaying -Minutes 10 | Should -Be $script:msg.McpNowNone
			Set-WebNowPlaying -Data @{ id = $script:tlId ; at = 720 } | Should -Be 200
			$result = Get-WebMcpNowPlaying -Minutes 5
			$result.title | Should -Be 'ガイド 第1話'
			$result.position | Should -Be '0:12:00'
			$result.minutes | Should -Be 30
			$result.description | Should -Be '町のガイドの話'
			$result.subtitles | Should -Match 'せりふ8'
			$result.subtitles | Should -Match 'せりふ13'
			$result.subtitles | Should -Not -Match 'せりふ(7|14|30)\b'
		}

		It '長い字幕でも、見ている位置の直前が欠けないこと' {
			$script:webSubtitleMaxText = 30
			try {
				Set-WebNowPlaying -Data @{ id = $script:tlId ; at = 1500 } | Out-Null
				(Get-WebMcpNowPlaying -Minutes 60).subtitles | Should -Match 'せりふ26'
			} finally { $script:webSubtitleMaxText = 12000 }
		}

		It '字幕のない番組でも、番組と位置を返すこと。正しくない知らせは、控えないこと' {
			Set-WebNowPlaying -Data @{ id = $script:tlOther ; at = 5 } | Out-Null
			$result = Get-WebMcpNowPlaying -Minutes 5
			$result.title | Should -Be 'ガイド 第2話'
			$result.note | Should -Be $script:msg.McpSubtitleNone
			Set-WebNowPlaying -Data @{ id = $script:tlId ; at = 'x' } | Should -Be 400
			Set-WebNowPlaying -Data @{ id = $script:tlId ; at = -1 } | Should -Be 400
			Set-WebNowPlaying -Data @{ id = 'none' ; at = 1 } | Should -Be 404
			$script:webNowPlaying.Id | Should -Be $script:tlOther
		}
	}

	Context '見どころ' {
		It '時刻の順に並べ、重なりをなくし、番組の終わりを越えないように保存すること' {
			$result = Set-WebMcpHighlight -Id $script:tlId -Scene @(@{ start = '29:00' ; end = '31:00' ; title = '終わり' }, @{ start = '1:00' ; end = '2:00' ; title = '始まり' }, @{ start = '1:30' ; end = '3:00' ; title = '続き' }, @{ start = '1:10' ; end = '1:20' ; title = '中に入る' })
			$result.count | Should -Be 3
			$result.total | Should -Be '0:03:00'
			$scenes = @(Get-WebVideoNote -Path $script:highlightFilePath -Id $script:tlId)
			$scenes.at | Should -Be @(60, 120, 1740)
			$scenes.to | Should -Be @(120, 180, 1800)
			$scenes.title | Should -Be @('始まり', '続き', '終わり')
			@(Get-WebVideoNote -Path $script:chapterFilePath -Id $script:tlId).Count | Should -Be 0
			(Set-WebMcpHighlight -Id $script:tlId -Scene @()).result | Should -Be 'cleared'
			@(Get-WebVideoNote -Path $script:highlightFilePath -Id $script:tlId).Count | Should -Be 0
		}

		It '正しくない場面は、断ること' {
			foreach ($scene in @{ start = '2:00' ; end = '1:00' ; title = 'x' }, @{ start = '1:00' ; end = '1:00' ; title = 'x' }, @{ start = '1:00' ; title = 'x' }, @{ start = '1:00' ; end = '2:00' ; title = '' }, @{ start = '30:00' ; end = '31:00' ; title = 'x' }, 'x') {
				Set-WebMcpHighlight -Id $script:tlId -Scene @($scene) | Should -BeOfType [String]
			}
			Set-WebMcpHighlight -Id 'none' -Scene @() | Should -Be $script:msg.McpVideoUnknown
			Set-WebMcpHighlight -Id $script:tlId -Scene (1..31).ForEach({ @{ start = '0:01' ; end = '0:02' ; title = 'x' } }) | Should -Match '30'
			$script:highlightFilePath | Should -Not -Exist
		}
	}

	Context '字幕の翻訳' {
		It '番号の付いた字幕を、続きから、抜けも重なりもなく返すこと' {
			$script:webTranslationMaxText = 60
			try {
				$text = @() ; $from = 1 ; $count = 0
				do { $part = Get-WebMcpSubtitleLine -Id $script:tlId -From $from ; $text += $part.lines.Split("`n") ; $from = $part.next_line ; $count++ } while (($null -ne $from) -and ($count -lt 40))
			} finally { $script:webTranslationMaxText = 6000 }
			$count | Should -BeGreaterThan 2
			$part.total_lines | Should -Be 30
			$text | Should -Be (1..30).ForEach({ '{0}: せりふ{0}' -f $_ })
			Get-WebMcpSubtitleLine -Id $script:tlOther -From 1 | Should -Be $script:msg.McpSubtitleNone
		}

		It '分けて保存でき、残りの行を知らせ、画面には、もとの時刻のまま返すこと' {
			$result = Add-WebMcpTranslation -Id $script:tlId -Language 'en' -Line @('1: Hello <b> & bye', '2：Second')
			$result.finished | Should -BeFalse
			$result.missing_count | Should -Be 28
			$result.first_missing_line | Should -Be 3
			$result = Add-WebMcpTranslation -Id $script:tlId -Language 'en' -Line ((3..30).ForEach({ '{0}: Line {0}' -f $_ }) + '2: Second again')
			$result.finished | Should -BeTrue
			Get-WebTranslationLanguage -Id $script:tlId | Should -Be 'en'
			@(Get-WebTranslationLanguage -Id $script:tlOther).Count | Should -Be 0
			$response = New-WebTranslationResponse -Id $script:tlId -Language 'en'
			$text = [System.Text.Encoding]::UTF8.GetString($response.Bytes)
			$text | Should -Match '\AWEBVTT\n\n00:00:00\.500 --> 00:00:02\.750\nHello &lt;b&gt; &amp; bye\n'
			$text | Should -Match 'Second again'
			$text | Should -Not -Match 'Second\n'
			(Add-WebMcpTranslation -Id $script:tlId -Language 'en' -Line @()).result | Should -Be 'cleared'
			(New-WebTranslationResponse -Id $script:tlId -Language 'en').Status | Should -Be 404
		}

		It '正しくない言語と行は断り、ファイルを作らないこと' {
			foreach ($language in '', 'English', '../x', 'en/..', '*', "en`n") { Add-WebMcpTranslation -Id $script:tlId -Language $language -Line @('1: x') | Should -Be $script:msg.McpTranslationLanguage }
			foreach ($line in 'x', '1:', ': x', 1) { Add-WebMcpTranslation -Id $script:tlId -Language 'en' -Line @($line) | Should -Be $script:msg.McpTranslationInvalid }
			foreach ($line in '0: x', '31: x') { Add-WebMcpTranslation -Id $script:tlId -Language 'en' -Line @('1: ok', $line) | Should -Match '30' }
			$script:translationDir | Should -Not -Exist
			(New-WebTranslationResponse -Id $script:tlId -Language '../../x').Status | Should -Be 404
		}
	}

	Context 'AIからの呼び出し' {
		It '窓口の操作から、それぞれの機能を使えること。形の違う引数は、断ること' {
			(Invoke-WebMcpTool -Name 'set_watch_list' -Arguments @{ title = 'x' ; ids = @($script:tlId) }).isError | Should -Not -BeTrue
			(Get-WebWatchList).names | Should -Be 'ガイド 第1話'
			(Invoke-WebMcpTool -Name 'set_highlights' -Arguments @{ id = $script:tlId ; scenes = @(@{ start = '0:01' ; end = '0:09' ; title = 'x' }) }).isError | Should -Not -BeTrue
			(Invoke-WebMcpTool -Name 'read_subtitle_lines' -Arguments @{ id = $script:tlId }).isError | Should -Not -BeTrue
			(Invoke-WebMcpTool -Name 'save_translation' -Arguments @{ id = $script:tlId ; language = 'en' ; lines = @('1: x') }).isError | Should -Not -BeTrue
			(Invoke-WebMcpTool -Name 'get_now_playing' -Arguments @{}).isError | Should -BeTrue
			foreach ($call in @('set_watch_list', @{ title = 'x' ; ids = 'a' }), @('set_watch_list', @{ title = 'x' ; ids = (1..51) }), @('set_highlights', @{ id = $script:tlId ; scenes = 'a' }), @('save_translation', @{ id = $script:tlId ; language = 'en' ; lines = (1..301) })) {
				(Invoke-WebMcpTool -Name $call[0] -Arguments $call[1]).isError | Should -BeTrue
			}
		}
	}
}
