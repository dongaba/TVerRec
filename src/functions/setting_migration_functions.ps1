###################################################################################
#
#		古い設定項目の引き継ぎ関数スクリプト
#
###################################################################################
<#
	.SYNOPSIS
		名前や単位を変えた設定項目を、古い書き方のuser_setting.ps1から引き継ぐための関数を定義します。

	.DESCRIPTION
		v4.0.0で、ループ処理の間隔を、秒で書く$script:loopCycleから、分で書く$script:loopIntervalMinに変えました。
		単位の違う値を取り違えないよう、名前も変えています。$script:loopCycleは、これからも秒として扱います。

	.NOTES
		このファイルは、tverrec_functions.ps1と、アップデート処理(update_tverrec.ps1)から読み込まれます。
		アップデート処理は、このファイルだけを読み込むので、ほかのファイルの関数やメッセージを使わないでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#----------------------------------------------------------------------
# 設定ファイルの内容の書き換え
#----------------------------------------------------------------------
function ConvertTo-LoopIntervalSetting {
	<#
		.SYNOPSIS
			user_setting.ps1の内容のうち、秒で書かれた$script:loopCycleを、分で書く$script:loopIntervalMinに書き換えて返します。

		.DESCRIPTION
			ifなどの中に書かれた行も書き換えます。値が数字だけなら、分に直した数字にし(1分未満の端数は切り上げ)、式なら、60で割る式にします。
			次の場合は、書き換えずに、元の内容をそのまま返します。
			- $script:loopCycleに値を入れる行がない(コメントの行は対象外)
			- $script:loopIntervalMinが、すでに書かれている
			- $script:loopCycleを、値を入れる以外にも使っている
			- 文法の誤りがある

		.PARAMETER Text
			user_setting.ps1の内容。

		.OUTPUTS
			[String]

		.EXAMPLE
			ConvertTo-LoopIntervalSetting -Text '$script:loopCycle = 3600'
			$script:loopIntervalMin = 60 を返す
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	$parseErrors = $null
	$ast = [System.Management.Automation.Language.Parser]::ParseInput($Text, [Ref]$null, [Ref]$parseErrors)
	if (@($parseErrors).Count -gt 0) { return $Text }
	$variables = @($ast.FindAll({ $args[0] -is [System.Management.Automation.Language.VariableExpressionAst] }, $true))
	if ($variables.Where({ $_.VariablePath.UserPath -in 'loopIntervalMin', 'script:loopIntervalMin' }).Count -gt 0) { return $Text }
	$assignments = @($ast.FindAll({
				($args[0] -is [System.Management.Automation.Language.AssignmentStatementAst]) -and ($args[0].Operator -eq [System.Management.Automation.Language.TokenKind]::Equals) -and
				($args[0].Left.Extent.Text -match '^(?:\[[^\]]+\]\s*)?\$(?:script:)?loopCycle$')
			}, $true))
	if (($assignments.Count -eq 0) -or ($variables.Where({ $_.VariablePath.UserPath -in 'loopCycle', 'script:loopCycle' }).Count -ne $assignments.Count)) { return $Text }
	# 後ろから書き換えると、前にある行の位置がずれない
	foreach ($assignment in ($assignments | Sort-Object -Property { $_.Extent.StartOffset } -Descending)) {
		$value = $assignment.Right.Extent.Text
		$seconds = 0
		$minutes = if ([Int]::TryParse($value.Trim('''"'), [Ref]$seconds)) { [String][Int][Math]::Ceiling($seconds / 60) } else { '[Math]::Ceiling({0} / 60)' -f $(if ($value -match '^\$?\(.*\)$|^\d+$') { $value } else { '$({0})' -f $value }) }
		$Text = '{0}$script:loopIntervalMin = {1}{2}' -f $Text.Substring(0, $assignment.Extent.StartOffset), $minutes, $Text.Substring($assignment.Extent.EndOffset)
	}
	return $Text
}

function ConvertTo-CurrentUserSetting {
	<#
		.SYNOPSIS
			user_setting.ps1の内容のうち、なくなったフォルダを読む行と、廃止した専用のウィンドウのGUIだけで使っていた行を、削除して返します。

		.DESCRIPTION
			system_setting.ps1をコピーして作ったuser_setting.ps1には、なくなったフォルダを読む行が残り、起動できなくなるためです。
			- v4.0.0でなくしたresources/b64、resources/xaml
			- v2.9.8でresourcesやdbに移したlib、img、list(今も使う設定なので、移す前の場所が書かれた行だけを削除します)

		.PARAMETER Text
			user_setting.ps1の内容。

		.OUTPUTS
			[String]

		.EXAMPLE
			ConvertTo-CurrentUserSetting -Text '$script:xamlDir = Convert-Path (Join-Path $scriptRoot ''../resources/xaml'')'
			空の文字列を返す
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	return $Text -replace '(?m)^[ \t]*\$script:(?:(?:b64Dir|xamlDir|iconBase64|logoBase64|wpfDir)[ \t]*=|(?:libDir|imgDir|listDir)[ \t]*=[ \t]*Convert-Path \(Join-Path \$scriptRoot ''\.\./(?:lib|img|list)''\)).*\n?', ''
}

#----------------------------------------------------------------------
# 読み込んだ設定の引き継ぎ
#----------------------------------------------------------------------
function Update-LoopInterval {
	<#
		.SYNOPSIS
			設定ファイルに古い$script:loopCycle(秒)だけが書かれていれば、その値を分に直して、$script:loopIntervalMinに入れます。

		.DESCRIPTION
			アップデート処理を通らずに新しくした場合(Dockerや、手でファイルを置き換えた場合など)でも、これまでの間隔のまま動くようにします。
			$script:loopIntervalMinが書かれていれば、そちらを使います。設定ファイルは書き換えません。

		.PARAMETER SettingFile
			ユーザーが書いた設定ファイルのパス。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '読み込んだ設定の変数を直すだけで、ファイルやシステムの状態は変更しない')]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][String[]]$SettingFile)
	$seconds = Get-Variable -Name loopCycle -Scope Script -ValueOnly -ErrorAction SilentlyContinue
	if ($null -eq $seconds) { return }
	$files = @($SettingFile.Where({ Test-Path -LiteralPath $_ -PathType Leaf }))
	if (($files.Count -gt 0) -and (Select-String -LiteralPath $files -Pattern '^[^#]*\$(script:)?loopIntervalMin\s*=' -Quiet)) { return }
	$script:loopIntervalMin = [Int][Math]::Ceiling([Double]$seconds / 60)
}
