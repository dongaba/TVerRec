Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	. (Join-Path $PSScriptRoot 'tverrec_functions.TestSetup.ps1')
}

AfterAll {
	if ($script:cleanupUserSetting) { Remove-Item -LiteralPath $script:userSettingPath -ErrorAction SilentlyContinue }
}

#----------------------------------------------------------------------
# ダウンロード済み・リスト登録済みの番組の除外
#----------------------------------------------------------------------
Describe 'ダウンロード済み・リスト登録済みの番組の除外' {
	BeforeAll {
		$script:matchSaved = @{}
		foreach ($n in 'listFilePath', 'listLockFilePath', 'histFilePath', 'histLockFilePath', 'redownloadWhenSubtitleAdded') {
			$script:matchSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		$script:matchListHeader = '"episodeID","seriesName"'
		$script:matchHistHeader = '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated","subtitle"'
		function script:Get-TestMatchHistRow { Param ([String]$Id) return ('"https://tver.jp/episodes/{0}"' -f $Id) + (',""' * 7) + ',"2026-01-01 00:00:00"' + (',""' * 3) + ',"1",""' }
	}
	AfterAll {
		foreach ($n in $script:matchSaved.Keys) {
			if ('__unset__' -eq $script:matchSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:matchSaved[$n] }
		}
	}
	BeforeEach {
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		$script:redownloadWhenSubtitleAdded = $false
		$script:matchTestDir = Join-Path $TestDrive ('match{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:matchTestDir -Force | Out-Null
		$script:listFilePath = Join-Path $script:matchTestDir 'list.csv'
		$script:listLockFilePath = Join-Path $script:matchTestDir 'list.lock'
		$script:histFilePath = Join-Path $script:matchTestDir 'history.csv'
		$script:histLockFilePath = Join-Path $script:matchTestDir 'history.lock'
		Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @($script:matchListHeader, '"epAAAAAAAA","s1"', '"#epBBBBBBBB","s2"')
	}

	Context 'Invoke-ListMatchCheck' {
		It 'ダウンロードリストにない番組だけを返し、登録済みの件数を数える(#で始まる対象外の番組も登録済みとして扱う)' {
			$videoLinks, $processedCount = Invoke-ListMatchCheck -resultLinks @('epAAAAAAAA', 'epBBBBBBBB', 'epNEW00001')
			@($videoLinks) | Should -Be @('epNEW00001')
			$processedCount | Should -Be 2
		}
		It 'すべてが未登録なら、すべて返し、件数は0' {
			$videoLinks, $processedCount = Invoke-ListMatchCheck -resultLinks @('epNEW00001', 'epNEW00002')
			@($videoLinks) | Should -Be @('epNEW00001', 'epNEW00002')
			$processedCount | Should -Be 0
		}
		It 'すべてが登録済みなら、何も返さず、件数だけ数える' {
			$videoLinks, $processedCount = Invoke-ListMatchCheck -resultLinks @('epAAAAAAAA', 'epBBBBBBBB')
			@($videoLinks).Count | Should -Be 0
			$processedCount | Should -Be 2
		}
		It 'ダウンロード履歴は見ない(履歴にあってもリストになければ未登録として返す)' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:matchHistHeader, (Get-TestMatchHistRow 'epHIST00001'))
			$videoLinks, $processedCount = Invoke-ListMatchCheck -resultLinks @('epHIST00001')
			@($videoLinks) | Should -Be @('epHIST00001')
			$processedCount | Should -Be 0
		}
		It 'ダウンロードリストが1件だけでも動作する' {
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @($script:matchListHeader, '"epAAAAAAAA","s1"')
			$videoLinks, $processedCount = Invoke-ListMatchCheck -resultLinks @('epAAAAAAAA', 'epNEW00001')
			@($videoLinks) | Should -Be @('epNEW00001')
			$processedCount | Should -Be 1
		}
	}

	Context 'Invoke-HistoryAndListMatchCheck' {
		It 'ダウンロードリストにもダウンロード履歴にもない番組だけを返す' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:matchHistHeader, (Get-TestMatchHistRow 'epHIST00001'), (Get-TestMatchHistRow 'epHIST00002'))
			$videoLinks, $processedCount = Invoke-HistoryAndListMatchCheck -resultLinks @('epAAAAAAAA', 'epBBBBBBBB', 'epHIST00001', 'epHIST00002', 'epNEW00001')
			@($videoLinks) | Should -Be @('epNEW00001')
			$processedCount | Should -Be 4
		}
		It 'ダウンロード履歴が1件だけでも動作する' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:matchHistHeader, (Get-TestMatchHistRow 'epHIST00001'))
			$videoLinks, $processedCount = Invoke-HistoryAndListMatchCheck -resultLinks @('epHIST00001', 'epNEW00001')
			@($videoLinks) | Should -Be @('epNEW00001')
			$processedCount | Should -Be 1
		}
		It 'ダウンロード履歴が空でも、ダウンロードリストだけで判定できる' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:matchHistHeader)
			$videoLinks, $processedCount = Invoke-HistoryAndListMatchCheck -resultLinks @('epAAAAAAAA', 'epNEW00001')
			@($videoLinks) | Should -Be @('epNEW00001')
			$processedCount | Should -Be 1
		}
		It '大文字小文字を区別しない(リスト・履歴とも)' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:matchHistHeader, (Get-TestMatchHistRow 'epHIST00001'))
			$videoLinks, $processedCount = Invoke-HistoryAndListMatchCheck -resultLinks @('EPAAAAAAAA', 'ephist00001', 'epNEW00001')
			@($videoLinks) | Should -Be @('epNEW00001')
			$processedCount | Should -Be 2
		}
	}

	Context '履歴キャッシュあり(リスト作成)' {
		BeforeEach {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:matchHistHeader, (Get-TestMatchHistRow 'epHIST00001'))
			$script:histCacheStamp = Get-HistoryFileStamp
			$script:histCache = @(Get-LatestHistory)
		}
		AfterEach { Remove-Variable -Name histCache, histCacheStamp, histIdSet -Scope Script -ErrorAction SilentlyContinue }
		It 'キャッシュなしと同じ結果を返す' {
			$links, $count = Invoke-HistoryAndListMatchCheck -resultLinks @('epAAAAAAAA', 'epBBBBBBBB', 'epHIST00001', 'epNEW00001')
			@($links) | Should -Be @('epNEW00001')
			$count | Should -Be 3
		}
		It '履歴ファイルを読み直さず、ダウンロード済みIDのHashSetを使い回す' {
			Mock Get-LatestHistory { throw 'should not be called' }
			Invoke-HistoryAndListMatchCheck -resultLinks @('epNEW00001') | Out-Null
			$first = $script:histIdSet
			($first -is [System.Collections.Generic.HashSet[String]]) | Should -BeTrue
			Invoke-HistoryAndListMatchCheck -resultLinks @('epNEW00002') | Out-Null
			[Object]::ReferenceEquals($first, $script:histIdSet) | Should -BeTrue
			Should -Invoke Get-LatestHistory -Times 0 -Exactly
		}
		It '他の処理が履歴ファイルに追記したら、読み直して判定に反映する' {
			Invoke-HistoryAndListMatchCheck -resultLinks @('epNEW00001') | Out-Null
			# * 更新日時の精度が粗くても検知できるよう、サイズも変わる追記で確認する
			Add-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value (Get-TestMatchHistRow 'epNEW00001')
			$links, $count = Invoke-HistoryAndListMatchCheck -resultLinks @('epNEW00001')
			@($links).Count | Should -Be 0
			$count | Should -Be 1
		}
		It 'ダウンロードリストはキャッシュせず、追加された番組をすぐに登録済みとして扱う' {
			Invoke-HistoryAndListMatchCheck -resultLinks @('epNEW00001') | Out-Null
			Add-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value '"epNEW00001","s3"'
			$links, $count = Invoke-HistoryAndListMatchCheck -resultLinks @('epNEW00001')
			@($links).Count | Should -Be 0
			$count | Should -Be 1
		}
	}

	Context 'Select-UnregisteredEpisodeID' {
		BeforeAll {
			function script:New-TestIdSet { Param ([String[]]$Ids) $set = [System.Collections.Generic.HashSet[String]]::new([System.StringComparer]::OrdinalIgnoreCase) ; foreach ($id in $Ids) { $set.Add($id) | Out-Null } ; return , $set }
		}
		It 'いずれかの集合に含まれる番組を除き、元の順序のまま返す' {
			$links, $count = Select-UnregisteredEpisodeID -EpisodeLinks @('ep3', 'ep1', 'ep4', 'ep2') -IdSets @((New-TestIdSet 'ep1'), (New-TestIdSet 'ep2'))
			@($links) | Should -Be @('ep3', 'ep4')
			$count | Should -Be 2
		}
		It '両方の集合に含まれる番組も1件として数える' {
			$links, $count = Select-UnregisteredEpisodeID -EpisodeLinks @('ep1') -IdSets @((New-TestIdSet 'ep1'), (New-TestIdSet 'ep1'))
			@($links).Count | Should -Be 0
			$count | Should -Be 1
		}
		It '空の集合や空のリストでも動作する' {
			$links, $count = Select-UnregisteredEpisodeID -EpisodeLinks @('ep1') -IdSets @((New-TestIdSet @()))
			@($links) | Should -Be @('ep1')
			$count | Should -Be 0
			$links, $count = Select-UnregisteredEpisodeID -EpisodeLinks @() -IdSets @((New-TestIdSet 'ep1'))
			@($links).Count | Should -Be 0
			$count | Should -Be 0
		}
	}
}

Describe 'Get-VideoCountMessage' {
	BeforeAll {
		$script:savedMsg = $script:msg
		$script:msg = [PSCustomObject]@{ VideoCountWhenZero = 'Z{0}/{1}' ; VideoCountNonZero = 'N{0}/{1}' ; VideoCountWithRecheck = 'R{0}/{1}/{2}' }
	}
	AfterAll { $script:msg = $script:savedMsg }
	AfterEach { Remove-Variable -Name histCache, histIndex, histIdSet, histCacheStamp -Scope Script -ErrorAction SilentlyContinue }
	It '字幕の再確認の対象があれば新規と分けて表示する' {
		Mock Test-SubtitleTrackingEnabled { $true }
		$script:histCache = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a' ; subtitle = '0' })
		Get-VideoCountMessage -EpisodeIDs @('ep_a', 'ep_b') -ProcessedCount 5 | Should -Be 'R1/1/5'
	}
	It '再確認の対象がなければ従来の表示' {
		Mock Test-SubtitleTrackingEnabled { $true }
		$script:histCache = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a' ; subtitle = '1' })
		Get-VideoCountMessage -EpisodeIDs @('ep_a') -ProcessedCount 2 | Should -Be 'N1/2'
		Get-VideoCountMessage -EpisodeIDs @() -ProcessedCount 2 | Should -Be 'Z0/2'
	}
}

#----------------------------------------------------------------------
# キーワードリストから番組を集める
#----------------------------------------------------------------------
#----------------------------------------------------------------------
# キーワードとジャンルの組み合わせ
#----------------------------------------------------------------------
Describe 'Split-KeywordGenre' {
	It 'キーワード<Line>を、キーワードと、ジャンルの条件に分けること' -ForEach @(
		@{ Line = '刑事' ; Keyword = '刑事' ; Include = '' ; Exclude = '' }
		@{ Line = '刑事 genre:ドラマ #コメント genre:アニメ' ; Keyword = '刑事 #コメント genre:アニメ' ; Include = 'ドラマ' ; Exclude = '' }
		@{ Line = "刑事`tgenre:ドラマ -genre:報道" ; Keyword = '刑事' ; Include = 'ドラマ' ; Exclude = '報道' }
		@{ Line = 'tag/detective　GENRE：ドラマ、アニメ／ヒーロー' ; Keyword = 'tag/detective' ; Include = 'ドラマ,アニメ,ヒーロー' ; Exclude = '' }
		@{ Line = '刑事 -genre:ニュース,バラエティー' ; Keyword = '刑事' ; Include = '' ; Exclude = '報道,バラエティ' }
		@{ Line = '刑事 genre:drama genre:特撮' ; Keyword = '刑事' ; Include = 'drama,ヒーロー' ; Exclude = '' }
		@{ Line = 'mygenre:ドラマ' ; Keyword = 'mygenre:ドラマ' ; Include = '' ; Exclude = '' }
		@{ Line = '刑事 genre:' ; Keyword = '刑事' ; Include = '' ; Exclude = '' }
	) {
		$result = Split-KeywordGenre -Keyword $Line
		$result.Keyword | Should -BeExactly $Keyword
		$result.Include -join ',' | Should -BeExactly $Include
		$result.Exclude -join ',' | Should -BeExactly $Exclude
	}
	It '保存先<Destination>を取り出し、キーワードから除くこと(<Line>)' -ForEach @(
		@{ Line = 'tag/anime to:アニメ #コメント to:x' ; Keyword = 'tag/anime #コメント to:x' ; Destination = 'アニメ' }
		@{ Line = '刑事 TO：家族用 genre:ドラマ' ; Keyword = '刑事' ; Destination = '家族用' }
		@{ Line = '刑事 genre:ドラマ to:' ; Keyword = '刑事' ; Destination = '' }
		@{ Line = 'goto:アニメ' ; Keyword = 'goto:アニメ' ; Destination = '' }
	) {
		$result = Split-KeywordGenre -Keyword $Line
		$result.Keyword | Should -BeExactly $Keyword
		$result.Destination | Should -BeExactly $Destination
	}
	It 'TVerにないジャンルの名前を書いた行では、使える名前を警告すること' {
		Split-KeywordGenre -Keyword '刑事 genre:ドラマア -genre:その他' -WarningVariable warnings 3>$null | Out-Null
		@($warnings).Count | Should -Be 1
		$warnings[0].Message | Should -Match 'ドラマア.*ドラマ.*バラエティ'
	}
}

Describe 'Select-EpisodeByGenre' {
	BeforeAll {
		function Request-VideoInfoBatch { Param ($EpisodeIDs) }
		function Format-GenreText { Param ($Genre) $Genre }
		function Get-JsonProperty { Param ($InputObject, $Path) foreach ($name in $Path) { if ($null -eq $InputObject) { return } ; $InputObject = $InputObject.$name } ; $InputObject }
	}
	BeforeEach {
		$script:genreFilePath = Join-Path $TestDrive ('{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:genreLockFilePath = Join-Path $TestDrive 'genre.lock'
		$script:seriesGenreSaved = $null
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		$script:episodeSeriesMap = @{ ep1 = 'srDrama' ; ep2 = 'srDrama' ; ep3 = 'srNews' }
		$script:videoInfoPrefetch = @{}
		$script:sgInfo = @{ ep1 = 'srDrama', 'drama／ドラマ' ; ep2 = 'srDrama', 'drama／ドラマ' ; ep3 = 'srNews', 'news_documentary／報道／ドキュメンタリー' ; ep4 = 'srAnime', 'anime／アニメ／ヒーロー' ; ep5 = 'srNone', '' }
		Mock Request-VideoInfoBatch {
			foreach ($id in $EpisodeIDs) {
				if ($script:sgInfo.ContainsKey($id)) { $script:videoInfoPrefetch[$id] = [PSCustomObject]@{ episode = [PSCustomObject]@{ genres = $script:sgInfo[$id][1] } ; series = [PSCustomObject]@{ id = $script:sgInfo[$id][0] } } }
			}
		}
	}
	AfterEach { $script:genreFilePath = '' ; $script:episodeSeriesMap = $null ; $script:videoInfoPrefetch = $null ; $script:seriesGenreSaved = $null }
	It '指定したジャンルの番組だけを、元の並びで残すこと' {
		$result = Select-EpisodeByGenre -EpisodeID 'ep4', 'ep3', 'ep2', 'ep1' -Include 'ドラマ', 'ANIME'
		$result.EpisodeID | Should -Be @('ep4', 'ep2', 'ep1')
		$result.Excluded | Should -Be 1
		$result.Unknown | Should -Be 0
	}
	It '除くジャンルの番組を除くこと' {
		(Select-EpisodeByGenre -EpisodeID 'ep1', 'ep3', 'ep4' -Exclude '報道').EpisodeID | Should -Be @('ep1', 'ep4')
		(Select-EpisodeByGenre -EpisodeID 'ep1', 'ep3', 'ep4' -Include 'ドラマ', '報道' -Exclude 'ドキュメンタリー').EpisodeID | Should -Be @('ep1')
	}
	It '同じシリーズの番組は1つだけ調べ、結果を記録して次からは調べないこと' {
		Select-EpisodeByGenre -EpisodeID 'ep1', 'ep2', 'ep3' -Include 'ドラマ' | Out-Null
		Should -Invoke Request-VideoInfoBatch -Times 1 -Exactly -ParameterFilter { ($EpisodeIDs -join ',') -eq 'ep1,ep3' }
		(Import-Csv -LiteralPath $script:genreFilePath).seriesID | Should -Be @('srDrama', 'srNews')
		$script:seriesGenreSaved = $null
		Select-EpisodeByGenre -EpisodeID 'ep2', 'ep3' -Include 'ドラマ' | Out-Null
		Should -Invoke Request-VideoInfoBatch -Times 1 -Exactly
	}
	It 'ジャンルを取得できなかった番組は、除いた数とは別に数えること' {
		$result = Select-EpisodeByGenre -EpisodeID 'ep1', 'epFail' -Exclude '報道'
		$result.EpisodeID | Should -Be @('ep1')
		$result.Excluded | Should -Be 0
		$result.Unknown | Should -Be 1
	}
	It 'ジャンルのない番組は、指定したジャンルには合わず、除くジャンルにも合わないものとして扱うこと' {
		(Select-EpisodeByGenre -EpisodeID 'ep5' -Include 'ドラマ').EpisodeID.Count | Should -Be 0
		(Select-EpisodeByGenre -EpisodeID 'ep5' -Exclude 'ドラマ').EpisodeID | Should -Be @('ep5')
	}
	It '20本ずつに分けて調べ、使い終わった番組情報は残さないこと' {
		$script:episodeSeriesMap = $null
		$ids = @(1..45 | ForEach-Object { 'ep{0}' -f (100 + $_) })
		foreach ($id in $ids) { $script:sgInfo[$id] = "sr$id", 'drama／ドラマ' }
		(Select-EpisodeByGenre -EpisodeID $ids -Include 'ドラマ').EpisodeID.Count | Should -Be 45
		Should -Invoke Request-VideoInfoBatch -Times 3 -Exactly
		$script:videoInfoPrefetch.Count | Should -Be 0
	}
}

Describe 'Add-EpisodeFromKeyword' {
	# TVerの関数(tver_functions.ps1)は、このテストでは読み込まないため、代わりを用意する
	BeforeAll { function Get-VideoLinksFromKeyword { [CmdletBinding()] Param ($keyword) } }
	BeforeEach {
		$script:akIDs = [System.Collections.Generic.HashSet[String]]::new()
		$script:akMap = @{}
		Mock Update-ProgressToast {}
		Mock Get-VideoCountMessage { '{0}/{1}' -f @($EpisodeIDs).Count, $ProcessedCount }
		Mock Get-VideoLinksFromKeyword {
			switch ($keyword) { 'series/a' { return @('ep1', 'ep2', 'ep9') } 'b' { return @('ep2', 'ep3') } default { return @() } }
		}
		Mock Invoke-HistoryMatchCheck { return @(@($resultLinks | Where-Object { $_ -ne 'ep9' }), @($resultLinks | Where-Object { $_ -eq 'ep9' }).Count) }
	}
	It '重複を除いて集め、複数のキーワードで見つかった番組は、最初のキーワードに対応付けること' {
		$output = @(Add-EpisodeFromKeyword -Keyword @('https://tver.jp/series/a #コメント', 'none', 'b') -EpisodeID $script:akIDs -KeywordMap $script:akMap -MatchFunction 'Invoke-HistoryMatchCheck' -ToastGroup 'Bulk')
		@($script:akIDs) | Should -Be @('ep1', 'ep2', 'ep3')
		$script:akMap['ep1'] | Should -Be 'series/a'
		$script:akMap['ep2'] | Should -Be 'series/a'
		$script:akMap['ep3'] | Should -Be 'b'
		@($output | Where-Object { $_ -match '^\d+/\d+$' }) | Should -Be @('2/1', '0/0', '2/0')
		Should -Invoke Invoke-HistoryMatchCheck -Times 2 -Exactly
		Should -Invoke Update-ProgressToast -Times 3 -Exactly -ParameterFilter { $Group -eq 'Bulk' }
	}
	It '指定した関数で、処理済みの番組を除くこと' {
		Mock Invoke-ListMatchCheck { return @(@('ep1'), 2) }
		Add-EpisodeFromKeyword -Keyword @('series/a') -EpisodeID $script:akIDs -KeywordMap $script:akMap -MatchFunction 'Invoke-ListMatchCheck' -ToastGroup 'ListGen' | Out-Null
		@($script:akIDs) | Should -Be @('ep1')
		Should -Invoke Invoke-HistoryMatchCheck -Times 0 -Exactly
	}
	It '番組が見つからなかったキーワードを記録し、見つかったものと、警告が出たものは記録しないこと' {
		Mock Update-MissingKeyword {}
		Mock Get-VideoLinksFromKeyword {
			if ($keyword -eq 'series/a') { return @('ep1') }
			if ($keyword -eq 'series/error') { Write-Warning 'timeout' }
			return @()
		}
		Add-EpisodeFromKeyword -Keyword @('series/a', 'series/gone #終わった番組', 'series/error') -EpisodeID $script:akIDs -KeywordMap $script:akMap -MatchFunction 'Invoke-HistoryMatchCheck' -ToastGroup 'Bulk' 3>$null | Out-Null
		Should -Invoke Update-MissingKeyword -Times 1 -Exactly -ParameterFilter { (($Found -join ',') -eq 'series/a') -and (($Missing -join ',') -eq 'series/gone') }
	}
	It 'ジャンルの条件を外したキーワードで検索し、まだ処理していない番組だけをジャンルで絞り込むこと' {
		Mock Update-MissingKeyword {}
		Mock Select-EpisodeByGenre { return [PSCustomObject]@{ EpisodeID = @('ep2') ; Excluded = 1 ; Unknown = 0 } }
		$output = @(Add-EpisodeFromKeyword -Keyword @('series/a genre:ドラマ -genre:報道 #コメント', 'b') -EpisodeID $script:akIDs -KeywordMap $script:akMap -MatchFunction 'Invoke-HistoryMatchCheck' -ToastGroup 'Bulk')
		@($script:akIDs) | Should -Be @('ep2', 'ep3')
		$script:akMap['ep2'] | Should -Be 'series/a'
		Should -Invoke Select-EpisodeByGenre -Times 1 -Exactly -ParameterFilter { (($EpisodeID -join ',') -eq 'ep1,ep2') -and (($Include -join ',') -eq 'ドラマ') -and (($Exclude -join ',') -eq '報道') }
		Should -Invoke Update-MissingKeyword -Times 1 -Exactly -ParameterFilter { ($Found -join ',') -eq 'series/a,b' }
		@($output | Where-Object { $_ -match '^\d+/\d+$' }) | Should -Be @('1/1', '2/0')
		@($output | Where-Object { $_ -match 'ジャンル.*1本' }).Count | Should -Be 1
	}
	It '番組を指定したキーワードの保存先を、ジャンルなどの保存先より優先すること(<Case>)' -ForEach @(
		@{ Case = '番組に保存先' ; Lines = @('b to:広い', 'series/a to:細かい') ; Expected = 'ep1=細かい,ep2=細かい,ep3=広い' }
		@{ Case = '番組はいつもの場所' ; Lines = @('b to:広い', 'series/a') ; Expected = 'ep3=広い' }
		@{ Case = '番組が先' ; Lines = @('series/a to:細かい', 'b to:広い') ; Expected = 'ep1=細かい,ep2=細かい,ep3=広い' }
		@{ Case = '登録のない名前' ; Lines = @('series/a to:ない', 'b to:広い') ; Expected = 'ep3=広い' }
	) {
		$script:namedSaveDir = '広い={0}wide;細かい={0}narrow' -f $(if ($IsWindows) { 'C:\' } else { '/' })
		$destinations = @{}
		try { Add-EpisodeFromKeyword -Keyword $Lines -EpisodeID $script:akIDs -KeywordMap $script:akMap -DestinationMap $destinations -MatchFunction 'Invoke-HistoryMatchCheck' -ToastGroup 'Bulk' 3>$null | Out-Null }
		finally { $script:namedSaveDir = '' }
		(@($destinations.Keys | Sort-Object).ForEach({ '{0}={1}' -f $_, $destinations[$_] }) -join ',') | Should -BeExactly $Expected
	}
	It 'ジャンルを確認できなかった番組があれば、警告すること' {
		Mock Select-EpisodeByGenre { return [PSCustomObject]@{ EpisodeID = @() ; Excluded = 0 ; Unknown = 2 } }
		Add-EpisodeFromKeyword -Keyword @('series/a genre:ドラマ') -EpisodeID $script:akIDs -KeywordMap $script:akMap -MatchFunction 'Invoke-HistoryMatchCheck' -ToastGroup 'Bulk' -WarningVariable warnings 3>$null | Out-Null
		$script:akIDs.Count | Should -Be 0
		@($warnings | Where-Object { $_.Message -match '2本' }).Count | Should -Be 1
	}
}

Describe 'Update-MissingKeyword' {
	BeforeEach {
		$script:keywordMissingFilePath = Join-Path $TestDrive ('{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:keywordMissingLockFilePath = Join-Path $TestDrive 'keyword.lock'
		Mock Wait-FileLock {}
		Mock Unlock-File {}
	}
	AfterEach { $script:keywordMissingFilePath = '' }
	It '初めて見つからなかった日を残し、見つかったものと、検索しなくなったものは消すこと' {
		Set-Content -LiteralPath $script:keywordMissingFilePath -Encoding UTF8 -Value '"keyword","since"', '"series/a","2026-01-02"', '"series/b","2026-01-03"', '"series/c","2026-01-04"'
		Update-MissingKeyword -Found 'series/b' -Missing 'series/a', 'フリー"ワード', 'mypage/fav'
		$rows = @(Import-Csv -LiteralPath $script:keywordMissingFilePath -Encoding UTF8)
		$rows.keyword | Should -Be @('series/a', 'フリー"ワード')
		$rows[0].since | Should -Be '2026-01-02'
		$rows[1].since | Should -Be ([DateTime]::Now.ToString('yyyy-MM-dd'))
	}
	It '記録するファイルのパスがなければ、何もしないこと' {
		$script:keywordMissingFilePath = ''
		{ Update-MissingKeyword -Found @() -Missing 'a' } | Should -Not -Throw
		Should -Invoke Wait-FileLock -Times 0 -Exactly
	}
}

#----------------------------------------------------------------------
# キーワードに合う番組の数
#----------------------------------------------------------------------
Describe 'Measure-KeywordEpisode' {
	# TVerの関数(tver_functions.ps1)は、このテストでは読み込まないため、代わりを用意する
	BeforeAll {
		function Get-VideoLinksFromKeyword { Param ($Keyword) }
		function Get-TagEpisodeList { Param ($Tag, $KnownCount) }
	}

	It 'タグは、一覧を取得せずに、TVerの示す件数を返すこと' {
		Mock Get-TagEpisodeList { [PSCustomObject]@{ TotalCount = 4020 } } -ParameterFilter { ($Tag -eq 'drama') -and ($KnownCount -eq [Int]::MaxValue) }
		Mock Get-VideoLinksFromKeyword {}
		Measure-KeywordEpisode -Keyword 'tag/drama' | Should -Be 4020
		Should -Invoke Get-VideoLinksFromKeyword -Times 0 -Exactly
	}
	It 'タグの件数が分からなければ、番組を探して数えること' {
		Mock Get-TagEpisodeList { [PSCustomObject]@{ TotalCount = 0 } }
		Mock Get-VideoLinksFromKeyword { 'ep1', 'ep2' }
		Measure-KeywordEpisode -Keyword 'tag/drama' | Should -Be 2
	}
	It '番組がなければ0、問い合わせに失敗したら-1を返すこと' {
		Mock Get-VideoLinksFromKeyword { Write-Warning 'Response status code does not indicate success: 404 (Not Found).' }
		Measure-KeywordEpisode -Keyword 'series/a' | Should -Be 0
		Mock Get-VideoLinksFromKeyword {}
		Measure-KeywordEpisode -Keyword 'series/a' | Should -Be 0
		Mock Get-VideoLinksFromKeyword { Write-Warning '403' }
		Measure-KeywordEpisode -Keyword 'series/a' | Should -Be -1
	}
	It 'ジャンルの条件があれば、合う番組だけを数えること' {
		Mock Get-TagEpisodeList {}
		Mock Get-VideoLinksFromKeyword { 'ep1', 'ep2', 'ep3' } -ParameterFilter { $Keyword -eq 'tag/a' }
		Mock Select-EpisodeByGenre { [PSCustomObject]@{ EpisodeID = @('ep2') ; Excluded = 2 ; Unknown = 0 } } -ParameterFilter { $Include -eq 'ドラマ' }
		Measure-KeywordEpisode -Keyword 'tag/a genre:ドラマ' | Should -Be 1
		Should -Invoke Get-TagEpisodeList -Times 0 -Exactly
		Mock Select-EpisodeByGenre { [PSCustomObject]@{ EpisodeID = @() ; Excluded = 0 ; Unknown = 3 } } -ParameterFilter { $Include -eq 'アニメ' }
		Measure-KeywordEpisode -Keyword 'tag/a genre:アニメ' | Should -Be -1
	}
}

#----------------------------------------------------------------------
# 配信がもうすぐ終わる番組
#----------------------------------------------------------------------
Describe 'Find-ExpiringEpisode' {
	# TVerの関数(tver_functions.ps1)は、このテストでは読み込まないため、代わりを用意する
	BeforeAll {
		function Get-VideoLinksFromKeyword { Param ($keyword) }
		function Request-VideoInfoBatch { Param ($EpisodeIDs) }
		function Get-VideoInfo { Param ($EpisodeID) }
		function Clear-VideoInfoPrefetch { }
		function Get-JsonProperty { Param ($InputObject, $Path) $InputObject }
	}
	BeforeEach {
		$now = [DateTimeOffset]::UtcNow
		$script:videoEndAtMap = @{ epFar = $now.AddDays(30).ToUnixTimeSeconds() ; epSoon = $now.AddDays(2).ToUnixTimeSeconds() ; epSaved = $now.AddDays(1).ToUnixTimeSeconds() ; epPast = $now.AddDays(-1).ToUnixTimeSeconds() ; epIgnored = $now.AddDays(3).ToUnixTimeSeconds() }
		$script:videoInfoPrefetch = @{ epUnknown = $now.AddDays(1).ToUnixTimeSeconds() }
		Mock Read-KeywordList { 'series/a # コメント', 'series/b' }
		Mock Get-VideoLinksFromKeyword { if ($keyword -eq 'series/a') { 'epFar', 'epSoon', 'epSaved' } else { 'epSoon', 'epPast', 'epIgnored', 'epUnknown' } }
		Mock Request-VideoInfoBatch {}
		Mock Clear-VideoInfoPrefetch {}
		Mock Get-LatestHistory { [PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/epSaved' } }
		Mock Read-IgnoreList { 'いらない' }
		Mock Format-VideoFileInfo { $args[0] | Out-Null }
		Mock Get-VideoInfo { [PSCustomObject]@{ seriesName = $(if ($EpisodeID -eq 'epIgnored') { 'いらない番組' } else { '番組' }) ; episodeName = $EpisodeID ; mediaName = 'TBS' ; fileName = 'x.mp4' } }
	}

	It '期限内で、まだ保存していない番組だけを、終わる順に返し、対象外リストに合うものには印を付けること' {
		$result = Find-ExpiringEpisode -Days 14
		$result.Episodes.EpisodeID | Should -Be @('epUnknown', 'epSoon', 'epIgnored')
		$result.Episodes.Ignored | Should -Be @($false, $false, $true)
		# 2つのキーワードに合う番組は、最初のキーワードにする
		$result.Episodes[1].Keyword | Should -Be 'series/a'
	}
	It '本編ではない番組を保存しない設定なら、予告などにも印を付けること' {
		Mock Get-VideoInfo { [PSCustomObject]@{ seriesName = '番組' ; episodeName = $(if ($EpisodeID -eq 'epSoon') { '【予告】第1話' } else { '第1話' }) ; mediaName = 'TBS' ; fileName = 'x.mp4' } }
		$saved = Get-Variable -Name skipNonMainEpisode -Scope Script -ValueOnly -ErrorAction Ignore
		try {
			$script:skipNonMainEpisode = $true
			(Find-ExpiringEpisode -Days 14).Episodes.Where({ $_.Ignored }).EpisodeID | Should -Be 'epSoon'
			$script:skipNonMainEpisode = 'trailer'
			(Find-ExpiringEpisode -Days 14).Episodes.Where({ $_.Ignored }).EpisodeID | Should -Be 'epSoon'
			$script:skipNonMainEpisode = 'audiodesc'
			(Find-ExpiringEpisode -Days 14).Episodes.Where({ $_.Ignored }).Count | Should -Be 0
			$script:skipNonMainEpisode = $false
			(Find-ExpiringEpisode -Days 14).Episodes.Where({ $_.Ignored }).Count | Should -Be 0
		} finally { $script:skipNonMainEpisode = $saved }
	}
	It 'キーワードにジャンルの条件があれば、合う番組だけを返すこと' {
		Mock Read-KeywordList { 'series/a genre:ドラマ # コメント' }
		Mock Select-EpisodeByGenre { return [PSCustomObject]@{ EpisodeID = @($EpisodeID | Where-Object { $_ -ne 'epFar' }) ; Excluded = 1 ; Unknown = 0 } }
		(Find-ExpiringEpisode -Days 60).Episodes.EpisodeID | Should -Be @('epSoon')
		# 保存してある番組は、ジャンルを調べない
		Should -Invoke Select-EpisodeByGenre -Times 1 -Exactly -ParameterFilter { (($EpisodeID -join ',') -eq 'epFar,epSoon') -and ($Include -eq 'ドラマ') }
	}
	It '終わる日時の分からない番組が多くても、もうすぐ終わると分かっている番組を落とさないこと' {
		Mock Read-KeywordList { 'tag/drama' }
		Mock Get-VideoLinksFromKeyword { @(1..400 | ForEach-Object { "epNone$_" }) + 'epSoon' }
		$script:videoInfoPrefetch = @{}
		(Find-ExpiringEpisode -Days 14).Episodes.EpisodeID | Should -Be @('epSoon')
	}
	It '合う番組がなければ、空の一覧を返すこと' {
		Mock Get-VideoLinksFromKeyword {}
		(Find-ExpiringEpisode -Days 14).Episodes.Count | Should -Be 0
	}
}
