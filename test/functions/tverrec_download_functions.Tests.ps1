Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	. (Join-Path $PSScriptRoot 'tverrec_functions.TestSetup.ps1')
}

AfterAll {
	if ($script:cleanupUserSetting) { Remove-Item -LiteralPath $script:userSettingPath -ErrorAction SilentlyContinue }
}

Describe 'Format-VideoFileInfo' {
	It 'ベースディレクトリのみを返すこと' {
		$videoInfo = [PSCustomObject]@{
			mediaName     = 'Media'
			seriesName    = 'Series'
			seasonName    = 'Season1'
			episodeName   = 'Episode'
			broadcastDate = '2025-04-18'
			episodeNum    = 1
		}
		Format-VideoFileInfo -videoInfo $videoInfo
		# fileDirは区切り文字を「/」に正規化して返す(Windowsでは\を/に置換)
		$videoInfo.fileDir | Should -BeExactly $script:downloadBaseDir.Replace('\', '/')
	}
}

Describe 'Invoke-VideoDownloadの字幕の分岐(#312)' {
	BeforeAll {
		$script:vdSaved = @{}
		foreach ($n in 'redownloadWhenSubtitleAdded', 'downloadWhenEpisodeIdChanged', 'embedSubtitle', 'videoContainerFormat', 'histFilePath', 'histLockFilePath', 'histHasSubtitleColumn', 'downloadBaseDir', 'sortVideoBySeries', 'sortVideoByMedia') {
			$script:vdSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		$script:vdDir = Join-Path ([IO.Path]::GetTempPath()) ('TVerRecVd{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:vdDir | Out-Null
		# Get-VideoInfoとShow-VideoInfoはtver_functions.ps1にあり、このテストでは読み込まないため、Mockできるようにスタブを用意する
		if (-not (Get-Command Get-VideoInfo -ErrorAction Ignore)) { function script:Get-VideoInfo { Param ($episodeID) } }
		if (-not (Get-Command Show-VideoInfo -ErrorAction Ignore)) { function script:Show-VideoInfo { Param ($videoInfo) } }
		function script:New-TestVideoInfo {
			Param ([String]$Id)
			[PSCustomObject]@{ episodeID = $Id ; episodePageURL = "https://tver.jp/episodes/$Id" ; seriesPageURL = 'https://tver.jp/series/sr1' ; seriesName = 'テスト番組' ; seasonName = '' ; episodeName = '第1話' ; episodeNum = '1' ; mediaName = 'テスト局' ; broadcastDate = '2026年01月01日放送' ; isSubtitle = $null }
		}
		$script:histHeader = '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated","subtitle"'
	}
	AfterAll {
		foreach ($n in $script:vdSaved.Keys) {
			if ('__unset__' -eq $script:vdSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:vdSaved[$n] }
		}
		Remove-Item -LiteralPath $script:vdDir -Recurse -Force -ErrorAction SilentlyContinue
	}
	BeforeEach {
		$script:redownloadWhenSubtitleAdded = $true
		$script:downloadWhenEpisodeIdChanged = $true
		$script:embedSubtitle = $true
		$script:videoContainerFormat = 'mp4'
		$script:histHasSubtitleColumn = $false
		$script:sortVideoBySeries = $true
		$script:sortVideoByMedia = $false
		$script:downloadBaseDir = Join-Path $script:vdDir 'dl'
		$script:histFilePath = Join-Path $script:vdDir ('history{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:histLockFilePath = Join-Path $script:vdDir 'history.lock'
		$script:videoInfoToReturn = New-TestVideoInfo 'ep00000001'
		$script:ytdlCalls = 0
		$script:subtitleStatusToReturn = '1'
		$script:subtitleProbeCalls = 0
		$tmp = New-TestVideoInfo 'ep00000001'
		Format-VideoFileInfo $tmp
		$script:expectedRelPath = $tmp.fileRelPath
		Set-Content -LiteralPath $script:histFilePath -Value $script:histHeader -Encoding UTF8
		Mock Invoke-StatisticsCheck {}
		Mock Show-VideoInfo {}
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Start-Sleep {}
		Mock Read-IgnoreList { @() }
		Mock Get-VideoInfo { $script:videoInfoToReturn }
		Mock Invoke-Ytdl { $script:ytdlCalls++ }
		Mock Get-VideoSubtitleStatus { $script:subtitleProbeCalls++ ; $script:subtitleStatusToReturn }
	}
	It '新規のダウンロード: ダウンロード前に字幕の有無を確認し、履歴に記録する' {
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 1
		$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
		$rows.Count | Should -Be 1
		$rows[0].subtitle | Should -Be '1'
		$rows[0].videoValidated | Should -Be '0'
	}
	It '番組を集めたあとに、別のPCが先に始めていれば、-SkipIfRegistered のときだけ、ダウンロードしない' {
		$row = '"https://tver.jp/episodes/ep00000001","","k","テスト番組","","第1話","テスト局","b","2026-01-01 00:00:00","d","n.mp4","x.mp4","0","1"'
		Add-Content -LiteralPath $script:histFilePath -Value $row -Encoding UTF8
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false -SkipIfRegistered 6>$null 3>$null
		$script:ytdlCalls | Should -Be 0
		@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 1
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 1
	}
	It '新規のダウンロード: 設定が無効なら字幕の確認をしない' {
		$script:redownloadWhenSubtitleAdded = $false
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 1
		$script:subtitleProbeCalls | Should -Be 0
	}
	It '字幕なしで保存済みの番組: まだ字幕がなければダウンロードせず、履歴も変えない' {
		Add-Content -LiteralPath $script:histFilePath -Value ('"https://tver.jp/episodes/ep00000001","","k","テスト番組","","第1話","テスト局","b","2026-01-01 00:00:00","d","n.mp4","{0}","1","0"' -f $script:expectedRelPath) -Encoding UTF8
		$script:subtitleStatusToReturn = '0'
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 0
		@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 1
	}
	It '字幕なしで保存済みの番組: 確認に失敗(不明)した場合もダウンロードしない' {
		Add-Content -LiteralPath $script:histFilePath -Value ('"https://tver.jp/episodes/ep00000001","","k","テスト番組","","第1話","テスト局","b","2026-01-01 00:00:00","d","n.mp4","{0}","1","0"' -f $script:expectedRelPath) -Encoding UTF8
		$script:subtitleStatusToReturn = ''
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 0
	}
	It '字幕なしで保存済みの番組: 字幕が追加されていれば再ダウンロードし、再ダウンロード済み(2)として記録する' {
		# * 字幕あり(1)と記録すると、ファイルに字幕が入らなかったときに、検証で字幕なし(0)に訂正され、毎回再ダウンロードし続けてしまう
		Add-Content -LiteralPath $script:histFilePath -Value ('"https://tver.jp/episodes/ep00000001","","k","テスト番組","","第1話","テスト局","b","2026-01-01 00:00:00","d","n.mp4","{0}","1","0"' -f $script:expectedRelPath) -Encoding UTF8
		$script:subtitleStatusToReturn = '1'
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 1
		$script:subtitleProbeCalls | Should -Be 1	# 再確認の1回だけで、ダウンロード前の確認を重ねない
		$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
		$rows.Count | Should -Be 2
		$rows[1].subtitle | Should -Be '2'
		$rows[1].videoValidated | Should -Be '0'
	}
	It '字幕付きで保存済みの同名番組が別のエピソードIDで再配信: ダウンロードする(上書き防止は番組移動時に行う)' {
		Add-Content -LiteralPath $script:histFilePath -Value ('"https://tver.jp/episodes/ep_old","","k","テスト番組","","第1話","テスト局","b","2026-01-01 00:00:00","d","n.mp4","{0}","1","1"' -f $script:expectedRelPath) -Encoding UTF8
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 1
	}
	It '字幕なしで保存済みの同名番組が別のエピソードIDで再配信: 従来どおりダウンロードする' {
		Add-Content -LiteralPath $script:histFilePath -Value ('"https://tver.jp/episodes/ep_old","","k","テスト番組","","第1話","テスト局","b","2026-01-01 00:00:00","d","n.mp4","{0}","1","0"' -f $script:expectedRelPath) -Encoding UTF8
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 1
	}
	It '新規のダウンロード: yt-dlp起動後の待機は1秒(5秒待たない)' {
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 1
		Should -Invoke Start-Sleep -Times 0 -Exactly -ParameterFilter { $Seconds -eq 5 }
		Should -Invoke Start-Sleep -Times 1 -ParameterFilter { $Seconds -eq 1 }
	}
	It '履歴・無視リストのキャッシュがあるとき: ファイルを読み直さず、ダウンロードした番組の履歴をキャッシュに反映する' {
		$script:histCache = @()
		$script:ignoreCache = @()
		Mock Get-LatestHistory { throw 'キャッシュがあるのに履歴ファイルを読んだ' }
		Mock Read-IgnoreList { throw 'キャッシュがあるのに無視リストを読んだ' }
		try {
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
			$script:ytdlCalls | Should -Be 1
			Should -Invoke Get-LatestHistory -Times 0 -Exactly
			Should -Invoke Read-IgnoreList -Times 0 -Exactly
			@($script:histCache).Count | Should -Be 1
			@($script:histCache)[0].videoPage | Should -Be 'https://tver.jp/episodes/ep00000001'
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 1	# 履歴ファイルにも書かれている
		} finally { Remove-Variable -Name histCache, histCacheStamp, histIdSet, ignoreCache -Scope Script -ErrorAction SilentlyContinue }
	}
}

Describe 'Invoke-VideoDownloadの履歴・ダウンロード対象外・失敗の分岐' {
	BeforeAll {
		$script:vbSaved = @{}
		foreach ($n in 'redownloadWhenSubtitleAdded', 'downloadWhenEpisodeIdChanged', 'embedSubtitle', 'videoContainerFormat', 'histFilePath', 'histLockFilePath', 'histHasSubtitleColumn', 'downloadBaseDir', 'sortVideoBySeries', 'sortVideoByMedia', 'ytdlRandomIp', 'proxyUrl', 'ignoreCache', 'histCache') {
			$script:vbSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		$script:vbDir = Join-Path ([IO.Path]::GetTempPath()) ('TVerRecVb{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:vbDir | Out-Null
		# Get-VideoInfoとShow-VideoInfoはtver_functions.ps1にあり、このテストでは読み込まないため、Mockできるようにスタブを用意する
		if (-not (Get-Command Get-VideoInfo -ErrorAction Ignore)) { function script:Get-VideoInfo { Param ($episodeID) } }
		if (-not (Get-Command Show-VideoInfo -ErrorAction Ignore)) { function script:Show-VideoInfo { Param ($videoInfo) } }
		function script:New-VbVideoInfo {
			Param ([String]$Id)
			[PSCustomObject]@{ episodeID = $Id ; episodePageURL = "https://tver.jp/episodes/$Id" ; seriesPageURL = 'https://tver.jp/series/sr1' ; seriesName = 'テスト番組' ; seasonName = '' ; episodeName = '第1話' ; episodeNum = '1' ; mediaName = 'テスト局' ; broadcastDate = '2026年01月01日放送' ; isSubtitle = $null }
		}
		function script:Add-VbHistoryRow {
			Param ([String]$Id, [String]$RelPath, [String]$Subtitle = '1')
			Add-Content -LiteralPath $script:histFilePath -Value ('"https://tver.jp/episodes/{0}","","k","テスト番組","","第1話","テスト局","b","2026-01-01 00:00:00","d","n.mp4","{1}","1","{2}"' -f $Id, $RelPath, $Subtitle) -Encoding UTF8
		}
		$script:vbHistHeader = '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated","subtitle"'
	}
	AfterAll {
		foreach ($n in $script:vbSaved.Keys) {
			if ('__unset__' -eq $script:vbSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:vbSaved[$n] }
		}
		Remove-Item -LiteralPath $script:vbDir -Recurse -Force -ErrorAction SilentlyContinue
	}
	BeforeEach {
		$script:redownloadWhenSubtitleAdded = $false	# * 既定では字幕の記録・再確認を行わない(字幕の分岐は別のDescribeで確認)
		$script:downloadWhenEpisodeIdChanged = $true
		$script:embedSubtitle = $true
		$script:videoContainerFormat = 'mp4'
		$script:histHasSubtitleColumn = $false
		$script:sortVideoBySeries = $true
		$script:sortVideoByMedia = $false
		$script:ytdlRandomIp = $false
		$script:proxyUrl = ''
		Remove-Variable -Name ignoreCache, histCache, histCacheStamp -Scope Script -ErrorAction SilentlyContinue
		$script:downloadBaseDir = Join-Path $script:vbDir ('dl{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:downloadBaseDir -Force | Out-Null
		$script:histFilePath = Join-Path $script:vbDir ('history{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:histLockFilePath = Join-Path $script:vbDir 'history.lock'
		Set-Content -LiteralPath $script:histFilePath -Value $script:vbHistHeader -Encoding UTF8
		$script:videoInfoToReturn = New-VbVideoInfo 'ep00000001'
		$script:ytdlCalls = 0
		$script:ignoreToReturn = @()
		$tmp = New-VbVideoInfo 'ep00000001'
		Format-VideoFileInfo $tmp
		$script:vbRelPath = $tmp.fileRelPath
		$script:vbFilePath = $tmp.filePath
		Mock Invoke-StatisticsCheck {}
		Mock Show-VideoInfo {}
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Start-Sleep {}
		Mock Write-Warning {}
		Mock Update-IgnoreList {}
		Mock Read-IgnoreList { $script:ignoreToReturn }
		Mock Get-VideoInfo { $script:videoInfoToReturn }
		Mock Invoke-Ytdl { $script:ytdlCalls++ }
		Mock Get-VideoSubtitleStatus { '1' }
	}
	Context '統計用の記録' {
		BeforeEach {
			$script:statsFilePath = Join-Path $script:vbDir ('stats{0}.csv' -f [Guid]::NewGuid().ToString('N'))
			$script:statsLockFilePath = Join-Path $script:vbDir 'stats.lock'
		}
		AfterEach { $script:statsFilePath = '' ; $script:statsLockFilePath = '' }
		It 'ダウンロードを始めた番組を、これまでの履歴に続けて1回だけ記録すること' {
			Add-VbHistoryRow -Id 'ep_old' -RelPath 'd/other.mp4'
			Invoke-VideoDownload -Keyword 'tag/anime' -episodeID 'ep00000001' -Force $false 6>$null
			$script:ytdlCalls | Should -Be 1
			$rows = @(Import-Csv -LiteralPath $script:statsFilePath -Encoding UTF8)
			$rows.event | Should -Be @('download', 'ok', 'download')
			$rows[2].videoPage | Should -Be 'https://tver.jp/episodes/ep00000001'
			$rows[2].keyword | Should -Be 'tag/anime'
			$rows[2].series | Should -Be 'テスト番組'
			$rows[2].media | Should -Be 'テスト局'
		}
		It 'ダウンロード対象外の番組は記録しないこと' {
			$script:ignoreToReturn = @('*テスト番組*')
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			@(Import-Csv -LiteralPath $script:statsFilePath -Encoding UTF8).Count | Should -Be 0
		}
	}
	Context '再配信された同じ話を飛ばす設定(skipRebroadcastEpisode)' {
		BeforeEach {
			$script:skipRebroadcastEpisode = $true
			$script:savedEpisodes = $null
			$script:savedEpisodeFilePath = Join-Path $script:vbDir ('saved{0}.csv' -f [Guid]::NewGuid().ToString('N'))
			$script:savedEpisodeLockFilePath = Join-Path $script:vbDir 'saved.lock'
			$script:vbRerun = New-VbVideoInfo 'ep00000002'
			$script:vbRerun.broadcastDate = '2026年12月01日放送'
		}
		AfterEach { $script:skipRebroadcastEpisode = $false ; $script:savedEpisodes = $null ; $script:savedEpisodeFilePath = '' }
		It '一括ダウンロードでは、保存済みの話の再配信をダウンロードせず、対象外として履歴に記録すること' {
			Invoke-VideoDownload -Keyword 'k' -EpisodeID 'ep00000001' -Force $false -SkipRebroadcast 6>$null | Out-Null
			$script:videoInfoToReturn = $script:vbRerun
			Invoke-VideoDownload -Keyword 'k' -EpisodeID 'ep00000002' -Force $false -SkipRebroadcast 6>$null | Out-Null
			$script:ytdlCalls | Should -Be 1
			(Import-Csv -LiteralPath $script:histFilePath)[-1].videoName | Should -Be '-- IGNORED --'
			@(Import-Csv -LiteralPath $script:savedEpisodeFilePath).episodeID | Should -Be @('ep00000001')
		}
		It '個別ダウンロードでは、再配信でもダウンロードすること' {
			Invoke-VideoDownload -Keyword 'k' -EpisodeID 'ep00000001' -Force $true 6>$null | Out-Null
			$script:videoInfoToReturn = $script:vbRerun
			Invoke-VideoDownload -Keyword 'k' -EpisodeID 'ep00000002' -Force $true 6>$null | Out-Null
			$script:ytdlCalls | Should -Be 2
		}
	}
	Context 'エピソードIDが変わったときもダウンロードする設定(downloadWhenEpisodeIdChanged)' {
		It '同名の番組が履歴にあっても、ダウンロード対象外リストに合致すれば、ダウンロードせず対象外として履歴に記録すること' {
			Add-VbHistoryRow -Id 'ep_old' -RelPath $script:vbRelPath
			$script:ignoreToReturn = @('*テスト番組*')
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			$script:ytdlCalls | Should -Be 0
			Should -Invoke Update-IgnoreList -Times 1 -Exactly -ParameterFilter { $ignoreTitle -eq '*テスト番組*' }
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.IgnoreEpisodeAdded }
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 2
			$rows[1].videoName | Should -Be '-- IGNORED --'
			$rows[1].videoPath | Should -Be '-- IGNORED --'
			$rows[1].videoValidated | Should -Be '0'
		}
		It '履歴にも実ファイルにもなくても、ダウンロード対象外リストに合致すれば、ダウンロードせず対象外として履歴に記録すること' {
			$script:ignoreToReturn = @('*テスト番組*')
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			$script:ytdlCalls | Should -Be 0
			Should -Invoke Update-IgnoreList -Times 1 -Exactly
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].videoName | Should -Be '-- IGNORED --'
		}
		It '同名の番組が、別のエピソードIDで履歴にあれば、エピソードID変更として知らせてダウンロードすること' {
			Add-VbHistoryRow -Id 'ep_old' -RelPath $script:vbRelPath
			$out = @(Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null)
			$out | Should -Contain $script:msg.DownloadEpisodeIdChanged
			$script:ytdlCalls | Should -Be 1
		}
		It '同じエピソードIDで履歴にあれば、ID変更とは知らせずに、もう一度ダウンロードすること(履歴のキャッシュ: <cache>)' -ForEach @(@{ cache = $false }, @{ cache = $true }) {
			Add-VbHistoryRow -Id 'ep00000001' -RelPath $script:vbRelPath
			if ($cache) { Mock Test-LatestHistoryCacheActive { $true } ; Mock Sync-LatestHistoryCache { $script:histCache = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8) } }
			$out = @(Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null)
			$out | Should -Contain $script:msg.DownloadAgainSameId
			$out | Should -Not -Contain $script:msg.DownloadEpisodeIdChanged
			$script:ytdlCalls | Should -Be 1
		}
		It '履歴になくても、実ファイルがあれば、履歴にないことを知らせてダウンロードすること' {
			New-Item -ItemType File -Path $script:vbFilePath -Force | Out-Null
			$out = @(Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null)
			$out | Should -Contain $script:msg.DownloadAgainNotInHistory
			$script:ytdlCalls | Should -Be 1
		}
		It '一括ダウンロードでは、履歴になくても実ファイルがあれば、ダウンロードせず、未検証のスキップとして履歴に記録すること' {
			New-Item -ItemType File -Path $script:vbFilePath -Force | Out-Null
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false -SkipIfRegistered 6>$null
			$script:ytdlCalls | Should -Be 0
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.DownloadFileExists }
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].videoName | Should -Be '-- SKIPPED --'
			$rows[0].videoValidated | Should -Be '0'
		}
		It '始めたダウンロードだけを覚え、保存できていなければ、終わったときに履歴から外すこと(ダウンロードしない番組は覚えない)' {
			$script:startedDownloads = [Ordered]@{}
			$savedDir = $script:saveBaseDir ; $script:saveBaseDir = ''
			try {
				New-Item -ItemType File -Path $script:vbFilePath -Force | Out-Null
				Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false -SkipIfRegistered 6>$null
				$script:startedDownloads.Count | Should -Be 0
				Remove-Item -LiteralPath $script:vbFilePath
				Set-Content -LiteralPath $script:histFilePath -Value $script:vbHistHeader -Encoding UTF8
				$script:videoInfoToReturn = New-VbVideoInfo 'ep00000001'
				Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false -SkipIfRegistered 6>$null
				@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 1
				Complete-StartedDownload | Should -Be ($script:msg.DownloadResult -f 1, 0, 1)
				@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 0
			} finally { $script:saveBaseDir = $savedDir ; Remove-Variable -Name startedDownloads -Scope Script }
		}
		It '一括ダウンロードでも、別のエピソードIDで履歴にあれば、実ファイルがあってもダウンロードすること' {
			Add-VbHistoryRow -Id 'ep_old' -RelPath $script:vbRelPath
			New-Item -ItemType File -Path $script:vbFilePath -Force | Out-Null
			$out = @(Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false -SkipIfRegistered 6>$null)
			$out | Should -Contain $script:msg.DownloadEpisodeIdChanged
			$script:ytdlCalls | Should -Be 1
		}
	}
	Context 'エピソードIDが変わったらダウンロードしない設定' {
		BeforeEach { $script:downloadWhenEpisodeIdChanged = $false }
		It '同名の番組が履歴にあれば、ダウンロードせず、検証済みのスキップとして履歴に記録すること' {
			Add-VbHistoryRow -Id 'ep_old' -RelPath $script:vbRelPath
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			$script:ytdlCalls | Should -Be 0
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.DownloadHistExists }
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 2
			$rows[1].videoName | Should -Be '-- SKIPPED --'
			$rows[1].videoValidated | Should -Be '1'
		}
		It '同じエピソードIDで履歴にあれば、ID変更とは知らせずに、スキップすること' {
			Add-VbHistoryRow -Id 'ep00000001' -RelPath $script:vbRelPath
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			$script:ytdlCalls | Should -Be 0
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.DownloadAlreadyInHistory }
			Should -Invoke Write-Warning -Times 0 -Exactly -ParameterFilter { $Message -eq $script:msg.DownloadHistExists }
		}
		It '履歴になくても実ファイルがあれば、ダウンロードせず、未検証のスキップとして履歴に記録すること(整合性検証の対象)' {
			New-Item -ItemType File -Path $script:vbFilePath -Force | Out-Null
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			$script:ytdlCalls | Should -Be 0
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.DownloadFileExists }
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].videoName | Should -Be '-- SKIPPED --'
			$rows[0].videoValidated | Should -Be '0'
		}
		It '履歴にも実ファイルにもなくても、ダウンロード対象外リストに合致すれば、ダウンロードせず対象外として履歴に記録すること' {
			$script:ignoreToReturn = @('*テスト番組*')
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			$script:ytdlCalls | Should -Be 0
			Should -Invoke Update-IgnoreList -Times 1 -Exactly
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows[0].videoName | Should -Be '-- IGNORED --'
			$rows[0].videoPath | Should -Be '-- IGNORED --'
		}
		It '履歴にも実ファイルにもなく、ダウンロード対象外にも合致しなければ、ダウンロードすること' {
			$out = @(Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null)
			$out | Should -Contain $script:msg.DownloadEpisodeAdded
			$script:ytdlCalls | Should -Be 1
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows[0].videoValidated | Should -Be '0'
			$rows[0].videoPath | Should -Be $script:vbRelPath
		}
		It '-Forceなら、履歴にあってもダウンロードすること' {
			Add-VbHistoryRow -Id 'ep_old' -RelPath $script:vbRelPath
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $true 6>$null
			$script:ytdlCalls | Should -Be 1
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 2
		}
	}
	Context '失敗時の動作' {
		It '保存ファイルの相対パスが取得できなければ、警告を出し、履歴に記録せずダウンロードもしないこと' {
			Mock Format-VideoFileInfo {}
			$script:videoInfoToReturn | Add-Member -NotePropertyName fileName -NotePropertyValue 'x.mp4'
			$script:videoInfoToReturn | Add-Member -NotePropertyName fileRelPath -NotePropertyValue ''
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.FileNameRetrievalFailed }
			$script:ytdlCalls | Should -Be 0
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 0
		}
		It '履歴の書き込みに失敗したときは、警告を出し、ダウンロードせず、ロックを解放すること' {
			Mock Export-Csv { throw 'disk full' }
			Mock Start-Sleep {}
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.HistUpdateFailed }
			$script:ytdlCalls | Should -Be 0
			# * 履歴の読み込み(Get-LatestHistory)も同じロックを使うため、書き込み用の取得と解放が対になっていることを確認する
			Should -Invoke Wait-FileLock -ParameterFilter { $path -eq $script:histLockFilePath } -Times 2 -Exactly
			Should -Invoke Unlock-File -ParameterFilter { $path -eq $script:histLockFilePath } -Times 2 -Exactly
		}
		It '番組ディレクトリを作成できなければ、警告を出し、ダウンロードしないこと' {
			Remove-Item -LiteralPath $script:downloadBaseDir -Recurse -Force
			Mock New-Item { throw 'denied' }
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.CreateEpisodeDirFailed }
			$script:ytdlCalls | Should -Be 0
		}
		It 'yt-dlpの起動で例外になっても、警告を出して処理を続けること' {
			Mock Invoke-Ytdl { throw 'boom' }
			{ Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null } | Should -Not -Throw
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.InvokeYtdlFailed }
		}
	}
	It 'ランダムIPとProxyを両方設定しているときは、yt-dlpの起動前にその旨を案内すること' {
		$script:ytdlRandomIp = $true
		$script:proxyUrl = 'http://proxy.example:8080'
		$out = @(Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null)
		$out | Should -Contain $script:msg.NotifyYtdlOptions1
		$out | Should -Contain $script:msg.NotifyYtdlOptions2
		$out | Should -Contain $script:msg.NotifyYtdlOptions3
		$script:ytdlCalls | Should -Be 1
	}
	It 'ランダムIPだけの設定なら、案内しないこと' {
		$script:ytdlRandomIp = $true
		$out = @(Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null)
		$out | Should -Not -Contain $script:msg.NotifyYtdlOptions1
	}
	It '字幕を再確認する番組でも、ダウンロード対象外リストに合致すれば、確認せずダウンロードもしないこと' {
		$script:redownloadWhenSubtitleAdded = $true
		Add-VbHistoryRow -Id 'ep00000001' -RelPath $script:vbRelPath -Subtitle '0'
		$script:ignoreToReturn = @('*テスト番組*')
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
		$script:ytdlCalls | Should -Be 0
		Should -Invoke Get-VideoSubtitleStatus -Times 0 -Exactly
		@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 1
	}
}

Describe 'Format-VideoFileInfo(ファイル名の組み立てと長さ制限)' {
	BeforeAll {
		$script:fviNames = @('downloadBaseDir', 'addSeriesName', 'addSeasonName', 'addBroadcastDate', 'addEpisodeNumber', 'fileNameLengthMax', 'sortVideoByMedia', 'sortVideoBySeries', 'addSeriesIdToDir', 'videoContainerFormat')
		$script:fviSaved = @{}
		foreach ($n in $script:fviNames) {
			$script:fviSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
	}
	AfterAll {
		foreach ($n in $script:fviSaved.Keys) {
			if ('__unset__' -eq $script:fviSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:fviSaved[$n] }
		}
	}
	BeforeEach {
		$script:downloadBaseDir = Join-Path $TestDrive 'fvi'
		$script:addSeriesName = $true
		$script:addSeasonName = $true
		$script:addBroadcastDate = $true
		$script:addEpisodeNumber = $true
		$script:fileNameLengthMax = 255
		$script:sortVideoByMedia = $false
		$script:sortVideoBySeries = $true
		$script:addSeriesIdToDir = $false
		$script:videoContainerFormat = 'mp4'
	}
	It '番組IDを付ける設定なら、同じ名前の番組のフォルダが番組IDで分かれ、ファイル名は変わらないこと' {
		$getInfo = { Param ($ID) $videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = '同名の番組' ; seriesID = $ID ; seasonName = '' ; episodeName = '第1話' ; broadcastDate = '2025/04/18' ; episodeNum = 1 } ; Format-VideoFileInfo -VideoInfo $videoInfo ; $videoInfo }
		$before = & $getInfo 'sraaaa1111'
		Split-Path -Leaf $before.fileDir | Should -BeExactly '同名の番組'
		$script:addSeriesIdToDir = $true
		$drama = & $getInfo 'sraaaa1111'
		$anime = & $getInfo 'srbbbb2222'
		Split-Path -Leaf $drama.fileDir | Should -BeExactly '同名の番組 (sraaaa1111)'
		Split-Path -Leaf $anime.fileDir | Should -BeExactly '同名の番組 (srbbbb2222)'
		$drama.fileName | Should -BeExactly $before.fileName
		# 番組IDが分からない番組は、番組名だけのフォルダにする
		Split-Path -Leaf (& $getInfo '').fileDir | Should -BeExactly '同名の番組'
		# 番組ごとのフォルダを作らない設定なら、番組IDのフォルダも作らない
		$script:sortVideoBySeries = $false
		(& $getInfo 'sraaaa1111').fileDir | Should -BeExactly $script:downloadBaseDir.Replace('\', '/')
	}
	It '番組名が長くても、番組IDを切らずに、フォルダ名が上限に収まること' {
		$script:addSeriesIdToDir = $true
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = ('ゲ' * 120) ; seriesID = 'sraaaa1111' ; seasonName = '' ; episodeName = '第1話' ; broadcastDate = '2025/04/18' ; episodeNum = 1 }
		Format-VideoFileInfo -VideoInfo $videoInfo
		$leaf = Split-Path -Leaf $videoInfo.fileDir
		$leaf | Should -BeLike '*…… (sraaaa1111)'
		Get-FileNameByteCount $leaf | Should -BeLessOrEqual 255
	}
	It '放送日とエピソード番号をファイル名に含めること(スラッシュはハイフンにする)' {
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = 'Series' ; seasonName = 'Season1' ; episodeName = 'Episode' ; broadcastDate = '2025/04/18' ; episodeNum = 3 }
		Format-VideoFileInfo -videoInfo $videoInfo
		$videoInfo.fileName | Should -BeExactly 'Series Season1 2025-04-18 Ep3 Episode.mp4'
	}
	It 'ファイル名が長すぎるときは、バイト数の上限に収まるように切り詰めて「……」を付けること' {
		$script:fileNameLengthMax = 60	# * 上限は60-30=30バイト
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = 'S' ; seasonName = 'T' ; episodeName = ('あ' * 20) ; broadcastDate = '2025/04/18' ; episodeNum = 1 }
		Format-VideoFileInfo -videoInfo $videoInfo
		$base = $videoInfo.fileName -replace '\.mp4$', ''
		$base | Should -BeLike '*……'
		[Text.Encoding]::UTF8.GetByteCount($base.Substring(0, $base.Length - 2)) | Should -BeLessOrEqual 30
	}
	It '動画に書き込む題名は、拡張子を除いたファイル名と同じにし、長さだけは切り詰めないこと' {
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = 'S' ; seasonName = 'T' ; episodeName = '第1話:あ' ; broadcastDate = '2025/04/18' ; episodeNum = 1 }
		Format-VideoFileInfo -videoInfo $videoInfo
		$videoInfo.fileTitle | Should -BeExactly ($videoInfo.fileName -replace '\.mp4$', '')
		$script:fileNameLengthMax = 60
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = 'S' ; seasonName = 'T' ; episodeName = ('あ' * 20) ; broadcastDate = '2025/04/18' ; episodeNum = 1 }
		Format-VideoFileInfo -videoInfo $videoInfo
		$videoInfo.fileName | Should -BeLike '*…….mp4'
		$videoInfo.fileTitle | Should -BeExactly ('S T 2025-04-18 Ep1 {0}' -f ('あ' * 20))
	}
	It '濁点付きの文字は、分解(NFD)した形のバイト数で数えて切り詰めること(macOSで255バイトを超えて開けなくなるのを防ぐ)' {
		$script:fileNameLengthMax = 255
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = 'S' ; seasonName = '' ; episodeName = ('ゲ' * 120) ; broadcastDate = '2025/04/18' ; episodeNum = 1 }
		Format-VideoFileInfo -videoInfo $videoInfo
		$videoInfo.fileName | Should -BeLike '*…….mp4'
		[Text.Encoding]::UTF8.GetByteCount($videoInfo.fileName.Normalize([Text.NormalizationForm]::FormD)) | Should -BeLessOrEqual 255
	}
	It 'シリーズのフォルダ名も、NFDのバイト数で255バイトに収まること' {
		$script:fileNameLengthMax = 255
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = ('ボ' * 120) ; seasonName = '' ; episodeName = 'Episode' ; broadcastDate = '2025/04/18' ; episodeNum = 1 }
		Format-VideoFileInfo -videoInfo $videoInfo
		$dirName = ($videoInfo.fileDir -split '/')[-1]
		[Text.Encoding]::UTF8.GetByteCount($dirName.Normalize([Text.NormalizationForm]::FormD)) | Should -BeLessOrEqual 255
	}
	It 'シリーズのフォルダ名が長すぎるときも、切り詰めて「……」を付けること' {
		$script:fileNameLengthMax = 60
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = ('い' * 30) ; seasonName = '' ; episodeName = 'Episode' ; broadcastDate = '2025/04/18' ; episodeNum = 1 }
		Format-VideoFileInfo -videoInfo $videoInfo
		$dirName = ($videoInfo.fileDir -split '/')[-1]
		$dirName | Should -BeLike '*……'
		[Text.Encoding]::UTF8.GetByteCount($dirName.Substring(0, $dirName.Length - 2)) | Should -BeLessOrEqual 30
	}
	It '絵文字(サロゲートペア)を含む長い名前でも、絵文字を途中で切らずに切り詰め、例外にならないこと' {
		# * 1文字(UTF-16の1単位)ずつ削ると、絵文字の片方だけが残り、Normalizeが例外になってダウンロードが中断していた
		$script:fileNameLengthMax = 60	# * 上限は60-30=30バイト
		foreach ($pad in '', 'a', 'aa', 'aaa') {
			$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = 'S' ; seasonName = '' ; episodeName = ('{0}{1}' -f $pad, ('😀' * 20)) ; broadcastDate = '' ; episodeNum = 1 }
			{ Format-VideoFileInfo -videoInfo $videoInfo } | Should -Not -Throw
			$base = $videoInfo.fileName -replace '\.mp4$', ''
			$base | Should -BeLike '*……'
			$trimmed = $base.Substring(0, $base.Length - 2)
			# 対になっていないサロゲートが残っていないこと(残っていればNormalizeが例外になる)
			{ $trimmed.Normalize([Text.NormalizationForm]::FormD) } | Should -Not -Throw
			[Text.Encoding]::UTF8.GetByteCount($trimmed) | Should -BeLessOrEqual 30
		}
	}
	It 'シリーズのフォルダ名に絵文字が含まれていても、途中で切らずに切り詰めること' {
		$script:fileNameLengthMax = 60
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = ('a' + ('🎬' * 20)) ; seasonName = '' ; episodeName = 'Episode' ; broadcastDate = '' ; episodeNum = 1 }
		{ Format-VideoFileInfo -videoInfo $videoInfo } | Should -Not -Throw
		$dirName = ($videoInfo.fileDir -split '/')[-1]
		{ $dirName.Normalize([Text.NormalizationForm]::FormD) } | Should -Not -Throw
	}
	It '放送局と番組のフォルダの設定の組み合わせごとに、保存先と履歴に書く相対パスが決まること(放送局: <Media>、番組: <Series>)' -ForEach @(
		@{ Media = $true ; Series = $true ; Expected = '日テレ/S/' }
		@{ Media = $true ; Series = $false ; Expected = '日テレ/' }
		@{ Media = $false ; Series = $true ; Expected = 'S/' }
		@{ Media = $false ; Series = $false ; Expected = '' }
	) {
		$script:sortVideoByMedia = $Media
		$script:sortVideoBySeries = $Series
		$videoInfo = [PSCustomObject]@{ mediaName = '日テレ' ; seriesName = 'S' ; seasonName = '' ; episodeName = 'E' ; broadcastDate = '' ; episodeNum = '01' }
		Format-VideoFileInfo -videoInfo $videoInfo
		$videoInfo.fileRelPath | Should -BeExactly ('{0}{1}' -f $Expected, $videoInfo.fileName)
		('{0}/' -f $videoInfo.fileDir) | Should -BeExactly ('{0}/{1}' -f $script:downloadBaseDir.Replace('\', '/'), $Expected)
	}
	It 'フォルダ名の末尾のピリオドを取り除き、ファイル名には残すこと(<Name>)' -ForEach @(@{ Name = '日曜の夜ぐらいは...' }, @{ Name = '日曜の夜ぐらいは. ' }) {
		# * Windowsは、フォルダ名の末尾のピリオドを取り除くので、付けたままだと履歴のパスと実際のフォルダが食い違う
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = $Name ; seasonName = '' ; episodeName = '第1話' ; broadcastDate = '' ; episodeNum = '01' }
		Format-VideoFileInfo -videoInfo $videoInfo
		Split-Path -Leaf $videoInfo.fileDir | Should -BeExactly '日曜の夜ぐらいは'
		$videoInfo.fileName | Should -BeLike '日曜の夜ぐらいは.*第1話.mp4'
	}
	It '「#」で始まる名前や、角かっこ、「&」「%」を含む名前を、そのまま使うこと' {
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = '#居酒屋新幹線' ; seasonName = '' ; episodeName = '[字]x & y 100%' ; broadcastDate = '' ; episodeNum = '01' }
		Format-VideoFileInfo -videoInfo $videoInfo
		Split-Path -Leaf $videoInfo.fileDir | Should -BeExactly '#居酒屋新幹線'
		$videoInfo.fileName | Should -BeExactly '#居酒屋新幹線 Ep01 [字]x & y 100%.mp4'
	}
	It '番組名とエピソード名が同じなら、ファイル名で番組名を繰り返さないこと' {
		$name = 'ドラマ特別企画「がん消滅の罠～完全寛解の謎～」'
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = $name ; seasonName = '' ; episodeName = $name ; broadcastDate = '2026年04月02日放送' ; episodeNum = '01' }
		Format-VideoFileInfo -videoInfo $videoInfo
		$videoInfo.fileName | Should -BeExactly ('{0} 2026年04月02日放送 Ep01.mp4' -f $name)
	}
	It '最後の部分だけが違う長い題名(<First>と<Second>)が、切り詰めても、別のファイル名になること' -ForEach @(
		@{ First = '(前編)' ; Second = '(後編)' }, @{ First = "`u{FF08}前編`u{FF09}" ; Second = "`u{FF08}後編`u{FF09}" }, @{ First = "`u{FF08}1`u{FF09}" ; Second = "`u{FF08}2`u{FF09}" }, @{ First = '【前編】' ; Second = '【後編】' }, @{ First = '前編' ; Second = '後編' }, @{ First = '#1' ; Second = '#2' }, @{ First = '第1話' ; Second = '第2話' }
	) {
		$names = foreach ($part in $First, $Second) {
			$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = 'S' ; seasonName = '' ; episodeName = (('長い題名' * 20) + $part) ; broadcastDate = '' ; episodeNum = '01' }
			Format-VideoFileInfo -videoInfo $videoInfo
			Get-FileNameByteCount $videoInfo.fileName | Should -BeLessOrEqual 255
			$videoInfo.fileName
		}
		$names[0] | Should -Not -BeExactly $names[1]
		$names[0] | Should -BeLike ('*長い題名*……{0}.mp4' -f $First)
	}
	It '番組名もエピソード名もないときは、エピソードIDをファイル名にすること' {
		foreach ($name in 'addBroadcastDate', 'addEpisodeNumber') { Set-Variable -Name $name -Scope Script -Value $false }
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = '' ; seasonName = '' ; episodeName = '' ; broadcastDate = '' ; episodeNum = '00' ; episodeID = 'epabcd1234' }
		Format-VideoFileInfo -videoInfo $videoInfo
		$videoInfo.fileName | Should -BeExactly 'epabcd1234.mp4'
	}
	It '上限が0以下(fileNameLengthMaxが30以下)でも、例外にならないこと' {
		$script:fileNameLengthMax = 20
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = 'Series' ; seasonName = '' ; episodeName = 'Episode' ; broadcastDate = '' ; episodeNum = 1 }
		{ Format-VideoFileInfo -videoInfo $videoInfo } | Should -Not -Throw
		$videoInfo.fileName | Should -BeExactly '…….mp4'
	}
}

Describe 'Limit-FileNameByteCount' {
	It '上限以下ならそのまま返すこと' {
		Limit-FileNameByteCount -Name 'abc' -Limit 3 | Should -BeExactly 'abc'
	}
	It '絵文字の途中では切らないこと' {
		# * '😀'はUTF-8で4バイト。上限5なら'a'+'😀'(5バイト)までは残り、上限4なら'a'だけになる
		Limit-FileNameByteCount -Name 'a😀😀' -Limit 5 | Should -BeExactly 'a😀'
		Limit-FileNameByteCount -Name 'a😀😀' -Limit 4 | Should -BeExactly 'a'
	}
	It '上限が0以下なら空文字を返すこと' {
		Limit-FileNameByteCount -Name 'abc' -Limit 0 | Should -BeExactly ''
		Limit-FileNameByteCount -Name 'abc' -Limit -5 | Should -BeExactly ''
	}
}

Describe 'Resolve-SubtitleRecheck' {
	BeforeEach {
		$script:rsrVideoInfo = [PSCustomObject]@{ episodePageURL = 'https://tver.jp/episodes/ep1' ; fileName = 'a.mp4' ; seriesName = 's' ; isSubtitle = $true }
		$script:rsrHist = @()
		$script:rsrIgnore = @()
		$script:rsrStatus = '1'
		Mock Get-LatestHistoryCached { $script:rsrHist }
		Mock Get-IgnoreListCached { $script:rsrIgnore }
		Mock Get-VideoSubtitleStatus { $script:rsrStatus }
	}
	It '同じ番組の履歴がなければ、何もせず、履歴だけ読み込んで返すこと' {
		$hist = $null ; $result = $null
		Resolve-SubtitleRecheck -VideoInfo $script:rsrVideoInfo -HistFileData ([Ref]$hist) -Result ([Ref]$result) | Out-Null
		$result.Stop | Should -BeFalse
		$result.Recheck | Should -BeFalse
		$result.Status | Should -BeNullOrEmpty
		@($hist).Count | Should -Be 0
		Should -Invoke Get-VideoSubtitleStatus -Times 0 -Exactly
	}
	It '字幕ありで保存済みの番組なら、字幕の確認をしないこと' {
		$script:rsrHist = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep1' ; subtitle = '1' })
		$hist = $null ; $result = $null
		Resolve-SubtitleRecheck -VideoInfo $script:rsrVideoInfo -HistFileData ([Ref]$hist) -Result ([Ref]$result) | Out-Null
		$result.Recheck | Should -BeFalse
		$result.Stop | Should -BeFalse
		@($hist).Count | Should -Be 1
		Should -Invoke Get-VideoSubtitleStatus -Times 0 -Exactly
	}
	It '字幕の追加で再ダウンロード済み(2)の番組なら、字幕が提供されていても、字幕の確認も再ダウンロードの指示もしないこと' {
		$script:rsrHist = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep1' ; subtitle = '2' })
		$hist = $null ; $result = $null
		Resolve-SubtitleRecheck -VideoInfo $script:rsrVideoInfo -HistFileData ([Ref]$hist) -Result ([Ref]$result) | Out-Null
		$result.Recheck | Should -BeFalse
		$result.Stop | Should -BeFalse
		Should -Invoke Get-VideoSubtitleStatus -Times 0 -Exactly
	}
	It '字幕なしで保存済みで、字幕が追加されていれば、再ダウンロードを指示すること' {
		$script:rsrHist = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep1' ; subtitle = '0' })
		$hist = $null ; $result = $null
		Resolve-SubtitleRecheck -VideoInfo $script:rsrVideoInfo -HistFileData ([Ref]$hist) -Result ([Ref]$result) | Out-Null
		$result.Recheck | Should -BeTrue
		$result.Stop | Should -BeFalse
		$result.Status | Should -Be '1'
	}
	It '字幕なしで保存済みで、字幕が追加されていなければ、中止を指示すること' {
		$script:rsrHist = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep1' ; subtitle = '0' })
		$script:rsrStatus = '0'
		$hist = $null ; $result = $null
		Resolve-SubtitleRecheck -VideoInfo $script:rsrVideoInfo -HistFileData ([Ref]$hist) -Result ([Ref]$result) | Out-Null
		$result.Stop | Should -BeTrue
		$result.Recheck | Should -BeFalse
	}
	It '字幕なしで保存済みでも、ダウンロード対象外リストに合致すれば、字幕を確認せず中止を指示すること' {
		$script:rsrHist = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep1' ; subtitle = '0' })
		$script:rsrIgnore = @('*a.mp4*')
		$hist = $null ; $result = $null
		Resolve-SubtitleRecheck -VideoInfo $script:rsrVideoInfo -HistFileData ([Ref]$hist) -Result ([Ref]$result) | Out-Null
		$result.Stop | Should -BeTrue
		Should -Invoke Get-VideoSubtitleStatus -Times 0 -Exactly
	}
}

Describe 'Resolve-DownloadDecision' {
	BeforeEach {
		$script:rddFile = Join-Path $TestDrive ('v{0}.mp4' -f [Guid]::NewGuid().ToString('N'))
		$script:rddVideoInfo = [PSCustomObject]@{ fileRelPath = 'series/a.mp4' ; filePath = $script:rddFile ; fileName = 'a.mp4' ; episodePageURL = 'https://tver.jp/episodes/ep1' }
		$script:downloadWhenEpisodeIdChanged = $false
		Mock Write-Warning {}
		Mock Format-HistoryRecord { [PSCustomObject]@{ videoName = $script:rddVideoInfo.fileName ; videoValidated = $script:rddVideoInfo.validated } }
		Mock Register-IgnoredVideo {}
	}
	It '番組のファイル名が取得できていなければ、警告を出して中止を指示すること' {
		$script:rddVideoInfo.fileRelPath = ''
		$result = $null
		Resolve-DownloadDecision -VideoInfo $script:rddVideoInfo -HistFileData @() -Result ([Ref]$result) | Out-Null
		$result.Stop | Should -BeTrue
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.FileNameRetrievalFailed }
	}
	It '履歴にあれば、検証済みのスキップとして記録し、ダウンロードしないこと' {
		$hist = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep0' ; videoPath = 'series/a.mp4' })
		$result = $null
		Resolve-DownloadDecision -VideoInfo $script:rddVideoInfo -HistFileData $hist -Result ([Ref]$result) | Out-Null
		$result.Stop | Should -BeFalse
		$result.SkipDownload | Should -BeTrue
		$result.NewVideo.videoName | Should -Be '-- SKIPPED --'
		$result.NewVideo.videoValidated | Should -Be '1'
		$script:rddVideoInfo.fileName | Should -Be '-- SKIPPED --'
	}
	It '履歴になくても実ファイルがあれば、未検証のスキップとして記録し、ダウンロードしないこと' {
		New-Item -ItemType File -Path $script:rddFile -Force | Out-Null
		$result = $null
		Resolve-DownloadDecision -VideoInfo $script:rddVideoInfo -HistFileData @() -Result ([Ref]$result) | Out-Null
		$result.SkipDownload | Should -BeTrue
		$result.NewVideo.videoValidated | Should -Be '0'
	}
	It '履歴にも実ファイルにもなく、対象外リストにも合致しなければ、ダウンロードすることを知らせること' {
		$result = $null
		$out = @(Resolve-DownloadDecision -VideoInfo $script:rddVideoInfo -HistFileData @() -Result ([Ref]$result))
		$out | Should -Contain $script:msg.DownloadEpisodeAdded
		$result.Stop | Should -BeFalse
		$result.SkipDownload | Should -BeFalse
		$result.NewVideo.videoName | Should -Be 'a.mp4'
		$result.NewVideo.videoValidated | Should -Be '0'
	}
	It 'ダウンロード対象外リストに合致すれば、その記録を返し、ダウンロードしないこと' {
		Mock Register-IgnoredVideo { $Result.Value = [PSCustomObject]@{ videoName = '-- IGNORED --' } }
		$result = $null
		Resolve-DownloadDecision -VideoInfo $script:rddVideoInfo -HistFileData @() -Result ([Ref]$result) | Out-Null
		$result.SkipDownload | Should -BeTrue
		$result.NewVideo.videoName | Should -Be '-- IGNORED --'
	}
}

Describe 'Register-IgnoredVideo(本編だけをダウンロードする設定)' {
	BeforeEach {
		Mock Write-Warning {}
		Mock Get-IgnoreListCached { @() }
		Mock Format-HistoryRecord { [PSCustomObject]@{ videoName = $VideoInfo.fileName } }
		$script:rivInfo = [PSCustomObject]@{ fileRelPath = 'a/a.mp4' ; fileName = 'a.mp4' ; seriesName = 'ドラマ' ; episodeName = '【予告】第1話' }
	}
	It '指定したときだけ、予告を対象外として記録すること' {
		$result = $null
		Register-IgnoredVideo -VideoInfo $script:rivInfo -Result ([Ref]$result)
		$result | Should -BeNullOrEmpty
		Register-IgnoredVideo -VideoInfo $script:rivInfo -Result ([Ref]$result) -MainEpisodeOnly
		$result.videoName | Should -BeExactly '-- IGNORED --'
	}
	It '指定したときだけ、再配信された保存済みの話を対象外として記録すること' {
		Mock Find-SavedBroadcast { [PSCustomObject]@{ episodeID = 'epOld' ; title = '第1話' ; broadcastDate = '2026年07月01日' } }
		$result = $null
		Register-IgnoredVideo -VideoInfo $script:rivInfo -Result ([Ref]$result)
		$result | Should -BeNullOrEmpty
		Register-IgnoredVideo -VideoInfo $script:rivInfo -Result ([Ref]$result) -SkipRebroadcast
		$result.videoName | Should -BeExactly '-- IGNORED --'
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -match '再配信.*2026年07月01日|rebroadcast.*2026年07月01日' }
	}
	It '種類を指定したときは、その種類だけを対象外にすること' {
		$result = $null
		Register-IgnoredVideo -VideoInfo $script:rivInfo -Result ([Ref]$result) -MainEpisodeOnly -NonMainKind 'audiodesc'
		$result | Should -BeNullOrEmpty
		Register-IgnoredVideo -VideoInfo $script:rivInfo -Result ([Ref]$result) -MainEpisodeOnly -NonMainKind 'audiodesc', 'trailer'
		$result.videoName | Should -BeExactly '-- IGNORED --'
	}
	It '本編は、指定しても対象外にしないこと' {
		$script:rivInfo.episodeName = '第1話 殺人予告'
		$result = $null
		Register-IgnoredVideo -VideoInfo $script:rivInfo -Result ([Ref]$result) -MainEpisodeOnly
		$result | Should -BeNullOrEmpty
		$script:rivInfo.fileName | Should -BeExactly 'a.mp4'
	}
}

Describe 'Save-VideoHistory' {
	BeforeEach {
		$script:svhHist = Join-Path $TestDrive ('h{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:histFilePath = $script:svhHist
		$script:histLockFilePath = Join-Path $TestDrive 'h.lock'
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Start-Sleep {}
		Mock Write-Warning {}
		Mock Add-LatestHistoryCache {}
	}
	It '履歴CSVに1行追記し、キャッシュにも反映して、成功を返すこと' {
		$row = [PSCustomObject]@{ videoName = 'a.mp4' ; videoPath = 'a.mp4' }
		$ok = $false
		Save-VideoHistory -NewVideo $row -Result ([Ref]$ok)
		$ok | Should -BeTrue
		@(Import-Csv -LiteralPath $script:svhHist -Encoding UTF8).Count | Should -Be 1
		Should -Invoke Add-LatestHistoryCache -Times 1 -Exactly
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
	It '追記に失敗したら、警告を出して失敗を返し、ロックは解除すること' {
		Mock Export-Csv { throw 'boom' }
		Mock Start-Sleep {}
		$ok = $true
		Save-VideoHistory -NewVideo ([PSCustomObject]@{ videoName = 'a.mp4' }) -Result ([Ref]$ok)
		$ok | Should -BeFalse
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.HistUpdateFailed }
		Should -Invoke Add-LatestHistoryCache -Times 0 -Exactly
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
	Context '別の処理が、先に同じ番組を登録しているとき(-SkipIfRegistered)' {
		BeforeEach {
			$script:svhSavedHist = if (Test-Path Variable:Script:histFilePath) { $script:histFilePath } else { $null }
			$script:histFilePath = Join-Path $TestDrive ('svh{0}.csv' -f [Guid]::NewGuid().ToString('N'))
			$script:svhRow = { param($id, $subtitle = '') [PSCustomObject]@{ videoPage = "https://tver.jp/episodes/$id" ; videoName = 'a.mp4' ; videoPath = 'a.mp4' ; downloadDate = '2026-01-01 00:00:00' ; videoValidated = '0' ; subtitle = $subtitle } }
			Mock Wait-FileLock {}
			Mock Unlock-File {}
			Mock Start-Sleep {}
			Mock Write-Warning {}
			Mock Add-CsvRecordWithRetry {}
		}
		AfterEach { $script:histFilePath = $script:svhSavedHist }
		It '追記せず、警告を出し、Resultを$falseにして、ロックを解除すること' {
			(& $script:svhRow 'ep1') | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
			$ok = $true
			Save-VideoHistory -NewVideo (& $script:svhRow 'ep1') -Result ([Ref]$ok) -SkipIfRegistered
			$ok | Should -BeFalse
			Should -Invoke Add-CsvRecordWithRetry -Times 0 -Exactly
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.DownloadStartedByOther }
			Should -Invoke Unlock-File -Times 1 -Exactly
		}
		It '別の番組だけが登録されていれば、追記すること' {
			(& $script:svhRow 'ep2') | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
			$ok = $false
			Save-VideoHistory -NewVideo (& $script:svhRow 'ep1') -Result ([Ref]$ok) -SkipIfRegistered
			$ok | Should -BeTrue
			Should -Invoke Add-CsvRecordWithRetry -Times 1 -Exactly
		}
		It '指定しなければ(個別ダウンロードなど)、これまでどおり追記すること' {
			(& $script:svhRow 'ep1') | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
			$ok = $false
			Save-VideoHistory -NewVideo (& $script:svhRow 'ep1') -Result ([Ref]$ok)
			$ok | Should -BeTrue
		}
		It '字幕の追加による再ダウンロードは、履歴が「<subtitle>」なら、追記が<expected>になること' -ForEach @(
			@{ subtitle = '0' ; expected = $true }
			@{ subtitle = '2' ; expected = $false }
		) {
			(& $script:svhRow 'ep1' $subtitle) | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
			$ok = $null
			Save-VideoHistory -NewVideo (& $script:svhRow 'ep1' '2') -Result ([Ref]$ok) -SkipIfRegistered -SubtitleRecheck
			$ok | Should -Be $expected
		}
		It '字幕なし(0)で登録されたばかりの番組は、字幕の追加による再ダウンロードでなければ、追記しないこと' {
			(& $script:svhRow 'ep1' '0') | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
			$ok = $true
			Save-VideoHistory -NewVideo (& $script:svhRow 'ep1' '0') -Result ([Ref]$ok) -SkipIfRegistered
			$ok | Should -BeFalse
		}
		It '履歴を読めなければ、追記せず、警告を出すこと(ダウンロードも始めない)' {
			$ok = $true
			Save-VideoHistory -NewVideo (& $script:svhRow 'ep1') -Result ([Ref]$ok) -SkipIfRegistered
			$ok | Should -BeFalse
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.HistUpdateFailed }
		}
	}
}

Describe 'Start-VideoDownloadProcess' {
	BeforeEach {
		$script:sdpDir = Join-Path $TestDrive ('d{0}' -f [Guid]::NewGuid().ToString('N'))
		$script:sdpVideoInfo = [PSCustomObject]@{ fileDir = $script:sdpDir }
		$script:sortVideoBySeries = $true
		$script:ytdlRandomIp = $false
		$script:proxyUrl = ''
		Mock Invoke-Ytdl {}
		Mock Save-SeriesGenre {}
		Mock Start-Sleep {}
		Mock Write-Warning {}
	}
	It '番組ごとのディレクトリを作成し、ジャンルを記録して、youtube-dlを起動すること' {
		Start-VideoDownloadProcess -VideoInfo $script:sdpVideoInfo 6>$null
		Should -Invoke Save-SeriesGenre -Times 1 -Exactly
		Test-Path -LiteralPath $script:sdpDir -PathType Container | Should -BeTrue
		Should -Invoke Invoke-Ytdl -Times 1 -Exactly
	}
	It '番組ごとのディレクトリが不要な設定なら、作成しないこと' {
		$script:sortVideoBySeries = $false
		Start-VideoDownloadProcess -VideoInfo $script:sdpVideoInfo 6>$null
		Test-Path -LiteralPath $script:sdpDir | Should -BeFalse
		Should -Invoke Invoke-Ytdl -Times 1 -Exactly
	}
	It 'ディレクトリを作れなければ、警告を出し、youtube-dlを起動しないこと' {
		Mock New-Item { throw 'boom' }
		Start-VideoDownloadProcess -VideoInfo $script:sdpVideoInfo 6>$null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.CreateEpisodeDirFailed }
		Should -Invoke Invoke-Ytdl -Times 0 -Exactly
	}
	It 'youtube-dlの起動に失敗したら、警告を出すこと' {
		Mock Invoke-Ytdl { throw 'boom' }
		Start-VideoDownloadProcess -VideoInfo $script:sdpVideoInfo 6>$null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.InvokeYtdlFailed }
	}
	It 'IPの偽装とプロキシを併用するときは、注意書きを表示すること' {
		$script:ytdlRandomIp = $true ; $script:proxyUrl = 'http://proxy.example:8080'
		$out = @(Start-VideoDownloadProcess -VideoInfo $script:sdpVideoInfo 6>$null)
		$out | Should -Contain $script:msg.NotifyYtdlOptions1
	}
}

#----------------------------------------------------------------------
# ダウンロードの結果の表示と、保存できなかった番組の履歴からの除外
#----------------------------------------------------------------------
Describe 'Complete-StartedDownload' {
	BeforeAll {
		$script:csSaved = @{}
		foreach ($n in 'downloadBaseDir', 'saveBaseDir', 'histFilePath', 'histLockFilePath', 'videoContainerFormat', 'startedDownloads') {
			$script:csSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		function script:Add-CsDownload {
			Param ([String]$Id, [String]$Validated = '0', [String]$HistDate = '2026-12-01 07:00:00', [Switch]$File)
			$relPath = '番組/{0} [字].mp4' -f $Id
			$hist = [PSCustomObject]@{
				videoPage = 'https://tver.jp/episodes/{0}' -f $Id ; videoSeriesPage = '' ; genre = 'k' ; series = '番組' ; season = '' ; title = $Id ; media = 'm' ; broadcastDate = ''
				downloadDate = '2026-12-01 07:00:00' ; videoDir = '' ; videoName = [IO.Path]::GetFileName($relPath) ; videoPath = $relPath ; videoValidated = '0' ; subtitle = ''
			}
			$row = $hist.PSObject.Copy() ; $row.videoValidated = $Validated ; $row.downloadDate = $HistDate
			$row | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8 -Append
			$path = '{0}/{1}' -f $script:downloadBaseDir, $relPath
			if ($File) { New-Item -ItemType File -Path $path -Force | Out-Null }
			$script:startedDownloads[$hist.videoPage] = [PSCustomObject]@{ Hist = $hist ; FilePath = $path ; Saved = $false }
		}
		function script:Get-CsHistoryId { @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).ForEach({ $_.videoPage.Split('/')[-1] }) }
	}
	AfterAll {
		foreach ($n in $script:csSaved.Keys) {
			if ($script:csSaved[$n] -is [String] -and $script:csSaved[$n] -eq '__unset__') { Remove-Variable -Name $n -Scope Script -ErrorAction Ignore }
			else { Set-Variable -Name $n -Scope Script -Value $script:csSaved[$n] }
		}
	}
	BeforeEach {
		$root = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		$script:downloadBaseDir = Join-Path $root 'dl'
		$script:saveBaseDir = Join-Path $root 'save'
		New-Item -ItemType Directory -Path $script:downloadBaseDir, $script:saveBaseDir -Force | Out-Null
		$script:histFilePath = Join-Path $root 'history.csv'
		$script:histLockFilePath = Join-Path $root 'history.lock'
		New-Item -ItemType File -Path $script:histLockFilePath | Out-Null
		$script:videoContainerFormat = 'mp4'
		$script:startedDownloads = [Ordered]@{}
		Mock Write-Warning {}
		Mock Start-Sleep {}
		Mock Wait-FileLock {}
		Mock Unlock-File { $true }
		Mock Initialize-DownloadStats {}
		Mock Add-DownloadStats {}
		Mock Remove-SavedEpisode {}
	}

	It '保存できなかった番組だけを履歴から外し、番組名と本数を表示すること' {
		Add-CsDownload -Id 'ok' -File
		Add-CsDownload -Id 'ng'
		$output = @(Complete-StartedDownload)
		$output | Should -Be @($script:msg.DownloadResult -f 2, 1, 1)
		Get-CsHistoryId | Should -Be @('ok')
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like ('{0}*ng `[字`].mp4' -f $script:msg.ValidationFileNotFound) }
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.DownloadFailedRemoved }
	}
	It '続けて失敗した本数を、次の実行にも引き継いで数え、5本になったら対処の案内を出し、保存できたら0に戻すこと' {
		$script:downloadFailureFilePath = Join-Path $script:saveBaseDir 'download_failure.json'
		try {
			1..4 | ForEach-Object { Add-CsDownload -Id ('ng{0}' -f $_) }
			Complete-StartedDownload | Out-Null
			Read-DownloadFailureCount | Should -Be 4
			Should -Invoke Write-Warning -Times 0 -Exactly -ParameterFilter { $Message -like '*yt-dlp-nightly*' }
			$script:startedDownloads = [Ordered]@{}
			Add-CsDownload -Id 'ng5'
			Complete-StartedDownload | Out-Null
			Read-DownloadFailureCount | Should -Be 5
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*5本*yt-dlp-nightly*' }
			$script:startedDownloads = [Ordered]@{}
			Add-CsDownload -Id 'ng6'
			Add-CsDownload -Id 'ok' -File
			Add-CsDownload -Id 'ng7'
			Complete-StartedDownload | Out-Null
			Read-DownloadFailureCount | Should -Be 1
		} finally { $script:downloadFailureFilePath = '' }
	}
	It 'この実行で始めていない番組は、ファイルがなくても履歴に残すこと' {
		Add-CsDownload -Id 'old'
		$script:startedDownloads.Clear()
		Add-CsDownload -Id 'ng'
		Complete-StartedDownload | Should -Be ($script:msg.DownloadResult -f 1, 0, 1)
		Get-CsHistoryId | Should -Be @('old')
	}
	It 'すべて保存できたら、履歴を書き換えず、警告も出さないこと' {
		Add-CsDownload -Id 'ok' -File
		Mock Repair-HistoryFile {}
		Complete-StartedDownload | Should -Be ($script:msg.DownloadResult -f 1, 1, 0)
		Should -Invoke Repair-HistoryFile -Times 0 -Exactly
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '実行中に保存を確かめた番組は、そのあとで移動したり消したりしても、失敗と数えないこと' {
		Add-CsDownload -Id 'ok' -File
		Update-StartedDownload
		Remove-Item -LiteralPath $script:startedDownloads[0].FilePath
		Complete-StartedDownload | Should -Be ($script:msg.DownloadResult -f 1, 1, 0)
		Get-CsHistoryId | Should -Be @('ok')
	}
	It '別の処理が移動先に移した番組は、失敗と数えず、履歴に残すこと' {
		Add-CsDownload -Id 'moved'
		New-Item -ItemType File -Path (Join-Path $script:saveBaseDir 'ドラマ/番組/moved [字].mp4') -Force | Out-Null
		Complete-StartedDownload | Should -Be ($script:msg.DownloadResult -f 1, 1, 0)
		Get-CsHistoryId | Should -Be @('moved')
	}
	It '別の処理が検証を始めた番組は、履歴から外さないこと' {
		Add-CsDownload -Id 'checking' -Validated '2' -HistDate '2026-12-01 07:10:00'
		Add-CsDownload -Id 'restarted' -HistDate '2026-12-01 07:10:00'
		Complete-StartedDownload | Should -Be ($script:msg.DownloadResult -f 2, 0, 2)
		Get-CsHistoryId | Should -Be @('checking', 'restarted')
		Should -Invoke Write-Warning -Times 2 -Exactly
	}
	It '移動先にアクセスできなければ、移動済みかを確かめられないので、履歴を変えないこと' {
		Add-CsDownload -Id 'ng'
		$script:saveBaseDir = Join-Path $TestDrive 'not-exist'
		Complete-StartedDownload | Should -Be ($script:msg.DownloadResult -f 1, 0, 1)
		Get-CsHistoryId | Should -Be @('ng')
		Should -Invoke Write-Warning -Times 0 -Exactly -ParameterFilter { $Message -eq $script:msg.DownloadFailedRemoved }
	}
	It 'ダウンロード先にアクセスできなければ、警告だけを出して、履歴を変えないこと' {
		Add-CsDownload -Id 'ng'
		$script:downloadBaseDir = Join-Path $TestDrive 'not-exist'
		Complete-StartedDownload | Should -BeNullOrEmpty
		Get-CsHistoryId | Should -Be @('ng')
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.DownloadDirNotAccessible }
	}
	It '始めたダウンロードがなければ、何も表示しないこと' {
		Complete-StartedDownload | Should -BeNullOrEmpty
	}
}

#----------------------------------------------------------------------
# 複数の番組を順にダウンロード
#----------------------------------------------------------------------
Describe 'Invoke-EpisodeDownload' {
	# TVerの関数(tver_functions.ps1)は、このテストでは読み込まないため、代わりを用意する
	BeforeAll {
		function Clear-VideoInfoPrefetch { }
		function Request-VideoInfoBatch { Param ([String[]]$EpisodeIDs) }
		function Get-VideoInfoPrefetchSubtitle { Param ([String]$EpisodeID) }
		function Get-SubtitledEpisodeIDSet { }
	}
	BeforeEach {
		$script:edSaved = @{}
		foreach ($name in 'downloadBaseDir', 'downloadWorkDir', 'minDownloadWorkDirCapacity', 'minDownloadBaseDirCapacity', 'parallelDownloadFileNum') { $script:edSaved[$name] = Get-Variable -Name $name -Scope Script -ValueOnly -ErrorAction Ignore }
		$script:downloadBaseDir = $TestDrive
		$script:downloadWorkDir = 'work'
		$script:minDownloadWorkDirCapacity = 100
		$script:minDownloadBaseDirCapacity = 100
		$script:parallelDownloadFileNum = 3
		$script:edCalls = [System.Collections.Generic.List[String]]::new()
		$script:edRecheck = [System.Collections.Generic.HashSet[String]]::new()
		Mock Get-SubtitleRecheckIDSet { , $script:edRecheck }
		Mock Set-WorkProgress { $script:edStages.Add($Text) }
		$script:edStages = [System.Collections.Generic.List[String]]::new()
		Mock Get-RemainingCapacity { 1000 }
		Mock Update-ProgressToast {}
		Mock Wait-YtdlProcess {}
		Mock Suspend-Process {}
		Mock Invoke-VideoDownload { $script:edCalls.Add(('{0}:{1}' -f $episodeID, $keyword)) }
		Mock Wait-DownloadCompletion { $script:edCalls.Add('wait') }
		Mock Clear-VideoInfoPrefetch { $script:edCalls.Add('clear') }
		$script:edBatches = [System.Collections.Generic.List[String]]::new()
		$script:edSubtitle = @{}
		Mock Request-VideoInfoBatch { $script:edBatches.Add(('{0}@{1}' -f $EpisodeIDs.Count, $script:edCalls.Count)) ; foreach ($id in $EpisodeIDs) { if (!$script:edSubtitle.ContainsKey($id)) { $script:edSubtitle[$id] = $false } } }
		Mock Get-SubtitledEpisodeIDSet { $null }
		Mock Get-VideoInfoPrefetchSubtitle { $script:edSubtitle[$EpisodeID] }
		Mock Remove-UnRenamedTempFile { $script:edCalls.Add('cleanup') }
	}
	AfterEach { foreach ($name in $script:edSaved.Keys) { Set-Variable -Name $name -Scope Script -Value $script:edSaved[$name] } }

	It '指定した順にダウンロードし、終わるのを待ってから、残ったファイルを片付けること' {
		$output = @(Invoke-EpisodeDownload -EpisodeID @('ep2', 'ep1') -Keyword 'list' -KeywordMap @{ ep2 = 'キーワード' } -StartTime (Get-Date) -ToastGroup 'Bulk')
		$script:edCalls | Should -Be @('ep2:キーワード', 'ep1:list', 'wait', 'clear', 'cleanup')
		$output | Should -Contain '1/2 - ep2'
		$output | Should -Contain '2/2 - ep1'
		Should -Invoke Invoke-VideoDownload -Times 2 -Exactly -ParameterFilter { ($force -eq $false) -and $skipIfRegistered }
		Should -Invoke Update-ProgressToast -Times 1 -Exactly -ParameterFilter { ($Title -eq 'ep2') -and ($Group -eq 'Bulk') }
	}
	It '片付けのあとで結果を表示し、表示に失敗しても警告だけにすること' {
		Mock Complete-StartedDownload { $script:edCalls.Add('result') ; throw 'x' }
		Mock Write-Warning {}
		Invoke-EpisodeDownload -EpisodeID @('ep1') -StartTime (Get-Date) -ToastGroup 'Bulk' | Out-Null
		$script:edCalls | Should -Be @('ep1:', 'wait', 'clear', 'cleanup', 'result')
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq 'x' }
		Test-Path Variable:Script:startedDownloads | Should -BeFalse
	}
	It '再配信を飛ばす指定を、番組ごとの処理に渡すこと' {
		Invoke-EpisodeDownload -EpisodeID @('ep1') -StartTime (Get-Date) -ToastGroup 'Bulk' -SkipRebroadcast | Out-Null
		Should -Invoke Invoke-VideoDownload -Times 1 -Exactly -ParameterFilter { $SkipRebroadcast }
	}
	It 'トースト通知のタイトルを指定できること' {
		Invoke-EpisodeDownload -EpisodeID @('ep1') -StartTime (Get-Date) -ToastTitle 'リスト' -ToastGroup 'List' | Out-Null
		Should -Invoke Update-ProgressToast -Times 1 -Exactly -ParameterFilter { ($Title -eq 'リスト') -and ($Group -eq 'List') }
	}
	It '<dir>の空き容量が足りなくなったら、警告を出し、残りをダウンロードせずに後片付けをすること' -ForEach @(@{ dir = 'work' }, @{ dir = 'base' }) {
		$script:edFull = if ($dir -eq 'work') { 'work' } else { [String]$TestDrive }
		Mock Get-RemainingCapacity { if (($script:edCalls.Count -ge 1) -and ("$targetDir" -eq $script:edFull)) { 10 } else { 1000 } }
		Mock Write-Warning {}
		Invoke-EpisodeDownload -EpisodeID @('ep1', 'ep2', 'ep3') -StartTime (Get-Date) -ToastGroup 'Bulk' | Out-Null
		$script:edCalls | Should -Be @('ep1:', 'wait', 'clear', 'cleanup')
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.NoEnoughCapacity -f $script:edFull) }
	}
	It '新しい番組を先にダウンロードし、字幕の確認は後にして、件数を分けて数えること' {
		foreach ($id in 'ep1', 'ep3') { $script:edRecheck.Add($id) | Out-Null }
		$output = @(Invoke-EpisodeDownload -EpisodeID @('ep1', 'ep2', 'ep3', 'ep4', 'ep5') -StartTime (Get-Date).AddHours(-1) -ToastGroup 'Bulk')
		$script:edCalls | Should -Be @('ep2:', 'ep4:', 'ep5:', 'ep1:', 'ep3:', 'wait', 'clear', 'cleanup')
		$output.Where({ $_ -match '^\d+/\d+ - ' }) | Should -Be @('1/3 - ep2', '2/3 - ep4', '3/3 - ep5', '1/2 - ep1', '2/2 - ep3')
		$output.Where({ $_ -eq ($script:msg.SubtitleRecheckStarted -f 2) }).Count | Should -Be 1
		$script:edStages | Should -Be @($script:msg.WebProgressDownload, $script:msg.WebProgressSubtitle, $script:msg.WebProgressDownload)
	}
	It '字幕の確認の対象が多いときは、字幕がある番組の一覧にない番組を、番組情報を読まずに飛ばすこと' {
		$ids = @(1..45 | ForEach-Object { "ep$_" })
		foreach ($id in $ids) { $script:edRecheck.Add($id) | Out-Null }
		Mock Get-SubtitledEpisodeIDSet { , [System.Collections.Generic.HashSet[String]]::new([String[]]@('ep3', 'ep44', 'epOther')) }
		$output = @(Invoke-EpisodeDownload -EpisodeID (@('new1') + $ids) -StartTime (Get-Date) -ToastGroup 'Bulk')
		$script:edCalls | Should -Be @('new1:', 'ep3:', 'ep44:', 'wait', 'clear', 'cleanup')
		$script:edBatches | Should -Be @('2@1')
		$output.Where({ $_ -match '^\d+/\d+ - ' }) | Should -Be @('1/1 - new1', '1/2 - ep3', '2/2 - ep44')
		$output | Should -Contain ($script:msg.SubtitleRecheckStarted -f 45)
		$output | Should -Contain ($script:msg.SubtitleListChecked -f 45, 2)
	}
	It '一覧に、確認する番組が1つもなければ、番組情報を読まずに終わること' {
		$ids = @(1..21 | ForEach-Object { "ep$_" })
		foreach ($id in $ids) { $script:edRecheck.Add($id) | Out-Null }
		Mock Get-SubtitledEpisodeIDSet { , [System.Collections.Generic.HashSet[String]]::new([String[]]@('epOther')) }
		$output = @(Invoke-EpisodeDownload -EpisodeID $ids -StartTime (Get-Date) -ToastGroup 'Bulk')
		$script:edCalls | Should -Be @('wait', 'clear', 'cleanup')
		$script:edBatches.Count | Should -Be 0
		$output | Should -Contain ($script:msg.SubtitleListChecked -f 21, 0)
		$script:edStages[-1] | Should -Be $script:msg.WebProgressDownload
	}
	It '確認の対象が20件以下のときは、一覧を取得しないこと' {
		$ids = @(1..20 | ForEach-Object { "ep$_" })
		foreach ($id in $ids) { $script:edRecheck.Add($id) | Out-Null }
		Invoke-EpisodeDownload -EpisodeID $ids -StartTime (Get-Date) -ToastGroup 'Bulk' | Out-Null
		Should -Invoke Get-SubtitledEpisodeIDSet -Times 0 -Exactly
		$script:edBatches | Should -Be @('20@0')
	}
	It '一覧を取得できないときの字幕の確認では、番組情報を20件ずつ、確認の直前にまとめて読むこと' {
		$ids = @(1..45 | ForEach-Object { "ep$_" })
		foreach ($id in $ids) { $script:edRecheck.Add($id) | Out-Null }
		Invoke-EpisodeDownload -EpisodeID (@('new1') + $ids) -StartTime (Get-Date) -ToastGroup 'Bulk' | Out-Null
		# 「件数@それまでに処理した番組の数」。新しい番組(1件)のぶんは、まとめて読まない
		$script:edBatches | Should -Be @('20@1', '20@21', '5@41')
		$script:edCalls.Count | Should -Be 49
	}
	It '字幕が追加されていない番組の確認は、ダウンロードの空きを待たずに進めること' {
		foreach ($id in 'ep1', 'ep2', 'ep3') { $script:edRecheck.Add($id) | Out-Null }
		# ep1は字幕なし、ep2は字幕あり(再ダウンロードする)、ep3は番組情報から分からない(yt-dlpで確かめる)
		$script:edSubtitle = @{ ep1 = $false ; ep2 = $true ; ep3 = $null }
		$script:edWaits = [System.Collections.Generic.List[Int]]::new()
		Mock Wait-YtdlProcess { $script:edWaits.Add($script:edCalls.Count) }
		Invoke-EpisodeDownload -EpisodeID @('new1', 'ep1', 'ep2', 'ep3') -StartTime (Get-Date) -ToastGroup 'Bulk' | Out-Null
		$script:edCalls | Should -Be @('new1:', 'ep1:', 'ep2:', 'ep3:', 'wait', 'clear', 'cleanup')
		# 待つのは、新しい番組(0件処理したあと)、ep2(2件のあと)、ep3(3件のあと)の前だけ
		$script:edWaits | Should -Be @(0, 2, 3)
	}
	It '番組情報をまとめて読めなくても、1件ずつの確認を続けること' {
		foreach ($id in 'ep1', 'ep2') { $script:edRecheck.Add($id) | Out-Null }
		Mock Request-VideoInfoBatch { throw 'offline' }
		Invoke-EpisodeDownload -EpisodeID @('ep1', 'ep2') -StartTime (Get-Date) -ToastGroup 'Bulk' | Out-Null
		$script:edCalls | Should -Be @('ep1:', 'ep2:', 'wait', 'clear', 'cleanup')
		Should -Invoke Wait-YtdlProcess -Times 2 -Exactly
	}
	It '字幕の確認だけのときも、新しい番組だけのときも、動くこと' {
		$script:edRecheck.Add('ep1') | Out-Null
		$output = @(Invoke-EpisodeDownload -EpisodeID @('ep1') -StartTime (Get-Date) -ToastGroup 'Bulk')
		$output | Should -Contain '1/1 - ep1'
		$script:edStages | Should -Contain $script:msg.WebProgressSubtitle
		$script:edStages.Clear()
		Invoke-EpisodeDownload -EpisodeID @('ep2') -StartTime (Get-Date) -ToastGroup 'Bulk' | Out-Null
		$script:edStages | Should -Be @($script:msg.WebProgressDownload)
	}
	It '新しい番組の途中で空き容量が足りなくなったら、字幕の確認も行わないこと' {
		$script:edRecheck.Add('ep1') | Out-Null
		Mock Get-RemainingCapacity { if ($script:edCalls.Count -ge 1) { 10 } else { 1000 } }
		Mock Write-Warning {}
		Invoke-EpisodeDownload -EpisodeID @('ep1', 'ep2', 'ep3') -StartTime (Get-Date) -ToastGroup 'Bulk' | Out-Null
		$script:edCalls | Should -Be @('ep2:', 'wait', 'clear', 'cleanup')
	}
	It 'ダウンロードする番組がなくても、エラーにならないこと' {
		Invoke-EpisodeDownload -EpisodeID @() -StartTime (Get-Date) -ToastGroup 'Bulk' | Out-Null
		$script:edCalls | Should -Be @('wait', 'clear', 'cleanup')
	}
	It '保存先のフォルダにアクセスできなければ、処理を止めること' {
		$script:downloadBaseDir = Join-Path $TestDrive 'not-exist'
		{ Invoke-EpisodeDownload -EpisodeID @('ep1') -StartTime (Get-Date) -ToastGroup 'Bulk' } | Should -Throw -ExpectedMessage $script:msg.DownloadDirNotAccessible
		Should -Invoke Invoke-VideoDownload -Times 0 -Exactly
	}
	Context '先に保存するよう頼まれた番組' {
		BeforeEach {
			$global:guiSaveQueue = [System.Collections.Concurrent.ConcurrentQueue[String]]::new()
			Mock Write-Warning {}
		}
		AfterEach { Remove-Variable -Name guiSaveQueue -Scope Global -ErrorAction SilentlyContinue }

		It '次の番組に移る前に保存し、終わる前にも確かめること。対象外リストに合っても保存すること' {
			$global:guiSaveQueue.Enqueue('epA')
			Mock Invoke-VideoDownload { $script:edCalls.Add($episodeID) ; if ($episodeID -eq 'ep2') { $global:guiSaveQueue.Enqueue('epB') } }
			Invoke-EpisodeDownload -EpisodeID @('ep1', 'ep2') -StartTime (Get-Date) -ToastGroup 'Bulk' | Out-Null
			$script:edCalls | Should -Be @('epA', 'ep1', 'ep2', 'epB', 'wait', 'clear', 'cleanup')
			Should -Invoke Invoke-VideoDownload -Times 2 -Exactly -ParameterFilter { $force -and $skipIfRegistered }
		}
		It '失敗しても警告だけにして、次の番組に進むこと。空き容量が足りなければ、保存しないこと' {
			foreach ($id in 'epA', 'epB') { $global:guiSaveQueue.Enqueue($id) }
			Mock Invoke-VideoDownload { if ($episodeID -eq 'epA') { throw 'x' } ; $script:edCalls.Add($episodeID) }
			Invoke-SaveRequest | Out-Null
			$script:edCalls | Should -Be 'epB'
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.SaveRequestFailed -f 'epA', 'x') }
			$global:guiSaveQueue.Enqueue('epC')
			Mock Get-RemainingCapacity { 10 }
			Invoke-SaveRequest | Out-Null
			$script:edCalls | Should -Be 'epB'
			$global:guiSaveQueue.IsEmpty | Should -BeTrue
		}
		It 'GUIからの起動でなければ、何もせず、待つときは、指定した秒数だけ待つこと' {
			Remove-Variable -Name guiSaveQueue -Scope Global
			Mock Start-Sleep {}
			Invoke-SaveRequest | Should -BeNullOrEmpty
			Wait-SaveRequest -Seconds 7
			Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 7 }
		}
		It 'ループの待ち時間に頼まれたら、個別ダウンロードを呼び出し、失敗しても待ち続けること' {
			$saved = $script:scriptRoot
			$script:scriptRoot = Join-Path $TestDrive 'waitsrc'
			New-Item -ItemType Directory -Path $script:scriptRoot -Force | Out-Null
			Set-Content -LiteralPath (Join-Path $script:scriptRoot 'download_single.ps1') -Value 'Param ($Mode, $Bridge) $id = "" ; $global:guiSaveQueue.TryDequeue([Ref]$id) | Out-Null ; if ($id -eq "epBad") { throw "x" } ; "$Mode $id $($Bridge.Queue.Count)"'
			try {
				foreach ($id in 'epBad', 'epA') { $global:guiSaveQueue.Enqueue($id) }
				Wait-SaveRequest -Seconds 1 | Should -Be 'web epA 1'
				Should -Invoke Write-Warning -Times 1 -Exactly
			} finally { $script:scriptRoot = $saved }
		}
	}
}

Describe 'Resolve-VideoFileNameConflict' {
	BeforeEach {
		$script:rnSaved = @{}
		foreach ($item in 'downloadBaseDir', 'sortVideoBySeries', 'fileNameLengthMax', 'videoContainerFormat') { $script:rnSaved[$item] = (Get-Variable -Name $item -Scope Script).Value }
		$script:downloadBaseDir = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		$script:sortVideoBySeries = $true
		$script:fileNameLengthMax = 255
		$script:videoContainerFormat = 'mp4'
		$script:rnHistory = @()
		Mock Get-LatestHistoryCached { $script:rnHistory }
		Mock Get-LatestHistoryRecord { $script:rnHistory.Where({ $_.videoPage -eq $VideoPage }, 'First') }
		function script:New-RnInfo {
			Param ([String]$Id, [String]$Title)
			$info = [PSCustomObject]@{ mediaName = 'M' ; seriesName = '番組' ; seasonName = '' ; episodeName = $Title ; broadcastDate = '' ; episodeNum = '01' ; episodeID = $Id ; episodePageURL = "https://tver.jp/episodes/$Id" }
			Format-VideoFileInfo -VideoInfo $info
			return $info
		}
		function script:Add-RnHistory { Param ($Info) $script:rnHistory += [PSCustomObject]@{ videoPage = $Info.episodePageURL ; title = $Info.episodeName ; videoPath = $Info.fileRelPath } }
		# 切り詰めると、どちらも同じ名前になる2つの題名
		$script:rnTitleA = ('長い題名が' * 20) + '東京の巻'
		$script:rnTitleB = ('長い題名が' * 20) + '大阪の巻'
	}
	AfterEach { foreach ($item in $script:rnSaved.Keys) { Set-Variable -Name $item -Scope Script -Value $script:rnSaved[$item] } }

	It '履歴にある別の番組と同じ名前になるなら、エピソードIDを付けた名前にし、長さの上限も守ること' {
		$first = New-RnInfo -Id 'epaaaaaaa1' -Title $script:rnTitleA
		Add-RnHistory $first
		$second = New-RnInfo -Id 'epbbbbbbb2' -Title $script:rnTitleB
		$second.fileRelPath | Should -BeExactly $first.fileRelPath
		Resolve-VideoFileNameConflict -VideoInfo $second
		$second.fileName | Should -BeLike '*…… (epbbbbbbb2).mp4'
		$second.fileRelPath | Should -BeExactly ('番組/{0}' -f $second.fileName)
		$second.filePath | Should -BeExactly ('{0}/番組/{1}' -f $script:downloadBaseDir.Replace('\', '/'), $second.fileName)
		Get-FileNameByteCount $second.fileName | Should -BeLessOrEqual 255
		# 次の回は、相手が履歴から消えていても、同じ名前になる
		$script:rnHistory = @()
		Add-RnHistory $second
		$again = New-RnInfo -Id 'epbbbbbbb2' -Title $script:rnTitleB
		Resolve-VideoFileNameConflict -VideoInfo $again
		$again.fileName | Should -BeExactly $second.fileName
		# 先に保存した番組の名前は変わらない
		$script:rnHistory = @() ; Add-RnHistory $first ; Add-RnHistory $second
		$again = New-RnInfo -Id 'epaaaaaaa1' -Title $script:rnTitleA
		Resolve-VideoFileNameConflict -VideoInfo $again
		$again.fileName | Should -BeExactly $first.fileName
	}
	It '履歴から消えても、エピソードIDの付いたファイルがあれば、その名前にすること' {
		Add-RnHistory (New-RnInfo -Id 'epaaaaaaa1' -Title $script:rnTitleA)
		$saved = New-RnInfo -Id 'epbbbbbbb2' -Title $script:rnTitleB
		Resolve-VideoFileNameConflict -VideoInfo $saved
		New-Item -ItemType File -Path $saved.filePath -Force | Out-Null
		$script:rnHistory = @()
		$again = New-RnInfo -Id 'epbbbbbbb2' -Title $script:rnTitleB
		Resolve-VideoFileNameConflict -VideoInfo $again
		$again.fileName | Should -BeExactly $saved.fileName
	}
	It '<Name>は、名前を変えないこと' -ForEach @(
		@{ Name = '題名が同じで、エピソードIDだけが違う番組' ; Old = 'A' ; New = 'A' }
		@{ Name = '履歴に同じ名前がない番組' ; Old = '' ; New = 'A' }
		@{ Name = '切り詰めていない短い名前の番組' ; Old = '短い' ; New = '短い' }
	) {
		$titles = @{ 'A' = $script:rnTitleA ; '短い' = '短い題名' }
		if ($Old) { Add-RnHistory (New-RnInfo -Id 'epaaaaaaa1' -Title $titles[$Old]) ; if ($Old -eq '短い') { $script:rnHistory[0].title = '別の題名' } }
		$info = New-RnInfo -Id 'epbbbbbbb2' -Title $titles[$New]
		$before = $info.fileName
		Resolve-VideoFileNameConflict -VideoInfo $info
		$info.fileName | Should -BeExactly $before
	}
}
