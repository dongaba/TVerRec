###################################################################################
#
#		GUI(ブラウザー版)関数スクリプト(Webサーバー)
#
###################################################################################
<#
	.SYNOPSIS
		ブラウザーで表示するGUI(gui_web.ps1)の、要求を受け取って応答を返すための関数を定義します。

	.DESCRIPTION
		HttpListenerでの待ち受け、アクセスの確認、要求の振り分けを扱います。
		要求の振り分け(Invoke-WebRequestHandler)は、HttpListenerに依存しない要求のオブジェクトを受け取り、
		応答のオブジェクトを返します。待ち受けを開始しなくても、テストできます。

	.NOTES
		このファイルは、gui_web_functions.ps1から読み込まれます。読み込んだだけでは、何も実行しません。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 要求と応答

#----------------------------------------------------------------------
# 応答のオブジェクトの作成
#----------------------------------------------------------------------
function New-WebResponse {
	<#
		.SYNOPSIS
			応答のオブジェクト(状態コード、内容の種類、本文、追加のヘッダー)を作ります。
			大きなファイルを送るときは、本文の代わりに、送り始める位置まで進めたStreamと、送る長さを渡します。

		.OUTPUTS
			[PSCustomObject]
			Status、ContentType、Bytes、Headers、Stream、StreamLengthを持つオブジェクト。Send-WebResponseに渡します。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'オブジェクトを作るだけで、システムの状態は変更しない')]
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $false)][Int]$Status = 200,
		[Parameter(Mandatory = $false)][String]$ContentType = 'application/json; charset=utf-8',
		[Parameter(Mandatory = $false)][AllowEmptyCollection()][Byte[]]$Bytes = [Byte[]]::new(0),
		[Parameter(Mandatory = $false)][Hashtable]$Headers = @{},
		[Parameter(Mandatory = $false)][AllowNull()]$Stream = $null,
		[Parameter(Mandatory = $false)][Int64]$StreamLength = 0
	)
	return [PSCustomObject]@{ Status = $Status ; ContentType = $ContentType ; Bytes = $Bytes ; Headers = $Headers ; Stream = $Stream ; StreamLength = $StreamLength }
}

function New-WebJsonResponse {
	<#
		.SYNOPSIS
			内容をJSONにした応答のオブジェクトを作ります。

		.PARAMETER HideSecret
			ほかの端末に送るときに付けます。実行ログなどに認証情報が含まれていれば、取り除きます。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'オブジェクトを作るだけで、システムの状態は変更しない')]
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)]$Data,
		[Parameter(Mandatory = $false)][Int]$Status = 200,
		[Switch]$HideSecret
	)
	$json = ConvertTo-Json -InputObject $Data -Depth 8 -Compress
	if ($HideSecret) { $json = Hide-WebMcpSecret -Text $json }
	return (New-WebResponse -Status $Status -Bytes ([System.Text.Encoding]::UTF8.GetBytes($json)))
}

function New-WebTextResponse {
	<#
		.SYNOPSIS
			文字列をそのまま返す応答のオブジェクトを作ります。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'オブジェクトを作るだけで、システムの状態は変更しない')]
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		[Parameter(Mandatory = $false)][Int]$Status = 200
	)
	return (New-WebResponse -Status $Status -ContentType 'text/plain; charset=utf-8' -Bytes ([System.Text.Encoding]::UTF8.GetBytes($Text)))
}

#----------------------------------------------------------------------
# 要求が、このGUIの画面から来たものかどうかの確認
#----------------------------------------------------------------------
function Test-WebRequestAllowed {
	<#
		.SYNOPSIS
			要求の宛先と送り元が、このGUIのものかどうかを返します。

		.DESCRIPTION
			別のサイトのページが、ブラウザーを通してこのGUIを操作するのを防ぎます。
			- Host: 別の名前でこのPCを指すサイトからの要求(DNSリバインディング)を防ぐため、このGUIのアドレス以外は断ります。
			- Origin: 別のサイトのページからの要求を防ぐため、付いていれば、このGUIのアドレスかどうかを確かめます。
			ほかの端末から、中継を通って届いた要求(RemoteHostがあるもの)は、設定した名前(httpsだけ)かどうかを、同じように確かめます。
			インターネットへの公開(tailscale funnel)を通った要求は、名前が合っていても断ります。
			- Sec-Fetch-Site: 操作の要求(/api/と/mcp)では、ブラウザーが「別のサイトから」と知らせてきたものを断ります。

		.PARAMETER Request
			ConvertTo-WebRequestが返す要求のオブジェクト。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)]$Request)
	if ($Request.RemoteHost) {
		if ($Request.IsFunnel -or ([String]$Request.RemoteHost -notin $script:webRemoteHosts)) { return $false }
		if ($Request.Origin -and ([String]$Request.Origin -ne ('https://{0}' -f $Request.RemoteHost))) { return $false }
	} elseif ($script:webContainer) {
		# コンテナでは、PC側のポート番号が、docker-compose.yamlの設定で変わるので、番号は問わない。送り元は、宛先と同じかどうかで確かめる
		if ([String]$Request.Host -notmatch '\A(127\.0\.0\.1|localhost)(:\d{1,5})?\z') { return $false }
		if ($Request.Origin -and ([String]$Request.Origin -ne ('http://{0}' -f $Request.Host))) { return $false }
	} else {
		if ([String]$Request.Host -notin $script:webAllowedHosts) { return $false }
		if ($Request.Origin -and ([String]$Request.Origin -notin $script:webAllowedOrigins)) { return $false }
	}
	if ((([String]$Request.Path).StartsWith('/api/') -or ([String]$Request.Path -cin '/mcp', '/mcp/basic')) -and $Request.FetchSite -and ([String]$Request.FetchSite -ne 'same-origin')) { return $false }
	return $true
}

#----------------------------------------------------------------------
# 要求に、合言葉が付いているかどうかの確認
#----------------------------------------------------------------------
function Test-WebRequestAuthorized {
	<#
		.SYNOPSIS
			要求を受け付けてよい相手かどうかを返します。

		.DESCRIPTION
			Cookieの合言葉が、TVerRecの合言葉と一致するかどうかを確かめます。ほかの端末からの要求には、専用の合言葉を使います。
			Tailscaleが端末を知らせてきた要求(Peerがあるもの)は、合言葉ではなく、画面を開くことを許可した端末かどうかで決めます(「AIとつなぐ」だけを許可した端末は、ここでは受け付けません)。

		.PARAMETER Request
			ConvertTo-WebRequestが返す要求のオブジェクト。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)]$Request)
	if ($Request.Peer) { return (Test-WebRemoteDevice -Address $Request.Peer -Right video) }
	if ([String]::IsNullOrEmpty([String]$Request.Token)) { return $false }
	return ([String]$Request.Token -ceq $(if ($Request.RemoteHost) { $script:webRemoteToken } else { $script:webToken }))
}

#----------------------------------------------------------------------
# HttpListenerの要求から、要求のオブジェクトへの変換
#----------------------------------------------------------------------
function ConvertTo-WebRequest {
	<#
		.SYNOPSIS
			HttpListenerが受け取った要求から、振り分けに使う項目だけを取り出したオブジェクトを作ります。

		.PARAMETER Context
			HttpListenerContext。

		.PARAMETER MaxBodyBytes
			受け取る本文の大きさの上限。超えた場合は、読み取りをやめて、BodyTooLargeを$trueにします。

		.OUTPUTS
			[PSCustomObject]
			Method、Path、Query、Host、Origin、FetchSite、ClientHeader、Token、Body、BodyTooLarge、Range、IfRange、
			Authorization・ContentType・McpVersion・McpMethod・McpName(AI専用の窓口で使うヘッダー)、
			RemoteHost(中継を通った要求の、元の宛先。このPCからの要求では空)、
			Peer(Tailscaleが知らせてきた、端末のアドレス。合言葉で確かめる要求では空)、IsFunnelを持つオブジェクト。
	#>
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)]$Context,
		[Parameter(Mandatory = $false)][Int]$MaxBodyBytes = 32MB
	)
	$source = $Context.Request
	$query = @{}
	foreach ($key in $source.QueryString.AllKeys) { if ($null -ne $key) { $query[$key] = [String]$source.QueryString[$key] } }
	# 中継の合図は、起動ごとに変わる乱数なので、ほかからは付けられない
	$isRemote = $script:webRemoteGate -and ([String]$source.Headers['X-TVerRec-Gate'] -ceq $script:webRemoteGate)
	$cookie = $source.Cookies[$(if ($isRemote) { $script:webRemoteCookieName } else { $script:webCookieName })]
	$body = ''
	$isBodyTooLarge = $false
	if ($source.HasEntityBody) {
		if ($source.ContentLength64 -gt $MaxBodyBytes) { $isBodyTooLarge = $true }
		else {
			$buffer = [Byte[]]::new(65536)
			$memory = [System.IO.MemoryStream]::new()
			try {
				while (($readBytes = $source.InputStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
					$memory.Write($buffer, 0, $readBytes)
					if ($memory.Length -gt $MaxBodyBytes) { $isBodyTooLarge = $true ; break }
				}
				if (!$isBodyTooLarge) { $body = [System.Text.Encoding]::UTF8.GetString($memory.ToArray()) }
			} finally { $memory.Dispose() }
		}
	}
	return [PSCustomObject]@{
		Method        = [String]$source.HttpMethod
		Path          = [String]$source.Url.AbsolutePath
		Query         = $query
		Host          = [String]$source.UserHostName
		Origin        = [String]$source.Headers['Origin']
		FetchSite     = [String]$source.Headers['Sec-Fetch-Site']
		ClientHeader  = [String]$source.Headers['X-TVerRec']
		Token         = if ($null -ne $cookie) { [String]$cookie.Value } else { '' }
		Body          = $body
		BodyTooLarge  = $isBodyTooLarge
		Range         = [String]$source.Headers['Range']
		IfRange       = [String]$source.Headers['If-Range']
		Authorization = [String]$source.Headers['Authorization']
		ContentType   = [String]$source.ContentType
		McpVersion    = [String]$source.Headers['MCP-Protocol-Version']
		McpMethod     = [String]$source.Headers['Mcp-Method']
		McpName       = [String]$source.Headers['Mcp-Name']
		RemoteHost    = if ($isRemote) { [String]$source.Headers['X-TVerRec-Host'] } else { '' }
		Peer          = if ($isRemote) { [String]$source.Headers['X-TVerRec-Peer'] } else { '' }
		IsFunnel      = [Boolean]$source.Headers['Tailscale-Funnel-Request']
	}
}

#----------------------------------------------------------------------
# 要求の本文(JSON)の読み取り
#----------------------------------------------------------------------
function Get-WebRequestBody {
	<#
		.SYNOPSIS
			要求の本文を、JSONのオブジェクトとして読み取ります。

		.PARAMETER Request
			ConvertTo-WebRequestが返す要求のオブジェクト。

		.OUTPUTS
			[Hashtable]
			本文がJSONのオブジェクトならその内容。本文が空なら空のハッシュテーブル。JSONのオブジェクトとして読めなければ$null。
	#>
	[OutputType([Hashtable])]
	Param ([Parameter(Mandatory = $true)]$Request)
	if ([String]::IsNullOrWhiteSpace([String]$Request.Body)) { return @{} }
	try { $data = [String]$Request.Body | ConvertFrom-Json -AsHashtable -ErrorAction Stop }
	catch { return $null }
	if ($data -isnot [System.Collections.IDictionary]) { return $null }
	return $data
}

#----------------------------------------------------------------------
# 応答の送信
#----------------------------------------------------------------------
function Send-WebResponse {
	<#
		.SYNOPSIS
			応答のオブジェクトの内容を、HttpListenerの応答として送ります。

		.DESCRIPTION
			すべての応答に、キャッシュさせない指定と、他のサイトのページに埋め込ませない・読み込む先をこのGUIに限る指定を付けます。

		.PARAMETER Context
			HttpListenerContext。

		.PARAMETER Response
			New-WebResponseなどが返す応答のオブジェクト。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)]$Context,
		[Parameter(Mandatory = $true)]$Response
	)
	$target = $Context.Response
	$target.StatusCode = $Response.Status
	$target.ContentType = $Response.ContentType
	$target.AddHeader('Cache-Control', 'no-store')
	$target.AddHeader('X-Content-Type-Options', 'nosniff')
	$target.AddHeader('X-Frame-Options', 'DENY')
	$target.AddHeader('Referrer-Policy', 'no-referrer')
	$target.AddHeader('Content-Security-Policy', "default-src 'self'; img-src 'self' data:; base-uri 'none'; form-action 'self'; frame-ancestors 'none'")
	foreach ($name in $Response.Headers.Keys) { $target.AddHeader($name, [String]$Response.Headers[$name]) }
	if ($null -ne $Response.Stream) {
		# 番組は、送り終わるまで時間がかかるので、裏で動く処理に任せる
		$target.ContentLength64 = $Response.StreamLength
		Send-WebStream -Context $Context -Stream $Response.Stream -Length $Response.StreamLength
		return
	}
	$target.ContentLength64 = $Response.Bytes.Length
	if ($Response.Bytes.Length -gt 0) { $target.OutputStream.Write($Response.Bytes, 0, $Response.Bytes.Length) }
	$target.Close()
}

#endregion 要求と応答

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 要求の振り分け

#----------------------------------------------------------------------
# 要求の処理
#----------------------------------------------------------------------
function Invoke-WebRequestHandler {
	<#
		.SYNOPSIS
			要求を確認して、対応する処理を行い、応答のオブジェクトを返します。

		.DESCRIPTION
			次の順に確認します。どれかに当てはまらない要求は、処理を行わずに断ります。
			1. 宛先と送り元が、このGUIのものであること(Test-WebRequestAllowed)
			2. 合言葉がCookieに付いているか、許可した端末であること(起動時に表示したURLを開くと、合言葉がCookieに移ります。/connect、/connect.js、/login.css は除きます)
			3. 「番組を見る」だけを許可した端末なら、番組を見るための要求であること
			4. 表示以外の要求(POST)には、画面が付ける独自のヘッダー(X-TVerRec)があること
			   (他のサイトのページに置かれたフォームなどからは、このヘッダーを付けられません)

		.PARAMETER Request
			ConvertTo-WebRequestが返す要求のオブジェクト。

		.OUTPUTS
			[PSCustomObject]
			New-WebResponseなどが返す応答のオブジェクト。
	#>
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $true)]$Request)
	$method = [String]$Request.Method
	$path = [String]$Request.Path

	if (!(Test-WebRequestAllowed -Request $Request)) { return (New-WebTextResponse -Status 403 -Text 'Forbidden') }
	$isRemote = [Boolean]$Request.RemoteHost
	# AI専用の窓口。画面とは別の方法で、相手を確かめる
	if ($path -cin '/mcp', '/mcp/basic') { return (Invoke-WebMcpRequest -Request $Request) }
	# AIに設定したURLの、最後の「/mcp」が抜けているとき。画面からの要求には、独自のヘッダーが付く。401や404を返すと、AIのアプリがログインなどの別の方法を試して、原因が分かりにくくなる
	if (($method -eq 'POST') -and ($path -cin '/', '/mcp/', '/mcp/basic/') -and !$Request.ClientHeader) { return (New-WebMcpError -Status 403 -Code 403 -Message ([String]$script:msg.McpPathMissing)) }

	# 起動時に開くURL(合言葉付き)。合言葉をCookieに移して、合言葉のないURLに移動させる(合言葉を、アドレスバーや履歴に残さない)
	if (($method -eq 'GET') -and ($path -eq '/') -and $Request.Query.ContainsKey('token')) {
		# 端末で見分けるときは、合言葉を使わない(前に使っていたURLで開かれたら、合言葉のないURLに移動させるだけ)
		# コンテナのログに出したURLで開かれたときだけは、その端末を許可する(許可する画面を開けない機器があるため)
		if ($Request.Peer -and $script:webContainer -and ([String]$Request.Query['token'] -ceq $script:webToken) -and (Approve-WebRemoteDevice -Address $Request.Peer)) { Add-WebActivity -Kind screen -Address $Request.Peer -Action 'device' -Target ([String]$script:msg.WebRemoteRightAll) -Change }
		if ($Request.Peer) { return (New-WebResponse -Status 302 -ContentType 'text/plain; charset=utf-8' -Headers @{ 'Location' = '/' }) }
		if ([String]$Request.Query['token'] -cne $(if ($isRemote) { $script:webRemoteToken } else { $script:webToken })) { return (New-WebTextResponse -Status 403 -Text 'Forbidden') }
		# ほかの端末では、ブラウザーを閉じても、次からそのまま開けるように、Cookieを残す(Max-Ageは、ブラウザーが認める上限の400日)
		$cookie = if ($isRemote) { '{0}={1}; Path=/; HttpOnly; Secure; SameSite=Strict; Max-Age=34560000' -f $script:webRemoteCookieName, $script:webRemoteToken }
		else { '{0}={1}; Path=/; HttpOnly; SameSite=Strict' -f $script:webCookieName, $script:webToken }
		return (New-WebResponse -Status 302 -ContentType 'text/plain; charset=utf-8' -Headers @{ 'Location' = '/' ; 'Set-Cookie' = $cookie })
	}
	# TVerのページから移ってくる、認証情報の受け取り用のページ。ほかのサイトから移ってきたときは、ブラウザーがCookie(SameSite=Strict)を付けないので、合言葉を確認せずに返す
	# このページは、秘密の情報を含まず、設定も変えない。認証情報は、URLの「#」の後ろにあるので、ここには届かない(connect.jsが、ブラウザーの中で読み取る)
	$publicFiles = @{
		'/connect'    = @('connect.html', 'text/html; charset=utf-8')
		'/connect.js' = @('connect.js', 'text/javascript; charset=utf-8')
		'/login.css'  = @('login.css', 'text/css; charset=utf-8')
	}
	if (($method -eq 'GET') -and $publicFiles.ContainsKey($path)) {
		return (New-WebResponse -ContentType $publicFiles[$path][1] -Bytes ([System.IO.File]::ReadAllBytes((Join-Path $script:webDir $publicFiles[$path][0]))))
	}
	$isAuthorized = Test-WebRequestAuthorized -Request $Request
	if ($Request.Peer -and ($method -eq 'GET') -and ($path -eq '/') -and !$isAuthorized) {
		$name = Add-WebRemotePending -Address $Request.Peer
		if ($name) { Add-WebActivity -Kind screen -Address $Request.Peer -Action 'connect' -Result blocked }
		$html = [System.IO.File]::ReadAllText((Join-Path $script:webDir 'wait.html'))
		$text = if (!$name) { $script:msg.WebRemoteUnknown } elseif (Test-WebRemoteDevice -Address $Request.Peer -Right 'ai') { $script:msg.WebRemoteAiOnly } elseif ($script:webContainer) { $script:msg.WebRemoteWaitContainer } else { $script:msg.WebRemoteWait }
		$html = $html.Replace('{text}', [System.Net.WebUtility]::HtmlEncode([String]$text))
		$html = $html.Replace('{name}', [System.Net.WebUtility]::HtmlEncode($name))
		return (New-WebResponse -Status 401 -ContentType 'text/html; charset=utf-8' -Bytes ([System.Text.Encoding]::UTF8.GetBytes($html)))
	}
	if ($isRemote -and ($method -eq 'GET') -and ($path -eq '/') -and !$isAuthorized) {
		# ホーム画面に追加したアイコンで開くと、ブラウザーとは別にCookieを持つことがあるので、合言葉を入力できるようにする
		$html = [System.IO.File]::ReadAllText((Join-Path $script:webDir 'login.html'))
		foreach ($key in 'WebRemoteLoginText', 'WebRemoteLoginToken', 'WebRemoteLoginOpen') { $html = $html.Replace(('{{{0}}}' -f $key), [System.Net.WebUtility]::HtmlEncode([String]$script:msg.$key)) }
		return (New-WebResponse -Status 401 -ContentType 'text/html; charset=utf-8' -Bytes ([System.Text.Encoding]::UTF8.GetBytes($html)))
	}
	if (!$isAuthorized) { return (New-WebTextResponse -Status 401 -Text ('TVerRec: {0}' -f $(if ($script:webContainer) { $script:msg.WebGuiUnauthorizedContainer } else { $script:msg.WebGuiUnauthorized }))) }
	if (($method -ne 'GET') -and ([String]$Request.ClientHeader -ne '1')) { return (New-WebTextResponse -Status 403 -Text 'Forbidden') }
	if ($Request.BodyTooLarge) { return (New-WebJsonResponse -Status 413 -Data @{ error = 'too large' }) }

	# 画面のファイル
	$staticFiles = @{
		'/'              = @('index.html', 'text/html; charset=utf-8')
		'/app.css'       = @('app.css', 'text/css; charset=utf-8')
		'/app.js'        = @('app.js', 'text/javascript; charset=utf-8')
		'/logo.png'      = @('../img/TVerRec-Logo-Small.png', 'image/png')
		'/logo-dark.png' = @('../img/TVerRec-Logo-Small-Dark.png', 'image/png')
		'/icon.png'      = @('../img/TVerRec-Icon.png', 'image/png')
	}
	if (($method -eq 'GET') -and $staticFiles.ContainsKey($path)) {
		$file = Join-Path $script:webDir $staticFiles[$path][0]
		return (New-WebResponse -ContentType $staticFiles[$path][1] -Bytes ([System.IO.File]::ReadAllBytes($file)))
	}

	# 「番組を見る」だけを許可した端末には、番組を見るための要求だけを通す(操作、設定、ファイル、実行ログには届かない)
	$route = '{0} {1}' -f $method, $path
	$isVideoOnly = [Boolean]$Request.Peer -and !(Test-WebRemoteDevice -Address $Request.Peer -Right 'all')
	$videoRoutes = 'GET /api/init', 'GET /api/videos', 'GET /api/videos/list', 'GET /api/videos/details', 'GET /api/videos/search', 'GET /api/videos/detail', 'GET /api/videos/subtitles', 'GET /api/videos/playlist', 'GET /api/videos/watch', 'POST /api/videos/watch', 'POST /api/videos/now'
	if ($isVideoOnly -and ($route -cnotin $videoRoutes) -and ($route -cnotmatch '\AGET /api/video/')) { return (New-WebJsonResponse -Status 403 -Data @{ error = [String]$script:msg.WebRemoteVideoOnly }) }

	$body = @{}
	if ($method -eq 'POST') {
		$body = Get-WebRequestBody -Request $Request
		if ($null -eq $body) { return (New-WebJsonResponse -Status 400 -Data @{ error = 'bad request' }) }
	}

	# ほかの端末からの要求なら、つないでいることと、見ている番組を控える
	$self = ''
	if ($isRemote) {
		$self = Get-WebConnectionId -Kind screen -Address $Request.Peer
		$watching = @{}
		$position = 0
		if (($route -ceq 'POST /api/videos/now') -and [Int]::TryParse([String]$body['at'], [Ref]$position)) { $watching = @{ Video = [String]$body['id'] ; Position = $position ; Paused = $body['paused'] -eq $true } }
		elseif ($route -cmatch '\AGET /api/video/([0-9a-f]{16})\z') { $watching = @{ Video = $Matches[1] } }
		Add-WebConnection -Kind screen -Address $Request.Peer @watching
		# 結果が分かってから(Invoke-WebPendingRequest)、操作の記録に残す
		if ($method -eq 'POST') { $script:webActivityNote = Get-WebActivityNote -Route $route -Body $body }
	}

	if (($method -eq 'GET') -and ($path -cmatch '\A/api/video/([0-9a-f]{16})\z')) { return (New-WebVideoResponse -Id $Matches[1] -Range ([String]$Request.Range) -IfRange ([String]$Request.IfRange)) }

	switch -CaseSensitive ($route) {
		'GET /api/init' { return (New-WebJsonResponse -Data (Get-WebInitData -Remote:$isRemote -Device:([Boolean]$Request.Peer) -VideoOnly:$isVideoOnly)) }
		'GET /api/state' {
			# 画面が動き始めてから送る要求なので、届けば、ブラウザーに画面が表示されている
			if (!$isRemote) { $script:webPageShown = $true }
			$since = 0
			[Int]::TryParse([String]$Request.Query['since'], [Ref]$since) | Out-Null
			$generation = 0
			[Int]::TryParse([String]$Request.Query['gen'], [Ref]$generation) | Out-Null
			return (New-WebJsonResponse -Data (Get-WebStateData -Since $since -Generation $generation) -HideSecret:$isRemote)
		}
		'GET /api/connections' { return (New-WebJsonResponse -Data (Get-WebConnectionData -Self $self)) }
		'GET /api/activity' { return (New-WebJsonResponse -Data (Get-WebActivityData -Filter ([String]$Request.Query['filter']) -Before ([String]$Request.Query['before']))) }
		'GET /api/processes' { return (New-WebJsonResponse -Data (Get-WebProcessData) -HideSecret:$isRemote) }
		'POST /api/run' {
			# URLを付けた個別ダウンロード(TVerのページから番組を追加したときに使う)。TVerのエピソードのURLだけを受け付ける
			$urls = @(@($body['urls']).Where({ $null -ne $_ }).ForEach({ [String]$_ }))
			if (($urls.Count -ne 0) -and (([String]$body['name'] -ne 'btnSingle') -or ($urls.Count -gt 20) -or ($urls -cnotmatch '\Ahttps://tver\.jp/episodes/[a-z0-9]{8,16}\z'))) { return (New-WebJsonResponse -Status 400 -Data @{ error = 'bad url' }) }
			switch (Start-WebJob -Name ([String]$body['name']) -Url $urls) {
				'unknown' { return (New-WebJsonResponse -Status 400 -Data @{ error = 'unknown job' }) }
				'busy' { return (New-WebJsonResponse -Status 409 -Data @{ error = 'busy' }) }
			}
			return (New-WebJsonResponse -Data @{ ok = $true })
		}
		'POST /api/stop' {
			Stop-WebJob | Out-Null
			return (New-WebJsonResponse -Data @{ ok = $true })
		}
		'POST /api/poweroff' {
			$reason = Set-WebPowerOff -Enabled ([Boolean]$body['on'])
			if ($reason) { return (New-WebJsonResponse -Status 409 -Data @{ error = $reason }) }
			return (New-WebJsonResponse -Data @{ ok = $true })
		}
		'POST /api/input' {
			# 入力待ちでないときに届いた入力は、次の入力待ちで使われてしまわないよう、受け取らない
			if (!$script:webBridge.Pending) { return (New-WebJsonResponse -Status 409 -Data @{ error = 'not waiting' }) }
			$script:webBridge.Pending = $false
			$script:webBridge.Queue.Enqueue([String]$body['text'])
			return (New-WebJsonResponse -Data @{ ok = $true })
		}
		'POST /api/log/clear' {
			Clear-WebLog
			Invoke-GarbageCollection
			return (New-WebJsonResponse -Data @{ ok = $true })
		}
		'POST /api/open' {
			$result = Open-WebFolder -Target ([String]$body['target']) -PathOnly:$isRemote
			if ($null -eq $result) { return (New-WebJsonResponse -Status 400 -Data @{ error = 'unknown folder' }) }
			if (@($result.paths).Count -eq 0) { return (New-WebJsonResponse -Status 400 -Data @{ error = [String]$script:msg.SaveDirNotSpecified }) }
			return (New-WebJsonResponse -Data $result)
		}
		'GET /api/file' {
			# ほかの処理がファイルを独占して開いている間は、読めない(少しあとで開き直してもらう)
			try { $content = Get-WebFileContent -Name ([String]$Request.Query['name']) }
			catch [System.IO.IOException], [System.UnauthorizedAccessException] { return (New-WebJsonResponse -Status 503 -Data @{ error = [String]$script:msg.WebFileBusy }) }
			if ($null -eq $content) { return (New-WebJsonResponse -Status 400 -Data @{ error = 'unknown file' }) }
			# ほかの端末には、認証情報を隠して送る(保存するときに、元に戻す)
			if ($isRemote -and ($content.kind -eq 'script')) { $content.text = Hide-WebSecret -Text $content.text }
			return (New-WebJsonResponse -Data $content)
		}
		'POST /api/file' {
			$fileName = [String]$body['name']
			$fileText = [String]$body['text']
			if ($isRemote -and ($fileName -ceq 'btnUserSettingOpen')) {
				$sentText = $fileText
				$fileText = Restore-WebSecret -Text $fileText
				if (($null -eq $fileText) -and (Test-WebSecretBroken -Text $sentText)) { return (New-WebJsonResponse -Status 409 -Data @{ error = [String]$script:msg.WebSecretBroken ; reason = 'secret' }) }
				if ($null -eq $fileText) { return (New-WebJsonResponse -Status 409 -Data @{ error = [String]$script:msg.WebFileChanged ; reason = 'changed' }) }
			}
			# reasonは、画面が、開き直してやり直すか(changed)、そのまま待つか(busy)を決めるのに使う
			switch (Save-WebFileContent -Name $fileName -Text $fileText -Stamp ([String]$body['stamp']) -MovedText ([String]$body['moved'])) {
				'unknown' { return (New-WebJsonResponse -Status 400 -Data @{ error = 'unknown file' }) }
				'changed' { return (New-WebJsonResponse -Status 409 -Data @{ error = [String]$script:msg.WebFileChanged ; reason = 'changed' }) }
				'busy' { return (New-WebJsonResponse -Status 409 -Data @{ error = [String]$script:msg.WebFileBusy ; reason = 'busy' }) }
				'invalid' { return (New-WebJsonResponse -Status 400 -Data @{ error = [String]$script:msg.WebTableInvalid ; reason = 'invalid' }) }
				'moveInvalid' { return (New-WebJsonResponse -Status 400 -Data @{ error = [String]$script:msg.WebTableMoveInvalid ; reason = 'moveInvalid' }) }
				'moveFailed' { return (New-WebJsonResponse -Status 500 -Data @{ error = [String]$script:msg.WebTableMoveFailed ; reason = 'moveFailed' }) }
				'syntax' { return (New-WebJsonResponse -Status 400 -Data @{ error = ($script:msg.WebScriptInvalid -f (Get-WebScriptSyntaxError -Text $fileText)) ; reason = 'syntax' }) }
			}
			# 保存したユーザー設定を、このプロセスにも読み込み直す
			if ((Get-WebFileDefinition -Name $fileName).Kind -eq 'script') {
				try { Update-WebSetting }
				catch { return (New-WebJsonResponse -Status 500 -Data @{ error = ($script:msg.WebSettingLoadFailed -f $_.Exception.Message) }) }
			}
			return (New-WebJsonResponse -Data @{ ok = $true })
		}
		'GET /api/keyword' {
			$data = Get-WebKeyword
			# 設定ファイルに式で書かれた保存先などは、画面では変えられないようにする
			$data.saveDirsLocked = !(Test-WebNamedSaveDirEditable)
			return (New-WebJsonResponse -Data $data)
		}
		'POST /api/keyword' {
			$result = Save-WebKeyword -Body $body
			if ($result.error) { return (New-WebJsonResponse -Status $result.status -Data @{ error = $result.error }) }
			return (New-WebJsonResponse -Data @{ ok = $true })
		}
		'POST /api/keyword/count' {
			# 1行に収まるキーワードだけを受け付ける
			$keywords = @(@($body['keywords']).Where({ ($_ -is [String]) -and ($_ -match '\A[^\s#]+\z') }) | Select-Object -First 500)
			return (New-WebJsonResponse -Data (Get-WebKeywordCount -Keyword $keywords -Start:($body['start'] -eq $true)))
		}
		'POST /api/keyword/find' {
			$text = ([String]$body['text']).Trim()
			# アドレスでなければ、番組名として検索する
			if ($text -and ($text -notmatch '^(?:https?:|(?:www\.)?tver\.jp/)')) {
				$search = Search-WebKeyword -Text $text
				if ($search.error) { return (New-WebJsonResponse -Status 502 -Data @{ error = [String]$script:msg.WebKeywordSearchFailed }) }
				return (New-WebJsonResponse -Data $search)
			}
			$result = Find-WebKeyword -Url ($text -replace '^(?=(?:www\.)?tver\.jp/)', 'https://')
			switch ($result.error) {
				'invalid' { return (New-WebJsonResponse -Status 400 -Data @{ error = [String]$script:msg.WebKeywordUrlInvalid }) }
				'failed' { return (New-WebJsonResponse -Status 502 -Data @{ error = [String]$script:msg.WebKeywordLookupFailed }) }
			}
			return (New-WebJsonResponse -Data $result)
		}
		'GET /api/videos' { return (New-WebJsonResponse -Data (Get-WebVideoState -Refresh:([String]$Request.Query['refresh'] -eq '1') -Rebuild:(!$isVideoOnly -and ([String]$Request.Query['rebuild'] -eq '1')) -WithRoot:(!$isVideoOnly))) }
		'GET /api/videos/list' { return (New-WebVideoListResponse) }
		'GET /api/videos/details' { return (New-WebVideoDetailResponse) }
		'GET /api/videos/search' { return (New-WebJsonResponse -Data @{ ids = @(Find-WebVideoText -Text ([String]$Request.Query['text'])) }) }
		'GET /api/videos/detail' {
			$id = [String]$Request.Query['id']
			$detail = $script:webVideoDetail.Found[$id]
			return (New-WebJsonResponse -Data @{ text = $(if ($null -ne $detail) { $detail[2] } else { '' }) ; chapters = @(Get-WebVideoNote -Path $script:chapterFilePath -Id $id) ; highlights = @(Get-WebVideoNote -Path $script:highlightFilePath -Id $id) ; languages = @(Get-WebTranslationLanguage -Id $id) })
		}
		'POST /api/videos/chapters/clear' {
			$isCleared = Save-WebVideoNote -Path $script:chapterFilePath -Id ([String]$body['id']) -Value @()
			return (New-WebJsonResponse -Status $(if ($isCleared) { 200 } else { 409 }) -Data $(if ($isCleared) { @{ ok = $true } } else { @{ error = [String]$script:msg.WebFileBusy } }))
		}
		'POST /api/videos/highlights/clear' {
			$isCleared = Save-WebVideoNote -Path $script:highlightFilePath -Id ([String]$body['id']) -Value @()
			return (New-WebJsonResponse -Status $(if ($isCleared) { 200 } else { 409 }) -Data $(if ($isCleared) { @{ ok = $true } } else { @{ error = [String]$script:msg.WebFileBusy } }))
		}
		'GET /api/videos/subtitles' { return (New-WebTranslationResponse -Id ([String]$Request.Query['id']) -Language ([String]$Request.Query['lang'])) }
		'GET /api/videos/playlist' { return (New-WebJsonResponse -Data (Get-WebWatchList)) }
		'POST /api/videos/playlist/clear' {
			$isCleared = Save-WebWatchList -Title '' -Name @()
			return (New-WebJsonResponse -Status $(if ($isCleared) { 200 } else { 409 }) -Data $(if ($isCleared) { @{ ok = $true } } else { @{ error = [String]$script:msg.WebFileBusy } }))
		}
		'POST /api/videos/now' {
			$status = Set-WebNowPlaying -Data $body
			return (New-WebJsonResponse -Status $status -Data @{ ok = $status -eq 200 })
		}
		'GET /api/videos/watch' { return (New-WebJsonResponse -Data (Get-WebWatchRecord)) }
		'POST /api/videos/watch' {
			$status = Save-WebWatchRecord -Data $body
			return (New-WebJsonResponse -Status $status -Data @{ ok = $status -eq 200 })
		}
		'POST /api/videos/watch/import' {
			$result = Save-WebWatchImport -Id @(@($body['ids']).Where({ $_ -is [String] })) -Status ([String]$body['status'])
			return (New-WebJsonResponse -Status $result.status -Data $(if ($result.status -eq 200) { @{ count = $result.count } } else { @{ error = [String]$(if ($result.status -eq 409) { $script:msg.WebFileBusy } else { 'bad request' }) } }))
		}
		'GET /api/videos/move' {
			if ($null -eq $script:webVideoIndex) { return (New-WebJsonResponse -Status 404 -Data @{ error = 'no list' }) }
			$state = Get-WebMoveState
			return (New-WebJsonResponse -Data @{ state = $state ; plan = $(if (!$state.moving -and ([String]$Request.Query['plan'] -eq '1')) { Get-WebMovePlan }) })
		}
		'POST /api/videos/move' {
			$status = Start-WebVideoMove -Item @(@($body['items']).Where({ $_ -is [System.Collections.IDictionary] }))
			return (New-WebJsonResponse -Status $status -Data $(if ($status -eq 200) { @{ ok = $true } } else { @{ error = [String]$(if ($status -eq 409) { $script:msg.WebMoveBusy } else { $script:msg.WebMoveChanged }) } }))
		}
		'POST /api/videos/move/stop' {
			Stop-WebVideoMove
			return (New-WebJsonResponse -Data @{ ok = $true })
		}
		'GET /api/mcp' {
			# このPCのフォルダの場所を含むので、設定に書いた名前(合言葉)で開いた端末には返さない
			if ($isRemote -and !$Request.Peer) { return (New-WebJsonResponse -Status 403 -Data @{ error = 'remote' }) }
			return (New-WebJsonResponse -Data (Get-WebMcpState -Remote:$isRemote -ContainerHost $(if ($script:webContainer -and !$isRemote) { [String]$Request.Host } else { '' })))
		}
		'GET /api/mcp/bundle' {
			# Claudeのデスクトップアプリ用の配布ファイル。このPCで使うものには、フォルダの場所が入るので、ほかの端末には渡さない
			$isLocal = [String]$Request.Query['for'] -ceq 'local'
			if ($isRemote -and (!$Request.Peer -or $isLocal)) { return (New-WebJsonResponse -Status 403 -Data @{ error = 'remote' }) }
			$isBasic = [String]$Request.Query['tools'] -ceq 'basic'
			# コンテナの中のコマンドは、PCのClaudeからは動かせないので、画面を開いているアドレスと、合言葉を入れる
			if ($script:webContainer -and $isLocal) { $bundle = New-WebMcpBundle -Url ('http://{0}/mcp{1}' -f $Request.Host, $(if ($isBasic) { '/basic' } else { '' })) -Token $script:webToken -Basic:$isBasic }
			else {
				$state = if ($isLocal) { $null } else { Get-WebMcpState -Remote:$isRemote }
				$url = if ($isLocal) { '' } elseif ($isBasic) { [String]$state.basic.url } else { [String]$state.url }
				if (!$isLocal -and !$url) { return (New-WebJsonResponse -Status 409 -Data @{ error = [String]$script:msg.McpRemoteOff }) }
				$bundle = New-WebMcpBundle -Url $url -Basic:$isBasic
			}
			return (New-WebResponse -ContentType 'application/octet-stream' -Headers @{ 'Content-Disposition' = 'attachment; filename="TVerRec.mcpb"' } -Bytes $bundle)
		}
		'GET /api/proposals' { return (New-WebJsonResponse -Data @{ items = $script:webProposals.ToArray() ; trashDays = (Get-WebTrashDay) }) }
		'POST /api/proposals' {
			$result = Complete-WebProposal -Id ([String]$body['id']) -Accept ($body['accept'] -eq $true) -Item @(@($body['items']).Where({ $_ -is [String] }))
			return (New-WebJsonResponse -Status $(if ($result.ok) { 200 } else { 409 }) -Data $(if ($result.ok) { $result } else { @{ error = $result.message } }))
		}
		'POST /api/notice' {
			if ($body['id'] -isnot [String]) { return (New-WebJsonResponse -Status 400 -Data @{ error = 'bad request' }) }
			Hide-WebNotice -Id $body['id']
			return (New-WebJsonResponse -Data @{ ok = $true })
		}
		'POST /api/ytdl' {
			if ([String]$body['name'] -cnotin 'update', 'nightly') { return (New-WebJsonResponse -Status 400 -Data @{ error = 'bad request' }) }
			$result = Invoke-WebYtdlAction -Name ([String]$body['name'])
			return (New-WebJsonResponse -Status $(if ($result.ok) { 200 } else { 409 }) -Data $(if ($result.ok) { $result } else { @{ error = $result.message } }))
		}
		'GET /api/remote' {
			if ($isRemote -and !$Request.Peer) { return (New-WebJsonResponse -Status 403 -Data @{ error = 'remote' }) }
			# 画面を開いている間に、許可を待つ端末を調べ直すときは、Tailscaleの状態を調べない
			if ([String]$Request.Query['devices'] -eq '1') { return (New-WebJsonResponse -Data (Get-WebRemoteDeviceList)) }
			return (New-WebJsonResponse -Data (Get-WebRemoteState -Remote:$isRemote))
		}
		'POST /api/remote' {
			# Tailscaleの設定を変えられるのは、このPCだけ(ほかの端末でやめると、その端末では元に戻せない)
			if ($isRemote) { return (New-WebJsonResponse -Status 403 -Data @{ error = 'remote' }) }
			# コンテナでは、ログインなどを待つ間も画面を使えるように、始めるだけにして、続きは画面が状態を調べ直す
			if ($script:webContainer -and ($body['enable'] -eq $true)) { Start-WebTailnet ; $result = @{} }
			else { $result = if ($body['enable'] -eq $true) { Enable-WebRemote } else { Disable-WebRemote } }
			if ($script:webContainer -and ($body['enable'] -ne $true) -and !$result['error']) { Stop-WebTailnet }
			if ($result['error']) { return (New-WebJsonResponse -Status 400 -Data $result) }
			return (New-WebJsonResponse -Data (Get-WebRemoteState))
		}
		'POST /api/remote/device' {
			if ($isRemote -and !$Request.Peer) { return (New-WebJsonResponse -Status 403 -Data @{ error = 'remote' }) }
			$right = @(@('video', 'ai', 'all').Where({ $body[$_] -eq $true }))
			if (!(Set-WebRemoteDevice -Id ([String]$body['id']) -Right $right)) { return (New-WebJsonResponse -Status 400 -Data @{ error = [String]$script:msg.WebRemoteDeviceFailed }) }
			return (New-WebJsonResponse -Data (Get-WebRemoteDeviceList))
		}
		'GET /api/stats' {
			# 記録がまだなければ、いまの履歴から作る(新しい版にして、まだ1本もダウンロードしていないとき)
			Initialize-DownloadStats
			return (New-WebJsonResponse -Data (Get-WebStats -Period ([String]$Request.Query['period'])))
		}
		'GET /api/settings' {
			$schema = Get-WebSettingSchema
			if ($isRemote) { foreach ($item in $schema.items) { if ($item.secret -and $item.value) { $item.value = Hide-WebSecret -Text $item.value } } }
			return (New-WebJsonResponse -Data $schema)
		}
		'POST /api/settings' {
			if ($isRemote -and ($body['values'] -is [System.Collections.IDictionary])) {
				foreach ($name in @($body['values'].Keys)) {
					$value = Restore-WebSecret -Text ([String]$body['values'][$name])
					if (($null -eq $value) -and (Test-WebSecretBroken -Text ([String]$body['values'][$name]))) { return (New-WebJsonResponse -Status 409 -Data @{ error = [String]$script:msg.WebSecretBroken }) }
					if ($null -eq $value) { return (New-WebJsonResponse -Status 409 -Data @{ error = [String]$script:msg.WebFileChanged }) }
					$body['values'][$name] = $value
				}
			}
			$reason = Save-WebUserSetting -Values $body['values'] -Schedule $body['schedule']
			if ($reason) { return (New-WebJsonResponse -Status 400 -Data @{ error = ($script:msg.WebSettingNotSaved -f $reason) }) }
			# 保存した設定を、このプロセスにも読み込み直す
			try { Update-WebSetting }
			catch { return (New-WebJsonResponse -Status 500 -Data @{ error = ($script:msg.WebSettingLoadFailed -f $_.Exception.Message) }) }
			return (New-WebJsonResponse -Data @{ ok = $true })
		}
		'GET /api/browse' { return (New-WebJsonResponse -Data (Get-WebFolderList -Path ([String]$Request.Query['path']))) }
		'GET /api/wizard/folder' { return (New-WebJsonResponse -Data (Get-WebWizardFolder)) }
		'POST /api/wizard/folder' {
			$result = Set-WebWizardFolder -BaseDir ([String]$body['downloadBaseDir']) -WorkDir ([String]$body['downloadWorkDir']) -Create:($body['create'] -eq $true)
			if ($result.error) { return (New-WebJsonResponse -Status 400 -Data @{ error = $result.error }) }
			return (New-WebJsonResponse -Data $result)
		}
		'GET /api/diagnosis' { return (New-WebJsonResponse -Data (Get-WebDiagnosis) -HideSecret:$isRemote) }
		'POST /api/diagnosis' {
			Start-WebDiagnosis
			return (New-WebJsonResponse -Data @{ ok = $true })
		}
		'GET /api/trial' { return (New-WebJsonResponse -Data (Get-WebTrial)) }
		'POST /api/trial' {
			switch (Start-WebTrial -Url ([String]$body['url'])) {
				'invalid' { return (New-WebJsonResponse -Status 400 -Data @{ error = [String]$script:msg.WebTrialUrlInvalid }) }
				'busy' { return (New-WebJsonResponse -Status 409 -Data @{ error = [String]$script:msg.WebTrialBusy }) }
			}
			return (New-WebJsonResponse -Data @{ ok = $true })
		}
		'GET /api/launcher' {
			if ($script:webContainer -or $isRemote) { return (New-WebJsonResponse -Status 403 -Data @{ error = 'not allowed' }) }
			return (New-WebJsonResponse -Data (Get-WebLauncherData))
		}
		'POST /api/launcher' {
			if ($script:webContainer -or $isRemote) { return (New-WebJsonResponse -Status 403 -Data @{ error = 'not allowed' }) }
			$reason = New-WebLauncher
			if ($reason) { return (New-WebJsonResponse -Status 500 -Data @{ error = $reason }) }
			return (New-WebJsonResponse -Data (Get-WebLauncherData))
		}
		'POST /api/exit' {
			if ($script:webContainer -or $isRemote) { return (New-WebJsonResponse -Status 403 -Data @{ error = 'not allowed' }) }
			if ($script:webRunning) { return (New-WebJsonResponse -Status 409 -Data @{ error = [String]$script:msg.WebBusyExit }) }
			# 途中で終了すると、移動している番組のコピーが、途中で止まる
			if (Test-WebVideoMoving) { return (New-WebJsonResponse -Status 409 -Data @{ error = [String]$script:msg.WebMoveExit }) }
			$script:webExitRequested = $true
			return (New-WebJsonResponse -Data @{ ok = $true })
		}
	}
	return (New-WebTextResponse -Status 404 -Text 'Not Found')
}

#endregion 要求の振り分け

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 待ち受け

#----------------------------------------------------------------------
# 起動し直しても変わらない合言葉
#----------------------------------------------------------------------
function Get-WebSavedToken {
	<#
		.SYNOPSIS
			ファイルに保存した合言葉を返します。なければ、指定した合言葉を保存して返します。

		.DESCRIPTION
			保存できなくても、例外にしません(起動ごとに、合言葉が変わるだけです)。

		.PARAMETER Path
			合言葉を保存するファイル。

		.PARAMETER Default
			保存した合言葉がないときに使う合言葉。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Path,
		[Parameter(Mandatory = $true)][String]$Default
	)
	try {
		if (Test-Path -LiteralPath $Path -PathType Leaf) {
			$savedToken = [System.IO.File]::ReadAllText($Path).Trim()
			if ($savedToken -cmatch '\A[0-9a-f]{64}\z') { return $savedToken }
		}
		[System.IO.Directory]::CreateDirectory((Split-Path -Parent -Path $Path)) | Out-Null
		# 先に、空のファイルを自分だけが読み書きできるようにしてから、合言葉を書く(Windowsでは、置き場所が、もともとユーザー専用)
		[System.IO.File]::WriteAllText($Path, '')
		if (!$IsWindows) {
			& chmod 600 $Path 2>$null
			if ($LASTEXITCODE -ne 0) { throw ('chmod failed: {0}' -f $Path) }
		}
		[System.IO.File]::WriteAllText($Path, $Default)
	} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	return $Default
}

#----------------------------------------------------------------------
# コンテナで使う合言葉
#----------------------------------------------------------------------
function Initialize-WebContainerToken {
	<#
		.SYNOPSIS
			コンテナで使う合言葉を、ファイルから読み込みます。なければ、いまの合言葉を保存します。

		.DESCRIPTION
			コンテナは、PCの再起動や更新のたびに起動し直します。そのたびに合言葉が変わると、開くURLをログから探し直すことになるので、
			設定と同じ場所(container-data)に保存して、同じURLを使い続けられるようにします。
			合言葉を変えたいときは、ファイルを削除して、コンテナを再起動します。
			保存できなくても、起動は止めません(起動ごとに、合言葉が変わるだけです)。

		.PARAMETER Path
			合言葉を保存するファイル。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	$script:webToken = Get-WebSavedToken -Path $Path -Default $script:webToken
}

#----------------------------------------------------------------------
# 待ち受けの開始
#----------------------------------------------------------------------
function Start-WebListener {
	<#
		.SYNOPSIS
			このPCの中だけ(127.0.0.1)で待ち受けを開始し、合言葉付きの、最初に開くURLを返します。

		.DESCRIPTION
			コンテナの中($script:webContainer)では、コンテナの外からの接続を受けられるように、すべてのアドレスで待ち受けます。
			どこから開けるかは、コンテナを起動するときのポートの設定(127.0.0.1:8765:8765)で決まります。
			指定したポート番号が使用中の場合は、番号を1つずつ増やして、空いている番号を探します。
			待ち受けるアドレスに合わせて、要求を受け付ける宛先(Host)・送り元(Origin)と、Cookieの名前を決めます。
			Cookieはポート番号で分かれないので、同じPCで複数のTVerRecを起動しても混ざらないよう、名前にポート番号を入れます。

		.PARAMETER Port
			最初に試すポート番号。

		.PARAMETER MaxTry
			試すポート番号の個数。

		.OUTPUTS
			[PSCustomObject]
			Listener(System.Net.HttpListener)、Port(待ち受けているポート番号)、Url(最初に開くURL)。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'gui_web.ps1の起動時にのみ呼び出す')]
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][Int]$Port,
		[Parameter(Mandatory = $false)][Int]$MaxTry = 20
	)
	$listener = $null
	$listenPort = 0
	foreach ($candidatePort in $Port..($Port + $MaxTry - 1)) {
		if (($candidatePort -lt 1) -or ($candidatePort -gt 65535)) { continue }
		$candidate = [System.Net.HttpListener]::new()
		try {
			$candidate.Prefixes.Add(('http://{0}:{1}/' -f $(if ($script:webContainer) { '*' } else { '127.0.0.1' }), $candidatePort))
			$candidate.Start()
			$listener = $candidate
			$listenPort = $candidatePort
			break
		} catch {
			Write-Debug ('{0} - port {1}: {2}' -f $MyInvocation.MyCommand.Name, $candidatePort, $_.Exception.Message)
			try { $candidate.Close() } catch { Write-Debug $_.Exception.Message }
		}
	}
	if ($null -eq $listener) { throw ($script:msg.WebGuiListenFailed -f $Port) }
	$script:webAllowedHosts = @(('127.0.0.1:{0}' -f $listenPort), ('localhost:{0}' -f $listenPort))
	$script:webAllowedOrigins = @($script:webAllowedHosts.ForEach({ 'http://{0}' -f $_ }))
	# コンテナの中のポート番号は、どのコンテナでも同じなので、合言葉から作った名前にする
	$cookieSuffix = [String]$listenPort
	if ($script:webContainer) {
		$sha256 = [System.Security.Cryptography.SHA256]::Create()
		try { $cookieSuffix = -join $sha256.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($script:webToken))[0..3].ForEach({ $_.ToString('x2') }) }
		finally { $sha256.Dispose() }
	}
	$script:webCookieName = 'tverrec_token_{0}' -f $cookieSuffix
	$script:webContextTask = $null
	return [PSCustomObject]@{
		Listener = $listener
		Port     = $listenPort
		Url      = 'http://127.0.0.1:{0}/?token={1}' -f $listenPort, $script:webToken
	}
}

#----------------------------------------------------------------------
# ブラウザーを開く
#----------------------------------------------------------------------
function Open-WebBrowser {
	<#
		.SYNOPSIS
			OSの既定のブラウザーで、URLを開きます。

		.PARAMETER Url
			開くURL。

		.OUTPUTS
			[Boolean]
			開く操作ができたら$true。画面(デスクトップ)が無い場合や、失敗した場合は$false。
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)][String]$Url)
	if (!(Test-WebDesktopAvailable)) { return $false }
	try { Start-Process $Url -ErrorAction Stop ; return $true }
	catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) ; return $false }
}

#----------------------------------------------------------------------
# GUIを起動したウィンドウの最小化
#----------------------------------------------------------------------
function Test-WebWindowMinimizable {
	<#
		.SYNOPSIS
			GUIを起動したウィンドウを、画面が表示された後に最小化するかどうかを返します。

		.OUTPUTS
			[Boolean]
			設定(guiMinimizeWindow)が有効で、WindowsかmacOSの、出力をファイルなどに切り替えていないウィンドウなら$true。
	#>
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $false)][Boolean]$IsSupportedOS = ($IsWindows -or $IsMacOS),
		[Parameter(Mandatory = $false)][Boolean]$IsRedirected = [Console]::IsOutputRedirected
	)
	return ($IsSupportedOS -and !$IsRedirected -and (Test-Path Variable:Script:guiMinimizeWindow) -and ($script:guiMinimizeWindow -eq $true))
}

function Get-WebWindowSequence {
	<#
		.SYNOPSIS
			GUIを起動したウィンドウを、最小化する・元に戻すための文字列(エスケープシーケンス)を返します。

		.DESCRIPTION
			ウィンドウに書き出すと、そのウィンドウ自身が最小化します。Windowsのコンソール、Windows ターミナル、macOSのターミナルに共通の方法で、
			ほかのアプリを操作する許可は要りません。対応していないターミナルでは、何も起きません。

		.PARAMETER Restore
			最小化したウィンドウを、元に戻します。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $false)][Switch]$Restore)
	if ($Restore) { return "`e[1t" }
	return "`e[2t"
}

#----------------------------------------------------------------------
# 届いている要求の処理
#----------------------------------------------------------------------
function Invoke-WebPendingRequest {
	<#
		.SYNOPSIS
			届いている要求を、順に処理します。届いていなければ、少しだけ待ちます。

		.DESCRIPTION
			待ち受けのループから、繰り返し呼び出します。要求は1件ずつ順に処理するので、処理どうしが同時に動くことはありません。
			1件の処理で例外が起きても、待ち受けは続けます(その要求には、エラーを返します)。

		.PARAMETER Listener
			Start-WebListenerが返したHttpListener。

		.PARAMETER WaitMs
			要求が届いていないときに待つ時間(ミリ秒)。

		.PARAMETER MaxRequest
			1回の呼び出しで処理する要求の上限(処理の出力の取り込みを、長く止めないため)。

		.OUTPUTS
			[Int]
			処理した要求の件数。
	#>
	[OutputType([Int])]
	Param (
		[Parameter(Mandatory = $true)]$Listener,
		[Parameter(Mandatory = $false)][Int]$WaitMs = 50,
		[Parameter(Mandatory = $false)][Int]$MaxRequest = 50
	)
	$handled = 0
	while ($handled -lt $MaxRequest) {
		if ($null -eq $script:webContextTask) { $script:webContextTask = $Listener.GetContextAsync() }
		try { $isReady = $script:webContextTask.Wait($(if ($handled -eq 0) { $WaitMs } else { 0 })) }
		catch {
			# 受け付けに失敗した要求(途中で切断されたものなど)は捨てて、次の要求を待つ。待ち受けが終わっていれば、呼び出し元に知らせる
			$script:webContextTask = $null
			if (!$Listener.IsListening) { throw }
			Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
			break
		}
		if (!$isReady) { break }
		$context = $script:webContextTask.Result
		$script:webContextTask = $null
		$script:webActivityNote = $null
		$peer = ''
		try {
			$request = ConvertTo-WebRequest -Context $context
			$peer = [String]$request.Peer
			$response = Invoke-WebRequestHandler -Request $request
			if ($null -ne $script:webActivityNote) {
				$note = $script:webActivityNote
				$script:webActivityNote = $null
				Add-WebActivity -Kind screen -Address $peer @note -Result $(if ($response.Status -lt 400) { 'ok' } else { 'failed' }) -Change
			}
			Send-WebResponse -Context $context -Response $response
		} catch {
			if ($null -ne $script:webActivityNote) {
				$note = $script:webActivityNote
				Add-WebActivity -Kind screen -Address $peer @note -Result failed -Change
			}
			Write-Warning ('{0} {1}: {2}' -f $context.Request.HttpMethod, $context.Request.Url.AbsolutePath, $_.Exception.Message)
			try { Send-WebResponse -Context $context -Response (New-WebJsonResponse -Status 500 -Data @{ error = [String]$_.Exception.Message }) }
			catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
		}
		$handled++
	}
	return $handled
}

#----------------------------------------------------------------------
# 終了処理
#----------------------------------------------------------------------
function Stop-WebGui {
	<#
		.SYNOPSIS
			実行中の処理と、その子プロセスを止めてから、待ち受けを終了します。

		.DESCRIPTION
			画面の終了ボタン、Ctrl+C、ターミナルを閉じたときなど、どの終わり方でも呼び出します。
			yt-dlpやffmpegを残したまま終了しないよう、待ち受けを閉じる前に止めます。

		.PARAMETER Listener
			Start-WebListenerが返したHttpListener。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'gui_web.ps1の終了時にのみ呼び出す')]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $false)][AllowNull()]$Listener)
	if ($null -ne $script:webJob) {
		try { $script:webJob.StopJobAsync() } catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	}
	Stop-WebJobChildProcess
	if ($null -ne $script:webJob) {
		Remove-Job -Job $script:webJob -Force -ErrorAction SilentlyContinue
		$script:webJob = $null
		$script:webRunning = ''
	}
	if ($null -ne $script:webDiagnosisJob) {
		Remove-Job -Job $script:webDiagnosisJob -Force -ErrorAction SilentlyContinue
		$script:webDiagnosisJob = $null
	}
	Stop-WebRemote
	Stop-WebAssist
	Stop-WebVideo
	if ($null -ne $Listener) {
		try { $Listener.Stop() ; $Listener.Close() } catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	}
	$script:webContextTask = $null
}

#endregion 待ち受け
