###################################################################################
#
#		ブラウザー版GUIの、統計の画面の関数
#
###################################################################################
Set-StrictMode -Version Latest

# * 統計用のファイル(db/download_stats.csv)の書き込みは、src/functions/tverrec_stats_functions.ps1が行う。ここでは読むだけ

# 画面に出す件数の上限。放送局は、これを超えた分を「その他」にまとめる
$script:webStatsSeriesMax = 10
$script:webStatsMediaMax = 8
$script:webStatsFailureMax = 5
# 読み込み済みの記録。記録は追記されるだけなので、次からは、増えた分だけを読む(1年分で数秒かかることがあるため)
$script:webStatsCache = $null

#----------------------------------------------------------------------
# 記録の読み込み
#----------------------------------------------------------------------
function Import-WebStatsRecord {
	<#
		.SYNOPSIS
			統計用のファイルを読み込み、ダウンロード1本ごとに、検証の結果をまとめて返します。

		.DESCRIPTION
			検証の結果は、同じ番組の、直前のダウンロードに結び付けます。
			検証に失敗した番組をダウンロードし直したときは、失敗した1本と、ダウンロードし直した1本に分かれます。

		.OUTPUTS
			[Object[]]
			ダウンロードごとの Time、Keyword、Series、Title、Media、Result(空文字は、まだ検証していない)、Size、Duration。
	#>
	[OutputType([Object[]])]
	Param ()
	if (!(Test-Path -LiteralPath $script:statsFilePath -PathType Leaf)) { $script:webStatsCache = $null ; return @() }
	# ダウンロードや検証と同時に開けるように、ほかの処理の読み書きを許して開く
	$stream = [System.IO.FileStream]::new($script:statsFilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
	try {
		if (($null -eq $script:webStatsCache) -or ($script:webStatsCache.Path -ne $script:statsFilePath) -or ($stream.Length -lt $script:webStatsCache.Offset)) {
			$script:webStatsCache = @{
				Path = $script:statsFilePath ; Offset = [Int64]0 ; Header = $null
				Downloads = [System.Collections.Generic.List[Object]]::new()
				# 検証の結果を待っているダウンロード
				Waiting   = [System.Collections.Generic.Dictionary[String, Object]]::new([StringComparer]::Ordinal)
			}
		}
		$cache = $script:webStatsCache
		$stream.Position = $cache.Offset
		$bytes = [Byte[]]::new($stream.Length - $cache.Offset)
		# * まとめて読むReadAtLeastは、PowerShell 7.3より前では使えない
		$length = 0
		while (($length -lt $bytes.Length) -and (($read = $stream.Read($bytes, $length, $bytes.Length - $length)) -gt 0)) { $length += $read }
	} finally { $stream.Dispose() }
	# 書き込みの途中の行は、次に読む
	$length = [Array]::LastIndexOf($bytes, [Byte]10, [Math]::Max(0, $length - 1)) + 1
	if ($length -le 0) { return $cache.Downloads }
	$cache.Offset += $length
	$text = [System.Text.Encoding]::UTF8.GetString($bytes, 0, $length).TrimStart([Char]0xFEFF)
	if ($null -eq $cache.Header) {
		$headerEnd = $text.IndexOf("`n") + 1
		$cache.Header = @(($text.Substring(0, $headerEnd).Trim() -replace '"', '') -split ',')
		$text = $text.Substring($headerEnd)
	}
	$downloads = $cache.Downloads
	$waiting = $cache.Waiting
	if (!$text) { return $downloads }
	foreach ($record in (ConvertFrom-Csv -InputObject $text -Header $cache.Header)) {
		# 書き込みの途中で止まった行など、最後の列まで揃っていない行は数えない
		if ($null -eq $record.duration) { continue }
		if ($record.event -eq 'download') {
			$time = [DateTime]::MinValue
			# 書き込みの途中で止まった行など、日時を読めない行は数えない
			if (![DateTime]::TryParseExact($record.time, 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [Ref]$time)) { continue }
			$download = [PSCustomObject]@{
				Time = $time ; Keyword = $record.keyword ; Series = $record.series ; Title = $record.title ; Media = $record.media
				Result = '' ; Size = [Int64]0 ; Duration = [Int64]0
			}
			$downloads.Add($download)
			$waiting[$record.videoPage] = $download
		} elseif (($record.event -cin @('ok', 'ng', 'missing')) -and $record.videoPage -and $waiting.ContainsKey($record.videoPage)) {
			$download = $waiting[$record.videoPage]
			$download.Result = $record.event
			$number = [Int64]0
			if ([Int64]::TryParse($record.size, [Ref]$number)) { $download.Size = $number }
			if ([Int64]::TryParse($record.duration, [Ref]$number)) { $download.Duration = $number }
			$waiting.Remove($record.videoPage) | Out-Null
		}
	}
	return $downloads
}

#----------------------------------------------------------------------
# グラフの区切り
#----------------------------------------------------------------------
function Get-WebStatsBucket {
	<#
		.SYNOPSIS
			期間に合わせて、グラフの棒1本ごとの、始まりと終わりの日を返します。

		.DESCRIPTION
			12週間は週ごと(月曜始まり)、1年は月ごと(12か月)。全期間は、24か月までは月ごと、それより長ければ年ごとにします。

		.PARAMETER Period
			期間(12w、1y、all)。

		.PARAMETER Now
			現在の日時。

		.PARAMETER First
			いちばん古い記録の日時。

		.OUTPUTS
			[Object[]]
			Start(この日を含む)、End(この日を含まない)。
	#>
	[OutputType([Object[]])]
	Param (
		[Parameter(Mandatory = $true)][String]$Period,
		[Parameter(Mandatory = $true)][DateTime]$Now,
		[Parameter(Mandatory = $true)][DateTime]$First
	)
	if ($Period -eq '12w') {
		$week = $Now.Date.AddDays(-(([Int]$Now.DayOfWeek + 6) % 7))
		return @((-11..0).ForEach({ @{ Start = $week.AddDays(7 * $_) ; End = $week.AddDays(7 * ($_ + 1)) } }))
	}
	$month = [DateTime]::new($Now.Year, $Now.Month, 1)
	$months = 12
	if ($Period -eq 'all') {
		$months = [Math]::Max(1, ($Now.Year - $First.Year) * 12 + $Now.Month - $First.Month + 1)
		if ($months -gt 24) { return @(($First.Year..$Now.Year).ForEach({ @{ Start = [DateTime]::new($_, 1, 1) ; End = [DateTime]::new($_ + 1, 1, 1) } })) }
	}
	return @(((1 - $months)..0).ForEach({ @{ Start = $month.AddMonths($_) ; End = $month.AddMonths($_ + 1) } }))
}

#----------------------------------------------------------------------
# キーワードの名前
#----------------------------------------------------------------------
function Get-WebStatsKeywordName {
	<#
		.SYNOPSIS
			キーワードファイルから、いま有効なキーワードと、キーワードごとの名前(行末のコメント)を返します。

		.OUTPUTS
			[Hashtable]
			Enabled(有効なキーワード。ファイルに書かれた順)、Names(キーワードから名前を引く表)。
	#>
	[OutputType([Hashtable])]
	Param ()
	$enabled = [System.Collections.Generic.List[String]]::new()
	$names = [System.Collections.Generic.Dictionary[String, String]]::new([StringComparer]::Ordinal)
	# 利用者のファイルに書かれた名前を優先し、足りない分を見本から補う
	foreach ($path in $script:keywordFilePath, $script:keywordFileSamplePath) {
		if (!(Test-Path -LiteralPath $path -PathType Leaf)) { continue }
		foreach ($line in [System.IO.File]::ReadAllLines($path, [System.Text.Encoding]::UTF8)) {
			$entry = ConvertFrom-WebKeywordLine -Line $line
			if ($null -eq $entry) { continue }
			if ($entry.Name -and !$names.ContainsKey($entry.Keyword)) { $names[$entry.Keyword] = $entry.Name }
			if ($entry.Enabled -and ($path -eq $script:keywordFilePath) -and !$enabled.Contains($entry.Keyword)) { $enabled.Add($entry.Keyword) }
		}
	}
	return @{ Enabled = $enabled ; Names = $names }
}

#----------------------------------------------------------------------
# 統計の集計
#----------------------------------------------------------------------
function Get-WebStats {
	<#
		.SYNOPSIS
			統計の画面に表示する数字を返します。

		.PARAMETER Period
			期間。12w(今週を含む12週間)、1y(今月を含む12か月)、all(全期間)。知らない値は12wとして扱います。

		.PARAMETER Now
			現在の日時。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			period、since(いちばん古い記録の日)、thisWeek、lastWeek、total、average(1週間あたりの平均)、
			seconds・bytes・measured(長さと大きさの合計と、それを記録してある本数)、
			unit(week、month、year)と buckets(グラフ)、results(検証の結果)、failures(最近の失敗)、
			keywords、series、media(本数の多い順)。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Statsは「統計」の意味で、複数形ではない')]
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param (
		[AllowEmptyString()][String]$Period = '12w',
		[DateTime]$Now = (Get-Date)
	)
	if ($Period -cnotin @('12w', '1y', 'all')) { $Period = '12w' }
	$downloads = @(Import-WebStatsRecord)
	$first = $Now
	foreach ($download in $downloads) { if ($download.Time -lt $first) { $first = $download.Time } }
	$buckets = @(Get-WebStatsBucket -Period $Period -Now $Now -First $first)
	$start = $buckets[0].Start
	$end = $buckets[-1].End
	$thisWeek = $Now.Date.AddDays(-(([Int]$Now.DayOfWeek + 6) % 7))
	$counts = [Int[]]::new($buckets.Count)
	$weekCounts = @{ This = 0 ; Last = 0 }
	$total = 0 ; $seconds = [Int64]0 ; $bytes = [Int64]0 ; $measured = 0
	$results = [Ordered]@{ ok = 0 ; ng = 0 ; missing = 0 ; pending = 0 }
	$failures = [System.Collections.Generic.List[Object]]::new()
	$byKeyword = [System.Collections.Generic.Dictionary[String, Int32]]::new([StringComparer]::Ordinal)
	$bySeries = [System.Collections.Generic.Dictionary[String, Int32]]::new([StringComparer]::Ordinal)
	$byMedia = [System.Collections.Generic.Dictionary[String, Int32]]::new([StringComparer]::Ordinal)
	# キーワードごとの最後のダウンロードは、選んだ期間より前のものも調べる
	$lastByKeyword = [System.Collections.Generic.Dictionary[String, DateTime]]::new([StringComparer]::Ordinal)
	foreach ($download in $downloads) {
		$time = $download.Time
		$last = [DateTime]::MinValue
		if (!$lastByKeyword.TryGetValue($download.Keyword, [Ref]$last) -or ($time -gt $last)) { $lastByKeyword[$download.Keyword] = $time }
		if ($time -ge $thisWeek) { $weekCounts.This++ } elseif ($time -ge $thisWeek.AddDays(-7)) { $weekCounts.Last++ }
		if (($time -lt $start) -or ($time -ge $end)) { continue }
		$total++
		$index = if ($Period -eq '12w') { [Int][Math]::Floor(($time - $start).TotalDays / 7) }
		elseif (($buckets[0].End - $start).TotalDays -gt 31) { $time.Year - $start.Year }
		else { ($time.Year - $start.Year) * 12 + $time.Month - $start.Month }
		$counts[$index]++
		if ($download.Result) { $results[$download.Result]++ } else { $results.pending++ }
		if ($download.Result -cin @('ng', 'missing')) { $failures.Add($download) }
		if ($download.Size -gt 0) { $measured++ ; $bytes += $download.Size ; $seconds += $download.Duration }
		$byKeyword[$download.Keyword] = $(if ($byKeyword.ContainsKey($download.Keyword)) { $byKeyword[$download.Keyword] } else { 0 }) + 1
		if ($download.Series) { $bySeries[$download.Series] = $(if ($bySeries.ContainsKey($download.Series)) { $bySeries[$download.Series] } else { 0 }) + 1 }
		$byMedia[$download.Media] = $(if ($byMedia.ContainsKey($download.Media)) { $byMedia[$download.Media] } else { 0 }) + 1
	}

	# いま有効なキーワードは、1本もなくても出す
	$keywordFile = Get-WebStatsKeywordName
	foreach ($keyword in $keywordFile.Enabled) { if (!$byKeyword.ContainsKey($keyword)) { $byKeyword[$keyword] = 0 } }
	$keywords = @($byKeyword.GetEnumerator() | Sort-Object -Property Value -Descending -Stable | ForEach-Object {
			[Ordered]@{
				name  = if ($keywordFile.Names.ContainsKey($_.Key)) { $keywordFile.Names[$_.Key] } else { $_.Key }
				id    = $_.Key
				count = $_.Value
				last  = if ($lastByKeyword.ContainsKey($_.Key)) { $lastByKeyword[$_.Key].ToString('yyyy-MM-dd') } else { '' }
			}
		})
	$series = @($bySeries.GetEnumerator() | Sort-Object -Property Value -Descending -Stable | Select-Object -First $script:webStatsSeriesMax | ForEach-Object { [Ordered]@{ name = $_.Key ; count = $_.Value } })
	$mediaSorted = @($byMedia.GetEnumerator() | Sort-Object -Property Value -Descending -Stable)
	$named = @($mediaSorted.Where({ $_.Key }) | Select-Object -First $script:webStatsMediaMax)
	$media = @($named | ForEach-Object { [Ordered]@{ name = $_.Key ; count = $_.Value } })
	$otherCount = $total
	foreach ($item in $named) { $otherCount -= $item.Value }
	if ($otherCount -gt 0) { $media += [Ordered]@{ name = '' ; count = $otherCount } }	# 名前が空のものは、画面で「その他」と表示する

	# 記録を始める前の期間は、平均に含めない
	$from = if ($first.Date -gt $start) { $first.Date } else { $start }
	$weeks = [Math]::Max(1, ($Now - $from).TotalDays / 7)
	return [Ordered]@{
		period   = $Period
		since    = if ($downloads.Count -gt 0) { $first.ToString('yyyy-MM-dd') } else { '' }
		start    = $start.ToString('yyyy-MM-dd')
		thisWeek = $weekCounts.This
		lastWeek = $weekCounts.Last
		total    = $total
		average  = [Int][Math]::Round($total / $weeks)
		seconds  = $seconds
		bytes    = $bytes
		measured = $measured
		unit     = if ($Period -eq '12w') { 'week' } elseif (($buckets[0].End - $start).TotalDays -gt 31) { 'year' } else { 'month' }
		buckets  = @((0..($buckets.Count - 1)).ForEach({ [Ordered]@{ start = $buckets[$_].Start.ToString('yyyy-MM-dd') ; count = $counts[$_] } }))
		results  = $results
		failures = @($failures | Sort-Object -Property Time -Descending | Select-Object -First $script:webStatsFailureMax | ForEach-Object {
				[Ordered]@{ date = $_.Time.ToString('yyyy-MM-dd') ; series = $_.Series ; title = $_.Title ; result = $_.Result }
			})
		keywords = $keywords
		series   = $series
		media    = $media
	}
}
