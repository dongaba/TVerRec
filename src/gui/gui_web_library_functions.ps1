###################################################################################
#
#		ブラウザー版GUIの、AIが保存した番組を調べるための関数
#
###################################################################################
<#
	.SYNOPSIS
		AI専用の窓口(gui_web_mcp_functions.ps1)から使う、字幕の読み取り、目次、シリーズの回の一覧、抜けている回、見る番組の候補、見ている番組の傾向の関数を定義します。

	.DESCRIPTION
		番組のファイルは、変えません。目次は、番組とは別のファイル(db/chapters.tsv)に残し、「番組を見る」の画面に出します。
		番組の話数は、ファイルの名前から読み取ります(Get-WebEpisodeNumber)。

	.NOTES
		このファイルは、gui_web.ps1から読み込まれます。読み込んだだけでは、何も実行しません。
#>

Set-StrictMode -Version Latest

# 1回に返す字幕の文字数。長い番組は、何回かに分けて返す
$script:webSubtitleMaxText = 12000
# 目次の見出しの長さ(目次の数の上限は、gui_web_mcp_functions.ps1のwebChapterMax)
$script:webChapterMaxText = 60

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 字幕と目次

#----------------------------------------------------------------------
# 番組のファイル
#----------------------------------------------------------------------
function Get-WebVideoPath {
	<#
		.SYNOPSIS
			番組の番号から、ファイルの場所を返します。一覧にない番号なら、空文字列を返します。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Id)
	if (!$Id -or ($null -eq $script:webVideoIndex)) { return '' }
	return [String]$script:webVideoIndex.Paths[$Id]
}

#----------------------------------------------------------------------
# 字幕の読み取り
#----------------------------------------------------------------------
function Get-WebMcpSubtitleText {
	<#
		.SYNOPSIS
			1本の番組の字幕を、時刻を付けて、始めから順に返します。

		.DESCRIPTION
			長い番組は、途中までを返します。続きは、next_secondsをFromに指定すると読めます。
			返す量を減らすために、時刻は、およそ20秒ごとに付けます。

		.PARAMETER Id
			番組の番号。

		.PARAMETER From
			何秒目から読むか。

		.PARAMETER To
			何秒目までを読むか。指定すると、その先は返さず、長くても途中で区切りません。

		.OUTPUTS
			[Object]
			読めなければ、理由の文字列。
	#>
	[OutputType([Object])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Id,
		[Parameter(Mandatory = $true)][Int]$From,
		[Parameter(Mandatory = $false)][Int]$To = -1
	)
	$reason = Test-WebVideoReady
	if ($reason) { return $reason }
	$path = Get-WebVideoPath -Id $Id
	if (!$path) { return [String]$script:msg.McpVideoUnknown }
	$source = Read-WebSubtitle -Path (Resolve-WebVideoPath -Path $path)
	if (!$source) { return [String]$script:msg.McpSubtitleNone }
	$text = [System.Text.StringBuilder]::new()
	$next = $null
	$stamp = -20
	foreach ($line in $source.Split("`n")) {
		$tab = $line.IndexOf("`t")
		$seconds = [Int]$line.Substring(0, $tab)
		if ($seconds -lt $From) { continue }
		if (($To -ge 0) -and ($seconds -gt $To)) { break }
		if ($seconds - $stamp -ge 20) {
			# 続きを同じ時刻から読んでも、抜けや重なりがないように、時刻の変わり目で区切る
			if (($To -lt 0) -and ($text.Length -ge $script:webSubtitleMaxText)) { $next = $seconds ; break }
			if ($text.Length -gt 0) { $text.Append("`n") | Out-Null }
			$text.Append([TimeSpan]::FromSeconds($seconds).ToString('h\:mm\:ss')) | Out-Null
			$stamp = $seconds
		}
		$text.Append(' ').Append($line.Substring($tab + 1)) | Out-Null
	}
	$result = [Ordered]@{ title = [System.IO.Path]::GetFileNameWithoutExtension($path) }
	$detail = $script:webVideoDetail.Found[$Id]
	if (($null -ne $detail) -and ($detail[0] -gt 0)) { $result.minutes = [Int][Math]::Round($detail[0] / 60) }
	if (($From -eq 0) -and ($null -ne $detail)) { $result.description = [String]$detail[2] }
	$result.subtitles = $text.ToString()
	$result.next_seconds = $next
	return $result
}

#----------------------------------------------------------------------
# 番組ごとの控え(目次、見どころ)の読み書き
#----------------------------------------------------------------------
function Get-WebVideoNote {
	<#
		.SYNOPSIS
			番組ごとの控え(目次か、見どころの場面)を返します。なければ、空の配列を返します。

		.DESCRIPTION
			番組を見た記録と同じように、ファイルの名前(拡張子を除いたもの)で見分けるので、番組を移動しても引き継がれます。
			ファイルには追記だけをするので、同じ番組の行は、最後の行を使います。

		.PARAMETER Path
			控えのファイル(chapterFilePathか、highlightFilePath)。

		.PARAMETER Id
			番組の番号。

		.OUTPUTS
			[Object[]]
			目次は、at(秒)、title。見どころは、at(秒)、to(秒)、title。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseLiteralInitializerForHashtable', '', Justification = '大文字と小文字を区別するハッシュテーブルが必要')]
	[OutputType([Object[]])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Id
	)
	$videoPath = Get-WebVideoPath -Id $Id
	$file = [System.IO.FileInfo]::new($Path)
	if (!$videoPath -or !$file.Exists) { return @() }
	$stamp = '{0}|{1}' -f $file.Length, $file.LastWriteTimeUtc.Ticks
	$note = $script:webVideoNotes[$Path]
	if (($null -eq $note) -or ($note.Stamp -cne $stamp)) {
		$lines = [Hashtable]::new([StringComparer]::Ordinal)
		$reader = [System.IO.StreamReader]::new([System.IO.FileStream]::new($file.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
		try {
			while ($null -ne ($line = $reader.ReadLine())) {
				$fields = $line.Split("`t")
				if ($fields.Length -eq 2) { $lines[$fields[0]] = $fields[1] }
			}
		} finally { $reader.Dispose() }
		$note = @{ Stamp = $stamp ; Lines = $lines }
		$script:webVideoNotes[$Path] = $note
	}
	$text = $note.Lines[(Get-WebVideoName -Path $videoPath)]
	if (!$text) { return @() }
	try { return @(ConvertFrom-Json -InputObject $text) }
	catch { return @() }
}

function Save-WebVideoNote {
	<#
		.SYNOPSIS
			番組ごとの控えを保存します。空の配列を指定すると、控えを消します。

		.OUTPUTS
			[Boolean]
			保存できなければ$false(一覧にない番組か、ほかの処理が書き込み中)。
	#>
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Id,
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][Object[]]$Value
	)
	$videoPath = Get-WebVideoPath -Id $Id
	if (!$videoPath) { return $false }
	# JSONの中のタブと改行は、\tと\nになるので、1行に収まる
	$isSaved = Add-WebNoteLine -Path $Path -Text ('{0}{1}{2}' -f (Get-WebVideoName -Path $videoPath), "`t", (ConvertTo-Json -InputObject $Value -Compress))
	if ($isSaved) { $script:webVideoNotes.Remove($Path) }
	return $isSaved
}

function Get-WebVideoName {
	<#
		.SYNOPSIS
			番組の控えを見分けるための名前(拡張子を除いたファイルの名前)を返します。macOSのファイル名は、濁点が別の文字に分かれていることがあるので、そろえます。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	return [System.IO.Path]::GetFileNameWithoutExtension($Path).Normalize([System.Text.NormalizationForm]::FormC)
}

function Add-WebNoteLine {
	<#
		.SYNOPSIS
			控えのファイルの後ろに、行を足します。

		.OUTPUTS
			[Boolean]
			ほかの処理が書き込み中で、足せなければ$false。
	#>
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][String]$Text
	)
	$bytes = [System.Text.Encoding]::UTF8.GetBytes($Text + "`n")
	for ($i = 0 ; $i -lt 8 ; $i++) {
		try {
			# 書き終わるまで独占して、ほかのPCと同時に足さないようにする
			$stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
			try {
				# 書きかけの行が残っていれば、次の行とつながらないようにする
				if ($stream.Length -gt 0) { $stream.Position = $stream.Length - 1 ; if ($stream.ReadByte() -ne 10) { $stream.Write([Byte[]]@(10), 0, 1) } }
				$stream.Position = $stream.Length
				$stream.Write($bytes, 0, $bytes.Length)
			} finally { $stream.Dispose() }
			return $true
		} catch [System.IO.IOException] { Start-Sleep -Milliseconds 100 }
	}
	return $false
}

#----------------------------------------------------------------------
# 目次の保存
#----------------------------------------------------------------------
function ConvertFrom-WebClock {
	<#
		.SYNOPSIS
			「時:分:秒」か「分:秒」を、秒数にします。その形でなければ、-1を返します。

		.OUTPUTS
			[Int]
	#>
	[OutputType([Int])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	if ($Text -cnotmatch '\A(?:(\d{1,2}):)?(\d{1,3}):([0-5]\d)\z') { return -1 }
	return [Int]('0{0}' -f $Matches[1]) * 3600 + [Int]$Matches[2] * 60 + [Int]$Matches[3]
}

function Set-WebMcpChapter {
	<#
		.SYNOPSIS
			AIが作った目次を確かめて、保存します。前の目次があれば、置き換えます。

		.PARAMETER Id
			番組の番号。

		.PARAMETER Chapter
			time(時:分:秒)とtitleの組。空なら、目次を消します。

		.OUTPUTS
			[Object]
			保存できなければ、理由の文字列。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'AIから頼まれたときにのみ呼び出す')]
	[OutputType([Object])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Id,
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][AllowNull()][Object[]]$Chapter
	)
	$reason = Test-WebVideoReady
	if ($reason) { return $reason }
	$path = Get-WebVideoPath -Id $Id
	if (!$path) { return [String]$script:msg.McpVideoUnknown }
	if (@($Chapter).Count -gt $script:webChapterMax) { return ([String]$script:msg.McpChapterTooMany -f $script:webChapterMax) }
	$detail = $script:webVideoDetail.Found[$Id]
	$length = if ($null -ne $detail) { [Int]$detail[0] } else { 0 }
	$items = [System.Collections.Generic.SortedDictionary[Int, String]]::new()
	foreach ($entry in $Chapter) {
		$time = if ($entry -is [System.Collections.IDictionary]) { [String]$entry['time'] } else { '' }
		$title = if ($time) { ([String]$entry['title'] -replace '[\p{Cc}\s]+', ' ').Trim() } else { '' }
		$seconds = ConvertFrom-WebClock -Text $time
		if (!$title -or ($seconds -lt 0)) { return [String]$script:msg.McpChapterInvalid }
		# 番組より後ろの時刻は、AIの間違い
		if (($length -gt 0) -and ($seconds -ge $length)) { return ([String]$script:msg.McpChapterOutside -f $time) }
		if ($title.Length -gt $script:webChapterMaxText) { $title = $title.Substring(0, $script:webChapterMaxText) + '…' }
		$items[$seconds] = $title
	}
	$list = @(foreach ($key in $items.Keys) { [Ordered]@{ at = $key ; title = $items[$key] } })
	if (!(Save-WebVideoNote -Path $script:chapterFilePath -Id $Id -Value $list)) { return [String]$script:msg.WebFileBusy }
	$name = [System.IO.Path]::GetFileNameWithoutExtension($path)
	Add-WebLog -Type 'Information' -Text ([String]$(if ($list.Count -gt 0) { $script:msg.McpChapterLog } else { $script:msg.McpChapterClearLog }) -f $name)
	return [Ordered]@{ result = $(if ($list.Count -gt 0) { 'saved' } else { 'cleared' }) ; title = $name ; count = $list.Count }
}

#endregion 字幕と目次

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region シリーズの回

#----------------------------------------------------------------------
# 話数の読み取り
#----------------------------------------------------------------------
function Get-WebEpisodeNumber {
	<#
		.SYNOPSIS
			番組の名前から、話数を読み取ります。

		.DESCRIPTION
			題名に書かれた話数(第3話、#3など)と、ファイルの名前にTVerRecが付ける番号(Ep3)は、食い違うことがあるので、分けて返します。

		.OUTPUTS
			[PSCustomObject]
			Title(題名の話数。「#1-3」のように、何話分かをまとめた回では2つ以上)、File(Epの番号)。なければ、どちらも空の配列。
	#>
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Name)
	$text = $Name.Normalize([System.Text.NormalizationForm]::FormKC)
	$titleNumbers = @()
	foreach ($found in [Regex]::Matches($text, '(?:第\s*|[#♯]\s*)(\d{1,4})\s*(?:話|回|夜)?(?:\s*[-~〜・&]\s*(?:第\s*|[#♯]\s*)?(\d{1,4})(?![\d/月年]))?')) {
		# 「第3期」「第2シーズン」は、話数ではない
		$after = $text.Substring($found.Index + $found.Length)
		if (($found.Value -notmatch '話|回|夜|[#♯]') -and ($after -match '\A\s*(?:期|シーズン|シリーズ|部|章|弾|クール|\d)')) { continue }
		$first = [Int]$found.Groups[1].Value
		$last = if ($found.Groups[2].Success) { [Int]$found.Groups[2].Value } else { $first }
		$titleNumbers = @(if (($last -gt $first) -and ($last - $first -le 12)) { $first..$last } else { $first })
		break
	}
	$fileNumbers = @(if ($text -cmatch '(?:\A|\s)Ep(\d{1,4})(?=\s|\z)') { [Int]$Matches[1] })
	return [PSCustomObject]@{ Title = $titleNumbers ; File = $fileNumbers }
}

#----------------------------------------------------------------------
# シリーズごとの番組
#----------------------------------------------------------------------
function Get-WebSeriesGroup {
	<#
		.SYNOPSIS
			保存した番組を、シリーズ(番組のフォルダ)ごとにまとめて返します。フォルダに分けていない番組は、含めません。

		.PARAMETER Text
			シリーズの名前に含まれる言葉。空文字列なら、すべて。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			シリーズの名前ごとに、番組(Get-WebVideoItemの結果)のリスト。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	$simplify = { Param ($Value) $Value.Normalize([System.Text.NormalizationForm]::FormKC).ToLowerInvariant() }
	$words = @((& $simplify $Text).Split([Char[]]$null, [System.StringSplitOptions]::RemoveEmptyEntries))
	$groups = [System.Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
	$skipped = [System.Collections.Generic.HashSet[String]]::new([StringComparer]::Ordinal)
	foreach ($item in (Get-WebVideoItem)) {
		$series = [String]$item.series
		if (!$series -or $skipped.Contains($series)) { continue }
		if (!$groups.Contains($series)) {
			if ($words.Count -gt 0) {
				$name = & $simplify $series
				if ($words.Where({ !$name.Contains($_) }, 'First').Count -gt 0) { $skipped.Add($series) | Out-Null ; continue }
			}
			$groups[$series] = [System.Collections.Generic.List[Object]]::new()
		}
		$groups[$series].Add($item)
	}
	return $groups
}

function Get-WebSeriesNumber {
	<#
		.SYNOPSIS
			1つのシリーズの番組に、話数を付けて返します。

		.DESCRIPTION
			題名の話数と、ファイルの名前の番号のうち、多くの番組にあるほうを使います。同じくらいなら、題名の話数を使います。

		.OUTPUTS
			[Object[]]
			Item(番組)と、Numbers(話数の配列)。
	#>
	[OutputType([Object[]])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][Object[]]$Item)
	$rows = @(foreach ($video in $Item) { [PSCustomObject]@{ Item = $video ; Found = (Get-WebEpisodeNumber -Name $video.name) ; Numbers = @() } })
	$titleCount = $rows.Where({ $_.Found.Title.Count -gt 0 }).Count
	$fileCount = $rows.Where({ $_.Found.File.Count -gt 0 }).Count
	$kind = if ($titleCount -ge ($fileCount * 0.8)) { 'Title' } else { 'File' }
	foreach ($row in $rows) { $row.Numbers = @($row.Found.$kind) }
	return $rows
}

#----------------------------------------------------------------------
# シリーズの回の一覧
#----------------------------------------------------------------------
function Get-WebMcpSeries {
	<#
		.SYNOPSIS
			シリーズの、保存した回を、話数の順に返します。前回までのおさらいで、どの回の字幕を読むかを選ぶために使います。

		.PARAMETER Text
			シリーズの名前に含まれる言葉。

		.OUTPUTS
			[Object]
	#>
	[OutputType([Object])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		[Parameter(Mandatory = $true)][Int]$Limit,
		[Parameter(Mandatory = $true)][Int]$Offset
	)
	if (!$Text.Trim()) { return [String]$script:msg.McpQueryRequired }
	$reason = Test-WebVideoReady
	if ($reason) { return $reason }
	$groups = Get-WebSeriesGroup -Text $Text
	if ($groups.Count -eq 0) { return [Ordered]@{ series = '' ; episodes = @() ; other_series = @() } }
	# 言葉と同じ名前か、名前のいちばん短いものを選ぶ
	$names = @(@($groups.Keys) | Sort-Object -Property { $_.Length } -Stable)
	$name = $names[0]
	$rows = @(Get-WebSeriesNumber -Item $groups[$name].ToArray())
	$sorted = @($rows | Sort-Object -Property @{ Expression = { if ($_.Numbers.Count -gt 0) { $_.Numbers[0] } else { [Int]::MaxValue } } }, @{ Expression = { $_.Item.time } } -Stable)
	$result = [Ordered]@{
		series       = $name
		total        = $sorted.Count
		episodes     = @($sorted | Select-Object -Skip $Offset -First $Limit | ForEach-Object {
				$detail = $script:webVideoDetail.Found[$_.Item.id]
				$entry = [Ordered]@{ id = $_.Item.id ; title = $_.Item.name ; saved = $_.Item.time.ToString('yyyy-MM-dd') ; watched = $_.Item.watched }
				if ($_.Numbers.Count -gt 0) { $entry.number = $_.Numbers[0] }
				if (($null -ne $detail) -and ($detail[0] -gt 0)) { $entry.minutes = [Int][Math]::Round($detail[0] / 60) }
				$entry
			})
		other_series = @($names | Select-Object -Skip 1 -First 20)
	}
	if ($null -ne $script:webVideoScan) { $result.note = [String]$script:msg.McpVideosPartial }
	return $result
}

#----------------------------------------------------------------------
# 抜けている回
#----------------------------------------------------------------------
function Get-WebMcpMissing {
	<#
		.SYNOPSIS
			保存したシリーズの話数を調べて、間が抜けている回を返します。

		.DESCRIPTION
			話数は、ファイルの名前から読み取ります。話数の付いていない番組や、番号の飛び方が大きい番組は、調べません。
			前にダウンロードした記録のある回(見終わって消した回など)は、分けて返します。

		.PARAMETER Text
			シリーズの名前に含まれる言葉。空文字列なら、すべて。

		.PARAMETER Days
			この日数の間に、新しい回を保存したシリーズだけを調べます。

		.OUTPUTS
			[Object]
	#>
	[OutputType([Object])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		[Parameter(Mandatory = $true)][Int]$Days
	)
	$reason = Test-WebVideoReady
	if ($reason) { return $reason }
	$oldest = [DateTime]::Now.AddDays(-$Days)
	$groups = Get-WebSeriesGroup -Text $Text
	Initialize-DownloadStats
	$records = [System.Collections.Generic.Dictionary[String, System.Collections.Generic.List[Object]]]::new([StringComparer]::Ordinal)
	foreach ($record in @(Import-WebStatsRecord)) {
		if (!$record.Series) { continue }
		$list = $null
		if (!$records.TryGetValue($record.Series, [Ref]$list)) { $list = [System.Collections.Generic.List[Object]]::new() ; $records[$record.Series] = $list }
		$list.Add($record)
	}
	$checked = 0
	$found = @(foreach ($name in @($groups.Keys)) {
			$items = $groups[$name]
			$latest = ($items | Measure-Object -Property time -Maximum).Maximum
			if (($items.Count -lt 2) -or ($latest -lt $oldest)) { continue }
			# 予告や番宣は、本編より先の話数が付いていることがある
			$rows = @(Get-WebSeriesNumber -Item @($items.Where({ $_.name -notmatch '予告|番宣|PR動画|PR映像|見どころ|ダイジェスト|ティザー' })))
			$numbers = [System.Collections.Generic.SortedSet[Int]]::new()
			foreach ($row in $rows) { foreach ($number in $row.Numbers) { $numbers.Add($number) | Out-Null } }
			if ($numbers.Count -lt 2) { continue }
			$checked++
			$span = $numbers.Max - $numbers.Min + 1
			# 飛び飛びの番号は、話数ではないか、選んで保存している番組
			if (($span -eq $numbers.Count) -or ($numbers.Count / $span -lt 0.4)) { continue }
			$before = [System.Collections.Generic.HashSet[Int]]::new()
			$words = $name.Split(' ')
			for ($i = $words.Count ; $i -gt 0 ; $i--) {
				# フォルダの名前は「シリーズ名 シーズン名」なので、後ろから短くして、記録のシリーズ名と比べる
				$list = $null
				if (!$records.TryGetValue(($words[0..($i - 1)] -join ' '), [Ref]$list)) { continue }
				foreach ($record in $list) { foreach ($number in (Get-WebEpisodeNumber -Name ([String]$record.Title)).Title) { $before.Add($number) | Out-Null } }
				break
			}
			$missing = @(($numbers.Min)..($numbers.Max)).Where({ !$numbers.Contains($_) })
			[PSCustomObject]@{
				series = $name ; missing = @($missing.Where({ !$before.Contains($_) }) | Select-Object -First 30) ; downloaded_before = @($missing.Where({ $before.Contains($_) }) | Select-Object -First 30)
				first = $numbers.Min ; last = $numbers.Max ; last_saved = $latest.ToString('yyyy-MM-dd')
			}
		})
	$result = [Ordered]@{
		checked_series = $checked
		series         = @($found.Where({ $_.missing.Count -gt 0 }) | Sort-Object -Property last_saved -Descending -Stable | Select-Object -First 30)
		only_deleted   = @($found.Where({ $_.missing.Count -eq 0 })).Count
	}
	if ($null -ne $script:webVideoScan) { $result.note = [String]$script:msg.McpVideosPartial }
	return $result
}

#endregion シリーズの回

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 見る番組

#----------------------------------------------------------------------
# 見る番組の候補
#----------------------------------------------------------------------
function Get-WebMcpSuggestion {
	<#
		.SYNOPSIS
			これから見る番組の候補を、偏らないように、1つのシリーズから1本ずつ返します。

		.DESCRIPTION
			途中まで見た番組(resume)、見ているシリーズの次の回(next)、まだ見ていないシリーズ(new)の順に、3分の1ずつを目安に選びます。
			newは、毎回違う番組が出るように、くじ引きで選びます。

		.PARAMETER Text
			番組名か説明文に含まれる言葉。空文字列なら、すべて。

		.PARAMETER MaxMinutes
			この長さ(分)より長い番組を除きます。途中まで見た番組は、残りの長さで比べます。0なら、除きません。

		.OUTPUTS
			[Object]
	#>
	[OutputType([Object])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		[Parameter(Mandatory = $true)][Int]$MaxMinutes,
		[Parameter(Mandatory = $true)][Int]$Limit
	)
	$reason = Test-WebVideoReady
	if ($reason) { return $reason }
	$details = $script:webVideoDetail.Found
	$records = Get-WebWatchRecord
	$matched = $null
	if ($Text.Trim()) { $matched = [System.Collections.Generic.HashSet[String]]::new([String[]]@(Find-WebVideoText -Text $Text)) }
	$minutesOf = {
		Param ($Item)
		$detail = $details[$Item.id]
		if (($null -ne $detail) -and ($detail[0] -gt 0)) { [Math]::Max(1, [Int][Math]::Round($detail[0] / 60)) } else { 0 }
	}
	$groups = [System.Collections.Generic.Dictionary[String, Object]]::new([StringComparer]::Ordinal)
	foreach ($item in (Get-WebVideoItem)) {
		# フォルダに分けていない番組は、1本ずつ別のシリーズとみなす
		$key = if ($item.series) { [String]$item.series } else { "`t{0}" -f $item.id }
		$group = $null
		if (!$groups.TryGetValue($key, [Ref]$group)) { $group = @{ Unwatched = [System.Collections.Generic.List[Object]]::new() ; Seen = [System.Collections.Generic.List[Object]]::new() } ; $groups[$key] = $group }
		if ($item.watched -cne 'no') { $group.Seen.Add($item) }
		if (($item.watched -ceq 'yes') -or (($null -ne $matched) -and !$matched.Contains($item.id))) { continue }
		$minutes = & $minutesOf $item
		$left = $minutes
		if (($item.watched -ceq 'partly') -and ($records[$item.name].of -gt 0)) { $left = [Math]::Max(1, [Int][Math]::Round(($records[$item.name].of - $records[$item.name].at) / 60)) }
		# 長さの分からない番組は、長さを指定されたときは選ばない
		if (($MaxMinutes -gt 0) -and (($left -le 0) -or ($left -gt $MaxMinutes))) { continue }
		if ($item.name -match '予告|番宣|PR動画|PR映像') { continue }
		$group.Unwatched.Add([PSCustomObject]@{ Item = $item ; Minutes = $minutes ; Left = $left })
	}
	# 話数の早い回を選ぶ。話数がなければ、新しい回を選ぶ
	$pick = {
		Param ([Object]$List, [Int]$After)
		$rows = @(Get-WebSeriesNumber -Item @(foreach ($entry in $List) { $entry.Item }))
		$numbered = @($rows.Where({ ($_.Numbers.Count -gt 0) -and ($_.Numbers[0] -gt $After) }) | Sort-Object -Property { $_.Numbers[0] } -Stable)
		$chosen = if ($numbered.Count -gt 0) { $numbered[0].Item } elseif ($After -lt 0) { ($rows | Sort-Object -Property { $_.Item.time } -Descending -Stable)[0].Item } else { $null }
		if ($null -ne $chosen) { $List.Where({ $_.Item.id -ceq $chosen.id }, 'First')[0] }
	}
	$resume = [System.Collections.Generic.List[Object]]::new()
	$next = [System.Collections.Generic.List[Object]]::new()
	$new = [System.Collections.Generic.List[Object]]::new()
	foreach ($group in $groups.Values) {
		if ($group.Unwatched.Count -eq 0) { continue }
		$half = $group.Unwatched.Where({ $_.Item.watched -ceq 'partly' }, 'First')
		if ($half.Count -gt 0) { $resume.Add(@{ Kind = 'resume' ; Entry = $half[0] ; Time = $half[0].Item.time }) ; continue }
		if ($group.Seen.Count -eq 0) { $new.Add($group.Unwatched) ; continue }
		$seen = @((Get-WebSeriesNumber -Item $group.Seen.ToArray()).ForEach({ $_.Numbers })) | Measure-Object -Maximum
		$entry = & $pick $group.Unwatched $(if ($seen.Count -gt 0) { [Int]$seen.Maximum } else { -1 })
		if ($null -ne $entry) { $next.Add(@{ Kind = 'next' ; Entry = $entry ; Time = $entry.Item.time }) }
	}
	$share = [Math]::Max(1, [Int][Math]::Floor($Limit / 3))
	$chosen = [System.Collections.Generic.List[Object]]::new()
	foreach ($list in $resume, $next) { foreach ($entry in ($list | Sort-Object -Property { $_.Time } -Descending | Select-Object -First $share)) { if ($chosen.Count -lt $Limit) { $chosen.Add($entry) } } }
	$rest = $Limit - $chosen.Count
	if (($rest -gt 0) -and ($new.Count -gt 0)) {
		foreach ($index in @(Get-Random -InputObject @(0..($new.Count - 1)) -Count $rest)) { $chosen.Add(@{ Kind = 'new' ; Entry = (& $pick $new[$index] -1) }) }
	}
	$result = [Ordered]@{
		matching = [Ordered]@{ resume = $resume.Count ; next = $next.Count ; new = $new.Count }
		videos   = @($chosen.ToArray().ForEach({
					$item = $_.Entry.Item
					$entry = [Ordered]@{ id = $item.id ; kind = $_.Kind ; title = $item.name ; series = $item.series ; saved = $item.time.ToString('yyyy-MM-dd') }
					if ($_.Entry.Minutes -gt 0) { $entry.minutes = $_.Entry.Minutes }
					if ($_.Kind -ceq 'resume') { $entry.minutes_left = $_.Entry.Left }
					$description = if ($null -ne $details[$item.id]) { [String]$details[$item.id][2] } else { '' }
					$entry.description = if ($description.Length -gt 200) { $description.Substring(0, 200) + '…' } else { $description }
					$entry
				}))
	}
	if (($null -ne $script:webVideoScan) -or !$script:webVideoDetail.Shared.IsDone) { $result.note = [String]$script:msg.McpVideosPartial }
	return $result
}

#----------------------------------------------------------------------
# 見ている番組の傾向
#----------------------------------------------------------------------
function Get-WebMcpHabit {
	<#
		.SYNOPSIS
			よく見ているシリーズ、保存したのに見ていないシリーズ、最近よく保存している番組を返します。好みに合う番組を探すために使います。

		.OUTPUTS
			[Object]
	#>
	[OutputType([Object])]
	Param ()
	$reason = Test-WebVideoReady
	if ($reason) { return $reason }
	$groups = Get-WebSeriesGroup -Text ''
	$rows = @(foreach ($name in @($groups.Keys)) {
			$seen = 0
			$half = 0
			foreach ($item in $groups[$name]) { if ($item.watched -ceq 'yes') { $seen++ } elseif ($item.watched -ceq 'partly') { $half++ } }
			[PSCustomObject]@{ series = $name ; saved = $groups[$name].Count ; watched = $seen ; partly = $half }
		})
	$since = [DateTime]::Now.AddDays(-84)
	Initialize-DownloadStats
	$recent = @(@(Import-WebStatsRecord).Where({ ($_.Time -ge $since) -and ($_.Result -cne 'missing') }))
	$count = { Param ($Name, $First) @($recent.Where({ $_.$Name }) | Group-Object -Property $Name | Sort-Object -Property Count -Descending -Stable | Select-Object -First $First | ForEach-Object { [Ordered]@{ name = $_.Name ; count = $_.Count } }) }
	$result = [Ordered]@{
		watch_records    = (Get-WebWatchRecord).Count
		most_watched     = @($rows.Where({ $_.watched + $_.partly -gt 0 }) | Sort-Object -Property @{ Expression = { $_.watched * 2 + $_.partly } } -Descending -Stable | Select-Object -First 25)
		saved_not_watched = @($rows.Where({ ($_.saved -ge 3) -and ($_.watched + $_.partly -eq 0) }) | Sort-Object -Property saved -Descending -Stable | Select-Object -First 15 | ForEach-Object { [Ordered]@{ series = $_.series ; saved = $_.saved } })
		saved_12_weeks   = [Ordered]@{ series = @(& $count 'Series' 25) ; broadcasters = @(& $count 'Media' 10) }
	}
	if ($null -ne $script:webVideoScan) { $result.note = [String]$script:msg.McpVideosPartial }
	return $result
}

#endregion 見る番組
