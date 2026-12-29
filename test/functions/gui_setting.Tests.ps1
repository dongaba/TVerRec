Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$targetFile = Join-Path $script:repoRoot 'src/gui/gui_setting.ps1'
	Write-Host ('　テスト対象: {0}' -f $targetFile)
	$script:msg = (Get-Content -Path (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json).'ja-JP'
	. (Join-Path $script:repoRoot 'src/gui/user_setting_functions.ps1')
	# gui_setting.ps1は読み込むとGUI(WPF)を起動するスクリプトのため、dot-sourceせず、設定項目の一覧と、関数の定義だけを取り出して使う
	$tokens = $null ; $parseErrors = $null
	$ast = [System.Management.Automation.Language.Parser]::ParseFile($targetFile, [ref]$tokens, [ref]$parseErrors)
	foreach ($name in 'days', 'hours', 'settingAttributes') {
		$assignAst = $ast.Find({ param ($a) $a -is [System.Management.Automation.Language.AssignmentStatementAst] -and $a.Left.Extent.Text -eq ('${0}' -f $name) }, $false)
		if (-not $assignAst) { throw ('${0} の定義が見つかりません' -f $name) }
		Set-Variable -Name $name -Scope Script -Value (& ([ScriptBlock]::Create($assignAst.Right.Extent.Text)))
	}
	foreach ($name in 'Read-UserSetting', 'Save-UserSetting') {
		$funcAst = $ast.Find({ param ($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq $name }, $true)
		if (-not $funcAst) { throw ('{0} の定義が見つかりません' -f $name) }
		. ([ScriptBlock]::Create($funcAst.Extent.Text))
	}
	Write-Host ('　テスト対象の関数を読み込みました')

	# 設定画面の代わりのオブジェクト(名前ごとに、TextとIsCheckedを持つ入力欄を返す)
	$script:settingWindow = [PSCustomObject]@{}
	$script:settingWindow | Add-Member -MemberType ScriptMethod -Name FindName -Value {
		Param ($name)
		if (!$script:settingBoxes.ContainsKey($name)) { $script:settingBoxes[$name] = [PSCustomObject]@{ Text = '' ; IsChecked = $false } }
		return $script:settingBoxes[$name]
	}

	# user_setting.ps1を別の実行空間で読み込み、設定の値(TVerRecの実行時に有効になる値)を返す
	function script:Get-TestEffectiveSetting {
		Param ([String]$Path, [String[]]$Name)
		$powershell = [PowerShell]::Create()
		try {
			$null = $powershell.AddScript('Param ($path, $names) . $path ; $values = @{} ; foreach ($n in $names) { $values[$n] = Get-Variable -Name $n -ValueOnly } ; $values').AddArgument($Path).AddArgument($Name)
			$values = @($powershell.Invoke())[0]
			if ($powershell.HadErrors) { throw ('user_setting.ps1の読み込みでエラー: {0}' -f ($powershell.Streams.Error -join ' / ')) }
			return $values
		} finally { $powershell.Dispose() }
	}
}

#----------------------------------------------------------------------
# 設定画面での、user_setting.ps1の読み込みと保存
#----------------------------------------------------------------------
Describe '設定画面の読み込みと保存' {
	BeforeEach {
		$script:settingBoxes = @{}
		$script:userSettingFile = Join-Path $TestDrive 'user_setting.ps1'
		# 手で書き換えたuser_setting.ps1(二重引用符、行末のコメント、$・{・}を含まない式、自動生成の区間の外の行)
		@(
			'##Start Setting Generated from GUI',
			'$script:downloadBaseDir = "D:\TVer"	# ダウンロード先',
			'$script:downloadWorkDir = [System.IO.Path]::GetTempPath()',
			'$script:saveBaseDir = ''D:\Save1;E:\Save2'' # 移動先',
			'$script:loopCycle = 3600 # 1時間',
			'$script:rateLimit = 5 * 1024',
			'$script:detailedProgress = $true # 詳細に表示',
			'$script:myPlatformToken = ''$abc''',
			'$script:ytdlOption = "--exec ''touch {}''"',
			'$script:preferredLanguage = ''en-US'' # English',
			'##End Setting Generated from GUI',
			'# 自動生成の区間の外に、手で書いた行',
			'$script:histRetentionPeriod = 30 * 2 # 2か月',
			'$script:myMemberSID = "0123456789"'
		) | Set-Content -LiteralPath $script:userSettingFile -Encoding UTF8
		$script:settingNames = @('downloadBaseDir', 'downloadWorkDir', 'saveBaseDir', 'loopCycle', 'rateLimit', 'detailedProgress', 'myPlatformToken', 'ytdlOption', 'preferredLanguage', 'histRetentionPeriod', 'myMemberSID')
	}
	It '手で書き換えたuser_setting.ps1を読み込んで、何も変えずに保存しても、設定の値が変わらないこと' {
		# * gui_setting.ps1と同じStrictModeで確認する
		Set-StrictMode -Version Latest
		$before = Get-TestEffectiveSetting -Path $script:userSettingFile -Name $script:settingNames
		Read-UserSetting
		Save-UserSetting
		$after = Get-TestEffectiveSetting -Path $script:userSettingFile -Name $script:settingNames
		foreach ($name in $script:settingNames) {
			$after[$name] | Should -BeExactly $before[$name] -Because $name
			$after[$name] | Should -BeOfType $before[$name].GetType() -Because $name
		}
	}
	It '保存した自動生成の区間に、行末のコメントや、文字列になった式が残らないこと' {
		Set-StrictMode -Version Latest
		Read-UserSetting
		Save-UserSetting
		$saved = @(Get-Content -LiteralPath $script:userSettingFile -Encoding UTF8)
		$saved | Should -Contain '$script:downloadBaseDir = ''D:\TVer'''
		$saved | Should -Contain '$script:downloadWorkDir = [System.IO.Path]::GetTempPath()'
		$saved | Should -Contain '$script:saveBaseDir = ''D:\Save1;E:\Save2'''
		$saved | Should -Contain '$script:loopCycle = 3600'
		$saved | Should -Contain '$script:rateLimit = 5 * 1024'
		$saved | Should -Contain '$script:detailedProgress = $true'
		$saved | Should -Contain '$script:myPlatformToken = ''$abc'''
		$saved | Should -Contain '$script:ytdlOption = ''--exec ''''touch {}'''''''
		$saved | Should -Contain '$script:preferredLanguage = ''en-US'''
		$saved | Should -Contain '$script:histRetentionPeriod = 30 * 2'
		$saved | Should -Contain '$script:myMemberSID = ''0123456789'''
	}
	It '自動生成の区間の外に書いた行は、そのまま残ること' {
		Set-StrictMode -Version Latest
		Read-UserSetting
		Save-UserSetting
		$saved = @(Get-Content -LiteralPath $script:userSettingFile -Encoding UTF8)
		$endIndex = [Array]::IndexOf($saved, '##End Setting Generated from GUI')
		$endIndex | Should -BeGreaterThan 0
		$saved[($endIndex + 1)..($saved.Count - 1)] | Should -Be @('# 自動生成の区間の外に、手で書いた行', '$script:histRetentionPeriod = 30 * 2 # 2か月', '$script:myMemberSID = "0123456789"')
	}
	It '読み込みと保存を繰り返しても、内容が変わらないこと' {
		Set-StrictMode -Version Latest
		Read-UserSetting
		Save-UserSetting
		$first = Get-Content -LiteralPath $script:userSettingFile -Encoding UTF8 -Raw
		$script:settingBoxes = @{}
		Read-UserSetting
		Save-UserSetting
		Get-Content -LiteralPath $script:userSettingFile -Encoding UTF8 -Raw | Should -BeExactly $first
	}
}
