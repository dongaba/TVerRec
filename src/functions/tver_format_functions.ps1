################################################################################
#
#		TVer固有関数スクリプト(番組情報の整形)
#
################################################################################
<#
	.SYNOPSIS
		番組情報の整形(放送局名、タイトル、放送日、説明文など)と、番組情報オブジェクトの生成の関数を定義します。

	.NOTES
		このファイルはtver_functions.ps1から読み込まれます。
		単体で読み込まず、tver_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

# 放送局IDと放送局名の対応表(Get-BroadcasterNameが初回呼び出し時に読み込む)と、対応表にない放送局IDの警告済み管理
$script:broadcasterMap = $null
$script:unknownBroadcasterID = @{}

#----------------------------------------------------------------------
# JSONの入れ子のプロパティを安全に取得
#----------------------------------------------------------------------
function Get-JsonProperty {
	<#
		.SYNOPSIS
			JSONから変換したオブジェクトの入れ子のプロパティを安全に取得します。

		.DESCRIPTION
			Set-StrictModeが有効でも、途中のプロパティが存在しない場合に例外とならず$nullを返します。

		.PARAMETER Object
			取得元のオブジェクト。

		.PARAMETER Path
			たどるプロパティ名の配列。

		.EXAMPLE
			Get-JsonProperty $response @('episode', 'title')
	#>
	[CmdletBinding()]
	[OutputType([Object])]
	Param (
		[Parameter(Mandatory = $false)][AllowNull()][Object]$Object,
		[Parameter(Mandatory = $true)][String[]]$Path
	)
	$current = $Object
	foreach ($name in $Path) {
		if ($null -eq $current) { return $null }
		if ($current.PSObject.Properties.Name -contains $name) { $current = $current.$name }
		else { return $null }
	}
	return $current
}

#----------------------------------------------------------------------
# JSONの入れ子の一覧を安全に取得
#----------------------------------------------------------------------
function Select-JsonItem {
	<#
		.SYNOPSIS
			JSONオブジェクトの入れ子の一覧をたどり、最後の一覧の中身を返します。

		.DESCRIPTION
			途中の一覧が空のときや、プロパティがないときは、何も返しません。
			StrictModeでは「$result.Contents.Contents」のような書き方は、一覧が空だとエラーになります。
			キーワードの番組がたまたま0件だっただけで処理全体が止まらないように、この関数を使います。

		.PARAMETER Object
			取得元のオブジェクト。$nullを指定した場合は何も返しません。

		.PARAMETER Path
			プロパティ名の配列(階層順)。途中に一覧があれば、その全件をたどります。

		.OUTPUTS
			[Object]
			見つかった項目(0件以上)。

		.EXAMPLE
			Select-JsonItem $response @('Result', 'Contents', 'Contents')

			response.Result.Contents の各項目の Contents を、まとめて返します。
	#>
	[OutputType([Object])]
	Param (
		[Parameter(Mandatory = $false)][AllowNull()][Object]$Object,
		[Parameter(Mandatory = $true)][String[]]$Path
	)
	$items = @($Object)
	foreach ($name in $Path) {
		$items = @(foreach ($item in $items) {
				if (($null -ne $item) -and $item.PSObject.Properties[$name]) { $item.$name }
			})
	}
	return $items
}

#----------------------------------------------------------------------
# 放送局IDから放送局名を取得
#----------------------------------------------------------------------
function Get-BroadcasterName {
	<#
		.SYNOPSIS
			放送局IDから放送局名を取得します。

		.DESCRIPTION
			新世代API(contents-api)は放送局名ではなく放送局ID(broadcast_provider_id)を返すため、
			resources/broadcaster/broadcaster.confの対応表から、旧APIのBroadcasterNameと同じ放送局名を取得します。
			対応表は初回の呼び出し時に読み込み、以降は読み込み済みの内容を使用します。
			対応表にない放送局IDの場合は$nullを返します。

		.PARAMETER BroadcasterID
			放送局ID(例: tx)。

		.EXAMPLE
			Get-BroadcasterName -BroadcasterID 'tx'
	#>
	[CmdletBinding()]
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$BroadcasterID)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if ($null -eq $script:broadcasterMap) {
		$map = @{}
		try {
			foreach ($line in (Get-Content -Path (Join-Path $script:broadcasterDir 'broadcaster.conf') -Encoding UTF8 -ErrorAction Stop)) {
				if (($line.Trim() -eq '') -or $line.TrimStart().StartsWith('#')) { continue }
				$columns = $line.Split("`t")
				if ($columns.Count -ge 2) { $map[$columns[0].Trim()] = $columns[1].Trim() }
			}
		} catch { Write-Warning ($script:msg.BroadcasterListLoadFailed -f $_.Exception.Message) }
		$script:broadcasterMap = $map
	}
	if ($script:broadcasterMap.ContainsKey($BroadcasterID)) { return $script:broadcasterMap[$BroadcasterID] }
	return $null
}

#----------------------------------------------------------------------
# 放送局IDと放送局名の対応をbroadcaster.confに追記
#----------------------------------------------------------------------
function Add-BroadcasterMapping {
	<#
		.SYNOPSIS
			対応表(broadcaster.conf)にない放送局IDと放送局名の組を、対応表に追記します。

		.DESCRIPTION
			旧APIで放送局名が取得できた場合に、次回以降は旧APIを使わず済むよう、対応表へ自動で追記します。
			放送局IDの昇順になる位置に挿入し、読み込み済みの対応表($script:broadcasterMap)にも反映します。
			次の場合は何もせず$falseを返します(例外は発生させません)。
			- 放送局IDが英数字・ハイフン・アンダースコア以外を含む、または空の場合
			- 放送局名が空、または放送局IDと同じ場合(取得できていないとみなす)
			- すでに対応表に登録されている場合
			- 対応表を書き込めない場合

		.PARAMETER BroadcasterID
			放送局ID(例: ftb)。

		.PARAMETER BroadcasterName
			放送局名(旧APIのBroadcasterNameと同じ値)。

		.OUTPUTS
			[Boolean] 追記した場合は$true
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '対応表ファイルへ追記する内部関数のため')]
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$BroadcasterID,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$BroadcasterName
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$id = $BroadcasterID.Trim()
	$name = ($BroadcasterName -replace '[\t\r\n]+', ' ').Trim()
	if (($id -cnotmatch '^[A-Za-z0-9_-]+$') -or ($name -eq '') -or ($name -ceq $id)) { return $false }
	try {
		$confPath = Join-Path $script:broadcasterDir 'broadcaster.conf'
		$lines = [System.Collections.Generic.List[String]]::new()
		foreach ($line in (Get-Content -LiteralPath $confPath -Encoding UTF8 -ErrorAction Stop)) { $lines.Add($line) }
		# 他のプロセスがすでに追記していないか、書き込み直前の内容で確認
		$insertIndex = $lines.Count
		for ($i = 0 ; $i -lt $lines.Count ; $i++) {
			if (($lines[$i].Trim() -eq '') -or $lines[$i].TrimStart().StartsWith('#')) { continue }
			$lineID = $lines[$i].Split("`t")[0].Trim()
			if ($lineID -ceq $id) { return $false }
			if (($insertIndex -eq $lines.Count) -and ([String]::CompareOrdinal($lineID, $id) -gt 0)) { $insertIndex = $i }
		}
		$lines.Insert($insertIndex, ('{0}{1}{2}' -f $id, "`t", $name))
		[System.IO.File]::WriteAllText($confPath, (($lines -join "`n") + "`n"), [System.Text.UTF8Encoding]::new($false))
		if ($null -ne $script:broadcasterMap) { $script:broadcasterMap[$id] = $name }
		Write-Information ($script:msg.BroadcasterMappingAdded -f $id, $name) -InformationAction Continue
		return $true
	} catch {
		Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
		return $false
	}
}

#----------------------------------------------------------------------
# 「《」と「》」、「【」と「】」で挟まれた文字を除去
#----------------------------------------------------------------------
function Remove-SpecialNote {
	<#
		.SYNOPSIS
			特定の特殊文字で囲まれた文字列を削除します。

		.DESCRIPTION
			入力テキストから特定の特殊文字（《》、【】）で囲まれた文字列を削除します。
			ただし、括弧の組ごとに判定し、括弧の間が10文字以上ある組だけを削除します（短い組は残します）。

		.PARAMETER Text
			処理対象のテキストを指定します。

		.OUTPUTS
			[String]
			特殊文字で囲まれた文字列が削除されたテキスト。

		.EXAMPLE
			$cleanedText = Remove-SpecialNote -Text "これは【テスト】です"

		.NOTES
			この関数は以下の処理を行います：
			1. 《》と【】の組を1組ずつ検出
			2. 括弧の間が10文字以上ある組だけを削除(括弧を含めた長さが11文字を超えるもの。従来の「開き括弧と閉じ括弧の位置の差が10を超える」と同じ基準)
			3. 1組でも削除した場合は、余分な空白を除去(何も削除しなければ元のテキストのまま)
			4. 処理後のテキストを返す
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	Param ([Parameter(Mandatory = $false)][String]$Text = '')
	begin {
		Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	}
	process {
		if ($PSCmdlet.ShouldProcess($Text, 'Trim characters')) {
			# 括弧の組ごとに、間が10文字以上ある組だけを削除する(長い組が1つあるだけで、【再】のような短い組まで消さないため)
			# * 括弧を含めた長さ-1が、従来の「開き括弧と閉じ括弧の位置の差」にあたる
			# * 置換のスクリプトブロックの中から削除の有無を伝えるため、ハッシュテーブルを使う
			$state = @{ Removed = $false }
			$result = [regex]::Replace($Text, '《.*?》|【.*?】', {
					Param ($M)
					if (($M.Value.Length - 1) -gt 10) { $state.Removed = $true ; return '' }
					return $M.Value
				})
			if ($state.Removed) { $Text = ($result -replace '\s+', ' ').Trim() }
		}
	}
	end {
		return $Text
	}
}

#----------------------------------------------------------------------
# 番組情報のシーズン名・エピソード番号・放送日を整形
#----------------------------------------------------------------------
function Format-VideoInfoText {
	<#
		.SYNOPSIS
			番組情報のシーズン名・エピソード名・エピソード番号・放送日を整形します。

		.DESCRIPTION
			新旧どちらのAPIで取得した番組情報にも共通する整形処理です。
			- 「《」と「》」で挟まれた文字の除去(設定が有効な場合)
			- シーズン名が「本編」の場合や、シリーズ名がシーズン名を含む場合のシーズン名のクリア
			- エピソード番号の補正と2桁への0埋め
			- 放送日への年の補完

		.PARAMETER SeriesName
			シリーズ名。

		.PARAMETER SeasonName
			シーズン名。

		.PARAMETER EpisodeName
			エピソード名。

		.PARAMETER EpisodeNum
			エピソード番号。

		.PARAMETER BroadcastDate
			放送日の表示文字列(例: 10月18日(日)放送)。

		.OUTPUTS
			PSCustomObject
			seasonName、episodeName、episodeNum、broadcastDateを持つオブジェクトを返します。
	#>
	[CmdletBinding()]
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$SeriesName,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$SeasonName,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$EpisodeName,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$EpisodeNum,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$BroadcastDate
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$videoSeries = $SeriesName
	$videoSeason = $SeasonName
	$videoEpisodeNum = $EpisodeNum
	# 「《」と「》」で挟まれた文字を除去
	if ($script:removeSpecialNote) { $videoSeason = Remove-SpecialNote $videoSeason ; $EpisodeName = Remove-SpecialNote $EpisodeName }
	# シーズン名が本編の場合はシーズン名をクリア
	if ($videoSeason -eq '本編') { $videoSeason = '' }
	# シリーズ名がシーズン名を含む場合はシーズン名をクリア
	if ($videoSeries -cmatch [RegEx]::Escape($videoSeason)) { $videoSeason = '' }
	# エピソード番号を極力修正
	if (($videoEpisodeNum -match '^\d+$') -and (([Int]$videoEpisodeNum -eq 1) -or ([Int]$videoEpisodeNum % 10 -eq 0)) -and ($EpisodeName -imatch '((?:#|第|Episode|ep|Take|Vol|Part|Chapter|Flight|Karte|Case|Stage|Mystery|Ope|Story|Sign|Trap|Letter|Act)+\.?\s?)(\d+)(.*)')) { $videoEpisodeNum = $matches[2] }
	# エピソード番号が1桁の際は頭0埋めして2桁に
	$videoEpisodeNum = $videoEpisodeNum.PadLeft(2, '0')
	# 放送日を整形
	if ($BroadcastDate -cmatch '([0-9]+)(月)([0-9]+)(日)(.+?)(放送|配信)') {	# ! きょうのわんこなど「2025/3/17週放送」のようなパターンもある
		$currentYear = (Get-Date).Year
		try {
			$parsedBroadcastDate = [DateTime]::ParseExact(('{0}{1}{2}' -f $currentYear, $matches[1].PadLeft(2, '0'), $matches[3].PadLeft(2, '0')), 'yyyyMMdd', $null)
			# * 実日付の翌日よりも放送日が未来だったら当年ではなく昨年の番組と判断する(年末の番組を年初にダウンロードするケース)
			$broadcastYear = $parsedBroadcastDate -gt (Get-Date).AddDays(+1) ? $currentYear - 1 : $currentYear
			$BroadcastDate = ('{0}年{1}{2}{3}{4}{5}' -f $broadcastYear, $matches[1].PadLeft(2, '0'), $matches[2], $matches[3].PadLeft(2, '0'), $matches[4], $matches[6])
		} catch {
			# * 上記でエラーが出た場合は年が間違っているはず。年が不明なので年無しで整形する
			$BroadcastDate = ('{0}{1}{2}{3}{4}' -f $matches[1].PadLeft(2, '0'), $matches[2], $matches[3].PadLeft(2, '0'), $matches[4], $matches[6])
		}
	}
	return [PSCustomObject]@{
		seasonName    = $videoSeason
		episodeName   = $EpisodeName
		episodeNum    = $videoEpisodeNum
		broadcastDate = $BroadcastDate
	}
}

#----------------------------------------------------------------------
# UNIX時間(秒)を日本時間(JST)の日時に変換
#----------------------------------------------------------------------
function ConvertFrom-UnixTimeToJst {
	<#
		.SYNOPSIS
			UNIX時間(秒)を日本時間(JST)の日時に変換します。

		.DESCRIPTION
			実行環境のタイムゾーンに依存せず、常に日本時間(JST)で扱います。
			ローカル時刻に変換してから+9時間すると、JST環境で9時間ずれるためです。

		.PARAMETER UnixSeconds
			UNIX時間(秒)を指定します。

		.OUTPUTS
			[DateTime]
	#>
	[OutputType([DateTime])]
	Param ([Parameter(Mandatory = $true)][Int64]$UnixSeconds)
	return [DateTimeOffset]::FromUnixTimeSeconds($UnixSeconds).ToOffset([TimeSpan]::FromHours(9)).DateTime
}

#----------------------------------------------------------------------
# シリーズ名・シーズン名・エピソード名をファイル名に使える形に整形
#----------------------------------------------------------------------
function Format-TitleText {
	<#
		.SYNOPSIS
			シリーズ名・シーズン名・エピソード名を、ファイル名に使える形に整形します。

		.DESCRIPTION
			全角英数字などの半角化、ファイル名に使えない文字の除去、前後の空白の除去を行います。

		.PARAMETER Text
			整形する文字列を指定します。$nullは空文字として扱います。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$Text)
	return (Remove-SpecialCharacter (Get-NarrowChar $Text)).Trim()
}

#----------------------------------------------------------------------
# 放送局名・制作会社名などを半角化して前後の空白を除去
#----------------------------------------------------------------------
function Format-NarrowText {
	<#
		.SYNOPSIS
			放送局名・制作会社名などを、全角英数字などを半角化して前後の空白を除去します。

		.PARAMETER Text
			整形する文字列を指定します。$nullは空文字として扱います。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$Text)
	return (Get-NarrowChar $Text).Trim()
}

#----------------------------------------------------------------------
# 放送日の表示文字列を整形(「ほか」の除去、「放送分」「配信分」の置換)
#----------------------------------------------------------------------
function Format-BroadcastDateLabel {
	<#
		.SYNOPSIS
			放送日の表示文字列から、「ほか」を除き、「放送分」「配信分」を「放送」「配信」にします。

		.PARAMETER Text
			放送日の表示文字列を指定します。$nullは空文字として扱います。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$Text)
	return $Text.Replace('ほか', '').Replace('放送分', '放送').Replace('配信分', '配信').Trim()
}

#----------------------------------------------------------------------
# 番組説明を整形(「&amp;」の置換、半角化、前後の空白の除去)
#----------------------------------------------------------------------
function Format-DescriptionText {
	<#
		.SYNOPSIS
			番組説明の「&amp;」を「&」にし、全角英数字などを半角化して前後の空白を除去します。

		.PARAMETER Text
			番組説明を指定します。$nullは空文字として扱います。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$Text)
	return (Get-NarrowChar $Text.Replace('&amp;', '&')).Trim()
}

#----------------------------------------------------------------------
# 番組情報のジャンルを、記録用の文字列に変換
#----------------------------------------------------------------------
function Format-GenreText {
	<#
		.SYNOPSIS
			番組情報のジャンルを、「anime／アニメ／ヒーロー」のように、IDと名前を「／」でつないだ文字列にします。

		.PARAMETER Genre
			番組情報(contents-api)のgenresを指定します。

		.OUTPUTS
			[String]
			IDと名前をつないだ文字列。ジャンルがなければ空文字。
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowNull()][AllowEmptyCollection()][Object[]]$Genre)
	$words = foreach ($item in $Genre) { [String](Get-JsonProperty $item @('id')) ; ([String](Get-JsonProperty $item @('name'))).Split('／') }
	return (@($words).ForEach({ ([String]$_).Trim() }).Where({ $_ }) | Select-Object -Unique) -join '／'
}

#----------------------------------------------------------------------
# 番組情報オブジェクトの作成(新旧APIで共通)
#----------------------------------------------------------------------
function Build-VideoInfoObject {
	<#
		.SYNOPSIS
			Get-VideoInfoとGet-VideoInfoLegacyが返す番組情報オブジェクトを作成します。

		.DESCRIPTION
			シーズン名・エピソード名・エピソード番号・放送日をFormat-VideoInfoTextで整形し、
			シリーズ・エピソードのページURLを組み立てて、番組情報オブジェクトを返します。
			新旧どちらのAPIで取得した場合も、同じプロパティを同じ順序で返します。

		.OUTPUTS
			[PSCustomObject]
			seriesName、seriesID、seriesPageURL、seasonName、seasonID、episodeNum、episodeID、episodePageURL、
			episodeName、mediaName、providerName、broadcastDate、endTime、versionNum、isSubtitle、
			videoInfoURL、descriptionText、genre、duration(秒。取得できなければ$null) を持つオブジェクト。
	#>
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$SeriesName,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$SeriesID,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$SeasonName,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$SeasonID,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$EpisodeNum,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$EpisodeID,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$EpisodeName,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$MediaName,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$ProviderName,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$BroadcastDate,
		[Parameter(Mandatory = $true)][DateTime]$EndTime,
		[Parameter(Mandatory = $true)][AllowNull()]$VersionNum,
		[Parameter(Mandatory = $true)][AllowNull()]$IsSubtitle,
		[Parameter(Mandatory = $true)][String]$VideoInfoURL,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$DescriptionText,
		[Parameter(Mandatory = $false)][AllowNull()][AllowEmptyString()][String]$Genre = '',
		[Parameter(Mandatory = $false)][AllowNull()]$Duration = $null
	)
	# 「《」と「》」で挟まれた文字の除去、シーズン名・エピソード番号・放送日の整形
	$formatted = Format-VideoInfoText -SeriesName $SeriesName -SeasonName $SeasonName -EpisodeName $EpisodeName -EpisodeNum $EpisodeNum -BroadcastDate $BroadcastDate
	return [PSCustomObject]@{
		seriesName      = $SeriesName
		seriesID        = $SeriesID
		seriesPageURL   = ('https://tver.jp/series/{0}' -f $SeriesID)
		seasonName      = $formatted.seasonName
		seasonID        = $SeasonID
		episodeNum      = $formatted.episodeNum
		episodeID       = $EpisodeID
		episodePageURL  = ('https://tver.jp/episodes/{0}' -f $EpisodeID)
		episodeName     = $formatted.episodeName
		mediaName       = $MediaName
		providerName    = $ProviderName
		broadcastDate   = $formatted.broadcastDate
		endTime         = $EndTime
		versionNum      = $VersionNum
		isSubtitle      = $IsSubtitle
		videoInfoURL    = $VideoInfoURL
		descriptionText = $DescriptionText
		genre           = $Genre
		duration        = $Duration
	}
}
