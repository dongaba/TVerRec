###################################################################################
#
#		ブラウザー版GUIの、AIと「番組を見る」の画面をつなぐ関数
#
###################################################################################
<#
	.SYNOPSIS
		AI専用の窓口(gui_web_mcp_functions.ps1)から使う、見るリスト、見ている場面、見どころ、字幕の翻訳の関数を定義します。

	.DESCRIPTION
		AIが作ったものを「番組を見る」の画面に出し、画面で見ている場面をAIに伝えます。番組のファイルは、変えません。

			見るリスト    db/watch_list.json     番組の名前の一覧
			見どころ      db/highlights.tsv      番組ごとの場面(形は、目次と同じ)
			字幕の翻訳    db/translations/       番組と言語ごとに1つのファイル
			見ている場面  (保存しない)           画面から、再生中の番組と位置が届く

	.NOTES
		このファイルは、gui_web.ps1から読み込まれます。読み込んだだけでは、何も実行しません。
#>

Set-StrictMode -Version Latest

# 翻訳のために1回に返す字幕の文字数
$script:webTranslationMaxText = 6000
# 翻訳した字幕の、1行の長さ
$script:webTranslationMaxLine = 300

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 見るリスト

#----------------------------------------------------------------------
# 見るリストの読み込み
#----------------------------------------------------------------------
function Get-WebWatchList {
	<#
		.SYNOPSIS
			見るリストを返します。番組は、番号ではなく名前で返すので、画面で番組の一覧と突き合わせます。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			title、names。リストがなければ、namesは空の配列。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$result = [Ordered]@{ title = '' ; names = @() }
	if (![System.IO.File]::Exists($script:watchListFilePath)) { return $result }
	try {
		$data = [System.IO.File]::ReadAllText($script:watchListFilePath) | ConvertFrom-Json -AsHashtable
		$result.title = [String]$data['title']
		$result.names = @(@($data['names']).Where({ $_ -is [String] }))
	} catch { Write-Warning ('watch_list.json: {0}' -f $_.Exception.Message) }
	return $result
}

#----------------------------------------------------------------------
# 見るリストの保存
#----------------------------------------------------------------------
function Save-WebWatchList {
	<#
		.SYNOPSIS
			見るリストを保存します。空の配列を指定すると、リストを消します。

		.OUTPUTS
			[Boolean]
			保存できなければ$false。
	#>
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Title,
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][String[]]$Name
	)
	$tempPath = '{0}.{1}.tmp' -f $script:watchListFilePath, [Guid]::NewGuid().ToString('N')
	try {
		# 書きかけのファイルを、ほかのPCが読まないように、書き終わってから置き換える
		[System.IO.File]::WriteAllText($tempPath, (ConvertTo-Json -InputObject ([Ordered]@{ title = $Title ; names = $Name }) -Compress))
		[System.IO.File]::Move($tempPath, $script:watchListFilePath, $true)
		return $true
	} catch {
		Write-Warning ('watch_list.json: {0}' -f $_.Exception.Message)
		return $false
	} finally { [System.IO.File]::Delete($tempPath) }
}

function Set-WebMcpWatchList {
	<#
		.SYNOPSIS
			AIが選んだ番組を、見るリストにします。前のリストは、置き換えます。

		.PARAMETER Title
			リストの名前。

		.PARAMETER Id
			番組の番号。見る順番に並べたもの。空なら、リストを消します。

		.OUTPUTS
			[Object]
			保存できなければ、理由の文字列。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'AIから頼まれたときにのみ呼び出す')]
	[OutputType([Object])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Title,
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][AllowEmptyString()][String[]]$Id
	)
	$reason = Test-WebVideoReady
	if ($reason) { return $reason }
	$names = [System.Collections.Generic.List[String]]::new()
	foreach ($item in $Id) {
		$path = Get-WebVideoPath -Id $item
		# 1つでも違っていれば、リストを変えずに、AIに調べ直してもらう
		if (!$path) { return [String]$script:msg.McpVideoUnknown }
		$name = Get-WebVideoName -Path $path
		if (!$names.Contains($name)) { $names.Add($name) }
	}
	if (!(Save-WebWatchList -Title $Title -Name $names.ToArray())) { return [String]$script:msg.WebFileBusy }
	Add-WebLog -Type 'Information' -Text ([String]$(if ($names.Count -gt 0) { $script:msg.McpWatchListLog } else { $script:msg.McpWatchListClearLog }) -f $names.Count)
	return [Ordered]@{ result = $(if ($names.Count -gt 0) { 'saved' } else { 'cleared' }) ; count = $names.Count }
}

#endregion 見るリスト

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 見ている場面

#----------------------------------------------------------------------
# 見ている場面の控え
#----------------------------------------------------------------------
function Set-WebNowPlaying {
	<#
		.SYNOPSIS
			画面から届いた、再生中の番組と位置を控えます。GUIを終わらせると消えます。

		.PARAMETER Data
			id(番組の番号)、at(見ている位置。秒)。

		.OUTPUTS
			[Int]
			応答の状態コード。200=控えた、400=内容が正しくない、404=一覧にない番組。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'メモリの中の控えを変えるだけ')]
	[OutputType([Int])]
	Param ([Parameter(Mandatory = $true)][Hashtable]$Data)
	$position = 0
	if (![Int]::TryParse([String]$Data['at'], [Ref]$position) -or ($position -lt 0)) { return 400 }
	if (!(Get-WebVideoPath -Id ([String]$Data['id']))) { return 404 }
	$script:webNowPlaying = @{ Id = [String]$Data['id'] ; At = $position ; Time = [DateTime]::UtcNow }
	return 200
}

#----------------------------------------------------------------------
# 見ている位置までの字幕
#----------------------------------------------------------------------
function Get-WebMcpNowPlaying {
	<#
		.SYNOPSIS
			いま見ている番組と、見ている位置までの字幕を返します。先の内容が分からないように、見ている位置より後ろの字幕は返しません。

		.PARAMETER Minutes
			見ている位置から、何分前までさかのぼるか。

		.OUTPUTS
			[Object]
			再生していなければ、理由の文字列。
	#>
	[OutputType([Object])]
	Param ([Parameter(Mandatory = $true)][Int]$Minutes)
	$now = $script:webNowPlaying
	if ($null -eq $now) { return [String]$script:msg.McpNowNone }
	$from = [Math]::Max(0, $now.At - $Minutes * 60)
	$subtitle = Get-WebMcpSubtitleText -Id $now.Id -From $from -To $now.At
	# 字幕がなくても、番組と位置は返す
	if (($subtitle -is [String]) -and ($subtitle -cne [String]$script:msg.McpSubtitleNone)) { return $subtitle }
	$path = Get-WebVideoPath -Id $now.Id
	$detail = $script:webVideoDetail.Found[$now.Id]
	$result = [Ordered]@{
		id = $now.Id ; title = [System.IO.Path]::GetFileNameWithoutExtension($path) ; series = [System.IO.Path]::GetFileName([System.IO.Path]::GetDirectoryName($path))
		position = [TimeSpan]::FromSeconds($now.At).ToString('h\:mm\:ss') ; reported_minutes_ago = [Int][Math]::Floor(([DateTime]::UtcNow - $now.Time).TotalMinutes)
	}
	if (($null -ne $detail) -and ($detail[0] -gt 0)) { $result.minutes = [Int][Math]::Round($detail[0] / 60) }
	if ($null -ne $detail) { $result.description = [String]$detail[2] }
	if ($subtitle -is [String]) { $result.note = $subtitle }
	else {
		$result.subtitles_from = [TimeSpan]::FromSeconds($from).ToString('h\:mm\:ss')
		$result.subtitles = $subtitle.subtitles
		$result.note = [String]$script:msg.McpNowNote
	}
	return $result
}

#endregion 見ている場面

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 見どころ

#----------------------------------------------------------------------
# 見どころの保存
#----------------------------------------------------------------------
function Set-WebMcpHighlight {
	<#
		.SYNOPSIS
			AIが選んだ見どころの場面を確かめて、保存します。前の見どころは、置き換えます。

		.PARAMETER Id
			番組の番号。

		.PARAMETER Scene
			start、end(時:分:秒)とtitleの組。空なら、見どころを消します。

		.OUTPUTS
			[Object]
			保存できなければ、理由の文字列。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'AIから頼まれたときにのみ呼び出す')]
	[OutputType([Object])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Id,
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][AllowNull()][Object[]]$Scene
	)
	$reason = Test-WebVideoReady
	if ($reason) { return $reason }
	$path = Get-WebVideoPath -Id $Id
	if (!$path) { return [String]$script:msg.McpVideoUnknown }
	if (@($Scene).Count -gt $script:webHighlightMax) { return ([String]$script:msg.McpHighlightTooMany -f $script:webHighlightMax) }
	$detail = $script:webVideoDetail.Found[$Id]
	$length = if ($null -ne $detail) { [Int]$detail[0] } else { 0 }
	$items = [System.Collections.Generic.List[Object]]::new()
	foreach ($entry in $Scene) {
		if ($entry -isnot [System.Collections.IDictionary]) { return [String]$script:msg.McpHighlightInvalid }
		$start = ConvertFrom-WebClock -Text ([String]$entry['start'])
		$end = ConvertFrom-WebClock -Text ([String]$entry['end'])
		$title = ([String]$entry['title'] -replace '[\p{Cc}\s]+', ' ').Trim()
		if (!$title -or ($start -lt 0) -or ($end -le $start)) { return [String]$script:msg.McpHighlightInvalid }
		if (($length -gt 0) -and ($start -ge $length)) { return ([String]$script:msg.McpChapterOutside -f $entry['start']) }
		if ($title.Length -gt $script:webChapterMaxText) { $title = $title.Substring(0, $script:webChapterMaxText) + '…' }
		$items.Add([PSCustomObject]@{ at = $start ; to = $(if ($length -gt 0) { [Math]::Min($end, $length) } else { $end }) ; title = $title })
	}
	$list = [System.Collections.Generic.List[Object]]::new()
	$total = 0
	foreach ($item in ($items | Sort-Object -Property at -Stable)) {
		# 重なった場面は、同じところを2回再生しないように、始まりをずらす
		if ($list.Count -gt 0) { $item.at = [Math]::Max($item.at, $list[-1].to) }
		if ($item.at -ge $item.to) { continue }
		$list.Add($item)
		$total += $item.to - $item.at
	}
	if (!(Save-WebVideoNote -Path $script:highlightFilePath -Id $Id -Value $list.ToArray())) { return [String]$script:msg.WebFileBusy }
	$name = [System.IO.Path]::GetFileNameWithoutExtension($path)
	Add-WebLog -Type 'Information' -Text ([String]$(if ($list.Count -gt 0) { $script:msg.McpHighlightLog } else { $script:msg.McpHighlightClearLog }) -f $name)
	return [Ordered]@{ result = $(if ($list.Count -gt 0) { 'saved' } else { 'cleared' }) ; title = $name ; count = $list.Count ; total = [TimeSpan]::FromSeconds($total).ToString('h\:mm\:ss') }
}

#endregion 見どころ

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 字幕の翻訳

#----------------------------------------------------------------------
# 翻訳のファイル
#----------------------------------------------------------------------
function Get-WebTranslationPath {
	<#
		.SYNOPSIS
			番組の、翻訳した字幕のファイルの場所を返します。番組の名前には、長いものや、ファイルの名前に使えない文字を含むものがあるので、名前から計算した値を使います。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][String]$VideoPath,
		[Parameter(Mandatory = $true)][String]$Language
	)
	$sha = [System.Security.Cryptography.SHA256]::Create()
	try { $hash = [BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes((Get-WebVideoName -Path $VideoPath)))).Replace('-', '').Substring(0, 24).ToLowerInvariant() }
	finally { $sha.Dispose() }
	return [System.IO.Path]::Combine($script:translationDir, ('{0}.{1}.tsv' -f $hash, $Language))
}

function Get-WebTranslationLanguage {
	<#
		.SYNOPSIS
			番組に、翻訳した字幕がある言語を返します。

		.OUTPUTS
			[String[]]
	#>
	[OutputType([String[]])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Id)
	$path = Get-WebVideoPath -Id $Id
	if (!$path -or ![System.IO.Directory]::Exists($script:translationDir)) { return @() }
	$pattern = [System.IO.Path]::GetFileName((Get-WebTranslationPath -VideoPath $path -Language '*'))
	return @([System.IO.Directory]::GetFiles($script:translationDir, $pattern).ForEach({ [System.IO.Path]::GetFileNameWithoutExtension($_).Split('.')[1] }) | Sort-Object)
}

function Read-WebTranslation {
	<#
		.SYNOPSIS
			翻訳した字幕を読みます。同じ時刻の行は、最後の行を使います。

		.OUTPUTS
			[System.Collections.Generic.SortedDictionary[Int64, Object]]
			始まる時刻(ミリ秒)ごとに、終わる時刻(ミリ秒)と文字。
	#>
	[OutputType([System.Collections.Generic.SortedDictionary[Int64, Object]])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	$cues = [System.Collections.Generic.SortedDictionary[Int64, Object]]::new()
	if ([System.IO.File]::Exists($Path)) {
		foreach ($line in [System.IO.File]::ReadAllText($Path).Split("`n")) {
			$fields = $line.Split("`t")
			if (($fields.Length -eq 3) -and ($fields[0] -match '\A\d{1,12}\z') -and ($fields[1] -match '\A\d{1,12}\z')) { $cues[[Int64]$fields[0]] = @([Int64]$fields[1], $fields[2]) }
		}
	}
	return , $cues
}

#----------------------------------------------------------------------
# 翻訳する字幕を渡す
#----------------------------------------------------------------------
function Get-WebMcpSubtitleLine {
	<#
		.SYNOPSIS
			翻訳するための字幕を、1行に1つの「番号: 文字」で返します。

		.PARAMETER Id
			番組の番号。

		.PARAMETER From
			何番の行から読むか。

		.OUTPUTS
			[Object]
			読めなければ、理由の文字列。
	#>
	[OutputType([Object])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Id,
		[Parameter(Mandatory = $true)][Int]$From
	)
	$cues = Get-WebSubtitleCue -Id $Id
	if ($cues -is [String]) { return $cues }
	$text = [System.Text.StringBuilder]::new()
	$next = $null
	for ($i = $From ; $i -le $cues.Count ; $i++) {
		if ($text.Length -ge $script:webTranslationMaxText) { $next = $i ; break }
		if ($text.Length -gt 0) { $text.Append("`n") | Out-Null }
		$text.Append($i).Append(': ').Append($cues[$i - 1].Text) | Out-Null
	}
	return [Ordered]@{ title = [System.IO.Path]::GetFileNameWithoutExtension((Get-WebVideoPath -Id $Id)) ; total_lines = $cues.Count ; lines = $text.ToString() ; next_line = $next }
}

function Get-WebSubtitleCue {
	<#
		.SYNOPSIS
			番組の字幕を、始まる時刻、終わる時刻、文字の組にして返します。

		.OUTPUTS
			[Object]
			Start、End(ミリ秒)、Textの配列。読めなければ、理由の文字列。
	#>
	[OutputType([Object])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Id)
	$reason = Test-WebVideoReady
	if ($reason) { return $reason }
	$path = Get-WebVideoPath -Id $Id
	if (!$path) { return [String]$script:msg.McpVideoUnknown }
	$source = Read-WebSubtitle -Path (Resolve-WebVideoPath -Path $path) -Timing
	if (!$source) { return [String]$script:msg.McpSubtitleNone }
	return , @(foreach ($line in $source.Split("`n")) {
			$fields = $line.Split([Char[]]"`t", 3)
			[PSCustomObject]@{ Start = [Int64]$fields[0] ; End = [Int64]$fields[1] ; Text = $fields[2] }
		})
}

#----------------------------------------------------------------------
# 翻訳した字幕の保存
#----------------------------------------------------------------------
function Add-WebMcpTranslation {
	<#
		.SYNOPSIS
			AIが翻訳した字幕を保存します。何回かに分けて保存でき、同じ番号の行は、置き換えます。

		.PARAMETER Id
			番組の番号。

		.PARAMETER Language
			翻訳した言語(en、zh-TWなど)。

		.PARAMETER Line
			「番号: 翻訳した文字」の配列。空なら、その言語の翻訳を消します。

		.OUTPUTS
			[Object]
			保存できなければ、理由の文字列。
	#>
	[OutputType([Object])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Id,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Language,
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][Object[]]$Line
	)
	# ファイルの名前に使うので、決まった形だけを受け付ける
	if ($Language -cnotmatch '\A[a-z]{2,3}(?:-[A-Za-z0-9]{2,8})?\z') { return [String]$script:msg.McpTranslationLanguage }
	$cues = Get-WebSubtitleCue -Id $Id
	if ($cues -is [String]) { return $cues }
	$videoPath = Get-WebVideoPath -Id $Id
	$path = Get-WebTranslationPath -VideoPath $videoPath -Language $Language
	$name = [System.IO.Path]::GetFileNameWithoutExtension($videoPath)
	if ($Line.Count -eq 0) {
		if ([System.IO.File]::Exists($path)) { [System.IO.File]::Delete($path) }
		Add-WebLog -Type 'Information' -Text ([String]$script:msg.McpTranslationClearLog -f $name, $Language)
		return [Ordered]@{ result = 'cleared' ; title = $name }
	}
	$rows = [System.Collections.Generic.List[String]]::new()
	foreach ($entry in $Line) {
		if (($entry -isnot [String]) -or ($entry -notmatch '\A\s*(\d{1,6})\s*[:：]\s*(.+)\z')) { return [String]$script:msg.McpTranslationInvalid }
		$number = [Int]$Matches[1]
		$text = ($Matches[2] -replace '[\p{Cc}\s]+', ' ').Trim()
		if (($number -lt 1) -or ($number -gt $cues.Count)) { return ([String]$script:msg.McpTranslationOutside -f $number, $cues.Count) }
		if ($text.Length -gt $script:webTranslationMaxLine) { $text = $text.Substring(0, $script:webTranslationMaxLine) + '…' }
		$cue = $cues[$number - 1]
		$rows.Add(('{0}{1}{2}{1}{3}' -f $cue.Start, "`t", $cue.End, $text))
	}
	[System.IO.Directory]::CreateDirectory($script:translationDir) | Out-Null
	if (!(Add-WebNoteLine -Path $path -Text ($rows -join "`n"))) { return [String]$script:msg.WebFileBusy }
	$saved = Read-WebTranslation -Path $path
	# まだ翻訳していない行。AIが、残りを続けられるように返す
	$missing = @(for ($i = 0 ; $i -lt $cues.Count ; $i++) { if (!$saved.ContainsKey($cues[$i].Start)) { $i + 1 } })
	if ($missing.Count -eq 0) { Add-WebLog -Type 'Information' -Text ([String]$script:msg.McpTranslationLog -f $name, $Language) }
	return [Ordered]@{ result = 'saved' ; title = $name ; finished = $missing.Count -eq 0 ; missing_count = $missing.Count ; first_missing_line = $(if ($missing.Count -gt 0) { $missing[0] } else { $null }) }
}

#----------------------------------------------------------------------
# 翻訳した字幕を画面に渡す
#----------------------------------------------------------------------
function New-WebTranslationResponse {
	<#
		.SYNOPSIS
			翻訳した字幕を、ブラウザーが表示できる形(WebVTT)で返します。

		.OUTPUTS
			[PSCustomObject]
			New-WebResponseが返す応答のオブジェクト。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'オブジェクトを作るだけで、システムの状態は変更しない')]
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Id,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Language
	)
	if ($Language -cnotin (Get-WebTranslationLanguage -Id $Id)) { return (New-WebJsonResponse -Status 404 -Data @{ error = 'not found' }) }
	$cues = Read-WebTranslation -Path (Get-WebTranslationPath -VideoPath (Get-WebVideoPath -Id $Id) -Language $Language)
	$text = [System.Text.StringBuilder]::new("WEBVTT`n")
	foreach ($cue in $cues.GetEnumerator()) {
		$body = $cue.Value[1].Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;')
		$text.Append("`n").Append([TimeSpan]::FromMilliseconds($cue.Key).ToString('hh\:mm\:ss\.fff')).Append(' --> ').Append([TimeSpan]::FromMilliseconds($cue.Value[0]).ToString('hh\:mm\:ss\.fff')).Append("`n").Append($body).Append("`n") | Out-Null
	}
	return (New-WebResponse -ContentType 'text/vtt; charset=utf-8' -Bytes ([System.Text.Encoding]::UTF8.GetBytes($text.ToString())))
}

#endregion 字幕の翻訳
