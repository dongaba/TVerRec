Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	. (Join-Path $PSScriptRoot 'tverrec_functions.TestSetup.ps1')
	function script:New-RebroadcastInfo {
		Param ([String]$Id = 'epNew', [String]$Title = '第7話 再会', [String]$Num = '7', [String]$Date = '2026年12月01日', [Object]$Duration = 2700, [String]$Series = '番組', [String]$Season = '')
		return [PSCustomObject]@{ episodeID = $Id ; seriesName = $Series ; seasonName = $Season ; episodeNum = $Num ; episodeName = $Title ; broadcastDate = $Date ; duration = $Duration }
	}
}

AfterAll {
	if ($script:cleanupUserSetting) { Remove-Item -LiteralPath $script:userSettingPath -ErrorAction SilentlyContinue }
}

Describe 'ConvertTo-RebroadcastTitle' {
	It '「<Title>」を、比べるための題名と話数にすること' -ForEach @(
		@{ Title = '第7話 再会' ; Text = '再会' ; Number = '7' }
		@{ Title = '＃０７「再会」' ; Text = '再会' ; Number = '7' }
		@{ Title = '【最新話まで無料】Ep7 再 会' ; Text = '再会' ; Number = '7' }
		@{ Title = '第7話' ; Text = '' ; Number = '7' }
		@{ Title = '再会(前編)' ; Text = '再会前編' ; Number = '' }
		@{ Title = '【後編】再会' ; Text = '後編再会' ; Number = '' }
		@{ Title = '【完全版】再会' ; Text = '完全版再会' ; Number = '' }
		@{ Title = '【予告】再会' ; Text = '予告再会' ; Number = '' }
		@{ Title = '第1話・第2話 一挙' ; Text = '一挙' ; Number = '1,2' }
		@{ Title = '' ; Text = '' ; Number = '' }
	) {
		$result = ConvertTo-RebroadcastTitle -Title $Title
		$result.Text | Should -BeExactly $Text
		$result.Number | Should -BeExactly $Number
	}
}

Describe '保存した番組の一覧と、再配信の判定' {
	BeforeEach {
		$dir = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $dir | Out-Null
		$script:savedEpisodeFilePath = Join-Path $dir 'saved_episode.csv'
		$script:savedEpisodeLockFilePath = Join-Path $dir 'saved_episode.lock'
		$script:histFilePath = Join-Path $dir 'history.csv'
		$script:savedEpisodes = $null
		$script:skipRebroadcastEpisode = $true
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Get-LatestHistoryCached { @() }
	}
	AfterEach { $script:skipRebroadcastEpisode = $false ; $script:savedEpisodeFilePath = '' ; $script:savedEpisodes = $null ; $script:histFilePath = '' }

	It '放送日だけが違う同じ話が保存済みなら、その記録を返すこと' {
		Add-SavedEpisode -VideoInfo (New-RebroadcastInfo -Id 'epOld' -Title '#7「再会」' -Date '2026年07月01日')
		$found = Find-SavedBroadcast -VideoInfo (New-RebroadcastInfo)
		$found.episodeID | Should -Be 'epOld'
		$found.broadcastDate | Should -Be '2026年07月01日'
		# 別の処理が読み直しても、同じ結果になる
		$script:savedEpisodes = $null
		(Find-SavedBroadcast -VideoInfo (New-RebroadcastInfo)).episodeID | Should -Be 'epOld'
	}
	It '<Name>は、同じ話とみなさないこと' -ForEach @(
		@{ Name = '話数が違う番組' ; Change = @{ Title = '第8話 再会' ; Num = '8' } }
		@{ Name = '題名が違う番組' ; Change = @{ Title = '第7話 別れ' } }
		@{ Name = 'シーズンが違う番組' ; Change = @{ Season = 'シーズン2' } }
		@{ Name = 'シリーズが違う番組' ; Change = @{ Series = '別の番組' } }
		@{ Name = '長さが2分以上違う番組' ; Change = @{ Duration = 2820 } }
		@{ Name = '放送日が同じ番組(エピソードIDだけが変わったもの)' ; Change = @{ Date = '2026年07月01日' } }
		@{ Name = 'エピソードIDが同じ番組' ; Change = @{ Id = 'epOld' } }
		@{ Name = '解説放送版' ; Change = @{ Title = '【解説放送版】第7話 再会' } }
	) {
		Add-SavedEpisode -VideoInfo (New-RebroadcastInfo -Id 'epOld' -Date '2026年07月01日')
		Find-SavedBroadcast -VideoInfo (New-RebroadcastInfo @Change) | Should -BeNullOrEmpty
	}
	It '題名がない、またはシリーズ名と同じ番組は、話数が分かるときだけ、同じ話とみなすこと' {
		Add-SavedEpisode -VideoInfo (New-RebroadcastInfo -Id 'epOld' -Title '番組' -Num '' -Date '2026年07月01日')
		Find-SavedBroadcast -VideoInfo (New-RebroadcastInfo -Title '番組' -Num '') | Should -BeNullOrEmpty
		Find-SavedBroadcast -VideoInfo (New-RebroadcastInfo -Title '番組' -Num '7') | Should -BeNullOrEmpty
		Add-SavedEpisode -VideoInfo (New-RebroadcastInfo -Id 'epOld2' -Title '番組' -Num '7' -Date '2026年07月08日')
		(Find-SavedBroadcast -VideoInfo (New-RebroadcastInfo -Title '番組' -Num '7')).episodeID | Should -Be 'epOld2'
	}
	It '長さが分からない番組は、長さを比べずに判定すること' {
		Add-SavedEpisode -VideoInfo (New-RebroadcastInfo -Id 'epOld' -Date '2026年07月01日' -Duration $null)
		(Find-SavedBroadcast -VideoInfo (New-RebroadcastInfo)).episodeID | Should -Be 'epOld'
	}
	It '壊れていたなどで残っていない番組は、保存済みとみなさないこと' {
		Add-SavedEpisode -VideoInfo (New-RebroadcastInfo -Id 'epOld' -Date '2026年07月01日')
		Remove-SavedEpisode -VideoPage 'https://tver.jp/episodes/epOld', 'https://tver.jp/episodes/epNone'
		Find-SavedBroadcast -VideoInfo (New-RebroadcastInfo) | Should -BeNullOrEmpty
		$script:savedEpisodes = $null
		Find-SavedBroadcast -VideoInfo (New-RebroadcastInfo) | Should -BeNullOrEmpty
		@(Import-Csv -LiteralPath $script:savedEpisodeFilePath).Count | Should -Be 2
	}
	It '同じ番組を、何度も記録しないこと' {
		Add-SavedEpisode -VideoInfo (New-RebroadcastInfo)
		Add-SavedEpisode -VideoInfo (New-RebroadcastInfo)
		@(Import-Csv -LiteralPath $script:savedEpisodeFilePath).Count | Should -Be 1
	}
	It 'はじめて使うときは、ダウンロード履歴にある保存済みの番組を引き継ぐこと' {
		Set-Content -LiteralPath $script:histFilePath -Value 'dummy'
		Mock Get-LatestHistoryCached {
			$base = @{ series = '番組' ; season = '' ; broadcastDate = '2026年07月01日' ; videoPath = 'a/x.mp4' ; downloadDate = '2026-07-02 00:00:00' }
			[PSCustomObject]($base + @{ videoPage = 'https://tver.jp/episodes/epA' ; title = '第7話 再会' ; videoName = '番組 2026年07月01日 Ep7 第7話 再会.mp4' ; videoValidated = '1' })
			[PSCustomObject]($base + @{ videoPage = 'https://tver.jp/episodes/epB' ; title = '対象外' ; videoName = '-- IGNORED --' ; videoValidated = '0' })
			[PSCustomObject]($base + @{ videoPage = 'https://tver.jp/episodes/epC' ; title = '飛ばした' ; videoName = '-- SKIPPED --' ; videoValidated = '1' })
			[PSCustomObject]($base + @{ videoPage = 'https://tver.jp/episodes/epD' ; title = '壊れていた' ; videoName = 'd.mp4' ; videoValidated = '3' })
		}
		(Find-SavedBroadcast -VideoInfo (New-RebroadcastInfo)).episodeID | Should -Be 'epA'
		$rows = @(Import-Csv -LiteralPath $script:savedEpisodeFilePath)
		$rows.episodeID | Should -Be @('epA')
		$rows[0].episodeNum | Should -Be '7'
	}
	It '設定が無効なら、何も記録しないこと' {
		$script:skipRebroadcastEpisode = $false
		Add-SavedEpisode -VideoInfo (New-RebroadcastInfo)
		Remove-SavedEpisode -VideoPage 'https://tver.jp/episodes/epNew'
		Test-Path -LiteralPath $script:savedEpisodeFilePath | Should -BeFalse
	}
	It '記録できなくても、警告だけで続けること' {
		Mock Add-CsvRecordWithRetry { throw 'locked' }
		{ Add-SavedEpisode -VideoInfo (New-RebroadcastInfo) -WarningAction SilentlyContinue 3>$null } | Should -Not -Throw
	}
}
