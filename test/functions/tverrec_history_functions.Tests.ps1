Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	. (Join-Path $PSScriptRoot 'tverrec_functions.TestSetup.ps1')
}

AfterAll {
	if ($script:cleanupUserSetting) { Remove-Item -LiteralPath $script:userSettingPath -ErrorAction SilentlyContinue }
}

Describe '字幕の有無の記録と再ダウンロード(#312)' {
	BeforeAll {
		$script:subSaved = @{}
		foreach ($n in 'redownloadWhenSubtitleAdded', 'embedSubtitle', 'videoContainerFormat', 'ytdlPath', 'histFilePath', 'histLockFilePath', 'histHasSubtitleColumn', 'proxyUrl', 'ytdlRandomIp') {
			$script:subSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		$script:subDir = Join-Path ([IO.Path]::GetTempPath()) ('TVerRecSub{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:subDir | Out-Null
	}
	AfterAll {
		foreach ($n in $script:subSaved.Keys) {
			if ('__unset__' -eq $script:subSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:subSaved[$n] }
		}
		Remove-Item -LiteralPath $script:subDir -Recurse -Force -ErrorAction SilentlyContinue
		Remove-Item Env:FAKE_YTDL_OUT, Env:FAKE_YTDL_EXIT -ErrorAction SilentlyContinue
	}
	BeforeEach {
		$script:redownloadWhenSubtitleAdded = $true
		$script:embedSubtitle = $true
		$script:videoContainerFormat = 'mp4'
		$script:histHasSubtitleColumn = $false
		$script:proxyUrl = ''
		$script:ytdlRandomIp = $false
	}

	Context 'Test-SubtitleTrackingEnabled' {
		It '設定が有効・字幕埋め込み有効・mp4なら有効' { Test-SubtitleTrackingEnabled | Should -BeTrue }
		It '設定が無効なら無効' { $script:redownloadWhenSubtitleAdded = $false ; Test-SubtitleTrackingEnabled | Should -BeFalse }
		It '字幕を埋め込まない設定なら無効' { $script:embedSubtitle = $false ; Test-SubtitleTrackingEnabled | Should -BeFalse }
		It 'mp4以外なら無効' { $script:videoContainerFormat = 'ts' ; Test-SubtitleTrackingEnabled | Should -BeFalse }
	}

	Context 'Get-VideoSubtitleStatus' -Skip:$IsWindows {
		BeforeAll {
			$script:ytdlPath = Join-Path $script:subDir 'yt-dlp'
			Set-Content -LiteralPath $script:ytdlPath -Value "#!/bin/sh`nprintf '%s' `"`$FAKE_YTDL_OUT`"`nexit `${FAKE_YTDL_EXIT:-0}`n"
			chmod +x $script:ytdlPath
		}
		It '字幕のJSONが返れば1' {
			$env:FAKE_YTDL_OUT = '{"ja": [{"url": "https://example.com/a.vtt", "ext": "vtt"}]}' ; $env:FAKE_YTDL_EXIT = '0'
			Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Should -Be '1'
		}
		It 'NAが返れば0' {
			$env:FAKE_YTDL_OUT = 'NA' ; $env:FAKE_YTDL_EXIT = '0'
			Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Should -Be '0'
		}
		It '空のJSONオブジェクトなら0' {
			$env:FAKE_YTDL_OUT = '{}' ; $env:FAKE_YTDL_EXIT = '0'
			Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Should -Be '0'
		}
		It 'yt-dlpが失敗した場合は不明(空文字)' {
			$env:FAKE_YTDL_OUT = '' ; $env:FAKE_YTDL_EXIT = '1'
			Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Should -Be ''
		}
		It '想定外の出力は不明(空文字)' {
			$env:FAKE_YTDL_OUT = 'unexpected output' ; $env:FAKE_YTDL_EXIT = '0'
			Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Should -Be ''
		}
		It '出力がない場合は不明(空文字)' {
			$env:FAKE_YTDL_OUT = '' ; $env:FAKE_YTDL_EXIT = '0'
			Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Should -Be ''
		}
	}

	Context '履歴ファイルの列追加' {
		BeforeEach {
			$script:histFilePath = Join-Path $script:subDir ('history{0}.csv' -f [Guid]::NewGuid().ToString('N'))
			$script:histLockFilePath = Join-Path $script:subDir 'history.lock'
			Mock Wait-FileLock {}
			Mock Unlock-File {}
			$header = '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated"'
			@($header, '"https://tver.jp/episodes/ep1","","tag/drama","番組A","","第1話","局","2026年01月01日放送","2026-01-01 00:00:00","d","a.mp4","a/a.mp4","1"') | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
		}
		It '列がなければTest-HistorySubtitleColumnは$false' { Test-HistorySubtitleColumn | Should -BeFalse }
		It 'Add-HistorySubtitleColumn: 列を追加し、既存の行の値は変えず、空の列を持たせる' {
			Add-HistorySubtitleColumn | Should -Be 'Added'
			Test-HistorySubtitleColumn | Should -BeTrue
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].series | Should -Be '番組A'
			$rows[0].videoValidated | Should -Be '1'
			$rows[0].subtitle | Should -Be ''
			Test-Path ('{0}.bak' -f $script:histFilePath) | Should -BeTrue
		}
		It 'Add-HistorySubtitleColumn: すでに列があれば何もしない(冪等)' {
			Add-HistorySubtitleColumn | Out-Null
			$before = Get-Content -LiteralPath $script:histFilePath -Raw
			$script:histHasSubtitleColumn = $false
			Add-HistorySubtitleColumn | Should -Be 'Exists'
			Get-Content -LiteralPath $script:histFilePath -Raw | Should -Be $before
		}
		It 'Add-HistorySubtitleColumn: ヘッダーだけの履歴にも列を追加できる' {
			(Get-Content -LiteralPath $script:histFilePath -TotalCount 1) | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
			Add-HistorySubtitleColumn | Should -Be 'Added'
			Test-HistorySubtitleColumn | Should -BeTrue
			(Get-Content -LiteralPath $script:histFilePath -TotalCount 1) | Should -Match '"subtitle"$'
		}
		It 'Add-HistorySubtitleColumn: 追加後は新しい形式のレコードを追記できる' {
			Add-HistorySubtitleColumn | Out-Null
			$videoInfo = [PSCustomObject]@{ episodePageURL = 'https://tver.jp/episodes/ep2' ; seriesPageURL = '' ; keyword = 'k' ; seriesName = 's' ; seasonName = '' ; episodeName = 'e' ; mediaName = 'm' ; broadcastDate = 'b' ; fileDir = 'd' ; fileName = 'f.mp4' ; fileRelPath = 'd/f.mp4' ; validated = '0' ; subtitle = '1' }
			$record = Format-HistoryRecord $videoInfo
			$record.subtitle | Should -Be '1'
			{ $record | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8 -Append } | Should -Not -Throw
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 2
		}
		It 'Format-HistoryRecord: 字幕の再確認の設定にかかわらず、常にsubtitle列を持つ(videoInfoにsubtitleがなければ空)' {
			$videoInfo = [PSCustomObject]@{ episodePageURL = 'u' ; seriesPageURL = '' ; keyword = 'k' ; seriesName = 's' ; seasonName = '' ; episodeName = 'e' ; mediaName = 'm' ; broadcastDate = 'b' ; fileDir = 'd' ; fileName = 'f.mp4' ; fileRelPath = 'd/f.mp4' ; validated = '0' }
			$script:redownloadWhenSubtitleAdded = $false
			(Format-HistoryRecord $videoInfo).PSObject.Properties['subtitle'] | Should -Not -BeNullOrEmpty
			(Format-HistoryRecord $videoInfo).subtitle | Should -Be ''
			$script:redownloadWhenSubtitleAdded = $true
			(Format-HistoryRecord $videoInfo).subtitle | Should -Be ''
		}
		It 'Format-HistoryRecord: レコードの列の並びは履歴ファイルの列の並びと一致する' {
			$videoInfo = [PSCustomObject]@{ episodePageURL = 'u' ; seriesPageURL = '' ; keyword = 'k' ; seriesName = 's' ; seasonName = '' ; episodeName = 'e' ; mediaName = 'm' ; broadcastDate = 'b' ; fileDir = 'd' ; fileName = 'f.mp4' ; fileRelPath = 'd/f.mp4' ; validated = '0' }
			$sampleHeader = (Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/sample/history.sample.csv') -TotalCount 1) -replace '"', ''
			(Format-HistoryRecord $videoInfo).PSObject.Properties.Name -join ',' | Should -Be $sampleHeader
		}
	}

	Context '字幕の再確認の対象を「ダウンロード済み」から除く' {
		BeforeAll {
			$script:subHists = @(
				[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_has' ; subtitle = '1' },
				[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_none' ; subtitle = '0' },
				[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_unknown' ; subtitle = '' }
			)
		}
		It 'Remove-SubtitleRecheckTarget: 有効なら字幕なし(0)の行だけ除く' {
			$r = @(Remove-SubtitleRecheckTarget $script:subHists)
			$r.Count | Should -Be 2
			$r.videoPage | Should -Not -Contain 'https://tver.jp/episodes/ep_none'
		}
		It 'Remove-SubtitleRecheckTarget: 字幕の追加で再ダウンロード済み(2)の行は除かない(再確認の対象にしない)' {
			$hists = @($script:subHists) + @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_redownloaded' ; subtitle = '2' })
			$r = @(Remove-SubtitleRecheckTarget $hists)
			$r.Count | Should -Be 3
			$r.videoPage | Should -Contain 'https://tver.jp/episodes/ep_redownloaded'
		}
		It 'Remove-SubtitleRecheckTarget: 無効なら何も除かない' {
			$script:redownloadWhenSubtitleAdded = $false
			@(Remove-SubtitleRecheckTarget $script:subHists).Count | Should -Be 3
		}
		It 'Remove-SubtitleRecheckTarget: subtitle列がない履歴は何も除かない' {
			$old = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_old' })
			@(Remove-SubtitleRecheckTarget $old).Count | Should -Be 1
		}
		It 'Get-SubtitleRecheckIDSet: 字幕なし(0)の番組のエピソードIDだけを、大文字と小文字を区別せずに返す' {
			Mock Get-LatestHistoryCached { $script:subHists + @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_old' }) }
			$r = Get-SubtitleRecheckIDSet
			@($r) | Should -Be @('ep_none')
			$r.Contains('EP_NONE') | Should -BeTrue
		}
		It 'Get-SubtitleRecheckIDSet: 無効なら、履歴を読まずに空の集合を返す' {
			$script:redownloadWhenSubtitleAdded = $false
			Mock Get-LatestHistoryCached { $script:subHists }
			(Get-SubtitleRecheckIDSet).Count | Should -Be 0
			Should -Invoke Get-LatestHistoryCached -Times 0 -Exactly
		}
		It 'Invoke-HistoryMatchCheck: 字幕なしの番組は未ダウンロードとして返し、字幕あり・不明は除外する' {
			Mock Get-LatestHistory { $script:subHists }
			$videoLinks, $processedCount = Invoke-HistoryMatchCheck @('ep_has', 'ep_none', 'ep_unknown', 'ep_new')
			@($videoLinks) | Should -Contain 'ep_none'
			@($videoLinks) | Should -Contain 'ep_new'
			@($videoLinks) | Should -Not -Contain 'ep_has'
			@($videoLinks) | Should -Not -Contain 'ep_unknown'
			$processedCount | Should -Be 2
		}
		It 'Invoke-HistoryMatchCheck: 設定が無効なら従来どおり履歴にある番組はすべて除外する' {
			$script:redownloadWhenSubtitleAdded = $false
			Mock Get-LatestHistory { $script:subHists }
			$videoLinks, $processedCount = Invoke-HistoryMatchCheck @('ep_has', 'ep_none', 'ep_unknown', 'ep_new')
			@($videoLinks) | Should -Be @('ep_new')
			$processedCount | Should -Be 3
		}
	}
}

#----------------------------------------------------------------------
# 一括ダウンロード用のキャッシュ(履歴・無視リスト)
# * download_bulk.ps1が実行開始時に$script:histCache/$script:ignoreCacheを設定し、番組ごとの全件読み込みを避ける
#----------------------------------------------------------------------
Describe '一括ダウンロード用のキャッシュ' {
	BeforeAll {
		$script:cacheSaved = @{}
		foreach ($n in 'redownloadWhenSubtitleAdded', 'embedSubtitle', 'videoContainerFormat') {
			$script:cacheSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		function script:Remove-TestCacheVariable { Remove-Variable -Name histCache, histCacheStamp, histIdSet, ignoreCache -Scope Script -ErrorAction SilentlyContinue }
	}
	AfterAll {
		Remove-TestCacheVariable
		foreach ($n in $script:cacheSaved.Keys) {
			if ('__unset__' -eq $script:cacheSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:cacheSaved[$n] }
		}
	}
	BeforeEach {
		Remove-TestCacheVariable
		$script:redownloadWhenSubtitleAdded = $true
		$script:embedSubtitle = $true
		$script:videoContainerFormat = 'mp4'
		$script:cacheHists = @(
			[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_has' ; subtitle = '1' },
			[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_none' ; subtitle = '0' },
			[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_unknown' ; subtitle = '' }
		)
		Mock Get-LatestHistory { $script:cacheHists }
		Mock Read-IgnoreList { @('ignoreA', 'ignoreB') }
	}
	AfterEach { Remove-TestCacheVariable }

	Context 'Get-LatestHistoryCached' {
		It 'キャッシュがなければ履歴ファイルを読む' {
			@(Get-LatestHistoryCached).Count | Should -Be 3
			Should -Invoke Get-LatestHistory -Times 1 -Exactly
		}
		It 'キャッシュがあれば履歴ファイルを読まずにキャッシュを返す' {
			$script:histCache = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_cached' ; subtitle = '1' })
			$r = @(Get-LatestHistoryCached)
			$r.Count | Should -Be 1
			$r[0].videoPage | Should -Be 'https://tver.jp/episodes/ep_cached'
			Should -Invoke Get-LatestHistory -Times 0 -Exactly
		}
		It '空のキャッシュでも履歴ファイルを読まない(履歴が空の環境)' {
			$script:histCache = @()
			@(Get-LatestHistoryCached).Count | Should -Be 0
			Should -Invoke Get-LatestHistory -Times 0 -Exactly
		}
	}

	Context 'Add-LatestHistoryCache' {
		It 'キャッシュがなければ何もしない(キャッシュ変数を作らない)' {
			Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_x' })
			Test-Path Variable:Script:histCache | Should -BeFalse
		}
		It '同じvideoPageのレコードは置き換え、なければ追加し、ダウンロード済みIDの集合は差分で更新する' {
			$script:histCache = @(
				[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; subtitle = '0' },
				[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_b' ; subtitle = '1' }
			)
			$script:histIdSet = [System.Collections.Generic.HashSet[String]]::new()
			Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; subtitle = '1' })
			Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_c' ; subtitle = '0' })
			@($script:histCache).Count | Should -Be 3
			@($script:histCache).Where({ $_.videoPage -eq 'https://tver.jp/episodes/ep_a' }).Count | Should -Be 1
			@($script:histCache).Where({ $_.videoPage -eq 'https://tver.jp/episodes/ep_a' })[0].subtitle | Should -Be '1'
			$script:histIdSet.Contains('ep_a') | Should -BeTrue
		}
		It 'レコードがnullなら何もしない' {
			$script:histCache = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; subtitle = '0' })
			Add-LatestHistoryCache $null
			@($script:histCache).Count | Should -Be 1
		}
	}

	Context 'Get-IgnoreListCached' {
		It 'キャッシュがなければ無視リストのファイルを読む' {
			@(Get-IgnoreListCached) | Should -Be @('ignoreA', 'ignoreB')
			Should -Invoke Read-IgnoreList -Times 1 -Exactly
		}
		It 'キャッシュがあればファイルを読まずにキャッシュを返す' {
			$script:ignoreCache = @('cached')
			@(Get-IgnoreListCached) | Should -Be @('cached')
			Should -Invoke Read-IgnoreList -Times 0 -Exactly
		}
		It '空のキャッシュでもファイルを読まない(無視リストが空の環境)' {
			$script:ignoreCache = @()
			@(Get-IgnoreListCached).Count | Should -Be 0
			Should -Invoke Read-IgnoreList -Times 0 -Exactly
		}
	}

	Context 'Invoke-HistoryMatchCheck(履歴キャッシュあり)' {
		It 'キャッシュなしと同じ結果を返す(字幕なしは未ダウンロード扱い)' {
			$noCacheLinks, $noCacheCount = Invoke-HistoryMatchCheck @('ep_has', 'ep_none', 'ep_unknown', 'ep_new')
			$script:histCache = $script:cacheHists
			$links, $count = Invoke-HistoryMatchCheck @('ep_has', 'ep_none', 'ep_unknown', 'ep_new')
			@($links) | Should -Be @($noCacheLinks)
			$count | Should -Be $noCacheCount
			@($links) | Should -Be @('ep_none', 'ep_new')
			$count | Should -Be 2
		}
		It '設定が無効なら、字幕なしも含めて履歴にある番組をすべて除外する' {
			$script:redownloadWhenSubtitleAdded = $false
			$script:histCache = $script:cacheHists
			$links, $count = Invoke-HistoryMatchCheck @('ep_has', 'ep_none', 'ep_unknown', 'ep_new')
			@($links) | Should -Be @('ep_new')
			$count | Should -Be 3
		}
		It '履歴ファイルを読まず、ダウンロード済みIDのHashSetを使い回す' {
			$script:histCache = $script:cacheHists
			Invoke-HistoryMatchCheck @('ep_new') | Out-Null
			$first = $script:histIdSet
			($first -is [System.Collections.Generic.HashSet[String]]) | Should -BeTrue
			Invoke-HistoryMatchCheck @('ep_has') | Out-Null
			[Object]::ReferenceEquals($first, $script:histIdSet) | Should -BeTrue
			Should -Invoke Get-LatestHistory -Times 0 -Exactly
		}
		It '大文字小文字を区別しない(Compare-Objectと同じ)' {
			$script:histCache = $script:cacheHists
			$links, $count = Invoke-HistoryMatchCheck @('EP_HAS')
			@($links).Count | Should -Be 0
			$count | Should -Be 1
		}
		It 'Add-LatestHistoryCacheで追加した番組は、次の判定でダウンロード済みになる' {
			$script:histCache = $script:cacheHists
			$links, $count = Invoke-HistoryMatchCheck @('ep_new')
			@($links) | Should -Be @('ep_new')
			Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_new' ; subtitle = '1' })
			$links, $count = Invoke-HistoryMatchCheck @('ep_new')
			@($links).Count | Should -Be 0
			$count | Should -Be 1
		}
		It '履歴が空のキャッシュなら、すべて未ダウンロードとして返す' {
			$script:histCache = @()
			$links, $count = Invoke-HistoryMatchCheck @('ep_a', 'ep_b')
			@($links) | Should -Be @('ep_a', 'ep_b')
			$count | Should -Be 0
		}
	}
}

#----------------------------------------------------------------------
# ダウンロード履歴の安全な保存・字幕の有無の更新
#----------------------------------------------------------------------
Describe 'ダウンロード履歴の書き込み' {
	BeforeAll {
		$script:wSaved = @{}
		foreach ($n in 'histFilePath', 'histLockFilePath', 'histHasSubtitleColumn') {
			$script:wSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		$script:wHeader = '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated","subtitle"'
		$script:wHeaderNoSubtitle = '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated"'
		function script:Get-TestWriteRow {
			Param ([String]$Id, [String]$Subtitle = '0')
			return ('"https://tver.jp/episodes/{0}"' -f $Id) + (',""' * 7) + ',"2026-01-01 00:00:00"' + (',""' * 3) + (',"1","{0}"' -f $Subtitle)
		}
	}
	AfterAll {
		foreach ($n in $script:wSaved.Keys) {
			if ('__unset__' -eq $script:wSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:wSaved[$n] }
		}
	}
	BeforeEach {
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Start-Sleep {}
		Mock Write-Warning {}
		Remove-Variable -Name histHasSubtitleColumn -Scope Script -ErrorAction SilentlyContinue	# 列の有無はファイルごとに判定し直す
		$script:wDir = Join-Path $TestDrive ('write{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:wDir -Force | Out-Null
		$script:histFilePath = Join-Path $script:wDir 'history.csv'
		$script:histLockFilePath = Join-Path $script:wDir 'history.lock'
	}

	Context 'Save-HistoryFile' {
		It 'レコードをCSVで保存し、直前の履歴を.bakに退避すること' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader, (Get-TestWriteRow 'epAAAAAAAA'), (Get-TestWriteRow 'epBBBBBBBB'))
			$records = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8 | Where-Object { $_.videoPage -like '*epAAAAAAAA' })
			Save-HistoryFile -Records $records
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].videoPage | Should -Be 'https://tver.jp/episodes/epAAAAAAAA'
			$bak = $script:histFilePath + '.bak'
			Test-Path -LiteralPath $bak | Should -BeTrue
			@(Import-Csv -LiteralPath $bak -Encoding UTF8).Count | Should -Be 2
		}
		It '保存後に一時ファイルが残らないこと' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader, (Get-TestWriteRow 'epAAAAAAAA'))
			Save-HistoryFile -Records @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			@(Get-ChildItem -LiteralPath $script:wDir -Filter '*.tmp').Count | Should -Be 0
		}
		It 'レコードが0件なら、元のCSVヘッダーだけを残すこと' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader, (Get-TestWriteRow 'epAAAAAAAA'))
			Save-HistoryFile -Records @()
			@(Get-Content -LiteralPath $script:histFilePath).Count | Should -Be 1
			(Get-Content -LiteralPath $script:histFilePath -TotalCount 1) | Should -Be $script:wHeader
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 0
		}
		It 'レコードが$nullでも、元のCSVヘッダーだけを残すこと' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader, (Get-TestWriteRow 'epAAAAAAAA'))
			Save-HistoryFile -Records $null
			(Get-Content -LiteralPath $script:histFilePath -TotalCount 1) | Should -Be $script:wHeader
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 0
		}
		It 'ヘッダーだけに整理したあとも、新しいレコードを追記して読み取れること' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader, (Get-TestWriteRow 'epAAAAAAAA'))
			Save-HistoryFile -Records @()
			Add-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value (Get-TestWriteRow 'epNEW00001')
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].videoPage | Should -Be 'https://tver.jp/episodes/epNEW00001'
		}
		It 'テキスト行で保存できること' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader)
			Save-HistoryFile -Lines @('line1', 'line2')
			@(Get-Content -LiteralPath $script:histFilePath) | Should -Be @('line1', 'line2')
		}
		It 'テキスト行が空なら、空のファイルになること' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader)
			Save-HistoryFile -Lines @()
			(Get-Item -LiteralPath $script:histFilePath).Length | Should -Be 0
		}
		It '履歴ファイルのヘッダーが読めず保存に失敗したときは、例外にして元の履歴を変更しないこと' {
			Set-Content -LiteralPath $script:histFilePath -Value ''	# ヘッダーのない履歴
			$before = [IO.File]::ReadAllText($script:histFilePath)
			{ Save-HistoryFile -Records @() } | Should -Throw
			[IO.File]::ReadAllText($script:histFilePath) | Should -Be $before
			@(Get-ChildItem -LiteralPath $script:wDir -Filter '*.tmp').Count | Should -Be 0
		}
		It 'ファイルの置き換えに対応しない環境でも保存でき、直前の履歴を.bakに退避すること' {
			Mock Invoke-FileReplace { throw 'not supported' }
			Mock Start-Sleep {}
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader, (Get-TestWriteRow 'epAAAAAAAA'), (Get-TestWriteRow 'epBBBBBBBB'))
			Save-HistoryFile -Records @((Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)[0])
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 1
			@(Import-Csv -LiteralPath ($script:histFilePath + '.bak') -Encoding UTF8).Count | Should -Be 2
			@(Get-ChildItem -LiteralPath $script:wDir -Filter '*.tmp').Count | Should -Be 0
		}
	}

	Context 'ファイルの置き換えに対応しない環境での履歴の更新' {
		BeforeEach { Mock Invoke-FileReplace { throw 'not supported' } ; Mock Start-Sleep {} }
		It 'Add-HistorySubtitleColumn: 字幕の列を追加できること' {
			$saved = if (Test-Path Variable:Script:histHasSubtitleColumn) { $script:histHasSubtitleColumn } else { $false }
			try {
				$script:histHasSubtitleColumn = $false
				Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @('"videoPage","videoValidated"', '"https://tver.jp/episodes/epAAAAAAAA","1"')
				Add-HistorySubtitleColumn | Should -Be 'Added'
				$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
				$rows.Count | Should -Be 1
				$rows[0].PSObject.Properties.Name | Should -Contain 'subtitle'
			} finally { $script:histHasSubtitleColumn = $saved }
		}
		It 'Repair-HistoryFile: 警告を出さずに重複を削除できること' {
			$row = (Get-TestWriteRow 'epAAAAAAAA')
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader, $row, $row)
			$warnings = @(Repair-HistoryFile 3>&1)
			$warnings.Count | Should -Be 0
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 1
		}
	}

	Context 'Set-HistorySubtitleStatus' {
		BeforeEach {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader, (Get-TestWriteRow 'epAAAAAAAA' '0'))
			$script:wHist = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)[0]
		}
		It '履歴のレコードをコピーして、字幕の有無とダウンロード日時を更新したレコードを追記すること' {
			Set-HistorySubtitleStatus -VideoHist $script:wHist -Status '1'
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 2
			$rows[0].subtitle | Should -Be '0'	# 元のレコードは変わらない
			$rows[1].subtitle | Should -Be '1'
			$rows[1].videoPage | Should -Be 'https://tver.jp/episodes/epAAAAAAAA'
			$rows[1].downloadDate | Should -Not -Be '2026-01-01 00:00:00'
			[DateTime]::TryParse($rows[1].downloadDate, [Ref][DateTime]::MinValue) | Should -BeTrue
		}
		It '渡したレコード自体は変更しないこと' {
			Set-HistorySubtitleStatus -VideoHist $script:wHist -Status '1'
			$script:wHist.subtitle | Should -Be '0'
			$script:wHist.downloadDate | Should -Be '2026-01-01 00:00:00'
		}
		It '字幕の有無が不明(空文字)でも記録できること' {
			Set-HistorySubtitleStatus -VideoHist $script:wHist -Status ''
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 2
			$rows[1].subtitle | Should -Be ''
		}
		It '履歴ファイルのロックを取得して、処理後に解放すること' {
			Set-HistorySubtitleStatus -VideoHist $script:wHist -Status '1'
			Should -Invoke Wait-FileLock -Times 1 -Exactly
			Should -Invoke Unlock-File -Times 1 -Exactly
		}
		It 'subtitle列がない履歴には何も追記しないこと' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeaderNoSubtitle, ('"https://tver.jp/episodes/epAAAAAAAA"' + (',""' * 7) + ',"2026-01-01 00:00:00"' + (',""' * 3) + ',"1"'))
			$before = [IO.File]::ReadAllText($script:histFilePath)
			Set-HistorySubtitleStatus -VideoHist $script:wHist -Status '1'
			[IO.File]::ReadAllText($script:histFilePath) | Should -Be $before
			Should -Invoke Wait-FileLock -Times 0 -Exactly
		}
		It '-WhatIfでは追記しないこと' {
			$before = [IO.File]::ReadAllText($script:histFilePath)
			Set-HistorySubtitleStatus -VideoHist $script:wHist -Status '1' -WhatIf
			[IO.File]::ReadAllText($script:histFilePath) | Should -Be $before
		}
		It '追記に失敗したときは警告を出し、例外にせず、ロックも解放すること' {
			Mock Export-Csv { throw 'disk full' }
			Mock Start-Sleep {}
			$script:capturedWarnings = [System.Collections.Generic.List[String]]::new()
			Mock Write-Warning { $script:capturedWarnings.Add([String]$Message) }
			{ Set-HistorySubtitleStatus -VideoHist $script:wHist -Status '1' } | Should -Not -Throw
			# 警告は、再試行の4回分(試行回数の上限5回の手前まで)に続けて、「履歴を更新できない」と、その原因(例外メッセージ)の2つ
			$script:capturedWarnings.Count | Should -Be 6
			$script:capturedWarnings[4] | Should -Be $script:msg.HistUpdateFailed
			$script:capturedWarnings[5].Trim() | Should -Not -BeNullOrEmpty
			Should -Invoke Unlock-File -Times 1 -Exactly
		}
	}
}

#----------------------------------------------------------------------
# ダウンロード履歴ファイルの整理(Optimize / Limit / Repair)
#----------------------------------------------------------------------
Describe 'ダウンロード履歴ファイルの整理' {
	BeforeAll {
		$script:histSaved = @{}
		foreach ($n in 'histFilePath', 'histLockFilePath') {
			$script:histSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		$script:histTestHeader = '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated","subtitle"'
		function script:Get-TestHistRow {
			Param ([String]$Id, [String]$Date, [String]$Validated = '1')
			return ('"https://tver.jp/episodes/{0}"' -f $Id) + (',""' * 7) + (',"{0}"' -f $Date) + (',""' * 3) + (',"{0}"' -f $Validated) + ',""'
		}
		$script:dateFormat = 'yyyy-MM-dd HH:mm:ss'
	}
	AfterAll {
		foreach ($n in $script:histSaved.Keys) {
			if ('__unset__' -eq $script:histSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:histSaved[$n] }
		}
	}
	BeforeEach {
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Start-Sleep {}
		$script:histTestDir = Join-Path $TestDrive ('hist{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:histTestDir -Force | Out-Null
		$script:histFilePath = Join-Path $script:histTestDir 'history.csv'
		$script:histLockFilePath = Join-Path $script:histTestDir 'history.lock'
		$script:now = Get-Date
	}

	Context 'Optimize-HistoryFile' {
		It 'NULL文字を含む行を取り除く' {
			$good1 = Get-TestHistRow -Id 'epAAAAAAAA' -Date $script:now.ToString($script:dateFormat)
			$good2 = Get-TestHistRow -Id 'epBBBBBBBB' -Date $script:now.ToString($script:dateFormat)
			Set-Content -LiteralPath $script:histFilePath -Value @($script:histTestHeader, $good1, "broken`0line", $good2) -Encoding UTF8
			Optimize-HistoryFile 3>$null
			(Get-Content -LiteralPath $script:histFilePath -Raw) | Should -Not -Match "`0"
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 2
			$rows.videoPage | Should -Be @('https://tver.jp/episodes/epAAAAAAAA', 'https://tver.jp/episodes/epBBBBBBBB')
		}
		It 'videoValidatedが整数でない行は、件数を警告し、元の履歴を残して取り除く。downloadDateが日付でない行は、現在の日時にして残す' {
			$date = $script:now.ToString($script:dateFormat)
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @(
				$script:histTestHeader
				(Get-TestHistRow -Id 'epOK000001' -Date $date -Validated '1')
				(Get-TestHistRow -Id 'epBadVal01' -Date $date -Validated 'abc')
				(Get-TestHistRow -Id 'epEmptyVal' -Date $date -Validated '')
				(Get-TestHistRow -Id 'epBadDate1' -Date 'invalid')
				(Get-TestHistRow -Id 'epBadDate2' -Date '2026-13-45 00:00:00')
			)
			$warning = @(Optimize-HistoryFile 3>&1)
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.videoPage | Should -Be @('epOK000001', 'epBadDate1', 'epBadDate2').ForEach({ 'https://tver.jp/episodes/{0}' -f $_ })
			foreach ($row in $rows) { $row.downloadDate | Should -BeGreaterOrEqual $date }
			$backup = @(Get-ChildItem -LiteralPath $script:histTestDir -Filter 'history.csv.*_*.bak')
			$backup.Count | Should -Be 1
			@(Import-Csv -LiteralPath $backup[0].FullName -Encoding UTF8).videoPage | Should -Contain 'https://tver.jp/episodes/epBadVal01'
			$warning.Count | Should -Be 1
			[String]$warning[0] | Should -BeLike ('*2*{0}' -f $backup[0].Name)
		}
		It '読み取れない行がなければ、警告せず、別の控えも作らないこと' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:histTestHeader, (Get-TestHistRow -Id 'epAAAAAAAA' -Date $script:now.ToString($script:dateFormat)))
			@(Optimize-HistoryFile 3>&1).Count | Should -Be 0
			@(Get-ChildItem -LiteralPath $script:histTestDir -Filter 'history.csv.*_*.bak').Count | Should -Be 0
		}
		It 'Excelで、シフトJISのCSVとして保存し直し、その後にUTF-8の行が追記されていても、番組名を元どおりに読み取ること' {
			$getRow = { Param ($Id, $Title) (Get-TestHistRow -Id $Id -Date '2026/12/5 9:03') -replace '^("[^"]+",""),""', ('$1,"{0}"' -f $Title) }
			$shiftJis = [Text.Encoding]::GetEncoding(932)
			$bytes = $shiftJis.GetBytes(('{0}{1}{2}{1}' -f $script:histTestHeader.Replace('"', ''), "`r`n", (& $getRow 'epAAAAAAAA' 'ドラマ／表示①～').Replace('"', '')))
			$bytes += [Text.Encoding]::UTF8.GetBytes(('{0}{1}' -f (& $getRow 'epBBBBBBBB' 'アニメ／表示'), "`n"))
			[IO.File]::WriteAllBytes($script:histFilePath, $bytes)
			Optimize-HistoryFile 3>$null
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.videoPage | Should -Be @('https://tver.jp/episodes/epAAAAAAAA', 'https://tver.jp/episodes/epBBBBBBBB')
			$rows.genre | Should -Be @('ドラマ／表示①～', 'アニメ／表示')
			$rows[0].downloadDate | Should -BeExactly '2026-12-05 09:03:00'
		}
		It 'Excelなどで保存し直して、日時が「<Text>」の形に変わった行は、削除せずに元の形に戻すこと' -ForEach @(
			@{ Text = '2026/12/5 9:03' ; Expected = '2026-12-05 09:03:00' }
			@{ Text = '2026/12/05 09:03:07' ; Expected = '2026-12-05 09:03:07' }
			@{ Text = '2026-12-5 9:03' ; Expected = '2026-12-05 09:03:00' }
			@{ Text = '2026/12/5' ; Expected = '2026-12-05 00:00:00' }
		) {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:histTestHeader, (Get-TestHistRow -Id 'epAAAAAAAA' -Date $Text))
			Optimize-HistoryFile 3>$null
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].downloadDate | Should -BeExactly $Expected
			$rows[0].videoValidated | Should -BeExactly '1'
		}
		It '日時を、このPCの地域の設定(<Culture>)の形で保存し直しても、読み取ること。時刻だけの行は、読み取らないこと' -ForEach @(
			@{ Culture = 'en-US' ; Text = '12/5/2026 9:03' }
			@{ Culture = 'en-GB' ; Text = '05/12/2026 09:03' }
		) {
			$saved = [Globalization.CultureInfo]::CurrentCulture
			try {
				[Globalization.CultureInfo]::CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo($Culture)
				ConvertTo-HistoryDateText -Text $Text | Should -BeExactly '2026-12-05 09:03:00'
				ConvertTo-HistoryDateText -Text '9:03' | Should -BeExactly ''
			} finally { [Globalization.CultureInfo]::CurrentCulture = $saved }
		}
		It '問題のない履歴は内容を変えない' {
			$date = $script:now.ToString($script:dateFormat)
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:histTestHeader, (Get-TestHistRow -Id 'epAAAAAAAA' -Date $date -Validated '0'), (Get-TestHistRow -Id 'epBBBBBBBB' -Date $date -Validated '3'))
			Optimize-HistoryFile 3>$null
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 2
			$rows[0].videoValidated | Should -Be '0'
			$rows[1].videoValidated | Should -Be '3'
			$rows[0].downloadDate | Should -Be $date
		}
		It 'BOMとCRLFで保存し直した履歴も、列と番組を正しく読み、番組を消さないこと' {
			$date = $script:now.ToString($script:dateFormat)
			$text = (@($script:histTestHeader, (Get-TestHistRow -Id 'epAAAAAAAA' -Date $date), (Get-TestHistRow -Id 'epBBBBBBBB' -Date $date)) -join "`r`n") + "`r`n"
			[IO.File]::WriteAllText($script:histFilePath, $text, [Text.UTF8Encoding]::new($true))
			Test-HistorySubtitleColumn | Should -BeTrue
			Optimize-HistoryFile 3>$null
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).videoPage | Should -Be @('https://tver.jp/episodes/epAAAAAAAA', 'https://tver.jp/episodes/epBBBBBBBB')
		}
		It '表計算ソフトで保存し直して日付の形が変わった番組を、消さないこと(<_>)' -ForEach @('2026/12/5 9:03', '2026/12/05 09:03:10') {
			# * 消すと、履歴が0件になり、.bakも次の整理で上書きされて、元に戻せなくなる
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:histTestHeader, (Get-TestHistRow -Id 'epAAAAAAAA' -Date $_), (Get-TestHistRow -Id 'epBBBBBBBB' -Date $_))
			Optimize-HistoryFile 3>$null
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 2
		}
		It '処理の前後でロックを取得・解除する' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:histTestHeader, (Get-TestHistRow -Id 'epAAAAAAAA' -Date $script:now.ToString($script:dateFormat)))
			Optimize-HistoryFile 3>$null
			Should -Invoke Wait-FileLock -Times 2 -Exactly
			Should -Invoke Unlock-File -Times 2 -Exactly
		}
	}

	Context 'Limit-HistoryFile' {
		It '指定日数より前の履歴を取り除き、期間内の履歴は残す' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @(
				$script:histTestHeader
				(Get-TestHistRow -Id 'epRecent01' -Date $script:now.AddDays(-10).ToString($script:dateFormat))
				(Get-TestHistRow -Id 'epOld00001' -Date $script:now.AddDays(-40).ToString($script:dateFormat))
				(Get-TestHistRow -Id 'epToday001' -Date $script:now.ToString($script:dateFormat))
			)
			Limit-HistoryFile -retentionPeriod 30 3>$null
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.videoPage | Should -Be @('https://tver.jp/episodes/epRecent01', 'https://tver.jp/episodes/epToday001')
		}
		It '保持期間が短ければ、より新しい履歴も取り除く' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @(
				$script:histTestHeader
				(Get-TestHistRow -Id 'epRecent01' -Date $script:now.AddDays(-10).ToString($script:dateFormat))
				(Get-TestHistRow -Id 'epToday001' -Date $script:now.ToString($script:dateFormat))
			)
			Limit-HistoryFile -retentionPeriod 5 3>$null
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].videoPage | Should -Be 'https://tver.jp/episodes/epToday001'
		}
		It '日付を解釈できない行がある場合は、履歴を変更しない' {
			$lines = @($script:histTestHeader, (Get-TestHistRow -Id 'epRecent01' -Date $script:now.AddDays(-10).ToString($script:dateFormat)), (Get-TestHistRow -Id 'epBadDate1' -Date 'invalid'))
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value $lines
			$before = Get-Content -LiteralPath $script:histFilePath -Raw
			{ Limit-HistoryFile -retentionPeriod 30 3>$null } | Should -Not -Throw
			Get-Content -LiteralPath $script:histFilePath -Raw | Should -Be $before
		}
		It '失敗してもロックを解除する' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:histTestHeader, (Get-TestHistRow -Id 'epBadDate1' -Date 'invalid'))
			Limit-HistoryFile -retentionPeriod 30 3>$null
			Should -Invoke Unlock-File -Times 1 -Exactly
		}
	}

	Context 'Repair-HistoryFile' {
		It 'videoPageが重複している場合は、最新のdownloadDateのレコードだけ残す' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @(
				$script:histTestHeader
				(Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-01 00:00:00' -Validated '0')
				(Get-TestHistRow -Id 'epBBBBBBBB' -Date '2026-01-02 00:00:00' -Validated '1')
				(Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-03 00:00:00' -Validated '1')
			)
			Repair-HistoryFile 3>$null
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 2
			($rows.Where({ $_.videoPage -like '*epAAAAAAAA' })).downloadDate | Should -Be '2026-01-03 00:00:00'
			($rows.Where({ $_.videoPage -like '*epAAAAAAAA' })).videoValidated | Should -Be '1'
		}
		It 'downloadDateが同じレコードは、後から追記したほうを残す(先のチェック失敗で、後のチェック済みを消さない)' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @(
				$script:histTestHeader
				(Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-01 00:00:00' -Validated '3')
				(Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-01 00:00:00' -Validated '1')
			)
			Repair-HistoryFile 3>$null
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].videoValidated | Should -Be '1'
		}
		It '最新のレコードがvideoValidated=3(検証失敗)の番組は、履歴から取り除く' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @(
				$script:histTestHeader
				(Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-01 00:00:00' -Validated '1')
				(Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-02 00:00:00' -Validated '3')
				(Get-TestHistRow -Id 'epBBBBBBBB' -Date '2026-01-02 00:00:00' -Validated '1')
			)
			Repair-HistoryFile 3>$null
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].videoPage | Should -Be 'https://tver.jp/episodes/epBBBBBBBB'
		}
		It '全件が取り除かれても、CSVのヘッダーを残す' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:histTestHeader, (Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-01 00:00:00' -Validated '3'))
			Repair-HistoryFile 3>$null
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 0
			(Get-Content -LiteralPath $script:histFilePath -TotalCount 1) | Should -Match 'videoPage'
			# 次の追記を読み取れること
			Add-Content -LiteralPath $script:histFilePath -Value (Get-TestHistRow -Id 'epCCCCCCCC' -Date '2026-02-01 00:00:00') -Encoding UTF8
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)[0].videoPage | Should -Be 'https://tver.jp/episodes/epCCCCCCCC'
		}
		It '直前の履歴を.bakに退避し、一時ファイルを残さない' {
			$lines = @($script:histTestHeader, (Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-01 00:00:00' -Validated '1'), (Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-02 00:00:00' -Validated '1'))
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value $lines
			$before = Get-Content -LiteralPath $script:histFilePath -Raw
			Repair-HistoryFile 3>$null
			Get-Content -LiteralPath ($script:histFilePath + '.bak') -Raw | Should -Be $before
			@(Get-ChildItem -LiteralPath $script:histTestDir -Filter '*.tmp').Count | Should -Be 0
		}
		It '履歴ファイルがない場合は例外にせず、警告だけ出してロックを解除する' {
			{ Repair-HistoryFile 3>$null } | Should -Not -Throw
			Test-Path -LiteralPath $script:histFilePath | Should -BeFalse
			Should -Invoke Unlock-File -Times 1 -Exactly
		}
	}
}

Describe 'Get-VideoSubtitleStatus(OS非依存)' {
	BeforeAll {
		$script:gvsSaved = @{}
		foreach ($n in 'ytdlPath', 'proxyUrl', 'ytdlRandomIp', 'jpIP') { $script:gvsSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' } }
		# * 実際のyt-dlpを使わず、関数のMockで出力と終了コードを再現する(Windowsでも動かすため、シェルスクリプトを使わない)
		function script:Invoke-FakeYtdl { }
	}
	AfterAll {
		foreach ($n in $script:gvsSaved.Keys) {
			if ('__unset__' -eq $script:gvsSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:gvsSaved[$n] }
		}
	}
	BeforeEach {
		$script:ytdlPath = 'Invoke-FakeYtdl'
		$script:proxyUrl = ''
		$script:ytdlRandomIp = $false
		$script:jpIP = '203.0.113.7'
		$script:fakeOut = ''
		$script:fakeExit = 0
		Mock Invoke-FakeYtdl { $global:LASTEXITCODE = $script:fakeExit ; $script:fakeOut }
	}
	It 'IsSubtitleが$true/$falseで渡されていれば、yt-dlpを起動せずに1/0を返すこと' {
		Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' -IsSubtitle $true | Should -Be '1'
		Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' -IsSubtitle $false | Should -Be '0'
		Should -Invoke Invoke-FakeYtdl -Times 0 -Exactly
	}
	It '<Name>' -ForEach @(
		@{ Name = '字幕のJSONが返れば1' ; Out = '{"ja": [{"url": "https://example.com/a.vtt", "ext": "vtt"}]}' ; Exit = 0 ; Expected = '1' }
		@{ Name = 'NAが返れば0' ; Out = 'NA' ; Exit = 0 ; Expected = '0' }
		@{ Name = 'nullが返れば0' ; Out = 'null' ; Exit = 0 ; Expected = '0' }
		@{ Name = '空のJSONオブジェクトなら0' ; Out = '{}' ; Exit = 0 ; Expected = '0' }
		@{ Name = 'yt-dlpが失敗した(終了コードが0以外)場合は不明(空文字)' ; Out = '{"ja": [{}]}' ; Exit = 1 ; Expected = '' }
		@{ Name = '想定外の出力は不明(空文字)' ; Out = 'unexpected output' ; Exit = 0 ; Expected = '' }
		@{ Name = 'JSONでもオブジェクトでなければ不明(空文字)' ; Out = '[1, 2]' ; Exit = 0 ; Expected = '' }
		@{ Name = '出力がない場合は不明(空文字)' ; Out = '' ; Exit = 0 ; Expected = '' }
	) {
		$script:fakeOut = $Out ; $script:fakeExit = $Exit
		Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Should -BeExactly $Expected
	}
	It 'yt-dlpには、ダウンロードせず字幕情報だけを出力する引数と、番組のURL(最後)を渡すこと' {
		Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Out-Null
		Should -Invoke Invoke-FakeYtdl -Times 1 -Exactly -ParameterFilter {
			($args -contains '--skip-download') -and ($args -contains '--print') -and ($args -contains '%(subtitles)j') -and ($args[-1] -eq 'https://tver.jp/episodes/epx') -and ($args -notcontains '--geo-verification-proxy') -and ($args -notcontains '--xff')
		}
	}
	It 'Proxyを設定していれば、--geo-verification-proxyで渡し、ランダムIPは使わないこと' {
		$script:proxyUrl = 'http://proxy.example:8080'
		$script:ytdlRandomIp = $true
		Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Out-Null
		Should -Invoke Invoke-FakeYtdl -Times 1 -Exactly -ParameterFilter {
			($args -contains '--geo-verification-proxy') -and ($args -contains 'http://proxy.example:8080') -and ($args -notcontains '--xff')
		}
	}
	It 'ランダムIPだけを設定していれば、--xffで日本のIPアドレスを渡すこと' {
		$script:ytdlRandomIp = $true
		Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Out-Null
		Should -Invoke Invoke-FakeYtdl -Times 1 -Exactly -ParameterFilter {
			($args -contains '--xff') -and ($args -contains '203.0.113.7/32') -and ($args -notcontains '--geo-verification-proxy')
		}
	}
}

Describe 'Test-VideoFileHasSubtitle' {
	BeforeAll {
		$script:tvs = if (Test-Path 'Variable:Script:ffprobePath') { $script:ffprobePath } else { '__unset__' }
	}
	AfterAll {
		if ('__unset__' -eq $script:tvs) { Remove-Variable -Name ffprobePath -Scope Script -ErrorAction SilentlyContinue }
		else { $script:ffprobePath = $script:tvs }
	}
	BeforeEach {
		$script:tvsVideo = Join-Path $TestDrive 'video.mp4'
		Set-Content -LiteralPath $script:tvsVideo -Value 'dummy' -NoNewline
		$script:ffprobePath = Join-Path $TestDrive 'ffprobe'
		Set-Content -LiteralPath $script:ffprobePath -Value 'dummy' -NoNewline
		$script:tvsOut = ''
		$script:tvsExit = 0
		$script:tvsOutPath = $null
		$script:tvsArgs = $null
		Mock Start-Process {
			$script:tvsArgs = $ArgumentList
			$script:tvsOutPath = $RedirectStandardOutput
			if ($null -ne $script:tvsOut) { [IO.File]::WriteAllText($RedirectStandardOutput, $script:tvsOut) }
			[PSCustomObject]@{ ExitCode = $script:tvsExit }
		}
	}
	It '動画ファイルがなければ、$nullを返し、ffprobeを起動しないこと' {
		Test-VideoFileHasSubtitle -VideoPath (Join-Path $TestDrive 'nothing.mp4') | Should -BeNullOrEmpty
		Should -Invoke Start-Process -Times 0 -Exactly
	}
	It 'ffprobeがなければ、$nullを返し、ffprobeを起動しないこと' {
		Remove-Item -LiteralPath $script:ffprobePath -Force
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Should -BeNullOrEmpty
		Should -Invoke Start-Process -Times 0 -Exactly
	}
	It '字幕ストリームが1つ以上あれば、$trueを返すこと' {
		$script:tvsOut = "2`n"
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Should -BeTrue
	}
	It '字幕ストリームが複数あっても、$trueを返すこと' {
		$script:tvsOut = "2`n3`n"
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Should -BeTrue
	}
	It '出力が空、または空白行だけなら、$falseを返すこと' {
		$script:tvsOut = ''
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Should -BeFalse
		$script:tvsOut = "  `n`n"
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Should -BeFalse
	}
	It 'ffprobeの終了コードが0以外なら、字幕なしとは判断せず$nullを返すこと' {
		$script:tvsOut = "2`n"
		$script:tvsExit = 1
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Should -BeNullOrEmpty
	}
	It '出力ファイルが作られなければ、$nullを返すこと' {
		$script:tvsOut = $null
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Should -BeNullOrEmpty
	}
	It 'ffprobeの起動に失敗しても、例外にならず$nullを返すこと' {
		Mock Start-Process { throw 'cannot start' }
		{ Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo } | Should -Not -Throw
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Should -BeNullOrEmpty
	}
	It '字幕ストリームだけを調べる引数で、動画のパスを二重引用符で囲んで渡すこと' {
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Out-Null
		$script:tvsArgs | Should -Match '-select_streams s'
		$script:tvsArgs | Should -Match ([regex]::Escape(('"{0}"' -f $script:tvsVideo)))
	}
	It 'Test-VideoFileHasStreamで音声(a)を指定すると、音声ストリームだけを調べ、あれば$true、なければ$falseを返すこと' {
		$script:tvsOut = "1`n"
		Test-VideoFileHasStream -VideoPath $script:tvsVideo -StreamType 'a' | Should -BeTrue
		$script:tvsArgs | Should -Match '-select_streams a '
		$script:tvsOut = ''
		Test-VideoFileHasStream -VideoPath $script:tvsVideo -StreamType 'a' | Should -BeFalse
	}
	It '一時出力ファイルは、結果にかかわらず削除されること' {
		$script:tvsOut = "2`n"
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Out-Null
		Test-Path -LiteralPath $script:tvsOutPath | Should -BeFalse
		$script:tvsExit = 1
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Out-Null
		Test-Path -LiteralPath $script:tvsOutPath | Should -BeFalse
	}
}

Describe 'Get-LatestHistory' {
	BeforeAll {
		$script:glhNames = 'histFilePath', 'histLockFilePath'
		$script:glh = @{}
		foreach ($n in $script:glhNames) { $script:glh[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' } }
		$script:glhHeader = '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated"'
		function script:New-HistRow { Param ([String]$Page, [String]$Date, [String]$Validated = '0') ; '"{0}","","tag/drama","番組","","話","局","2026年01月01日放送","{1}","d","a.mp4","a/a.mp4","{2}"' -f $Page, $Date, $Validated }
	}
	AfterAll {
		foreach ($n in $script:glhNames) {
			if ($script:glh[$n] -is [String] -and $script:glh[$n] -eq '__unset__') { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:glh[$n] }
		}
	}
	BeforeEach {
		$script:histFilePath = Join-Path $TestDrive ('history{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:histLockFilePath = Join-Path $TestDrive 'history.lock'
		Mock Wait-FileLock {}
		Mock Unlock-File {}
	}
	It '番組ごとに、downloadDateが最新のレコードだけを返すこと' {
		@($script:glhHeader, (New-HistRow 'https://tver.jp/episodes/a' '2026-01-01 00:00:00'), (New-HistRow 'https://tver.jp/episodes/a' '2026-03-01 00:00:00'), (New-HistRow 'https://tver.jp/episodes/b' '2026-02-01 00:00:00'), (New-HistRow 'https://tver.jp/episodes/a' '2026-02-01 00:00:00')) | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
		$r = @(Get-LatestHistory)
		$r.Count | Should -Be 2
		($r | Where-Object { $_.videoPage -eq 'https://tver.jp/episodes/a' }).downloadDate | Should -Be '2026-03-01 00:00:00'
		($r | Where-Object { $_.videoPage -eq 'https://tver.jp/episodes/b' }).downloadDate | Should -Be '2026-02-01 00:00:00'
	}
	It 'downloadDateが同じなら、後から追記したほうを返すこと' {
		@($script:glhHeader, (New-HistRow 'https://tver.jp/episodes/a' '2026-01-01 00:00:00' '0'), (New-HistRow 'https://tver.jp/episodes/a' '2026-01-01 00:00:00' '1')) | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
		$r = @(Get-LatestHistory)
		$r.Count | Should -Be 1
		$r[0].videoValidated | Should -Be '1'
	}
	It 'downloadDateが同じなら、videoValidatedが小さくても、後から追記したほうを返すこと' {
		# * 先に追記した「3:チェック失敗」が、後から追記した「1:チェック済」を覆わないこと
		@($script:glhHeader, (New-HistRow 'https://tver.jp/episodes/a' '2026-01-01 00:00:00' '3'), (New-HistRow 'https://tver.jp/episodes/a' '2026-01-01 00:00:00' '1'), (New-HistRow 'https://tver.jp/episodes/b' '2026-01-01 00:00:00' '2'), (New-HistRow 'https://tver.jp/episodes/b' '2026-01-01 00:00:00' '0')) | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
		$r = @(Get-LatestHistory)
		$r.Count | Should -Be 2
		($r | Where-Object { $_.videoPage -eq 'https://tver.jp/episodes/a' }).videoValidated | Should -Be '1'
		($r | Where-Object { $_.videoPage -eq 'https://tver.jp/episodes/b' }).videoValidated | Should -Be '0'
	}
	It 'downloadDateが新しいレコードが前の行にあっても、downloadDateが新しいほうを返すこと' {
		@($script:glhHeader, (New-HistRow 'https://tver.jp/episodes/a' '2026-02-01 00:00:00' '3'), (New-HistRow 'https://tver.jp/episodes/a' '2026-01-01 00:00:00' '1')) | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
		$r = @(Get-LatestHistory)
		$r[0].videoValidated | Should -Be '3'
	}
	It 'ヘッダーだけの履歴ファイルなら、空を返し、例外にならないこと' {
		$script:glhHeader | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
		{ Get-LatestHistory } | Should -Not -Throw
		@(Get-LatestHistory).Count | Should -Be 0
	}
	It 'ファイルのロックを取得して、処理後に解放すること' {
		@($script:glhHeader, (New-HistRow 'https://tver.jp/episodes/a' '2026-01-01 00:00:00')) | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
		Get-LatestHistory | Out-Null
		Should -Invoke Wait-FileLock -Times 1 -Exactly -ParameterFilter { $path -eq $script:histLockFilePath }
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
	It '履歴ファイルがなければ、空で続行せず、読み込み失敗として例外にし、ロックも解放すること' {
		# * 履歴を読めないまま空で続行すると、全番組が未ダウンロード扱いになってしまう
		{ Get-LatestHistory } | Should -Throw -ExpectedMessage ($script:msg.LoadFailed -f $script:msg.HistFile)
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
	It 'ロックの取得に失敗したときも、読み込み失敗として例外にし、ロックの解放を試みること' {
		@($script:glhHeader, (New-HistRow 'https://tver.jp/episodes/a' '2026-01-01 00:00:00')) | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
		Mock Wait-FileLock { throw 'lock timeout' }
		{ Get-LatestHistory } | Should -Throw -ExpectedMessage ($script:msg.LoadFailed -f $script:msg.HistFile)
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
}

Describe 'Add-ListRecordToHistory' {
	BeforeAll {
		$script:lhSaved = @{}
		foreach ($n in 'histFilePath', 'histLockFilePath') { $script:lhSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' } }
		function script:New-LhListRecord {
			Param ([String]$Id)
			[PSCustomObject]@{ episodeID = $Id ; seriesName = 'シリーズ' ; seriesPageURL = 'https://tver.jp/series/sr1' ; seasonName = '本編' ; episodeName = '第1話 "春", 前編' ; media = 'テスト局' ; broadcastDate = '1月1日(木)放送分' ; keyword = 'tag/anime' }
		}
		function script:Add-LhHistoryRow {
			Param ([String]$Id, [String]$Validated, [String]$Date = '2026-01-01 00:00:00')
			Add-Content -LiteralPath $script:histFilePath -Value ('"https://tver.jp/episodes/{0}","","k","s","","t","m","b","{1}","d","n.mp4","d/n.mp4","{2}","1"' -f $Id, $Date, $Validated) -Encoding UTF8
		}
	}
	AfterAll {
		foreach ($n in $script:lhSaved.Keys) {
			if ('__unset__' -eq $script:lhSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:lhSaved[$n] }
		}
	}
	BeforeEach {
		$script:histFilePath = Join-Path $TestDrive ('hist{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:histLockFilePath = '{0}.lock' -f $script:histFilePath
		Set-Content -LiteralPath $script:histFilePath -Value '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated","subtitle"' -Encoding UTF8
		Mock Start-Sleep {}
		Mock Wait-FileLock {}
		Mock Unlock-File {}
	}
	It 'リストの番組を、対象外の印(#)を除いて、ダウンロード対象外と同じ形の履歴として追記すること' {
		Add-ListRecordToHistory -ListRecord @((New-LhListRecord 'ep1'), (New-LhListRecord '#ep2'))
		$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
		$rows.videoPage | Should -Be @('https://tver.jp/episodes/ep1', 'https://tver.jp/episodes/ep2')
		$rows[1].videoSeriesPage | Should -Be 'https://tver.jp/series/sr1'
		$rows[1].genre | Should -Be 'tag/anime'
		$rows[1].series | Should -Be 'シリーズ'
		$rows[1].season | Should -Be '本編'
		$rows[1].title | Should -Be '第1話 "春", 前編'
		$rows[1].media | Should -Be 'テスト局'
		$rows[1].broadcastDate | Should -Be '1月1日(木)放送分'
		$rows[1].videoName | Should -Be '-- IGNORED --'
		$rows[1].videoPath | Should -Be '-- IGNORED --'
		# 字幕の再確認の対象(0)にしない
		$rows[1].subtitle | Should -Be ''
	}
	It '履歴の整理で消えず、整合性検証の対象にならないこと' {
		Add-ListRecordToHistory -ListRecord @(New-LhListRecord 'ep1')
		Optimize-HistoryFile
		Limit-HistoryFile -retentionPeriod 30
		Repair-HistoryFile
		$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
		$rows.Count | Should -Be 1
		@(Select-UnvalidatedHistory -Hist $rows).Count | Should -Be 0
	}
	It 'リストに無い列(古い版で作ったリスト)は、空にして追記すること' {
		Add-ListRecordToHistory -ListRecord @([PSCustomObject]@{ episodeID = 'ep1' ; episodeName = '第1話' })
		$row = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)[0]
		$row.title | Should -Be '第1話'
		$row.series | Should -Be ''
	}
	It 'すでに履歴にある番組は、ダウンロードの記録を隠さないよう、追記しないこと' {
		Add-LhHistoryRow -Id 'ep1' -Validated '1'
		Add-ListRecordToHistory -ListRecord @((New-LhListRecord 'ep1'), (New-LhListRecord 'ep2'), (New-LhListRecord '#ep2'))
		$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
		$rows.videoPage | Should -Be @('https://tver.jp/episodes/ep1', 'https://tver.jp/episodes/ep2')
		$rows[0].videoPath | Should -Be 'd/n.mp4'
	}
	It '最新の履歴が「3:チェック失敗」の番組は、また取り直されないよう、追記すること' {
		Add-LhHistoryRow -Id 'ep1' -Validated '1' -Date '2026-01-01 00:00:00'
		Add-LhHistoryRow -Id 'ep1' -Validated '3' -Date '2026-01-01 00:00:00'
		Add-ListRecordToHistory -ListRecord @(New-LhListRecord 'ep1')
		Repair-HistoryFile
		$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
		$rows.Count | Should -Be 1
		$rows[0].videoPath | Should -Be '-- IGNORED --'
	}
	It '履歴のファイルがまだ無くても、見出しを付けて作ること' {
		Remove-Item -LiteralPath $script:histFilePath
		Add-ListRecordToHistory -ListRecord @(New-LhListRecord 'ep1')
		@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)[0].videoPage | Should -Be 'https://tver.jp/episodes/ep1'
	}
	It '移した番組は、次のダウンロードの確認で、履歴にある番組として飛ばされること' {
		Add-ListRecordToHistory -ListRecord @(New-LhListRecord '#ep1')
		$episodeIDs, $processedCount = Invoke-HistoryMatchCheck @('ep1', 'ep9')
		@($episodeIDs) | Should -Be @('ep9')
		$processedCount | Should -Be 1
	}
	It 'エピソードIDが空の行は、例外にして、1件も追記しないこと' {
		{ Add-ListRecordToHistory -ListRecord @((New-LhListRecord 'ep1'), (New-LhListRecord '#')) } | Should -Throw -ExpectedMessage $script:msg.WebTableMoveInvalid
		@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 0
	}
}

#----------------------------------------------------------------------
# 履歴キャッシュの索引
#----------------------------------------------------------------------
Describe '履歴キャッシュの索引' {
	AfterEach { Remove-Variable -Name histCache, histIndex, histIdSet, histCacheStamp -Scope Script -ErrorAction SilentlyContinue }
	It 'Get-LatestHistoryRecord: キャッシュの索引からレコードを取得し、なければnullを返す' {
		$script:histCache = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a/a.mp4' ; subtitle = '0' })
		(Get-LatestHistoryRecord -VideoPage 'https://tver.jp/episodes/ep_a').subtitle | Should -Be '0'
		Get-LatestHistoryRecord -VideoPage 'https://tver.jp/episodes/ep_none' | Should -BeNullOrEmpty
	}
	It 'Add-LatestHistoryCache: 追加した番組が索引から引け、置き換え後は1件のまま' {
		$script:histCache = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a/a.mp4' ; subtitle = '0' })
		Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a/a2.mp4' ; subtitle = '1' })
		Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_b' ; videoPath = 'b/b.mp4' ; subtitle = '1' })
		@($script:histCache).Count | Should -Be 2
		(Get-LatestHistoryRecord -VideoPage 'https://tver.jp/episodes/ep_a').subtitle | Should -Be '1'
		(Get-HistoryCacheIndex).Paths.Contains('b/b.mp4') | Should -BeTrue
	}
	It 'Add-LatestHistoryCache: 保存パスが変わったレコードに置き換えたら、古いパスを索引から外し、新しいパスを入れる' {
		$script:histCache = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a/old.mp4' ; subtitle = '1' })
		(Get-HistoryCacheIndex).Paths.Contains('a/old.mp4') | Should -BeTrue
		Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a/new.mp4' ; subtitle = '1' })
		(Get-HistoryCacheIndex).Paths.Contains('a/old.mp4') | Should -BeFalse
		(Get-HistoryCacheIndex).Paths.Contains('a/new.mp4') | Should -BeTrue
	}
	It 'Add-LatestHistoryCache: 別の番組が同じ保存パスを持っていれば、置き換えても古いパスを索引に残す' {
		$script:histCache = @(
			[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'x/same.mp4' ; subtitle = '1' }
			[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_b' ; videoPath = 'x/same.mp4' ; subtitle = '1' }
		)
		Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'x/other.mp4' ; subtitle = '1' })
		(Get-HistoryCacheIndex).Paths.Contains('x/same.mp4') | Should -BeTrue
		# 残っていた番組も置き換えれば、外れること
		Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_b' ; videoPath = 'x/other2.mp4' ; subtitle = '1' })
		(Get-HistoryCacheIndex).Paths.Contains('x/same.mp4') | Should -BeFalse
	}
	It 'Add-LatestHistoryCache: 同じ保存パスのまま置き換えても、パスを索引に残す' {
		$script:histCache = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a/a.mp4' ; subtitle = '0' })
		Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a/a.mp4' ; subtitle = '1' })
		(Get-HistoryCacheIndex).Paths.Contains('a/a.mp4') | Should -BeTrue
	}
	It 'Add-LatestHistoryCache: キャッシュ未設定なら何もしない' {
		Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_x' })
		Test-LatestHistoryCacheActive | Should -BeFalse
	}
}

#----------------------------------------------------------------------
# 番組の状態を更新するレコードの追記
#----------------------------------------------------------------------
Describe 'Add-HistoryRecord' {
	BeforeEach {
		$script:ahSaved = @{}
		foreach ($name in 'histFilePath', 'histLockFilePath') { $script:ahSaved[$name] = Get-Variable -Name $name -Scope Script -ValueOnly -ErrorAction Ignore }
		$script:histFilePath = Join-Path $TestDrive 'ah_history.csv'
		$script:histLockFilePath = Join-Path $TestDrive 'ah_history.lock'
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Start-Sleep {}
		Mock Write-Warning {}
		Mock Get-TimeStamp { '2026-01-02 03:04:05' }
		$script:ahRecord = [PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; downloadDate = '2025-01-01 00:00:00' ; videoValidated = '1' }
		Set-Content -LiteralPath $script:histFilePath -Value '"videoPage","downloadDate","videoValidated"' -Encoding UTF8
	}
	AfterEach { foreach ($name in $script:ahSaved.Keys) { Set-Variable -Name $name -Scope Script -Value $script:ahSaved[$name] } }

	It '現在の日時でレコードを追記し、$trueだけを返して、ロックを解除すること' {
		$result = @(Add-HistoryRecord -Record $script:ahRecord)
		$result | Should -Be @($true)
		$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
		$rows.Count | Should -Be 1
		$rows[0].downloadDate | Should -Be '2026-01-02 03:04:05'
		$rows[0].videoValidated | Should -Be '1'
		Should -Invoke Wait-FileLock -Times 1 -Exactly
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
	It '追記できなければ、警告を出して$falseを返し、ロックを解除すること' {
		Mock Add-CsvRecordWithRetry { throw 'locked' }
		Add-HistoryRecord -Record $script:ahRecord | Should -BeFalse
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.HistUpdateFailed }
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
}
