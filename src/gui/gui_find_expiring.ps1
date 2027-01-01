###################################################################################
#
#		配信がもうすぐ終わる番組を調べるスクリプト(ブラウザー版GUI用)
#
###################################################################################
<#
	.SYNOPSIS
		有効なキーワードに合う番組のうち、配信がもうすぐ終わり、まだ保存していないものを調べて、オブジェクトで返します。

	.DESCRIPTION
		ブラウザー版GUIが、AIから「見逃しそうな番組」を聞かれたときに、別のスレッドで呼び出します。何もダウンロードしません。
		ファイル名を「gui_」で始めているのは、初期化のときに、ツールの更新を確認させないためです(ダウンロードの実行中に、yt-dlpを置き換えないため)。

	.OUTPUTS
		[PSCustomObject]
		Find-ExpiringEpisodeの結果。
#>

Set-StrictMode -Version Latest

try {
	$script:scriptRoot = Convert-Path (Join-Path (Split-Path -Parent -Path $myInvocation.MyCommand.Definition) '../')
	Set-Location $script:scriptRoot
} catch { throw '❌️ カレントディレクトリの設定に失敗しました。Failed to set current directory.' }
. (Convert-Path (Join-Path $script:scriptRoot '../src/functions/initialize.ps1')) | Out-Null

Get-Token
Find-ExpiringEpisode -Days 14
