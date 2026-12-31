###################################################################################
#
#		共通関数スクリプト(進み具合の記録)
#
###################################################################################
<#
	.SYNOPSIS
		処理の進み具合と終了の見込みを、ブラウザー版GUIの画面に渡すための関数を定義します。

	.DESCRIPTION
		ブラウザー版GUIは、処理を始めるときに、進み具合の入れ物をグローバル変数guiProgressに置きます。
		入れ物がないとき(コンソールで実行したときなど)は、何もしません。

	.NOTES
		このファイルはcommon_functions.ps1から読み込まれます。
		単体で読み込まず、common_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#region 進み具合の記録
#----------------------------------------------------------------------
# 処理の段階の記録
#----------------------------------------------------------------------
function Set-WorkProgress {
	<#
		.SYNOPSIS
			これから行う処理の名前を記録し、件数と終了の見込みを最初に戻します。

		.PARAMETER Text
			画面に表示する、処理の名前。空文字列なら、進み具合を表示しません。

		.PARAMETER WaitSec
			次の処理を始めるまで待つ秒数。待っている間の表示にだけ指定します。

		.OUTPUTS
			[Void]

		.EXAMPLE
			Set-WorkProgress -Text $script:msg.WebProgressWait -WaitSec $script:loopCycle
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面に渡す値を書き換えるだけ')]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		[Parameter(Mandatory = $false)][Int]$WaitSec = 0
	)
	$holder = Get-Variable -Name guiProgress -Scope Global -ValueOnly -ErrorAction SilentlyContinue
	if ($null -eq $holder) { return }
	# 画面が書きかけの内容を読まないよう、1つの内容としてまとめて置き換える
	$holder.Current = if ($Text) {
		@{ Text = $Text.Trim() ; Count = '' ; Rate = 0.0 ; Scope = '' ; StartRate = 0.0 ; StartAt = [DateTime]::UtcNow
			EndAt = if ($WaitSec -gt 0) { [DateTime]::UtcNow.AddSeconds($WaitSec) } else { $null } ; IsWaiting = ($WaitSec -gt 0)
		}
	} else { $null }
}

#----------------------------------------------------------------------
# 件数と終了の見込みの更新
#----------------------------------------------------------------------
function Update-WorkProgress {
	<#
		.SYNOPSIS
			何件目まで進んだかを記録し、これまでの速さから、終了の見込みを計算します。

		.DESCRIPTION
			始めた直後は、速さが分からないので、1件以上進んで30秒たつまでは、終了の見込みを出しません。
			全体の件数が変わったときと、進捗率が戻ったときは、別の繰り返しが始まったとみなして、計算をやり直します。

		.PARAMETER Rate
			進捗率(0から1)。

		.PARAMETER Count
			「何件目/全体の件数」の形の文字列。ほかの形のときは、件数のない処理とみなし、件数と終了の見込みを消します。

		.OUTPUTS
			[Void]

		.EXAMPLE
			Update-WorkProgress -Rate 0.25 -Count '16/60'
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面に渡す値を書き換えるだけ')]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][Double]$Rate,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Count = ''
	)
	$holder = Get-Variable -Name guiProgress -Scope Global -ValueOnly -ErrorAction SilentlyContinue
	if (($null -eq $holder) -or ($null -eq $holder.Current)) { return }
	$progress = $holder.Current.Clone()
	$progress.EndAt = $null
	if ($Count -match '^\d+/(\d+)$') {
		$now = [DateTime]::UtcNow
		if (($progress.Scope -ne $Matches[1]) -or ($Rate -lt $progress.Rate)) {
			$progress.Scope = $Matches[1]
			$progress.StartRate = $Rate
			$progress.StartAt = $now
		}
		$progress.Count = $Count
		$progress.Rate = [Math]::Min([Math]::Max($Rate, 0), 1)
		$elapsedSec = ($now - $progress.StartAt).TotalSeconds
		$advanced = $Rate - $progress.StartRate
		if (($advanced -gt 0) -and ($elapsedSec -ge 30)) { $progress.EndAt = $now.AddSeconds($elapsedSec / $advanced * (1 - $progress.Rate)) }
	} else {
		$progress.Count = ''
		$progress.Scope = ''
	}
	$holder.Current = $progress
}

#----------------------------------------------------------------------
# ダウンロードを始めた番組の名前の記録
#----------------------------------------------------------------------
function Add-WorkTitle {
	<#
		.SYNOPSIS
			ダウンロードを始めた番組の名前を記録し、GUIの実行中のプロセスの一覧に、番組の名前を表示できるようにします。

		.PARAMETER EpisodeId
			番組のエピソードID。

		.PARAMETER Title
			画面に表示する、番組の名前。

		.OUTPUTS
			[Void]

		.EXAMPLE
			Add-WorkTitle -EpisodeId $VideoInfo.episodeID -Title $VideoInfo.fileName
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$EpisodeId,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Title
	)
	$holder = Get-Variable -Name guiProgress -Scope Global -ValueOnly -ErrorAction SilentlyContinue
	if (($null -eq $holder) -or !$EpisodeId -or !$Title) { return }
	$holder.Titles[$EpisodeId] = $Title
}

#----------------------------------------------------------------------
# 連続実行を、1周の終わりで止めるかどうか
#----------------------------------------------------------------------
function Test-WorkStopRequested {
	<#
		.SYNOPSIS
			ブラウザー版GUIの画面で「終わったらPCの電源を切る」が選ばれていて、連続実行を1周の終わりで止める必要があるかどうかを返します。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ()
	$holder = Get-Variable -Name guiProgress -Scope Global -ValueOnly -ErrorAction SilentlyContinue
	return (($null -ne $holder) -and [Boolean]$holder.StopAfterRound)
}
#endregion 進み具合の記録
