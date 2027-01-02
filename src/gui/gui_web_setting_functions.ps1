###################################################################################
#
#		GUI(ブラウザー版)関数スクリプト(設定画面)
#
###################################################################################
<#
	.SYNOPSIS
		ブラウザーで表示するGUI(gui_web.ps1)の、設定画面と、初期設定の案内の関数を定義します。

	.DESCRIPTION
		設定画面の項目の定義、ユーザー設定ファイル(user_setting.ps1)への保存、初期設定の案内
		(フォルダの選択、診断、試しのダウンロード)を扱います。

	.NOTES
		このファイルは、gui_web_functions.ps1から読み込まれます。読み込んだだけでは、何も実行しません。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 設定画面

#----------------------------------------------------------------------
# 設定画面の項目・選択肢・入力例の定義
#----------------------------------------------------------------------
function Get-WebSettingDefinition {
	<#
		.SYNOPSIS
			設定画面で扱う項目の名前、選択肢、入力例のボタン、フォルダを選ぶ項目、曜日の一覧を返します。

		.OUTPUTS
			[Hashtable]
			Attributes(項目の名前。Get-UserSettingAttributeの値)、Layout(画面での分類(タブ)と、その中の項目の並び。
			分類の名前が空のものは、分類の上に表示する基本的な設定)、LabelKeys(見出しのメッセージのキーが「項目の名前＋Header」ではない項目)、
			TrueFalseItems(「する」「しない」から選ぶ項目)、Options(選択肢を持つ項目と、その選択肢)、CheckItems(いくつでも選べる項目と、その選択肢)、
			Presets(入力例のボタンを持つ項目と、ボタンのラベルのキー・入力する値)、WikiPages(くわしい説明があるWikiのページ)、
			ContainerNotes(コンテナで動いているときに、入力欄の下に出す説明のキー)、ContainerLocked(そのうち、コンテナでは使えないので、変えられなくする項目)、
			FolderItems(フォルダを選ぶボタンを付ける項目)、SecretItems(値を伏せて表示する項目)、Days(動作停止スケジュールの曜日)。

		.NOTES
			設定項目を増やすときは、Get-UserSettingAttribute(user_setting_functions.ps1)と、ここのLayoutに追加し、
			見出し(項目の名前＋Header)と説明(項目の名前＋Text)を、messages.jsonの両言語に追加してください。
			説明は、改行ごとに1つの段落として表示します。文の途中では改行しないでください。「・」か「- 」で始まる行は、箇条書きになります。
			「する」「しない」から選ぶ項目はTrueFalseItemsに、ほかの選択肢から選ぶ項目はOptionsにも追加してください。どちらにも無い項目は、文字の入力欄になります。
	#>
	[OutputType([Hashtable])]
	Param ()
	return @{
		Attributes     = @(Get-UserSettingAttribute)
		Layout         = [Ordered]@{
			'' = @('downloadBaseDir', 'downloadWorkDir', 'saveBaseDir')
			'tabOperation' = @(
				'enableMultithread', 'multithreadNum', 'disableToastNotification', 'guiMaxExecLogLines', 'guiMinimizeWindow', 'preventSleep', 'lowerToolPriority', 'saveExecLog',
				'execLogRetentionDays', 'histRetentionPeriod', 'guiStartLoop', 'loopIntervalMin',
				'detailedProgress', 'extractDescTextToList', 'listGenHistoryCheck', 'skipEndedEpisodeInList', 'cleanupDownloadBaseDir',
				'cleanupSaveBaseDir', 'emptyDownloadBaseDir', 'deleteUnrenamedFile', 'trashRetentionDays', 'moveConflictAction', 'moveDirByGenre', 'namedSaveDir', 'deleteSubtitleLessOnMove',
				'updateChannel'
			)
			'tabMypage' = @('myPlatformUID', 'myPlatformToken', 'myMemberSID')
			'tabDownload' = @(
				'parallelDownloadFileNum', 'parallelDownloadNumPerFile', 'rateLimit', 'ytdlTimeoutSec', 'minDownloadWorkDirCapacity',
				'minDownloadBaseDirCapacity', 'timeoutSec', 'embedSubtitle', 'saveSubtitleFile', 'embedMetatag', 'embedFileNameAsTitle', 'embedWithoutPageUrl', 'embedThumbnail', 'redownloadWhenSubtitleAdded',
				'sortVideoBySeries', 'sortVideoByMedia', 'addSeriesIdToDir', 'forceSingleDownload', 'sitemapParseEpisodeOnly', 'downloadWhenEpisodeIdChanged',
				'skipNonMainEpisode', 'skipRebroadcastEpisode', 'videoContainerFormat'
			)
			'tabVideoFile' = @('addSeriesName', 'addSeasonName', 'addBroadcastDate', 'addEpisodeNumber', 'removeSpecialNote', 'ytdlNonTVerFileName')
			'tabYtdlFfmpeg' = @(
				'windowShowStyle', 'preferredYoutubedl', 'ffmpegDecodeOption', 'forceSoftwareDecodeFlag', 'simplifiedValidation',
				'disableValidation', 'disableUpdateYoutubedl', 'disableUpdateFfmpeg', 'disableCheckTVerRecUpdate', 'disableCheckNotice', 'disableCheckPowerShellUpdate', 'ytdlOption',
				'ytdlHttpHeader', 'ytdlBaseArgs', 'nonTVerYtdlBaseArgs'
			)
			'tabGeoIP' = @('proxyUrl', 'ytdlRandomIp')
			'tabSchedule' = @('scheduleStop')
			'tabLanguage' = @('preferredLanguage')
		}
		LabelKeys      = @{
			downloadBaseDir          = 'downloadDirHeader'
			downloadWorkDir          = 'workDirHeader'
			saveBaseDir              = 'saveDirHeader'
			disableToastNotification = 'disableToastHeader'
			guiMaxExecLogLines       = 'maxExecLogLinesHeader'
		}
		TrueFalseItems = @(
			'enableMultithread', 'disableToastNotification', 'guiMinimizeWindow', 'preventSleep', 'lowerToolPriority', 'saveExecLog', 'detailedProgress', 'extractDescTextToList', 'listGenHistoryCheck',
			'skipEndedEpisodeInList', 'cleanupDownloadBaseDir', 'cleanupSaveBaseDir', 'emptyDownloadBaseDir', 'deleteUnrenamedFile',
			'deleteSubtitleLessOnMove', 'embedSubtitle', 'saveSubtitleFile', 'embedMetatag', 'embedFileNameAsTitle', 'embedWithoutPageUrl', 'embedThumbnail', 'redownloadWhenSubtitleAdded',
			'sortVideoBySeries', 'sortVideoByMedia', 'addSeriesIdToDir', 'forceSingleDownload', 'sitemapParseEpisodeOnly', 'downloadWhenEpisodeIdChanged', 'skipRebroadcastEpisode',
			'addSeriesName', 'addSeasonName', 'addBroadcastDate', 'addEpisodeNumber', 'removeSpecialNote', 'forceSoftwareDecodeFlag',
			'simplifiedValidation', 'disableValidation', 'disableUpdateYoutubedl', 'disableUpdateFfmpeg', 'disableCheckTVerRecUpdate', 'disableCheckNotice', 'disableCheckPowerShellUpdate',
			'ytdlRandomIp', 'scheduleStop'
		)
		Options        = @{
			updateChannel        = @('release', 'prerelease', 'master', 'beta', 'dev')
			videoContainerFormat = @('mp4', 'ts')
			moveConflictAction   = @('Overwrite', 'Skip', 'Rename')
			windowShowStyle      = @('Minimized', 'Hidden', 'Normal', 'Maximized')
			preferredYoutubedl   = @('yt-dlp', 'yt-dlp-nightly')
			preferredLanguage    = @('日本語', 'English')
		}
		# いくつでも選べる項目と、その選択肢。値は、選んだものをカンマで区切った文字
		CheckItems     = @{
			skipNonMainEpisode = @((Get-NonMainEpisodeKindDefinition).GetEnumerator().ForEach({ @{ Value = $_.Key ; Label = ('NonMainKind_{0}' -f $_.Key) ; Words = @($_.Value.Words) } }))
			guiStartLoop       = @(Get-WebStartLoopCheckItem)
		}
		Presets        = @{
			ffmpegDecodeOption = @(
				@{ Label = 'btnFfmpegDecodeOptionClear' ; Value = '' }
				@{ Label = 'btnFfmpegDecodeOptionQsv' ; Value = '-hwaccel qsv -c:v h264_qsv' }
				@{ Label = 'btnFfmpegDecodeOptionD3d11' ; Value = '-hwaccel d3d11va -hwaccel_output_format d3d11' }
				@{ Label = 'btnFfmpegDecodeOptionD3d9' ; Value = '-hwaccel dxva2 -hwaccel_output_format dxva2_vld' }
				@{ Label = 'btnFfmpegDecodeOptionCuda' ; Value = '-hwaccel cuda -hwaccel_output_format cuda' }
				@{ Label = 'btnFfmpegDecodeOptionVTB' ; Value = '-hwaccel videotoolbox' }
				@{ Label = 'btnFfmpegDecodeOptionPi4' ; Value = '-c:v h264_v4l2m2m -num_output_buffers 32 -num_capture_buffers 32' }
				@{ Label = 'btnFfmpegDecodeOptionPi3' ; Value = '-c:v h264_omx' }
			)
			ytdlOption         = @(
				@{ Label = 'btnYtdlOptionClear' ; Value = '' }
				@{ Label = 'btnYtdlOption1080' ; Value = '-f "bv[height<=1080]+ba/b[height<=1080]"' }
				@{ Label = 'btnYtdlOption720' ; Value = '-f "bv[height<=720]+ba/b[height<=720]"' }
				@{ Label = 'btnYtdlOption480' ; Value = '-f "bv[height<=480]+ba/b[height<=480]"' }
				@{ Label = 'btnYtdlOption360' ; Value = '-f "bv[height<=360]+ba/b[height<=360]"' }
			)
		}
		# 説明だけでは足りない項目の、くわしい説明があるWikiのページ。「#」の後ろは、ページの中の見出し
		WikiPages      = @{
			saveBaseDir                 = '番組別に整理して保存する'
			cleanupDownloadBaseDir      = '一般の設定#不要ファイル削除時にダウンロードディレクトリのチェック'
			cleanupSaveBaseDir          = '一般の設定#不要ファイル削除時に保存ディレクトリのチェック'
			moveDirByGenre              = '一般の設定#ジャンルごとの移動先'
			myPlatformUID               = 'platform_uid、platform_token、member_sidの取得'
			myPlatformToken             = 'platform_uid、platform_token、member_sidの取得'
			myMemberSID                 = 'platform_uid、platform_token、member_sidの取得'
			rateLimit                   = '容量と通信量を抑える'
			redownloadWhenSubtitleAdded = 'ダウンロードの設定#字幕が追加された番組の再ダウンロード'
			forceSingleDownload         = 'もう一度保存する・二重に保存しない'
			skipNonMainEpisode          = 'いらない番組を除く'
			skipRebroadcastEpisode      = 'もう一度保存する・二重に保存しない'
			ytdlNonTVerFileName         = 'TVer以外のサイトから保存する'
			ffmpegDecodeOption          = 'youtube-dlとffmpegの設定#ffmpegのデコードオプション'
			simplifiedValidation        = 'youtube-dlとffmpegの設定#番組の整合性検証の高速化'
			ytdlOption                  = '解像度を指定して保存する'
			ytdlBaseArgs                = 'youtube-dlとffmpegの設定#tverサイト用youtube-dlの引数'
			nonTVerYtdlBaseArgs         = 'youtube-dlとffmpegの設定#tverサイト以外youtube-dlの引数'
			scheduleStop                = 'PCの起動時に始める・夜間に動かす'
		}
		# コンテナで動いているときに出す説明。フォルダは、自分でボリュームを足した人が変えられるように、説明だけにする
		ContainerNotes = @{
			downloadBaseDir          = 'WebContainerFolder'
			downloadWorkDir          = 'WebContainerFolder'
			saveBaseDir              = 'WebContainerFolder'
			namedSaveDir             = 'WebContainerSaveDir'
			disableToastNotification = 'WebContainerLocked'
			guiMinimizeWindow        = 'WebContainerLocked'
			preventSleep             = 'WebContainerLocked'
			windowShowStyle          = 'WebContainerLocked'
			guiStartLoop             = 'WebContainerStartLoop'
			updateChannel            = 'WebContainerChannel'
			ffmpegDecodeOption       = 'WebContainerGpu'
		}
		ContainerLocked = @('disableToastNotification', 'guiMinimizeWindow', 'preventSleep', 'windowShowStyle', 'guiStartLoop', 'updateChannel')
		FolderItems    = @('downloadBaseDir', 'downloadWorkDir', 'saveBaseDir')
		SecretItems    = @('myPlatformUID', 'myPlatformToken', 'myMemberSID')
		Days           = @('Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun')
	}
}

#----------------------------------------------------------------------
# 最初の設定が必要かどうか
#----------------------------------------------------------------------
function Test-WebSettingRequired {
	<#
		.SYNOPSIS
			処理を実行する前に、最初の設定が必要かどうかを返します。

		.OUTPUTS
			[Boolean]
			ダウンロード先(downloadBaseDir)か、作業フォルダ(downloadWorkDir)が未設定なら$true。
	#>
	[OutputType([Boolean])]
	Param ()
	foreach ($name in 'downloadBaseDir', 'downloadWorkDir') {
		if (!(Test-Path ('Variable:Script:{0}' -f $name)) -or [String]::IsNullOrWhiteSpace([String](Get-Variable -Name $name -Scope Script -ValueOnly))) { return $true }
	}
	return $false
}

#----------------------------------------------------------------------
# 設定項目の既定値(画面に表示する文字列)
#----------------------------------------------------------------------
function Get-WebSettingDefaultText {
	<#
		.SYNOPSIS
			system_setting.ps1の内容から、1つの設定項目の既定値を、画面に表示する文字列で返します。

		.DESCRIPTION
			設定画面で、未設定(「デフォルト値」)のときに使われる値を見せるために使います。
			system_setting.ps1は実行せずに、項目の行(行の先頭から書かれた、1行の代入文)を読み取ります。
			表示の形は、設定した値と同じです($trueは「する」、文字列は引用符なし。ConvertTo-SettingDisplayTextを使います)。
			既定値が空の文字列の項目(ffmpegDecodeOptionなど)と、言語(何も指定しなければOSの言語)は、空文字を返します。
			項目の行が無いとき、2つ以上あるとき、1行の代入文として読み取れないときは、$nullを返します(画面には、値を添えずに表示します)。

		.PARAMETER Attribute
			設定項目の変数名。例: $script:loopIntervalMin

		.PARAMETER Content
			system_setting.ps1の各行。

		.OUTPUTS
			[String]
			既定値の、表示用の文字列(前後の空白は除く)。読み取れなければ$null。

		.EXAMPLE
			Get-WebSettingDefaultText -Attribute '$script:loopIntervalMin' -Content (Get-Content ../conf/system_setting.ps1)
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][String]$Attribute,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyCollection()][AllowEmptyString()][String[]]$Content
	)
	# 名前の前半が同じ別の項目の行を拾わないように、等号までを照合する
	$matchedLines = @(@(if ($null -ne $Content) { $Content }) -match ('^{0}\s*=' -f [RegEx]::Escape($Attribute)))
	if ($matchedLines.Count -ne 1) { return $null }
	if ($null -eq (Get-UserSettingAssignment -Attribute $Attribute -Line $matchedLines[0])) { return $null }
	$text = ConvertTo-SettingDisplayText -Attribute $Attribute -Content $matchedLines
	# 言語は、既定値が空(OSの言語に合わせる)なので、ConvertTo-SettingDisplayTextが「デフォルト値」を返す
	if ($text -eq $script:msg.SettingDefault) { return '' }
	return $text.Trim()
}

#----------------------------------------------------------------------
# ほかの端末に送るときに、認証情報を隠す
#----------------------------------------------------------------------
function Get-WebSecretMark {
	<#
		.SYNOPSIS
			user_setting.ps1に書かれている認証情報と、代わりに送る印の組を返します。

		.DESCRIPTION
			印は、起動ごとに変わる合言葉から作るので、印から認証情報を調べることはできません。
			PCごとに値を変える式や、使っていない行(コメント)に書かれたものも探します。

		.OUTPUTS
			[Hashtable]
			認証情報をキー、印を値にしたもの。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseLiteralInitializerForHashtable', '', Justification = '大文字と小文字を区別する必要があるため')]
	[OutputType([Hashtable])]
	Param ()
	# 大文字と小文字だけが違う値も、別のものとして扱う
	$marks = [Hashtable]::new([StringComparer]::Ordinal)
	if (!(Test-Path -LiteralPath $script:webUserSettingFile -PathType Leaf)) { return $marks }
	$text = Read-WebFileText -Path $script:webUserSettingFile
	$names = (Get-WebSettingDefinition).SecretItems
	$values = @(@([Regex]::Matches($text, ('(?m)\b(?:{0})\s*=\s*([''"])(.+?)\1' -f ($names -join '|')))).ForEach({ $_.Groups[2].Value }))
	$ast = [System.Management.Automation.Language.Parser]::ParseInput($text, [Ref]$null, [Ref]$null)
	foreach ($assignment in $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true)) {
		if (([String]$assignment.Left.Extent.Text -replace '\A\$(script:)?') -notin $names) { continue }
		$values += @(@($assignment.Right.FindAll({ ($args[0] -is [System.Management.Automation.Language.StringConstantExpressionAst]) -and ($args[0].StringConstantType -ne 'BareWord') }, $true)).ForEach({ $_.Value }))
	}
	$hmac = [System.Security.Cryptography.HMACSHA256]::new([System.Text.Encoding]::UTF8.GetBytes([String]$script:webToken))
	try {
		foreach ($value in $values) {
			if ($value.Length -lt 6) { continue }
			$marks[$value] = '*hidden-{0}*' -f [BitConverter]::ToString($hmac.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($value)), 0, 6).Replace('-', '').ToLowerInvariant()
		}
	} finally { $hmac.Dispose() }
	return $marks
}

function Hide-WebSecret {
	<#
		.SYNOPSIS
			文字の中の認証情報を、印に置き換えます。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	$marks = Get-WebSecretMark
	foreach ($value in ($marks.Keys | Sort-Object -Property Length -Descending)) { $Text = $Text.Replace($value, $marks[$value]) }
	return $Text
}

function Restore-WebSecret {
	<#
		.SYNOPSIS
			印を、いま保存されている認証情報に戻します。印のまま保存して、認証情報を失わないようにするためです。

		.OUTPUTS
			[String]
			戻せない印が残るときは$null(開いたあとに、認証情報かTVerRecの起動が変わったとき。印の一部だけが残っているとき)。
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	$marks = Get-WebSecretMark
	foreach ($value in $marks.Keys) { $Text = $Text.Replace($marks[$value], $value) }
	if (($Text -cmatch '\*hidden-[0-9a-f]{12}\*') -or (Test-WebSecretBroken -Text $Text)) { return $null }
	return $Text
}

function Test-WebSecretBroken {
	<#
		.SYNOPSIS
			印の一部だけが残っているかどうかを返します(印の途中を消したり、書き足したりしたとき)。

		.DESCRIPTION
			一部だけが残った印は、元の認証情報に戻せません。そのまま保存すると、残った文字が認証情報になってしまうので、保存の前に確かめます。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	return (($Text -creplace '\*hidden-[0-9a-f]{12}\*', '') -cmatch '\*hidden-|hidden-[0-9a-f]|-[0-9a-f]{12}\*')
}

#----------------------------------------------------------------------
# 設定ファイルの内容
#----------------------------------------------------------------------
function Get-WebUserSettingContent {
	<#
		.SYNOPSIS
			設定画面で使う、user_setting.ps1の各行を返します。

		.DESCRIPTION
			秒で書かれた以前のループ処理の間隔($script:loopCycle)は、分で書く$script:loopIntervalMinに書き換えて返します。
			ファイルは、画面で保存したときに書き換わります。

		.OUTPUTS
			[String[]]
			ファイルがなければ、何も返しません。
	#>
	[OutputType([String[]])]
	Param ()
	if (!(Test-Path -LiteralPath $script:webUserSettingFile)) { return }
	$lines = @(Get-Content -LiteralPath $script:webUserSettingFile -Encoding UTF8)
	if (!($lines -match 'loopCycle')) { return $lines }
	return (ConvertTo-LoopIntervalSetting -Text ($lines -join "`n")).Split("`n")
}

#----------------------------------------------------------------------
# 設定画面の構成と、現在の設定
#----------------------------------------------------------------------
function Get-WebSettingSchema {
	<#
		.SYNOPSIS
			設定画面に表示する項目の一覧と、user_setting.ps1に書かれている現在の値を返します。

		.DESCRIPTION
			項目の並びと分類(タブ)は、Get-WebSettingDefinitionのLayoutのとおりです。見出しと説明は、messages.jsonから読み取ります。
			未設定の項目は、値を空にし、入力欄に薄く表示する文言(「デフォルト値」「未設定」)をplaceholderで返します。
			未設定のときに使われる値(system_setting.ps1の既定値)は、defaultTextで返します(既定値のない項目は$null)。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			tabs、items、days、schedule、file、overrides(設定ファイルの後ろの行にも書かれている項目の、名前・見出し・行番号)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$definition = Get-WebSettingDefinition
	$userSettings = @(Get-WebUserSettingContent)
	$systemSettingFile = Join-Path $script:confDir 'system_setting.ps1'
	$systemSettings = @(if (Test-Path -LiteralPath $systemSettingFile) { Get-Content -LiteralPath $systemSettingFile -Encoding UTF8 })
	$messageKeys = @($script:msg.PSObject.Properties.Name)
	$trueFalseOptions = @($script:msg.SettingTrue, $script:msg.SettingFalse)
	$items = @(foreach ($tab in $definition.Layout.Keys) {
			foreach ($name in $definition.Layout[$tab]) {
				$attribute = '$script:{0}' -f $name
				$labelKey = if ($definition.LabelKeys.ContainsKey($name)) { $definition.LabelKeys[$name] } else { '{0}Header' -f $name }
				$descKey = $labelKey -replace 'Header$', 'Text'
				$options = @(if ($definition.Options.ContainsKey($name)) { $definition.Options[$name] } elseif ($name -in $definition.TrueFalseItems) { $trueFalseOptions })
				$placeholder = ConvertTo-SettingDisplayText -Attribute $attribute -Content @()
				$value = ConvertTo-SettingDisplayText -Attribute $attribute -Content $userSettings
				# いくつでも選べる項目は、いまの値から、選ばれているものを調べる。式など、読み取れない値は、そのまま残せるように印を付ける
				$checks = @()
				$isCustom = $false
				if ($definition.CheckItems.ContainsKey($name)) {
					$allChecks = @($definition.CheckItems[$name].ForEach({ $_.Value }))
					$current = if ($value -eq $placeholder) { '' } else { $value }
					$picked = @(if ($current -eq $script:msg.SettingTrue) { $allChecks } elseif ($current -ne $script:msg.SettingFalse) { $current.Split([Char[]]', ;', [StringSplitOptions]::RemoveEmptyEntries).ForEach({ $_.Trim().ToLowerInvariant() }) })
					$isCustom = [Boolean]($current -and ($current -notin $script:msg.SettingTrue, $script:msg.SettingFalse) -and (@($picked.Where({ $_ -notin $allChecks })).Count -gt 0))
					$checks = @($definition.CheckItems[$name].ForEach({
								[Ordered]@{ value = $_.Value ; label = if ($_.Contains('Text')) { [String]$_.Text } else { [String]$script:msg.($_.Label) } ; words = if ($_.Contains('Words')) { [String]$script:msg.WebSettingCheckWords -f ($_.Words -join '、') } else { '' } ; checked = [Boolean](!$isCustom -and ($_.Value -in $picked)) }
							}))
				}
				[Ordered]@{
					name        = $name
					tab         = $tab
					kind        = if ($checks.Count -gt 0) { 'checks' } elseif ($options.Count -gt 0) { 'combo' } else { 'text' }
					checks      = $checks
					custom      = $isCustom
					label       = if ($labelKey -in $messageKeys) { [String]$script:msg.$labelKey } else { $name }
					desc        = if ($descKey -in $messageKeys) { [String]$script:msg.$descKey } else { '' }
					wiki        = if ($definition.WikiPages.ContainsKey($name)) {
						$page, $heading = $definition.WikiPages[$name].Split('#', 2)
						[Ordered]@{ title = $page ; url = 'https://github.com/dongaba/TVerRec/wiki/{0}{1}' -f [Uri]::EscapeDataString($page), $(if ($heading) { '#{0}' -f [Uri]::EscapeDataString($heading) }) }
					} else { $null }
					options     = $options
					presets     = @(if ($definition.Presets.ContainsKey($name)) { $definition.Presets[$name].ForEach({ @{ label = [String]$script:msg.($_.Label) ; value = $_.Value } }) })
					# コンテナで動いているときの説明と、変えられなくするかどうか
					note        = if ($script:webContainer -and $definition.ContainerNotes.ContainsKey($name)) { [String]$script:msg.($definition.ContainerNotes[$name]) } else { '' }
					locked      = [Boolean]($script:webContainer -and ($name -in $definition.ContainerLocked))
					folder      = [Boolean]($name -in $definition.FolderItems)
					secret      = [Boolean]($name -in $definition.SecretItems)
					placeholder = $placeholder
					# 未設定のときに使われる値。既定値のない項目(「未設定」と表示する項目)は$null
					defaultText = if ($placeholder -eq $script:msg.SettingDefault) { Get-WebSettingDefaultText -Attribute $attribute -Content $systemSettings } else { $null }
					value       = if ($value -eq $placeholder) { '' } else { $value }
				}
			}
		})
	$tabs = @(foreach ($tab in $definition.Layout.Keys) {
			if ($tab) { [Ordered]@{ name = $tab ; label = if ($tab -in $messageKeys) { [String]$script:msg.$tab } else { $tab } } }
		})
	$stopSchedule = Get-StopScheduleFromSetting -Content $userSettings -Days $definition.Days
	$schedule = [Ordered]@{}
	foreach ($day in $definition.Days) { $schedule[$day] = @(if ($stopSchedule.ContainsKey($day)) { $stopSchedule[$day] }) }
	$overrideLines = Get-UserSettingOverride -Content $userSettings
	$overrides = @(
		$items.Where({ $overrideLines.ContainsKey($_.name) }).ForEach({ [Ordered]@{ name = $_.name ; label = $_.label ; line = $overrideLines[$_.name] } })
		if ($overrideLines.ContainsKey('stopSchedule')) { [Ordered]@{ name = 'stopSchedule' ; label = [String]$tabs.Where({ $_.name -eq 'tabSchedule' })[0].label ; line = $overrideLines['stopSchedule'] } }
	)
	return [Ordered]@{
		tabs      = $tabs
		items     = $items
		days      = $definition.Days
		schedule  = $schedule
		file      = $script:webUserSettingFile
		overrides = $overrides
	}
}

#----------------------------------------------------------------------
# 設定の保存
#----------------------------------------------------------------------
function Save-WebUserSetting {
	<#
		.SYNOPSIS
			画面で入力された設定を、user_setting.ps1に保存します。

		.DESCRIPTION
			書き出す内容の組み立ては、user_setting_functions.ps1の関数(ConvertTo-UserSettingLine、ConvertTo-StopScheduleLine、
			Merge-UserSettingContent)を使います。自動生成の区間の外に書かれた行や、手で書かれた式は、そのまま残ります。
			保存する内容がPowerShellのスクリプトとして正しくない場合は、保存せずに、その理由を返します
			(TVerRecが起動できなくなる設定ファイルを作らないため)。

		.PARAMETER Values
			項目の名前と、入力された値。

		.PARAMETER Schedule
			曜日と、動作を停止する時(0～23)の一覧。

		.OUTPUTS
			[String]
			保存したら空文字。保存しなかった場合は、その理由。
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][AllowNull()]$Values,
		[Parameter(Mandatory = $false)][AllowNull()]$Schedule
	)
	$definition = Get-WebSettingDefinition
	if ($Values -isnot [System.Collections.IDictionary]) { return 'values' }
	$existingContent = @(Get-WebUserSettingContent)
	$generatedLines = @()
	foreach ($name in $definition.Attributes) {
		$attribute = '$script:{0}' -f $name
		if (!$Values.Contains($name)) { continue }
		$text = [String]$Values[$name]
		# 1つの項目は1行で書き出すので、改行を含む値は受け付けない
		if ($text -match '[\r\n]') { return $name }
		$line = ConvertTo-UserSettingLine -Attribute $attribute -Text $text -ExistingContent $existingContent
		if ($line) { $generatedLines += $line }
	}
	$stopHours = @{}
	foreach ($day in $definition.Days) {
		$stopHours[$day] = @(if (($Schedule -is [System.Collections.IDictionary]) -and $Schedule.Contains($day)) { @($Schedule[$day]).ForEach({ [Int]$_ }).Where({ ($_ -ge 0) -and ($_ -le 23) }) | Sort-Object -Unique })
	}
	$generatedLines += ConvertTo-StopScheduleLine -StopHours $stopHours -Days $definition.Days
	$newSetting = @(Merge-UserSettingContent -ExistingContent $existingContent -GeneratedLines $generatedLines)
	$parseErrors = $null
	[System.Management.Automation.Language.Parser]::ParseInput(($newSetting -join "`n"), [Ref]$null, [Ref]$parseErrors) | Out-Null
	if (@($parseErrors).Count -gt 0) { return ('{0} (line {1})' -f $parseErrors[0].Message, $parseErrors[0].Extent.StartLineNumber) }
	$newSetting.ForEach({ "{0}`n" -f $_ }).Normalize([Text.NormalizationForm]::FormC) | Out-File -LiteralPath $script:webUserSettingFile -Encoding UTF8 -NoNewline
	return ''
}

#----------------------------------------------------------------------
# 設定の読み込み直し
#----------------------------------------------------------------------
function Update-WebSetting {
	<#
		.SYNOPSIS
			設定ファイルを読み込み直し、表示する言語を選び直します。

		.DESCRIPTION
			設定を保存したあとに呼び出します。画面で「デフォルト値」に戻した項目が、再起動しなくても既定値に戻るよう、
			system_setting.ps1から読み込み直します(開発用の設定があれば、それも読み込みます)。
			処理(スレッドジョブ)は、起動のたびに設定ファイルを読み込むので、この関数とは関係なく、保存した設定で動きます。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '設定ファイルを読み込み直すだけで、ファイルやシステムの状態は変更しない')]
	[OutputType([Void])]
	Param ()
	# * system_setting.ps1は、srcフォルダからの相対パスでファイルを読むので、srcフォルダに移動してから読み込む
	Push-Location -LiteralPath $script:scriptRoot
	try {
		# 前に読み込んだ、以前の書き方の間隔が残っていると、画面で変えた値より優先されてしまう
		Remove-Variable -Name loopCycle -Scope Script -ErrorAction SilentlyContinue
		. (Join-Path $script:confDir 'system_setting.ps1')
		if (Test-Path -LiteralPath $script:webUserSettingFile) { . $script:webUserSettingFile }
		$devSettingFile = Join-Path $script:devDir 'dev_setting.ps1'
		if (Test-Path -LiteralPath $devSettingFile) { . $devSettingFile }
		Update-LoopInterval -SettingFile $script:webUserSettingFile, $devSettingFile
	} finally { Pop-Location }
	Update-WebLanguage
}

#endregion 設定画面

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 初期設定の案内

#----------------------------------------------------------------------
# 初期設定の案内で指定するフォルダの現在の値
#----------------------------------------------------------------------
function Get-WebWizardFolder {
	<#
		.SYNOPSIS
			番組の保存先と作業用のフォルダについて、現在の設定と、おすすめの場所を返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			downloadBaseDir、downloadWorkDir(設定ファイルに書かれている内容。未設定なら空)と、suggestedBaseDir、suggestedWorkDir。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$values = @{}
	foreach ($item in (Get-WebSettingSchema).items) { $values[$item.name] = $item.value }
	$userHome = [Environment]::GetFolderPath('UserProfile')
	return [Ordered]@{
		downloadBaseDir  = [String]$values['downloadBaseDir']
		downloadWorkDir  = [String]$values['downloadWorkDir']
		suggestedBaseDir = Join-Path $userHome 'TVer'
		suggestedWorkDir = Join-Path $userHome 'TVer-work'
	}
}

#----------------------------------------------------------------------
# 初期設定の案内で指定されたフォルダの確認と保存
#----------------------------------------------------------------------
function Set-WebWizardFolder {
	<#
		.SYNOPSIS
			番組の保存先と作業用のフォルダを確認し、問題がなければ設定ファイルに保存します。

		.DESCRIPTION
			フォルダがまだ無い場合は、保存せずに、無いフォルダの一覧を返します。Createを指定すると、作ってから保存します。
			ほかの設定は変更しません。設定ファイルに書かれている式を変更していない場合は、式を実行した結果のフォルダを確認します。

		.PARAMETER BaseDir
			番組の保存先。

		.PARAMETER WorkDir
			作業用のフォルダ。

		.PARAMETER Create
			フォルダが無ければ作る場合に指定します。

		.OUTPUTS
			[Hashtable]
			error(保存できない理由。無ければ空)、missing(無いフォルダの一覧)、saved(保存したかどうか)。

		.NOTES
			外付けディスクやNASがつながっていないときに、本体のディスクに作ってしまわないよう、1つ上のフォルダが無ければ作りません。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面で確認を取ってから呼び出す')]
	[OutputType([Hashtable])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$BaseDir,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$WorkDir,
		[Parameter(Mandatory = $false)][Switch]$Create
	)
	$result = @{ error = '' ; missing = @() ; saved = $false }
	$schema = Get-WebSettingSchema
	$values = @{}
	foreach ($item in $schema.items) { $values[$item.name] = $item.value }

	$texts = [Ordered]@{ downloadBaseDir = $BaseDir.Trim() ; downloadWorkDir = $WorkDir.Trim() }
	$paths = @{}
	foreach ($name in $texts.Keys) {
		# 設定ファイルに書かれているままなら、読み込み済みの値(式の場合は、式を実行した結果)を使う
		$path = $texts[$name]
		if ($path -and ($path -ceq $values[$name])) { $path = [String](Get-Variable -Name $name -Scope Script -ValueOnly -ErrorAction SilentlyContinue) }
		if (![System.IO.Path]::IsPathFullyQualified($path)) { $result.error = $script:msg.WebWizardNotAbsolute -f $(if ($texts[$name]) { $texts[$name] } elseif ($name -eq 'downloadBaseDir') { $script:msg.WebWizardDownloadDir } else { $script:msg.WebWizardWorkDir }) ; return $result }
		$paths[$name] = $path
	}
	if (Test-WorkDirOverlap -BaseDir $paths.downloadBaseDir -WorkDir $paths.downloadWorkDir) { $result.error = [String]$script:msg.WebWizardOverlap ; return $result }

	$missing = @(@($paths.downloadBaseDir, $paths.downloadWorkDir).Where({ !(Test-Path -LiteralPath $_ -PathType Container) }))
	foreach ($path in $missing) {
		$parent = [System.IO.Path]::GetDirectoryName([System.IO.Path]::TrimEndingDirectorySeparator($path))
		# 作業用のフォルダを、これから作る保存先の中に置く場合もある
		if (!$parent -or (!(Test-Path -LiteralPath $parent -PathType Container) -and ($parent -notin $missing))) { $result.error = $script:msg.WebWizardParentNotFound -f $path ; return $result }
	}
	if (($missing.Count -gt 0) -and !$Create) { $result.missing = $missing ; return $result }
	foreach ($path in $missing) {
		try { [System.IO.Directory]::CreateDirectory($path) | Out-Null }
		catch { $result.error = $script:msg.WebWizardCreateFailed -f $_.Exception.GetBaseException().Message ; return $result }
	}

	if (($texts.downloadBaseDir -cne $values['downloadBaseDir']) -or ($texts.downloadWorkDir -cne $values['downloadWorkDir'])) {
		# 後ろの行にも書かれている項目は、保存しても使われないので、保存せずに知らせる
		foreach ($override in $schema.overrides) {
			if ($texts.Contains($override.name) -and ($texts[$override.name] -cne $values[$override.name])) { $result.error = $script:msg.WebSettingOverrideError -f $override.label, $override.line ; return $result }
		}
		foreach ($name in $texts.Keys) { $values[$name] = $texts[$name] }
		$reason = Save-WebUserSetting -Values $values -Schedule $schema.schedule
		if ($reason) { $result.error = $script:msg.WebSettingNotSaved -f $reason ; return $result }
		try { Update-WebSetting }
		catch { $result.error = $script:msg.WebSettingLoadFailed -f $_.Exception.Message ; return $result }
	}
	$result.saved = $true
	return $result
}

#----------------------------------------------------------------------
# 診断の開始
#----------------------------------------------------------------------
function Start-WebDiagnosis {
	<#
		.SYNOPSIS
			診断(diagnose.ps1)を、画面の応答を止めないよう、別のスレッドで始めます。実行中なら何もしません。
			困ったときに貼る内容に載せるため、いまの実行ログの最後の300行も渡します。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '診断は確認だけを行い、設定やファイルを変更しない')]
	[OutputType([Void])]
	Param ()
	if ($null -ne $script:webDiagnosisJob) { return }
	$script:webDiagnosis = $null
	# 困ったときに貼る内容に載せる、最近の実行ログ(画面に出ているもの)も渡す
	$logLines = [String[]]@(@($script:webLog | Select-Object -Last 300).ForEach({ if ($_.t -eq 'Output') { [String]$_.m } else { '{0}: {1}' -f $_.t, $_.m } }))
	$script:webDiagnosisJob = Start-ThreadJob -Name 'diagnosis' -ArgumentList (Join-Path $script:scriptRoot 'diagnose.ps1'), $logLines -ScriptBlock { & $args[0] 'object' $args[1] }
}

#----------------------------------------------------------------------
# 診断の状態と結果
#----------------------------------------------------------------------
function Get-WebDiagnosis {
	<#
		.SYNOPSIS
			診断の状態と、終わっていれば結果を返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			running、items(id、name、status、detail、location、fix、wiki)、summary、report、error。

		.NOTES
			まだ入っていないツールや、まだ書かれていないキーワードは、初回には必ずそうなるため、
			問題(Warning)ではなく、あとで用意されるもの(Later)として返します。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$job = $script:webDiagnosisJob
	if (($null -ne $job) -and ([String]$job.State -in 'Completed', 'Failed', 'Stopped')) {
		$jobError = $null
		$output = @(Receive-Job -Job $job -ErrorAction SilentlyContinue -ErrorVariable jobError).Where({ ($null -ne $_) -and $_.PSObject.Properties['Result'] })
		$script:webDiagnosis = if ($output.Count -gt 0) { @{ Output = $output[-1] ; Error = '' } } else { @{ Output = $null ; Error = [String](@($jobError) + $job.State)[0] } }
		Remove-Job -Job $job -Force
		$script:webDiagnosisJob = $null
	}
	$data = [Ordered]@{ running = ($null -ne $script:webDiagnosisJob) ; items = @() ; summary = '' ; report = '' ; error = '' }
	if ($data.running -or ($null -eq $script:webDiagnosis)) { return $data }
	if ($script:webDiagnosis.Error) { $data.error = $script:msg.WebDiagnosisFailed -f $script:webDiagnosis.Error ; return $data }
	$laterDetails = @($script:msg.DiagToolNotYet, $script:msg.DiagKeywordFileNotYet, $script:msg.DiagKeywordEmpty)
	$data.items = @(foreach ($item in $script:webDiagnosis.Output.Result) {
			$isLater = ($item.Status -eq 'Warning') -and ($item.Detail -in $laterDetails)
			[Ordered]@{
				id       = [String]$item.Id
				name     = [String]$item.Name
				status   = if ($isLater) { 'Later' } else { [String]$item.Status }
				detail   = [String]$item.Detail
				location = [String]$item.Location
				fix      = if ($isLater) { [String]$script:msg.WebDiagnosisLater } else { [String]$item.Fix }
				wiki     = if ($item.WikiPage -and !$isLater) { 'https://github.com/dongaba/TVerRec/wiki/{0}' -f [Uri]::EscapeDataString($item.WikiPage) } else { '' }
			}
		})
	$errorCount = @($data.items.Where({ $_.status -eq 'Error' })).Count
	$warningCount = @($data.items.Where({ $_.status -eq 'Warning' })).Count
	$data.summary = if ($errorCount -gt 0) { $script:msg.DiagSummaryError -f $errorCount } elseif ($warningCount -gt 0) { $script:msg.DiagSummaryWarning -f $warningCount } else { [String]$script:msg.DiagSummaryOK }
	# 困ったときに貼る内容(診断の結果、変えている設定、最近の実行ログ)
	$data.report = @(if ($script:webDiagnosis.Output.PSObject.Properties['Support']) { $script:webDiagnosis.Output.Support } else { $script:webDiagnosis.Output.Report }) -join "`n"
	return $data
}

#----------------------------------------------------------------------
# 試しに1本ダウンロード
#----------------------------------------------------------------------
function Start-WebTrial {
	<#
		.SYNOPSIS
			指定された番組を1本だけ、個別ダウンロードで取得し始めます。

		.PARAMETER Url
			TVerの番組のURL。

		.OUTPUTS
			[String]
			始めたら'started'、URLが正しくなければ'invalid'、ほかの処理の実行中なら'busy'。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面のボタンからのみ呼び出す')]
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Url)
	$Url = $Url.Trim()
	if ($Url -notmatch '^https?://(?:www\.)?tver\.jp/episodes/\w+\S*$') { return 'invalid' }
	# 履歴の日時は秒単位なので、開始の日時も秒単位にそろえる
	$startedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
	$status = Start-WebJob -Name 'btnSingle'
	if ($status -ne 'started') { return $status }
	$script:webTrial = @{ StartedAt = $startedAt ; Result = $null }
	# URLに続けて空の入力を渡し、1本だけで終わらせる
	$script:webBridge.Queue.Enqueue($Url)
	$script:webBridge.Queue.Enqueue('')
	return 'started'
}

#----------------------------------------------------------------------
# 試しのダウンロードの結果
#----------------------------------------------------------------------
function Get-WebTrial {
	<#
		.SYNOPSIS
			試しのダウンロードの状態と結果を返します。

		.OUTPUTS
			[Hashtable]
			state(none、running、done、notfound、failed、stopped)と、file(ダウンロードした番組のファイル)。

		.NOTES
			ダウンロードに失敗しても、個別ダウンロードの処理は正常に終わるため、
			開始後に履歴に書かれた番組のファイルが、実際にあるかどうかで確かめます。
	#>
	[OutputType([Hashtable])]
	Param ()
	if ($null -eq $script:webTrial) { return @{ state = 'none' ; file = '' } }
	if ($null -ne $script:webTrial.Result) { return $script:webTrial.Result }
	if ($script:webRunning) { return @{ state = 'running' ; file = '' } }
	$result = @{ state = 'notfound' ; file = '' }
	if ($script:webStatusKind -in 'failed', 'stopped') { $result.state = [String]$script:webStatusKind }
	elseif (Test-Path -LiteralPath $script:histFilePath -PathType Leaf) {
		try {
			foreach ($record in (Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Where({ ($_.downloadDate -ge $script:webTrial.StartedAt) -and $_.videoPath })) {
				$file = Join-Path $script:downloadBaseDir $record.videoPath
				if (Test-Path -LiteralPath $file -PathType Leaf) { $result = @{ state = 'done' ; file = $file } }
			}
		} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	}
	$script:webTrial.Result = $result
	return $result
}

#endregion 初期設定の案内
