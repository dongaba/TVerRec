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
			キーワードファイルの1行から、キーワード、名前(行末のコメント)、保存先の名前、有効かどうかを取り出します。

		.DESCRIPTION
			TVerのURLで書かれた行は「series/xxxx」の形にそろえるので、書き方が違っても同じ番組だと分かります。
			「#」で始まる行は、「種類/ID」かTVerのURLが書かれているときだけ、無効にしたキーワードとして扱います(説明文と区別するため)。

		.OUTPUTS
			[Hashtable] Keyword、Name、Destination(「to:」で選んだ保存先の名前。なければ空文字)、Enabled。キーワードの行でなければ$null。
	#>
	[OutputType([Hashtable])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Line)
	# 有効かどうかの判定は、Read-KeywordListと同じ(先頭が「#」の行と空行は無効)
	$enabled = $Line -notmatch '^\s*(#.*)?$'
	$text = if ($enabled) { $Line.Trim() } else { ($Line -replace '^\s*#+\s*', '').Trim() }
	# 保存先(Split-KeywordGenreを参照)は、名前とは別に返す
	$destinationPattern = '(?<=\S)\s+to[:：]([^\s#]*)'
	$body, $comment = $text -split '(?=#)', 2
	$destination = [Regex]::Match($body, $destinationPattern, 'IgnoreCase').Groups[1].Value.Normalize([Text.NormalizationForm]::FormC)
	$text = [Regex]::Replace($body, $destinationPattern, '', 'IgnoreCase') + $comment
	if ($text -notmatch '^([^\s#]+)((?:\s+[-－]?genre[:：][^\s#]*)*)\s*(?:#+\s*(.*))?') { return $null }
	$keyword = $Matches[1]
	# ジャンルの条件(Split-KeywordGenreを参照)は、キーワードが同じ番組を区別しないように、名前の前に付けて画面に出す
	$name = (@($Matches[2], $Matches[3]).ForEach({ ([String]$_).Trim() -replace '\s+', ' ' }).Where({ $_ })) -join ' '
	$keyword = $keyword -replace '^https?://(?:www\.)?tver\.jp/', '' -replace '^lp/(?=(?:episodes|series)/)', ''
	$isId = $keyword -match '^([a-z]+)/(\w+)(?:[/?].*)?$'
	if ($isId) { $keyword = '{0}/{1}' -f $Matches[1], $Matches[2] }
	if (!$enabled -and (!$isId -or ($keyword.Split('/')[0] -cnotin $script:webKeywordIdTypes))) { return $null }
	return @{ Keyword = $keyword ; Name = $name ; Destination = $destination ; Enabled = $enabled }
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
			groups(選択肢。on は有効かどうか、to は保存先の名前)、
			others(選択肢にない、番組やフリーワードなど。無効にした番組も含む)、
			saveDirs(キーワードごとに選べる保存先。name、path)、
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
			elseif ($entry.Enabled -and !$entries[$entry.Keyword].Enabled) { $entries[$entry.Keyword].Enabled = $true ; $entries[$entry.Keyword].Destination = $entry.Destination }
		}
	}
	$known = [System.Collections.Generic.HashSet[String]]::new([StringComparer]::Ordinal)
	$known.Add($script:webKeywordFavorite) | Out-Null
	$groups = @(Get-WebKeywordChoice)
	foreach ($group in $groups) {
		foreach ($item in $group.items) {
			$known.Add($item.keyword) | Out-Null
			$item.on = $entries.Contains($item.keyword) -and $entries[$item.keyword].Enabled
			$item.to = if ($entries.Contains($item.keyword)) { $entries[$item.keyword].Destination } else { '' }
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
				[Ordered]@{ keyword = $_.Keyword ; name = $_.Name ; on = $_.Enabled ; to = $_.Destination }
			}))
	$favorite = [Ordered]@{
		keyword = $script:webKeywordFavorite
		name    = [String]$script:msg.WebKeywordFavorite
		on      = $entries.Contains($script:webKeywordFavorite) -and $entries[$script:webKeywordFavorite].Enabled
		to      = if ($entries.Contains($script:webKeywordFavorite)) { $entries[$script:webKeywordFavorite].Destination } else { '' }
	}
	return [Ordered]@{
		stamp     = $file.stamp
		favorite  = $favorite
		connected = (Test-WebMyPageSetting)
		groups    = $groups
		others    = $others
		missing   = @(Get-WebMissingKeyword -Entry $entries)
		saveDirs  = @(@(Get-NamedSaveDir).ForEach({ [Ordered]@{ name = $_.Name ; path = $_.Path } }))
	}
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
# キーワードの行の保存先の書き換え
#----------------------------------------------------------------------
function Set-KeywordLineDestination {
	<#
		.SYNOPSIS
			キーワードの行の、保存先(to:名前)を書き換えた行を返します。ジャンルの条件とコメントは、そのまま残します。

		.PARAMETER Line
			キーワードの行。

		.PARAMETER Destination
			保存先の名前。空文字なら、保存先を消します。

		.OUTPUTS
			[String]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '書き換えた文字列を返すだけのため')]
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][String]$Line,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Destination
	)
	# 無効にした行の先頭の「#」は、コメントの始まりとみなさない
	if ($Line -notmatch '^(\s*#*\s*)([^#]*?)(\s*)((?:#.*)?)$') { return $Line }
	$mark, $body, $space, $comment = $Matches[1], $Matches[2], $Matches[3], $Matches[4]
	$body = [Regex]::Replace($body, '(?<=\S)\s+to[:：][^\s#]*', '', 'IgnoreCase')
	if ($Destination) { $body = '{0} to:{1}' -f $body, $Destination }
	return ($mark + $body + $space + $comment)
}

#----------------------------------------------------------------------
# 保存先の登録
#----------------------------------------------------------------------
function Test-WebNamedSaveDirEditable {
	<#
		.SYNOPSIS
			キーワードごとの保存先($script:namedSaveDir)を、画面から変えられるかどうかを返します。

		.DESCRIPTION
			設定ファイルに式で書かれているとき(OSごとに分けているときなど)と、後ろの行にも書かれているときは、画面からは変えません。

		.PARAMETER Schema
			Get-WebSettingSchemaの値。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $false)][AllowNull()][System.Collections.IDictionary]$Schema = (Get-WebSettingSchema))
	if ($Schema.overrides.Where({ $_.name -eq 'namedSaveDir' })) { return $false }
	$text = [String]$Schema.items.Where({ $_.name -eq 'namedSaveDir' }, 'First')[0].value
	$current = [String](Get-Variable -Name namedSaveDir -Scope Script -ValueOnly -ErrorAction Ignore)
	return (($text -ceq $current) -or ($text -ceq (ConvertTo-WebNamedSaveDirText -Setting $current)))
}

function ConvertTo-WebNamedSaveDirText {
	<#
		.SYNOPSIS
			保存先の設定の値を、設定画面の項目に入れる文字列にします。

		.DESCRIPTION
			「$」などを含むパスは、そのまま渡すと式として保存されるため、引用符で囲みます。

		.PARAMETER Setting
			保存先の設定の値。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Setting)
	if (!$Setting -or !(Test-UserSettingExpression -Attribute '$script:namedSaveDir' -Text $Setting)) { return $Setting }
	return "'{0}'" -f [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($Setting)
}

function ConvertTo-WebNamedSaveDirSetting {
	<#
		.SYNOPSIS
			画面で入力した保存先の一覧を確かめて、設定の値にします。

		.DESCRIPTION
			登録済みのフォルダは、外付けディスクなどを接続していないだけのこともあるので、見つからなくても受け付けます。

		.PARAMETER SaveDir
			保存先の一覧。name(名前)と path(フォルダ)。

		.OUTPUTS
			[Hashtable] error(保存できない理由。なければ空文字)、setting(設定の値)。
	#>
	[OutputType([Hashtable])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][Object[]]$SaveDir)
	$knownPaths = @(@(Get-NamedSaveDir).ForEach({ $_.Path }))
	$names = [System.Collections.Generic.HashSet[String]]::new([StringComparer]::OrdinalIgnoreCase)
	# * foreachの結果を変数に受けると、途中のreturnの値が捨てられるため、リストに足していく
	$entries = [System.Collections.Generic.List[String]]::new()
	foreach ($item in $SaveDir) {
		if ($item -isnot [System.Collections.IDictionary]) { return @{ error = [String]$script:msg.WebKeywordInvalid ; setting = '' } }
		$name = ([String]$item['name']).Trim().Normalize([Text.NormalizationForm]::FormC)
		$path = ([String]$item['path']).Trim()
		if (!$name -or ($name -match '[\s#;=＝]')) { return @{ error = $script:msg.WebSaveDirNameInvalid -f $name ; setting = '' } }
		if (!$names.Add($name)) { return @{ error = $script:msg.WebSaveDirNameDuplicated -f $name ; setting = '' } }
		if (($path -match '[;\r\n]') -or ![IO.Path]::IsPathFullyQualified($path)) { return @{ error = $script:msg.WebSaveDirPathInvalid -f $name ; setting = '' } }
		$path = [IO.Path]::TrimEndingDirectorySeparator($path)
		if (!(Test-NamedSaveDirUsable -Path $path)) { return @{ error = $script:msg.WebSaveDirOverlap -f $name ; setting = '' } }
		if (($path -cnotin $knownPaths) -and !(Test-Path -LiteralPath $path -PathType Container)) { return @{ error = $script:msg.WebSaveDirNotFound -f $name, $path ; setting = '' } }
		$entries.Add(('{0}={1}' -f $name, $path))
	}
	return @{ error = '' ; setting = ($entries -join ';') }
}

function Save-WebKeyword {
	<#
		.SYNOPSIS
			画面で変えたキーワードと、キーワードごとの保存先を保存します。

		.DESCRIPTION
			保存先の内容を先に確かめ、正しくなければ、どちらも保存しません。

		.PARAMETER Body
			画面から受け取った内容。changes と stamp(Set-WebKeywordを参照)、saveDirs(保存先の一覧。変えていなければ省略)。

		.OUTPUTS
			[Hashtable] status(HTTPの状態の番号)、error(保存できなかった理由。保存したら空文字)。
	#>
	[OutputType([Hashtable])]
	Param ([Parameter(Mandatory = $true)][System.Collections.IDictionary]$Body)
	$values = $null
	if ($Body.Contains('saveDirs')) {
		$schema = Get-WebSettingSchema
		if (!(Test-WebNamedSaveDirEditable -Schema $schema)) { return @{ status = 409 ; error = [String]$script:msg.WebSaveDirLocked } }
		$result = ConvertTo-WebNamedSaveDirSetting -SaveDir @($Body['saveDirs'])
		if ($result.error) { return @{ status = 400 ; error = [String]$result.error } }
		$values = @{}
		foreach ($item in $schema.items) { $values[$item.name] = $item.value }
		$values['namedSaveDir'] = ConvertTo-WebNamedSaveDirText -Setting $result.setting
	}
	$changes = @($Body['changes'])
	if (!$values -or ($changes.Count -gt 0)) {
		switch (Set-WebKeyword -Changes $changes -Stamp ([String]$Body['stamp'])) {
			'invalid' { return @{ status = 400 ; error = [String]$script:msg.WebKeywordInvalid } }
			'changed' { return @{ status = 409 ; error = [String]$script:msg.WebFileChanged } }
		}
	}
	if ($values) {
		$reason = Save-WebUserSetting -Values $values -Schedule $schema.schedule
		if ($reason) { return @{ status = 400 ; error = $script:msg.WebSettingNotSaved -f $reason } }
		try { Update-WebSetting }
		catch { return @{ status = 500 ; error = $script:msg.WebSettingLoadFailed -f $_.Exception.Message } }
	}
	return @{ status = 200 ; error = '' }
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
			保存先を変えたときは、行の「to:名前」だけを書き換えます。

		.PARAMETER Changes
			変えたキーワードの一覧。keyword、on(有効にするか)、name(新しく足す行のコメント。省略可)、to(保存先の名前。空文字なら、いつもの場所。省略すると変えない)。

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
		# 選んでいないキーワードの行も、次に選んだときに、消した名前や前の名前が残らないように書き換える
		$setDestination = $change.Contains('to')
		$destination = ([String]$change['to']).Normalize([Text.NormalizationForm]::FormC)
		if ($destination -match '[\s#;=＝]') { return 'invalid' }
		if ($setDestination) { foreach ($i in @($active) + @($inactive)) { $lines[$i] = Set-KeywordLineDestination -Line $lines[$i] -Destination $destination } }
		if (!$enable) { foreach ($i in $active) { $lines[$i] = '#{0}' -f $lines[$i].TrimStart() } ; continue }
		if ($active.Count -gt 0) { continue }
		if ($inactive.Count -gt 0) { $lines[$inactive[0]] = $lines[$inactive[0]] -replace '^\s*#+\s*', '' ; continue }
		$name = (([String]$change['name']) -replace '\s+', ' ').Trim()
		$newLine = if ($name) { "{0}`t#{1}" -f $keyword, $name } else { $keyword }
		$newLine = Set-KeywordLineDestination -Line $newLine -Destination $destination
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
