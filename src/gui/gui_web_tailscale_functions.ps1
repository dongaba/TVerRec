###################################################################################
#
#		ブラウザー版GUIを、ほかの端末から開けるように、Tailscaleを設定する関数
#
###################################################################################
<#
	.SYNOPSIS
		「ほかの端末で開く」の画面から、Tailscaleの設定と、開いてよい端末の許可を行う関数を定義します。

	.DESCRIPTION
		- 設定: Tailscaleのコマンドで、このPCの名前を調べ、Tailscaleの中継(tailscale serve)を設定します。
		  中継先には、秘密のパスを付けます(理由は、gui_web_remote_functions.ps1の説明を参照)。
		- 許可: 初めて開いた端末は、許可を待つ画面になります。このPCか、「操作と設定」を許可した端末で許可すると、次からそのまま開けます。
		  許可することは、端末ごとに、「番組を見る」「AIとつなぐ」「操作と設定」から選べます。あとから変えることもできます。
		  端末は、Tailscaleが端末ごとに付けた番号で見分けます。名前を変えても、許可は変わりません。
		  Tailscaleの利用者の名前では見分けません(タグを付けた端末では、利用者の名前が分からないため)。

		許可した端末と、秘密のパスは、このPCの、ユーザー専用のフォルダに保存します。

	.NOTES
		このファイルは、gui_web.ps1から読み込まれます。読み込んだだけでは、何も実行しません。
		gui_web_instance_functions.ps1、gui_web_functions.ps1、gui_web_remote_functions.ps1を、先に読み込んでおく必要があります。

	.LINK
		https://tailscale.com/kb/1312/serve
#>

Set-StrictMode -Version Latest

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region Tailscaleのコマンド

#----------------------------------------------------------------------
# コマンドの場所
#----------------------------------------------------------------------
function Get-WebTailscalePath {
	<#
		.SYNOPSIS
			Tailscaleのコマンドのパスを返します。入っていなければ、空文字列を返します。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ()
	$command = Get-Command -Name 'tailscale' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
	if ($null -ne $command) { return $command.Source }
	# macOSのアプリと、Windowsのインストーラーは、コマンドをPATHに入れないことがある
	$path = if ($IsMacOS) { '/Applications/Tailscale.app/Contents/MacOS/Tailscale' } elseif ($IsWindows) { Join-Path $env:ProgramFiles 'Tailscale/tailscale.exe' } else { '' }
	if ($path -and (Test-Path -LiteralPath $path -PathType Leaf)) { return $path }
	return ''
}

#----------------------------------------------------------------------
# コマンドの実行
#----------------------------------------------------------------------
function Invoke-WebTailscale {
	<#
		.SYNOPSIS
			Tailscaleのコマンドを実行して、出力を返します。

		.PARAMETER Arguments
			コマンドに渡す引数。

		.PARAMETER TimeoutSec
			終わるのを待つ秒数。過ぎたら、コマンドを止めます。

		.PARAMETER StopPattern
			出力がこの正規表現に当てはまったら、終わるのを待たずに、コマンドを止めます
			(Tailscaleの管理画面での操作を待ち続けるコマンドがあるため)。

		.OUTPUTS
			[PSCustomObject]
			Output(標準出力)、Text(標準出力とエラー出力)、ExitCode(途中で止めたときは-1)。
			macOSのアプリは、失敗しても終了コードが0のことがあるので、成功したかどうかは、出力か、設定された内容で確かめます。
	#>
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][String[]]$Arguments,
		[Parameter(Mandatory = $false)][Int]$TimeoutSec = 5,
		[Parameter(Mandatory = $false)][String]$StopPattern = ''
	)
	$path = Get-WebTailscalePath
	if (!$path) { return [PSCustomObject]@{ Output = '' ; Text = '' ; ExitCode = -1 } }
	$startInfo = [System.Diagnostics.ProcessStartInfo]::new($path)
	foreach ($argument in $Arguments) { $startInfo.ArgumentList.Add($argument) }
	$startInfo.UseShellExecute = $false
	$startInfo.CreateNoWindow = $true
	$startInfo.RedirectStandardInput = $true
	$startInfo.RedirectStandardOutput = $true
	$startInfo.RedirectStandardError = $true
	$startInfo.StandardOutputEncoding = [System.Text.Encoding]::UTF8
	$startInfo.StandardErrorEncoding = [System.Text.Encoding]::UTF8
	# macOSのアプリは、これがないと、コマンドとしてではなく、アプリとして起動しようとする
	$startInfo.Environment['TAILSCALE_BE_CLI'] = '1'
	$texts = @([System.Text.StringBuilder]::new(), [System.Text.StringBuilder]::new())
	$exitCode = -1
	try {
		$process = [System.Diagnostics.Process]::Start($startInfo)
		try {
			$process.StandardInput.Close()
			$readers = @($process.StandardOutput, $process.StandardError)
			$buffers = @([Char[]]::new(4096), [Char[]]::new(4096))
			$tasks = @($readers[0].ReadAsync($buffers[0], 0, 4096), $readers[1].ReadAsync($buffers[1], 0, 4096))
			$deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSec)
			while ((@($tasks).Where({ $null -ne $_ }).Count -gt 0) -and ([DateTime]::UtcNow -lt $deadline)) {
				[System.Threading.Tasks.Task]::WaitAny([System.Threading.Tasks.Task[]]@($tasks).Where({ $null -ne $_ }), 100) | Out-Null
				foreach ($i in 0, 1) {
					if (($null -eq $tasks[$i]) -or !$tasks[$i].IsCompleted) { continue }
					$count = $tasks[$i].GetAwaiter().GetResult()
					if ($count -eq 0) { $tasks[$i] = $null ; continue }
					$texts[$i].Append($buffers[$i], 0, $count) | Out-Null
					$tasks[$i] = $readers[$i].ReadAsync($buffers[$i], 0, 4096)
				}
				if ($StopPattern -and (('{0}{1}' -f $texts[0], $texts[1]) -match $StopPattern)) { break }
			}
			if ((@($tasks).Where({ $null -ne $_ }).Count -eq 0) -and $process.WaitForExit(1000)) { $exitCode = $process.ExitCode }
			else { $process.Kill() }
		} finally { $process.Dispose() }
	} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	return [PSCustomObject]@{ Output = [String]$texts[0] ; Text = ('{0}{1}' -f $texts[0], $texts[1]).Trim() ; ExitCode = $exitCode }
}

#----------------------------------------------------------------------
# コマンドの結果(JSON)の読み取り
#----------------------------------------------------------------------
function Get-WebTailscaleData {
	<#
		.SYNOPSIS
			Tailscaleのコマンドが出したJSONを、ハッシュテーブルにして返します。読めなければ、$nullを返します。

		.PARAMETER Arguments
			コマンドに渡す引数。

		.OUTPUTS
			[Hashtable]
	#>
	[OutputType([Hashtable])]
	Param ([Parameter(Mandatory = $true)][String[]]$Arguments)
	$result = Invoke-WebTailscale -Arguments $Arguments
	if (($result.ExitCode -ne 0) -or !$result.Output.Trim()) { return $null }
	try { $data = $result.Output | ConvertFrom-Json -AsHashtable -ErrorAction Stop }
	catch { return $null }
	if ($data -isnot [System.Collections.IDictionary]) { return $null }
	return $data
}

#endregion Tailscaleのコマンド

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 保存する内容

#----------------------------------------------------------------------
# 保存するファイル
#----------------------------------------------------------------------
function Get-WebRemoteSavedPath {
	<#
		.SYNOPSIS
			秘密のパスと、許可した端末を保存するファイルのパスを返します(このPCの、ユーザー専用のフォルダ)。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ()
	return ((Get-WebInstanceFilePath) -replace 'gui-([0-9a-f]+)\.json\z', 'remote-$1.json')
}

#----------------------------------------------------------------------
# 読み込み
#----------------------------------------------------------------------
function Get-WebRemoteSaved {
	<#
		.SYNOPSIS
			保存してある内容を返します。なければ、新しい秘密のパスを作って返します。

		.PARAMETER Path
			保存してあるファイル。

		.OUTPUTS
			[Hashtable]
			Secret(秘密のパス)、Host(画面から使えるようにしたときの名前。使っていなければ空)、
			Devices(許可した端末。id、name、os、addedと、許可したこと(video、ai、all)を持つハッシュテーブルの配列)。
	#>
	[OutputType([Hashtable])]
	Param ([Parameter(Mandatory = $false)][AllowEmptyString()][String]$Path = (Get-WebRemoteSavedPath))
	$saved = @{ Secret = New-WebToken ; Host = '' ; Devices = @() }
	if (!$Path -or !(Test-Path -LiteralPath $Path -PathType Leaf)) { return $saved }
	try { $data = [System.IO.File]::ReadAllText($Path) | ConvertFrom-Json -AsHashtable -ErrorAction Stop }
	catch { return $saved }
	if (($data -isnot [System.Collections.IDictionary]) -or ([String]$data['secret'] -cnotmatch '\A[0-9a-f]{64}\z')) { return $saved }
	$saved.Secret = [String]$data['secret']
	$hosts = @(Get-WebRemoteHost -Text ([String]$data['host']))
	if ($hosts.Count -gt 0) { $saved.Host = $hosts[0] }
	# 「操作と設定」を許可していない端末は、別の項目に保存する。許可の種類を知らない前の版に戻したときに、すべての操作を許可した端末として扱われないようにするため
	$saved.Devices = @(foreach ($key in 'devices', 'limitedDevices') {
			@($data[$key]).Where({ ($_ -is [System.Collections.IDictionary]) -and $_['id'] }).ForEach({
					$isAll = $key -eq 'devices'
					@{ id = [String]$_['id'] ; name = [String]$_['name'] ; os = [String]$_['os'] ; added = [String]$_['added'] ; video = $isAll -or ($_['video'] -eq $true) ; ai = $_['ai'] -eq $true ; all = $isAll }
				})
		})
	return $saved
}

#----------------------------------------------------------------------
# 保存
#----------------------------------------------------------------------
function Save-WebRemoteSaved {
	<#
		.SYNOPSIS
			いまの内容($script:webRemoteSaved)を、自分だけが読めるファイルに保存します。

		.PARAMETER Path
			保存するファイル。

		.OUTPUTS
			[Boolean]
			保存できたら$true。
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $false)][AllowEmptyString()][String]$Path = (Get-WebRemoteSavedPath))
	if (!$Path) { return $false }
	$tempPath = '{0}.new' -f $Path
	try {
		[System.IO.Directory]::CreateDirectory((Split-Path -Parent -Path $Path)) | Out-Null
		# 先に、空のファイルを自分だけが読み書きできるようにしてから書き、最後に入れ替える(途中で止まっても、前の内容が残る)
		[System.IO.File]::WriteAllText($tempPath, '')
		if (!$IsWindows) {
			& chmod 600 $tempPath 2>$null
			if ($LASTEXITCODE -ne 0) { throw ('chmod failed: {0}' -f $tempPath) }
		}
		$saved = $script:webRemoteSaved
		$content = [Ordered]@{ secret = $saved.Secret ; host = $saved.Host ; devices = @($saved.Devices.Where({ $_.all })) ; limitedDevices = @($saved.Devices.Where({ !$_.all })) }
		[System.IO.File]::WriteAllText($tempPath, ($content | ConvertTo-Json -Depth 4))
		[System.IO.File]::Move($tempPath, $Path, $true)
		return $true
	} catch {
		Write-Warning ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
		return $false
	}
}

#endregion 保存する内容

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 端末の許可

#----------------------------------------------------------------------
# アドレスから、端末を調べる
#----------------------------------------------------------------------
function Get-WebRemoteDevice {
	<#
		.SYNOPSIS
			Tailscaleが付けたアドレスから、端末を調べます。

		.DESCRIPTION
			同じ端末から続けて届くので、結果を1分間使い回します(分からなかったときは、5秒間)。

		.PARAMETER Address
			端末のアドレス(要求のPeer)。

		.OUTPUTS
			[Hashtable]
			id(端末の番号)、name(端末の名前)、os。分からなければ$null。
	#>
	[OutputType([Hashtable])]
	Param ([Parameter(Mandatory = $true)][String]$Address)
	$now = [DateTime]::UtcNow
	$found = $script:webRemotePeers[$Address]
	if (($null -ne $found) -and ($now -lt $found.Until)) { return $found.Device }
	$device = $null
	$data = Get-WebTailscaleData -Arguments 'whois', '--json', $Address
	if (($null -ne $data) -and ($data['Node'] -is [System.Collections.IDictionary]) -and $data['Node']['StableID']) {
		$node = $data['Node']
		# 端末が名乗る名前(iPadやiPhoneでは、どれもlocalhost)ではなく、Tailscaleの中で重ならない名前を使う
		$name = ([String]$node['Name']).Split('.')[0]
		$os = if ($node['Hostinfo'] -is [System.Collections.IDictionary]) { [String]$node['Hostinfo']['OS'] } else { '' }
		$device = @{ id = [String]$node['StableID'] ; name = $(if ($name) { $name } else { $Address }) ; os = $os }
	}
	if ($script:webRemotePeers.Count -ge 200) { $script:webRemotePeers.Clear() }
	$script:webRemotePeers[$Address] = @{ Device = $device ; Until = $now.AddSeconds($(if ($null -ne $device) { 60 } else { 5 })) }
	return $device
}

#----------------------------------------------------------------------
# 許可した端末かどうか
#----------------------------------------------------------------------
function Test-WebRemoteDevice {
	<#
		.SYNOPSIS
			要求を送った端末に、許可したことかどうかを返します。

		.PARAMETER Address
			端末のアドレス(要求のPeer)。

		.PARAMETER Right
			確かめる許可。video(番組を見る)、ai(AI専用の窓口につなぐ)、all(操作と設定)。

		.OUTPUTS
			[Boolean]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'スクリプトブロックの中で使っている(Right)')]
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $true)][String]$Address,
		[Parameter(Mandatory = $true)][ValidateSet('video', 'ai', 'all')][String]$Right
	)
	$device = Get-WebRemoteDevice -Address $Address
	return (($null -ne $device) -and ($device.id -cin @(@($script:webRemoteSaved.Devices).Where({ $_[$Right] }).ForEach({ $_.id }))))
}

#----------------------------------------------------------------------
# 許可を待っている端末
#----------------------------------------------------------------------
function Add-WebRemotePending {
	<#
		.SYNOPSIS
			許可していない端末が開いたことを、覚えておきます。

		.PARAMETER Address
			端末のアドレス(要求のPeer)。

		.PARAMETER Mcp
			AI専用の窓口への要求なら付けます。一覧で、「AIとつなぐ」を先に選んでおくために使います。

		.OUTPUTS
			[String]
			端末の名前。分からなければ、空文字列。
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][String]$Address,
		[Switch]$Mcp
	)
	$device = Get-WebRemoteDevice -Address $Address
	if ($null -eq $device) { return '' }
	# 許可したことがある端末は、許可した端末の一覧で変えられるので、待っている端末には入れない
	if ($device.id -cin @(@($script:webRemoteSaved.Devices).ForEach({ $_.id }))) { return $device.name }
	if ($script:webRemotePending.ContainsKey($device.id) -or ($script:webRemotePending.Count -lt 50)) {
		$isAi = $Mcp -or ($script:webRemotePending.ContainsKey($device.id) -and $script:webRemotePending[$device.id].Device.ai)
		$script:webRemotePending[$device.id] = @{ Device = @{ id = $device.id ; name = $device.name ; os = $device.os ; ai = [Boolean]$isAi } ; Seen = [DateTime]::UtcNow }
	}
	return $device.name
}

function Get-WebRemoteDeviceList {
	<#
		.SYNOPSIS
			許可を待っている端末と、許可した端末の一覧を返します。

		.DESCRIPTION
			許可を待つ画面は、数秒ごとに開き直すので、1分間届かなければ、もう待っていないと考えます。
			AIは、頼まれたときにしかつながないので、10分間残します。

		.OUTPUTS
			[Hashtable]
			pending(許可を待っている端末)とdevices(許可した端末)。
	#>
	[OutputType([Hashtable])]
	Param ()
	$now = [DateTime]::UtcNow
	foreach ($id in @($script:webRemotePending.Keys)) {
		$pending = $script:webRemotePending[$id]
		if (($now - $pending.Seen).TotalMinutes -gt $(if ($pending.Device.ai) { 10 } else { 1 })) { $script:webRemotePending.Remove($id) }
	}
	return @{
		pending = @(@($script:webRemotePending.Values).ForEach({ $_.Device }) | Sort-Object -Property { $_.name })
		devices = @($script:webRemoteSaved.Devices | Sort-Object -Property { $_.name })
	}
}

#----------------------------------------------------------------------
# 許可と、取り消し
#----------------------------------------------------------------------
function Set-WebRemoteDevice {
	<#
		.SYNOPSIS
			端末に許可することを決めます。許可したあとに、変えることもできます。

		.PARAMETER Id
			端末の番号。許可を待っている端末か、許可した端末だけを変えられます。

		.PARAMETER Right
			許可すること。video(番組を見る)、ai(AI専用の窓口につなぐ)、all(操作と設定。番組を見ることも含む)。
			なければ、許可を取り消します。

		.OUTPUTS
			[Boolean]
			変更して保存できたら$true。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面のボタンから呼び出し、画面で確かめる')]
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Id,
		[Parameter(Mandatory = $false)][ValidateSet('video', 'ai', 'all')][String[]]$Right = @()
	)
	$before = @($script:webRemoteSaved.Devices)
	$current = @($before.Where({ $_.id -ceq $Id }))
	$others = @($before.Where({ $_.id -cne $Id }))
	if ($Right.Count -gt 0) {
		if ($current.Count -gt 0) { $device = $current[0] }
		elseif ($script:webRemotePending.ContainsKey($Id)) { $device = $script:webRemotePending[$Id].Device }
		else { return $false }
		$others += @{
			id = $device.id ; name = $device.name ; os = $device.os
			added = $(if ($current.Count -gt 0) { $device.added } else { [DateTime]::Now.ToString('yyyy-MM-dd') })
			video = ('video' -in $Right) -or ('all' -in $Right) ; ai = 'ai' -in $Right ; all = 'all' -in $Right
		}
	} elseif ($current.Count -eq 0) { return $false }
	$script:webRemoteSaved.Devices = $others
	if (!(Save-WebRemoteSaved)) {
		$script:webRemoteSaved.Devices = $before
		return $false
	}
	$script:webRemotePending.Remove($Id)
	return $true
}

#endregion 端末の許可

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region Tailscaleの設定

#----------------------------------------------------------------------
# このPCで、ほかの端末に出しているもの
#----------------------------------------------------------------------
function Get-WebTailscaleServe {
	<#
		.SYNOPSIS
			Tailscaleの中継(tailscale serve)の、いまの設定から、ポート番号ごとの使われ方を返します。

		.OUTPUTS
			[Hashtable]
			ポート番号(文字列)をキーにして、中継先のURL(TVerRecの中継だけに使っているとき)か、空文字列(ほかの用途に使っているとき)。
			調べられなければ$null。
	#>
	[OutputType([Hashtable])]
	Param ()
	$data = Get-WebTailscaleData -Arguments 'serve', 'status', '--json'
	if ($null -eq $data) { return $null }
	$ports = @{}
	if ($data['TCP'] -is [System.Collections.IDictionary]) { foreach ($port in $data['TCP'].Keys) { $ports[[String]$port] = '' } }
	if ($data['Web'] -isnot [System.Collections.IDictionary]) { return $ports }
	foreach ($name in $data['Web'].Keys) {
		$port = ([String]$name).Split(':')[-1]
		$handlers = $data['Web'][$name]['Handlers']
		$ports[$port] = ''
		if (($handlers -isnot [System.Collections.IDictionary]) -or ($handlers.Count -ne 1) -or !$handlers.Contains('/')) { continue }
		# インターネットに公開しているもの(tailscale funnel)は、使わない
		if (($data['AllowFunnel'] -is [System.Collections.IDictionary]) -and $data['AllowFunnel'][$name]) { continue }
		$proxy = [String]$handlers['/']['Proxy']
		if ($proxy -match ('\Ahttp://(127\.0\.0\.1|localhost):{0}(/|\z)' -f $script:webRemotePort)) { $ports[$port] = $proxy }
	}
	return $ports
}

#----------------------------------------------------------------------
# 画面に出す状態
#----------------------------------------------------------------------
function Get-WebRemoteState {
	<#
		.SYNOPSIS
			「ほかの端末で開く」の画面に出す状態を返します。

		.PARAMETER Remote
			許可済みの端末から開いているとき。設定は変えられず、合言葉付きのURLも返しません。

		.OUTPUTS
			[Hashtable]
			status(missing: Tailscaleが入っていない、stopped: Tailscaleが動いていない、off: まだ使えるようにしていない、on: 使える)、
			url(ほかの端末で開くURL)、urls(設定に書いた名前で開く、合言葉付きのURL)、canChange、pending、devices。
	#>
	[OutputType([Hashtable])]
	Param ([Switch]$Remote)
	$state = Get-WebRemoteDeviceList
	$state.canChange = !$Remote
	$state.url = ''
	$state.urls = @()
	if ($Remote) {
		$state.status = 'on'
		$state.url = 'https://{0}/' -f $script:webRemoteSaved.Host
		return $state
	}
	$savedHost = [String]$script:webRemoteSaved.Host
	$state.status = 'off'
	if (!(Get-WebTailscalePath)) { $state.status = 'missing' }
	else {
		$tailscale = Get-WebTailscaleData -Arguments 'status', '--json', '--peers=false'
		if (($null -eq $tailscale) -or ([String]$tailscale['BackendState'] -ne 'Running')) { $state.status = 'stopped' }
		elseif ($savedHost -and ($null -ne $script:webRemoteRelay)) {
			$ports = Get-WebTailscaleServe
			$port = if ($savedHost -match ':(\d+)\z') { $Matches[1] } else { '443' }
			if (($null -ne $ports) -and ([String]$ports[$port] -ceq (Get-WebRemoteTarget))) {
				$state.status = 'on'
				$state.url = 'https://{0}/' -f $savedHost
			}
		}
	}
	# 画面から使えるようにした名前では、合言葉を使わない
	$state.urls = @(@(Get-WebRemoteUrl).Where({ ($state.status -ne 'on') -or !$_.StartsWith($state.url) }))
	return $state
}

#----------------------------------------------------------------------
# Tailscaleの中継先
#----------------------------------------------------------------------
function Get-WebRemoteTarget {
	<#
		.SYNOPSIS
			Tailscaleの中継先のURL(秘密のパス付き)を返します。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ()
	return ('http://127.0.0.1:{0}/{1}' -f $script:webRemotePort, $script:webRemoteSaved.Secret)
}

#----------------------------------------------------------------------
# 使えるようにする
#----------------------------------------------------------------------
function Enable-WebRemote {
	<#
		.SYNOPSIS
			Tailscaleの中継を設定して、ほかの端末から開けるようにします。

		.DESCRIPTION
			ポート番号は443を使います。ほかの用途に使っているときは、その設定を変えずに、8443か10443を使います。

		.OUTPUTS
			[Hashtable]
			成功したら空。失敗したら、error(画面に出す説明)と、link(Tailscaleの管理画面で許可が必要なときの、開くURL)。
	#>
	[OutputType([Hashtable])]
	Param ()
	$tailscale = Get-WebTailscaleData -Arguments 'status', '--json', '--peers=false'
	$name = if (($null -ne $tailscale) -and ($tailscale['Self'] -is [System.Collections.IDictionary])) { ([String]$tailscale['Self']['DNSName']).TrimEnd('.').ToLowerInvariant() } else { '' }
	if (!$name -or ([String]$tailscale['BackendState'] -ne 'Running')) { return @{ error = [String]$script:msg.WebRemoteStopped } }
	$ports = Get-WebTailscaleServe
	if ($null -eq $ports) { return @{ error = ($script:msg.WebRemoteFailed -f 'tailscale serve status') } }
	# すでにTVerRecの中継に使っているポートがあれば、それを使う
	$candidates = @('443', '8443', '10443')
	$port = @($candidates.Where({ $ports[$_] }) + $candidates.Where({ !$ports.ContainsKey($_) })) | Select-Object -First 1
	if (!$port) { return @{ error = [String]$script:msg.WebRemotePortUsed } }

	$beforeHost = [String]$script:webRemoteSaved.Host
	$script:webRemoteSaved.Host = if ($port -eq '443') { $name } else { '{0}:{1}' -f $name, $port }
	$isStarted = $null -ne $script:webRemoteRelay
	$result = @{ error = '' }
	if (!(Save-WebRemoteSaved)) { $result = @{ error = ($script:msg.WebRemoteFailed -f (Get-WebRemoteSavedPath)) } }
	elseif (!$isStarted -and !(Start-WebRemote -Port $script:webRemotePort -TargetPort $script:webRemoteTargetPort)) { $result = @{ error = ($script:msg.WebRemoteFailed -f ('127.0.0.1:{0}' -f $script:webRemotePort)) } }
	else {
		Update-WebRemoteHost
		# httpsを使えるようにしていないと、管理画面のURLを出して、許可されるまで待ち続ける
		$linkPattern = 'https://login\.tailscale\.com/\S+'
		$served = Invoke-WebTailscale -Arguments 'serve', '--bg', ('--https={0}' -f $port), (Get-WebRemoteTarget) -TimeoutSec 20 -StopPattern $linkPattern
		$ports = Get-WebTailscaleServe
		if (($null -ne $ports) -and ([String]$ports[$port] -ceq (Get-WebRemoteTarget))) { return @{} }
		if ($served.Text -match $linkPattern) { $result = @{ error = [String]$script:msg.WebRemoteConsent ; link = $Matches[0] } }
		else { $result = @{ error = ($script:msg.WebRemoteFailed -f $served.Text.Replace($script:webRemoteSaved.Secret, '…')) } }
	}
	# 失敗したら、元に戻す
	$script:webRemoteSaved.Host = $beforeHost
	Save-WebRemoteSaved | Out-Null
	Update-WebRemoteHost
	if (!$isStarted) { Stop-WebRemote }
	return $result
}

#----------------------------------------------------------------------
# 使うのをやめる
#----------------------------------------------------------------------
function Disable-WebRemote {
	<#
		.SYNOPSIS
			画面から設定した、Tailscaleの中継をやめます。TVerRec以外の設定と、許可した端末の一覧は、変えません。

		.OUTPUTS
			[Hashtable]
			成功したら空。失敗したら、error(画面に出す説明)。
	#>
	[OutputType([Hashtable])]
	Param ()
	$port = if ([String]$script:webRemoteSaved.Host -match ':(\d+)\z') { $Matches[1] } else { '443' }
	$target = Get-WebRemoteTarget
	$ports = Get-WebTailscaleServe
	if (($null -ne $ports) -and ([String]$ports[$port] -ceq $target)) {
		$served = Invoke-WebTailscale -Arguments 'serve', ('--https={0}' -f $port), 'off' -TimeoutSec 10
		$ports = Get-WebTailscaleServe
		if (($null -eq $ports) -or ([String]$ports[$port] -ceq $target)) { return @{ error = ($script:msg.WebRemoteFailed -f $served.Text.Replace($script:webRemoteSaved.Secret, '…')) } }
	}
	$script:webRemoteSaved.Host = ''
	Save-WebRemoteSaved | Out-Null
	Update-WebRemoteHost
	$script:webRemotePending.Clear()
	if ($script:webRemoteHosts.Count -eq 0) { Stop-WebRemote }
	return @{}
}

#endregion Tailscaleの設定
