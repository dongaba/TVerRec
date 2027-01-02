###################################################################################
#
#		ブラウザー版GUIの、つないでいる端末とAIの関数
#
###################################################################################
<#
	.SYNOPSIS
		ほかの端末やAIが、いまTVerRecにつないでいるかどうかを、画面に出すための関数を定義します。

	.DESCRIPTION
		要求が届くたびに、送り元と、していること(見ている番組、AIが行った操作)を控えます。
		接続がずっと続くわけではないので、最後に要求が届いてからの時間で、いまつないでいるかどうかを決めます。

		- 画面: 開いている間は、状態を取りに来るか、再生の位置を知らせてくる。ブラウザーは、裏に回したタブの通信を1分に1回まで減らすことがあるので、1分より少し長く待つ
		- AI: 頼まれたときにしか要求を送らないので、5分間は、つないでいるものとして扱う

		控えは、メモリの中だけに持ちます(ファイルには残さず、TVerRecを終わらせると消えます)。
		何をしたかの記録は、gui_web_activity_functions.ps1がファイルに残します。
		このPCのブラウザーで開いた画面は、控えません。

	.NOTES
		このファイルは、gui_web_functions.ps1から読み込まれます。読み込んだだけでは、何も実行しません。
#>

Set-StrictMode -Version Latest

# 最後に要求が届いてから、つないでいるものとして扱う秒数
$script:webConnectionSec = @{ screen = 70 ; ai = 300 }
# 控えておく時間と、件数の上限
$script:webConnectionKeepHour = 24
$script:webConnectionMax = 50

#----------------------------------------------------------------------
# 送り元の番号
#----------------------------------------------------------------------
function Get-WebConnectionId {
	<#
		.SYNOPSIS
			控えを見分けるための番号を返します。同じ端末でも、画面とAIは分けます。

		.PARAMETER Kind
			screen(画面)か、ai(AI専用の窓口)。

		.PARAMETER Address
			端末のアドレス(要求のPeer)。空なら、画面は合言葉で開いた端末、AIはこのPC。

		.OUTPUTS
			[String]
			どの端末か分からなければ、空文字列。
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][ValidateSet('screen', 'ai')][String]$Kind,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Address = ''
	)
	if (!$Address) { return ('{0}:' -f $Kind) }
	$device = Get-WebRemoteDevice -Address $Address
	if ($null -eq $device) { return '' }
	return ('{0}:{1}' -f $Kind, $device.id)
}

#----------------------------------------------------------------------
# 要求が届いたことの控え
#----------------------------------------------------------------------
function Add-WebConnection {
	<#
		.SYNOPSIS
			ほかの端末かAIから要求が届いたことを、控えます。受け付けてよい相手かどうかを確かめたあとに呼び出します。

		.PARAMETER Kind
			screen(画面)か、ai(AI専用の窓口)。

		.PARAMETER Address
			端末のアドレス(要求のPeer)。

		.PARAMETER Video
			見ている番組の番号。

		.PARAMETER Position
			見ている位置(秒)。分からなければ-1。

		.PARAMETER Paused
			再生を一時停止しているとき。

		.PARAMETER App
			AIのアプリが名乗った名前。

		.PARAMETER Tool
			AIが行った操作の名前(Get-WebMcpToolにあるもの)。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][ValidateSet('screen', 'ai')][String]$Kind,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Address = '',
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Video = '',
		[Parameter(Mandatory = $false)][Int]$Position = -1,
		[Switch]$Paused,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$App = '',
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Tool = ''
	)
	$id = Get-WebConnectionId -Kind $Kind -Address $Address
	if (!$id) { return }
	$now = [DateTime]::UtcNow
	$entry = $script:webConnections[$id]
	# 画面を裏に回して戻しただけのときは、開いたことを、もう一度は記録しない
	$isOpened = ($Kind -ceq 'screen') -and (($null -eq $entry) -or (($now - $entry.Seen).TotalMinutes -ge $script:webActivityOpenMin))
	if ($null -eq $entry) {
		if ($script:webConnections.Count -ge $script:webConnectionMax) {
			$oldest = @($script:webConnections.Keys) | Sort-Object -Property { $script:webConnections[$_].Seen } | Select-Object -First 1
			$script:webConnections.Remove($oldest)
		}
		$entry = @{ Kind = $Kind ; Name = '' ; Os = '' ; IsLocal = ($Kind -eq 'ai') -and !$Address ; Since = $now ; Seen = $now ; Video = '' ; Title = '' ; Position = -1 ; Paused = $false ; VideoAt = [DateTime]::MinValue ; App = '' ; Tool = '' }
		$script:webConnections[$id] = $entry
	} elseif (($now - $entry.Seen).TotalSeconds -gt $script:webConnectionSec[$Kind]) { $entry.Since = $now }
	$entry.Seen = $now
	if ($Address) {
		# 端末の名前は、あとから変わることがある
		$device = Get-WebRemoteDevice -Address $Address
		$entry.Name = $device.name
		$entry.Os = $device.os
	}
	if ($isOpened) { Add-WebActivity -Kind screen -Address $Address -Action 'open' }
	if ($Video) {
		# 番組を送る要求には、位置が付いていない。同じ番組なら、画面が知らせてきた位置を残す
		$isNewVideo = ($Video -cne $entry.Video) -or (($now - $entry.VideoAt).TotalMinutes -ge $script:webActivityOpenMin)
		if ($Video -cne $entry.Video) {
			$path = Get-WebVideoPath -Id $Video
			if (!$path) { return }
			$entry.Video = $Video
			$entry.Title = [System.IO.Path]::GetFileNameWithoutExtension($path)
			$entry.Position = -1
			$entry.Paused = $false
		}
		if ($Position -ge 0) {
			$entry.Position = $Position
			$entry.Paused = [Boolean]$Paused
		}
		$entry.VideoAt = $now
		if ($isNewVideo) { Add-WebActivity -Kind screen -Address $Address -Action 'watch' -Target $entry.Title }
	}
	# 相手が自由に名乗れるので、画面に出せる文字だけを、短くして控える
	$appName = ($App -replace '\p{C}').Trim()
	if ($appName) { $entry.App = $appName.Substring(0, [Math]::Min(60, $appName.Length)) }
	if ($Tool) { $entry.Tool = $Tool }
}

#----------------------------------------------------------------------
# 画面のボタンに出す数
#----------------------------------------------------------------------
function Get-WebConnectionCount {
	<#
		.SYNOPSIS
			いまつないでいる端末とAIの数と、許可を待っている端末の数を返します。画面が1秒ごとに取りに来る状態に入れます。

		.DESCRIPTION
			どの端末から見ても、一覧(Get-WebConnectionData)と同じ数になるように、画面を開いている端末自身も数えます。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			active(いまつないでいる数)、known(控えてある数)、pending(許可を待っている数)、logged(操作の記録があるか)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$now = [DateTime]::UtcNow
	foreach ($id in @($script:webConnections.Keys)) {
		if (($now - $script:webConnections[$id].Seen).TotalHours -ge $script:webConnectionKeepHour) { $script:webConnections.Remove($id) }
	}
	$entries = @($script:webConnections.Values)
	return [Ordered]@{
		active  = $entries.Where({ ($now - $_.Seen).TotalSeconds -le $script:webConnectionSec[$_.Kind] }).Count
		known   = $entries.Count
		pending = if ($script:webRemotePending.Count -gt 0) { @((Get-WebRemoteDeviceList).pending).Count } else { 0 }
		logged  = Test-WebActivity
	}
}

#----------------------------------------------------------------------
# 画面に出す一覧
#----------------------------------------------------------------------
function Get-WebConnectionData {
	<#
		.SYNOPSIS
			つないでいる端末とAI、最近つないだ端末とAI、許可を待っている端末の一覧を返します。

		.PARAMETER Self
			画面を開いている端末の番号(Get-WebConnectionId)。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			connectionsの1件は、kind、name(このPCのAIと、合言葉で開いた端末では空)、os、local(このPCか)、self(この画面を開いている端末か)、active(いまつないでいるか)、
			forSec(つなぎ始めてからの秒数)、agoSec(最後に要求が届いてからの秒数)、title・position・paused(見ている番組。見ていなければ空)、app、tool(AIが最後に行った操作の、画面用の名前)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ([Parameter(Mandatory = $false)][AllowEmptyString()][String]$Self = '')
	$now = [DateTime]::UtcNow
	$tools = @{}
	if (@($script:webConnections.Values).Where({ $_.Tool }).Count -gt 0) { foreach ($tool in Get-WebMcpTool) { $tools[$tool.name] = $tool.title } }
	$items = foreach ($id in @($script:webConnections.Keys)) {
		$entry = $script:webConnections[$id]
		$ago = [Int][Math]::Max(0, ($now - $entry.Seen).TotalSeconds)
		if ($ago -ge ($script:webConnectionKeepHour * 3600)) { continue }
		$isActive = $ago -le $script:webConnectionSec[$entry.Kind]
		# 見るのをやめた番組を、見ているように見せない。最近つないだ端末には、最後に見ていた番組を出す
		$isWatching = $entry.Title -and (!$isActive -or (($now - $entry.VideoAt).TotalSeconds -le $script:webConnectionSec.screen))
		[PSCustomObject][Ordered]@{
			kind     = $entry.Kind
			name     = $entry.Name
			os       = $entry.Os
			local    = $entry.IsLocal
			self     = $id -ceq $Self
			active   = $isActive
			forSec   = [Int][Math]::Max(0, ($now - $entry.Since).TotalSeconds)
			agoSec   = $ago
			title    = if ($isWatching) { $entry.Title } else { '' }
			position = $entry.Position
			paused   = $entry.Paused
			app      = $entry.App
			tool     = if ($entry.Tool) { [String]$tools[$entry.Tool] } else { '' }
		}
	}
	return [Ordered]@{
		# 最後に届いた時刻で並べると、更新のたびに順番が入れ替わるので、つないでいるものは、つなぎ始めた順にする
		connections = @(@($items).Where({ $null -ne $_ }) | Sort-Object -Property @{ Expression = 'active' ; Descending = $true }, @{ Expression = { if ($_.active) { - $_.forSec } else { $_.agoSec } } }, 'name')
		pending     = @(if ($script:webRemotePending.Count -gt 0) { @((Get-WebRemoteDeviceList).pending).ForEach({ @{ name = $_.name ; os = $_.os ; ai = $_.ai } }) })
	}
}
