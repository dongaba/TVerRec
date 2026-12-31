###################################################################################
#
#		共通関数スクリプト(直し方つきのエラー)
#
###################################################################################
<#
	.SYNOPSIS
		原因の分かっているエラーに、確認する場所・直し方・Wikiのリンクを付ける関数を定義します。

	.NOTES
		設定ファイルや他の関数ファイルを読み込む前のエラーでも使うため、このファイルは他の関数ファイルや設定値に依存しません。
		使う前に、メッセージ($script:msg)を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#----------------------------------------------------------------------
# 直し方つきのエラーの作成
#----------------------------------------------------------------------
function New-GuidedError {
	<#
		.SYNOPSIS
			確認する場所・直し方・Wikiのリンクを付けたエラーを作成します。

		.DESCRIPTION
			設定の不備など、利用者が自分で直せるエラーに使います。作成したエラーは、呼び出し側でthrowしてください。
			このエラーで終了した場合、PowerShellはソースコードの位置を付けずに、メッセージだけを表示します。

		.PARAMETER Message
			何が起きたかを表すメッセージを指定します。

		.PARAMETER Location
			確認する場所(ファイルやフォルダのパス)を指定します。省略可能です。

		.PARAMETER Fix
			直し方を指定します。改行を含めると、2行目以降も字下げして表示します。

		.PARAMETER WikiPage
			詳しい説明があるWikiのページ名を指定します。省略可能です。

		.OUTPUTS
			[System.Management.Automation.ErrorRecord]

		.EXAMPLE
			throw (New-GuidedError -Message 'ffmpegが存在しません' -Location $script:ffmpegPath -Fix $script:msg.FixTool -WikiPage 'CUI版の使い方')
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'エラーのオブジェクトを作成するだけで、システムの状態は変更しない')]
	[OutputType([System.Management.Automation.ErrorRecord])]
	Param (
		[Parameter(Mandatory = $true)][String]$Message,
		[Parameter(Mandatory = $false)][String]$Location,
		[Parameter(Mandatory = $true)][String]$Fix,
		[Parameter(Mandatory = $false)][String]$WikiPage
	)
	$lines = @($Message)
	if ($Location) { $lines += ('　　{0}: {1}' -f $script:msg.GuideLocation, $Location) }
	$lines += ('　　{0}: {1}' -f $script:msg.GuideFix, ($Fix -replace '\r?\n', "`n　　　"))
	# * ターミナルでそのまま開けるように、ページ名はエンコードする
	if ($WikiPage) { $lines += ('　　{0}: https://github.com/dongaba/TVerRec/wiki/{1}' -f $script:msg.GuideWiki, [Uri]::EscapeDataString($WikiPage)) }
	$exception = [System.InvalidOperationException]::new($lines -join "`n")
	$exception.Data['TVerRecGuided'] = $true
	# * エラーIDが「NativeCommandErrorMessage」のエラーは、PowerShellの既定の表示(ConciseView)で、ソースコードの位置が付かずメッセージだけになる
	return [System.Management.Automation.ErrorRecord]::new($exception, 'NativeCommandErrorMessage', [System.Management.Automation.ErrorCategory]::InvalidOperation, $null)
}

#----------------------------------------------------------------------
# 直し方つきのエラーかの判定
#----------------------------------------------------------------------
function Test-GuidedError {
	<#
		.SYNOPSIS
			New-GuidedErrorで作成したエラーかを返します。

		.DESCRIPTION
			直し方つきのエラーは、メッセージだけで対処できるため、呼び出し側でスタックトレースの表示を省くために使います。

		.PARAMETER ErrorRecord
			判定するエラーを指定します。

		.OUTPUTS
			[Boolean]

		.EXAMPLE
			catch { if (!(Test-GuidedError $_)) { Write-Error $_.ScriptStackTrace } ; throw }
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)][System.Management.Automation.ErrorRecord]$ErrorRecord)
	return [Boolean]$ErrorRecord.Exception.Data['TVerRecGuided']
}
