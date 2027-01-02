################################################################################
#
#		TVer固有関数スクリプト(番組リンクの取得)
#
################################################################################
<#
	.SYNOPSIS
		キーワード・各種ID・トップページ・サイトマップ・マイページから、番組ページのリンクやエピソードIDを取得する関数を定義します。

	.NOTES
		このファイルはtver_functions.ps1から読み込まれます。
		単体で読み込まず、tver_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#----------------------------------------------------------------------
# キーワードから番組のリンクへの変換
#----------------------------------------------------------------------
function Get-VideoLinksFromKeyword {
	<#
		.SYNOPSIS
			キーワードからTVerの番組リンクを取得します。

		.DESCRIPTION
			指定されたキーワードに基づいて、TVerの番組リンクを取得します。
			キーワードは以下の形式で指定できます：
			- episodes/{id}: 特定のエピソード
			- series/{id}: シリーズ
			- talents/{id}: タレント
			- tag/{id}: タグ
			- ranking/{id}: ランキング
			- new/{id}: 新着
			- end/{id}: 終了間近
			- mypage/{page}: マイページ
			- toppage: トップページ
			- sitemap: サイトマップ

		.PARAMETER Keyword
			検索するキーワードを指定します。

		.EXAMPLE
			Get-VideoLinksFromKeyword -Keyword "episodes/123456"

		.EXAMPLE
			Get-VideoLinksFromKeyword -Keyword "series/789012"

		.OUTPUTS
			System.Collections.Generic.List[String]
			取得したエピソードリンクのリストを返します。

		.NOTES
			この関数は内部で他の関数を呼び出して、様々な種類のリンクを取得します。
	#>
	[CmdletBinding()]
	[OutputType([System.Collections.Generic.List[String]])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Keyword)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# * 「https://tver.jp/」だけの行などは、IDを取り除くと空になる。ここで終わらないと、エラーで処理全体が止まる
	if ([String]::IsNullOrWhiteSpace($Keyword)) { return }
	# * 「lp/episodes/epxxxx」「lp/series/srxxxx」形式(TVerの共有URL由来)は「lp/」を除いて通常のIDとして扱う
	$Keyword = $Keyword -replace '^lp/(?=(episodes|series)/)', ''
	$linkCollection = [PSCustomObject]@{
		episodeLinks     = @{}
		seriesLinks      = New-Object System.Collections.Generic.List[String]
		seasonLinks      = New-Object System.Collections.Generic.List[String]
		talentLinks      = New-Object System.Collections.Generic.List[String]
		specialMainLinks = New-Object System.Collections.Generic.List[String]
		specialLinks     = New-Object System.Collections.Generic.List[String]
		categoryLinks    = New-Object System.Collections.Generic.List[String]
	}
	if ($Keyword.IndexOf('/') -gt 0) {
		$key = $Keyword.split(' ')[0].split("`t")[0].Split('/')[0]
		$tverID = Get-ContentWoComment(($Keyword.Replace("$key/", '')).Trim())
		# * 共有URL由来の「?p=0」「?play=feature」などのクエリ文字列やフラグメントを除去 (#301)
		$tverID = ($tverID -split '[?#]')[0].TrimEnd('/')
	} else { $key = '' ; $tverID = '' }
	if (($Keyword -eq 'sitemap') -or ($Keyword -eq 'toppage')) { $key = $Keyword }
	# * 「series/」のようにIDがない行は、検索できないため、この行だけを飛ばす
	if (($tverID -eq '') -and ($key -in @('episodes', 'series', 'talents', 'tag', 'ranking', 'new', 'end', 'mypage'))) { Write-Warning $script:msg.InvalidTypeSpecified ; return }
	Invoke-StatisticsCheck -Operation 'search'
	switch ($key) {
		'episodes' { $linkCollection.episodeLinks[$tverID] = 0 ; break }	# キーワードファイルにあるEpisodeはEndAtが不明なので0を設定
		'series' { $linkCollection.seriesLinks.Add($tverID) ; break }
		'talents' { $linkCollection.talentLinks.Add($tverID) ; break }
		'tag' { Get-LinkFromKeyword -Id $tverID -LinkType 'tag' -LinkCollection ([Ref]$linkCollection) ; break }
		'ranking' { Get-LinkFromKeyword -Id $tverID -LinkType 'ranking' -LinkCollection ([Ref]$linkCollection) ; break }
		'new' { Get-LinkFromKeyword -Id $tverID -LinkType 'new' -LinkCollection ([Ref]$linkCollection)  ; break }
		'end' { Get-LinkFromKeyword -Id $tverID -LinkType 'end' -LinkCollection ([Ref]$linkCollection)  ; break }
		'mypage' { Get-LinkFromMyPage -Page $tverID -LinkCollection ([Ref]$linkCollection) ; break }
		'toppage' { Get-LinkFromTopPage ([Ref]$linkCollection) ; break }
		'sitemap' { Get-LinkFromSiteMap ([Ref]$linkCollection) ; break }
		default { Get-LinkFromKeyword -Id $Keyword -LinkType 'keyword' -LinkCollection ([Ref]$linkCollection) }
	}
	while (($linkCollection.specialMainLinks.Count -ne 0) -or ($linkCollection.specialLinks.Count -ne 0) -or ($linkCollection.talentLinks.Count -ne 0) -or ($linkCollection.seriesLinks.Count -ne 0) -or ($linkCollection.seasonLinks.Count -ne 0)) {
		$linkTypes = @('specialMainLinks', 'specialLinks', 'talentLinks', 'seriesLinks', 'seasonLinks')
		foreach ($linkType in $linkTypes) {
			if ($linkCollection.$linkType.Count -ne 0) {
				Get-LinkFromBuffer -TverIDs $linkCollection.$linkType -TverIDType $linkType -LinkCollection ([Ref]$linkCollection)
				$linkCollection.$linkType.Clear()
			}
		}
	}
	# 全キーワード横断で配信終了順に並べ替えられるよう、EndAt(0は不明)を記録しておく
	if (!(Get-Variable -Name videoEndAtMap -Scope Script -ErrorAction SilentlyContinue) -or ($null -eq $script:videoEndAtMap)) { $script:videoEndAtMap = @{} }
	foreach ($entry in $linkCollection.episodeLinks.GetEnumerator()) {
		$endAt = if ($null -eq $entry.Value) { 0 } else { [Int64]$entry.Value }
		if ($endAt -gt 0 -or !$script:videoEndAtMap.ContainsKey($entry.Name)) { $script:videoEndAtMap[$entry.Name] = $endAt }
	}
	if ($linkCollection.episodeLinks.Count -eq 0) { return }
	else { return ($linkCollection.episodeLinks.GetEnumerator() | Sort-Object Value).Name }
}

#----------------------------------------------------------------------
# エピソード以外のリンクをためたバッファを順次API呼び出し
#----------------------------------------------------------------------
function Get-LinkFromBuffer {
	<#
		.SYNOPSIS
			バッファに格納されたリンクからエピソードリンクを取得します。

		.DESCRIPTION
			エピソード以外のリンク（シリーズ、タレント、スペシャルなど）を格納したバッファから、
			実際のエピソードリンクを取得します。

		.PARAMETER TverIDs
			処理するTVerのIDの配列。

		.PARAMETER TverIDType
			リンクの種類を指定します。以下のいずれかを指定できます：
			- specialMainLinks
			- specialLinks
			- talentLinks
			- seriesLinks
			- seasonLinks

		.PARAMETER LinkCollection
			リンクを格納するオブジェクトへの参照。

		.EXAMPLE
			Get-LinkFromBuffer -TverIDs @("123456", "789012") -TverIDType "seriesLinks" -LinkCollection $LinkCollection

		.NOTES
			この関数は内部でGet-LinkFromKeywordを呼び出して、実際のエピソードリンクを取得します。
	#>
	[CmdletBinding()]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $false)][Object[]]$TverIDs,
		[Parameter(Mandatory = $true)][ValidateSet('specialMainLinks', 'specialLinks', 'talentLinks', 'seriesLinks', 'seasonLinks')][String]$TverIDType,
		[Parameter(Mandatory = $true)][PSCustomObject]$LinkCollection
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if ($TverIDs) {
		foreach ($tverID in ($TverIDs | Sort-Object -Unique)) {
			Write-Information ($script:msg.ExtractingEpisodes -f (Get-Date), $TverIDType, $tverID)
			Get-LinkFromKeyword -Id $tverID -LinkType $TverIDType -LinkCollection ([Ref]$LinkCollection)
		}
		$linkTypes = @('specialLinks', 'talentLinks', 'seriesLinks', 'seasonLinks')
		foreach ($linkType in $linkTypes) {
			if ($LinkCollection.$linkType) {
				Write-Information ($script:msg.DistinctIDs -f (Get-Date), $linkType)
				$LinkCollection.$linkType = [System.Collections.Generic.List[String]]($LinkCollection.$linkType | Sort-Object -Unique)
			}
		}
	}
	Remove-Variable -Name tverID, tverIDs, tverIDType, linkTypes, linkType -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# IDまたはキーワードによる番組検索から番組ページのLinkを取得
#----------------------------------------------------------------------
function Get-LinkFromKeyword {
	<#
		.SYNOPSIS
			IDまたはキーワードを使用してTVerの番組リンクを取得します。

		.DESCRIPTION
			指定されたIDまたはキーワードを使用して、TVerのAPIを呼び出し、
			番組のリンクを取得します。

		.PARAMETER Id
			検索するIDまたはキーワード。

		.PARAMETER LinkType
			リンクの種類を指定します。以下のいずれかを指定できます：
			- seriesLinks
			- seasonLinks
			- talentLinks
			- specialMainLinks
			- specialLinks
			- tag
			- new
			- end
			- ranking
			- keyword
			- category

		.PARAMETER LinkCollection
			リンクを格納するオブジェクトへの参照。

		.EXAMPLE
			Get-LinkFromKeyword -Id "123456" -LinkType "seriesLinks" -LinkCollection $LinkCollection

		.EXAMPLE
			Get-LinkFromKeyword -Id "ドラマ" -LinkType "keyword" -LinkCollection $LinkCollection

		.NOTES
			この関数は内部でGet-SearchResultを呼び出して、実際の検索結果を取得します。
	#>
	[CmdletBinding()]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$Id,
		[Parameter(Mandatory = $false)][ValidateSet('seriesLinks', 'seasonLinks', 'talentLinks', 'specialMainLinks', 'specialLinks', 'tag', 'new', 'end', 'ranking', 'keyword', 'category')][String]$LinkType,
		[Parameter(Mandatory = $true)][PSCustomObject]$LinkCollection
	)
	Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $Id)
	$type = ''
	$keyword = ''
	# ベースURLをタイプに応じて設定
	$baseURL = switch ($LinkType) {
		'seriesLinks' { ('https://platform-api.tver.jp/service/api/v1/callSeriesEpisodes/{0}' -f $Id) ; $type = 'series' ; break }
		'seasonLinks' { ('https://platform-api.tver.jp/service/api/v1/callSeasonEpisodes/{0}' -f $Id) ; break }
		'talentLinks' { ('https://platform-api.tver.jp/service/api/v1/callTalentEpisode/{0}' -f $Id) ; break }
		'specialMainLinks' { ('https://platform-api.tver.jp/service/api/v1/callSpecialContents/{0}' -f $Id) ; $type = 'specialmain' ; break }
		'specialLinks' { ('https://platform-api.tver.jp/service/api/v1/callSpecialContentsDetail/{0}' -f $Id) ; $type = 'specialdetail' ; break }
		'tag' { ('https://platform-api.tver.jp/service/api/v1/callTagSearch/{0}' -f $Id) ; break }
		'new' { ('https://platform-api.tver.jp/service/api/v1/callNewerDetail/{0}' -f $Id) ; $type = 'new' ; break }
		'end' { ('https://platform-api.tver.jp/service/api/v1/callEnderDetail/{0}' -f $Id) ; $type = 'end' ; break }
		'ranking' {
			if ($Id -eq 'all') { 'https://platform-api.tver.jp/service/api/v1/callEpisodeRanking' }
			else { ('https://platform-api.tver.jp/service/api/v1/callEpisodeRankingDetail/{0}' -f $Id) }
			$type = 'ranking' ; break
		}
		'category' { ('https://platform-api.tver.jp/service/api/v1/callCategoryHome/{0}' -f $Id) ; $type = 'category' ; break }
		'keyword' { 'https://platform-api.tver.jp/service/api/v2/callKeywordSearch'; $type = 'keyword' ; $keyword = $Id ; break }
		default { Write-Warning $script:msg.InvalidTypeSpecified ; return }	# * 種類が不明なときは、URLが決まらないため検索せずに終了する
	}
	# 検索結果の取得
	Get-SearchResult -BaseURL $baseURL -Type $type -Keyword $keyword -LinkCollection ([Ref]$LinkCollection)
	# タグのAPIは、新しい順に1,000件までしか返さない。上限に達していそうなら、残りの番組を一覧のAPIで足す
	# * 上限に達していても、1,000件より少し少なく返ることがあるため、余裕を持って判断する
	if (($LinkType -eq 'tag') -and ($LinkCollection.episodeLinks.Count -ge 900)) {
		$tagList = Get-TagEpisodeList -Tag $Id -KnownCount $LinkCollection.episodeLinks.Count
		foreach ($entry in $tagList.EpisodeLinks.GetEnumerator()) {
			if (!$LinkCollection.episodeLinks.ContainsKey($entry.Name)) { $LinkCollection.episodeLinks[$entry.Name] = $entry.Value }
		}
		# * 取得している間に番組の配信が終わると、件数が少し足りなくなる。警告は、目立って足りないときだけ出す
		$foundCount = $LinkCollection.episodeLinks.Count
		if (!$tagList.IsComplete -and (($tagList.TotalCount -eq 0) -or ($foundCount -lt ($tagList.TotalCount * 0.99)))) { Write-Warning ($script:msg.EpisodeListIncomplete -f ('{0}/{1}' -f $LinkType, $Id)) }
	}
	# 新着とまもなく配信終了のAPIは、100件までしか返さない。上限に達していそうなら、残りの番組を一覧のAPIで足す
	if (($LinkType -in @('new', 'end')) -and ($LinkCollection.episodeLinks.Count -ge 90)) {
		$topicList = Get-TopicEpisodeList -Topic $LinkType -Genre $Id
		foreach ($entry in $topicList.EpisodeLinks.GetEnumerator()) {
			if (!$LinkCollection.episodeLinks.ContainsKey($entry.Name)) { $LinkCollection.episodeLinks[$entry.Name] = $entry.Value }
		}
		if (!$topicList.IsComplete) { Write-Warning ($script:msg.EpisodeListIncomplete -f ('{0}/{1}' -f $LinkType, $Id)) }
	}
	Remove-Variable -Name id, linkType, type, baseURL, keyword, tagList, topicList, entry, foundCount -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# 各種IDによる番組検索から番組ページのLinkを取得
#----------------------------------------------------------------------
function Get-SearchResult {
	<#
		.SYNOPSIS
			TVerのAPIを使用して検索結果を取得します。

		.DESCRIPTION
			指定されたパラメータを使用してTVerのAPIを呼び出し、
			検索結果を取得してリンクコレクションに追加します。
			シリーズ(Typeがseries)は、すべてのシーズンの番組を1回で取得します。取得できないときは、シーズンの一覧を取得して、シーズンごとに取得します。

		.PARAMETER BaseURL
			検索に使用するAPIのベースURL。

		.PARAMETER Type
			検索の種類を指定します。

		.PARAMETER Keyword
			キーワード検索の場合の検索キーワード。

		.PARAMETER RequireData
			マイページ検索の場合に必要なデータ。

		.PARAMETER LoginRequired
			ログインが必要かどうかを指定します。

		.PARAMETER LinkCollection
			リンクを格納するオブジェクトへの参照。

		.EXAMPLE
			Get-SearchResult -BaseURL "https://platform-api.tver.jp/service/api/v1/callSeriesEpisodes/123456" -Type "series" -LinkCollection $LinkCollection

		.EXAMPLE
			Get-SearchResult -BaseURL "https://platform-api.tver.jp/service/api/v1/callKeywordSearch" -Type "keyword" -Keyword "ドラマ" -LinkCollection $LinkCollection

		.NOTES
			この関数は内部でTVerのAPIを呼び出し、結果を解析してリンクコレクションに追加します。
	#>
	[CmdletBinding()]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$BaseURL,
		[Parameter(Mandatory = $false)][String]$Type,
		[Parameter(Mandatory = $false)][String]$Keyword,
		[Parameter(Mandatory = $false)][String]$RequireData,
		[Parameter(Mandatory = $false)][Boolean]$LoginRequired,
		[Parameter(Mandatory = $true)][PSCustomObject]$LinkCollection
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# URLの整形
	$sid = $script:myMemberSID
	if (($script:myPlatformUID) -and ($script:myPlatformToken)) { $uid = $script:myPlatformUID ; $token = $script:myPlatformToken }
	else { $uid = $script:platformUID ; $token = $script:platformToken }
	if ($LoginRequired) { $callSearchURL = '{0}?member_sid={1}' -f $BaseURL, $sid }						# TVerIDにログインして使う場合
	else { $callSearchURL = '{0}?platform_uid={1}&platform_token={2}' -f $BaseURL, $uid, $token }		# TVerIDを匿名で使う場合
	switch ($Type) {
		'keyword' { if ($Keyword) { $callSearchURL += ('&keyword={0}' -f [Uri]::EscapeDataString($Keyword)) } ; break }	# * 「King & Prince」のように「&」「#」を含む語が途中で切れないようURLエンコード
		'mypage' { if ($RequireData) { $callSearchURL += "&require_data=$RequireData" } ; break }
		default {}
	}
	# 取得した値をタイプごとに調整
	# 一括ダウンロード・リスト作成中は、シリーズ・シーズン・タレントのAPIの結果を実行中だけ使い回す(キーワード間で同じIDを何度も取得しないため)
	$useSearchCache = (Test-Path Variable:Script:searchCache) -and ($null -ne $script:searchCache) -and ($BaseURL -match '/(callSeriesEpisodes|callSeriesSeasons|callSeasonEpisodes|callTalentEpisode)/')
	if ($useSearchCache -and $script:searchCache.ContainsKey($callSearchURL)) { $searchResultsRaw = $script:searchCache[$callSearchURL] }
	else {
		try { $searchResultsRaw = Invoke-RestMethod -Uri $callSearchURL -Method 'GET' -Headers $script:commonHttpHeader -TimeoutSec $script:timeoutSec }
		catch {
			if ($Type -eq 'series') {
				Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
				Get-SearchResult -BaseURL $BaseURL.Replace('/callSeriesEpisodes/', '/callSeriesSeasons/') -LinkCollection ([Ref]$LinkCollection) ; return
			}
			if ($_.Exception.Message.Contains('The request was canceled due to the configured HttpClient.Timeout of')) {
				Write-Warning ($script:msg.HttpTimeout) ; return
			} else {
				# どのAPIで失敗したか(再帰呼び出し先を含む)を特定できるよう、トークン類を伏せたURLを併記する
				# * 例外メッセージは環境の言語で出力されるため、日本語環境ではHttpOtherError側に入る。どちらもURL付きで表示する
				$maskedURL = $callSearchURL -replace '(platform_uid|platform_token|member_sid)=[^&]+', '$1=***'
				$errorDetail = '{0} ({1})' -f $_.Exception.Message, $maskedURL
				if ($_.Exception.Message.Contains('Response status code does not indicate success:')) { Write-Warning ($script:msg.HttpBadResponse -f $errorDetail) ; return }
				else { Write-Warning ($script:msg.HttpOtherError -f $errorDetail) ; return }
			}
		}
		if ($useSearchCache) { $script:searchCache[$callSearchURL] = $searchResultsRaw }
	}

	# タイプ別に参照先を調整
	$searchResults = switch ($Type) {
		'series' {
			# シーズンごとに20件まで返る。続きがあるシーズン(hasNext)は、シーズンのリンクも加えて、後で全件を取得する
			# * 番組の側にはシーズンのIDがないため、シーズンの一覧と同じ並びであることを確かめて対応付ける
			$groups = @(Select-JsonItem $searchResultsRaw @('Result', 'Contents'))
			$seasons = @(Select-JsonItem $searchResultsRaw @('Result', 'Seasons'))
			$isMatched = ($null -ne (Get-JsonProperty $searchResultsRaw @('Result'))) -and ($groups.Count -eq $seasons.Count)
			for ($i = 0 ; $isMatched -and ($i -lt $groups.Count) ; $i++) { $isMatched = (Get-JsonProperty $groups[$i] @('SeasonTitle')) -ceq (Get-JsonProperty $seasons[$i] @('Content', 'Title')) }
			if (!$isMatched) { Get-SearchResult -BaseURL $BaseURL.Replace('/callSeriesEpisodes/', '/callSeriesSeasons/') -LinkCollection ([Ref]$LinkCollection) ; return }
			for ($i = 0 ; $i -lt $groups.Count ; $i++) {
				Select-JsonItem $groups[$i] @('Contents')
				if (Get-JsonProperty $groups[$i] @('HasNext')) { $seasons[$i] }
			}
			break
		}
		'specialmain' { Select-JsonItem $searchResultsRaw @('Result', 'specialContents') ; break }
		'specialdetail' { Select-JsonItem $searchResultsRaw @('Result', 'Contents', 'Content', 'Contents') ; break }
		'category' { Select-JsonItem $searchResultsRaw @('Result', 'components', 'contents') ; break }
		{ $_ -in 'new', 'end', 'ranking' } { Select-JsonItem $searchResultsRaw @('Result', 'Contents', 'Contents') ; break }
		default { Select-JsonItem $searchResultsRaw @('Result', 'Contents') }
	}

	# 早期フィルタリング - 処理不要なタイプと、番組などのIDがない項目を除外
	$searchResults = $searchResults | Where-Object { $_ -and $_.PSObject.Properties['Type'] -and ($_.Type -notin @('live', 'banner')) -and (Get-JsonProperty $_ @('Content', 'Id')) }

	# searchResultsを並び替え
	$order = @('specialMain', 'special', 'talent', 'series', 'season', 'episode')
	$sortedSearchResults = $searchResults | Sort-Object { $order.IndexOf($_.Type) }
	if (!(Test-Path Variable:Script:episodeSeriesMap) -or ($null -eq $script:episodeSeriesMap)) { $script:episodeSeriesMap = @{} }
	# タイプ別に再帰呼び出し
	foreach ($searchResult in $sortedSearchResults) {
		switch ($searchResult.Type) {
			'episode' {
				$LinkCollection.episodeLinks[$searchResult.Content.Id] = Get-JsonProperty $searchResult @('Content', 'EndAt')
				# キーワードにジャンルの条件があるとき、同じシリーズの番組のジャンルを何度も調べずに済むように、シリーズを覚えておく
				$seriesID = [String](Get-JsonProperty $searchResult @('Content', 'SeriesID'))
				if ($seriesID) { $script:episodeSeriesMap[$searchResult.Content.Id] = $seriesID }
				break
			}
			'season' { $LinkCollection.seasonLinks.Add($searchResult.Content.Id) ; break }
			'series' { $LinkCollection.seriesLinks.Add($searchResult.Content.Id) ; break }
			'talent' { $LinkCollection.talentLinks.Add($searchResult.Content.Id) ; break }
			'special' {
				if ($Type -eq 'specialmain') { $LinkCollection.specialLinks.Add($searchResult.Content.Id) }
				else { Get-LinkFromKeyword -Id $searchResult.Content.Id -LinkType 'specialLinks' -LinkCollection ([Ref]$LinkCollection) }
				break
			}
			'specialMain' { $LinkCollection.specialMainLinks.Add($searchResult.Content.Id) ; break }
			default { Write-Warning ($script:msg.UnknownContentsType -f $searchResult.Type, (Get-JsonProperty $searchResult @('Content', 'Id'))) }
		}
	}
	Remove-Variable -Name baseURL, type, keyword, requireData, loginRequired, sid, uid, token, callSearchURL, maskedURL, errorDetail, searchResultsRaw, searchResults, order, sortedSearchResults, useSearchCache, searchResult, seriesID, groups, seasons, isMatched, i -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# トップページから番組ページのLinkを取得
#----------------------------------------------------------------------
function Get-LinkFromTopPage {
	<#
		.SYNOPSIS
			TVerのトップページから番組リンクを取得します。

		.DESCRIPTION
			TVerのトップページのコンテンツを解析し、表示されている番組のリンクを取得します。
			トップページには様々な種類のコンテンツ（新着、ランキング、タレントなど）が表示されています。

		.PARAMETER LinkCollection
			リンクを格納するオブジェクトへの参照。

		.EXAMPLE
			Get-LinkFromTopPage -LinkCollection $LinkCollection

		.NOTES
			この関数はTVerのトップページAPIを呼び出し、表示されているコンテンツから
			番組リンクを抽出します。
	#>
	[CmdletBinding()]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$LinkCollection)
	Write-Debug ('Dev - {0}' -f $MyInvocation.MyCommand.Name)
	# * v1/callHomeは2026年時点で空のresultを返すためv2を使用
	$callSearchBaseURL = 'https://platform-api.tver.jp/service/api/v2/callHome'
	$callSearchURL = ('{0}?platform_uid={1}&platform_token={2}' -f $callSearchBaseURL, $script:platformUID, $script:platformToken)
	try { $searchResults = Invoke-RestMethod -Uri $callSearchURL -Method 'GET' -Headers $script:commonHttpHeader -TimeoutSec $script:timeoutSec }
	catch { Write-Warning $script:msg.TopPageRetrievalFailed ; return }
	# * API仕様変更でresultが空になった場合(v1/callHome廃止時の挙動)に例外で止まらないようにする
	try { $components = @($searchResults.Result.Components) } catch { $components = @() }
	if ($components.Count -eq 0) { Write-Warning $script:msg.TopPageRetrievalFailed ; return }
	# * 項目が欠けていても(typeやcontentがないなど)例外で止まらないように、Get-JsonPropertyで取り出す
	foreach ($component in $components) {
		$componentType = Get-JsonProperty $component @('Type')
		switch ($componentType) {
			{ $_ -in @('horizontal', 'richHorizontal', 'ranking', 'talents', 'billboard', 'episodeRanking', 'newer', 'ender', 'talent', 'special', 'specialContent', 'topics', 'spikeRanking', 'seasonEpisode') } {
				$contents = if ($componentType -eq 'topics') { Select-JsonItem $component @('Contents', 'Content', 'Content') } else { Select-JsonItem $component @('Contents') }
				foreach ($content in $contents) {
					# * live/bannerはダウンロード対象外。breakだと残りのコンテンツを読み飛ばすためcontinue
					$contentType = Get-JsonProperty $content @('Type')
					if ($contentType -in @('live', 'banner')) { continue }
					$contentID = Get-JsonProperty $content @('Content', 'Id')
					if (!$contentID) { Write-Warning ($script:msg.UnknownContentsType -f $contentType, $contentID) ; continue }
					switch ($contentType) {
						'episode' { $LinkCollection.episodeLinks[$contentID] = Get-JsonProperty $content @('Content', 'EndAt') ; break }
						'series' { $LinkCollection.seriesLinks.Add($contentID) ; break }
						'season' { $LinkCollection.seasonLinks.Add($contentID) ; break }
						'talent' { $LinkCollection.talentLinks.Add($contentID) ; break }
						'specialMain' { $LinkCollection.specialMainLinks.Add($contentID) ; break }
						'special' { $LinkCollection.specialLinks.Add($contentID) ; break }
						default { Write-Warning ($script:msg.UnknownContentsType -f $contentType, $contentID) }
					}
				}
				break
			}
			# * ダウンロード対象を含まない(またはログインユーザー固有の)コンポーネント
			{ $_ -in @('banner', 'resume', 'favorite', 'onAirLiveEpisode', 'watchingSeries', 'similarSeries', 'watchlistReminder', 'welcome', 'channel') } { break }
			default { Write-Warning ($script:msg.UnknownComponentType -f $componentType) }
		}
	}
	Remove-Variable -Name callSearchBaseURL, callSearchURL, searchResults, components, component, componentType, contents, content, contentType, contentID -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# サイトマップから番組ページのLinkを取得
#----------------------------------------------------------------------
function Get-LinkFromSiteMap {
	<#
		.SYNOPSIS
			TVerのサイトマップから番組リンクを取得します。

		.DESCRIPTION
			TVerのサイトマップを解析し、公開されている番組のリンクを取得します。
			サイトマップには様々な種類のコンテンツ（エピソード、シリーズ、スペシャルなど）が含まれています。

		.PARAMETER LinkCollection
			リンクを格納するオブジェクトへの参照。

		.EXAMPLE
			Get-LinkFromSiteMap -LinkCollection $LinkCollection

		.NOTES
			この関数はTVerのサイトマップXMLを取得し、その中から番組リンクを抽出します。
			サイトマップには重複したリンクが含まれる可能性があるため、重複は除去されます。
	#>
	[CmdletBinding()]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$LinkCollection)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$callSearchURL = 'https://tver.jp/sitemap.xml'
	try { $searchResultsRaw = Invoke-RestMethod -Uri $callSearchURL -Method 'GET' -Headers $script:commonHttpHeader -TimeoutSec $script:timeoutSec }
	catch { Write-Warning $script:msg.SiteMapRetrievalFailed ; return }
	# * サイトマップの形が変わった場合(番組がない、HTMLが返るなど)に、例外で止まらないようにする
	try { $urls = @($searchResultsRaw.urlset.url.loc).Where({ $_ }) } catch { $urls = @() }
	if ($urls.Count -eq 0) { Write-Warning $script:msg.SiteMapRetrievalFailed ; return }
	# Special Detailを拾わないように「/」2個目以降は無視して重複削除
	$searchResults = New-Object System.Collections.Generic.List[String]
	foreach ($url in $urls) {
		$modifiedURL = $url.Replace('https://tver.jp/', '') -replace '^([^/]+/[^/]+).*', '$1'
		if (!$searchResults.Contains($modifiedURL)) { $searchResults.Add($modifiedURL) }
	}
	foreach ($url in $searchResults) {
		try {
			$parts = $url.Split('/')
			if ($parts.Length -ge 2) {
				$tverID = @{ type = $parts[0] ; id = $parts[1] }
				switch ($tverID.type) {
					'episodes' { if (!$LinkCollection.episodeLinks.ContainsKey($tverID.id)) { $LinkCollection.episodeLinks[$tverID.id] = 0 } ; break }	# サイトマップにあるEpisodeはEndAtが不明なので0を設定
					'series' { if (!$script:sitemapParseEpisodeOnly) { if (!$LinkCollection.seriesLinks.Contains($tverID.id)) { $LinkCollection.seriesLinks.Add($tverID.id) } } ; break }
					'specials' { if (!$script:sitemapParseEpisodeOnly) { if (!$LinkCollection.specialMainLinks.Contains($tverID.id)) { $LinkCollection.specialMainLinks.Add($tverID.id) } } ; break }	# * specials/{specialMainID}/{specialID}の形式なのでMainIDとして扱う
					'categories' { if (!$script:sitemapParseEpisodeOnly) { if (!$LinkCollection.categoryLinks.Contains($tverID.id)) { $LinkCollection.categoryLinks.Add($tverID.id) } } ; break }
				}
			}
		} catch {
			Write-Warning ($script:msg.UnknownContentsType -f $tverID.type, $tverID.id)
		}
	}

	# categoryLinksの処理 (specialMainLinks等は呼び出し元のループで処理される)
	if ((!$script:sitemapParseEpisodeOnly) -and ($LinkCollection.categoryLinks.Count -ne 0)) {
		foreach ($categoryID in @($LinkCollection.categoryLinks | Select-Object -Unique)) {
			Write-Information ($script:msg.ExtractingEpisodes -f (Get-Date), 'categories', $categoryID)
			Get-LinkFromKeyword -Id $categoryID -LinkType 'category' -LinkCollection ([Ref]$LinkCollection)
		}
		$LinkCollection.categoryLinks.Clear()
	}
	Remove-Variable -Name callSearchURL, searchResultsRaw, searchResults, urls, url, tverID, categoryID -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# マイページから番組ページのLinkを取得
#----------------------------------------------------------------------
function Get-LinkFromMyPage {
	<#
		.SYNOPSIS
			TVerのマイページから番組リンクを取得します。

		.DESCRIPTION
			TVerのマイページのコンテンツを解析し、ユーザーに関連する番組のリンクを取得します。
			マイページには以下のようなコンテンツが含まれます：
			- お気に入り
			- あとで見る
			- 視聴履歴
			- お気に入り

		.PARAMETER Page
			取得するマイページの種類を指定します：
			- fav: お気に入り
			- later: あとで見る
			- resume: 視聴履歴
			- favorite: お気に入り

		.PARAMETER LinkCollection
			リンクを格納するオブジェクトへの参照。

		.EXAMPLE
			Get-LinkFromMyPage -Page "fav" -LinkCollection $LinkCollection

		.EXAMPLE
			Get-LinkFromMyPage -Page "later" -LinkCollection $LinkCollection

		.NOTES
			この関数はTVerのマイページAPIを呼び出し、ユーザーに関連するコンテンツから
			番組リンクを抽出します。ログインが必要な場合があります。
	#>
	[CmdletBinding()]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$Page,
		[Parameter(Mandatory = $true)][PSCustomObject]$LinkCollection
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$baseURLPrefix = if ($script:myMemberSID) { 'https://member-api.tver.jp' ; $loginRequired = $true } else { 'https://platform-api.tver.jp' ; $loginRequired = $false }
	switch ($Page) {
		'fav' { $baseURL = ('{0}/service/api/v2/callMylistDetail/{1}' -f $baseURLPrefix, (ConvertTo-UnixTime (Get-Date))) ; $requireData = 'mylist' ; break }
		'later' { $baseURL = ('{0}/service/api/v2/callMyLater' -f $baseURLPrefix) ; $requireData = $Page ; break }
		'resume' { $baseURL = ('{0}/service/api/v2/callMyResume' -f $baseURLPrefix) ; $requireData = $Page ; break }
		'favorite' { $baseURL = ('{0}/service/api/v2/callMyFavorite' -f $baseURLPrefix) ; $requireData = 'mylist' ; break }
		default { Write-Warning ($script:msg.UnknownContentsType -f 'mypage', $Page) ; return }
	}
	Get-SearchResult -BaseURL $baseURL -Type 'mypage' -RequireData $requireData -LoginRequired $loginRequired -LinkCollection ([Ref]$LinkCollection)
	Remove-Variable -Name baseURLPrefix, baseURL, requireData, loginRequired -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# TVerの番組URLからエピソードIDを抽出
#----------------------------------------------------------------------
function Get-EpisodeIDFromURL {
	<#
		.SYNOPSIS
			TVerの番組URLからエピソードIDを抽出します。

		.DESCRIPTION
			「https://tver.jp/episodes/epxxxxxxxx?p=0」のように、共有時にクエリ文字列や
			フラグメントが付与されたURLや、「https://tver.jp/lp/episodes/epxxxxxxxx」形式のURLからも
			エピソードIDのみを取り出します。
			エピソードのURLでない場合(シリーズや特集のURLなど)は空文字を返します。

		.PARAMETER Url
			TVerの番組URL。

		.EXAMPLE
			Get-EpisodeIDFromURL -Url 'https://tver.jp/episodes/epuaqm8ooq?play=feature&p=0'
			# epuaqm8ooq

		.OUTPUTS
			String
	#>
	[CmdletBinding()]
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Url)
	Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $Url)
	# * 「https://tver.jp/lp/episodes/epxxxx」形式(/episodes/へリダイレクトされる)にも対応
	if ($Url -match '^https?://(?:www\.)?tver\.jp/(?:lp/)?episodes?/(ep[0-9a-z]+)(?:[/?#]|$)') { return $matches[1] }
	return ''
}
