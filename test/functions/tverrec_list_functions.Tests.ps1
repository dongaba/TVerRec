Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	. (Join-Path $PSScriptRoot 'tverrec_functions.TestSetup.ps1')
}

AfterAll {
	if ($script:cleanupUserSetting) { Remove-Item -LiteralPath $script:userSettingPath -ErrorAction SilentlyContinue }
}

#----------------------------------------------------------------------
# ダウンロードリストへの追加
#----------------------------------------------------------------------
Describe 'ダウンロードリストの保存先' {
	BeforeEach {
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		$script:listFilePath = Join-Path $TestDrive ('{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:listLockFilePath = Join-Path $TestDrive 'dest_list.lock'
		$script:namedSaveDir = 'アニメ={0}anime' -f $(if ($IsWindows) { 'C:\' } else { '/' })
	}
	AfterAll { $script:namedSaveDir = '' }
	It '保存先の列がないリストに、番組を残したまま列を足すこと' {
		Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value 'episodeID,keyword', 'ep1,"a,b"'
		Add-ListDestinationColumn
		Add-ListDestinationColumn
		$records = @(Import-Csv -LiteralPath $script:listFilePath)
		$records.Count | Should -Be 1
		$records[0].keyword | Should -BeExactly 'a,b'
		$records[0].PSObject.Properties.Name | Should -Be @('episodeID', 'keyword', 'destination')
	}
	It '見出しだけのリストにも、列を足すこと' {
		Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value 'episodeID,keyword'
		Add-ListDestinationColumn
		(Get-Content -LiteralPath $script:listFilePath -Raw).Trim() | Should -BeExactly 'episodeID,keyword,destination'
	}
	It '登録した保存先だけを返し、対象外の番組を除き、登録のない名前は警告すること' {
		Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value 'episodeID,destination', 'ep1,アニメ', 'ep2,', '#ep3,アニメ', 'ep4,ない', 'ep5,ない'
		$destinations = Get-ListDestination -WarningVariable warnings 3>$null
		@($destinations.Keys) | Should -Be @('ep1')
		$destinations['ep1'] | Should -BeExactly 'アニメ'
		@($warnings).Count | Should -Be 1
	}
	It '列のない古いリストでは、空を返すこと' {
		Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value 'episodeID,keyword', 'ep1,a'
		(Get-ListDestination).Count | Should -Be 0
	}
}

Describe 'Update-VideoList' {
	BeforeAll {
		$script:ulSaved = @{}
		foreach ($n in 'listFilePath', 'listLockFilePath', 'extractDescTextToList') {
			$script:ulSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		# Get-VideoInfoとShow-VideoInfoはtver_functions.ps1にあり、このテストでは読み込まないため、Mockできるようにスタブを用意する
		if (-not (Get-Command Get-VideoInfo -ErrorAction Ignore)) { function script:Get-VideoInfo { Param ($episodeID) } }
		if (-not (Get-Command Show-VideoInfo -ErrorAction Ignore)) { function script:Show-VideoInfo { Param ($videoInfo) } }
		function script:New-TestListVideoInfo {
			Param ([String]$Id = 'epLIST0001')
			[PSCustomObject]@{
				seriesName = 'テスト番組' ; seriesID = 'sr1' ; seriesPageURL = 'https://tver.jp/series/sr1'
				seasonName = '' ; seasonID = 'ss1' ; episodeNum = '03' ; episodeName = '第3話'
				episodeID = $Id ; episodePageURL = "https://tver.jp/episodes/$Id"
				mediaName = 'テスト局' ; providerName = 'テスト提供' ; broadcastDate = '2026年10月24日放送' ; endTime = '2026/11/01 00:00'
				descriptionText = '説明文です'
			}
		}
	}
	AfterAll {
		foreach ($n in $script:ulSaved.Keys) {
			if ('__unset__' -eq $script:ulSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:ulSaved[$n] }
		}
	}
	BeforeEach {
		Mock Invoke-StatisticsCheck {}
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Write-Warning {}
		Mock Update-IgnoreList {}
		Mock Read-IgnoreList { @() }
		Mock Get-VideoInfo { New-TestListVideoInfo }
		$script:ulDir = Join-Path $TestDrive ('ul{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:ulDir -Force | Out-Null
		$script:listFilePath = Join-Path $script:ulDir 'list.csv'
		$script:listLockFilePath = Join-Path $script:ulDir 'list.lock'
		$script:extractDescTextToList = $false
	}
	It '対象外ではない番組は、キーワードを付けてダウンロードリストに追加すること' {
		Update-VideoList -keyword 'tag/drama' -episodeID 'epLIST0001' | Out-Null
		$rows = @(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8)
		$rows.Count | Should -Be 1
		$rows[0].episodeID | Should -Be 'epLIST0001'
		$rows[0].seriesName | Should -Be 'テスト番組'
		$rows[0].episodeName | Should -Be '第3話'
		$rows[0].keyword | Should -Be 'tag/drama'
		$rows[0].ignoreWord | Should -Be ''
		Should -Invoke Update-IgnoreList -Times 0 -Exactly
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '呼ぶたびに追記され、ヘッダーは1回だけになること' {
		Mock Get-VideoInfo { New-TestListVideoInfo $episodeID }
		Update-VideoList -keyword 'k' -episodeID 'epLIST0001' | Out-Null
		Update-VideoList -keyword 'k' -episodeID 'epLIST0002' | Out-Null
		$rows = @(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8)
		$rows.episodeID | Should -Be @('epLIST0001', 'epLIST0002')
		@(Get-Content -LiteralPath $script:listFilePath).Count | Should -Be 3
	}
	It 'ダウンロード対象外に合致する番組は、エピソードIDの先頭に#を付け、合致した語を記録し、無視リストを更新すること' {
		Mock Read-IgnoreList { @('テスト番組') }
		Update-VideoList -keyword 'k' -episodeID 'epLIST0001' 3>$null | Out-Null
		$rows = @(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8)
		$rows.Count | Should -Be 1
		$rows[0].episodeID | Should -Be '#epLIST0001'
		$rows[0].ignoreWord | Should -Be 'テスト番組'
		Should -Invoke Update-IgnoreList -Times 1 -Exactly -ParameterFilter { $ignoreTitle -eq 'テスト番組' }
		Should -Invoke Write-Warning -Times 1 -Exactly
	}
	It '本編だけをダウンロードする設定では、予告を対象外にして、理由を記録すること' {
		Mock Get-VideoInfo { $info = New-TestListVideoInfo ; $info.episodeName = '【予告】第3話' ; $info }
		Update-VideoList -Keyword 'k' -EpisodeID 'epLIST0001' | Out-Null
		$script:skipNonMainEpisode = $true
		try { Update-VideoList -Keyword 'k' -EpisodeID 'epLIST0001' 3>$null | Out-Null } finally { $script:skipNonMainEpisode = $false }
		$rows = @(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8)
		$rows.episodeID | Should -Be @('epLIST0001', '#epLIST0001')
		$rows.ignoreWord | Should -Be @('', '【予告】')
	}
	It '除外する種類を選んだときは、選んでいない種類を対象外にしないこと' {
		Mock Get-VideoInfo { $info = New-TestListVideoInfo ; $info.episodeName = '【予告】第3話' ; $info }
		$script:skipNonMainEpisode = 'audiodesc,sign'
		try { Update-VideoList -Keyword 'k' -EpisodeID 'epLIST0001' 3>$null | Out-Null } finally { $script:skipNonMainEpisode = $false }
		$script:skipNonMainEpisode = 'trailer'
		try { Update-VideoList -Keyword 'k' -EpisodeID 'epLIST0001' 3>$null | Out-Null } finally { $script:skipNonMainEpisode = $false }
		@(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8).episodeID | Should -Be @('epLIST0001', '#epLIST0001')
	}
	It '再配信された同じ話を飛ばす設定では、保存済みの話の再配信を対象外にして、理由を記録すること' {
		Mock Find-SavedBroadcast { [PSCustomObject]@{ episodeID = 'epOld' ; title = '第3話' ; broadcastDate = '2026年07月01日' } }
		Update-VideoList -Keyword 'k' -EpisodeID 'epLIST0001' | Out-Null
		$script:skipRebroadcastEpisode = $true
		try { Update-VideoList -Keyword 'k' -EpisodeID 'epLIST0001' 3>$null | Out-Null } finally { $script:skipRebroadcastEpisode = $false }
		$rows = @(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8)
		$rows.episodeID | Should -Be @('epLIST0001', '#epLIST0001')
		$rows[1].ignoreWord | Should -Be $script:msg.RebroadcastTag
	}
	It 'エピソード名だけに合致する場合も対象外として扱うこと' {
		Mock Read-IgnoreList { @('第3話') }
		Update-VideoList -keyword 'k' -episodeID 'epLIST0001' 3>$null | Out-Null
		(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8)[0].episodeID | Should -Be '#epLIST0001'
	}
	It '空の行や合致しない語は無視し、対象外にしないこと' {
		Mock Read-IgnoreList { @('', '別の番組') }
		Update-VideoList -keyword 'k' -episodeID 'epLIST0001' | Out-Null
		(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8)[0].episodeID | Should -Be 'epLIST0001'
		Should -Invoke Update-IgnoreList -Times 0 -Exactly
	}
	It '説明文の出力が有効なら、説明文もリストに含めること' {
		$script:extractDescTextToList = $true
		Update-VideoList -keyword 'k' -episodeID 'epLIST0001' | Out-Null
		(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8)[0].descriptionText | Should -Be '説明文です'
	}
	It '番組情報が取得できなかったときは警告を出し、リストに追加しないこと' {
		Mock Get-VideoInfo { $null }
		Update-VideoList -keyword 'k' -episodeID 'epLIST0001' | Out-Null
		Test-Path -LiteralPath $script:listFilePath | Should -BeFalse
		Should -Invoke Write-Warning -Times 1 -Exactly
		Should -Invoke Wait-FileLock -Times 0 -Exactly
	}
	It 'リストへの書き込みに失敗したときは警告を出し、例外にせず、ロックも解放すること' {
		Mock Export-Csv { throw 'disk full' }
		{ Update-VideoList -keyword 'k' -episodeID 'epLIST0001' | Out-Null } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 1 -Exactly
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
	It '-WhatIfではリストに追加しないこと' {
		Update-VideoList -keyword 'k' -episodeID 'epLIST0001' -WhatIf | Out-Null
		Test-Path -LiteralPath $script:listFilePath | Should -BeFalse
	}
	It 'リストファイルのロックを取得して、処理後に解放すること' {
		Update-VideoList -keyword 'k' -episodeID 'epLIST0001' | Out-Null
		Should -Invoke Wait-FileLock -Times 1 -Exactly
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
	Context '無視リストのキャッシュあり(リスト作成)' {
		AfterEach { Remove-Variable -Name ignoreCache -Scope Script -ErrorAction SilentlyContinue }
		It '無視リストのファイルを読まず、キャッシュで対象外を判定すること' {
			Mock Get-VideoInfo { New-TestListVideoInfo $episodeID }
			$script:ignoreCache = @('テスト番組')
			Update-VideoList -keyword 'k' -episodeID 'epLIST0001' 3>$null | Out-Null
			Update-VideoList -keyword 'k' -episodeID 'epLIST0002' 3>$null | Out-Null
			@(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8).episodeID | Should -Be @('#epLIST0001', '#epLIST0002')
			Should -Invoke Read-IgnoreList -Times 0 -Exactly
		}
		It 'キャッシュが空なら、ファイルを読まずにすべてリストに追加すること' {
			Mock Read-IgnoreList { @('テスト番組') }
			$script:ignoreCache = @()
			Update-VideoList -keyword 'k' -episodeID 'epLIST0001' | Out-Null
			(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8)[0].episodeID | Should -Be 'epLIST0001'
			Should -Invoke Read-IgnoreList -Times 0 -Exactly
		}
	}
}

#----------------------------------------------------------------------
# ダウンロードリスト・キーワードリストの読み込み
#----------------------------------------------------------------------
Describe 'ダウンロードリストとキーワードリスト' {
	BeforeAll {
		$script:listSaved = @{}
		foreach ($n in 'listFilePath', 'listLockFilePath', 'keywordFilePath', 'extractDescTextToList') {
			$script:listSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		$script:listHeader = '"seriesName","seriesID","seriesPageURL","seasonName","seasonID","episodeNo","episodeName","episodeID","episodePageURL","media","provider","broadcastDate","endTime","keyword","ignoreWord","descriptionText","destination"'
		function script:Get-TestListRow { Param ([String]$Id) return '"s"' + (',""' * 6) + (',"{0}"' -f $Id) + (',""' * 8) }
	}
	AfterAll {
		foreach ($n in $script:listSaved.Keys) {
			if ('__unset__' -eq $script:listSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:listSaved[$n] }
		}
	}
	BeforeEach {
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		$script:listTestDir = Join-Path $TestDrive ('list{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:listTestDir -Force | Out-Null
		$script:listFilePath = Join-Path $script:listTestDir 'list.csv'
		$script:listLockFilePath = Join-Path $script:listTestDir 'list.lock'
		$script:keywordFilePath = Join-Path $script:listTestDir 'keyword.conf'
	}

	Context 'Read-DownloadList' {
		It 'ダウンロードリストのレコードを返す' {
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @($script:listHeader, (Get-TestListRow 'epAAAAAAAA'), (Get-TestListRow '#epBBBBBBBB'))
			$rows = @(Read-DownloadList)
			$rows.Count | Should -Be 2
			$rows.episodeID | Should -Be @('epAAAAAAAA', '#epBBBBBBBB')
		}
		It 'ファイルがない場合は例外にして、ロックを解除する' {
			{ Read-DownloadList } | Should -Throw
			Should -Invoke Unlock-File -Times 1 -Exactly
		}
	}

	Context 'Get-LinkFromDownloadList' {
		It '#で始まるダウンロード対象外を除き、エピソードIDだけを返す' {
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @($script:listHeader, (Get-TestListRow 'epAAAAAAAA'), (Get-TestListRow '#epBBBBBBBB'), (Get-TestListRow 'epCCCCCCCC'))
			Get-LinkFromDownloadList | Should -Be @('epAAAAAAAA', 'epCCCCCCCC')
		}
		It 'リストファイルがなければ空を返す' {
			@(Get-LinkFromDownloadList).Count | Should -Be 0
		}
		It '有効な行がない(ヘッダーのみ)場合も、例外にせず空を返す' {
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @($script:listHeader)
			@(Get-LinkFromDownloadList).Count | Should -Be 0
		}
		It 'すべての行がダウンロード対象外(#)の場合も、例外にせず空を返す' {
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @($script:listHeader, (Get-TestListRow '#epAAAAAAAA'), (Get-TestListRow '#epBBBBBBBB'))
			@(Get-LinkFromDownloadList).Count | Should -Be 0
		}
	}

	Context 'Get-LinkFromDownloadList(配信が終了した番組のスキップ)' {
		BeforeAll {
			$script:skipSaved = $script:skipEndedEpisodeInList
			$script:cultureSaved = [CultureInfo]::CurrentCulture
			function script:Get-TestEndTimeRow { Param ([String]$Id, [String]$EndTime) return '"s"' + (',""' * 6) + (',"{0}"' -f $Id) + (',""' * 4) + (',"{0}"' -f $EndTime) + (',""' * 3) }
		}
		AfterAll { $script:skipEndedEpisodeInList = $script:skipSaved }
		BeforeEach { $script:jstNow = [DateTimeOffset]::UtcNow.ToOffset([TimeSpan]::FromHours(9)).DateTime }
		AfterEach { [CultureInfo]::CurrentCulture = $script:cultureSaved }
		It '有効なら、日本時間で配信終了日時を過ぎた番組だけを除き、除いた件数を記録する' {
			$script:skipEndedEpisodeInList = $true
			$fmt = 'yyyy/MM/dd HH:mm:ss'
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @(
				$script:listHeader
				(Get-TestEndTimeRow 'epENDED001' $script:jstNow.AddMinutes(-5).ToString($fmt))
				(Get-TestEndTimeRow 'epACTIVE01' $script:jstNow.AddMinutes(5).ToString($fmt))
				(Get-TestEndTimeRow 'epEMPTY001' '')
				(Get-TestEndTimeRow 'epBROKEN01' '未定')
				(Get-TestEndTimeRow '#epIGNORE1' $script:jstNow.AddDays(-5).ToString($fmt))
			)
			$before = Get-Content -LiteralPath $script:listFilePath -Raw
			Get-LinkFromDownloadList | Should -Be @('epACTIVE01', 'epEMPTY001', 'epBROKEN01')
			$script:endedEpisodeCount | Should -Be 1
			Get-Content -LiteralPath $script:listFilePath -Raw | Should -Be $before
		}
		It '無効なら、配信終了日時を過ぎた番組も返す' {
			$script:skipEndedEpisodeInList = $false
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @($script:listHeader, (Get-TestEndTimeRow 'epENDED001' '2020/01/01 00:00:00'))
			Get-LinkFromDownloadList | Should -Be @('epENDED001')
			$script:endedEpisodeCount | Should -Be 0
		}
		It 'すべての番組が終了していれば、例外にせず空を返す' {
			$script:skipEndedEpisodeInList = $true
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @($script:listHeader, (Get-TestEndTimeRow 'epENDED001' '2020/01/01 00:00:00'))
			@(Get-LinkFromDownloadList).Count | Should -Be 0
			$script:endedEpisodeCount | Should -Be 1
		}
		It 'endTime列のない古い形式のリストは、スキップせずに返す' {
			$script:skipEndedEpisodeInList = $true
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @('"episodeID","episodeName"', '"epAAAAAAAA","n"')
			Get-LinkFromDownloadList | Should -Be @('epAAAAAAAA')
		}
		It 'Export-Csvで書き出した日時を、言語設定が<_>でも読み取れる' -ForEach @('ja-JP', 'en-US', 'en-GB', '') {
			$script:skipEndedEpisodeInList = $true
			[CultureInfo]::CurrentCulture = [CultureInfo]::GetCultureInfo($_)
			@(
				[PSCustomObject]@{ episodeID = 'epENDED001' ; endTime = $script:jstNow.AddDays(-20) }
				[PSCustomObject]@{ episodeID = 'epACTIVE01' ; endTime = $script:jstNow.AddDays(20) }
			) | Export-Csv -LiteralPath $script:listFilePath -Encoding UTF8
			Get-LinkFromDownloadList | Should -Be @('epACTIVE01')
		}
	}

	Context 'Format-ListRecord' {
		BeforeEach {
			$script:testVideoInfo = [PSCustomObject]@{
				seriesName = 'テスト番組' ; seriesID = 'sr1' ; seriesPageURL = 'https://tver.jp/series/sr1'
				seasonName = 'シーズン1' ; seasonID = 'ss1' ; episodeNum = '3' ; episodeName = '第3話'
				episodeID = 'epAAAAAAAA' ; episodePageURL = 'https://tver.jp/episodes/epAAAAAAAA'
				mediaName = 'テスト局' ; providerName = 'テスト提供' ; broadcastDate = '10/24(土) 放送分' ; endTime = '2026/11/01 00:00'
				keyword = 'k' ; ignoreWord = '' ; descriptionText = '説明文です'
			}
		}
		It 'ビデオ情報をダウンロードリストの列に対応付ける' {
			$script:extractDescTextToList = $false
			$r = Format-ListRecord $script:testVideoInfo
			$r.seriesName | Should -Be 'テスト番組'
			$r.episodeNo | Should -Be '3'
			$r.episodeID | Should -Be 'epAAAAAAAA'
			$r.media | Should -Be 'テスト局'
			$r.provider | Should -Be 'テスト提供'
			$r.keyword | Should -Be 'k'
		}
		It '説明文の出力が無効なら、説明文の列は空にする' {
			$script:extractDescTextToList = $false
			(Format-ListRecord $script:testVideoInfo).descriptionText | Should -Be ''
		}
		It '説明文の出力が有効なら、説明文を含める' {
			$script:extractDescTextToList = $true
			(Format-ListRecord $script:testVideoInfo).descriptionText | Should -Be '説明文です'
		}
		It 'ダウンロードリストのヘッダーと同じ列の並びになる' {
			$script:extractDescTextToList = $true
			(Format-ListRecord $script:testVideoInfo).PSObject.Properties.Name -join ',' | Should -Be (($script:listHeader -replace '"', '') )
		}
	}

	Context 'Read-KeywordList' {
		It '先頭に空白やタブがあるコメントの行も、読み飛ばすこと' {
			[IO.File]::WriteAllText($script:keywordFilePath, " # コメント`n`t#コメント`n　`nドラマ`t#x`n")
			Read-KeywordList | Should -Be @("ドラマ`t#x")
		}
		It 'コメント行と空行を除き、キーワードだけを返す' {
			Set-Content -LiteralPath $script:keywordFilePath -Encoding UTF8 -Value @('# コメント', '', 'tag/ドラマ', '   ', 'series/sr1', '#tag/無効', 'episodes/epAAAAAAAA')
			Read-KeywordList | Should -Be @('tag/ドラマ', 'series/sr1', 'episodes/epAAAAAAAA')
		}
		It 'ファイルがない場合は例外にする' {
			{ Read-KeywordList } | Should -Throw
		}
	}
}
