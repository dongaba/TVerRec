################################################################################
#
#		TVer固有関数スクリプト(番組情報の取得と表示)
#
################################################################################
<#
	.SYNOPSIS
		TVerのAPI(新旧)から番組の詳細情報を取得する関数と、番組情報を表示する関数を定義します。

	.NOTES
		このファイルはtver_functions.ps1から読み込まれます。
		単体で読み込まず、tver_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#----------------------------------------------------------------------
# TVerのAPIを叩いて番組情報取得
#----------------------------------------------------------------------
function Get-VideoInfo {
	<#
		.SYNOPSIS
			TVerの番組情報を取得します。

		.DESCRIPTION
			指定されたエピソードIDを使用して、新世代API(contents-api.tver.jpのv2/episodes)から番組の詳細情報を取得します。
			1回の呼び出しで、シリーズ・シーズン・エピソードの情報、説明文、エピソード番号、字幕の有無が得られ、
			platform_uid・platform_tokenも不要です。
			次の場合は、旧API(Get-VideoInfoLegacy)にフォールバックします。
			- 新世代APIの呼び出しに失敗した場合、または必要な項目が得られなかった場合
			- 放送局IDがresources/broadcaster/broadcaster.confにない場合(旧APIの放送局名と同じ名称にするため。警告を表示します)

		.PARAMETER EpisodeID
			情報を取得するエピソードのID。

		.EXAMPLE
			Get-VideoInfo -EpisodeID "123456"

		.OUTPUTS
			PSCustomObject
			Get-VideoInfoLegacyと同じプロパティを持つオブジェクトを返します。
			新世代APIで取得した場合、versionNumは$nullです(旧APIのstatics取得用のバージョンのため不要)。

		.NOTES
			放送局名は、フォルダ名などに使われるため旧APIのBroadcasterNameと同じ値を返す必要があります。
			そのため新世代APIのproduction_provider(制作局)は使いません(放送局と異なる場合があるため)。
	#>
	[CmdletBinding()]
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $true)][String]$EpisodeID)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$tverVideoInfoURL = 'https://contents-api.tver.jp/contents/api/v2/episodes/{0}' -f $EpisodeID
	try {
		# Request-VideoInfoBatchで先読み済みなら、その応答を使う(使ったら破棄する)
		if ((Test-Path Variable:Script:videoInfoPrefetch) -and ($null -ne $script:videoInfoPrefetch) -and $script:videoInfoPrefetch.ContainsKey($EpisodeID)) {
			$response = $script:videoInfoPrefetch[$EpisodeID]
			$script:videoInfoPrefetch.Remove($EpisodeID)
		} else { $response = Invoke-RestMethod -Uri $tverVideoInfoURL -Method 'GET' -Headers $script:commonHttpHeader -TimeoutSec $script:timeoutSec }
		$episode = Get-JsonProperty $response @('episode')
		$series = Get-JsonProperty $response @('series')
		$season = Get-JsonProperty $response @('season')
		if (($null -eq $episode) -or ($null -eq $series)) { throw 'episode or series is missing' }
		$videoEpisodeID = [String](Get-JsonProperty $episode @('id'))
		if ($videoEpisodeID -eq '') { throw 'episode id is missing' }
		# 放送局名(旧APIのBroadcasterNameと同じ名称にするため対応表を使用)
		$broadcasterID = [String](Get-JsonProperty $episode @('broadcast_provider_id'))
		$mediaName = Get-BroadcasterName -BroadcasterID $broadcasterID
		if ([String]::IsNullOrEmpty($mediaName)) {
			if (!$script:unknownBroadcasterID.ContainsKey($broadcasterID)) {
				$script:unknownBroadcasterID[$broadcasterID] = $true
				Write-Warning ($script:msg.UnknownBroadcasterID -f $broadcasterID)
			}
			$legacyInfo = Get-VideoInfoLegacy -EpisodeID $EpisodeID
			if ($null -ne $legacyInfo) {
				# 旧APIで放送局名が取得できたので、次回以降は旧APIを使わずに済むよう対応表に自動で追記する
				Add-BroadcasterMapping -BroadcasterID $broadcasterID -BroadcasterName ([String]$legacyInfo.mediaName) | Out-Null
				return $legacyInfo
			}
			# * 旧APIでも取得できない場合は、他の放送局と混ざらないよう放送局IDをそのまま使用する
			Write-Warning ($script:msg.UnknownBroadcasterIDFallback -f $broadcasterID)
			$mediaName = $broadcasterID
		}
		# 終了日時(UNIX秒)。無ければISO 8601の値から変換する
		$endAt = Get-JsonProperty $episode @('view_status', 'end_at')
		if ($null -eq $endAt) { $endAt = [DateTimeOffset]::Parse([String](Get-JsonProperty $episode @('end_at'))).ToUnixTimeSeconds() }
		# * 実行環境のタイムゾーンに依存せず常に日本時間(JST)で扱う
		$endTime = ConvertFrom-UnixTimeToJst -UnixSeconds $endAt
		# 字幕の有無。項目が無いときは$nullとし、呼び出し側でyoutube-dlでの確認にフォールバックさせる
		$isSubtitleValue = Get-JsonProperty $episode @('is_subtitle')
		$isSubtitle = if ($null -ne $isSubtitleValue) { [Boolean]$isSubtitleValue } else { $null }
		# シリーズ名は旧APIのEpisode.Content.SeriesTitleに合わせ、series.titleを採用(比較して全件一致を確認済み)
		$videoSeries = Format-TitleText (Get-JsonProperty $series @('title'))
		$videoSeriesID = [String](Get-JsonProperty $series @('id'))
		$videoSeason = Format-TitleText (Get-JsonProperty $season @('title'))
		$videoSeasonID = [String](Get-JsonProperty $season @('id'))
		$episodeName = Format-TitleText (Get-JsonProperty $episode @('title'))
		# * 番組名もエピソード名もないと、ファイル名を決められないため、旧APIで取り直す
		if (!$videoSeries -and !$episodeName) { throw 'series title and episode title are missing' }
		$mediaName = Format-NarrowText $mediaName
		$providerName = Format-NarrowText (Get-JsonProperty $episode @('production_provider', 'display_name'))
		$broadcastDate = Format-BroadcastDateLabel (Get-JsonProperty $episode @('broadcast_date_label'))
		$descriptionText = Format-DescriptionText (Get-JsonProperty $episode @('description'))
		$videoEpisodeNum = Format-NarrowText (Get-JsonProperty $episode @('index_no'))
		$videoGenre = Format-GenreText -Genre (Get-JsonProperty $episode @('genres'))
	} catch {
		# * 新世代APIで取得できなかった場合は旧APIにフォールバック
		Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
		return (Get-VideoInfoLegacy -EpisodeID $EpisodeID)
	}
	return Build-VideoInfoObject -SeriesName $videoSeries -SeriesID $videoSeriesID -SeasonName $videoSeason -SeasonID $videoSeasonID -EpisodeNum $videoEpisodeNum -EpisodeID $videoEpisodeID -EpisodeName $episodeName -MediaName $mediaName -ProviderName $providerName -BroadcastDate $broadcastDate -EndTime $endTime -VersionNum $null -IsSubtitle $isSubtitle -VideoInfoURL $tverVideoInfoURL -DescriptionText $descriptionText -Genre $videoGenre -Duration (Get-JsonProperty $episode @('duration'))
}

#----------------------------------------------------------------------
# 新世代APIの番組情報を並列で先読み
#----------------------------------------------------------------------
function Request-VideoInfoBatch {
	<#
		.SYNOPSIS
			複数のエピソードの番組情報を、新世代API(contents-api.tver.jpのv2/episodes)から並列で取得しておきます。

		.DESCRIPTION
			指定されたエピソードIDのリクエストを同時に送信し、すべての応答を待ってから、
			JSONを変換した結果を`$script:videoInfoPrefetch`に格納します。
			Get-VideoInfoは先読み済みの応答があればそれを使うため、番組ごとに通信を待たずに済みます。
			取得に失敗したエピソードは格納しないため、Get-VideoInfoが従来どおり個別に取得します(旧APIへのフォールバックも従来どおり)。

		.PARAMETER EpisodeIDs
			先読みするエピソードIDの配列を指定します。同時に送信するため、件数は呼び出し元で調整してください。

		.OUTPUTS
			[Void]

		.EXAMPLE
			Request-VideoInfoBatch -EpisodeIDs @('epXXXXXXXX', 'epYYYYYYYY')

		.NOTES
			先読み結果とHttpClientは呼び出し元(generate_list.ps1)がClear-VideoInfoPrefetchで破棄します。
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][String[]]$EpisodeIDs)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (!(Test-Path Variable:Script:videoInfoPrefetch) -or ($null -eq $script:videoInfoPrefetch)) { $script:videoInfoPrefetch = @{} }
	if (!(Test-Path Variable:Script:videoInfoHttpClient) -or !$script:videoInfoHttpClient) {
		Add-Type -AssemblyName System.Net.Http -ErrorAction SilentlyContinue
		$handler = [System.Net.Http.HttpClientHandler]::new()
		$handler.AutomaticDecompression = [System.Net.DecompressionMethods]::GZip -bor [System.Net.DecompressionMethods]::Deflate
		$script:videoInfoHttpClient = [System.Net.Http.HttpClient]::new($handler)
		$script:videoInfoHttpClient.Timeout = [TimeSpan]::FromSeconds([Double]$script:timeoutSec)
	}
	# リクエストをまとめて送信
	$tasks = [ordered]@{}
	foreach ($episodeID in $EpisodeIDs) {
		if ([String]::IsNullOrEmpty($episodeID) -or $tasks.Contains($episodeID)) { continue }
		try {
			$request = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Get, ('https://contents-api.tver.jp/contents/api/v2/episodes/{0}' -f $episodeID))
			foreach ($header in $script:commonHttpHeader.GetEnumerator()) { $request.Headers.TryAddWithoutValidation($header.Key, [String]$header.Value) | Out-Null }
			$tasks[$episodeID] = $script:videoInfoHttpClient.SendAsync($request)
		} catch { Write-Debug ('{0} - {1} - {2}' -f $MyInvocation.MyCommand.Name, $episodeID, $_.Exception.Message) }
	}
	# 応答を受け取り、成功したものだけ格納
	foreach ($episodeID in $tasks.Keys) {
		try {
			$response = $tasks[$episodeID].GetAwaiter().GetResult()
			try {
				if ($response.IsSuccessStatusCode) { $script:videoInfoPrefetch[$episodeID] = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json }
				else { Write-Debug ('{0} - {1} - HTTP {2}' -f $MyInvocation.MyCommand.Name, $episodeID, [Int]$response.StatusCode) }
			} finally { $response.Dispose() }
		} catch { Write-Debug ('{0} - {1} - {2}' -f $MyInvocation.MyCommand.Name, $episodeID, $_.Exception.Message) }
	}
}

#----------------------------------------------------------------------
# 番組情報の先読み結果の破棄
#----------------------------------------------------------------------
function Get-VideoInfoPrefetchSubtitle {
	<#
		.SYNOPSIS
			Request-VideoInfoBatchで先読みした番組情報から、字幕の有無を返します。

		.DESCRIPTION
			先読みした番組情報は消しません(このあとで、Get-VideoInfoが使うため)。

		.PARAMETER EpisodeID
			エピソードIDを指定します。

		.OUTPUTS
			[Object]
			`$true`: 字幕あり、`$false`: 字幕なし、`$null`: 分からない(先読みしていない、または、番組情報に字幕の有無がない)
	#>
	[OutputType([Object])]
	Param ([Parameter(Mandatory = $true)][String]$EpisodeID)
	if (!(Test-Path Variable:Script:videoInfoPrefetch) -or ($null -eq $script:videoInfoPrefetch) -or !$script:videoInfoPrefetch.ContainsKey($EpisodeID)) { return $null }
	$value = Get-JsonProperty $script:videoInfoPrefetch[$EpisodeID] @('episode', 'is_subtitle')
	if ($null -eq $value) { return $null }
	return [Boolean]$value
}

#----------------------------------------------------------------------
# 先読みした番組情報の破棄
#----------------------------------------------------------------------
function Clear-VideoInfoPrefetch {
	<#
		.SYNOPSIS
			Request-VideoInfoBatchの先読み結果とHttpClientを破棄します。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'スクリプト内のキャッシュ変数を破棄するだけで、システムの状態は変更しない')]
	[OutputType([Void])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if ((Test-Path Variable:Script:videoInfoHttpClient) -and $script:videoInfoHttpClient) { $script:videoInfoHttpClient.Dispose() }
	Remove-Variable -Name videoInfoPrefetch, videoInfoHttpClient -Scope Script -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# タグ・新着・まもなく配信終了の番組の一覧の取得
#----------------------------------------------------------------------
function ConvertFrom-TagEndLabel {
	<#
		.SYNOPSIS
			一覧にある、配信終了日時の表示(「1/8(金)8:59 終了」など)を、UNIX秒に変換します。

		.DESCRIPTION
			一覧には、配信終了まで1週間未満の番組だけ、終了する日時(日本時間)が書かれています。
			年は書かれていないため、今に最も近い年とみなします。

		.PARAMETER Label
			配信終了日時の表示を指定します。

		.PARAMETER Now
			今の日時を指定します。

		.OUTPUTS
			[Int64] 配信終了日時(UNIX秒)。「終了まで1週間以上」など、日時が分からないものは0
	#>
	[OutputType([Int64])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Label,
		[Parameter(Mandatory = $false)][DateTimeOffset]$Now = [DateTimeOffset]::UtcNow
	)
	if ($Label -notmatch '^([0-9]{1,2})/([0-9]{1,2})\([^)]*\)\s*([0-9]{1,2}):([0-9]{2})\s*終了$') { return [Int64]0 }
	$jst = [TimeSpan]::FromHours(9)
	try {
		$endAt = [DateTimeOffset]::new($Now.ToOffset($jst).Year, [Int]$Matches[1], [Int]$Matches[2], [Int]$Matches[3], [Int]$Matches[4], 0, $jst)
		if (($Now - $endAt).TotalDays -gt 180) { $endAt = $endAt.AddYears(1) }
		elseif (($endAt - $Now).TotalDays -gt 180) { $endAt = $endAt.AddYears(-1) }
		return $endAt.ToUnixTimeSeconds()
	} catch { return [Int64]0 }
}

function Add-EpisodeFromList {
	<#
		.SYNOPSIS
			新世代API(contents-api.tver.jp)の番組の一覧を、最後まで取得します。

		.DESCRIPTION
			一覧を100件ずつ取得し、エピソードIDと配信終了日時をEpisodeLinksに加えます。
			途中で失敗したときは、そこまでに取得できた番組だけが加わります。

		.PARAMETER ListURL
			一覧のURLを指定します。「?」から後ろのパラメータも含めます。

		.PARAMETER EpisodeLinks
			取得した番組を加えるハッシュテーブル(エピソードIDと配信終了日時(UNIX秒、0は不明))を指定します。

		.OUTPUTS
			[Boolean] 最後まで取得できたかどうか。

		.EXAMPLE
			Add-EpisodeFromList -ListURL 'https://contents-api.tver.jp/contents/api/v1/page/newer?filter=drama' -EpisodeLinks $episodeLinks
	#>
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $true)][String]$ListURL,
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][Hashtable]$EpisodeLinks
	)
	Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $ListURL)
	$maxPageNum = 200	# 続きの位置が終わらない応答が返ったときに、止まらなくなるのを防ぐ
	$cursor = ''
	try {
		for ($pageNum = 1 ; $pageNum -le $maxPageNum ; $pageNum++) {
			$pageURL = $ListURL
			if ($cursor) { $pageURL += ('{0}cursor={1}' -f $(if ($ListURL.Contains('?')) { '&' } else { '?' }), [Uri]::EscapeDataString($cursor)) }
			$listPage = Invoke-RestMethod -Uri $pageURL -Method 'GET' -Headers $script:commonHttpHeader -TimeoutSec $script:timeoutSec -ErrorAction 'Stop'
			$sections = Get-JsonProperty $listPage @('floor', 'sections')
			if ($null -eq $sections) { return $false }	# 一覧の形が変わったときに、取得できたと間違えないようにする
			foreach ($section in @($sections)) {
				foreach ($item in @(Get-JsonProperty $section @('items'))) {
					$id = [String](Get-JsonProperty $item @('id'))
					if ($id -and ((Get-JsonProperty $item @('item_type')) -eq 'episode')) { $EpisodeLinks[$id] = ConvertFrom-TagEndLabel -Label ([String](Get-JsonProperty $item @('sub_caption'))) }
				}
			}
			$cursor = [String](Get-JsonProperty $listPage @('floor', 'cursor'))
			if (!$cursor) { return $true }
		}
	} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	return $false
}

function Get-TopicEpisodeList {
	<#
		.SYNOPSIS
			TVerの「新着」または「まもなく配信終了」の番組を、件数の上限なしで取得します。

		.DESCRIPTION
			新世代API(contents-api.tver.jp)の一覧を、100件ずつ最後まで取得します。
			途中で失敗したときは、そこまでに取得できた番組を返します。全部そろったかどうかは、IsCompleteで分かります。

		.PARAMETER Topic
			一覧の種類を指定します。「new」(新着)または「end」(まもなく配信終了)です。

		.PARAMETER Genre
			ジャンルを指定します。「all」なら、すべてのジャンルです。

		.OUTPUTS
			[PSCustomObject]
			EpisodeLinks(エピソードIDと配信終了日時(UNIX秒、0は不明)のハッシュテーブル)、IsComplete(全部そろったかどうか)。

		.EXAMPLE
			Get-TopicEpisodeList -Topic 'new' -Genre 'drama'
	#>
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][ValidateSet('new', 'end')][String]$Topic,
		[Parameter(Mandatory = $true)][String]$Genre
	)
	Write-Debug ('{0} - {1}/{2}' -f $MyInvocation.MyCommand.Name, $Topic, $Genre)
	$listURL = 'https://contents-api.tver.jp/contents/api/v1/page/{0}' -f $(if ($Topic -eq 'new') { 'newer' } else { 'ending_soon' })
	if ($Genre -ne 'all') { $listURL += ('?filter={0}' -f [Uri]::EscapeDataString($Genre)) }
	$result = [PSCustomObject]@{ EpisodeLinks = @{} ; IsComplete = $false }
	$result.IsComplete = Add-EpisodeFromList -ListURL $listURL -EpisodeLinks $result.EpisodeLinks
	return $result
}

function Get-TagEpisodeList {
	<#
		.SYNOPSIS
			TVerのタグが付いた番組を、件数の上限なしで取得します。

		.DESCRIPTION
			新世代API(contents-api.tver.jp)の一覧を、100件ずつ最後まで取得します。
			途中で失敗したときは、そこまでに取得できた番組を返します。全部そろったかどうかは、IsCompleteで分かります。

		.PARAMETER Tag
			タグのIDを指定します。

		.PARAMETER KnownCount
			すでに分かっている番組の数を指定します。TVerの示す件数がこの数以下なら、一覧を取得しません。

		.OUTPUTS
			[PSCustomObject]
			EpisodeLinks(エピソードIDと配信終了日時(UNIX秒、0は不明)のハッシュテーブル。IDの大文字小文字は区別しない)、TotalCount(TVerの示す件数。不明なら0)、IsComplete(全部そろったかどうか)。

		.EXAMPLE
			Get-TagEpisodeList -Tag 'drama'
	#>
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][String]$Tag,
		[Parameter(Mandatory = $false)][Int]$KnownCount = 0
	)
	Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $Tag)
	$tagURL = 'https://contents-api.tver.jp/contents/api/v2/page/tags/{0}' -f [Uri]::EscapeDataString($Tag)
	$query = 'type=episode&sort=newest'
	$result = [PSCustomObject]@{ EpisodeLinks = @{} ; TotalCount = 0 ; IsComplete = $false }
	try {
		# 一覧の応答には全体の件数がないため、タグの画面の応答から取得する
		$tagPage = Invoke-RestMethod -Uri ('{0}?{1}' -f $tagURL, $query) -Method 'GET' -Headers $script:commonHttpHeader -TimeoutSec $script:timeoutSec -ErrorAction 'Stop'
		$summary = @(Get-JsonProperty $tagPage @('floor', 'sections')).Where({ (Get-JsonProperty $_ @('section_id')) -eq 'tag-episode-summary-section' })
		if ($summary.Count -gt 0) { $result.TotalCount = [Int](Get-JsonProperty $summary[0] @('total_count')) }
		if ($result.TotalCount -le 0) { Write-Debug ('{0} - total_count not found' -f $MyInvocation.MyCommand.Name) ; return $result }
		if ($result.TotalCount -le $KnownCount) { $result.IsComplete = $true ; return $result }
		$isLastPage = Add-EpisodeFromList -ListURL ('{0}/list?{1}' -f $tagURL, $query) -EpisodeLinks $result.EpisodeLinks
		$result.IsComplete = $isLastPage -and ($result.EpisodeLinks.Count -ge $result.TotalCount)
	} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	if (!$result.IsComplete) { Write-Debug ('{0} - incomplete {1}/{2}' -f $MyInvocation.MyCommand.Name, $result.EpisodeLinks.Count, $result.TotalCount) }
	return $result
}

#----------------------------------------------------------------------
# 字幕がある番組の一覧の取得
#----------------------------------------------------------------------
function Get-SubtitledEpisodeIDSet {
	<#
		.SYNOPSIS
			TVerで配信中の、字幕がある番組のエピソードIDの集合(HashSet)を返します。

		.DESCRIPTION
			TVerの「字幕ガイドあり」のタグ(texttrackon)の一覧を、100件ずつ最後まで取得します。
			字幕の確認で、番組情報を1件ずつ取得する代わりに使います。
			一覧が欠けていると、字幕が追加された番組を見落とすため、途中で失敗したときや、
			取得できた件数がTVerの示す件数より少ないときは、`$null`を返します。

		.OUTPUTS
			[System.Collections.Generic.HashSet[String]] 大文字小文字を区別しないエピソードIDの集合。一覧をすべて取得できなければ`$null`
	#>
	[OutputType([System.Collections.Generic.HashSet[String]])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$tagList = Get-TagEpisodeList -Tag 'texttrackon'
	if (!$tagList.IsComplete) { return $null }
	$idSet = [System.Collections.Generic.HashSet[String]]::new([String[]]@($tagList.EpisodeLinks.Keys), [System.StringComparer]::OrdinalIgnoreCase)
	return , $idSet
}

#----------------------------------------------------------------------
# エピソードIDを配信終了日時の昇順(終了が近い順)に並べ替え
#----------------------------------------------------------------------
function Get-EpisodeIDSortedByEndAt {
	<#
		.SYNOPSIS
			エピソードIDを、配信終了が近い順に並べ替えます。

		.DESCRIPTION
			配信終了日時(UNIX秒)が分かっているものを昇順に並べ、不明なものは末尾に収集順のまま並べます。
			終了日時はEndAtMapから取得します。FetchUnknownを指定すると、EndAtMapにないものは
			Request-VideoInfoBatchで並列に先読みして取得します(先読み結果はGet-VideoInfoが再利用するため、
			ダウンロード時の通信は増えません。取得に失敗したものは不明として扱います)。

		.PARAMETER EpisodeIDs
			並べ替え対象のエピソードIDの配列を指定します。

		.PARAMETER EndAtMap
			エピソードIDをキー、配信終了日時(UNIX秒、0は不明)を値とするハッシュテーブルを指定します。

		.PARAMETER FetchUnknown
			終了日時が不明なものを番組情報APIから取得する場合に指定します。

		.OUTPUTS
			[String[]] 並べ替えたエピソードIDの配列
	#>
	[OutputType([String[]])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][String[]]$EpisodeIDs,
		[Parameter(Mandatory = $false)][Hashtable]$EndAtMap = @{},
		[Parameter(Mandatory = $false)][Switch]$FetchUnknown
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if ($EpisodeIDs.Count -le 1) { return @($EpisodeIDs) }
	$endAts = @{}
	$unknownIDs = [System.Collections.Generic.List[String]]::new()
	foreach ($episodeID in $EpisodeIDs) {
		$endAt = if ($EndAtMap.ContainsKey($episodeID) -and ($null -ne $EndAtMap[$episodeID])) { [Int64]$EndAtMap[$episodeID] } else { 0 }
		if ($endAt -gt 0) { $endAts[$episodeID] = $endAt } else { $unknownIDs.Add($episodeID) }
	}
	if ($FetchUnknown -and ($unknownIDs.Count -gt 0)) {
		$chunkSize = 20
		for ($i = 0 ; $i -lt $unknownIDs.Count ; $i += $chunkSize) {
			$chunk = @($unknownIDs.GetRange($i, [Math]::Min($chunkSize, $unknownIDs.Count - $i)))
			try { Request-VideoInfoBatch -EpisodeIDs $chunk } catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
		}
		if ((Test-Path Variable:Script:videoInfoPrefetch) -and ($null -ne $script:videoInfoPrefetch)) {
			foreach ($episodeID in $unknownIDs) {
				if (!$script:videoInfoPrefetch.ContainsKey($episodeID)) { continue }
				try {
					$episode = Get-JsonProperty $script:videoInfoPrefetch[$episodeID] @('episode')
					$endAt = Get-JsonProperty $episode @('view_status', 'end_at')
					if ($null -eq $endAt) { $endAt = [DateTimeOffset]::Parse([String](Get-JsonProperty $episode @('end_at'))).ToUnixTimeSeconds() }
					if ([Int64]$endAt -gt 0) { $endAts[$episodeID] = [Int64]$endAt }
				} catch { Write-Debug ('{0} - {1} - {2}' -f $MyInvocation.MyCommand.Name, $episodeID, $_.Exception.Message) }
			}
		}
	}
	$order = 0
	$sorted = @($EpisodeIDs | ForEach-Object {
			[PSCustomObject]@{ ID = $_ ; Key = $(if ($endAts.ContainsKey($_)) { $endAts[$_] } else { [Int64]::MaxValue }) ; Order = $order++ }
		} | Sort-Object Key, Order | ForEach-Object { $_.ID })
	return $sorted
}

#----------------------------------------------------------------------
# 旧APIを叩いて番組情報取得
#----------------------------------------------------------------------
function Get-VideoInfoLegacy {
	<#
		.SYNOPSIS
			旧API(platform-api / statics)でTVerの番組情報を取得します。

		.DESCRIPTION
			指定されたエピソードIDを使用して、旧APIから番組の詳細情報を取得します。
			新世代API(contents-api)で取得できない場合や、放送局IDが対応表にない場合のフォールバックとして
			Get-VideoInfoから呼び出されます。
			取得される情報には以下のようなものがあります：
			- シリーズ情報
			- シーズン情報
			- エピソード情報
			- 放送局情報
			- 放送日時
			- 配信終了日時
			- 番組説明

		.PARAMETER EpisodeID
			情報を取得するエピソードのID。

		.EXAMPLE
			Get-VideoInfoLegacy -EpisodeID "123456"

		.OUTPUTS
			PSCustomObject
			以下のプロパティを持つオブジェクトを返します：
			- seriesName: シリーズ名
			- seriesID: シリーズID
			- seriesPageURL: シリーズページのURL
			- seasonName: シーズン名
			- seasonID: シーズンID
			- episodeNum: エピソード番号
			- episodeID: エピソードID
			- episodePageURL: エピソードページのURL
			- episodeName: エピソード名
			- mediaName: 放送局名
			- providerName: 制作会社名
			- broadcastDate: 放送日
			- endTime: 配信終了日時
			- versionNum: バージョン番号
			- isSubtitle: 字幕の有無($true/$false。取得できなければ$null)
			- videoInfoURL: 動画情報のURL
			- descriptionText: 番組説明

		.NOTES
			この関数はTVerのAPIを呼び出し、番組の詳細情報を取得します。
			取得した情報は整形されて返されます。
	#>
	Param ([Parameter(Mandatory = $true)][String]$EpisodeID)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	#----------------------------------------------------------------------
	# 番組説明以外
	$tverVideoInfoBaseURL = 'https://platform-api.tver.jp/service/api/v1/callEpisode/'
	$tverVideoInfoURL = ('{0}{1}?platform_uid={2}&platform_token={3}' -f $tverVideoInfoBaseURL, $EpisodeID, $script:platformUID, $script:platformToken)
	try { $response = Invoke-RestMethod -Uri $tverVideoInfoURL -Method 'GET' -Headers $script:commonHttpHeader -TimeoutSec $script:timeoutSec }
	catch { Write-Warning ($script:msg.HttpOtherError -f $_.Exception.Message) ; return }
	# * 応答に番組の情報が入っていないときは、この番組だけを飛ばす(そのまま続けると、エラーで処理全体が止まる)
	if ($null -eq (Get-JsonProperty $response @('Result', 'Episode', 'Content', 'EndAt'))) { Write-Warning ($script:msg.VideoInfoRetrievalFailed -f $EpisodeID) ; return }
	# シリーズ
	<#
		* Series.Content.Titleだと複数シーズンがある際に現在メインで配信中のシリーズ名が返ってくることがある
		* Episode.Content.SeriesTitleだとSeries名+Season名が設定される番組もある
		* 3.2.2からEpisode.Content.SeriesTitleを採用することとする。
		* 理由は、Series.Content.Titleだとファイル名が冗長になることがあることと、複数シーズン配信時に最新シーズン名になってしまうことがあるため。
	#>
	$videoSeries = Format-TitleText (Get-JsonProperty $response @('Result', 'Episode', 'Content', 'SeriesTitle'))
	$videoSeriesID = Get-JsonProperty $response @('Result', 'Series', 'Content', 'Id')
	# シーズン
	$videoSeason = Format-TitleText (Get-JsonProperty $response @('Result', 'Season', 'Content', 'Title'))
	$videoSeasonID = Get-JsonProperty $response @('Result', 'Season', 'Content', 'Id')
	# エピソード
	$episodeName = Format-TitleText (Get-JsonProperty $response @('Result', 'Episode', 'Content', 'Title'))
	$videoEpisodeID = Get-JsonProperty $response @('Result', 'Episode', 'Content', 'Id')
	# 放送局
	$mediaName = Format-NarrowText (Get-JsonProperty $response @('Result', 'Episode', 'Content', 'BroadcasterName'))
	$providerName = Format-NarrowText (Get-JsonProperty $response @('Result', 'Episode', 'Content', 'ProductionProviderName'))
	# 放送日
	$broadcastDate = Format-BroadcastDateLabel (Get-JsonProperty $response @('Result', 'Episode', 'Content', 'BroadcastDateLabel'))
	# 配信終了日時
	# * 実行環境のタイムゾーンに依存せず常に日本時間(JST)で扱う。ローカル時刻変換後に+9hするとJST環境で9時間ずれる
	$endTime = ConvertFrom-UnixTimeToJst -UnixSeconds (Get-JsonProperty $response @('Result', 'Episode', 'Content', 'EndAt'))
	#----------------------------------------------------------------------
	# 番組説明
	try {
		$versionNum = Get-JsonProperty $response @('Result', 'Episode', 'Content', 'version')
		$tverVideoInfoBaseURL = 'https://statics.tver.jp/content/episode/'
		$tverVideoInfoURL = ('{0}{1}.json?v={2}' -f $tverVideoInfoBaseURL, $EpisodeID, $versionNum)
		$httpParams = @{
			Uri        = $tverVideoInfoURL
			Method     = 'GET'
			Headers    = $script:commonHttpHeader
			TimeoutSec = $script:timeoutSec
		}
		if ($script:proxyUrl) { $httpParams.Proxy = $script:proxyUrl }
		$videoInfo = Invoke-RestMethod @httpParams
		Write-Debug $videoInfo
		$descriptionText = Format-DescriptionText $videoInfo.Description
		$videoEpisodeNum = Format-NarrowText $videoInfo.No
		# 字幕の有無(エピソードJSONのisSubtitle)。項目が無いときは$nullとし、呼び出し側でyoutube-dlでの確認にフォールバックさせる
		$isSubtitle = if ($videoInfo.PSObject.Properties.Name -contains 'isSubtitle') { [Boolean]$videoInfo.isSubtitle } else { $null }
		# * StreaksやBrightcoveからM3U8を取得する処理は不要になったため削除(過去の実装はgitの履歴を参照)
	} catch { Write-Warning ($script:msg.VideoInfoRetrievalFailed -f $_.Exception.Message) ; return }

	return Build-VideoInfoObject -SeriesName $videoSeries -SeriesID $videoSeriesID -SeasonName $videoSeason -SeasonID $videoSeasonID -EpisodeNum $videoEpisodeNum -EpisodeID $videoEpisodeID -EpisodeName $episodeName -MediaName $mediaName -ProviderName $providerName -BroadcastDate $broadcastDate -EndTime $endTime -VersionNum $versionNum -IsSubtitle $isSubtitle -VideoInfoURL $tverVideoInfoURL -DescriptionText $descriptionText
}

#----------------------------------------------------------------------
# 番組情報表示
#----------------------------------------------------------------------
function Show-VideoInfo {
	<#
		.SYNOPSIS
			番組の基本情報をコンソールに表示します。

		.DESCRIPTION
			指定されたビデオ情報から、番組名、放送日、メディア名、終了日時、
			エピソード詳細などの情報をコンソールに表示します。

		.PARAMETER VideoInfo
			表示する番組情報を含むオブジェクトを指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.EXAMPLE
			Show-VideoInfo -VideoInfo $VideoInfo

		.NOTES
			この関数は以下の情報を表示します：
			1. エピソード名（ファイル名から拡張子を除いたもの）
			2. 放送日
			3. メディア名
			4. 終了日時
			5. エピソード詳細（説明文）
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$VideoInfo)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# 末尾の「.拡張子」だけを取り除く(Replaceだと、番組名の中の「mp4」「ts」まで消えてしまうため)
	$ext = ('.{0}' -f $script:videoContainerFormat)
	$episodeName = if ($VideoInfo.fileName.EndsWith($ext, [StringComparison]::OrdinalIgnoreCase)) { $VideoInfo.fileName.Substring(0, $VideoInfo.fileName.Length - $ext.Length) } else { $VideoInfo.fileName }
	Write-Output ($script:msg.EpisodeName -f $episodeName)
	Write-Output ($script:msg.BroadcastDate -f $VideoInfo.broadcastDate)
	Write-Output ($script:msg.MediaName -f $VideoInfo.mediaName)
	Write-Output ($script:msg.EndDate -f $VideoInfo.endTime)
	<#
		Write-Output ($script:msg.IsBrightcove -f $VideoInfo.isBrightcove)
		Write-Output ($script:msg.IsStreaks -f $VideoInfo.isStreaks)
	#>
	Write-Output ($script:msg.EpisodeDetail -f $VideoInfo.descriptionText)
}

#----------------------------------------------------------------------
# 番組情報デバッグ表示
#----------------------------------------------------------------------
function Show-VideoDebugInfo {
	<#
		.SYNOPSIS
			番組のデバッグ情報をコンソールに表示します。

		.DESCRIPTION
			指定されたビデオ情報から、デバッグ用の情報（エピソードページURL）を
			コンソールに表示します。

		.PARAMETER VideoInfo
			表示する番組情報を含むオブジェクトを指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.EXAMPLE
			Show-VideoDebugInfo -VideoInfo $VideoInfo

		.NOTES
			この関数は以下の情報を表示します：
			1. エピソードページのURL
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$VideoInfo)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	Write-Debug $VideoInfo.episodePageURL
}
