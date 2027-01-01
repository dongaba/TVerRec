# setting_migration_functions.ps1 の関数のテスト(古い設定項目の引き継ぎ)

BeforeAll {
	Set-StrictMode -Version Latest
	. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'src/functions/setting_migration_functions.ps1')
}

Describe 'ConvertTo-LoopIntervalSetting' {
	It '<Case>: 分に書き換えること' -ForEach @(
		@{ Case = '数字' ; Text = '$script:loopCycle = 3600' ; Expected = '$script:loopIntervalMin = 60' }
		@{ Case = '1分未満の端数は切り上げる' ; Text = '$script:loopCycle = 250' ; Expected = '$script:loopIntervalMin = 5' }
		@{ Case = '待たない設定' ; Text = '$script:loopCycle = 0' ; Expected = '$script:loopIntervalMin = 0' }
		@{ Case = '引用符で囲んだ数字' ; Text = '$script:loopCycle = ''7200''' ; Expected = '$script:loopIntervalMin = 120' }
		@{ Case = 'コメントとほかの行は変えない' ; Text = "# `$script:loopCycle = 5`r`n`$script:loopCycle = 7200 # メモ`r`n`$script:timeoutSec = 7`r`n" ; Expected = "# `$script:loopCycle = 5`r`n`$script:loopIntervalMin = 120 # メモ`r`n`$script:timeoutSec = 7`r`n" }
		@{ Case = '条件の中の行と、複数の行' ; Text = "`$script:loopCycle = 3600`nif (`$IsMacOS) { `$script:loopCycle = 1800 }" ; Expected = "`$script:loopIntervalMin = 60`nif (`$IsMacOS) { `$script:loopIntervalMin = 30 }" }
	) { ConvertTo-LoopIntervalSetting -Text $Text | Should -BeExactly $Expected }

	It '式(<Value>)は、分になる式に書き換えること' -ForEach @(
		@{ Value = '60 * 60 * 2' ; Expected = 120 }
		@{ Value = '(30 * 60)' ; Expected = 30 }
		@{ Value = '$(if ($true) { 1800 } else { 3600 })' ; Expected = 30 }
		@{ Value = 'if ($true) { 90 } else { 3600 }' ; Expected = 2 }
		@{ Value = '(1 + 1) * (60)' ; Expected = 2 }
	) {
		$result = ConvertTo-LoopIntervalSetting -Text ('$script:loopCycle = {0}' -f $Value)
		$result | Should -Not -Match 'loopCycle'
		& ([ScriptBlock]::Create(('{0} ; $script:loopIntervalMin' -f $result))) | Should -Be $Expected
	}

	It '<Case>: 書き換えないこと' -ForEach @(
		@{ Case = '空' ; Text = '' }
		@{ Case = 'コメントだけ' ; Text = '# $script:loopCycle = 7200' }
		@{ Case = '分の設定がすでにある' ; Text = "`$script:loopIntervalMin = 30`n`$script:loopCycle = 7200" }
		@{ Case = 'ほかの行でも使っている' ; Text = "`$script:loopCycle = 7200`n`$script:loopCycle += 60" }
		@{ Case = '文法の誤りがある' ; Text = "`$script:loopCycle = 7200`nif (" }
	) { ConvertTo-LoopIntervalSetting -Text $Text | Should -BeExactly $Text }
}

Describe 'Update-LoopInterval' {
	BeforeEach {
		$script:loopIntervalMin = 60
		$script:smFile = Join-Path $TestDrive 'user_setting.ps1'
	}
	AfterEach { Remove-Variable -Name loopCycle, loopIntervalMin -Scope Script -ErrorAction SilentlyContinue }
	It '<Case>: <Expected>分になること' -ForEach @(
		@{ Case = '秒の設定だけがある' ; Lines = @('$script:loopCycle = 7200') ; Expected = 120 }
		@{ Case = 'コメントにだけ、分の設定がある' ; Lines = @('# $script:loopIntervalMin = 10', '$script:loopCycle = 7200') ; Expected = 120 }
		@{ Case = '両方あれば、分の設定を使う' ; Lines = @('$script:loopIntervalMin = 60', '$script:loopCycle = 7200') ; Expected = 60 }
		@{ Case = 'どちらもない' ; Lines = @('$script:timeoutSec = 7') ; Expected = 60 }
	) {
		Set-Content -LiteralPath $script:smFile -Value $Lines -Encoding UTF8
		. $script:smFile
		Update-LoopInterval -SettingFile $script:smFile, (Join-Path $TestDrive 'missing.ps1')
		$script:loopIntervalMin | Should -Be $Expected
	}
}

#----------------------------------------------------------------------
# 廃止した設定の行をコメントにする
#----------------------------------------------------------------------
Describe 'ConvertTo-RemovedSettingComment' {
	It '廃止したGUIの設定の4行だけをコメントにし、改行コードと、もう一度実行したときの内容を変えないこと' {
		$text = "`$script:imgDir = 1`r`n`$script:b64Dir = 2`r`n`t`$script:xamlDir = 3`r`n`$script:iconBase64 = 4`r`n`$script:logoBase64 = 5`r`n"
		$expected = "`$script:imgDir = 1`r`n# `$script:b64Dir = 2`r`n`t# `$script:xamlDir = 3`r`n# `$script:iconBase64 = 4`r`n# `$script:logoBase64 = 5`r`n"
		ConvertTo-RemovedSettingComment -Text $text | Should -BeExactly $expected
		ConvertTo-RemovedSettingComment -Text $expected | Should -BeExactly $expected
	}
}
