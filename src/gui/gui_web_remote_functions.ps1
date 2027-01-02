###################################################################################
#
#		ブラウザー版GUIを、ほかの端末から開くための関数
#
###################################################################################
<#
	.SYNOPSIS
		iPadなどのほかの端末から、Tailscaleを通して、GUIを開けるようにする関数を定義します。

	.DESCRIPTION
		次のどちらかのときだけ使います。
		- 画面の「ほかの端末で開く」で、使えるようにしたとき(gui_web_tailscale_functions.ps1)。開ける端末は、1台ずつ許可します。
		- 設定($script:guiRemoteHost)に、このPCのTailscaleでの名前を書いたとき。合言葉を付けたURLで開きます。

			ほかの端末のブラウザー → Tailscale(serve) → 中継(127.0.0.1:8764) → GUI(127.0.0.1:8765)

		TVerRecは、これまでどおり、このPCの中(127.0.0.1)だけで待ち受けます。家のLANやインターネットには開きません。

		中継が必要なのは、GUIの待ち受け(HttpListener)が、宛先の名前(Host)が127.0.0.1ではない要求を、
		TVerRecに渡さずに断るためです。中継は、宛先の名前を書き換え、元の名前を別のヘッダーに入れて、GUIに渡します。
		要求を受け付けるかどうかは、中継ではなく、GUIの側(Test-WebRequestAllowed)で決めます。

		端末の見分け方: 画面から使えるようにしたときは、Tailscaleの中継先を、秘密のパス(http://127.0.0.1:8764/<乱数>)にします。
		このパスで届いた要求だけを、Tailscaleが中継したものと認めて、Tailscaleが付けた端末のアドレス(X-Forwarded-For)を使います。
		パスを知らない、このPCのほかのプログラムが、同じヘッダーを付けて直接送っても、端末のふりはできません。

	.NOTES
		このファイルは、gui_web.ps1から読み込まれます。読み込んだだけでは、何も実行しません。
		gui_web_functions.ps1、gui_web_video_functions.ps1、gui_web_instance_functions.ps1を、先に読み込んでおく必要があります。
#>

Set-StrictMode -Version Latest

#----------------------------------------------------------------------
# 受け付ける名前
#----------------------------------------------------------------------
function Get-WebRemoteHost {
	<#
		.SYNOPSIS
			設定($script:guiRemoteHost)から、ほかの端末が使う、このPCの名前を取り出します。

		.DESCRIPTION
			「;」で区切って、複数書けます。URLの形(https://～/)で書かれていても、名前だけを取り出します。名前として正しくないものは使いません。

		.OUTPUTS
			[String[]]
	#>
	[OutputType([String[]])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	return @($Text.ToLowerInvariant().Split(';').ForEach({ $_.Trim() -replace '\Ahttps://' -replace '/\z' }).Where({ $_ -match '\A[a-z0-9]([a-z0-9.-]*[a-z0-9])?(:\d{1,5})?\z' }))
}

#----------------------------------------------------------------------
# 設定に書いてある名前
#----------------------------------------------------------------------
function Get-WebRemoteSetting {
	<#
		.SYNOPSIS
			設定($script:guiRemoteHost)の内容を返します。設定がなければ、空文字列を返します。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ()
	if (Test-Path Variable:Script:guiRemoteHost) { return [String]$script:guiRemoteHost }
	return ''
}

#----------------------------------------------------------------------
# 受け付ける名前の更新
#----------------------------------------------------------------------
function Update-WebRemoteHost {
	<#
		.SYNOPSIS
			受け付ける名前を、設定に書いてある名前と、画面から使えるようにしたときの名前から、作り直します。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'GUIの中だけで使う変数を変えるだけで、システムの状態は変更しない')]
	[OutputType([Void])]
	Param ()
	$script:webRemoteHosts = @(@(Get-WebRemoteHost -Text (Get-WebRemoteSetting)) + @(if ($script:webRemoteSaved.Host) { $script:webRemoteSaved.Host }) | Select-Object -Unique)
}

#----------------------------------------------------------------------
# 中継する要求の書き換え
#----------------------------------------------------------------------
function ConvertTo-WebRemoteHead {
	<#
		.SYNOPSIS
			要求の先頭(1行目とヘッダー)を、GUIに渡す形に書き換えます。

		.DESCRIPTION
			- Hostを、GUIの待ち受けのアドレスに書き換え、元の名前をX-TVerRec-Hostに入れます。
			- 中継を通ったことを示す合図(X-TVerRec-Gate)を付けます。外から同じ名前のヘッダーが届いても、捨てます。
			- 秘密のパスで届いた要求は、パスから秘密の部分を取り除き、端末のアドレスをX-TVerRec-Peerに入れます。
			  それ以外の要求には、X-TVerRec-Peerを付けません(外から届いた同じ名前のヘッダーも、捨てます)。
			- 1つの接続で1つの要求だけを扱うように、Connection: closeにします。

		.PARAMETER Secret
			Tailscaleの中継先に付けた、秘密のパス。空なら、すべて、合言葉で確かめる要求として扱います。

		.OUTPUTS
			[String]
			書き換えた結果。正しい要求でなければ、空文字列。
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][String]$Head,
		[Parameter(Mandatory = $true)][Int]$TargetPort,
		[Parameter(Mandatory = $true)][String]$Gate,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Secret = ''
	)
	$lines = ($Head -replace '(\r\n)+\z').Split([String[]]"`r`n", [StringSplitOptions]::None)
	if ($lines[0] -cnotmatch '\A([A-Z]+) (/[^ ]*) (HTTP/1\.[01])\z') { return '' }
	$method, $path, $version = $Matches[1], $Matches[2], $Matches[3]
	$isFromTailscale = $Secret -and ($path -cmatch ('\A/{0}(?=[/?]|\z)' -f [Regex]::Escape($Secret)))
	if ($isFromTailscale) {
		$path = $path.Substring($Secret.Length + 1)
		if (!$path.StartsWith('/')) { $path = '/' + $path }
	}
	$hostName = $null
	$peer = $null
	$result = [System.Collections.Generic.List[String]]::new()
	$result.Add(('{0} {1} {2}' -f $method, $path, $version))
	foreach ($line in ($lines | Select-Object -Skip 1)) {
		if ($line -notmatch "\A([!#$%&'*+.^_``|~0-9A-Za-z-]+):[ \t]*([^\r\n]*?)[ \t]*\z") { return '' }
		$name, $value = $Matches[1], $Matches[2]
		if ($name -eq 'Host') {
			if ($null -ne $hostName) { return '' }
			$hostName = $value
		} elseif ($name -eq 'X-Forwarded-For') {
			if ($null -ne $peer) { return '' }
			$peer = $value
		} elseif ($name -notin 'Connection', 'Keep-Alive', 'Proxy-Connection', 'Upgrade', 'Expect', 'X-TVerRec-Host', 'X-TVerRec-Gate', 'X-TVerRec-Peer') { $result.Add($line) }
	}
	if ([String]::IsNullOrEmpty($hostName)) { return '' }
	if ($isFromTailscale) {
		# どの端末か分からない要求は、合言葉の要求としても扱わずに、断る
		if ([String]$peer -notmatch '\A[0-9A-Fa-f.:]{2,45}\z') { return '' }
		$result.Add(('X-TVerRec-Peer: {0}' -f $peer))
	}
	$result.Add(('Host: 127.0.0.1:{0}' -f $TargetPort))
	$result.Add(('X-TVerRec-Host: {0}' -f $hostName))
	$result.Add(('X-TVerRec-Gate: {0}' -f $Gate))
	$result.Add('Connection: close')
	return (($result -join "`r`n") + "`r`n`r`n")
}

#----------------------------------------------------------------------
# 中継(別の実行空間で動かす)
#----------------------------------------------------------------------
function Invoke-WebRemoteRelay {
	<#
		.SYNOPSIS
			届いた要求を書き換えてGUIに渡し、GUIの応答を返します。Stopが$trueになるまで続けます。

		.PARAMETER Listener
			待ち受けを始めてある、TcpListener。

		.PARAMETER TargetPort
			GUIのポート番号。

		.PARAMETER Gate
			中継を通ったことを示す合図。

		.PARAMETER Secret
			Tailscaleの中継先に付けた、秘密のパス。

		.PARAMETER Shared
			Stop(終わるかどうか)を持つ、共有の入れ物。

		.PARAMETER HeadSec
			接続してから、要求の先頭が届くまで待つ秒数。

		.PARAMETER MaxConnection
			同時に中継する接続の上限。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)]$Listener,
		[Parameter(Mandatory = $true)][Int]$TargetPort,
		[Parameter(Mandatory = $true)][String]$Gate,
		[Parameter(Mandatory = $true)][String]$Secret,
		[Parameter(Mandatory = $true)][Hashtable]$Shared,
		[Parameter(Mandatory = $false)][Int]$HeadSec = 15,
		[Parameter(Mandatory = $false)][Int]$MaxConnection = 100
	)
	# 要求の先頭を、文字と1バイトずつ対応させて扱う(日本語などのバイト列を変えないため)
	# * [System.Text.Encoding]::Latin1は、PowerShell 7.0にない
	$latin1 = [System.Text.Encoding]::GetEncoding(28591)
	$links = [System.Collections.Generic.List[Object]]::new()
	$accept = $null
	try {
		while (!$Shared.Stop) {
			if (($null -eq $accept) -and ($links.Count -lt $MaxConnection)) { $accept = $Listener.AcceptTcpClientAsync() }
			if (($null -ne $accept) -and $accept.IsCompleted) {
				if ($accept.Status -eq 'RanToCompletion') {
					$client = $accept.Result
					$client.NoDelay = $true
					$link = @{ Step = 'head' ; Client = $client ; Server = $null ; Buffer = [Byte[]]::new(65536) ; Count = 0 ; Bytes = $null ; Since = [DateTime]::UtcNow ; Tasks = @() }
					$link.Tasks = @($client.GetStream().ReadAsync($link.Buffer, 0, $link.Buffer.Length))
					$links.Add($link)
				}
				$accept = $null
				continue
			}
			foreach ($link in $links.ToArray()) {
				$isOpen = $true
				try {
					if (@($link.Tasks).Where({ $_.IsCompleted }).Count -eq 0) {
						if (($link.Step -eq 'relay') -or (([DateTime]::UtcNow - $link.Since).TotalSeconds -lt $HeadSec)) { continue }
						throw 'timeout'
					}
					switch ($link.Step) {
						'head' {
							$readBytes = $link.Tasks[0].GetAwaiter().GetResult()
							if ($readBytes -le 0) { throw 'closed' }
							$link.Count += $readBytes
							$text = $latin1.GetString($link.Buffer, 0, $link.Count)
							$headLength = $text.IndexOf("`r`n`r`n", [StringComparison]::Ordinal) + 4
							if ($headLength -lt 4) {
								if ($link.Count -ge $link.Buffer.Length) { throw 'too long' }
								$link.Tasks = @($link.Client.GetStream().ReadAsync($link.Buffer, $link.Count, $link.Buffer.Length - $link.Count))
								break
							}
							$head = ConvertTo-WebRemoteHead -Head $text.Substring(0, $headLength) -TargetPort $TargetPort -Gate $Gate -Secret $Secret
							if (!$head) { throw 'bad request' }
							# 先頭と一緒に届いた、本文の始まりも渡す
							$link.Bytes = $latin1.GetBytes($head + $text.Substring($headLength))
							$link.Server = [System.Net.Sockets.TcpClient]::new([System.Net.Sockets.AddressFamily]::InterNetwork)
							$link.Server.NoDelay = $true
							$link.Tasks = @($link.Server.ConnectAsync([System.Net.IPAddress]::Loopback, $TargetPort))
							$link.Step = 'connect'
						}
						'connect' {
							$link.Tasks[0].GetAwaiter().GetResult() | Out-Null
							$link.Tasks = @($link.Server.GetStream().WriteAsync($link.Bytes, 0, $link.Bytes.Length))
							$link.Step = 'send'
						}
						'send' {
							$link.Tasks[0].GetAwaiter().GetResult() | Out-Null
							$link.Bytes = $null
							$link.Buffer = $null
							# ここからは、両方向とも、.NETに任せて流す(どちらかが切れたら終わり)
							$link.Tasks = @($link.Server.GetStream().CopyToAsync($link.Client.GetStream()), $link.Client.GetStream().CopyToAsync($link.Server.GetStream()))
							$link.Step = 'relay'
						}
						'relay' { $isOpen = $false }
					}
				} catch { $isOpen = $false }
				if (!$isOpen) {
					$link.Client.Dispose()
					if ($null -ne $link.Server) { $link.Server.Dispose() }
					$links.Remove($link) | Out-Null
				}
			}
			$tasks = [System.Threading.Tasks.Task[]](@(if ($null -ne $accept) { $accept }) + @($links.ToArray().ForEach({ $_.Tasks })))
			if ($tasks.Count -gt 0) { [System.Threading.Tasks.Task]::WaitAny($tasks, 1000) | Out-Null }
		}
	} finally {
		$Listener.Stop()
		foreach ($link in $links) {
			$link.Client.Dispose()
			if ($null -ne $link.Server) { $link.Server.Dispose() }
		}
	}
}

#----------------------------------------------------------------------
# 中継の開始
#----------------------------------------------------------------------
function Start-WebRemote {
	<#
		.SYNOPSIS
			設定に名前があるか、画面から使えるようにしてあれば、中継を始めます。

		.DESCRIPTION
			ほかの端末で使う合言葉は、起動し直しても変わらないように、このPCの、ユーザー専用のフォルダに保存します
			(このPCで開くときの合言葉とは別のもので、中継を通った要求にだけ使えます)。
			合言葉を変えたいときは、そのファイルを削除して、TVerRecを起動し直します。

		.PARAMETER Port
			中継が待ち受けるポート番号。tailscale serveに指定する番号なので、使用中でも、ほかの番号には変えません。

		.PARAMETER TargetPort
			GUIのポート番号。

		.OUTPUTS
			[Boolean]
			始められたら$true。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'gui_web.ps1の起動時にのみ呼び出す')]
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $true)][Int]$Port,
		[Parameter(Mandatory = $true)][Int]$TargetPort,
		[Parameter(Mandatory = $false)][String]$TokenPath = $(if ($script:webContainer) { Join-Path $script:containerDir 'remote_token.txt' } else { (Get-WebInstanceFilePath) -replace 'gui-([0-9a-f]+)\.json\z', 'remote-$1.txt' })
	)
	$script:webRemotePort = $Port
	$script:webRemoteTargetPort = $TargetPort
	$script:webRemoteSaved = Get-WebRemoteSaved
	Update-WebRemoteHost
	if ($script:webRemoteHosts.Count -eq 0) { return $false }
	$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $Port)
	try { $listener.Start() }
	catch {
		Write-Warning ($script:msg.WebGuiRemoteFailed -f $Port, $_.Exception.Message)
		$script:webRemoteHosts = @()
		return $false
	}
	$script:webRemoteToken = Get-WebSavedToken -Path $TokenPath -Default (New-WebToken)
	$script:webRemoteGate = New-WebToken
	$script:webRemoteShared = [Hashtable]::Synchronized(@{ Stop = $false })
	$script:webRemoteRelay = Start-WebBackground -Name 'Invoke-WebRemoteRelay', 'ConvertTo-WebRemoteHead' -Arguments @{
		Listener = $listener ; TargetPort = $TargetPort ; Gate = $script:webRemoteGate ; Secret = $script:webRemoteSaved.Secret ; Shared = $script:webRemoteShared
	}
	return $true
}

#----------------------------------------------------------------------
# ほかの端末で開くURL
#----------------------------------------------------------------------
function Get-WebRemoteUrl {
	<#
		.SYNOPSIS
			設定($script:guiRemoteHost)に書いた名前で開くための、合言葉付きのURLを返します。中継を使っていなければ、空の配列を返します。

		.OUTPUTS
			[String[]]
	#>
	[OutputType([String[]])]
	Param ()
	if ($null -eq $script:webRemoteRelay) { return @() }
	return @((Get-WebRemoteHost -Text (Get-WebRemoteSetting)).ForEach({ 'https://{0}/?token={1}' -f $_, $script:webRemoteToken }))
}

#----------------------------------------------------------------------
# 中継の終了
#----------------------------------------------------------------------
function Stop-WebRemote {
	<#
		.SYNOPSIS
			中継を止めます。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'GUIの終了時にのみ呼び出す')]
	[OutputType([Void])]
	Param ()
	if ($null -eq $script:webRemoteRelay) { return }
	$script:webRemoteShared.Stop = $true
	$script:webRemoteRelay.Handle.AsyncWaitHandle.WaitOne(3000) | Out-Null
	try { $script:webRemoteRelay.PowerShell.Stop() ; $script:webRemoteRelay.PowerShell.Dispose() }
	catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	$script:webRemoteRelay = $null
	$script:webRemoteHosts = @()
}
