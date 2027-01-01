###################################################################################
#
#		ブラウザー版GUIの、キーワードを画面で選ぶ機能の関数
#
###################################################################################
Set-StrictMode -Version Latest

# * キーワードファイルは、コメントや並び順も含めて利用者のものなので、作り直さずに、変えた行だけを書き換える。
#   選択肢は見本のファイル(keyword.sample.conf)から作るので、ジャンルなどが増えたときは、見本に足すだけでよい

# 見本のうち、画面で選べるようにする種類。番組ID・タレントID・フリーワードは書き方の例なので、選択肢にしない。
# トップページとサイトマップは対象が多すぎるため、ここでは案内しない(ファイルを直接編集すれば使える)
$script:webKeywordChoiceTypes = @('tag', 'new', 'end', 'ranking')
# 「#」で無効にした行のうち、説明文ではなくキーワードとみなす種類
$script:webKeywordIdTypes = @('series', 'talents', 'episodes', 'mypage') + $script:webKeywordChoiceTypes
# TVerのお気に入り。登録した番組・タレントのすべての回が対象になるもの(mypage/favは新着の回だけ)を使う
$script:webKeywordFavorite = 'mypage/favorite'
# 番組名で検索したときに、画面に出す番組の数の上限
$script:webKeywordSearchMax = 30

#----------------------------------------------------------------------
# キーワードファイルの1行の読み取り
#----------------------------------------------------------------------
function ConvertFrom-WebKeywordLine {
	<#
		.SYNOPSIS
			キーワードファイルの1行から、キーワード、名前(行末のコメント)、有効かどうかを取り出します。

		.DESCRIPTION
			TVerのURLで書かれた行は「series/xxxx」の形にそろえるので、書き方が違っても同じ番組だと分かります。
			「#」で始まる行は、「種類/ID」かTVerのURLが書かれているときだけ、無効にしたキーワードとして扱います(説明文と区別するため)。

		.OUTPUTS
			[Hashtable] Keyword、Name、Enabled。キーワードの行でなければ$null。
	#>
	[OutputType([Hashtable])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Line)
	# 有効かどうかの判定は、Read-KeywordListと同じ(先頭が「#」の行と空行は無効)
	$enabled = $Line -notmatch '^\s*(#.*)?$'
	$text = if ($enabled) { $Line.Trim() } else { ($Line -replace '^\s*#+\s*', '').Trim() }
	if ($text -notmatch '^([^\s#]+)((?:\s+[-－]?genre[:：][^\s#]*)*)\s*(?:#+\s*(.*))?') { return $null }
	$keyword = $Matches[1]
	# ジャンルの条件(Split-KeywordGenreを参照)は、キーワードが同じ番組を区別しないように、名前の前に付けて画面に出す
	$name = (@($Matches[2], $Matches[3]).ForEach({ ([String]$_).Trim() -replace '\s+', ' ' }).Where({ $_ })) -join ' '
	$keyword = $keyword -replace '^https?://(?:www\.)?tver\.jp/', '' -replace '^lp/(?=(?:episodes|series)/)', ''
	$isId = $keyword -match '^([a-z]+)/(\w+)(?:[/?].*)?$'
	if ($isId) { $keyword = '{0}/{1}' -f $Matches[1], $Matches[2] }
	if (!$enabled -and (!$isId -or ($keyword.Split('/')[0] -cnotin $script:webKeywordIdTypes))) { return $null }
	return @{ Keyword = $keyword ; Name = $name ; Enabled = $enabled }
}

#----------------------------------------------------------------------
# 選択肢
#----------------------------------------------------------------------
function Get-WebKeywordChoice {
	<#
		.SYNOPSIS
			見本のキーワードファイルから、画面で選べるジャンルや放送局などを、見出しごとに返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary[]] title(見出し)と items(keyword、name)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary[]])]
	Param ()
	$groups = [System.Collections.Generic.List[Object]]::new()
	if (!(Test-Path -LiteralPath $script:keywordFileSamplePath -PathType Leaf)) { return @() }
	$group = $null
	$afterRule = $false
	foreach ($line in [System.IO.File]::ReadAllLines($script:keywordFileSamplePath, [System.Text.Encoding]::UTF8)) {
		# 罫線の次の行が見出し。ただし、見出しと説明の下の罫線の次は、キーワードか空行
		if ($line -match '^#-{5,}') { $afterRule = $true ; continue }
		$entry = ConvertFrom-WebKeywordLine -Line $line
		if ($null -eq $entry) {
			if ($afterRule -and ($line -match '^#\s*(\S.*)$')) {
				$group = [Ordered]@{ title = $Matches[1].Trim() ; items = [System.Collections.Generic.List[Object]]::new() }
				$groups.Add($group)
			}
		} elseif (($null -ne $group) -and ($entry.Keyword.Split('/')[0] -cin $script:webKeywordChoiceTypes)) {
			$group.items.Add([Ordered]@{ keyword = $entry.Keyword ; name = $entry.Name })
		}
		$afterRule = $false
	}
	return @($groups.Where({ $_.items.Count -gt 0 }))
}

#----------------------------------------------------------------------
# キーワードの一覧
#----------------------------------------------------------------------
function Get-WebKeyword {
	<#
		.SYNOPSIS
			画面で選ぶための、選択肢と、いまのキーワードファイルの状態を返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			stamp(保存するときに渡す目印)、favorite(TVerのお気に入り)、connected(お気に入りを読むための認証情報があるか)、
			groups(選択肢。on は有効かどうか)、
			others(選択肢にない、番組やフリーワードなど。無効にした番組も含む)、
			missing(有効なもののうち、最後に検索したときに番組が見つからなかったもの。since は、いつから見つからないか)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$file = Get-WebFileContent -Name 'btnKeywordOpen'
	$entries = [System.Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
	# ファイルがまだ無いときに返ってくる見本の内容は、書き方の例を含むので、利用者のキーワードとして扱わない
	if ($file.exists) {
		foreach ($line in ($file.text -split '\r\n|\r|\n')) {
			$entry = ConvertFrom-WebKeywordLine -Line $line
			if ($null -eq $entry) { continue }
			# 同じキーワードが何行もあるときは、1行でも有効なら有効
			if (!$entries.Contains($entry.Keyword)) { $entries[$entry.Keyword] = $entry }
			elseif ($entry.Enabled) { $entries[$entry.Keyword].Enabled = $true }
		}
	}
	$known = [System.Collections.Generic.HashSet[String]]::new([StringComparer]::Ordinal)
	$known.Add($script:webKeywordFavorite) | Out-Null
	$groups = @(Get-WebKeywordChoice)
	foreach ($group in $groups) {
		foreach ($item in $group.items) {
			$known.Add($item.keyword) | Out-Null
			$item.on = $entries.Contains($item.keyword) -and $entries[$item.keyword].Enabled
		}
	}
	# 無効のものは、画面で無効にした番組・タレントを戻せるように出す。見本に書かれている例は、利用者が登録したものではないので出さない
	$examples = [System.Collections.Generic.HashSet[String]]::new([StringComparer]::Ordinal)
	if (Test-Path -LiteralPath $script:keywordFileSamplePath -PathType Leaf) {
		foreach ($line in [System.IO.File]::ReadAllLines($script:keywordFileSamplePath, [System.Text.Encoding]::UTF8)) {
			$entry = ConvertFrom-WebKeywordLine -Line $line
			if ($null -ne $entry) { $examples.Add($entry.Keyword) | Out-Null }
		}
	}
	$others = @($entries.Values.Where({ !$known.Contains($_.Keyword) -and ($_.Enabled -or (($_.Keyword -cmatch '^(?:series|talents)/') -and !$examples.Contains($_.Keyword))) }).ForEach({
				[Ordered]@{ keyword = $_.Keyword ; name = $_.Name ; on = $_.Enabled }
			}))
	$favorite = [Ordered]@{
		keyword = $script:webKeywordFavorite
		name    = [String]$script:msg.WebKeywordFavorite
		on      = $entries.Contains($script:webKeywordFavorite) -and $entries[$script:webKeywordFavorite].Enabled
	}
	return [Ordered]@{ stamp = $file.stamp ; favorite = $favorite ; connected = (Test-WebMyPageSetting) ; groups = $groups ; others = $others ; missing = @(Get-WebMissingKeyword -Entry $entries) }
}

#----------------------------------------------------------------------
# 番組が見つからないキーワード
#----------------------------------------------------------------------
function Get-WebMissingKeyword {
	<#
		.SYNOPSIS
			有効なキーワードのうち、最後に検索したときに番組が見つからなかったものを返します。

		.PARAMETER Entry
			キーワードファイルの内容(キーワードごとに、ConvertFrom-WebKeywordLineの結果)。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary[]] keyword、name、since(yyyy-MM-dd)。見つからない期間の長い順。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary[]])]
	Param ([Parameter(Mandatory = $true)][System.Collections.IDictionary]$Entry)
	$filePath = [String](Get-Variable -Name keywordMissingFilePath -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
	if (!$filePath -or !(Test-Path -LiteralPath $filePath -PathType Leaf)) { return @() }
	try { $rows = @(Import-Csv -LiteralPath $filePath -Encoding UTF8 -ErrorAction Stop) }
	catch { Write-Debug $_.Exception.Message ; return @() }
	$items = foreach ($row in $rows) {
		# 書き方(URLか「種類/ID」か)が違っても同じキーワードだと分かるように、形をそろえて比べる
		$parsed = ConvertFrom-WebKeywordLine -Line ([String]$row.keyword)
		if (($null -eq $parsed) -or !$Entry.Contains($parsed.Keyword) -or !$Entry[$parsed.Keyword].Enabled -or ($row.since -notmatch '^\d{4}-\d\d-\d\d$')) { continue }
		[Ordered]@{ keyword = $parsed.Keyword ; name = $Entry[$parsed.Keyword].Name ; since = [String]$row.since }
	}
	return @($items | Sort-Object -Property { $_.since } -Stable)
}

#----------------------------------------------------------------------
# キーワードごとの番組の数
#----------------------------------------------------------------------
function Get-WebKeywordCount {
	<#
		.SYNOPSIS
			キーワードに合う番組の数のうち、分かっているものを返します。残りは、裏で1つずつ調べます。

		.DESCRIPTION
			画面は、すべての数が分かるまで、残りのキーワードを渡して、この関数をくり返し呼び出します。
			調べるのは別のスレッド(gui_count_keyword.ps1)なので、この関数はすぐに終わります。呼び出されなくなると、調べるのをやめます。
			調べた結果は30分間使い回します。

		.PARAMETER Keyword
			数を知りたいキーワード。先のものから順に調べます。

		.PARAMETER Start
			画面を開いて最初の呼び出しかどうか。前に失敗したキーワードを、もう一度調べます。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			counts(キーワードごとの番組の数。調べられなかったものは-1。まだのものは含まない)、stopped(調べられないので、やめたか)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][String[]]$Keyword,
		[Switch]$Start
	)
	$state = $script:webKeywordCount
	$shared = $state.Shared
	$isEnded = ($null -ne $state.Job) -and ([String]$state.Job.State -in 'Completed', 'Failed', 'Stopped')
	# 初期化などの例外で終わったときは、画面を開き直すまで、くり返さない
	$isFailed = $isEnded -and ([String]$state.Job.State -ne 'Completed')
	if ($isEnded -and (!$isFailed -or $Start)) { Remove-Job -Job $state.Job -Force ; $state.Job = $null ; $isFailed = $false }
	if ($Start) {
		foreach ($key in @($shared.Found.Keys)) { if (($shared.Found[$key].Count -lt 0) -or (([DateTime]::UtcNow - $shared.Found[$key].At).TotalMinutes -ge 30)) { $shared.Found.Remove($key) } }
		$shared.IsBlocked = $false
		# 画面が渡すキーワードは、行の最初の語だけなので、空白の後に続く語やジャンルの条件を、ファイルの行から補う
		$state.Rule = @{}
		$file = Get-WebFileContent -Name 'btnKeywordOpen'
		if ($file.exists) {
			foreach ($line in ($file.text -split '\r\n|\r|\n')) {
				$entry = ConvertFrom-WebKeywordLine -Line $line
				if (($null -eq $entry) -or ($state.Rule.ContainsKey($entry.Keyword) -and !$entry.Enabled)) { continue }
				$rest = (($line -replace '^\s*#+\s*', '').Trim() -split '#', 2)[0] -replace '^\S+', ''
				$state.Rule[$entry.Keyword] = ('{0} {1}' -f $entry.Keyword, ($rest -replace '\s+', ' ').Trim()).Trim()
			}
		}
	}
	$counts = [System.Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
	$queue = [System.Collections.Generic.List[String]]::new()
	foreach ($item in $Keyword) {
		$query = if ($state.Rule.ContainsKey($item)) { $state.Rule[$item] } else { $item }
		$found = $shared.Found[$query]
		if ($null -ne $found) { $counts[$item] = $found.Count } else { $queue.Add($query) }
	}
	$shared.Queue = $queue.ToArray()
	$shared.AskedAt = [DateTime]::UtcNow
	$isStopped = $isFailed -or $shared.IsBlocked -or (Test-WebSettingRequired)
	if (($queue.Count -gt 0) -and !$isStopped -and ($null -eq $state.Job)) {
		$state.Job = Start-ThreadJob -Name 'keywordcount' -ArgumentList (Join-Path $script:scriptRoot 'gui/gui_count_keyword.ps1'), $shared -ScriptBlock { & $args[0] -Shared $args[1] *>$null }
	}
	return [Ordered]@{ counts = $counts ; stopped = $isStopped }
}

#----------------------------------------------------------------------
# マイページを読むための認証情報があるか
#----------------------------------------------------------------------
function Test-WebMyPageSetting {
	<#
		.SYNOPSIS
			TVerのマイページ(お気に入りなど)を読むための認証情報が、設定されているかを返します。値が有効かどうかは確かめません。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ()
	$values = @{}
	foreach ($name in 'myMemberSID', 'myPlatformUID', 'myPlatformToken') { $values[$name] = [String](Get-Variable -Name $name -Scope Script -ValueOnly -ErrorAction SilentlyContinue) }
	return [Boolean]($values.myMemberSID -or ($values.myPlatformUID -and $values.myPlatformToken))
}

#----------------------------------------------------------------------
# キーワードの変更
#----------------------------------------------------------------------
function Set-WebKeyword {
	<#
		.SYNOPSIS
			画面で変えたキーワードだけを、キーワードファイルに反映します。

		.DESCRIPTION
			有効にするときは、無効になっている行があればその行の先頭の「#」を消し、なければ最後に行を足します。
			無効にするときは、行を消さずに、先頭に「#」を付けます。ほかの行は変えません。
			ファイルがまだ無いときは、見本の内容をもとに作ります。

		.PARAMETER Changes
			変えたキーワードの一覧。keyword、on(有効にするか)、name(新しく足す行のコメント。省略可)。

		.PARAMETER Stamp
			画面で開いたときに受け取った目印。

		.OUTPUTS
			[String]
			保存したら'saved'、キーワードの形が正しくなければ'invalid'、開いたあとに書き換えられていたら'changed'。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面のボタンからのみ呼び出す')]
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][Object[]]$Changes,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Stamp = ''
	)
	$file = Get-WebFileContent -Name 'btnKeywordOpen'
	$lines = [System.Collections.Generic.List[String]]::new([String[]]($file.text -split '\r\n|\r|\n'))
	foreach ($change in $Changes) {
		if ($change -isnot [System.Collections.IDictionary]) { return 'invalid' }
		$keyword = [String]$change['keyword']
		$enable = $change['on'] -eq $true
		# 1行に収まり、読み直しても同じキーワードになるものだけを受け付ける(フリーワードは、いまある行の切り替えだけ)
		$parsed = ConvertFrom-WebKeywordLine -Line $keyword
		if (($null -eq $parsed) -or !$parsed.Enabled -or ($parsed.Keyword -cne $keyword)) { return 'invalid' }
		$active = [System.Collections.Generic.List[Int]]::new()
		$inactive = [System.Collections.Generic.List[Int]]::new()
		for ($i = 0 ; $i -lt $lines.Count ; $i++) {
			$entry = ConvertFrom-WebKeywordLine -Line $lines[$i]
			if (($null -eq $entry) -or ($entry.Keyword -cne $keyword)) { continue }
			if ($entry.Enabled) { $active.Add($i) } else { $inactive.Add($i) }
		}
		if (!$enable) { foreach ($i in $active) { $lines[$i] = '#{0}' -f $lines[$i].TrimStart() } ; continue }
		if ($active.Count -gt 0) { continue }
		if ($inactive.Count -gt 0) { $lines[$inactive[0]] = $lines[$inactive[0]] -replace '^\s*#+\s*', '' ; continue }
		$name = (([String]$change['name']) -replace '\s+', ' ').Trim()
		$newLine = if ($name) { "{0}`t#{1}" -f $keyword, $name } else { $keyword }
		# 最後の改行の手前に足す
		if ($lines[$lines.Count - 1] -eq '') { $lines.Insert($lines.Count - 1, $newLine) } else { $lines.Add($newLine) }
	}
	return (Save-WebFileContent -Name 'btnKeywordOpen' -Text ($lines -join "`n") -Stamp $Stamp)
}

#----------------------------------------------------------------------
# TVerのURLからキーワードへの変換
#----------------------------------------------------------------------
function Find-WebKeyword {
	<#
		.SYNOPSIS
			TVerのページのURLを、キーワードと名前に変換します。

		.DESCRIPTION
			番組(series)とタレント(talents)のURLは、そのままキーワードにし、名前だけをTVerに問い合わせます(取得できなければ空文字)。
			エピソード(episodes)のURLは、次回以降の放送も対象になるように、TVerに問い合わせて、その番組(series)に変えます。

		.PARAMETER Url
			TVerのページのURL。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			error(空文字、'invalid'(対応していないURL)、'failed'(問い合わせに失敗))、keyword、name。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Url)
	$result = [Ordered]@{ error = 'invalid' ; keyword = '' ; name = '' }
	if ($Url.Trim() -cnotmatch '^https?://(?:www\.)?tver\.jp/(?:lp/)?(series|talents|episodes)/(\w+)(?:[/?#]\S*)?$') { return $result }
	$type = $Matches[1]
	$id = $Matches[2]
	if ($type -ne 'episodes') {
		$result.error = ''
		$result.keyword = '{0}/{1}' -f $type, $id
		# 名前は一覧で見分けるためのものなので、取得できなくても登録はできるようにする
		$source = if ($type -eq 'series') { @{ Path = 'series' ; Name = 'title' } } else { @{ Path = 'talent' ; Name = 'name' } }
		try {
			$response = Invoke-RestMethod -Uri ('https://statics.tver.jp/content/{0}/{1}.json' -f $source.Path, $id) -Method 'GET' -Headers $script:commonHttpHeader -TimeoutSec 10
			$result.name = ([String](Get-JsonProperty $response @($source.Name)) -replace '\s+', ' ').Trim()
		} catch { Write-Debug ('Name lookup failed: {0}' -f $_.Exception.Message) }
		return $result
	}
	try {
		$response = Invoke-RestMethod -Uri ('https://contents-api.tver.jp/contents/api/v2/episodes/{0}' -f $id) -Method 'GET' -Headers $script:commonHttpHeader -TimeoutSec 10
		$seriesID = [String](Get-JsonProperty $response @('series', 'id'))
		if ($seriesID -notmatch '^\w+$') { throw 'series id is missing' }
		$result.keyword = 'series/{0}' -f $seriesID
		$result.name = ([String](Get-JsonProperty $response @('series', 'title')) -replace '\s+', ' ').Trim()
		$result.error = ''
	} catch { $result.error = 'failed' }
	return $result
}

#----------------------------------------------------------------------
# 番組名での検索
#----------------------------------------------------------------------
function Search-WebKeyword {
	<#
		.SYNOPSIS
			番組名などの語でTVerを検索し、見つかった番組を、キーワードと名前の一覧で返します。

		.DESCRIPTION
			TVerの検索はエピソードだけを返すので、番組(series)ごとにまとめます。配信中の回がない番組は見つかりません。
			出演者名などにも一致するので、番組名に語を含むものを先に並べます。
			利用者の認証情報は使わず、匿名のトークンで検索します。

		.PARAMETER Text
			検索する語。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			error(空文字、'failed'(問い合わせに失敗))、items(keyword、name、note(放送局))、more(上限を超えたので、一部だけを返したか)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ([Parameter(Mandatory = $true)][String]$Text)
	$result = [Ordered]@{ error = '' ; items = @() ; more = $false }
	$response = $null
	foreach ($attempt in 1, 2) {
		try {
			# トークンは使い回し、失敗したとき(期限切れなど)に1回だけ取り直す
			if (($attempt -eq 2) -or !(Get-Variable -Name 'platformToken' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)) { Get-Token }
			$uri = 'https://platform-api.tver.jp/service/api/v2/callKeywordSearch?platform_uid={0}&platform_token={1}&keyword={2}' -f $script:platformUID, $script:platformToken, [Uri]::EscapeDataString($Text.Trim())
			$response = Invoke-RestMethod -Uri $uri -Method 'GET' -Headers $script:commonHttpHeader -TimeoutSec 10
			break
		} catch { Write-Debug ('Keyword search failed: {0}' -f $_.Exception.GetType().Name) }
	}
	if ($null -eq $response) { $result.error = 'failed' ; return $result }

	# 全角と半角、大文字と小文字、空白の有無が違っても、番組名に含まれるとみなす
	$simplify = { Param ($Value) ($Value.Normalize([Text.NormalizationForm]::FormKC) -replace '\s+', '').ToLowerInvariant() }
	$word = & $simplify $Text
	$seen = [System.Collections.Generic.HashSet[String]]::new([StringComparer]::Ordinal)
	$matched = [System.Collections.Generic.List[Object]]::new()
	$rest = [System.Collections.Generic.List[Object]]::new()
	foreach ($entry in @(Get-JsonProperty $response @('result', 'contents'))) {
		if ($null -eq $entry) { continue }
		$id = [String](Get-JsonProperty $entry @('content', 'seriesID'))
		$name = ([String](Get-JsonProperty $entry @('content', 'seriesTitle')) -replace '\s+', ' ').Trim()
		# 名前のない番組は、番組に分けられていない回をまとめた、放送局ごとの入れ物なので、候補にしない
		if (($id -notmatch '^\w+$') -or !$name -or ((Get-JsonProperty $entry @('content', 'isChannelDefaultSeries')) -eq $true) -or !$seen.Add($id)) { continue }
		$item = [Ordered]@{ keyword = 'series/{0}' -f $id ; name = $name ; note = ([String](Get-JsonProperty $entry @('content', 'broadcasterName'))).Trim() }
		if ((& $simplify $name).Contains($word)) { $matched.Add($item) } else { $rest.Add($item) }
	}
	$found = @($matched) + @($rest)
	$result.more = $found.Count -gt $script:webKeywordSearchMax
	$result.items = @($found | Select-Object -First $script:webKeywordSearchMax)
	return $result
}
