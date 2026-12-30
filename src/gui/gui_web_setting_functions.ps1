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
			Attributes(項目の名前。Get-UserSettingAttributeの値)、Options(選択肢を持つ項目と、その選択肢)、
			Presets(入力例のボタンを持つ項目と、ボタンのラベルのキー・入力する値)、
			FolderItems(フォルダを選ぶボタンを付ける項目)、SecretItems(値を伏せて表示する項目)、Days(動作停止スケジュールの曜日)、
			LegacyOnly(これまでのGUIだけが使う項目。ブラウザー版の設定画面には出さず、設定ファイルの行は残す)。

		.NOTES
			WPF版の設定画面(gui_setting.ps1)と同じ内容です。項目の並び・見出し・説明は、WPF版のXAMLから読み取るので、
			ここには持ちません。WPF版とずれていないことは、テスト(gui_web_functions.Tests.ps1)で確かめています。
			設定項目を増やすときは、Get-UserSettingAttribute(user_setting_functions.ps1)に追加してください。
	#>
	[OutputType([Hashtable])]
	Param ()
	return @{
		Attributes  = @(Get-UserSettingAttribute)
		# ここに無い選択式の項目は、「する」「しない」から選ぶ
		Options     = @{
			updateChannel        = @('release', 'prerelease', 'master', 'beta', 'dev')
			videoContainerFormat = @('mp4', 'ts')
			moveConflictAction   = @('Overwrite', 'Skip', 'Rename')
			windowShowStyle      = @('Minimized', 'Hidden', 'Normal', 'Maximized')
			preferredYoutubedl   = @('yt-dlp', 'yt-dlp-nightly')
			preferredLanguage    = @('日本語', 'English')
		}
		Presets     = @{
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
		FolderItems = @('downloadBaseDir', 'downloadWorkDir', 'saveBaseDir')
		SecretItems = @('myPlatformUID', 'myPlatformToken', 'myMemberSID')
		Days        = @('Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun')
		# GUIの更新間隔は、これまでのGUI(gui_main.ps1)の画面の更新にだけ使う。ブラウザー版は、決まった間隔で動く
		LegacyOnly  = @('guiRefreshIntervalMs')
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
			設定項目の変数名。例: $script:loopCycle

		.PARAMETER Content
			system_setting.ps1の各行。

		.OUTPUTS
			[String]
			既定値の、表示用の文字列(前後の空白は除く)。読み取れなければ$null。

		.EXAMPLE
			Get-WebSettingDefaultText -Attribute '$script:loopCycle' -Content (Get-Content ../conf/system_setting.ps1)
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
# 設定画面の構成と、現在の設定
#----------------------------------------------------------------------
function Get-WebSettingSchema {
	<#
		.SYNOPSIS
			設定画面に表示する項目の一覧と、user_setting.ps1に書かれている現在の値を返します。

		.DESCRIPTION
			項目の並び・分類(タブ)・見出し・説明は、WPF版の設定画面のXAML(TVerRecSetting.xaml)から読み取ります。
			これまでのGUIだけが使う項目(Get-WebSettingDefinitionのLegacyOnly)は、返しません。
			値の読み取りは、WPF版と同じ関数(ConvertTo-SettingDisplayText)を使います。
			未設定の項目は、値を空にし、入力欄に薄く表示する文言(「デフォルト値」「未設定」)をplaceholderで返します。
			未設定のときに使われる値(system_setting.ps1の既定値)は、defaultTextで返します(既定値のない項目は$null)。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			tabs、items、days、schedule、file、overrides(設定ファイルの後ろの行にも書かれている項目の、名前・見出し・行番号)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$definition = Get-WebSettingDefinition
	$xaml = [Xml](Get-Content -LiteralPath (Join-Path $script:xamlDir 'TVerRecSetting.xaml') -Raw -Encoding UTF8)
	$userSettings = @(if (Test-Path -LiteralPath $script:webUserSettingFile) { Get-Content -LiteralPath $script:webUserSettingFile -Encoding UTF8 })
	$systemSettingFile = Join-Path $script:confDir 'system_setting.ps1'
	$systemSettings = @(if (Test-Path -LiteralPath $systemSettingFile) { Get-Content -LiteralPath $systemSettingFile -Encoding UTF8 })
	$messageKeys = @($script:msg.PSObject.Properties.Name)
	$trueFalseOptions = @($script:msg.SettingTrue, $script:msg.SettingFalse)
	$items = [System.Collections.Generic.List[Object]]::new()
	$header = ''
	# XAMLを上から順にたどる。項目の見出し(Expander)は、対応する入力欄のすぐ前に書かれている
	foreach ($node in $xaml.SelectNodes('//*[@Name]')) {
		$name = $node.GetAttribute('Name')
		switch ($node.LocalName) {
			'Expander' { if ($name -like '*Header') { $header = $name } }
			{ $_ -in 'TextBox', 'ComboBox' } {
				if (($name -notin $definition.Attributes) -or ($name -in $definition.LegacyOnly)) { break }
				$attribute = '$script:{0}' -f $name
				# 分類(タブ)の中に無い項目は、基本的な設定として、分類を空にする
				$tabNode = $node.SelectSingleNode("ancestor::*[local-name()='TabItem']")
				$tab = if ($null -ne $tabNode) { $tabNode.GetAttribute('Name') } else { '' }
				# XAMLのName属性とメッセージのキーは、大文字小文字が異なるものがある
				$labelKey = @($messageKeys.Where({ $_ -eq $header }))
				$descKey = @($messageKeys.Where({ $header -and ($_ -eq ($header -replace 'Header$', 'Text')) }))
				$placeholder = ConvertTo-SettingDisplayText -Attribute $attribute -Content @()
				$value = ConvertTo-SettingDisplayText -Attribute $attribute -Content $userSettings
				$items.Add([Ordered]@{
						name        = $name
						tab         = $tab
						kind        = if ($node.LocalName -eq 'ComboBox') { 'combo' } else { 'text' }
						label       = if ($labelKey.Count -gt 0) { [String]$script:msg.($labelKey[0]) } else { $name }
						desc        = if ($descKey.Count -gt 0) { [String]$script:msg.($descKey[0]) } else { '' }
						options     = @(if ($node.LocalName -ne 'ComboBox') { } elseif ($definition.Options.ContainsKey($name)) { $definition.Options[$name] } else { $trueFalseOptions })
						presets     = @(if ($definition.Presets.ContainsKey($name)) { $definition.Presets[$name].ForEach({ @{ label = [String]$script:msg.($_.Label) ; value = $_.Value } }) })
						folder      = [Boolean]($name -in $definition.FolderItems)
						secret      = [Boolean]($name -in $definition.SecretItems)
						placeholder = $placeholder
						# 未設定のときに使われる値。既定値のない項目(「未設定」と表示する項目)は$null
						defaultText = if ($placeholder -eq $script:msg.SettingDefault) { Get-WebSettingDefaultText -Attribute $attribute -Content $systemSettings } else { $null }
						value       = if ($value -eq $placeholder) { '' } else { $value }
					})
				$header = ''
			}
		}
	}
	$tabs = @(foreach ($node in $xaml.SelectNodes("//*[local-name()='TabItem']")) {
			$tabName = $node.GetAttribute('Name')
			$tabKey = @($messageKeys.Where({ $_ -eq $tabName }))
			[Ordered]@{ name = $tabName ; label = if ($tabKey.Count -gt 0) { [String]$script:msg.($tabKey[0]) } else { $tabName } }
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
		items     = @($items)
		days      = $definition.Days
		schedule  = $schedule
		file      = $script:webUserSettingFile
		overrides = $overrides
	}
}

#----------------------------------------------------------------------
# 設定ファイルの、自動生成の区間の中の行
#----------------------------------------------------------------------
function Get-WebGeneratedSettingContent {
	<#
		.SYNOPSIS
			user_setting.ps1の、自動生成の区間の中の行(保存のときに差し替えられる行)を返します。

		.DESCRIPTION
			区間の決め方は、保存のときに使うMerge-UserSettingContentと同じです(開始・終了とも、最初に見つかった印の行。
			開始の行が無ければ、先頭から)。終了の行が無ければ、既存の行はすべて残るので、何も返しません。

		.PARAMETER Content
			user_setting.ps1の各行。

		.OUTPUTS
			[String[]]
			区間の中の行(印の行は含まない)。
	#>
	[OutputType([String[]])]
	Param (
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyCollection()][AllowEmptyString()][String[]]$Content
	)
	$lines = @(if ($null -ne $Content) { $Content })
	$start = -1
	$end = -1
	for ($i = 0 ; $i -lt $lines.Count ; $i++) { if ($lines[$i] -match '##Start Setting Generated from GUI') { $start = $i ; break } }
	for ($i = 0 ; $i -lt $lines.Count ; $i++) { if ($lines[$i] -match '##End Setting Generated from GUI') { $end = $i ; break } }
	if (($end -lt 0) -or (($start + 1) -gt ($end - 1))) { return @() }
	return $lines[($start + 1)..($end - 1)]
}

#----------------------------------------------------------------------
# 設定の保存
#----------------------------------------------------------------------
function Save-WebUserSetting {
	<#
		.SYNOPSIS
			画面で入力された設定を、user_setting.ps1に保存します。

		.DESCRIPTION
			書き出す内容の組み立ては、WPF版と同じ関数(ConvertTo-UserSettingLine、ConvertTo-StopScheduleLine、
			Merge-UserSettingContent)を使います。自動生成の区間の外に書かれた行や、手で書かれた式は、そのまま残ります。
			画面に出さない項目(Get-WebSettingDefinitionのLegacyOnly)は、値が送られてこないので、設定ファイルの自動生成の区間に書かれている行を残します。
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
	$existingContent = @(if (Test-Path -LiteralPath $script:webUserSettingFile) { Get-Content -LiteralPath $script:webUserSettingFile -Encoding UTF8 })
	$replacedContent = @(Get-WebGeneratedSettingContent -Content $existingContent)
	$generatedLines = @()
	foreach ($name in $definition.Attributes) {
		$attribute = '$script:{0}' -f $name
		$sourceContent = $existingContent
		if ($Values.Contains($name)) { $text = [String]$Values[$name] }
		elseif ($name -in $definition.LegacyOnly) {
			# 画面に出さない項目は、自動生成の区間に書かれている値を、そのまま書き出す(書かれていなければ、書き出さない)
			# * 区間の外の行は、保存しても残るので、読まない(区間の中に書き出すと、後ろにある行が使われるため、実際に使われる値が変わることがある)
			$sourceContent = $replacedContent
			$text = ConvertTo-SettingDisplayText -Attribute $attribute -Content $sourceContent
			if ($text -eq (ConvertTo-SettingDisplayText -Attribute $attribute -Content @())) { continue }
		} else { continue }
		# 1つの項目は1行で書き出すので、改行を含む値は受け付けない
		if ($text -match '[\r\n]') { return $name }
		$line = ConvertTo-UserSettingLine -Attribute $attribute -Text $text -ExistingContent $sourceContent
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
		. (Join-Path $script:confDir 'system_setting.ps1')
		if (Test-Path -LiteralPath $script:webUserSettingFile) { . $script:webUserSettingFile }
		$devSettingFile = Join-Path $script:devDir 'dev_setting.ps1'
		if (Test-Path -LiteralPath $devSettingFile) { . $devSettingFile }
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
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '診断は確認だけを行い、設定やファイルを変更しない')]
	[OutputType([Void])]
	Param ()
	if ($null -ne $script:webDiagnosisJob) { return }
	$script:webDiagnosis = $null
	$script:webDiagnosisJob = Start-ThreadJob -Name 'diagnosis' -ArgumentList (Join-Path $script:scriptRoot 'diagnose.ps1') -ScriptBlock { & $args[0] 'object' }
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
	$data.report = @($script:webDiagnosis.Output.Report) -join "`n"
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
