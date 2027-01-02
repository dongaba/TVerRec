###################################################################################
#
#		TVerRec固有関数スクリプト(再配信された番組の判定)
#
###################################################################################
<#
	.SYNOPSIS
		保存した番組の一覧の記録と、再配信された同じ話かどうかの判定の関数を定義します。

	.DESCRIPTION
		TVerでは、同じ話が、放送日とエピソードIDを変えて、もう一度配信されることがあります。
		ダウンロード履歴は一定の日数で消えるため、保存した番組を別のファイル(db/saved_episode.csv)に残し、それと比べて判定します。
		$script:skipRebroadcastEpisodeが有効なときだけ、記録と判定を行います。

	.NOTES
		このファイルはtverrec_functions.ps1から読み込まれます。
		単体で読み込まず、tverrec_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

# 番組の長さの違いがこの秒数以上なら、別の番組とみなす
$script:rebroadcastDurationTolerance = 120
# 比べるために変換した、シリーズ名とシーズン名の控え
$script:rebroadcastKeyCache = [Hashtable]::new([StringComparer]::Ordinal)

#region 再配信の判定
#----------------------------------------------------------------------
# 題名を比べやすい形に変換
#----------------------------------------------------------------------
function ConvertTo-RebroadcastTitle {
	<#
		.SYNOPSIS
			番組の題名を、書き方の違いを除いて比べられる形にします。

		.DESCRIPTION
			全角と半角、空白、かっこ、記号の違いと、「第7話」「#7」などの話数、【】に入った宣伝を取り除きます。
			「Vol.7」「No.7」「7話」は、話数ではないこと(「No.1決定戦」「全7話」など)もあるので、ほかに話数がなく、次の場所にあるときだけ、話数とみなします。
			「Vol.7」はどこでも、「No.7」は題名の最初か最後、「7話」は題名の最初。「1〜3話」のような範囲は、話数とみなしません。
			ただし、【】の中が、前編・後編、「完全版」、数字、本編ではないことを表す言葉(【予告】など)のときは、別の番組を同じとみなさないように残します。

		.PARAMETER Title
			番組の題名を指定します。

		.OUTPUTS
			[PSCustomObject]
			Text(比べるための題名)、Number(題名に書かれた話数。複数なら「,」でつなぐ。なければ空文字)、Loose(話数が「Vol.7」「No.7」「7話」の書き方なら$true)。
	#>
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$Title)
	if ([String]::IsNullOrWhiteSpace($Title)) { return [PSCustomObject]@{ Text = '' ; Number = '' ; Loose = $false } }
	$text = $Title.Normalize([Text.NormalizationForm]::FormKC)
	$text = [Regex]::Replace($text, '【([^】]*)】', {
			Param ($Tag)
			if (($Tag.Groups[1].Value -match '\d|[前中後][編篇]|[上中下]巻|版|未公開|カット|完結') -or (Get-NonMainEpisodeTag -Name $Tag.Value)) { return $Tag.Value }
			return ' '
		})
	$numberPattern = '第\s*(\d+)\s*[話回夜章週]|[#♯]\s*(\d+)|(?<![a-z])(?:episode|ep)\.?\s*(\d+)'
	$numbers = foreach ($match in [Regex]::Matches($text, $numberPattern, 'IgnoreCase')) { [String][Int64]($match.Groups[1].Value + $match.Groups[2].Value + $match.Groups[3].Value) }
	$isLoose = $false
	if (!$numbers) {
		# 題名の最初(【】の後も含む)と、話数の後に続く文字。後に文字が続くもの(「No.1決定戦」「1話から」)と、範囲(「Vol.1〜3」)は、話数とみなさない
		$head = '(?<=^(?:[\s\[(「『]|【[^】]*】)*)'
		$tail = '(?=$|[\s\])」』「『(:])(?!\s*[~〜\-–&・,、]\s*\d)'
		$loosePattern = '(?<![a-z])vol\.?\s*(\d+)(?![\d.]*\d|\s*[~〜\-–&・,、]\s*(?:vol\.?\s*)?\d)|{0}no\.?\s*(\d+){1}|(?<=[\s\[(「『])no\.?\s*(\d+)(?=[\s\])」』]*$)|{0}(\d+)\s*話{1}' -f $head, $tail
		$numbers = foreach ($match in [Regex]::Matches($text, $loosePattern, 'IgnoreCase')) { [String][Int64]($match.Groups[1].Value + $match.Groups[2].Value + $match.Groups[3].Value + $match.Groups[4].Value) }
		$isLoose = [Bool]$numbers
		$numberPattern = $loosePattern
	}
	$text = [Regex]::Replace($text, $numberPattern, ' ', 'IgnoreCase')
	# 文字と数字以外(空白、かっこ、記号)を取り除く
	$text = ($text -replace '[^\p{L}\p{M}\p{N}ー]').ToLowerInvariant()
	return [PSCustomObject]@{ Text = $text ; Number = (@($numbers) -join ',') ; Loose = $isLoose }
}

#----------------------------------------------------------------------
# 保存した番組の一覧の読み込み
#----------------------------------------------------------------------
function Import-SavedEpisode {
	<#
		.SYNOPSIS
			保存した番組の一覧を読み込みます。ファイルがなければ、ダウンロード履歴にある保存済みの番組から作ります。

		.DESCRIPTION
			結果は$script:savedEpisodesに入れて、使い回します。
			ById(エピソードIDごとの記録)と、BySeries(シリーズごとのエピソードID)を持ちます。
			題名を比べやすい形にするには時間がかかるため、ここではせずに、同じシリーズの番組を調べるときに行います。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param ()
	if ((Test-Path Variable:Script:savedEpisodes) -and ($null -ne $script:savedEpisodes)) { return }
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$loaded = @{ ById = @{} ; BySeries = @{} ; Parsed = @{} }
	# * ロックファイルがないと、ロックできずに待ち続けてしまう
	if (!(Test-Path -LiteralPath $script:savedEpisodeLockFilePath -PathType Leaf)) { New-Item -ItemType File -Path $script:savedEpisodeLockFilePath -ErrorAction SilentlyContinue | Out-Null }
	Wait-FileLock $script:savedEpisodeLockFilePath
	try {
		if (Test-Path -LiteralPath $script:savedEpisodeFilePath -PathType Leaf) { $records = @(Import-Csv -LiteralPath $script:savedEpisodeFilePath -Encoding UTF8 -ErrorAction Stop) }
		else {
			$records = @(if (Test-Path -LiteralPath $script:histFilePath -PathType Leaf) {
					foreach ($hist in @(Get-LatestHistoryCached)) {
						if (!$hist -or ($hist.videoPath -eq '-- IGNORED --') -or ($hist.videoName -in @('-- IGNORED --', '-- SKIPPED --')) -or ($hist.videoValidated -eq '3')) { continue }
						# 履歴には話数の列がないので、ファイル名から読み取る(ファイル名に話数を入れない設定なら、分からないままにする)
						$episodeNum = if ([String]$hist.videoName -cmatch '(?:^| )Ep(\d+) ') { $Matches[1] } else { '' }
						New-SavedEpisodeRecord -EpisodeID ([String]$hist.videoPage).Split('/')[-1] -Series $hist.series -Season $hist.season -EpisodeNum $episodeNum -Title $hist.title -BroadcastDate $hist.broadcastDate -Time $hist.downloadDate
					}
				})
			# 途中で止まっても、半端なファイルを残さないように、別名で書いてから置き換える
			if ($records.Count -ne 0) {
				$tempPath = '{0}.{1}.tmp' -f $script:savedEpisodeFilePath, $PID
				$records | Export-Csv -LiteralPath $tempPath -Encoding UTF8 -ErrorAction Stop
				[System.IO.File]::Move($tempPath, $script:savedEpisodeFilePath)
			}
		}
	} finally { Unlock-File $script:savedEpisodeLockFilePath | Out-Null }
	foreach ($record in $records) { Add-SavedEpisodeIndex -Index $loaded -Record $record }
	$script:savedEpisodes = $loaded
}

#----------------------------------------------------------------------
# 保存した番組の記録の作成
#----------------------------------------------------------------------
function New-SavedEpisodeRecord {
	<#
		.SYNOPSIS
			保存した番組の一覧に書き込む、1件分の記録を作ります。

		.OUTPUTS
			[PSCustomObject]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'オブジェクトを作るだけで、状態を変更しない')]
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][String]$EpisodeID,
		[String]$State = 'saved',
		[String]$Series = '',
		[String]$Season = '',
		[String]$EpisodeNum = '',
		[String]$Title = '',
		[String]$BroadcastDate = '',
		[String]$Duration = '',
		[String]$Time = (Get-TimeStamp)
	)
	return [PSCustomObject]@{ time = $Time ; state = $State ; episodeID = $EpisodeID ; series = $Series ; season = $Season ; episodeNum = $EpisodeNum ; title = $Title ; broadcastDate = $BroadcastDate ; duration = $Duration }
}

#----------------------------------------------------------------------
# 保存した番組の索引
#----------------------------------------------------------------------
function ConvertTo-RebroadcastKey {
	<#
		.SYNOPSIS
			シリーズ名やシーズン名を、全角と半角、空白、記号の違いを除いて比べられる形にします。同じ名前が何度も出てくるため、結果を使い回します。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$Name)
	if (!$Name) { return '' }
	if (!$script:rebroadcastKeyCache.ContainsKey($Name)) { $script:rebroadcastKeyCache[$Name] = ($Name.Normalize([Text.NormalizationForm]::FormKC) -replace '[^\p{L}\p{M}\p{N}ー]').ToLowerInvariant() }
	return $script:rebroadcastKeyCache[$Name]
}

function Add-SavedEpisodeIndex {
	<#
		.SYNOPSIS
			保存した番組の記録を、索引に反映します。同じ番組の記録が複数あるときは、後のものを使います。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][Hashtable]$Index,
		[Parameter(Mandatory = $true)][PSCustomObject]$Record
	)
	$id = [String]$Record.episodeID
	if (!$id) { return }
	if ($Record.state -ne 'saved') { $Index.ById.Remove($id) ; return }
	$Index.ById[$id] = $Record
	$key = ConvertTo-RebroadcastKey -Name $Record.series
	if (!$Index.BySeries.ContainsKey($key)) { $Index.BySeries[$key] = [System.Collections.Generic.HashSet[String]]::new() }
	$Index.BySeries[$key].Add($id) | Out-Null
}

#----------------------------------------------------------------------
# 再配信された同じ話の検索
#----------------------------------------------------------------------
function Find-SavedBroadcast {
	<#
		.SYNOPSIS
			番組が、保存済みの話の再配信なら、保存済みの番組の記録を返します。

		.DESCRIPTION
			シリーズ・シーズン・題名・話数が同じで、放送日だけが違う番組を、再配信とみなします。
			話数は、両方で分かるときだけ比べます。題名がない(またはシリーズ名と同じ)番組は、両方の話数が分かって同じときだけ、再配信とみなします。
			題名の話数が「Vol.7」「No.7」「7話」の書き方のときは、話数ではないおそれがあるので、両方の話数が分かり、番組情報の話数も食い違わないときだけ、再配信とみなします。
			長さが2分以上違う番組は、別の編集(特別版など)とみなします。
			放送日が同じでエピソードIDだけが違う番組は、再配信ではなくIDの変更なので、対象にしません($script:downloadWhenEpisodeIdChangedに従います)。

		.PARAMETER VideoInfo
			番組の情報を指定します。

		.OUTPUTS
			[PSCustomObject]
			保存済みの番組の記録。なければ$null。
	#>
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$VideoInfo)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	try { Import-SavedEpisode }
	catch { Write-Warning ($script:msg.SavedEpisodeFailed) ; Write-Warning ('　{0}' -f $_.Exception.Message) ; return $null }
	$seriesKey = ConvertTo-RebroadcastKey -Name $VideoInfo.seriesName
	if (!$script:savedEpisodes.BySeries.ContainsKey($seriesKey)) { return $null }
	# 比べるための題名と話数。題名に話数がなければ、番組情報の話数を使う。題名がシリーズ名と同じなら、題名がないのと同じ
	$parse = {
		Param ([String]$Title, [String]$EpisodeNum)
		$parsed = ConvertTo-RebroadcastTitle -Title $Title
		if (!$parsed.Number -and ($EpisodeNum -match '^\d+$')) { $parsed.Number = $EpisodeNum.TrimStart('0') }
		if ($parsed.Text -eq $seriesKey) { $parsed.Text = '' }
		return $parsed
	}
	$seasonKey = ConvertTo-RebroadcastKey -Name $VideoInfo.seasonName
	$title = & $parse $VideoInfo.episodeName $VideoInfo.episodeNum
	$duration = if ($VideoInfo.PSObject.Properties['duration']) { [String]$VideoInfo.duration } else { '' }
	foreach ($id in $script:savedEpisodes.BySeries[$seriesKey]) {
		$record = $script:savedEpisodes.ById[$id]
		if (!$record -or ($id -ceq $VideoInfo.episodeID) -or ($record.broadcastDate -eq $VideoInfo.broadcastDate)) { continue }
		if ((ConvertTo-RebroadcastKey -Name $record.season) -ne $seasonKey) { continue }
		if (($duration -match '^\d+$') -and ($record.duration -match '^\d+$') -and ([Math]::Abs([Int64]$duration - [Int64]$record.duration) -ge $script:rebroadcastDurationTolerance)) { continue }
		$parsedID = '{0}|{1}' -f $id, $record.title
		if (!$script:savedEpisodes.Parsed.ContainsKey($parsedID)) { $script:savedEpisodes.Parsed[$parsedID] = & $parse $record.title $record.episodeNum }
		$savedTitle = $script:savedEpisodes.Parsed[$parsedID]
		if ($savedTitle.Text -ne $title.Text) { continue }
		if ($title.Number -and $savedTitle.Number) { if ($title.Number -ne $savedTitle.Number) { continue } }
		elseif (!$title.Text -or $title.Loose -or $savedTitle.Loose) { continue }
		if (($title.Loose -or $savedTitle.Loose) -and ($VideoInfo.episodeNum -match '^\d+$') -and ($record.episodeNum -match '^\d+$') -and ([Int64]$VideoInfo.episodeNum -ne [Int64]$record.episodeNum)) { continue }
		return $record
	}
	return $null
}

#----------------------------------------------------------------------
# 保存した番組の記録・取り消し
#----------------------------------------------------------------------
function Write-SavedEpisode {
	<#
		.SYNOPSIS
			保存した番組の一覧に追記し、索引にも反映します。書き込めなくても、警告だけを表示して続けます。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][Object[]]$Record)
	Wait-FileLock $script:savedEpisodeLockFilePath
	try { $Record | Add-CsvRecordWithRetry -Path $script:savedEpisodeFilePath }
	finally { Unlock-File $script:savedEpisodeLockFilePath | Out-Null }
	foreach ($item in $Record) { Add-SavedEpisodeIndex -Index $script:savedEpisodes -Record $item }
}

function Add-SavedEpisode {
	<#
		.SYNOPSIS
			ダウンロードする番組を、保存した番組の一覧に記録します。

		.PARAMETER VideoInfo
			番組の情報を指定します。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$VideoInfo)
	if (!$script:skipRebroadcastEpisode) { return }
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	try {
		Import-SavedEpisode
		if ($script:savedEpisodes.ById.ContainsKey([String]$VideoInfo.episodeID)) { return }
		$duration = if ($VideoInfo.PSObject.Properties['duration']) { [String]$VideoInfo.duration } else { '' }
		Write-SavedEpisode -Record (New-SavedEpisodeRecord -EpisodeID $VideoInfo.episodeID -Series $VideoInfo.seriesName -Season $VideoInfo.seasonName -EpisodeNum $VideoInfo.episodeNum -Title $VideoInfo.episodeName -BroadcastDate $VideoInfo.broadcastDate -Duration $duration)
	} catch { Write-Warning ($script:msg.SavedEpisodeFailed) ; Write-Warning ('　{0}' -f $_.Exception.Message) }
}

function Remove-SavedEpisode {
	<#
		.SYNOPSIS
			ダウンロードに失敗した番組や、壊れていて削除した番組を、保存した番組の一覧から外します(次に再配信されたときに、ダウンロードするため)。

		.PARAMETER VideoPage
			番組のページのURLを指定します。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '一覧に追記するだけの内部関数のため')]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][String[]]$VideoPage)
	if (!$script:skipRebroadcastEpisode) { return }
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	try {
		Import-SavedEpisode
		$records = @(foreach ($page in $VideoPage) { $id = $page.Split('/')[-1] ; if ($script:savedEpisodes.ById.ContainsKey($id)) { New-SavedEpisodeRecord -EpisodeID $id -State 'lost' } })
		if ($records.Count -ne 0) { Write-SavedEpisode -Record $records }
	} catch { Write-Warning ($script:msg.SavedEpisodeFailed) ; Write-Warning ('　{0}' -f $_.Exception.Message) }
}
#endregion 再配信の判定
