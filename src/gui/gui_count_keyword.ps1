###################################################################################
#
#		キーワードごとの番組の数を調べるスクリプト(ブラウザー版GUI用)
#
###################################################################################
<#
	.SYNOPSIS
		番組を選ぶ画面に出すために、キーワードに合う番組の数を、1つずつ順に調べます。

	.DESCRIPTION
		ブラウザー版GUIが、番組を選ぶ画面を開いたときに、別のスレッドで呼び出します。何もダウンロードしません。
		調べるキーワードは、画面が問い合わせるたびに新しくなります(Get-WebKeywordCountを参照)。画面が閉じられて、問い合わせが来なくなると、調べるのをやめます。
		ファイル名を「gui_」で始めているのは、初期化のときに、ツールの更新を確認させないためです(ダウンロードの実行中に、yt-dlpを置き換えないため)。

	.PARAMETER Shared
		画面と共有する入れ物。Queue(調べるキーワード)、AskedAt(画面が最後に問い合わせた日時)、Found(結果)、IsBlocked(失敗が続いたのでやめたか)。
#>
Param ([Parameter(Mandatory = $true)][Hashtable]$Shared)

Set-StrictMode -Version Latest

try {
	$script:scriptRoot = Convert-Path (Join-Path (Split-Path -Parent -Path $myInvocation.MyCommand.Definition) '../')
	Set-Location $script:scriptRoot
} catch { throw '❌️ カレントディレクトリの設定に失敗しました。Failed to set current directory.' }
. (Convert-Path (Join-Path $script:scriptRoot '../src/functions/initialize.ps1')) | Out-Null

# 画面に件数を出すための検索は、利用統計の「検索」に数えない
function Invoke-StatisticsCheck { }
# 1つのキーワードの応答がなくても、残りのキーワードを長く待たせない
$script:timeoutSec = [Math]::Min($script:timeoutSec, 15)
# シリーズなどのAPIの結果は、キーワードをまたいで使い回す
$script:searchCache = @{}

Get-Token
$failedCount = 0
while (!$Shared.IsBlocked) {
	$idleSeconds = ([DateTime]::UtcNow - $Shared.AskedAt).TotalSeconds
	if ($idleSeconds -gt 60) { break }
	$keyword = if ($idleSeconds -le 10) { [String]@($Shared.Queue).Where({ !$Shared.Found.ContainsKey($_) }, 'First') }
	if (!$keyword) { Start-Sleep -Milliseconds 300 ; continue }
	$count = try { Measure-KeywordEpisode -Keyword $keyword } catch { Write-Debug $_.Exception.Message ; -1 }
	$Shared.Found[$keyword] = @{ Count = $count ; At = [DateTime]::UtcNow }
	# アクセスを制限されているときなどに、失敗する問い合わせを続けない
	$failedCount = if ($count -lt 0) { $failedCount + 1 } else { 0 }
	if ($failedCount -ge 3) { $Shared.IsBlocked = $true }
	# TVerへの問い合わせが、短い時間に集中しないようにする
	Start-Sleep -Milliseconds 300
}
