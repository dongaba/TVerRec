Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$script:msg = (Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json).'ja-JP'
	. (Join-Path $script:repoRoot 'src/gui/gui_web_functions.ps1')
	. (Join-Path $script:repoRoot 'src/gui/gui_web_keyword_functions.ps1')
	. (Join-Path $script:repoRoot 'src/gui/gui_web_stats_functions.ps1')
	Write-Host ('　テスト対象の関数を読み込みました')

	function script:Add-TestStats {
		Param ([String]$Time, [String]$EventName, [String]$Id, [String]$Keyword = '', [String]$Series = '', [String]$Media = '', [String]$Size = '', [String]$Duration = '')
		[PSCustomObject]@{ time = $Time ; event = $EventName ; videoPage = "https://tver.jp/episodes/$Id" ; keyword = $Keyword ; series = $Series ; title = "第1話`n$Id" ; media = $Media ; size = $Size ; duration = $Duration } |
			Export-Csv -LiteralPath $script:statsFilePath -Encoding UTF8 -Append
	}
	# 2026-12-30は水曜日。今週は12/28(月)から
	$script:now = [DateTime]::new(2026, 12, 30, 12, 0, 0)
}

Describe 'ブラウザー版GUIの統計' {
	BeforeEach {
		$root = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $root | Out-Null
		$script:statsFilePath = Join-Path $root 'download_stats.csv'
		$script:keywordFilePath = Join-Path $root 'keyword.conf'
		$script:keywordFileSamplePath = Join-Path $script:repoRoot 'resources/sample/keyword.sample.conf'
	}

	It '記録がなくても、すべて0で返すこと' {
		$data = Get-WebStats -Now $script:now
		$data.since | Should -Be ''
		$data.total | Should -Be 0
		$data.buckets.Count | Should -Be 12
		$data.keywords.Count | Should -Be 0
	}

	It '週は月曜から数え、日曜の最後と月曜の最初を分けること' {
		Add-TestStats '2026-12-28 00:00:00' 'download' 'ep1' 'k'
		Add-TestStats '2026-12-27 23:59:59' 'download' 'ep2' 'k'
		Add-TestStats '2026-12-21 00:00:00' 'download' 'ep3' 'k'
		Add-TestStats '2026-12-20 23:59:59' 'download' 'ep4' 'k'
		Add-TestStats '2026-10-11 23:59:59' 'download' 'ep5' 'k'
		$data = Get-WebStats -Now $script:now
		$data.thisWeek | Should -Be 1
		$data.lastWeek | Should -Be 2
		$data.total | Should -Be 4
		$data.start | Should -Be '2026-10-12'
		$data.buckets[-3..-1].ForEach({ $_['count'] }) | Should -Be @(1, 2, 1)
		$data.since | Should -Be '2026-10-11'
	}

	It '日曜日でも、その週の月曜から数えること' {
		(Get-WebStats -Now ([DateTime]::new(2026, 12, 27, 9, 0, 0))).buckets[-1].start | Should -Be '2026-12-21'
	}

	It '検証の結果を直前のダウンロードに結び付け、内訳の合計が本数と一致すること' {
		Add-TestStats '2026-12-20 10:00:00' 'download' 'ep1' 'k' '番組A'
		Add-TestStats '2026-12-20 11:00:00' 'ng' 'ep1'
		Add-TestStats '2026-12-21 10:00:00' 'download' 'ep1' 'k' '番組A'
		Add-TestStats '2026-12-21 11:00:00' 'ok' 'ep1' -Size '1000' -Duration '60'
		Add-TestStats '2026-12-22 10:00:00' 'download' 'ep2' 'k' '番組B'
		Add-TestStats '2026-12-22 11:00:00' 'missing' 'ep2'
		Add-TestStats '2026-12-23 10:00:00' 'download' 'ep3' 'k' '番組B'
		Add-TestStats '2026-12-23 11:00:00' 'ok' 'ep-unknown' -Size '5'
		$data = Get-WebStats -Now $script:now
		$data.total | Should -Be 4
		@($data.results.ok, $data.results.ng, $data.results.missing, $data.results.pending) | Should -Be @(1, 1, 1, 1)
		$data.bytes | Should -Be 1000
		$data.seconds | Should -Be 60
		$data.measured | Should -Be 1
		$data.failures.result | Should -Be @('missing', 'ng')
	}

	It 'キーワードは、名前と最後の日を付け、有効なのに0本のものも返すこと' {
		[System.IO.File]::WriteAllText($script:keywordFilePath, "tag/anime`t#アニメ`ntag/drama`n#tag/music #音楽`nseries/sr1 #番組A`n")
		Add-TestStats '2026-12-22 10:00:00' 'download' 'ep1' 'tag/anime'
		Add-TestStats '2026-08-01 10:00:00' 'download' 'ep2' 'series/sr1'
		Add-TestStats '2026-12-23 10:00:00' 'download' 'ep3' '個別指定'
		$data = Get-WebStats -Now $script:now
		$data.keywords.id | Should -Be @('tag/anime', '個別指定', 'tag/drama', 'series/sr1')
		$data.keywords.ForEach({ $_['count'] }) | Should -Be @(1, 1, 0, 0)
		$data.keywords[0].name | Should -Be 'アニメ'
		$data.keywords[2].name | Should -Be 'ドラマ'
		$data.keywords[2].last | Should -Be ''
		$data.keywords[3].last | Should -Be '2026-08-01'
	}

	It '放送局は、上位だけを返し、残りと放送局のないものを「その他」にまとめること' {
		foreach ($i in 1..10) { foreach ($j in $i..10) { Add-TestStats '2026-12-22 10:00:00' 'download' "ep$i-$j" 'k' '' "局$i" } }
		Add-TestStats '2026-12-22 10:00:00' 'download' 'epx' 'k' '' ''
		$data = Get-WebStats -Now $script:now
		$data.media.Count | Should -Be 9
		$data.media[0].name | Should -Be '局1'
		$data.media[-1].name | Should -Be ''
		$data.media[-1]['count'] | Should -Be 4
		($data.media.ForEach({ $_['count'] }) | Measure-Object -Sum).Sum | Should -Be $data.total
	}

	It '1年は月ごと、全期間は24か月を超えたら年ごとにすること' {
		Add-TestStats '2024-05-01 10:00:00' 'download' 'ep1' 'k'
		Add-TestStats '2026-01-01 00:00:00' 'download' 'ep2' 'k'
		$year = Get-WebStats -Period '1y' -Now $script:now
		$year.unit | Should -Be 'month'
		$year.buckets.Count | Should -Be 12
		$year.buckets[0]['count'] | Should -Be 1
		$all = Get-WebStats -Period 'all' -Now $script:now
		$all.unit | Should -Be 'year'
		$all.buckets.ForEach({ $_['count'] }) | Should -Be @(1, 0, 1)
	}

	It '1か月分しかない全期間でも、月ごとに返すこと' {
		Add-TestStats '2026-12-01 10:00:00' 'download' 'ep1' 'k'
		$all = Get-WebStats -Period 'all' -Now $script:now
		$all.unit | Should -Be 'month'
		$all.buckets.Count | Should -Be 1
	}

	It '追記された分だけを読み足し、書き込みの途中の行は、書き終わってから読むこと' {
		Add-TestStats '2026-12-22 10:00:00' 'download' 'ep1' 'k'
		(Get-WebStats -Now $script:now).total | Should -Be 1
		Add-TestStats '2026-12-22 11:00:00' 'ok' 'ep1' -Size '10'
		[System.IO.File]::AppendAllText($script:statsFilePath, '"2026-12-22 12:00:00","download","https://tver.jp/epi')
		$data = Get-WebStats -Now $script:now
		$data.total | Should -Be 1
		$data.results.ok | Should -Be 1
		[System.IO.File]::AppendAllText($script:statsFilePath, "sodes/ep2`",`"k`",`"`",`"`",`"`",`"`",`"`"`n")
		(Get-WebStats -Now $script:now).total | Should -Be 2
	}

	It '途中で切れた行があっても、その行だけを除いて集計すること: <line>' -ForEach @(
		@{ line = '"2026-12-22 10:00:00","download"' }
		@{ line = '"2026-12-22 10:00:00","download","https://tver.jp/episodes/ep0"' }
		@{ line = '"2026-12-22 10:00:00","download","https://tver.jp/episodes/ep0","k","s","t"' }
	) {
		Add-TestStats '2026-12-22 10:00:00' 'download' 'ep1' 'k' '番組A' '局'
		[System.IO.File]::AppendAllText($script:statsFilePath, "$line`n")
		Add-TestStats '2026-12-22 11:00:00' 'download' 'ep2' 'k' '番組A' '局'
		(Get-WebStats -Now $script:now).total | Should -Be 2
	}

	It 'JSONにしたとき、1件だけの一覧も配列のままであること' {
		Add-TestStats '2026-12-22 10:00:00' 'download' 'ep1' 'k' '番組A' '局'
		Add-TestStats '2026-12-22 11:00:00' 'ng' 'ep1'
		$json = [System.Text.Encoding]::UTF8.GetString((New-WebJsonResponse -Data (Get-WebStats -Period 'all' -Now $script:now)).Bytes)
		foreach ($name in 'buckets', 'failures', 'keywords', 'series', 'media') { $json | Should -Match ('"{0}":\[\{{' -f $name) }
	}
}
