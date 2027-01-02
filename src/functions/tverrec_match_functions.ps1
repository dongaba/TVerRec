###################################################################################
#
#		TVerRec固有関数スクリプト(ダウンロード済み・リスト登録済みの番組の除外)
#
###################################################################################
<#
	.SYNOPSIS
		ダウンロード済み・リスト登録済みの番組の除外の関数を定義します。

	.NOTES
		このファイルはtverrec_functions.ps1から読み込まれます。
		単体で読み込まず、tverrec_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#region ダウンロード対象判定処理
#----------------------------------------------------------------------
# ダウンロード対象キーワードの読み込み
#----------------------------------------------------------------------
function Read-KeywordList {
	<#
		.SYNOPSIS
			キーワードファイルからダウンロード対象のキーワードを読み込みます。

		.DESCRIPTION
			キーワードファイルからコメント行と空行を除いたキーワードを読み込み、
			配列として返します。

		.OUTPUTS
			[String[]] キーワードの配列

		.EXAMPLE
			$keywords = Read-KeywordList

		.NOTES
			この関数は以下の処理を行います：
			1. キーワードファイルをUTF8エンコーディングで読み込み
			2. コメント行（#で始まる行）と空行を除外
			3. 残りの行を配列として返す
	#>
	[OutputType([String[]])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$keywords = @()
	# コメントと空行を除いて抽出
	try { $keywords = @((Get-Content $script:keywordFilePath -Encoding UTF8 -ErrorAction Stop).Where({ $_ -notmatch '^\s*(#.*)?$' })) }
	catch { throw ($script:msg.LoadFailed -f $script:msg.KeywordFile) }
	return $keywords
}

#----------------------------------------------------------------------
# URLが既にダウンロード履歴に存在するかチェックし、存在しない番組だけ返す
#----------------------------------------------------------------------
function Invoke-HistoryMatchCheck {
	<#
		.SYNOPSIS
			指定されたエピソードIDがダウンロード履歴に存在するかチェックし、未ダウンロードのエピソードIDのみを返します。

		.DESCRIPTION
			指定されたエピソードIDのリストとダウンロード履歴を比較し、まだダウンロードされていない
			エピソードIDのみを返します。また、既にダウンロード済みのエピソードIDの数も返します。

		.PARAMETER EpisodeLinks
			チェック対象のエピソードIDのリストを指定します。

		.OUTPUTS
			[String[]]
			未ダウンロードのエピソードIDの配列と、既にダウンロード済みのエピソードIDの数を含む配列。

		.EXAMPLE
			$result = Invoke-HistoryMatchCheck -EpisodeLinks @("epXXXXXXXX", "epYYYYYYYY")

		.NOTES
			この関数は以下の処理を行います：
			1. 最新のダウンロード履歴を取得
			2. 履歴に存在するエピソードIDを抽出
			3. 指定されたエピソードIDのリストと履歴を比較
			4. 未ダウンロードのエピソードIDとダウンロード済みの数を返す
	#>
	[OutputType([String[]])]
	Param ([Parameter(Mandatory = $true)][String[]]$EpisodeLinks)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# エピソードIDがすでにダウンロード履歴に存在する場合は検索結果から除外
	return (Select-UnregisteredEpisodeID -EpisodeLinks $EpisodeLinks -IdSets @(Get-DownloadedEpisodeIDSet))
}

#----------------------------------------------------------------------
# URLが既にダウンロードリストに存在するかチェックし、存在しない番組だけ返す
#----------------------------------------------------------------------
function Invoke-ListMatchCheck {
	<#
		.SYNOPSIS
			指定されたエピソードIDがダウンロードリストに存在するかチェックし、未登録のエピソードIDのみを返します。

		.DESCRIPTION
			指定されたエピソードIDのリストとダウンロードリストを比較し、まだ登録されていない
			エピソードIDのみを返します。また、既に登録済みのエピソードIDの数も返します。

		.PARAMETER ResultLinks
			チェック対象のエピソードIDのリストを指定します。

		.OUTPUTS
			[String[]]
			未登録のエピソードIDの配列と、既に登録済みのエピソードIDの数を含む配列。

		.EXAMPLE
			$result = Invoke-ListMatchCheck -ResultLinks @("epXXXXXXXX", "epYYYYYYYY")

		.NOTES
			この関数は以下の処理を行います：
			1. ダウンロードリストファイルを読み込み
			2. リストに存在するエピソードIDを抽出
			3. 指定されたエピソードIDのリストと比較
			4. 未登録のエピソードIDと登録済みの数を返す
	#>
	[OutputType([String[]])]
	Param ([Parameter(Mandatory = $true)][Alias('links')][String[]]$ResultLinks)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# エピソードIDがすでにダウンロードリストに存在する場合は検索結果から除外
	return (Select-UnregisteredEpisodeID -EpisodeLinks $ResultLinks -IdSets @(Get-ListedEpisodeIDSet))
}

#----------------------------------------------------------------------
# URLが既にダウンロードリストまたはダウンロード履歴に存在するかチェックし、存在しない番組だけ返す
#----------------------------------------------------------------------
function Invoke-HistoryAndListMatchCheck {
	<#
		.SYNOPSIS
			指定されたエピソードIDがダウンロードリストまたはダウンロード履歴に存在するかチェックし、未登録のエピソードIDのみを返します。

		.DESCRIPTION
			指定されたエピソードIDのリストとダウンロードリスト、ダウンロード履歴を比較し、
			まだ登録されていないエピソードIDのみを返します。また、既に登録済みのエピソードIDの数も返します。

		.PARAMETER ResultLinks
			チェック対象のエピソードIDのリストを指定します。

		.OUTPUTS
			[String[]]
			未登録のエピソードIDの配列と、既に登録済みのエピソードIDの数を含む配列。

		.EXAMPLE
			$result = Invoke-HistoryAndListMatchCheck -ResultLinks @("epXXXXXXXX", "epYYYYYYYY")

		.NOTES
			この関数は以下の処理を行います：
			1. ダウンロードリストファイルを読み込み
			2. ダウンロード履歴ファイルを読み込み
			3. 両方のリストをマージ
			4. 指定されたエピソードIDのリストと比較
			5. 未登録のエピソードIDと登録済みの数を返す
	#>
	[OutputType([String[]])]
	Param ([Parameter(Mandatory = $true)][Alias('links')][String[]]$ResultLinks)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# エピソードIDがすでにダウンロードリストかダウンロード履歴に存在する場合は検索結果から除外
	return (Select-UnregisteredEpisodeID -EpisodeLinks $ResultLinks -IdSets @((Get-ListedEpisodeIDSet), (Get-DownloadedEpisodeIDSet)))
}

#----------------------------------------------------------------------
# ダウンロード済みのエピソードIDの集合を取得
#----------------------------------------------------------------------
function Get-DownloadedEpisodeIDSet {
	<#
		.SYNOPSIS
			ダウンロード履歴にあるエピソードIDの集合(HashSet)を返します。

		.DESCRIPTION
			字幕の再確認の対象は「ダウンロード済み」に含めません。
			`$script:histCache`が設定されている場合(一括ダウンロード・リスト作成中)は、作成したHashSetを`$script:histIdSet`に保存して使い回し、
			キーワードごとに履歴の全件処理が走るのを避けます。

		.OUTPUTS
			[System.Collections.Generic.HashSet[String]] 大文字小文字を区別しないエピソードIDの集合
	#>
	[OutputType([System.Collections.Generic.HashSet[String]])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$useCache = (Test-Path Variable:Script:histCache) -and ($null -ne $script:histCache)
	if ($useCache) {
		Sync-LatestHistoryCache	# 他のPCなどが履歴を更新していれば、ダウンロード済みIDも作り直す
		if ((Test-Path Variable:Script:histIdSet) -and ($null -ne $script:histIdSet)) { return , $script:histIdSet }
	}
	$histFileData = @(Remove-SubtitleRecheckTarget @(Get-LatestHistoryCached))	# 字幕の再確認の対象は「ダウンロード済み」に含めない
	# * Compare-Objectと同様に大文字小文字を区別しない
	$histIdSet = [System.Collections.Generic.HashSet[String]]::new([System.StringComparer]::OrdinalIgnoreCase)
	foreach ($histRecord in $histFileData.Where({ $_ -and $_.videoPage })) { $histIdSet.Add($histRecord.videoPage.Replace('https://tver.jp/episodes/', '')) | Out-Null }
	if ($useCache) { $script:histIdSet = $histIdSet }
	return , $histIdSet
}

#----------------------------------------------------------------------
# ダウンロードリストに登録済みのエピソードIDの集合を取得
#----------------------------------------------------------------------
function Get-ListedEpisodeIDSet {
	<#
		.SYNOPSIS
			ダウンロードリストにあるエピソードIDの集合(HashSet)を返します。

		.DESCRIPTION
			#で始まるダウンロード対象外の番組も、#を除いたエピソードIDで登録済みとして扱います。

		.OUTPUTS
			[System.Collections.Generic.HashSet[String]] 大文字小文字を区別しないエピソードIDの集合
	#>
	[OutputType([System.Collections.Generic.HashSet[String]])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$listIdSet = [System.Collections.Generic.HashSet[String]]::new([System.StringComparer]::OrdinalIgnoreCase)
	foreach ($listRecord in @(Read-DownloadList)) { if ($listRecord.EpisodeID) { $listIdSet.Add($listRecord.EpisodeID.Replace('#', '')) | Out-Null } }
	return , $listIdSet
}

#----------------------------------------------------------------------
# エピソードIDの集合に含まれない番組だけを返す
#----------------------------------------------------------------------
function Select-UnregisteredEpisodeID {
	<#
		.SYNOPSIS
			指定されたエピソードIDのうち、いずれの集合にも含まれないものと、含まれる件数を返します。

		.PARAMETER EpisodeLinks
			チェック対象のエピソードIDのリストを指定します。

		.PARAMETER IdSets
			登録済みのエピソードIDの集合(HashSet)の配列を指定します。

		.OUTPUTS
			[Object[]] 未登録のエピソードIDの配列と、登録済みの件数
	#>
	[OutputType([Object[]])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][String[]]$EpisodeLinks,
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][Object[]]$IdSets
	)
	$videoLinks = [System.Collections.Generic.List[String]]::new()
	$processedCount = 0
	foreach ($episodeLink in $EpisodeLinks) {
		$registered = $false
		foreach ($idSet in $IdSets) { if ($idSet.Contains($episodeLink)) { $registered = $true ; break } }
		if ($registered) { $processedCount++ } else { $videoLinks.Add($episodeLink) }
	}
	return @($videoLinks.ToArray(), $processedCount)
}

#----------------------------------------------------------------------
# 検索結果の件数表示用メッセージを作成(新規と字幕の再確認を分けて表示)
#----------------------------------------------------------------------
function Get-VideoCountMessage {
	<#
		.SYNOPSIS
			ダウンロード対象の件数メッセージを返します。

		.DESCRIPTION
			ダウンロード対象のうち、履歴に字幕なし(subtitle=0)で記録されている番組(字幕の再確認の対象)を数え、
			未ダウンロードの番組と分けて表示します。字幕の再確認の対象がない場合は、従来どおりの表示です。

		.PARAMETER EpisodeIDs
			ダウンロード対象のエピソードIDを指定します。

		.PARAMETER ProcessedCount
			処理済の件数を指定します。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][Object[]]$EpisodeIDs,
		[Parameter(Mandatory = $true)][Int]$ProcessedCount
	)
	$total = $EpisodeIDs.Count
	$recheckCount = 0
	# * 索引で検索できるキャッシュ有効時のみ数える(無効時は履歴の全件読み込みが番組ごとに走るため)
	if (($total -ne 0) -and (Test-SubtitleTrackingEnabled) -and (Test-LatestHistoryCacheActive)) {
		foreach ($episodeID in $EpisodeIDs) {
			$record = Get-LatestHistoryRecord -VideoPage ('https://tver.jp/episodes/{0}' -f $episodeID)
			if ($record -and $record.PSObject.Properties['subtitle'] -and ($record.subtitle -eq '0')) { $recheckCount++ }
		}
	}
	if ($recheckCount -eq 0) {
		if ($total -eq 0) { return ($script:msg.VideoCountWhenZero -f $total, $ProcessedCount) }
		return ($script:msg.VideoCountNonZero -f $total, $ProcessedCount)
	}
	return ($script:msg.VideoCountWithRecheck -f ($total - $recheckCount), $recheckCount, $ProcessedCount)
}
#----------------------------------------------------------------------
# 配信がもうすぐ終わる、まだ保存していない番組を探す
#----------------------------------------------------------------------
function Find-ExpiringEpisode {
	<#
		.SYNOPSIS
			有効なキーワードに合う番組のうち、配信がもうすぐ終わり、ダウンロード履歴にないものを、終わる順に返します。何もダウンロードしません。

		.PARAMETER Days
			何日以内に終わるものを返すか。

		.OUTPUTS
			[PSCustomObject]
			Episodes(EpisodeID、Series、Title、Media、Keyword、EndAt(UNIX秒)、Ignored(ダウンロード対象外リストに合うか、保存しない設定にしている、本編ではない番組かどうか))。
	#>
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $true)][Int]$Days)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# シリーズ・シーズン・タレントのAPI結果は、キーワードをまたいで使い回す
	$script:searchCache = @{}
	$keywordMap = [Ordered]@{}
	# 字幕の再確認の対象も、保存してあるので除く
	$saved = [System.Collections.Generic.HashSet[String]]::new([String[]]@((Get-LatestHistory).Where({ $_ -and $_.videoPage }).ForEach({ $_.videoPage.Replace('https://tver.jp/episodes/', '') })), [StringComparer]::OrdinalIgnoreCase)
	foreach ($line in @(Read-KeywordList)) {
		$genreRule = Split-KeywordGenre -Keyword (Remove-TabSpace $line).Replace('https://tver.jp/', '').Trim()
		$keyword = Get-ContentWoComment($genreRule.Keyword)
		$ids = @(@(Get-VideoLinksFromKeyword $keyword).Where({ $_ -and !$saved.Contains($_) }))
		if (($genreRule.Include.Count -or $genreRule.Exclude.Count) -and $ids.Count) { $ids = @((Select-EpisodeByGenre -EpisodeID $ids -Include $genreRule.Include -Exclude $genreRule.Exclude).EpisodeID) }
		foreach ($id in $ids) { if (!$keywordMap.Contains($id)) { $keywordMap[$id] = $keyword } }
	}
	if ($keywordMap.Count -eq 0) { return [PSCustomObject]@{ Episodes = @() } }
	$now = [DateTimeOffset]::UtcNow
	$limit = $now.AddDays($Days).ToUnixTimeSeconds()
	$targets = @(foreach ($id in $keywordMap.Keys) {
			$endAt = [Int64]$script:videoEndAtMap[$id]
			# 終わる日時が分からないもの(0)は、番組情報で確かめる
			if (($endAt -eq 0) -or (($endAt -gt $now.ToUnixTimeSeconds()) -and ($endAt -le $limit))) { [PSCustomObject]@{ ID = $id ; EndAt = $endAt } }
		})
	# 終わる日時が分からないものは後に回す(多いときに、もうすぐ終わると分かっている番組が、件数の上限からあふれないように)
	$targets = @($targets | Sort-Object -Property { $_.EndAt -eq 0 }, EndAt | Select-Object -First 300)
	$ignoreTitles = @(Read-IgnoreList)
	$chunkSize = 20
	$episodes = @(for ($i = 0 ; $i -lt $targets.Count ; $i += $chunkSize) {
			$chunk = @($targets[$i..([Math]::Min($i + $chunkSize, $targets.Count) - 1)])
			Request-VideoInfoBatch -EpisodeIDs @($chunk.ID)
			foreach ($target in $chunk) {
				$response = $script:videoInfoPrefetch[$target.ID]
				$endAt = $target.EndAt
				if ($endAt -eq 0) { $endAt = [Int64](Get-JsonProperty $response @('episode', 'view_status', 'end_at')) }
				if (($endAt -le $now.ToUnixTimeSeconds()) -or ($endAt -gt $limit)) { continue }
				$info = Get-VideoInfo -EpisodeID $target.ID
				if ($null -eq $info) { continue }
				Format-VideoFileInfo $info
				# 本編ではない番組を保存しない設定なら、それも、わざと保存していないものとして扱う
				$isIgnored = [Boolean](Get-NonMainEpisodeTag -Name @($info.episodeName, $info.seriesName) -Kind @(Get-NonMainEpisodeKind))
				foreach ($ignoreTitle in $ignoreTitles) { if (Test-IgnoreMatch -Pattern $ignoreTitle -Target @($info.fileName, $info.seriesName) -Mode Wildcard) { $isIgnored = $true ; break } }
				[PSCustomObject]@{ EpisodeID = $target.ID ; Series = $info.seriesName ; Title = $info.episodeName ; Media = $info.mediaName ; Keyword = $keywordMap[$target.ID] ; EndAt = $endAt ; Ignored = $isIgnored }
			}
		})
	Clear-VideoInfoPrefetch
	$script:searchCache = $null
	return [PSCustomObject]@{ Episodes = @($episodes | Sort-Object -Property EndAt) }
}

#----------------------------------------------------------------------
# キーワードに合う、配信中の番組を数える
#----------------------------------------------------------------------
function Measure-KeywordEpisode {
	<#
		.SYNOPSIS
			キーワードに合う、TVerで配信中の番組の数を返します。何もダウンロードしません。

		.DESCRIPTION
			ダウンロード済みの番組と、ダウンロード対象外の番組も数えます。
			タグは、番組の一覧を取得せずに、TVerの示す件数を使います(数千件のタグでも、問い合わせは1回)。
			ジャンルの条件(Split-KeywordGenreを参照)があれば、合う番組だけを数えます。

		.PARAMETER Keyword
			キーワード。コメントは含めません。

		.OUTPUTS
			[Int] 番組の数。TVerに問い合わせできなければ-1。
	#>
	[OutputType([Int])]
	Param ([Parameter(Mandatory = $true)][String]$Keyword)
	Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $Keyword)
	$genreRule = Split-KeywordGenre -Keyword $Keyword 3>$null
	$hasGenre = [Boolean]($genreRule.Include.Count + $genreRule.Exclude.Count)
	if (!$hasGenre -and ($genreRule.Keyword -cmatch '^tag/(\w+)$')) {
		# 分かっている番組の数を最大にすると、件数だけを調べて、一覧は取得しない
		$count = (Get-TagEpisodeList -Tag $Matches[1] -KnownCount ([Int]::MaxValue)).TotalCount
		if ($count -gt 0) { return $count }
	}
	# 問い合わせに失敗したときは、例外にならず警告だけが出るので、警告があれば、番組がないのではなく、失敗とみなす
	# * 配信が終わった番組では、404が返る。これは失敗ではなく、番組がないとみなす
	$output = @(Get-VideoLinksFromKeyword -Keyword $genreRule.Keyword 3>&1)
	$ids = @($output.Where({ $_ -is [String] }))
	if ($ids.Count -eq 0) { return $(if ($output.Where({ ($_ -is [System.Management.Automation.WarningRecord]) -and ($_.Message -notmatch '\b404\b') }).Count) { -1 } else { 0 }) }
	if (!$hasGenre) { return $ids.Count }
	$result = Select-EpisodeByGenre -EpisodeID $ids -Include $genreRule.Include -Exclude $genreRule.Exclude
	if ($result.Unknown -eq $ids.Count) { return -1 }
	return $result.EpisodeID.Count
}

#endregion ダウンロード対象判定処理

#----------------------------------------------------------------------
# キーワードに付けたジャンルの条件
#----------------------------------------------------------------------
# TVerの番組のジャンル(contents-apiのgenresのIDと名前)
$script:tverGenreName = [Ordered]@{ drama = 'ドラマ' ; variety = 'バラエティ' ; news_documentary = '報道', 'ドキュメンタリー' ; anime = 'アニメ', 'ヒーロー' ; sports = 'スポーツ' ; other = 'その他' }
# TVerのジャンルの名前とは違うが、使われそうな書き方
$script:tverGenreAlias = @{ 'ニュース' = '報道' ; 'バラエティー' = 'バラエティ' ; '特撮' = 'ヒーロー' }

function Split-KeywordGenre {
	<#
		.SYNOPSIS
			キーワードの行を、キーワードと、ジャンルの条件、保存先に分けます。

		.DESCRIPTION
			キーワードの後に空白を入れて「genre:ドラマ」と書くと、そのジャンルの番組だけ、「-genre:報道」と書くと、そのジャンルを除いた番組だけが対象になります。
			ジャンルは「,」「、」「／」で区切って、いくつも書けます。コメント(「#」の後)に書いたものは、条件とみなしません。
			TVerにないジャンルの名前があるときは、使える名前を警告として表示します。
			「to:アニメ」と書くと、その番組を、設定で「アニメ」という名前を付けた保存先($script:namedSaveDir)に移します。

		.PARAMETER Keyword
			キーワードの行を指定します。

		.OUTPUTS
			[PSCustomObject]
			Keyword(ジャンルの条件と保存先を除いた行)、Include(対象にするジャンル)、Exclude(除くジャンル)、Destination(保存先の名前。なければ空文字)。

		.EXAMPLE
			Split-KeywordGenre -Keyword '刑事 genre:ドラマ'
	#>
	[CmdletBinding()]
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Keyword)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$pattern = '(?<=\S)\s+([-－]?)genre[:：]([^\s#]*)'
	$body, $comment = $Keyword -split '(?=#)', 2
	$include = [System.Collections.Generic.List[String]]::new()
	$exclude = [System.Collections.Generic.List[String]]::new()
	$knownNames = @($script:tverGenreName.Keys) + @($script:tverGenreName.Values.ForEach({ $_ }))
	foreach ($match in [Regex]::Matches($body, $pattern, 'IgnoreCase')) {
		foreach ($genre in ($match.Groups[2].Value -split '[,，、／/]')) {
			if (!$genre) { continue }
			if ($script:tverGenreAlias.ContainsKey($genre)) { $genre = $script:tverGenreAlias[$genre] }
			if ($genre -notin $knownNames) { Write-Warning ($script:msg.KeywordGenreUnknown -f $genre, ($script:tverGenreName.Values.ForEach({ $_ }) -join '、')) }
			if ($match.Groups[1].Value) { $exclude.Add($genre) } else { $include.Add($genre) }
		}
	}
	$body = [Regex]::Replace($body, $pattern, '', 'IgnoreCase')
	$destinationPattern = '(?<=\S)\s+to[:：]([^\s#]*)'
	$destination = [Regex]::Match($body, $destinationPattern, 'IgnoreCase').Groups[1].Value.Normalize([Text.NormalizationForm]::FormC)
	return [PSCustomObject]@{ Keyword = [Regex]::Replace($body, $destinationPattern, '', 'IgnoreCase') + $comment ; Include = $include.ToArray() ; Exclude = $exclude.ToArray() ; Destination = $destination }
}

function Select-EpisodeByGenre {
	<#
		.SYNOPSIS
			番組を、ジャンルで絞り込みます。

		.DESCRIPTION
			ジャンルはTVerの検索結果に含まれないため、番組情報を取得して調べます。
			ジャンルはシリーズごとに決まっているので、シリーズごとに1つの番組だけを調べ、結果をファイル(db/series_genre.csv)に記録して、次からは調べません。
			ジャンルを取得できなかった番組は、残しません(次に検索したときに、もう一度調べます)。

		.PARAMETER EpisodeID
			番組のエピソードIDを指定します。

		.PARAMETER Include
			対象にするジャンルを指定します。指定すると、どれにも合わない番組と、ジャンルのない番組を除きます。

		.PARAMETER Exclude
			除くジャンルを指定します。ジャンルのない番組は残します。

		.OUTPUTS
			[PSCustomObject]
			EpisodeID(残った番組)、Excluded(ジャンルが合わず除いた番組の数)、Unknown(ジャンルを取得できなかった番組の数)。
	#>
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][String[]]$EpisodeID,
		[Parameter(Mandatory = $false)][AllowEmptyCollection()][String[]]$Include = @(),
		[Parameter(Mandatory = $false)][AllowEmptyCollection()][String[]]$Exclude = @()
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (!(Test-Path Variable:Script:episodeSeriesMap) -or ($null -eq $script:episodeSeriesMap)) { $script:episodeSeriesMap = @{} }
	if (!(Test-Path Variable:Script:seriesGenreSaved) -or ($null -eq $script:seriesGenreSaved)) {
		try { $script:seriesGenreSaved = Import-SeriesGenre } catch { Write-Debug $_.Exception.Message ; $script:seriesGenreSaved = @{} }
	}
	# 調べる番組を選ぶ(ジャンルの分からないシリーズごとに1つ。シリーズの分からない番組は、すべて)
	$genres = @{}
	$lookupIDs = [System.Collections.Generic.List[String]]::new()
	$lookupSeries = [System.Collections.Generic.HashSet[String]]::new()
	foreach ($id in $EpisodeID) {
		$seriesID = [String]$script:episodeSeriesMap[$id]
		if ($seriesID -and $script:seriesGenreSaved.ContainsKey($seriesID)) { continue }
		if (!$seriesID -or $lookupSeries.Add($seriesID)) { $lookupIDs.Add($id) }
	}
	$chunkSize = 20
	for ($i = 0 ; $i -lt $lookupIDs.Count ; $i += $chunkSize) {
		$chunk = @($lookupIDs.GetRange($i, [Math]::Min($chunkSize, $lookupIDs.Count - $i)))
		Request-VideoInfoBatch -EpisodeIDs $chunk
		foreach ($id in $chunk) {
			$response = $script:videoInfoPrefetch[$id]
			if ($null -eq $response) { continue }
			# * 残しておくと、ダウンロードするときに、時間がたって古くなった番組情報が使われてしまう
			$script:videoInfoPrefetch.Remove($id)
			$genre = Format-GenreText -Genre (Get-JsonProperty $response @('episode', 'genres'))
			$seriesID = [String](Get-JsonProperty $response @('series', 'id'))
			$genres[$id] = $genre
			if (!$seriesID) { continue }
			$script:episodeSeriesMap[$id] = $seriesID
			$genres[$seriesID] = $genre
			Save-SeriesGenre -VideoInfo ([PSCustomObject]@{ seriesID = $seriesID ; genre = $genre })
		}
	}
	$selected = [System.Collections.Generic.List[String]]::new()
	$excludedCount = 0
	$unknownCount = 0
	foreach ($id in $EpisodeID) {
		$seriesID = [String]$script:episodeSeriesMap[$id]
		$genre = if ($genres.ContainsKey($id)) { $genres[$id] } elseif ($genres.ContainsKey($seriesID)) { $genres[$seriesID] } else { $script:seriesGenreSaved[$seriesID] }
		if ($null -eq $genre) { $unknownCount++ ; continue }
		$words = $genre.Split('／')
		if (($Include.Count -and !$Include.Where({ $_ -in $words })) -or $Exclude.Where({ $_ -in $words })) { $excludedCount++ ; continue }
		$selected.Add($id)
	}
	return [PSCustomObject]@{ EpisodeID = $selected.ToArray() ; Excluded = $excludedCount ; Unknown = $unknownCount }
}

#----------------------------------------------------------------------
# キーワードリストから、処理する番組を集める
#----------------------------------------------------------------------
function Add-EpisodeFromKeyword {
	<#
		.SYNOPSIS
			キーワードごとに番組を検索し、まだ処理していない番組を、重複を除いて集めます。

		.DESCRIPTION
			一括ダウンロードと、ダウンロードリストの作成で使います。
			キーワードにジャンルの条件(Split-KeywordGenreを参照)があれば、合う番組だけを集めます。
			集めた結果は、EpisodeIDとKeywordMapに追加します(画面に表示する内容が出力になるため、結果は出力しません)。
			番組が1つも見つからなかったキーワードは、GUIのキーワードの画面で整理できるように記録します。

		.PARAMETER Keyword
			キーワードの一覧を指定します。

		.PARAMETER EpisodeID
			番組のエピソードIDを追加する入れ物を指定します。

		.PARAMETER KeywordMap
			エピソードIDと、見つけたキーワードの対応を追加する入れ物を指定します。複数のキーワードで見つかった番組は、最初のキーワードを残します。

		.PARAMETER DestinationMap
			エピソードIDと、保存先の名前の対応を追加する入れ物を指定します。保存先を選んでいない番組は追加しません。
			複数のキーワードで見つかった番組は、細かい指定(番組、タレント、それ以外の順)のキーワードの保存先を使います。同じ細かさなら、先に書かれたものです。

		.PARAMETER MatchFunction
			処理済みの番組を除く関数の名前を指定します(Invoke-HistoryMatchCheckなど)。

		.PARAMETER ToastGroup
			進捗を更新するトースト通知のグループを指定します。

		.OUTPUTS
			[String]
			画面に表示する、キーワードと番組の件数。

		.EXAMPLE
			$episodeIDs = [System.Collections.Generic.HashSet[String]]::new()
			$keywordMap = @{}
			Add-EpisodeFromKeyword -Keyword $keywords -EpisodeID $episodeIDs -KeywordMap $keywordMap -MatchFunction 'Invoke-HistoryMatchCheck' -ToastGroup 'Bulk'
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][AllowEmptyString()][String[]]$Keyword,
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.HashSet[String]]$EpisodeID,
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][Hashtable]$KeywordMap,
		[Hashtable]$DestinationMap = @{},
		[Parameter(Mandatory = $true)][String]$MatchFunction,
		[Parameter(Mandatory = $true)][String]$ToastGroup
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$startTime = Get-Date
	$keywordTotal = $Keyword.Count
	$keywordNum = 0
	$foundKeywords = [System.Collections.Generic.List[String]]::new()
	$missingKeywords = [System.Collections.Generic.List[String]]::new()
	$specificities = @{}
	$saveDirNames = @(@(Get-NamedSaveDir).ForEach({ $_.Name }))
	Set-WorkProgress -Text $script:msg.WebProgressSearch
	foreach ($keywordLine in $Keyword) {
		# 番組を集めている間も、先に保存するよう頼まれた番組を待たせない
		Invoke-SaveRequest
		$keywordNum++
		$keywordLine = Remove-TabSpace ($keywordLine)

		Write-Output ('')
		Write-Output ($script:msg.MediumBoldBorder)
		Write-Output ('{0}' -f $keywordLine)

		# 進捗情報の更新
		$toastUpdateParams = @{
			Title     = $keywordLine
			Rate      = [Float]($keywordNum / $keywordTotal)
			LeftText  = ('{0}/{1}' -f $keywordNum, $keywordTotal)
			RightText = Get-RemainingTimeText -StartTime $startTime -Current $keywordNum -Total $keywordTotal
			Tag       = $script:appName
			Group     = $ToastGroup
		}
		Update-ProgressToast @toastUpdateParams

		# キーワードの正規化とビデオリンク取得
		$genreRule = Split-KeywordGenre -Keyword $keywordLine.Replace('https://tver.jp/', '').Trim()
		$searchKeyword = Get-ContentWoComment($genreRule.Keyword)
		$searchWarnings = $null
		$resultLinks = @(Get-VideoLinksFromKeyword $searchKeyword -WarningVariable searchWarnings)
		# * 警告が出たときは、通信の失敗などで、本当に番組がないかどうかが分からないため、記録しない
		if ($resultLinks.Count -ne 0) { $foundKeywords.Add($searchKeyword) }
		elseif ($searchKeyword -and !$searchWarnings) { $missingKeywords.Add($searchKeyword) }

		# 処理済みの番組と重複を除く
		if ($resultLinks.Count -ne 0) { $newEpisodeIDs, $processedCount = & $MatchFunction $resultLinks }
		else { $newEpisodeIDs = @() ; $processedCount = 0 }
		# ジャンルの条件があれば、まだ処理していない番組だけを調べて絞り込む
		if (($genreRule.Include.Count -or $genreRule.Exclude.Count) -and @($newEpisodeIDs).Count) {
			$genreResult = Select-EpisodeByGenre -EpisodeID @($newEpisodeIDs) -Include $genreRule.Include -Exclude $genreRule.Exclude
			$newEpisodeIDs = $genreResult.EpisodeID
			if ($genreResult.Excluded) { Write-Output ($script:msg.KeywordGenreExcluded -f $genreResult.Excluded) }
			if ($genreResult.Unknown) { Write-Warning ($script:msg.KeywordGenreUnavailable -f $genreResult.Unknown) }
		}
		if ($genreRule.Destination -and ($genreRule.Destination -notin $saveDirNames)) { Write-Warning ($script:msg.NamedSaveDirUnknown -f $genreRule.Destination) ; $genreRule.Destination = '' }
		$specificity = Get-KeywordSpecificity -Keyword $searchKeyword
		foreach ($newEpisodeID in $newEpisodeIDs) {
			if ($EpisodeID.Add($newEpisodeID)) { $KeywordMap[$newEpisodeID] = $searchKeyword }
			if ($specificities.ContainsKey($newEpisodeID) -and ($specificities[$newEpisodeID] -le $specificity)) { continue }
			$specificities[$newEpisodeID] = $specificity
			if ($genreRule.Destination) { $DestinationMap[$newEpisodeID] = $genreRule.Destination } else { $DestinationMap.Remove($newEpisodeID) }
		}

		Write-Output (Get-VideoCountMessage -EpisodeIDs $newEpisodeIDs -ProcessedCount $processedCount)
	}
	Update-MissingKeyword -Found $foundKeywords -Missing $missingKeywords
}

#----------------------------------------------------------------------
# 番組が見つからないキーワードの記録
#----------------------------------------------------------------------
function Update-MissingKeyword {
	<#
		.SYNOPSIS
			番組が見つからなかったキーワードと、いつから見つからないかを記録します。

		.DESCRIPTION
			見つかったキーワードと、キーワードファイルからなくなったキーワード(今回検索しなかったもの)の記録は消します。
			通信の失敗などで分からなかったキーワードは、FoundにもMissingにも入れずに呼び出してください。その場合も記録は消えますが、次に見つからなかったときに、また記録します。
			マイページ(mypage/)は、お気に入りの中身で結果が変わるため、記録しません。
			記録できなくても、処理は続けます。

		.PARAMETER Found
			番組が見つかったキーワード。

		.PARAMETER Missing
			番組が1つも見つからなかったキーワード。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '検索の結果を記録するだけの内部関数のため')]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][String[]]$Found,
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][String[]]$Missing
	)
	$filePath = [String](Get-Variable -Name keywordMissingFilePath -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
	if (!$filePath) { return }
	$lockPath = $script:keywordMissingLockFilePath
	try {
		if (!(Test-Path -LiteralPath $lockPath -PathType Leaf)) { New-Item -ItemType File -Path $lockPath -ErrorAction SilentlyContinue | Out-Null }
		Wait-FileLock $lockPath
		$since = [Collections.Generic.Dictionary[String, String]]::new([StringComparer]::Ordinal)
		if (Test-Path -LiteralPath $filePath -PathType Leaf) { foreach ($row in @(Import-Csv -LiteralPath $filePath -Encoding UTF8)) { $since[[String]$row.keyword] = [String]$row.since } }
		$today = [DateTime]::Now.ToString('yyyy-MM-dd', [CultureInfo]::InvariantCulture)
		$lines = [Collections.Generic.List[String]]::new()
		$lines.Add('"keyword","since"')
		foreach ($word in @($Missing | Select-Object -Unique)) {
			if (($word -like 'mypage/*') -or ($Found -ccontains $word)) { continue }
			$lines.Add(('"{0}","{1}"' -f $word.Replace('"', '""'), $(if ($since.ContainsKey($word)) { $since[$word] } else { $today })))
		}
		# 途中で止まっても、半端なファイルを残さないように、別名で書いてから置き換える
		$tempPath = '{0}.{1}.tmp' -f $filePath, $PID
		[IO.File]::WriteAllLines($tempPath, $lines)
		[IO.File]::Move($tempPath, $filePath, $true)
	} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	finally { Unlock-File $lockPath | Out-Null }
}
