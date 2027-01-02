###################################################################################
#
#		ユーザー設定ファイルの読み書き関数スクリプト
#
###################################################################################
<#
	.SYNOPSIS
		GUIの設定画面が、user_setting.ps1を読み書きするための関数を定義します。

	.DESCRIPTION
		user_setting.ps1は、`$script:変数名 = 値`の行を並べたスクリプトです。
		設定画面は、その行を読み取って画面に表示し、画面の入力から行を作って、自動生成の区間
		(##Start Setting Generated from GUI ～ ##End Setting Generated from GUI)に書き戻します。
		画面に依存しない部分を、このファイルにまとめています。

	.NOTES
		このファイルはgui_web.ps1から読み込まれます。
		メッセージ($script:msg)に、SettingDefault・SettingTrue・SettingFalse・SettingUndefinedが必要です。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#----------------------------------------------------------------------
# 設定画面で扱う項目の一覧
#----------------------------------------------------------------------
function Get-UserSettingAttribute {
	<#
		.SYNOPSIS
			設定画面で扱う項目の名前を、user_setting.ps1に書き出す順に返します。

		.OUTPUTS
			[String]
			項目の名前(先頭の「$script:」は付けない)。

		.NOTES
			設定項目を増やすときは、ここと、Get-WebSettingDefinition(gui_web_setting_functions.ps1)のLayoutに追加してください。
	#>
	[OutputType([String])]
	Param ()
	return @(
		'downloadBaseDir', 'downloadWorkDir', 'saveBaseDir', 'parallelDownloadFileNum', 'parallelDownloadNumPerFile', 'ytdlTimeoutSec',
		'minDownloadWorkDirCapacity', 'minDownloadBaseDirCapacity', 'loopIntervalMin', 'guiStartLoop', 'myPlatformUID', 'myPlatformToken', 'myMemberSID',
		'enableMultithread', 'multithreadNum', 'disableToastNotification', 'rateLimit', 'timeoutSec',
		'guiMaxExecLogLines', 'guiMinimizeWindow', 'preventSleep', 'lowerToolPriority', 'saveExecLog', 'execLogRetentionDays', 'histRetentionPeriod', 'sortVideoBySeries', 'sortVideoByMedia', 'addSeriesIdToDir', 'addSeriesName', 'addSeasonName',
		'addBroadcastDate', 'addEpisodeNumber', 'removeSpecialNote', 'preferredYoutubedl', 'disableUpdateYoutubedl', 'disableUpdateFfmpeg',
		'disableCheckTVerRecUpdate', 'disableCheckNotice', 'disableCheckPowerShellUpdate', 'forceSoftwareDecodeFlag', 'simplifiedValidation', 'disableValidation', 'sitemapParseEpisodeOnly',
		'downloadWhenEpisodeIdChanged', 'skipNonMainEpisode', 'skipRebroadcastEpisode', 'detailedProgress', 'embedSubtitle', 'saveSubtitleFile', 'embedMetatag', 'embedFileNameAsTitle', 'embedWithoutPageUrl', 'embedThumbnail', 'redownloadWhenSubtitleAdded',
		'windowShowStyle', 'ffmpegDecodeOption', 'ytdlOption', 'ytdlNonTVerFileName', 'forceSingleDownload', 'extractDescTextToList',
		'listGenHistoryCheck', 'skipEndedEpisodeInList', 'updateChannel', 'videoContainerFormat', 'cleanupDownloadBaseDir', 'cleanupSaveBaseDir', 'emptyDownloadBaseDir',
		'deleteUnrenamedFile', 'trashRetentionDays', 'moveConflictAction', 'moveDirByGenre', 'namedSaveDir', 'deleteSubtitleLessOnMove', 'ytdlHttpHeader', 'ytdlBaseArgs', 'nonTVerYtdlBaseArgs',
		'proxyUrl', 'ytdlRandomIp', 'scheduleStop', 'preferredLanguage'
	)
}

#----------------------------------------------------------------------
# user_setting.ps1の1項目を、画面に表示する文字列に変換
#----------------------------------------------------------------------
function ConvertTo-SettingDisplayText {
	<#
		.SYNOPSIS
			user_setting.ps1の内容から、1つの設定項目の、画面に表示する文字列を返します。

		.DESCRIPTION
			項目の行が見つかれば、その値(前後の空白、行末のコメント、文字列を囲む引用符を除いたもの)を返します。
			$trueと$falseは、それぞれ「する」「しない」(言語に応じた表示)に、
			preferredLanguageは、ja-JPを「日本語」、en-USを「English」に変換します。
			行が見つからなければ、「未設定」(downloadBaseDirなど、既定値のない項目)または「デフォルト値」を返します。

		.NOTES
			表示した文字列をそのまま保存(ConvertTo-UserSettingLine)したときに、元の行と同じ値になるように変換します。
			- 文字列を囲む引用符は、単一引用符・二重引用符のどちらも除きます。ただし、除くと変数や式として保存される
			  文字列('$abc'など)と、変数を展開する文字列("$HOME/TVer"など)は、引用符ごと表示します。
			- PowerShellとして解釈できない行(以前の設定画面が引用符なしで書き出した行など)は、等号より後ろをそのまま表示します。

		.PARAMETER Attribute
			設定項目の変数名を指定します。例: $script:downloadBaseDir

		.PARAMETER Content
			user_setting.ps1の各行を指定します。

		.OUTPUTS
			[String]
			画面に表示する文字列。

		.EXAMPLE
			ConvertTo-SettingDisplayText -Attribute '$script:loopIntervalMin' -Content (Get-Content ./conf/user_setting.ps1)
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][String]$Attribute,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyCollection()][AllowEmptyString()][String[]]$Content
	)
	# 既定値を持たず、未指定なら「未設定」と表示する項目
	$undefAttributes = @('$script:downloadBaseDir', '$script:downloadWorkDir', '$script:saveBaseDir', '$script:myPlatformUID', '$script:myPlatformToken', '$script:myMemberSID', '$script:proxyUrl')
	# * $nullを@()で包むと要素が1つ($null)の配列になり、if式の結果は配列が展開されてしまうため、@()でif式ごと包む
	$lines = @(if ($null -ne $Content) { $Content })
	$matchedLines = @($lines -match ('^{0}' -f [RegEx]::Escape($Attribute)))
	$parts = @()
	if ($matchedLines.Count -ne 0) { $parts = @($matchedLines[0].Split('=', 2)) }
	if ($parts.Count -lt 2) {
		if ($Attribute -in $undefAttributes) { return $script:msg.SettingUndefined }
		return $script:msg.SettingDefault
	}
	$text = $parts[1].Trim()
	$statement = Get-UserSettingAssignment -Attribute $Attribute -Line $matchedLines[0]
	if (($null -ne $statement) -and (Test-UserSettingValueAst -Value $statement.Right)) {
		# 値が式として書かれている行は、代入する値の部分だけを取り出す(行末のコメントは、値に含めない)
		# * 式として解釈できない値(以前の設定画面が引用符なしで書き出したパスなど)は、#より後ろも入力された値の一部なので、対象にしない
		$text = $statement.Right.Extent.Text
		$value = $statement.Right
		if ($value -is [System.Management.Automation.Language.CommandExpressionAst]) { $value = $value.Expression }
		# 引用符で囲まれた文字列(変数を展開しないもの)は、引用符を外した中身を表示する
		# * ただし、中身をそのまま保存すると変数や式として書き出される文字列は、値が変わらないように、引用符ごと表示する
		if (($value -is [System.Management.Automation.Language.StringConstantExpressionAst]) -and ($value.StringConstantType -in [System.Management.Automation.Language.StringConstantType]::SingleQuoted, [System.Management.Automation.Language.StringConstantType]::DoubleQuoted)) {
			if (($value.Value -notmatch '[\r\n]') -and !(Test-UserSettingExpression -Attribute $Attribute -Text $value.Value)) { $text = $value.Value }
		}
	} elseif (($text.Length -ge 2) -and $text.StartsWith("'") -and $text.EndsWith("'")) {
		# それ以外の行は、従来どおり、外側の単一引用符を1組だけ外し、文字列中の''を'に戻す
		$text = $text.Substring(1, $text.Length - 2).Replace("''", "'")
	}
	if ($Attribute -eq '$script:preferredLanguage') {
		$text = switch ($text) {
			'ja-JP' { '日本語' }
			'en-US' { 'English' }
			default { $script:msg.SettingDefault }
		}
	}
	# サポートをやめたytdl-patchedは、代わりに使うyt-dlpとして表示する(保存すると、設定ファイルも書き換わる)
	if (($Attribute -eq '$script:preferredYoutubedl') -and ($text -eq 'ytdl-patched')) { $text = 'yt-dlp' }
	switch ($text) {
		'$true' { $text = $script:msg.SettingTrue }
		'$false' { $text = $script:msg.SettingFalse }
	}
	return $text
}

#----------------------------------------------------------------------
# user_setting.ps1の1行を、設定項目への代入文として解釈
#----------------------------------------------------------------------
function Get-UserSettingAssignment {
	<#
		.SYNOPSIS
			user_setting.ps1の1行を解釈して、設定項目への代入文を返します。

		.DESCRIPTION
			行が、文法の誤りなく解釈でき、指定した設定項目への代入文(変数名 = 値)が1つだけのときに、その代入文を返します。
			行末にコメントがあっても構いません。それ以外の行($null、文法の誤りがある行、複数の文がある行、
			ほかの変数への代入、+=などの代入)は、$nullを返します。

		.PARAMETER Attribute
			設定項目の変数名を指定します。例: $script:downloadBaseDir

		.PARAMETER Line
			解釈する1行を指定します。

		.OUTPUTS
			[System.Management.Automation.Language.AssignmentStatementAst]
			代入文。代入する値は、Rightで参照できます。該当しない行は$null。

		.EXAMPLE
			(Get-UserSettingAssignment -Attribute '$script:loopIntervalMin' -Line '$script:loopIntervalMin = 60 # 1時間').Right.Extent.Text
	#>
	[OutputType([System.Management.Automation.Language.AssignmentStatementAst])]
	Param (
		[Parameter(Mandatory = $true)][String]$Attribute,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$Line
	)
	if ([String]::IsNullOrWhiteSpace($Line)) { return $null }
	$tokens = $null
	$parseErrors = $null
	$ast = [System.Management.Automation.Language.Parser]::ParseInput($Line, [Ref]$tokens, [Ref]$parseErrors)
	if ($parseErrors.Count -ne 0) { return $null }
	if (($null -eq $ast.EndBlock) -or ($ast.EndBlock.Statements.Count -ne 1)) { return $null }
	$statement = $ast.EndBlock.Statements[0]
	if ($statement -isnot [System.Management.Automation.Language.AssignmentStatementAst]) { return $null }
	if (($statement.Operator -ne [System.Management.Automation.Language.TokenKind]::Equals) -or ($statement.Left.Extent.Text -ne $Attribute)) { return $null }
	return $statement
}

#----------------------------------------------------------------------
# 代入する値が、PowerShellの式やコマンドの呼び出しとして書かれているかの判定
#----------------------------------------------------------------------
function Test-UserSettingValueAst {
	<#
		.SYNOPSIS
			代入文の値が、PowerShellの式(変数、式、コマンドレットの呼び出しなど)として書かれているかを返します。

		.DESCRIPTION
			式(変数、文字列、数値、()、@()、{}、演算など)と、if・switch・tryの文は、式として扱います。
			コマンドの呼び出しとして解釈される値は、&や.による呼び出しか、「動詞-名詞」の形の名前を持つ、
			実在するコマンドレット・関数の呼び出しのときだけ、式として扱います。
			PowerShellは、式でない文字の並びを、コマンドの名前と引数として解釈するためです
			(\\nas\video$\TVerも、文法上はコマンドの呼び出しになります)。

		.PARAMETER Value
			代入する値(代入文のRight)を指定します。

		.OUTPUTS
			[Boolean]
			式として書かれていれば$true、それ以外は$false。
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)][AllowNull()][System.Management.Automation.Language.Ast]$Value)
	if ($null -eq $Value) { return $false }
	# 代入する値の、先頭の要素で判定する(パイプラインのときは、最初の要素)
	if ($Value -is [System.Management.Automation.Language.PipelineAst]) { $Value = $Value.PipelineElements[0] }
	# 式(変数、文字列、()、@()、{}、演算など)と、if・switch・tryの文は、式として扱う
	if ($Value -is [System.Management.Automation.Language.CommandExpressionAst]) { return $true }
	if (($Value -is [System.Management.Automation.Language.IfStatementAst]) -or ($Value -is [System.Management.Automation.Language.SwitchStatementAst]) -or ($Value -is [System.Management.Automation.Language.TryStatementAst])) { return $true }
	if ($Value -isnot [System.Management.Automation.Language.CommandAst]) { return $false }
	# コマンドの呼び出しとして解釈される値
	# * PowerShellは、式でない文字の並びを、コマンドの名前と引数として解釈する(\\nas\video$\TVerも、文法上はコマンドの呼び出しになる)
	#   このため、&や.で呼び出しているか、実在するコマンドレット・関数の呼び出しのときだけを、式として扱う
	if ($Value.InvocationOperator -in [System.Management.Automation.Language.TokenKind]::Ampersand, [System.Management.Automation.Language.TokenKind]::Dot) { return $true }
	$commandName = $Value.GetCommandName()
	if (($null -eq $commandName) -or ($commandName -notmatch '^[A-Za-z]+-[A-Za-z0-9]+$')) { return $false }
	return (@(Get-Command -Name $commandName -CommandType Cmdlet, Function -ErrorAction SilentlyContinue).Count -ne 0)
}

#----------------------------------------------------------------------
# 画面の入力が、PowerShellの式として書かれているかの判定
#----------------------------------------------------------------------
function Test-UserSettingExpression {
	<#
		.SYNOPSIS
			設定画面の入力が、PowerShellの式(変数、式、コマンドレットの呼び出しなど)として書かれているかを返します。

		.DESCRIPTION
			$・{・}のいずれかを含み、`変数名 = 入力`の行が、PowerShellの1つの代入文として、文法の誤りなく解釈できる入力を、
			式として扱います。
			ただし、コマンドの呼び出しとして解釈される入力は、&や.による呼び出しか、「動詞-名詞」の形の名前を持つ、
			実在するコマンドレット・関数の呼び出しのときだけ、式として扱います。
			このため、$・{・}を含んでいても、パス(\\nas\video$\TVer)、URL(http://user:pa$$word@proxy:8080)、
			オプション(--exec "touch {}")などは、式ではなく文字列として扱います。

		.PARAMETER Attribute
			設定項目の変数名を指定します。例: $script:downloadBaseDir

		.PARAMETER Text
			画面に入力されている文字列を指定します。

		.OUTPUTS
			[Boolean]
			式として書かれていれば$true、文字列として扱う場合は$false。

		.EXAMPLE
			Test-UserSettingExpression -Attribute '$script:downloadWorkDir' -Text '$env:TEMP'
	#>
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $true)][String]$Attribute,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$Text
	)
	if ([String]::IsNullOrEmpty($Text) -or ($Text -notmatch '[${}]')) { return $false }
	# 書き出す行そのものを解釈して、文法の誤りがなく、設定項目への代入文が1つだけであることを確かめる
	$statement = Get-UserSettingAssignment -Attribute $Attribute -Line ('{0} = {1}' -f $Attribute, $Text)
	if ($null -eq $statement) { return $false }
	return (Test-UserSettingValueAst -Value $statement.Right)
}

#----------------------------------------------------------------------
# 画面の入力を、user_setting.ps1の1行に変換
#----------------------------------------------------------------------
function ConvertTo-UserSettingLine {
	<#
		.SYNOPSIS
			設定画面の入力から、user_setting.ps1に書き込む1行を作ります。

		.DESCRIPTION
			入力が空、「デフォルト値」、「未設定」のときは、行を作りません($nullを返します)。
			「する」「しない」は$true・$falseに、言語は「日本語」「English」からja-JP・en-USに変換します。
			数値の設定項目に入力した数値と、PowerShellの式として書いた値(変数や式。Test-UserSettingExpressionで判定)は、
			そのまま書き出し、それ以外は、単一引用符で囲んで書き出します。
			単一引用符で囲む値に含まれる'(PowerShellが単一引用符として扱う、ほかの引用符の文字を含む)は、2つ重ねてエスケープします。

		.NOTES
			$・{・}を含んでいても、式として解釈できない値(パス、URL、オプションなど)は、文字列として書き出します。
			また、文字列の設定項目(ディレクトリ、TVerのIDなど)は、数字だけの値でも、文字列として書き出します。
			どちらも、そのまま書き出すと、user_setting.ps1が読み込めなくなったり、値が変わったりするためです。

			ExistingContentを指定すると、$・{・}を含まない式([Environment]::GetFolderPath('MyVideos')、5 * 1024など)が
			書かれている項目は、画面の文字列が読み込んだときのまま(=式そのまま)であれば、式として書き出します。
			$・{・}を含まない入力は、式と文字列の区別がつかないため、画面で入力した内容は、これまでどおり文字列として書き出します。

		.PARAMETER Attribute
			設定項目の変数名を指定します。例: $script:downloadBaseDir

		.PARAMETER Text
			画面に入力されている文字列を指定します。

		.PARAMETER ExistingContent
			保存する前のuser_setting.ps1の各行を指定します。省略できます。

		.OUTPUTS
			[String]
			user_setting.ps1に書き込む1行。書き込まない場合は$null。

		.EXAMPLE
			ConvertTo-UserSettingLine -Attribute '$script:loopIntervalMin' -Text '60'

		.EXAMPLE
			ConvertTo-UserSettingLine -Attribute '$script:rateLimit' -Text '5 * 1024' -ExistingContent (Get-Content ./conf/user_setting.ps1)
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][String]$Attribute,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$Text,
		[Parameter(Mandatory = $false)][AllowNull()][AllowEmptyCollection()][AllowEmptyString()][String[]]$ExistingContent
	)
	# 言語設定はラベルから保存値に変える
	if ($Attribute -eq '$script:preferredLanguage') {
		$Text = switch ($Text) {
			'日本語' { 'ja-JP' }
			'English' { 'en-US' }
			default { '' }
		}
	}
	if ($Text -in '', $script:msg.SettingDefault, $script:msg.SettingUndefined) { return $null }
	if ($Text -eq $script:msg.SettingTrue) { return ('{0} = $true' -f $Attribute) }
	if ($Text -eq $script:msg.SettingFalse) { return ('{0} = $false' -f $Attribute) }
	# 数値の設定項目(system_setting.ps1の初期値が数値の項目)。数値の入力は、この項目のときだけ、数値として書き出す
	# * 文字列の設定項目まで数値として書き出すと、先頭の0が失われ、文字列としての処理(TrimEndなど)もエラーになる
	$numericAttributes = @(
		'$script:parallelDownloadFileNum', '$script:parallelDownloadNumPerFile', '$script:ytdlTimeoutSec',
		'$script:minDownloadWorkDirCapacity', '$script:minDownloadBaseDirCapacity', '$script:loopIntervalMin', '$script:execLogRetentionDays', '$script:trashRetentionDays',
		'$script:multithreadNum', '$script:rateLimit', '$script:timeoutSec',
		'$script:guiMaxExecLogLines', '$script:histRetentionPeriod', '$script:fileNameLengthMax'
	)
	$number = 0
	if (($Attribute -in $numericAttributes) -and [Int]::TryParse($Text, [Ref]$number)) { return ('{0} = {1}' -f $Attribute, $Text) }
	# 式として書かれた値(変数や式)は、そのまま書き出す
	if (Test-UserSettingExpression -Attribute $Attribute -Text $Text) { return ('{0} = {1}' -f $Attribute, $Text) }
	# 既存の行に書かれている式を、画面がそのまま表示していて、変更されていなければ、式のまま書き出す
	# * $・{・}を含まない式([Environment]::GetFolderPath('MyVideos')など)は、入力だけでは文字列と区別がつかない
	#   文字列として書き出すと、式が実行されなくなって値が変わるため、既存の行と突き合わせて判定する
	$existingLines = @(@(if ($null -ne $ExistingContent) { $ExistingContent }) -match ('^{0}' -f [RegEx]::Escape($Attribute)))
	if ($existingLines.Count -ne 0) {
		$statement = Get-UserSettingAssignment -Attribute $Attribute -Line $existingLines[0]
		if (($null -ne $statement) -and (Test-UserSettingValueAst -Value $statement.Right) -and ($Text -ceq $statement.Right.Extent.Text) -and ($Text -ceq (ConvertTo-SettingDisplayText -Attribute $Attribute -Content $ExistingContent))) {
			$value = $statement.Right
			if ($value -is [System.Management.Automation.Language.CommandExpressionAst]) { $value = $value.Expression }
			# 文字列の設定項目に書かれた数値だけの値は、以前の設定画面が引用符なしで書き出したものなので、文字列に直す(式として残さない)
			$isNumber = ($value -is [System.Management.Automation.Language.ConstantExpressionAst]) -and ($value -isnot [System.Management.Automation.Language.StringConstantExpressionAst])
			if (($Attribute -in $numericAttributes) -or !$isNumber) { return ('{0} = {1}' -f $Attribute, $Text) }
		}
	}
	# 文字列中の'は、''にエスケープして書き出す
	# * PowerShellは、U+2018・U+2019・U+201A・U+201Bの引用符も、単一引用符として扱うため、同じようにエスケープする
	return ('{0} = ''{1}''' -f $Attribute, [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($Text))
}

#----------------------------------------------------------------------
# 自動生成の区間を差し替えた、user_setting.ps1の内容を作成
#----------------------------------------------------------------------
function Merge-UserSettingContent {
	<#
		.SYNOPSIS
			既存のuser_setting.ps1の、自動生成の区間だけを差し替えた内容を返します。

		.DESCRIPTION
			既存の内容から、自動生成の区間(開始・終了のマーカーの行を含む)を、新しい行に差し替えます。
			区間の前後に、ユーザーが書いた行があれば、そのまま残します。
			既存の内容が空なら、開始マーカー、新しい行、終了マーカーだけを返します。

		.PARAMETER ExistingContent
			既存のuser_setting.ps1の各行を指定します。

		.PARAMETER GeneratedLines
			自動生成の区間に入れる行(マーカーを除く)を指定します。

		.OUTPUTS
			[String[]]
			新しいuser_setting.ps1の各行。

		.NOTES
			既存の内容に、開始マーカーが無ければ、区間の前の行は無く、終了マーカーが無ければ、既存の全行を区間の後ろに残します。
			マーカーが複数ある場合は、最初に見つかったものを区間として扱います。
	#>
	[OutputType([String[]])]
	Param (
		[Parameter(Mandatory = $false)][AllowNull()][AllowEmptyCollection()][AllowEmptyString()][String[]]$ExistingContent = @(),
		[Parameter(Mandatory = $false)][AllowNull()][AllowEmptyCollection()][AllowEmptyString()][String[]]$GeneratedLines = @()
	)
	$startSegment = '##Start Setting Generated from GUI'
	$endSegment = '##End Setting Generated from GUI'
	# * $nullを@()で包むと要素が1つ($null)の配列になり、if式の結果は配列が展開されてしまうため、@()でif式ごと包む
	$existing = @(if ($null -ne $ExistingContent) { $ExistingContent })
	$generated = @(if ($null -ne $GeneratedLines) { $GeneratedLines })
	$total = $existing.Count
	$headLineNum = 0
	$tailLineNum = $total
	if ($total -ne 0) {
		for ($i = 0 ; $i -lt $total ; $i++) { if ($existing[$i] -match $startSegment) { $headLineNum = $i + 1 ; break } }
		for ($i = 0 ; $i -lt $total ; $i++) { if ($existing[$i] -match $endSegment) { $tailLineNum = $total - ($i + 1) ; break } }
	}
	$newSetting = @()
	# 自動生成の開始位置が2行目以降の場合にだけ、自動生成より前の部分がある
	if ($headLineNum -ge 2) { $newSetting += $existing[0..($headLineNum - 2)] }
	$newSetting += $startSegment
	$newSetting += $generated
	$newSetting += $endSegment
	# 自動生成より後の部分
	if (($total -ne 0) -and ($tailLineNum -gt 0)) { $newSetting += $existing[($total - $tailLineNum)..($total - 1)] }
	return $newSetting
}

#----------------------------------------------------------------------
# 自動生成の区間より後ろに、手で書かれた項目
#----------------------------------------------------------------------
function Get-UserSettingOverride {
	<#
		.SYNOPSIS
			user_setting.ps1の、自動生成の区間より後ろで、値を入れている変数と、その行番号を返します。

		.DESCRIPTION
			設定ファイルは上から順に実行されるので、後ろの行に書かれた値が、画面で保存した値より優先されます。
			ifなどの中に書かれた行も含みます。コメントの行は含みません。
			終了マーカーがなければ、保存しても既存の行はすべて区間の後ろに残るので、全体を対象にします。

		.PARAMETER Content
			user_setting.ps1の各行を指定します。

		.OUTPUTS
			[Hashtable]
			変数名($script:を除いたもの)をキー、行番号を値とするハッシュテーブル。同じ変数が複数あれば、最後の行番号。

		.EXAMPLE
			(Get-UserSettingOverride -Content (Get-Content ./conf/user_setting.ps1))['loopIntervalMin']
	#>
	[OutputType([Hashtable])]
	Param ([Parameter(Mandatory = $true)][AllowNull()][AllowEmptyCollection()][AllowEmptyString()][String[]]$Content)
	$result = @{}
	$lines = @(if ($null -ne $Content) { $Content })
	$endLine = 0
	for ($i = 0 ; $i -lt $lines.Count ; $i++) { if ($lines[$i] -match '##End Setting Generated from GUI') { $endLine = $i + 1 ; break } }
	$ast = [System.Management.Automation.Language.Parser]::ParseInput(($lines -join "`n"), [Ref]$null, [Ref]$null)
	foreach ($statement in $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true)) {
		$line = $statement.Extent.StartLineNumber
		if (($line -gt $endLine) -and ($statement.Left.Extent.Text -match '^(?:\[[^\]]+\]\s*)?\$(?:script:)?(\w+)$')) { $result[$Matches[1]] = [Math]::Max($line, [Int]$result[$Matches[1]]) }
	}
	return $result
}

#----------------------------------------------------------------------
# 動作停止スケジュールの設定行の作成
#----------------------------------------------------------------------
function ConvertTo-StopScheduleLine {
	<#
		.SYNOPSIS
			曜日ごとの停止時間から、user_setting.ps1に書き込む動作停止スケジュールの行を作ります。

		.PARAMETER StopHours
			曜日をキー、停止する時間(0～23)の配列を値とするハッシュテーブルを指定します。

		.PARAMETER Days
			曜日の並び(Mon、Tue、…)を指定します。この順に書き出します。

		.OUTPUTS
			[String[]]
			$script:stopSchedule = @{ ～ } の各行。

		.EXAMPLE
			ConvertTo-StopScheduleLine -StopHours @{ Mon = @(1, 2) } -Days @('Mon', 'Tue')
	#>
	[OutputType([String[]])]
	Param (
		[Parameter(Mandatory = $true)][Hashtable]$StopHours,
		[Parameter(Mandatory = $true)][String[]]$Days
	)
	$stopSetting = @('$script:stopSchedule = @{')
	foreach ($day in $Days) {
		$hoursOfDay = if ($StopHours.ContainsKey($day)) { @($StopHours[$day]) } else { @() }
		$stopSetting += ("`t'{0}' = @({1})" -f $day, ($hoursOfDay -join ', '))
	}
	$stopSetting += '}'
	return $stopSetting
}

#----------------------------------------------------------------------
# 動作停止スケジュールの設定の読み取り
#----------------------------------------------------------------------
function Get-StopScheduleFromSetting {
	<#
		.SYNOPSIS
			user_setting.ps1の動作停止スケジュールから、曜日ごとの停止時間を読み取ります。

		.PARAMETER Content
			user_setting.ps1の各行を指定します。

		.PARAMETER Days
			読み取る曜日(Mon、Tue、…)を指定します。

		.OUTPUTS
			[Hashtable]
			曜日をキー、停止する時間(整数)の配列を値とするハッシュテーブル。設定がない曜日はキーを持ちません。
			読み取り中に解釈できない値があれば、そこまでに読み取れた分を返します。

		.EXAMPLE
			Get-StopScheduleFromSetting -Content (Get-Content ./conf/user_setting.ps1) -Days @('Mon', 'Tue')
	#>
	[OutputType([Hashtable])]
	Param (
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyCollection()][AllowEmptyString()][String[]]$Content,
		[Parameter(Mandatory = $true)][String[]]$Days
	)
	$result = @{}
	try {
		$lines = @(if ($null -ne $Content) { $Content })
		$stopDetail = [RegEx]::Match(($lines -join "`n"), '\$script:stopSchedule\s*=\s*@\{([^}]*)\}')
		if (!$stopDetail.Success) { return $result }
		$stopString = $stopDetail.Groups[1].Value
		foreach ($day in $Days) {
			if ($stopString -match "'$day'\s*=\s*@\(([^)]*)\)") {
				$hoursOfDay = @($matches[1].Split(',').Trim().Where({ $_ }).ForEach({ [Int]$_ }))
				if ($hoursOfDay.Count -ne 0) { $result[$day] = $hoursOfDay }
			}
		}
	} catch { return $result }
	return $result
}
