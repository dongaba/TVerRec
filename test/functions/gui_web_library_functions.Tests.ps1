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
	foreach ($name in 'instance', 'server', 'job', 'video', 'remote', 'tailscale', 'keyword', 'stats', 'mcp', 'assist', 'library') { . (Join-Path $script:repoRoot ('src/gui/gui_web_{0}_functions.ps1' -f $name)) }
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

Describe 'AIが保存した番組を調べる機能' {
	BeforeEach {
		$script:tlRoot = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		$script:saveBaseDir = Join-Path $script:tlRoot 'save'
		New-Item -ItemType Directory -Path $script:saveBaseDir -Force | Out-Null
		$script:downloadBaseDir = Join-Path $script:tlRoot 'dl'
		$script:guiRemoteHost = ''
		foreach ($store in 'watch', 'stats', 'hist', 'subtitleIndex', 'videoIndex', 'videoDetail', 'chapter') { Set-Variable -Scope Script -Name ('{0}FilePath' -f $store) -Value (Join-Path $script:tlRoot ('{0}.tsv' -f $store)) }
		Mock Initialize-DownloadStats {}
		$script:tlStats = @()
		Mock Import-WebStatsRecord { $script:tlStats }
		$script:tlWatch = @{}
		Mock Get-WebWatchRecord { $script:tlWatch }
		Initialize-WebGuiState
		$script:webWatchStamp = ''
		Mock Get-WebVideoState { [Ordered]@{ scanning = $false } }
	}

	Context '字幕の読み取り' {
		It '時刻を付けて返し、長い番組は、続きから読んでも抜けや重なりがないこと' {
			$srt = (0..19).ForEach({ "{0}`n00:{1:00}:{2:00},000 --> 00:59:59,000`nせりふ{0}`n" -f $_, [Math]::Floor($_ * 10 / 60), ($_ * 10 % 60) }) -join "`n"
			New-TestVideo -Name '番組A/番組A 第1話.mp4' -Subtitle $srt
			Update-TestIndex
			$id = Get-TestId '番組A 第1話'
			$all = Get-WebMcpSubtitleText -Id $id -From 0
			$all.subtitles.Split("`n")[0] | Should -Be '0:00:00 せりふ0 せりふ1'
			$all.subtitles.Split("`n")[1] | Should -Be '0:00:20 せりふ2 せりふ3'
			$all.next_seconds | Should -BeNullOrEmpty
			$script:webSubtitleMaxText = 50
			$text = '' ; $from = 0 ; $count = 0
			do { $part = Get-WebMcpSubtitleText -Id $id -From $from ; $text += "`n" + $part.subtitles ; $from = $part.next_seconds ; $count++ } while (($null -ne $from) -and ($count -lt 20))
			$script:webSubtitleMaxText = 12000
			$count | Should -BeGreaterThan 1
			$text.Trim() | Should -Be $all.subtitles
		}

		It '字幕のない番組と、知らない番号は、理由を返すこと' {
			New-TestVideo -Name '番組A/字幕なし.ts'
			Update-TestIndex
			Get-WebMcpSubtitleText -Id (Get-TestId '字幕なし') -From 0 | Should -Be $script:msg.McpSubtitleNone
			Get-WebMcpSubtitleText -Id '../../etc/passwd' -From 0 | Should -Be $script:msg.McpVideoUnknown
		}
	}

	Context '目次' {
		BeforeEach {
			New-TestVideo -Name '番組A/ガイド 第1話.mp4'
			Update-TestIndex
			Set-TestDetail -Name 'ガイド 第1話' -Minutes 30
			$script:tlId = Get-TestId 'ガイド 第1話'
		}

		It '時刻の順に保存して、番組を移動しても、画面に返すこと' {
			$result = Set-WebMcpChapter -Id $script:tlId -Chapter @(@{ time = '0:12:34' ; title = "後半`tの`n話" }, @{ time = '1:05' ; title = 'はじまり' })
			$result.count | Should -Be 2
			$chapters = @(Get-WebVideoNote -Path $script:chapterFilePath -Id $script:tlId)
			$chapters.at | Should -Be @(65, 754)
			$chapters.title | Should -Be @('はじまり', '後半 の 話')
			New-Item -ItemType Directory -Path (Join-Path $script:saveBaseDir 'ほか') | Out-Null
			Move-Item -LiteralPath (Join-Path $script:saveBaseDir '番組A/ガイド 第1話.mp4') -Destination (Join-Path $script:saveBaseDir 'ほか')
			Update-TestIndex
			@(Get-WebVideoNote -Path $script:chapterFilePath -Id (Get-TestId 'ガイド 第1話')).Count | Should -Be 2
		}

		It '作り直すと置き換わり、消すと空になること。書きかけの行があっても、壊れないこと' {
			Set-WebMcpChapter -Id $script:tlId -Chapter @(@{ time = '0:01' ; title = '前' }) | Out-Null
			[System.IO.File]::AppendAllText($script:chapterFilePath, '書きかけ')
			Set-WebMcpChapter -Id $script:tlId -Chapter @(@{ time = '0:02' ; title = '後' }) | Out-Null
			@(Get-WebVideoNote -Path $script:chapterFilePath -Id $script:tlId).title | Should -Be '後'
			(Set-WebMcpChapter -Id $script:tlId -Chapter @()).result | Should -Be 'cleared'
			@(Get-WebVideoNote -Path $script:chapterFilePath -Id $script:tlId).Count | Should -Be 0
		}

		It '正しくない時刻や、番組より後ろの時刻は、断ること' {
			foreach ($time in '', '12', '0:99', 'abc', '30:00', '1:00:00') { Set-WebMcpChapter -Id $script:tlId -Chapter @(@{ time = $time ; title = 'x' }) | Should -BeOfType [String] }
			Set-WebMcpChapter -Id $script:tlId -Chapter @(@{ time = '0:01' ; title = ' ' }) | Should -Be $script:msg.McpChapterInvalid
			Set-WebMcpChapter -Id $script:tlId -Chapter @('0:01') | Should -Be $script:msg.McpChapterInvalid
			Set-WebMcpChapter -Id 'none' -Chapter @(@{ time = '0:01' ; title = 'x' }) | Should -Be $script:msg.McpVideoUnknown
			$script:chapterFilePath | Should -Not -Exist
		}
	}

	Context '話数' {
		It '「<Name>」の題名の話数は<Title>、番号は<File>と読み取ること' -ForEach @(
			@{ Name = 'ドラマ 第3話 出会い' ; Title = @(3) ; File = @() }
			@{ Name = 'ドラマ 第２期 #１２ 別れ' ; Title = @(12) ; File = @() }
			@{ Name = 'ドラマ 第2期 2026-01-02 Ep7 旅立ち' ; Title = @() ; File = @(7) }
			@{ Name = 'まとめ #1-3 一挙' ; Title = @(1, 2, 3) ; File = @() }
			@{ Name = 'まとめ 第1話～第3話' ; Title = @(1, 2, 3) ; File = @() }
			@{ Name = '第5回 大会 Ep2' ; Title = @(5) ; File = @(2) }
			@{ Name = 'ニュース 2026-12-31' ; Title = @() ; File = @() }
		) {
			$found = Get-WebEpisodeNumber -Name $Name
			@($found.Title) | Should -Be $Title
			@($found.File) | Should -Be $File
		}

		It 'シリーズの回を、話数の順に返すこと。ほかに合うシリーズも知らせること' {
			foreach ($number in 10, 2, 1) { New-TestVideo -Name ('夜の町/夜の町 第{0}話.mp4' -f $number) }
			New-TestVideo -Name '夜の町 特別編/夜の町 特別編.mp4'
			$script:tlWatch = @{ '夜の町 第1話' = @{ at = 0 ; of = 60 ; done = $true } }
			Update-TestIndex
			$result = Get-WebMcpSeries -Text '夜の町' -Limit 50 -Offset 0
			$result.series | Should -Be '夜の町'
			$result.episodes.number | Should -Be @(1, 2, 10)
			$result.episodes.watched | Should -Be @('yes', 'no', 'no')
			$result.other_series | Should -Be '夜の町 特別編'
			Get-WebMcpSeries -Text ' ' -Limit 50 -Offset 0 | Should -Be $script:msg.McpQueryRequired
		}
	}

	Context '抜けている回' {
		It '間が抜けている話数だけを返し、前に保存した回は分けること' {
			foreach ($number in 1, 2, 5, 6) { New-TestVideo -Name ('夜の町 本編/夜の町 本編 第{0}話.mp4' -f $number) }
			foreach ($number in 1, 2, 3) { New-TestVideo -Name ('そろった番組/そろった番組 #{0}.mp4' -f $number) }
			foreach ($number in 1, 50) { New-TestVideo -Name ('飛び飛び/飛び飛び 第{0}回.mp4' -f $number) }
			foreach ($number in 1, 3) { New-TestVideo -Name ('昔の番組/昔の番組 第{0}話.mp4' -f $number) -DaysAgo 100 }
			$script:tlStats = @([PSCustomObject]@{ Series = '夜の町' ; Title = '第3話 夜明け' ; Time = [DateTime]::Now ; Result = 'ok' ; Media = 'x' ; Keyword = 'k' })
			Update-TestIndex
			$result = Get-WebMcpMissing -Text '' -Days 60
			$result.series.series | Should -Be '夜の町 本編'
			$result.series[0].missing | Should -Be 4
			$result.series[0].downloaded_before | Should -Be 3
			$result.checked_series | Should -Be 3
			(Get-WebMcpMissing -Text '昔' -Days 365).series[0].missing | Should -Be 2
		}
	}

	Context '見る番組の候補' {
		BeforeEach {
			foreach ($number in 1, 2, 3) { New-TestVideo -Name ('見ている/見ている 第{0}話.mp4' -f $number) }
			New-TestVideo -Name '途中の番組/途中の番組.mp4'
			foreach ($number in 1, 2) { New-TestVideo -Name ('まだの番組/まだの番組 第{0}話.mp4' -f $number) }
			New-TestVideo -Name '見終わった/見終わった.mp4'
			Update-TestIndex
			$script:tlWatch = @{ '見ている 第1話' = @{ at = 0 ; of = 2700 ; done = $true } ; '途中の番組' = @{ at = 5400 ; of = 6000 ; done = $false } ; '見終わった' = @{ at = 0 ; of = 60 ; done = $true } }
			foreach ($name in '見ている 第1話', '見ている 第2話', '見ている 第3話', '見終わった') { Set-TestDetail -Name $name -Minutes 45 }
			Set-TestDetail -Name '途中の番組' -Minutes 100
			foreach ($name in 'まだの番組 第1話', 'まだの番組 第2話') { Set-TestDetail -Name $name -Minutes 25 -Description '旅のはなし' }
		}

		It '続き、次の回、まだ見ていない番組を、1つのシリーズから1本ずつ返すこと' {
			$result = Get-WebMcpSuggestion -Text '' -MaxMinutes 0 -Limit 10
			$result.videos.kind | Should -Be @('resume', 'next', 'new')
			$result.videos.title | Should -Be @('途中の番組', '見ている 第2話', 'まだの番組 第1話')
			$result.videos[0].minutes_left | Should -Be 10
		}

		It '長さと言葉で絞り込むこと。途中の番組は、残りの長さで比べること' {
			(Get-WebMcpSuggestion -Text '' -MaxMinutes 30 -Limit 10).videos.title | Should -Be @('途中の番組', 'まだの番組 第1話')
			(Get-WebMcpSuggestion -Text '旅' -MaxMinutes 0 -Limit 10).videos.title | Should -Be 'まだの番組 第1話'
			@((Get-WebMcpSuggestion -Text 'ない言葉' -MaxMinutes 0 -Limit 10).videos).Count | Should -Be 0
		}

		It '見ている番組の傾向を返すこと' {
			$script:tlStats = @(1..3).ForEach({ [PSCustomObject]@{ Series = 'まだの番組' ; Title = $_ ; Time = [DateTime]::Now ; Result = 'ok' ; Media = 'TBS' ; Keyword = 'k' } })
			New-TestVideo -Name 'まだの番組/まだの番組 第3話.mp4'
			Update-TestIndex
			$result = Get-WebMcpHabit
			$result.watch_records | Should -Be 3
			$result.most_watched.series | Should -Contain '見ている'
			$result.saved_not_watched.series | Should -Be 'まだの番組'
			$result.saved_12_weeks.broadcasters[0].name | Should -Be 'TBS'
		}
	}

	Context '設定の提案' {
		BeforeEach {
			$script:webUserSettingFile = Join-Path $script:tlRoot 'user_setting.ps1'
			$script:tlSetting = @(
				'# 自分で書いた行', '##Start Setting Generated from GUI', '$script:downloadBaseDir = ''/secret/folder''', '$script:myPlatformToken = ''secret-token-value''',
				'$script:loopIntervalMin = 60', '$script:parallelDownloadFileNum = $(if ($IsMacOS) { 3 } else { 5 })', '$script:embedSubtitle = $true', '$script:guiStartLoop = ''secret-pc''', '##End Setting Generated from GUI', '$script:rateLimit = 5'
			)
			[System.IO.File]::WriteAllText($script:webUserSettingFile, ($script:tlSetting -join "`n") + "`n")
			Mock Update-WebSetting {}
		}

		It '認証情報、フォルダの場所、自分で書いた式を、AIに返さないこと' {
			$result = Get-WebMcpSetting
			$json = ConvertTo-Json -InputObject $result -Depth 6
			$json | Should -Not -Match 'secret|IsMacOS'
			$result.not_shown | Should -Contain $script:msg.downloadDirHeader
			$find = { Param ($Name) $result.settings.Where({ $_.name -ceq $Name })[0] }
			(& $find 'loopIntervalMin').value | Should -Be '60'
			(& $find 'loopIntervalMin').can_propose | Should -BeTrue
			(& $find 'timeoutSec').value | Should -Be 'default'
			(& $find 'parallelDownloadFileNum').can_propose | Should -BeFalse
			(& $find 'rateLimit').can_propose | Should -BeFalse
			(& $find 'emptyDownloadBaseDir').can_propose | Should -BeFalse
			$result.not_shown | Should -Contain $script:msg.guiStartLoopHeader
			(& $find 'ytdlOption').choices.Count | Should -Be 4
			(& $find 'ytdlOption').choice_labels.Count | Should -Be 4
		}

		It '確かめるまで変えず、選んだ項目だけを変えて、ほかの行は残すこと' {
			$result = Add-WebMcpSetting -Change @(@{ name = 'loopIntervalMin' ; value = '120' }, @{ name = 'embedSubtitle' ; value = 'false' }, @{ name = 'timeoutSec' ; value = 'default' }, @{ name = 'multithreadNum' ; value = '10' }) -Reason '理由'
			$result.count | Should -Be 2
			[System.IO.File]::ReadAllText($script:webUserSettingFile) | Should -Be (($script:tlSetting -join "`n") + "`n")
			$proposal = $script:webProposals[0]
			(Complete-WebProposal -Id $proposal.id -Accept $true -Item @('loopIntervalMin', 'emptyDownloadBaseDir')).ok | Should -BeTrue
			$text = [System.IO.File]::ReadAllText($script:webUserSettingFile)
			$text | Should -Match 'loopIntervalMin = 120'
			$text | Should -Not -Match 'emptyDownloadBaseDir'
			foreach ($line in $script:tlSetting.Where({ $_ -notmatch 'loopIntervalMin' })) { $text | Should -Match ([Regex]::Escape($line)) }
			$script:webProposals.Count | Should -Be 0
			Should -Invoke Update-WebSetting -Times 1 -Exactly
		}

		It '提案のあとに設定が変わっていれば、上書きしないこと。断れば、何も変えないこと' {
			Add-WebMcpSetting -Change @(@{ name = 'loopIntervalMin' ; value = '120' }) -Reason '' | Out-Null
			$changed = [System.IO.File]::ReadAllText($script:webUserSettingFile).Replace('loopIntervalMin = 60', 'loopIntervalMin = 30')
			[System.IO.File]::WriteAllText($script:webUserSettingFile, $changed)
			$id = $script:webProposals[0].id
			(Complete-WebProposal -Id $id -Accept $true -Item @('loopIntervalMin')).ok | Should -BeFalse
			(Complete-WebProposal -Id $id -Accept $false -Item @()).ok | Should -BeTrue
			[System.IO.File]::ReadAllText($script:webUserSettingFile) | Should -Be $changed
		}

		It '<Name>を「<Value>」にする提案は、断ること' -ForEach @(
			@{ Name = 'myPlatformToken' ; Value = 'x' } ; @{ Name = 'downloadBaseDir' ; Value = '/' } ; @{ Name = 'emptyDownloadBaseDir' ; Value = 'true' } ; @{ Name = 'guiStartLoop' ; Value = 'true' } ; @{ Name = 'disableUpdateYoutubedl' ; Value = 'true' }
			@{ Name = 'ytdlBaseArgs' ; Value = '--exec x' } ; @{ Name = 'ytdlOption' ; Value = '--exec x' } ; @{ Name = 'loopIntervalMin' ; Value = '0' } ; @{ Name = 'loopIntervalMin' ; Value = '3600' } ; @{ Name = 'loopIntervalMin' ; Value = "120`n" } ; @{ Name = 'embedSubtitle' ; Value = '$(x)' }
			@{ Name = 'parallelDownloadFileNum' ; Value = '2' } ; @{ Name = 'rateLimit' ; Value = '10' } ; @{ Name = 'none' ; Value = '1' }
		) {
			Add-WebMcpSetting -Change @(@{ name = $Name ; value = $Value }) -Reason '' | Should -BeOfType [String]
			$script:webProposals.Count | Should -Be 0
		}
	}
}
