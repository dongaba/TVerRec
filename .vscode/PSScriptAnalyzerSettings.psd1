@{
	# Use Severity when you want to limit the generated diagnostic records to a
	# subset of: Error, Warning and Information.
	# Uncomment the following line if you only want Errors and Warnings but
	# not Information diagnostic records.
	Severity     = @('Error', 'Warning')

	# Use IncludeRules when you want to run only a subset of the default rule set.
	IncludeRules = @(
		'PSAvoidUsingConvertToSecureStringWithPlainText',
		'PSAvoidAssignmentToAutomaticVariable',
		'PSUseToExportFieldsInManifest',
		'PSMisleadingBacktick',
		'PSAvoidUsingCmdletAliases',
		'PSUseApprovedVerbs',
		'PSAvoidUsingPlainTextForPassword',
		'PSReservedCmdletChar',
		'PSReservedParams',
		'PSShouldProcess',
		'PSMissingModuleManifestField',
		'PSAvoidDefaultValueSwitchParameter',
		'PSUseDeclaredVarsMoreThanAssignments',
		'PSPossibleIncorrectComparisonWithNull',
		'PSAvoidDefaultValueForMandatoryParameter',
		'PSPossibleIncorrectUsageOfRedirectionOperator',
		'PSUseDeclaredVarsMoreThanAssigments',
		# 危険な書き方の確認
		'PSAvoidUsingInvokeExpression',
		'PSAvoidUsingEmptyCatchBlock',
		'PSAvoidUsingAllowUnencryptedAuthentication',
		'PSAvoidUsingBrokenHashAlgorithms',
		'PSAvoidUsingUsernameAndPasswordParams',
		'PSAvoidUsingComputerNameHardcoded',
		'PSUsePSCredentialType',
		# 書き方の確認(設定は、下のRules。引数の名前などは、test/functions/coding_style.Tests.ps1で確認する)
		'PSPlaceOpenBrace',
		'PSPlaceCloseBrace',
		'PSUseConsistentIndentation',
		'PSUseConsistentWhitespace',
		'PSAvoidTrailingWhitespace',
		'PSAvoidSemicolonsAsLineTerminators'
	)
	# Use ExcludeRules when you want to run most of the default set of rules except
	# for a few rules you wish to "exclude".  Note: if a rule is in both IncludeRules
	# and ExcludeRules, the rule will be excluded.
	ExcludeRules = @(
		'PSUseProcessBlockForPipelineCommand'
	)
	# 書き方の確認の設定(.vscode/settings.jsonの整形の設定に合わせる)
	Rules        = @{
		PSPlaceOpenBrace                    = @{ Enable = $true ; OnSameLine = $true ; NewLineAfter = $false ; IgnoreOneLineBlock = $true }
		PSPlaceCloseBrace                   = @{ Enable = $true ; NewLineAfter = $false ; IgnoreOneLineBlock = $true ; NoEmptyLineBefore = $false }
		PSUseConsistentIndentation          = @{ Enable = $true ; Kind = 'tab' ; PipelineIndentation = 'IncreaseIndentationForFirstPipeline' }
		PSUseConsistentWhitespace           = @{ Enable = $true ; CheckInnerBrace = $true ; CheckOpenBrace = $true ; CheckOpenParen = $true ; CheckOperator = $false ; CheckPipe = $true ; CheckSeparator = $true ; CheckParameter = $false }
		PSAvoidSemicolonsAsLineTerminators  = @{ Enable = $true }
	}
	# You can use the following entry to supply parameters to rules that take parameters.
	# For instance, the PSAvoidUsingCmdletAliases rule takes a whitelist for aliases you
	# want to allow.
	#Rules = @{
	#    Do not flag 'cd' alias.
	#    PSAvoidUsingCmdletAliases = @{Whitelist = @('cd')}

	#    Check if your script uses cmdlets that are compatible on PowerShell Core,
	#    version 6.0.0-alpha, on Linux.
	#    PSUseCompatibleCmdlets = @{Compatibility = @("core-6.0.0-alpha-linux")}
	#}
}
