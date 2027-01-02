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

		コンテナでは、イメージに入れてあるTailscaleを、画面のボタンか、環境変数(TVERREC_TAILSCALE=1)で使うことにしたときだけ動かします。
		コンテナに特別な権限を渡さなくてよいように、ユーザースペースで動かします。保存するものは、更新しても残るように、container-dataに置きます。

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
	# コンテナでは、TVerRecが動かしているTailscaleに、つなぐ先を指定する
	if ($script:webContainer) { $startInfo.ArgumentList.Add(('--socket={0}' -f $script:webTailnetSocket)) }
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
			秘密のパスと、許可した端末を保存するファイルのパスを返します(このPCの、ユーザー専用のフォルダ。コンテナでは、container-data)。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ()
	if ($script:webContainer) { return (Join-Path $script:containerDir 'remote.json') }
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

#----------------------------------------------------------------------
# 合言葉での許可(コンテナ)
#----------------------------------------------------------------------
function Approve-WebRemoteDevice {
	<#
		.SYNOPSIS
			コンテナのログに出る、合言葉付きのURLを開いた端末に、「操作と設定」を許可します。

		.DESCRIPTION
			NASなどには、最初の1台を許可する画面がないためです。合言葉は、Dockerを動かしているPCで画面を開くときと同じもので、知っている人は、もともとすべての操作ができます。

		.PARAMETER Address
			端末のアドレス(要求のPeer)。

		.OUTPUTS
			[Boolean]
			許可してあるか、許可できたら$true。
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)][String]$Address)
	$device = Get-WebRemoteDevice -Address $Address
	if ($null -eq $device) { return $false }
	$saved = @($script:webRemoteSaved.Devices).Where({ $_.id -ceq $device.id })
	if (($saved.Count -gt 0) -and $saved[0].all) { return $true }
	Add-WebRemotePending -Address $Address | Out-Null
	return (Set-WebRemoteDevice -Id $device.id -Right @('video', 'all' ; if (($saved.Count -gt 0) -and $saved[0].ai) { 'ai' }))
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
			「名前:ポート番号」をキーにしたものも、同じように返す。TailscaleでのこのPCの名前を変えると、設定は前の名前のまま残り、新しい名前では開けないため、開けるかどうかは、こちらで確かめる。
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
		$key = ([String]$name).ToLowerInvariant()
		$handlers = $data['Web'][$name]['Handlers']
		$ports[$key] = ''
		if (($handlers -isnot [System.Collections.IDictionary]) -or ($handlers.Count -ne 1) -or !$handlers.Contains('/')) { continue }
		# インターネットに公開しているもの(tailscale funnel)は、使わない
		if (($data['AllowFunnel'] -is [System.Collections.IDictionary]) -and $data['AllowFunnel'][$name]) { continue }
		$proxy = [String]$handlers['/']['Proxy']
		if ($proxy -match ('\Ahttp://(127\.0\.0\.1|localhost):{0}(/|\z)' -f $script:webRemotePort)) { $ports[$key] = $proxy }
	}
	# 同じポートを複数の名前で使っているときは、すべてTVerRecの中継なら、TVerRecの中継とする
	foreach ($group in @($ports.Keys.Where({ $_.Contains(':') }) | Group-Object -Property { $_.Split(':')[-1] })) {
		$proxies = @($group.Group.ForEach({ $ports[$_] }))
		$ports[$group.Name] = if ($proxies -contains '') { '' } else { $proxies[0] }
	}
	return $ports
}

#----------------------------------------------------------------------
# このPCの名前
#----------------------------------------------------------------------
function Get-WebTailscaleName {
	<#
		.SYNOPSIS
			Tailscaleの状態から、このPCの名前(mini.example.ts.netの形)を取り出します。

		.PARAMETER Status
			tailscale status --jsonの内容。調べられなかったときは$null。

		.OUTPUTS
			[String]
			小文字にそろえた名前。なければ、空文字列。
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowNull()]$Status)
	if (($null -eq $Status) -or ($Status['Self'] -isnot [System.Collections.IDictionary])) { return '' }
	return ([String]$Status['Self']['DNSName']).TrimEnd('.').ToLowerInvariant()
}

#----------------------------------------------------------------------
# 中継の設定を調べるときのキー
#----------------------------------------------------------------------
function Get-WebRemoteServeKey {
	<#
		.SYNOPSIS
			ほかの端末が使う名前を、Get-WebTailscaleServeの「名前:ポート番号」のキーにします。

		.PARAMETER HostName
			ほかの端末が使う名前。443のときは、ポート番号を省いてある。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$HostName)
	if ($HostName -match ':\d+\z') { return $HostName }
	return ('{0}:443' -f $HostName)
}

#----------------------------------------------------------------------
# 名前が変わったかどうか
#----------------------------------------------------------------------
function Test-WebRemoteRenamed {
	<#
		.SYNOPSIS
			使えるようにしたあとで、TailscaleでのこのPCの名前が変わったかどうかを返します。

		.PARAMETER Status
			tailscale status --jsonの内容。省略すると、調べます。

		.OUTPUTS
			[Boolean]
			変わっていれば$true。いまの名前を調べられなければ$false。
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $false)][AllowNull()]$Status = (Get-WebTailscaleData -Arguments 'status', '--json', '--peers=false'))
	$name = Get-WebTailscaleName -Status $Status
	return ($name -and ((([String]$script:webRemoteSaved.Host) -replace ':\d+\z') -cne $name))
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
			status(missing: Tailscaleが入っていない、stopped: Tailscaleが動いていない、off: まだ使えるようにしていない、on: 使える、
			renamed: 使えるようにしたあとで、TailscaleでのこのPCの名前が変わり、今までのURLでは開けない。
			コンテナでは、starting: 準備している、login: ログインが必要、consent: HTTPSの許可が必要、approval: 管理者の承認が必要、failed: 設定できない、もある)、
			link(ログインか許可のために開くURL)、url(ほかの端末で開くURL)、oldUrl(renamedのときの、今までのURL)、urls(設定に書いた名前で開く、合言葉付きのURL)、canChange、pending、devices。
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
	elseif ($script:webContainer) {
		if ($null -ne $script:webTailnet) {
			$state.status = $script:webTailnet.Status
			$state.link = $script:webTailnet.Link
			if ($state.status -eq 'on') { $state.url = 'https://{0}/' -f $savedHost }
		}
	} else {
		$tailscale = Get-WebTailscaleData -Arguments 'status', '--json', '--peers=false'
		if (($null -eq $tailscale) -or ([String]$tailscale['BackendState'] -ne 'Running')) { $state.status = 'stopped' }
		elseif ($savedHost -and ($null -ne $script:webRemoteRelay)) {
			$ports = Get-WebTailscaleServe
			if (($null -ne $ports) -and ([String]$ports[(Get-WebRemoteServeKey -HostName $savedHost)] -ceq (Get-WebRemoteTarget))) {
				# 名前が変わっても、Tailscaleの設定は前の名前のまま残る。前の名前では開けないので、使えるとは表示しない
				if (Test-WebRemoteRenamed -Status $tailscale) {
					$state.status = 'renamed'
					$state.oldUrl = 'https://{0}/' -f $savedHost
				} else {
					$state.status = 'on'
					$state.url = 'https://{0}/' -f $savedHost
				}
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
	$name = Get-WebTailscaleName -Status $tailscale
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
		if (($null -ne $ports) -and ([String]$ports[('{0}:{1}' -f $name, $port)] -ceq (Get-WebRemoteTarget))) { return @{} }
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

		.DESCRIPTION
			TailscaleでのこのPCの名前が変わっていると、前の名前の設定は「off」では消せません。前の名前では開けないので、残したまま、TVerRecの中継だけをやめます。

		.OUTPUTS
			[Hashtable]
			成功したら空。失敗したら、error(画面に出す説明)。
	#>
	[OutputType([Hashtable])]
	Param ()
	$port = if ([String]$script:webRemoteSaved.Host -match ':(\d+)\z') { $Matches[1] } else { '443' }
	$key = Get-WebRemoteServeKey -HostName ([String]$script:webRemoteSaved.Host)
	$target = Get-WebRemoteTarget
	$ports = Get-WebTailscaleServe
	if (($null -ne $ports) -and ([String]$ports[$key] -ceq $target)) {
		$served = Invoke-WebTailscale -Arguments 'serve', ('--https={0}' -f $port), 'off' -TimeoutSec 10
		$ports = Get-WebTailscaleServe
		if (($null -eq $ports) -or ([String]$ports[$key] -ceq $target -and !(Test-WebRemoteRenamed))) { return @{ error = ($script:msg.WebRemoteFailed -f $served.Text.Replace($script:webRemoteSaved.Secret, '…')) } }
	}
	$script:webRemoteSaved.Host = ''
	Save-WebRemoteSaved | Out-Null
	Update-WebRemoteHost
	$script:webRemotePending.Clear()
	if ($script:webRemoteHosts.Count -eq 0) { Stop-WebRemote }
	return @{}
}

#endregion Tailscaleの設定

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region コンテナの中のTailscale

#----------------------------------------------------------------------
# プログラムを裏で動かす
#----------------------------------------------------------------------
function Start-WebTailnetProcess {
	<#
		.SYNOPSIS
			Tailscaleのプログラムを、出力を捨てて、裏で動かします。

		.PARAMETER Path
			プログラムのパス。

		.PARAMETER Arguments
			渡す引数。

		.OUTPUTS
			[System.Diagnostics.Process]
			動かしたプログラム。動かせなければ$null。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'コンテナの中で、TVerRecだけが使うプログラムを動かす')]
	[OutputType([System.Diagnostics.Process])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][String[]]$Arguments
	)
	$startInfo = [System.Diagnostics.ProcessStartInfo]::new('/bin/sh')
	foreach ($argument in @('-c', 'exec "$0" "$@" > /dev/null 2>&1 < /dev/null', $Path) + $Arguments) { $startInfo.ArgumentList.Add($argument) }
	$startInfo.UseShellExecute = $false
	try { return [System.Diagnostics.Process]::Start($startInfo) }
	catch {
		Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
		return $null
	}
}

#----------------------------------------------------------------------
# プログラムを止める
#----------------------------------------------------------------------
function Stop-WebTailnetProcess {
	<#
		.SYNOPSIS
			Start-WebTailnetProcessで動かしたプログラムを止めます。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'TVerRecが動かしたプログラムだけを止める')]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][AllowNull()][System.Diagnostics.Process]$Process)
	if ($null -eq $Process) { return }
	try {
		if (!$Process.HasExited) {
			# ほかの端末に、つながらなくなったことが伝わるように、先に終了を頼む
			& kill -TERM $Process.Id 2>$null
			if (!$Process.WaitForExit(3000)) { $Process.Kill() }
		}
	} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	$Process.Dispose()
}

#----------------------------------------------------------------------
# 使うかどうか
#----------------------------------------------------------------------
function Test-WebTailnetWanted {
	<#
		.SYNOPSIS
			コンテナを起動したときに、Tailscaleも動かすかどうかを返します。

		.DESCRIPTION
			前に使えるようにしてあるか、環境変数(TVERREC_TAILSCALE)で頼まれていれば動かします。
			環境変数は、ブラウザーのない機器で、画面を一度も開かずに始めるためのものです。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ()
	return ([Boolean]$script:webRemoteSaved.Host -or ([String]$env:TVERREC_TAILSCALE -in '1', 'true', 'yes', 'on'))
}

#----------------------------------------------------------------------
# 名前
#----------------------------------------------------------------------
function Get-WebTailnetName {
	<#
		.SYNOPSIS
			Tailscaleでの、このコンテナの名前を返します。

		.DESCRIPTION
			コンテナに名前(hostname)を付けていないと、作り直すたびに変わる文字列になり、ほかの端末で開くURLも変わってしまうので、代わりにtverrecを使います。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ()
	$name = [System.Environment]::MachineName
	return $(if ($name -match '\A[0-9a-f]{12}\z') { 'tverrec' } else { $name })
}

#----------------------------------------------------------------------
# 開始
#----------------------------------------------------------------------
function Start-WebTailnet {
	<#
		.SYNOPSIS
			コンテナの中のTailscaleを使い始めます。続きは、Update-WebTailnetが進めます。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面のボタンか、コンテナの起動時に呼び出す')]
	[OutputType([Void])]
	Param ()
	if (($null -ne $script:webTailnet) -or !(Get-WebTailscalePath)) { return }
	$script:webTailnet = @{ Status = 'starting' ; Link = '' ; Shown = '' ; Service = $null ; Login = $null ; LinkAt = [DateTime]::MinValue ; NextAt = [DateTime]::MinValue }
}

#----------------------------------------------------------------------
# 終了
#----------------------------------------------------------------------
function Stop-WebTailnet {
	<#
		.SYNOPSIS
			コンテナの中のTailscaleを止めます。ログインした状態は残すので、次はログインせずに使えます。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面のボタンか、コンテナの終了時に呼び出す')]
	[OutputType([Void])]
	Param ()
	if ($null -eq $script:webTailnet) { return }
	foreach ($name in 'Login', 'Service') { Stop-WebTailnetProcess -Process $script:webTailnet[$name] }
	$script:webTailnet = $null
}

#----------------------------------------------------------------------
# 状態の変化
#----------------------------------------------------------------------
function Set-WebTailnetStatus {
	<#
		.SYNOPSIS
			画面に出す状態を変え、利用者にしてもらうことがあれば、コンテナのログにも出します。

		.PARAMETER Status
			状態(Get-WebRemoteStateのstatus)。

		.PARAMETER Link
			ログインか許可のために開くURL。

		.PARAMETER Detail
			設定できなかったときの説明。

		.PARAMETER Wait
			次に確かめるまでの秒数。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'GUIの中だけで使う変数を変えるだけで、システムの状態は変更しない')]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$Status,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Link = '',
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Detail = '',
		[Parameter(Mandatory = $true)][Int]$Wait
	)
	$script:webTailnet.Status = $Status
	$script:webTailnet.Link = $Link
	$script:webTailnet.NextAt = [DateTime]::UtcNow.AddSeconds($Wait)
	$message = switch ($Status) {
		'login' { $script:msg.WebTailnetLogLogin -f $Link }
		'consent' { $script:msg.WebTailnetLogConsent -f $Link }
		'approval' { $script:msg.WebTailnetLogApproval }
		'failed' { $Detail }
		# ほかの端末を許可する画面を開けないこともあるので、開くだけで許可されるURLを出す
		'on' { $script:msg.WebTailnetLogOn -f ('https://{0}/?token={1}' -f $script:webRemoteSaved.Host, $script:webToken) }
		default { '' }
	}
	if (!$message -or ($message -ceq $script:webTailnet.Shown)) { return }
	$script:webTailnet.Shown = $message
	[Console]::WriteLine($message)
}

#----------------------------------------------------------------------
# 続きを進める
#----------------------------------------------------------------------
function Update-WebTailnet {
	<#
		.SYNOPSIS
			コンテナの中のTailscaleの状態を確かめ、起動、ログイン、ほかの端末への中継の設定を、順に進めます。

		.DESCRIPTION
			GUIの処理の繰り返し(gui_web.ps1)から呼び出します。画面を止めないように、確かめる時刻になっていなければ、何もしません。
			使えるようになったあとも、ときどき確かめます(Tailscaleのログインには期限があり、切れると、もう一度ログインが必要なため)。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'コンテナの中で、TVerRecだけが使うTailscaleを設定する')]
	[OutputType([Void])]
	Param ()
	$tailnet = $script:webTailnet
	if (($null -eq $tailnet) -or ([DateTime]::UtcNow -lt $tailnet.NextAt)) { return }
	$commandPath = Get-WebTailscalePath
	if (($null -eq $tailnet.Service) -or $tailnet.Service.HasExited) {
		# 起動してもすぐに終わるときは、間を空けてやり直す
		$wait = if ($null -eq $tailnet.Service) { 1 } else { 30 }
		$tailnet.Service = Start-WebTailnetProcess -Path ('{0}d' -f $commandPath) -Arguments '--tun=userspace-networking', ('--statedir={0}' -f (Join-Path $script:containerDir 'tailscale')), ('--socket={0}' -f $script:webTailnetSocket)
		Set-WebTailnetStatus -Status 'starting' -Wait $wait
		return
	}
	$data = Get-WebTailscaleData -Arguments 'status', '--json', '--peers=false'
	$backend = if ($null -ne $data) { [String]$data['BackendState'] } else { '' }
	switch ($backend) {
		'Running' {
			Stop-WebTailnetProcess -Process $tailnet.Login
			$tailnet.Login = $null
			$savedHost = [String]$script:webRemoteSaved.Host
			$name = Get-WebTailscaleName -Status $data
			$ports = Get-WebTailscaleServe
			$isReady = $savedHost -and (($savedHost -replace ':\d+\z') -ceq $name) -and ($null -ne $script:webRemoteRelay) -and ($null -ne $ports) -and ([String]$ports[(Get-WebRemoteServeKey -HostName $savedHost)] -ceq (Get-WebRemoteTarget))
			$result = if ($isReady) { @{} } else { Enable-WebRemote }
			if (!$result['error']) { Set-WebTailnetStatus -Status 'on' -Wait 300 }
			elseif ($result['link']) { Set-WebTailnetStatus -Status 'consent' -Link $result['link'] -Wait 15 }
			else { Set-WebTailnetStatus -Status 'failed' -Detail $result['error'] -Wait 60 }
		}
		'NeedsMachineAuth' { Set-WebTailnetStatus -Status 'approval' -Wait 15 }
		{ $_ -in 'NeedsLogin', 'Stopped' } {
			$link = [String]$data['AuthURL']
			if ($link) { $tailnet.LinkAt = [DateTime]::UtcNow }
			# ログインが終わるまで待ち続けるコマンドなので、裏で動かして、URLは状態から読む
			# * ログインした直後は、つながるまでの少しの間、URLだけが消える。そこで動かすと、ログインをやり直すことになるので、しばらく待つ
			if (!$link -and (([DateTime]::UtcNow - $tailnet.LinkAt).TotalSeconds -gt 15) -and (($null -eq $tailnet.Login) -or $tailnet.Login.HasExited)) { $tailnet.Login = Start-WebTailnetProcess -Path $commandPath -Arguments ('--socket={0}' -f $script:webTailnetSocket), 'up', ('--hostname={0}' -f (Get-WebTailnetName)) }
			if ($link -match '\Ahttps?://\S+\z') { Set-WebTailnetStatus -Status 'login' -Link $link -Wait 3 } else { Set-WebTailnetStatus -Status 'starting' -Wait 2 }
		}
		default { Set-WebTailnetStatus -Status 'starting' -Wait 2 }
	}
}

#endregion コンテナの中のTailscale
