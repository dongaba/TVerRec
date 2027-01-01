###################################################################################
#
#		運営からのお知らせ
#
###################################################################################
# TVerの仕様の変更で急に動かなくなったときなどに、TVerRecの運営から、使っている人に緊急のお知らせを届ける。
#   - お知らせは、GitHubのリポジトリに置いた1つのファイル(resources/notice/notice.json)。サーバーは使わない
#   - 取り出すのは、文字とリンクだけ。お知らせから、処理を動かすことはできない
#   - 読めなくても、ほかの処理は止めない
#   - 取得した結果は、控え(db/notice.json)に残して3時間使い回す。画面で閉じたお知らせと、表示した時刻も、ここに残す

Set-StrictMode -Version Latest

# 重要度。左のものほど重要
$script:noticeLevels = @('critical', 'warning', 'info')
# お知らせを取得し直すまでの時間と、取得に失敗したときに、もう一度取得するまでの時間
$script:noticeCheckHours = 3
$script:noticeRetryMinutes = 30
# 一度に表示するお知らせの上限と、ファイルから読むお知らせの上限
$script:noticeShowMax = 5
$script:noticeReadMax = 20

#----------------------------------------------------------------------
# お知らせの文をきれいにする
#----------------------------------------------------------------------
function Format-TVerRecNoticeText {
	<#
		.SYNOPSIS
			お知らせの文から、画面の制御に使う文字を除き、長すぎる分を切ります。

		.PARAMETER Text
			お知らせの文。

		.PARAMETER MaxLength
			残す文字数の上限。

		.PARAMETER KeepNewLine
			改行を残します(本文用)。指定しないときは、改行を空白にします(題名用)。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][AllowNull()][Object]$Text,
		[Parameter(Mandatory = $true)][Int]$MaxLength,
		[Switch]$KeepNewLine
	)
	if ($Text -isnot [String]) { return '' }
	$value = $Text -replace '\r\n?', "`n"
	$value = if ($KeepNewLine) { $value -replace '[\x00-\x09\x0b-\x1f\x7f]', '' } else { ($value -replace '[\n\t]+', ' ') -replace '[\x00-\x1f\x7f]', '' }
	$value = $value.Trim()
	if ($value.Length -gt $MaxLength) { $value = $value.Substring(0, $MaxLength) }
	return $value
}

#----------------------------------------------------------------------
# お知らせのファイルを読み取る
#----------------------------------------------------------------------
function ConvertFrom-TVerRecNoticeJson {
	<#
		.SYNOPSIS
			お知らせのファイルの中身(JSON)から、お知らせを取り出します。

		.DESCRIPTION
			決めた項目(番号、重要度、題名、本文、リンク、期間、対象の版とOS)だけを取り出し、ほかは捨てます。
			形の違うものは除きます。壊れたファイルは、お知らせなしとして扱います(例外を出しません)。
			リンクは、httpsのものだけを残します。

		.PARAMETER Json
			お知らせのファイルの中身。

		.OUTPUTS
			[Hashtable[]]
	#>
	[OutputType([Hashtable[]])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][AllowNull()][String]$Json)
	if (!$Json) { return }
	try { $data = ConvertFrom-Json -InputObject $Json -AsHashtable -ErrorAction Stop } catch { return }
	if (($data -isnot [System.Collections.IDictionary]) -or !$data.Contains('notices')) { return }
	$getText = {
		Param ($Item, $Name)
		if ($Item.Contains($Name)) {
			$value = $Item[$Name]
			# 日付は、読み取るときに日時の型に変わることがある
			if ($value -is [DateTime]) { return $value.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) }
			if ($value -is [String]) { return $value.Trim() }
		}
		return ''
	}
	$getTexts = {
		Param ($Item, $Name, $MaxLength, $KeepNewLine)
		$source = if ($Item.Contains($Name) -and ($Item[$Name] -is [System.Collections.IDictionary])) { $Item[$Name] } else { @{} }
		$texts = @{}
		foreach ($language in 'ja', 'en') { $texts[$language] = Format-TVerRecNoticeText -Text $(if ($source.Contains($language)) { $source[$language] } else { $null }) -MaxLength $MaxLength -KeepNewLine:$KeepNewLine }
		return $texts
	}
	$count = 0
	foreach ($item in @($data['notices'])) {
		if ($count -ge $script:noticeReadMax) { break }
		if ($item -isnot [System.Collections.IDictionary]) { continue }
		$id = & $getText $item 'id'
		if ($id -cnotmatch '\A[A-Za-z0-9._-]{1,40}\z') { continue }
		$title = & $getTexts $item 'title' 120 $false
		if (!$title.ja -and !$title.en) { continue }
		$level = (& $getText $item 'level').ToLowerInvariant()
		$url = & $getText $item 'url'
		$count++
		@{
			id         = $id
			level      = if ($level -cin $script:noticeLevels) { $level } else { 'warning' }
			title      = $title
			body       = & $getTexts $item 'body' 1000 $true
			url        = if (($url.Length -le 300) -and ($url -cmatch '\Ahttps://[A-Za-z0-9.-]+(/[\x21-\x7e]*)?\z')) { $url } else { '' }
			from       = & $getText $item 'from'
			until      = & $getText $item 'until'
			minVersion = & $getText $item 'minVersion'
			maxVersion = & $getText $item 'maxVersion'
			os         = @(if ($item.Contains('os')) { @($item['os']).Where({ $_ -is [String] }).ForEach({ $_.Trim().ToLowerInvariant() }) })
		}
	}
}

#----------------------------------------------------------------------
# この環境に出すお知らせを選ぶ
#----------------------------------------------------------------------
function Select-TVerRecNotice {
	<#
		.SYNOPSIS
			お知らせのうち、この環境に、いま出すものを返します。

		.DESCRIPTION
			期間、対象の版、対象のOSが合い、画面で閉じていないものを、重要なものから順に、5件まで返します。
			条件を書いていない項目は、すべてに合うものとして扱います。読めない日付や版も、条件なしとして扱います。

		.PARAMETER Notice
			ConvertFrom-TVerRecNoticeJsonが返したお知らせ。

		.PARAMETER Version
			TVerRecの版。

		.PARAMETER Platform
			OSの名前(windows、macos、linux、docker)。dockerは、linux向けのお知らせも受け取ります。

		.PARAMETER Now
			いまの日時。

		.PARAMETER Language
			表示する言語(ja、en)。その言語の文がなければ、もう一方の言語の文を返します。

		.PARAMETER Dismissed
			画面で閉じたお知らせの番号。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary[]]
			id、level、title、body、url
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary[]])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][Object[]]$Notice,
		[Parameter(Mandatory = $true)][String]$Version,
		[Parameter(Mandatory = $true)][String]$Platform,
		[Parameter(Mandatory = $true)][DateTime]$Now,
		[Parameter(Mandatory = $true)][String]$Language,
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][String[]]$Dismissed
	)
	$today = $Now.Date
	$platforms = @(if ($Platform -ceq 'docker') { 'docker', 'linux' } else { $Platform })
	$other = if ($Language -ceq 'ja') { 'en' } else { 'ja' }
	$getDate = { Param ($Text) $date = [DateTime]::MinValue ; if ([DateTime]::TryParseExact($Text, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$date)) { $date } else { $null } }
	$isVersion = { Param ($Text) $Text -cmatch '\A\d+(\.\d+){0,3}\z' }
	$selected = foreach ($item in $Notice) {
		if ($item.id -cin $Dismissed) { continue }
		$from = & $getDate $item.from
		$until = & $getDate $item.until
		if (($null -ne $from) -and ($today -lt $from)) { continue }
		if (($null -ne $until) -and ($today -gt $until)) { continue }
		if ((& $isVersion $item.minVersion) -and ((Compare-Version $Version $item.minVersion) -lt 0)) { continue }
		if ((& $isVersion $item.maxVersion) -and ((Compare-Version $Version $item.maxVersion) -gt 0)) { continue }
		$targets = @($item.os)
		if (($targets.Count -gt 0) -and (@($targets.Where({ $_ -cin $platforms })).Count -eq 0)) { continue }
		[Ordered]@{
			id    = [String]$item.id
			level = [String]$item.level
			title = if ($item.title[$Language]) { [String]$item.title[$Language] } else { [String]$item.title[$other] }
			body  = if ($item.body[$Language]) { [String]$item.body[$Language] } else { [String]$item.body[$other] }
			url   = [String]$item.url
		}
	}
	# 重要なものから順に。同じ重要度のものは、ファイルに書いた順
	$sorted = foreach ($level in $script:noticeLevels) { @($selected).Where({ ($null -ne $_) -and ($_.level -ceq $level) }) }
	return @($sorted | Select-Object -First $script:noticeShowMax)
}

#----------------------------------------------------------------------
# お知らせの控えの読み書き
#----------------------------------------------------------------------
function Read-TVerRecNoticeCache {
	<#
		.SYNOPSIS
			お知らせの控えを読みます。なければ(壊れていれば)、空の控えを返します。

		.PARAMETER Path
			控えのファイルの場所。

		.OUTPUTS
			[Hashtable]
			nextCheckAt(次に取得する日時)、notices(お知らせ)、dismissed(閉じたお知らせの番号)、shown(番号ごとの、表示した日時)
	#>
	[OutputType([Hashtable])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	$cache = @{ nextCheckAt = [DateTime]::MinValue ; notices = @() ; dismissed = @() ; shown = @{} }
	try {
		if (![System.IO.File]::Exists($Path)) { return $cache }
		$text = [System.IO.File]::ReadAllText($Path)
		$data = ConvertFrom-Json -InputObject $text -AsHashtable -ErrorAction Stop
		if ($data -isnot [System.Collections.IDictionary]) { return $cache }
		$cache.notices = @(ConvertFrom-TVerRecNoticeJson -Json $text)
		$valid = [DateTime]::MinValue
		$style = [Globalization.DateTimeStyles]::RoundtripKind
		$parse = { Param ($Value) if ($Value -is [DateTime]) { $Value } elseif (($Value -is [String]) -and [DateTime]::TryParse($Value, [Globalization.CultureInfo]::InvariantCulture, $style, [ref]$valid)) { $valid } else { $null } }
		if ($data.Contains('nextCheckAt')) { $at = & $parse $data['nextCheckAt'] ; if ($null -ne $at) { $cache.nextCheckAt = $at } }
		if ($data.Contains('dismissed')) { $cache.dismissed = @(@($data['dismissed']).Where({ ($_ -is [String]) -and ($_ -cmatch '\A[A-Za-z0-9._-]{1,40}\z') })) }
		if ($data.Contains('shown') -and ($data['shown'] -is [System.Collections.IDictionary])) {
			foreach ($key in @($data['shown'].Keys)) { $at = & $parse $data['shown'][$key] ; if (($key -cmatch '\A[A-Za-z0-9._-]{1,40}\z') -and ($null -ne $at)) { $cache.shown[[String]$key] = $at } }
		}
	} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	return $cache
}

function Write-TVerRecNoticeCache {
	<#
		.SYNOPSIS
			お知らせの控えを書きます。書けなくても、例外を出しません。

		.DESCRIPTION
			ほかのTVerRecが読んでいる途中で中身が変わらないように、別の名前で書いてから置き換えます。

		.PARAMETER Path
			控えのファイルの場所。

		.PARAMETER Cache
			Read-TVerRecNoticeCacheが返す形の控え。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][Hashtable]$Cache
	)
	$ids = @(@($Cache.notices).ForEach({ $_.id }))
	$shown = [Ordered]@{}
	# 配信をやめたお知らせの記録は、残さない
	foreach ($key in @($Cache.shown.Keys | Sort-Object)) { if ($key -cin $ids) { $shown[$key] = ([DateTime]$Cache.shown[$key]).ToString('o', [Globalization.CultureInfo]::InvariantCulture) } }
	$data = [Ordered]@{
		nextCheckAt = ([DateTime]$Cache.nextCheckAt).ToString('o', [Globalization.CultureInfo]::InvariantCulture)
		notices     = @($Cache.notices)
		dismissed   = @(@($Cache.dismissed).Where({ $_ -cin $ids }))
		shown       = $shown
	}
	$tempPath = '{0}.{1}.tmp' -f $Path, [Guid]::NewGuid().ToString('N')
	try {
		[System.IO.File]::WriteAllText($tempPath, (ConvertTo-Json -InputObject $data -Depth 6))
		[System.IO.File]::Move($tempPath, $Path, $true)
	} catch {
		Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
		try { if ([System.IO.File]::Exists($tempPath)) { [System.IO.File]::Delete($tempPath) } } catch { Write-Debug $_.Exception.Message }
	}
}

#----------------------------------------------------------------------
# お知らせを取得して、控えを新しくする
#----------------------------------------------------------------------
function Update-TVerRecNoticeCache {
	<#
		.SYNOPSIS
			前に取得してから3時間が過ぎていれば、お知らせを取得して、控えを新しくします。

		.DESCRIPTION
			取得に失敗したときは、前のお知らせを残し、30分後にもう一度取得します。例外は出しません。

		.PARAMETER Path
			控えのファイルの場所。

		.PARAMETER Fetch
			お知らせのファイルの中身を返す処理。省略時は、GitHubから取得します。

		.PARAMETER Now
			いまの日時。

		.PARAMETER Force
			前に取得してからの時間にかかわらず、取得します。

		.OUTPUTS
			[Boolean]
			取得して、控えを新しくしたときは$true。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '内部の控えを書き換えるだけ')]
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[ScriptBlock]$Fetch = { Get-TVerRecNoticeJson },
		[DateTime]$Now = [DateTime]::Now,
		[Switch]$Force
	)
	$cache = Read-TVerRecNoticeCache -Path $Path
	# 時計を戻したときなどに、いつまでも取得しないことがないようにする
	$isWaiting = ($Now -lt $cache.nextCheckAt) -and (($cache.nextCheckAt - $Now).TotalHours -le $script:noticeCheckHours)
	if ($isWaiting -and !$Force) { return $false }
	$json = $null
	try { $json = [String](& $Fetch) } catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	$isRead = $false
	if ($json) { try { $isRead = (ConvertFrom-Json -InputObject $json -AsHashtable -ErrorAction Stop) -is [System.Collections.IDictionary] } catch { $isRead = $false } }
	# 控えは、取得している間にほかのTVerRecが書き換えていることがあるので、読み直す
	$cache = Read-TVerRecNoticeCache -Path $Path
	if ($isRead) {
		$cache.notices = @(ConvertFrom-TVerRecNoticeJson -Json $json)
		$cache.nextCheckAt = $Now.AddHours($script:noticeCheckHours)
	} else { $cache.nextCheckAt = $Now.AddMinutes($script:noticeRetryMinutes) }
	Write-TVerRecNoticeCache -Path $Path -Cache $cache
	return $isRead
}

function Get-TVerRecNoticeJson {
	<#
		.SYNOPSIS
			お知らせのファイルの中身を、GitHubから取得します。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ()
	$url = if ((Test-Path Variable:Script:noticeUrl) -and $script:noticeUrl) { [String]$script:noticeUrl } else { 'https://raw.githubusercontent.com/dongaba/TVerRec/master/resources/notice/notice.json' }
	# お知らせのために、起動を長く待たせない
	$timeout = if ((Test-Path Variable:Script:timeoutSec) -and ([Int]$script:timeoutSec -gt 0)) { [Math]::Min(10, [Int]$script:timeoutSec) } else { 10 }
	$savedPreference = $ProgressPreference
	$ProgressPreference = 'SilentlyContinue'
	try {
		$response = Invoke-WebRequest -Uri $url -Method 'GET' -TimeoutSec $timeout -UseBasicParsing
		$content = if ($response.Content -is [Byte[]]) { [System.Text.Encoding]::UTF8.GetString($response.Content) } else { [String]$response.Content }
		if ($content.Length -gt 200000) { throw 'notice file is too large' }
		return $content
	} finally { $ProgressPreference = $savedPreference }
}

#----------------------------------------------------------------------
# 閉じたお知らせ、表示したお知らせを残す
#----------------------------------------------------------------------
function Set-TVerRecNoticeDismissed {
	<#
		.SYNOPSIS
			画面で閉じたお知らせを、控えに残します。閉じたお知らせは、GUIにもCUIにも出しません。

		.PARAMETER Path
			控えのファイルの場所。

		.PARAMETER Id
			お知らせの番号。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '内部の控えを書き換えるだけ')]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Id
	)
	$cache = Read-TVerRecNoticeCache -Path $Path
	if (($Id -cnotin @($cache.notices).ForEach({ $_.id })) -or ($Id -cin $cache.dismissed)) { return }
	$cache.dismissed = @($cache.dismissed) + $Id
	Write-TVerRecNoticeCache -Path $Path -Cache $cache
}

function Set-TVerRecNoticeShown {
	<#
		.SYNOPSIS
			CUIに表示したお知らせと、その日時を、控えに残します(同じお知らせを、何度もくり返さないため)。

		.PARAMETER Path
			控えのファイルの場所。

		.PARAMETER Id
			お知らせの番号。

		.PARAMETER Now
			表示した日時。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '内部の控えを書き換えるだけ')]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][String[]]$Id,
		[DateTime]$Now = [DateTime]::Now
	)
	if ($Id.Count -eq 0) { return }
	$cache = Read-TVerRecNoticeCache -Path $Path
	foreach ($item in $Id) { $cache.shown[$item] = $Now }
	Write-TVerRecNoticeCache -Path $Path -Cache $cache
}

#----------------------------------------------------------------------
# この環境のお知らせ
#----------------------------------------------------------------------
function Test-TVerRecNoticeEnabled {
	<#
		.SYNOPSIS
			お知らせを確認するかどうか($script:disableCheckNoticeが$trueでないこと)を返します。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ()
	if (!(Test-Path Variable:Script:noticeFilePath) -or !$script:noticeFilePath) { return $false }
	return !((Test-Path Variable:Script:disableCheckNotice) -and $script:disableCheckNotice)
}

function Get-TVerRecNoticePlatform {
	<#
		.SYNOPSIS
			お知らせの対象を選ぶための、OSの名前(windows、macos、linux、docker)を返します。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ()
	if ($IsWindows) { return 'windows' }
	if ($IsMacOS) { return 'macos' }
	if ([System.IO.File]::Exists('/.dockerenv')) { return 'docker' }
	return 'linux'
}

function Get-TVerRecNotice {
	<#
		.SYNOPSIS
			控えにあるお知らせのうち、この環境に、いま出すものを返します。通信はしません。

		.PARAMETER Now
			いまの日時。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary[]]
			id、level、title、body、url
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary[]])]
	Param ([DateTime]$Now = [DateTime]::Now)
	if (!(Test-TVerRecNoticeEnabled)) { return @() }
	$cache = Read-TVerRecNoticeCache -Path $script:noticeFilePath
	if (@($cache.notices).Count -eq 0) { return @() }
	$culture = if ((Test-Path Variable:Script:preferredLanguage) -and $script:preferredLanguage) { [String]$script:preferredLanguage } else { [System.Globalization.CultureInfo]::CurrentUICulture.Name }
	$language = if ($culture -like 'ja*') { 'ja' } else { 'en' }
	return @(Select-TVerRecNotice -Notice @($cache.notices) -Version ([String]$script:appVersion) -Platform (Get-TVerRecNoticePlatform) -Now $Now -Language $language -Dismissed @($cache.dismissed))
}

#----------------------------------------------------------------------
# お知らせをCUIに表示する
#----------------------------------------------------------------------
function Show-TVerRecNotice {
	<#
		.SYNOPSIS
			運営からのお知らせを取得し、まだ表示していないものを表示します。

		.DESCRIPTION
			ループ処理では、処理のたびに呼ばれるので、同じお知らせは、3時間に1回だけ表示します。
			`$script:disableCheckNotice`が`$true`の場合は、取得も表示もしません。
			取得できなくても、処理は止めません。

		.PARAMETER Now
			いまの日時。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param ([DateTime]$Now = [DateTime]::Now)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (!(Test-TVerRecNoticeEnabled)) { return }
	try {
		Update-TVerRecNoticeCache -Path $script:noticeFilePath -Now $Now | Out-Null
		$shown = (Read-TVerRecNoticeCache -Path $script:noticeFilePath).shown
		$notices = @(@(Get-TVerRecNotice -Now $Now).Where({ !$shown.ContainsKey($_.id) -or ([Math]::Abs(($Now - $shown[$_.id]).TotalHours) -ge $script:noticeCheckHours) }))
		if ($notices.Count -eq 0) { return }
		foreach ($notice in $notices) {
			Write-Output ('')
			Write-Output ($script:msg.MediumBoldBorder)
			$levelKey = 'NoticeLevel_{0}' -f $notice.level
			Write-Warning ($script:msg.NoticeTitle -f $script:msg.$levelKey, $notice.title)
			if ($notice.body) { Write-Output ($notice.body) }
			if ($notice.url) { Write-Output ($script:msg.NoticeDetail -f $notice.url) }
			Write-Output ($script:msg.MediumBoldBorder)
		}
		Write-Output ('')
		Set-TVerRecNoticeShown -Path $script:noticeFilePath -Id @($notices.ForEach({ $_.id })) -Now $Now
	} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
}

#----------------------------------------------------------------------
# 新しい版のお知らせ(ブラウザー版GUIの画面の上に出す)
#----------------------------------------------------------------------
function Read-TVerRecUpdateCheck {
	<#
		.SYNOPSIS
			確認した最新の版の控えを読みます。なければ(壊れていれば)、空の控えを返します。

		.PARAMETER Path
			控えのファイルの場所。

		.OUTPUTS
			[Hashtable]
			tag(最新のリリースのタグ)、dismissed(画面で閉じた版のタグ)
	#>
	[OutputType([Hashtable])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	$check = @{ tag = '' ; dismissed = '' }
	try {
		if (![System.IO.File]::Exists($Path)) { return $check }
		$data = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($Path)) -AsHashtable -ErrorAction Stop
		if ($data -isnot [System.Collections.IDictionary]) { return $check }
		foreach ($name in 'tag', 'dismissed') { if ($data.Contains($name) -and ($data[$name] -is [String]) -and ($data[$name] -cmatch '\Av?\d[0-9A-Za-z._-]{0,39}\z')) { $check[$name] = $data[$name] } }
	} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	return $check
}

function Save-TVerRecUpdateCheck {
	<#
		.SYNOPSIS
			確認した最新の版か、画面で閉じた版を、控えに残します。書けなくても、例外を出しません。

		.PARAMETER Path
			控えのファイルの場所。

		.PARAMETER Tag
			最新のリリースのタグ。省略すると、前の値を残します。

		.PARAMETER Dismissed
			画面で閉じた版のタグ。省略すると、前の値を残します。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[String]$Tag,
		[String]$Dismissed
	)
	$check = Read-TVerRecUpdateCheck -Path $Path
	$data = [Ordered]@{
		tag       = if ($PSBoundParameters.ContainsKey('Tag')) { $Tag.Trim() } else { $check.tag }
		dismissed = if ($PSBoundParameters.ContainsKey('Dismissed')) { $Dismissed } else { $check.dismissed }
	}
	# ループ処理では何度も確認するので、変わらないときは書かない
	if (($data.tag -ceq $check.tag) -and ($data.dismissed -ceq $check.dismissed)) { return }
	$tempPath = '{0}.{1}.tmp' -f $Path, [Guid]::NewGuid().ToString('N')
	try {
		[System.IO.File]::WriteAllText($tempPath, (ConvertTo-Json -InputObject $data))
		[System.IO.File]::Move($tempPath, $Path, $true)
	} catch {
		Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
		try { if ([System.IO.File]::Exists($tempPath)) { [System.IO.File]::Delete($tempPath) } } catch { Write-Debug $_.Exception.Message }
	}
}

function Get-TVerRecUpdateNotice {
	<#
		.SYNOPSIS
			新しい版が公開されていれば、画面の上に出すお知らせを返します。通信はしません。

		.DESCRIPTION
			起動時と、各処理を始めたときに確認した結果(Invoke-TVerRecUpdateCheckが残した控え)を使います。
			画面で閉じた版は返しません。さらに新しい版が公開されたら、また返します。
			`$script:disableCheckTVerRecUpdate`が`$true`の場合は、何も返しません。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			id、level(update)、title、body、url。出すものがなければ、何も返しません。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	if (!(Test-Path Variable:Script:updateCheckFilePath) -or !$script:updateCheckFilePath) { return }
	if ((Test-Path Variable:Script:disableCheckTVerRecUpdate) -and $script:disableCheckTVerRecUpdate) { return }
	$check = Read-TVerRecUpdateCheck -Path $script:updateCheckFilePath
	if (!$check.tag -or ($check.tag -ceq $check.dismissed)) { return }
	if ((Compare-Version $check.tag ([String]$script:appVersion)) -le 0) { return }
	$body = switch (Get-TVerRecNoticePlatform) {
		'docker' { $script:msg.WebUpdateBodyDocker }
		'windows' { $script:msg.WebUpdateBody -f 'win/update_tverrec.cmd' }
		default { $script:msg.WebUpdateBody -f 'unix/update_tverrec.sh' }
	}
	return [Ordered]@{
		id    = 'tverrec-update-{0}' -f $check.tag
		level = 'update'
		title = $script:msg.WebUpdateTitle -f $check.tag.TrimStart('v'), $script:appVersion
		body  = $body
		url   = 'https://github.com/dongaba/TVerRec/releases/tag/{0}' -f $check.tag
	}
}

#----------------------------------------------------------------------
# ダウンロードの失敗が続いたときの案内
#   - 一括ダウンロードとリストダウンロードで、続けて失敗した本数を、控え(db/download_failure.json)に残して、次の実行に引き継ぐ
#   - 5本続いたら、TVerの変更にyt-dlpが対応していない場合の対処を、GUIでは画面の上に、CUIでは結果の後に出す
#----------------------------------------------------------------------
# 案内を出す本数
$script:downloadFailureLimit = 5

function Read-DownloadFailureCount {
	<#
		.SYNOPSIS
			続けて失敗したダウンロードの本数を、控えから読みます。

		.OUTPUTS
			[Int]
			本数。控えがなければ(壊れていれば)、0。
	#>
	[OutputType([Int])]
	Param ()
	if (!(Test-Path Variable:Script:downloadFailureFilePath) -or !$script:downloadFailureFilePath) { return 0 }
	try {
		if (![System.IO.File]::Exists($script:downloadFailureFilePath)) { return 0 }
		$data = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($script:downloadFailureFilePath)) -AsHashtable -ErrorAction Stop
		return [Math]::Max(0, [Int]$data['count'])
	} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) ; return 0 }
}

function Save-DownloadFailureCount {
	<#
		.SYNOPSIS
			続けて失敗したダウンロードの本数を、控えに残します。書けなくても、例外を出しません。

		.PARAMETER Count
			本数。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][Int]$Count)
	if (!(Test-Path Variable:Script:downloadFailureFilePath) -or !$script:downloadFailureFilePath) { return }
	if ($Count -eq (Read-DownloadFailureCount)) { return }
	try { [System.IO.File]::WriteAllText($script:downloadFailureFilePath, (ConvertTo-Json -InputObject ([Ordered]@{ count = $Count }))) }
	catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
}

function Update-DownloadFailureCount {
	<#
		.SYNOPSIS
			ダウンロードの結果から、続けて失敗した本数を数え直し、5本以上続いていれば、対処の案内を警告として表示します。

		.PARAMETER Failed
			始めた順に並べた、失敗したかどうか。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '本数の控えを書くだけで、システムの状態は変更しない')]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][Boolean[]]$Failed)
	$count = Read-DownloadFailureCount
	foreach ($isFailed in $Failed) { $count = if ($isFailed) { $count + 1 } else { 0 } }
	Save-DownloadFailureCount -Count $count
	if ($count -ge $script:downloadFailureLimit) { Write-Warning ($script:msg.DownloadFailureContinued -f $count) }
}

function Get-DownloadFailureNotice {
	<#
		.SYNOPSIS
			ダウンロードの失敗が5本以上続いていれば、画面の上に出す案内を返します。通信はしません。

		.DESCRIPTION
			yt-dlpの自動アップデートが有効なら、処理を始めるたびに更新しているので、更新のボタンは付けません。
			開発版(yt-dlp-nightly)を使っていれば、切り替えのボタンは付けません。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			id、level、title、body、url、actions(ボタンのnameとlabel)。出すものがなければ、何も返しません。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$count = Read-DownloadFailureCount
	if ($count -lt $script:downloadFailureLimit) { return }
	$isManual = (Test-Path Variable:Script:disableUpdateYoutubedl) -and $script:disableUpdateYoutubedl
	$isNightly = (Test-Path Variable:Script:preferredYoutubedl) -and ($script:preferredYoutubedl -eq 'yt-dlp-nightly')
	$body = @(
		$script:msg.WebFailureBody
		if ($isManual) { $script:msg.WebFailureBodyManual }
		if (!$isNightly) { $script:msg.WebFailureBodyStable } elseif (!$isManual) { $script:msg.WebFailureBodyNightly }
	)
	return [Ordered]@{
		id      = 'download-failure'
		level   = 'warning'
		title   = $script:msg.WebFailureTitle -f $count
		body    = $body -join "`n"
		url     = 'https://github.com/dongaba/TVerRec/discussions'
		actions = @(
			if ($isManual) { @{ name = 'update' ; label = [String]$script:msg.WebFailureUpdate } }
			if (!$isNightly) { @{ name = 'nightly' ; label = [String]$script:msg.WebFailureNightly } }
		)
	}
}
