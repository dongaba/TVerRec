###################################################################################
#
#		ソースコードの書き方のテスト
#
###################################################################################

# 字下げやかっこの位置は、PSScriptAnalyzer(.vscode/PSScriptAnalyzerSettings.psd1)で確認する。
# ここでは、PSScriptAnalyzerにない決まりを、構文解析で確認する。

BeforeAll {
	$rootDir = Convert-Path (Join-Path $PSScriptRoot '../..')
	$script:sources = foreach ($file in @(Get-ChildItem -LiteralPath (Join-Path $rootDir 'src') -Recurse -File -Filter '*.ps1') + @(Get-Item (Join-Path $rootDir 'conf/system_setting.ps1'))) {
		$tokens = $null
		$parseErrors = $null
		$ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$parseErrors)
		@{ Name = $file.Name ; Ast = $ast ; Errors = $parseErrors }
	}

	# 条件に合う部分を「ファイル名:行 内容」の形で返す
	function Find-StyleViolation {
		Param ([ScriptBlock]$Condition)
		foreach ($source in $script:sources) {
			foreach ($node in $source.Ast.FindAll($Condition, $true)) { '{0}:{1} {2}' -f $source.Name, $node.Extent.StartLineNumber, $node.Extent.Text }
		}
	}
}

Describe 'ソースコードの書き方' {
	It 'すべてのファイルを、PowerShellのスクリプトとして読めること' {
		$script:sources.Count | Should -BeGreaterThan 50
		@($script:sources.Where({ $_.Errors.Count -gt 0 }).ForEach({ $_.Name })) | Should -BeNullOrEmpty
	}

	It '引数の名前が、大文字で始まること' {
		Find-StyleViolation { ($args[0] -is [System.Management.Automation.Language.ParameterAst]) -and ($args[0].Name.VariablePath.UserPath -cmatch '^[a-z]') } | Should -BeNullOrEmpty
	}

	It '否定には、-notではなく!を使うこと' {
		Find-StyleViolation { ($args[0] -is [System.Management.Automation.Language.UnaryExpressionAst]) -and ($args[0].TokenKind -eq 'Not') } | Should -BeNullOrEmpty
	}

	It '結果を捨てるには、$nullへの代入や[Void]ではなく、Out-Nullを使うこと' {
		Find-StyleViolation {
			(($args[0] -is [System.Management.Automation.Language.AssignmentStatementAst]) -and ($args[0].Left.Extent.Text -eq '$null')) -or
			(($args[0] -is [System.Management.Automation.Language.ConvertExpressionAst]) -and ($args[0].Type.TypeName.Name -eq 'Void'))
		} | Should -BeNullOrEmpty
	}
}
