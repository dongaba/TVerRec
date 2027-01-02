###################################################################################
#
#		ブラウザー版GUIの、AI専用の窓口(MCP)の関数
#
###################################################################################
<#
	.SYNOPSIS
		ClaudeやChatGPTなどのAIから、TVerRecの状況を調べたり、キーワードを変えたりするための窓口(MCP)の関数を定義します。

	.DESCRIPTION
		MCP(Model Context Protocol)は、AIのアプリが、外のプログラムの操作を呼び出すための、共通の手順です。
		GUIの待ち受けの中の、/mcp だけで受け付けます(Streamable HTTP。応答は、いつもJSONを1つ返す)。

			このPCのAIのアプリ → mcp_bridge.ps1(標準入出力) → GUI(/mcp)
			ほかの端末のAI → Tailscale → 中継 → GUI(/mcp)

		AIにできるのは、Get-WebMcpToolに並べた操作だけです。画面用の操作(/api/)とは、別に作ってあります。
		番組の移動・上書き、端末の許可は、できません。設定は、認証情報やフォルダの場所を除いた一部だけを返します。
		番組の削除、ダウンロード対象外リストへの追加、設定の変更は、提案だけができ、利用者が画面で確かめてから行います(gui_web_assist_functions.ps1)。
		AIに返す文字からは、認証情報と、このPCのフォルダの場所を取り除きます(Protect-WebMcpText)。

		操作の説明は長く、自分のPCで動くAI(ローカルLLM)では、一度に読める量を超えることがあります。
		/mcp/basic につなぐと(このPCでは、mcp_bridge.ps1に-Basicを付けると)、操作を$script:webMcpBasicToolsだけに絞り、案内も短くします。
		AIの側で/mcpに変えられるので、許可の代わりにはなりません。

		手順には、2026-07-28版(要求ごとに版を伝える)と、それより前の版(最初にinitializeを送る)があり、両方に答えます。
		どちらでも、前の要求を覚えておく必要はないので、セッションは作りません。

	.NOTES
		このファイルは、gui_web.ps1と、mcp_bridge.ps1から読み込まれます。読み込んだだけでは、何も実行しません。
		mcp_bridge.ps1は、GUIが起動していないときに、操作の一覧だけを返すために使います。
#>

Set-StrictMode -Version Latest

$script:webMcpVersion = '2026-07-28'
$script:webMcpOldVersions = @('2025-11-25', '2025-06-18', '2025-03-26', '2024-11-05')
$script:webMcpMaxBody = 256KB
# 1分間に受け付ける操作の数。AIが同じ操作を繰り返しても、画面が使えなくならないようにする
$script:webMcpMaxCall = 120
# 1本の番組に付けられる目次の数。操作の一覧にも書くので、mcp_bridge.ps1からも読める、このファイルに置く
$script:webChapterMax = 60
# 見どころの場面の数、見るリストの番組の数、1回に保存できる翻訳の行数も、同じ
$script:webHighlightMax = 30
$script:webWatchListMax = 50
$script:webTranslationMax = 300
# 「基本だけ」で見せる操作。説明と案内で、ここにない操作には触れないこと(テストで確かめる)
$script:webMcpBasicTools = @(
	'get_status', 'get_problems'	# 様子を見る
	'search_saved_videos', 'search_subtitles', 'suggest_videos'	# 保存した番組を探す
	'search_tver', 'list_episodes', 'save_video', 'find_expiring'	# TVerから保存する
	'list_keywords', 'enable_keyword'	# キーワード
	'start_download', 'stop_download'	# ダウンロード
)

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 手順(MCP)

#----------------------------------------------------------------------
# 要求の受け付け
#----------------------------------------------------------------------
function Invoke-WebMcpRequest {
	<#
		.SYNOPSIS
			/mcp と /mcp/basic に届いた要求を確かめて、処理し、応答のオブジェクトを返します。

		.DESCRIPTION
			宛先と送り元は、Invoke-WebRequestHandlerが、先に確かめています(Test-WebRequestAllowed)。
			このPCからの要求は、Authorizationヘッダーの合言葉で、ほかの端末からの要求は、「AIとつなぐ」を許可した端末かどうかで確かめます。
			Cookieの合言葉は使いません(ブラウザーで開いた別のページから、操作されないようにするため)。

		.PARAMETER Request
			ConvertTo-WebRequestが返す要求のオブジェクト。

		.OUTPUTS
			[PSCustomObject]
			New-WebResponseが返す応答のオブジェクト。
	#>
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $true)]$Request)
	if ($Request.Peer) {
		if (!(Test-WebRemoteDevice -Address $Request.Peer -Right 'ai')) {
			$name = Add-WebRemotePending -Address $Request.Peer -Mcp
			if ($name) { Add-WebActivity -Kind ai -Address $Request.Peer -Action 'connect' -Result blocked }
			return (New-WebMcpError -Status 403 -Code 403 -Message ([String]$(if ($name) { $script:msg.McpWait -f $name } else { $script:msg.WebRemoteUnknown })))
		}
	} elseif ($Request.RemoteHost -or ([String]$Request.Authorization -cne ('Bearer {0}' -f $script:webToken))) {
		return (New-WebMcpError -Status 403 -Code 403 -Message 'Forbidden')
	}
	if ([String]$Request.Method -cne 'POST') { return (New-WebResponse -Status 405 -ContentType 'text/plain; charset=utf-8' -Headers @{ Allow = 'POST' }) }
	if ([String]$Request.ContentType -notmatch '\Aapplication/json\s*(;|\z)') { return (New-WebMcpError -Status 415 -Code -32600 -Message 'Content-Type must be application/json') }
	if ($Request.BodyTooLarge -or (([String]$Request.Body).Length -gt $script:webMcpMaxBody)) { return (New-WebMcpError -Status 413 -Code -32600 -Message 'Request is too large') }
	return (Invoke-WebMcpMessage -Text ([String]$Request.Body) -Version ([String]$Request.McpVersion) -Method ([String]$Request.McpMethod) -Name ([String]$Request.McpName) -Address ([String]$Request.Peer) -Basic:([String]$Request.Path -ceq '/mcp/basic'))
}

#----------------------------------------------------------------------
# 1件の要求の処理
#----------------------------------------------------------------------
function Invoke-WebMcpMessage {
	<#
		.SYNOPSIS
			MCPの要求(JSON-RPC)を1件処理して、応答のオブジェクトを返します。

		.PARAMETER Text
			要求の本文(JSON)。

		.PARAMETER Version
			MCP-Protocol-Versionヘッダー。

		.PARAMETER Method
			Mcp-Methodヘッダー。2026-07-28版では、本文と同じかどうかを確かめます。

		.PARAMETER Name
			Mcp-Nameヘッダー。2026-07-28版では、本文と同じかどうかを確かめます。

		.PARAMETER Address
			AIが動いている端末のアドレス(要求のPeer)。このPCなら空。つないでいるAIを、画面に出すために使います。

		.PARAMETER Offline
			GUIが起動していないとき(mcp_bridge.ps1)。操作の一覧だけを返し、操作はしません。

		.PARAMETER Basic
			「基本だけ」でつないでいるとき。一覧にない操作は、頼まれても断ります。

		.OUTPUTS
			[PSCustomObject]
			New-WebResponseが返す応答のオブジェクト。
	#>
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Version = '',
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Method = '',
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Name = '',
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Address = '',
		[Switch]$Offline,
		[Switch]$Basic
	)
	$message = $null
	# 番号(id)は、数字か文字列で、受け取った形のまま返す
	$id = $null
	$hasId = $false
	try {
		$document = [System.Text.Json.JsonDocument]::Parse($Text)
		try {
			$element = [System.Text.Json.JsonElement]::new()
			if (($document.RootElement.ValueKind -eq 'Object') -and $document.RootElement.TryGetProperty('id', [Ref]$element)) {
				$hasId = $true
				if ($element.ValueKind -in 'Number', 'String') { $id = $element.GetRawText() }
			}
		} finally { $document.Dispose() }
		$message = $Text | ConvertFrom-Json -AsHashtable -NoEnumerate -ErrorAction Stop
	} catch { return (New-WebMcpError -Status 400 -Code -32700 -Message 'Parse error') }
	if (($message -isnot [System.Collections.IDictionary]) -or ($message['jsonrpc'] -cne '2.0') -or ($message['method'] -isnot [String]) -or ($hasId -and ($null -eq $id))) {
		return (New-WebMcpError -Status 400 -Code -32600 -Message 'Invalid request' -Id $id)
	}
	# 番号のないものは、応答のいらない知らせ
	if (!$hasId) { return (New-WebResponse -Status 202 -ContentType 'text/plain; charset=utf-8') }
	$methodName = $message['method']
	$params = if ($message['params'] -is [System.Collections.IDictionary]) { $message['params'] } else { @{} }
	$meta = if ($params['_meta'] -is [System.Collections.IDictionary]) { $params['_meta'] } else { @{} }

	$metaVersion = [String]$meta['io.modelcontextprotocol/protocolVersion']
	$isModern = $metaVersion -or ($Version -and ($Version -cnotin $script:webMcpOldVersions))
	if ($isModern) {
		if ($Version -and !$metaVersion -and ($Version -ceq $script:webMcpVersion)) { return (New-WebMcpError -Status 400 -Code -32602 -Message 'Missing io.modelcontextprotocol/protocolVersion in _meta' -Id $id) }
		if ($metaVersion -and ($Version -cne $metaVersion)) { return (New-WebMcpError -Status 400 -Code -32020 -Message 'Header mismatch: MCP-Protocol-Version' -Id $id) }
		if ($Version -cne $script:webMcpVersion) {
			return (New-WebMcpError -Status 400 -Code -32022 -Message 'Unsupported protocol version' -Id $id -Data ([Ordered]@{ supported = @($script:webMcpVersion) + $script:webMcpOldVersions ; requested = $Version }))
		}
		if ($Method -cne $methodName) { return (New-WebMcpError -Status 400 -Code -32020 -Message 'Header mismatch: Mcp-Method' -Id $id) }
		if (($methodName -ceq 'tools/call') -and ((ConvertFrom-WebMcpHeader -Text $Name) -cne [String]$params['name'])) { return (New-WebMcpError -Status 400 -Code -32020 -Message 'Header mismatch: Mcp-Name' -Id $id) }
		if ($meta['io.modelcontextprotocol/clientCapabilities'] -isnot [System.Collections.IDictionary]) { return (New-WebMcpError -Status 400 -Code -32602 -Message 'Missing io.modelcontextprotocol/clientCapabilities in _meta' -Id $id) }
	}

	$toolName = if ($methodName -ceq 'tools/call') { [String]$params['name'] } else { '' }
	$isKnownTool = $toolName -cin @((Get-WebMcpTool -Basic:$Basic).ForEach({ $_.name }))
	$instructions = [String]$(if ($Basic) { $script:msg.McpInstructionsBasic } else { $script:msg.McpInstructions })
	if (!$Offline) {
		# AIのアプリは、前の版ではinitializeのときだけ、2026-07-28版では要求ごとに名乗る
		$client = if ($methodName -ceq 'initialize') { $params['clientInfo'] } else { $meta['io.modelcontextprotocol/clientInfo'] }
		$app = if ($client -isnot [System.Collections.IDictionary]) { '' } elseif ($client['title']) { [String]$client['title'] } else { [String]$client['name'] }
		Add-WebConnection -Kind ai -Address $Address -App $app -Tool $(if ($isKnownTool) { $toolName } else { '' })
	}

	$server = [Ordered]@{ name = 'tverrec' ; title = 'TVerRec' ; version = [String]$script:appVersion }
	$capabilities = @{ tools = @{} }
	$result = $null
	switch -CaseSensitive ($methodName) {
		'initialize' {
			if ($isModern) { break }
			$requested = [String]$params['protocolVersion']
			$result = [Ordered]@{
				protocolVersion = if ($requested -cin $script:webMcpOldVersions) { $requested } else { $script:webMcpOldVersions[0] }
				capabilities    = $capabilities ; serverInfo = $server ; instructions = $instructions
			}
		}
		'ping' { if (!$isModern) { $result = [Ordered]@{} } }
		'server/discover' {
			if (!$isModern) { break }
			$result = [Ordered]@{ supportedVersions = @($script:webMcpVersion) + $script:webMcpOldVersions ; capabilities = $capabilities ; instructions = $instructions ; ttlMs = 300000 ; cacheScope = 'private' }
		}
		'tools/list' {
			$result = [Ordered]@{ tools = @(Get-WebMcpTool -Basic:$Basic) }
			if ($isModern) { $result.ttlMs = 300000 ; $result.cacheScope = 'private' }
		}
		'tools/call' {
			if (!$isKnownTool) { return (New-WebMcpError -Code -32602 -Message 'Unknown tool' -Id $id) }
			$arguments = if ($params['arguments'] -is [System.Collections.IDictionary]) { $params['arguments'] } else { @{} }
			if ($Offline) { $result = New-WebMcpToolResult -Data ([String]$script:msg.McpNotRunning) -IsError }
			else {
				$result = Invoke-WebMcpTool -Name $toolName -Arguments $arguments -Basic:$Basic
				# どの操作からも、認証情報が出ないようにする
				foreach ($content in $result.content) { $content.text = Hide-WebMcpSecret -Text $content.text }
				$isChange = !@((Get-WebMcpTool).Where({ $_.name -ceq $toolName }, 'First'))[0].annotations.readOnlyHint
				$target = Get-WebActivityToolTarget -Name $toolName -Arguments $arguments -Answer $(if ($result.isError) { '' } else { [String]$result.content[0].text })
				Add-WebActivity -Kind ai -Address $Address -Action ('tool:{0}' -f $toolName) -Target $target -Result $(if ($result.isError) { 'failed' } else { 'ok' }) -Change:$isChange
			}
		}
	}
	if ($null -eq $result) { return (New-WebMcpError -Status $(if ($isModern) { 404 } else { 200 }) -Code -32601 -Message 'Method not found' -Id $id) }
	if ($isModern) {
		$result.Insert(0, 'resultType', 'complete')
		$result['_meta'] = @{ 'io.modelcontextprotocol/serverInfo' = $server }
	}
	return (New-WebMcpResponse -Id $id -Name 'result' -Data $result)
}

#----------------------------------------------------------------------
# ヘッダーの値
#----------------------------------------------------------------------
function ConvertFrom-WebMcpHeader {
	<#
		.SYNOPSIS
			Mcp-Nameヘッダーの値を、元の文字列に戻します(英数字以外を含む値は、「=?base64?～?=」の形で届く)。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	if ($Text -cnotmatch '\A=\?base64\?(.*)\?=\z') { return $Text }
	try { return [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Matches[1])) }
	catch { return '' }
}

#----------------------------------------------------------------------
# 応答の作成
#----------------------------------------------------------------------
function New-WebMcpResponse {
	<#
		.SYNOPSIS
			MCPの応答のオブジェクトを作ります。

		.PARAMETER Id
			要求の番号(JSONのまま)。分からなければ、空文字列。

		.PARAMETER Name
			resultかerror。

		.OUTPUTS
			[PSCustomObject]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'オブジェクトを作るだけで、システムの状態は変更しない')]
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Id,
		[Parameter(Mandatory = $true)][String]$Name,
		[Parameter(Mandatory = $true)]$Data,
		[Parameter(Mandatory = $false)][Int]$Status = 200
	)
	$json = '{{"jsonrpc":"2.0",{0}"{1}":{2}}}' -f $(if ($Id) { '"id":{0},' -f $Id } else { '' }), $Name, (ConvertTo-Json -InputObject $Data -Depth 12 -Compress)
	return (New-WebResponse -Status $Status -Bytes ([System.Text.Encoding]::UTF8.GetBytes($json)))
}

function New-WebMcpError {
	<#
		.SYNOPSIS
			MCPの、エラーの応答のオブジェクトを作ります。

		.OUTPUTS
			[PSCustomObject]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'オブジェクトを作るだけで、システムの状態は変更しない')]
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][Int]$Code,
		[Parameter(Mandatory = $true)][String]$Message,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Id = '',
		[Parameter(Mandatory = $false)]$Data = $null,
		[Parameter(Mandatory = $false)][Int]$Status = 200
	)
	$content = [Ordered]@{ code = $Code ; message = $Message }
	if ($null -ne $Data) { $content.data = $Data }
	return (New-WebMcpResponse -Id $Id -Name 'error' -Data $content -Status $Status)
}

function New-WebMcpToolResult {
	<#
		.SYNOPSIS
			操作の結果を、MCPの形にします。

		.PARAMETER Data
			結果。文字列ならそのまま、それ以外はJSONにして返します。

		.PARAMETER IsError
			操作できなかったとき。AIが、理由を読んでやり直せるように、内容を文章で返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'オブジェクトを作るだけで、システムの状態は変更しない')]
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param (
		[Parameter(Mandatory = $true)]$Data,
		[Switch]$IsError
	)
	$text = if ($Data -is [String]) { $Data } else { ConvertTo-Json -InputObject $Data -Depth 8 -Compress }
	return [Ordered]@{ content = @([Ordered]@{ type = 'text' ; text = $text }) ; isError = [Boolean]$IsError }
}

#endregion 手順(MCP)

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 操作

#----------------------------------------------------------------------
# 操作の一覧
#----------------------------------------------------------------------
function Get-WebMcpTool {
	<#
		.SYNOPSIS
			AIにできる操作の一覧を、MCPの形で返します。ここにない操作は、できません。

		.PARAMETER Basic
			$script:webMcpBasicToolsの操作だけを返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary[]]
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary[]])]
	Param ([Switch]$Basic)
	$text = { Param ($Key) [Ordered]@{ type = 'string' ; description = [String]$script:msg.$Key } }
	$number = { Param ($Key, $Min, $Max, $Default) [Ordered]@{ type = 'integer' ; description = [String]$script:msg.$Key ; minimum = $Min ; maximum = $Max ; default = $Default } }
	$choice = { Param ($Key, $Values) [Ordered]@{ type = 'string' ; description = [String]$script:msg.$Key ; enum = $Values ; default = $Values[0] } }
	$names = { Param ($Key) [Ordered]@{ type = 'array' ; description = [String]$script:msg.$Key ; items = @{ type = 'string' } ; minItems = 1 ; maxItems = 200 } }
	$chapters = [Ordered]@{
		type = 'array' ; description = [String]$script:msg.McpArgChapters ; maxItems = $script:webChapterMax
		items = [Ordered]@{ type = 'object' ; properties = [Ordered]@{ time = (& $text 'McpArgChapterTime') ; title = (& $text 'McpArgChapterTitle') } ; required = @('time', 'title') ; additionalProperties = $false }
	}
	$scenes = [Ordered]@{
		type = 'array' ; description = [String]$script:msg.McpArgScenes ; maxItems = $script:webHighlightMax
		items = [Ordered]@{ type = 'object' ; properties = [Ordered]@{ start = (& $text 'McpArgSceneStart') ; end = (& $text 'McpArgSceneEnd') ; title = (& $text 'McpArgSceneTitle') } ; required = @('start', 'end', 'title') ; additionalProperties = $false }
	}
	$changes = [Ordered]@{
		type = 'array' ; description = [String]$script:msg.McpArgChanges ; minItems = 1 ; maxItems = 20
		items = [Ordered]@{ type = 'object' ; properties = [Ordered]@{ name = (& $text 'McpArgSettingName') ; value = (& $text 'McpArgSettingValue') } ; required = @('name', 'value') ; additionalProperties = $false }
	}
	# Writeは、内容を変える操作。Destructiveは、途中のものが失われる操作。Openは、TVerに問い合わせる操作
	$definitions = @(
		@{ Name = 'check_health' ; Key = 'McpHealth' ; Properties = [Ordered]@{} }
		@{ Name = 'get_status' ; Key = 'McpStatus' ; Properties = [Ordered]@{ log_lines = (& $number 'McpArgLogLines' 0 100 $(if ($Basic) { 5 } else { 20 })) } }
		@{ Name = 'search_saved_videos' ; Key = 'McpVideos' ; Properties = [Ordered]@{ query = (& $text 'McpArgVideoQuery') ; watched = (& $choice 'McpArgWatched' @('any', 'no', 'partly', 'yes')) ; limit = (& $number 'McpArgLimit' 1 50 20) ; offset = (& $number 'McpArgOffset' 0 1000000 0) } }
		@{ Name = 'search_subtitles' ; Key = 'McpSubtitle' ; Properties = [Ordered]@{ query = (& $text 'McpArgSubtitleQuery') ; title = (& $text 'McpArgSubtitleTitle') ; limit = (& $number 'McpArgLimit' 1 20 10) ; offset = (& $number 'McpArgSubtitleOffset' 0 1000000 0) } ; Required = @('query') }
		@{ Name = 'list_series_episodes' ; Key = 'McpSeries' ; Properties = [Ordered]@{ series = (& $text 'McpArgSeries') ; limit = (& $number 'McpArgLimit' 1 100 50) ; offset = (& $number 'McpArgOffset' 0 1000000 0) } ; Required = @('series') }
		@{ Name = 'read_subtitles' ; Key = 'McpReadSubtitle' ; Properties = [Ordered]@{ id = (& $text 'McpArgVideoId') ; from_seconds = (& $number 'McpArgFromSeconds' 0 1000000 0) } ; Required = @('id') }
		@{ Name = 'set_chapters' ; Key = 'McpChapter' ; Properties = [Ordered]@{ id = (& $text 'McpArgVideoId') ; chapters = $chapters } ; Required = @('id', 'chapters') ; Write = $true }
		@{ Name = 'get_now_playing' ; Key = 'McpNow' ; Properties = [Ordered]@{ minutes = (& $number 'McpArgNowMinutes' 1 180 10) } }
		@{ Name = 'set_highlights' ; Key = 'McpHighlight' ; Properties = [Ordered]@{ id = (& $text 'McpArgVideoId') ; scenes = $scenes } ; Required = @('id', 'scenes') ; Write = $true }
		@{ Name = 'read_subtitle_lines' ; Key = 'McpSubtitleLine' ; Properties = [Ordered]@{ id = (& $text 'McpArgVideoId') ; from_line = (& $number 'McpArgFromLine' 1 100000 1) } ; Required = @('id') }
		@{ Name = 'save_translation' ; Key = 'McpTranslation' ; Properties = [Ordered]@{
				id = (& $text 'McpArgVideoId') ; language = (& $text 'McpArgLanguage')
				lines = [Ordered]@{ type = 'array' ; description = [String]$script:msg.McpArgTranslationLines ; items = @{ type = 'string' } ; maxItems = $script:webTranslationMax }
			} ; Required = @('id', 'language', 'lines') ; Write = $true
		}
		@{ Name = 'set_watch_list' ; Key = 'McpWatchList' ; Properties = [Ordered]@{
				title = (& $text 'McpArgWatchListTitle')
				ids = [Ordered]@{ type = 'array' ; description = [String]$script:msg.McpArgWatchListIds ; items = @{ type = 'string' } ; maxItems = $script:webWatchListMax }
			} ; Required = @('title', 'ids') ; Write = $true
		}
		@{ Name = 'find_missing_episodes' ; Key = 'McpMissing' ; Properties = [Ordered]@{ series = (& $text 'McpArgSeriesFilter') ; days = (& $number 'McpArgMissingDays' 1 3650 60) } }
		@{ Name = 'suggest_videos' ; Key = 'McpSuggest' ; Properties = [Ordered]@{ max_minutes = (& $number 'McpArgMaxMinutes' 0 1000 0) ; query = (& $text 'McpArgSuggestQuery') ; limit = (& $number 'McpArgLimit' 1 30 12) } }
		@{ Name = 'get_viewing_habits' ; Key = 'McpHabit' ; Properties = [Ordered]@{} }
		@{ Name = 'list_downloads' ; Key = 'McpDownloads' ; Properties = [Ordered]@{
				from = (& $text 'McpArgFrom') ; to = (& $text 'McpArgTo') ; result = (& $choice 'McpArgResult' @('any', 'failed')) ; query = (& $text 'McpArgDownloadQuery')
				limit = (& $number 'McpArgLimit' 1 100 50) ; offset = (& $number 'McpArgOffset' 0 1000000 0)
			}
		}
		@{ Name = 'get_statistics' ; Key = 'McpStats' ; Properties = [Ordered]@{ period = (& $choice 'McpArgPeriod' @('12w', '1y', 'all')) } }
		@{ Name = 'get_problems' ; Key = 'McpProblems' ; Properties = [Ordered]@{ days = (& $number 'McpArgDays' 1 30 3) } }
		@{ Name = 'run_diagnosis' ; Key = 'McpDiagnosis' ; Properties = [Ordered]@{} }
		@{ Name = 'search_tver' ; Key = 'McpSearch' ; Properties = [Ordered]@{ query = (& $text 'McpArgSearchQuery') } ; Required = @('query') ; Open = $true }
		@{ Name = 'list_episodes' ; Key = 'McpEpisodes' ; Properties = [Ordered]@{ program = (& $text 'McpArgProgram') } ; Required = @('program') ; Open = $true }
		@{ Name = 'find_expiring' ; Key = 'McpExpiring' ; Properties = [Ordered]@{ days = (& $number 'McpArgExpiringDays' 1 14 3) } ; Open = $true }
		@{ Name = 'save_video' ; Key = 'McpSave' ; Properties = [Ordered]@{ episode = (& $text 'McpArgEpisode') } ; Required = @('episode') ; Write = $true ; Open = $true }
		@{ Name = 'list_keywords' ; Key = 'McpKeywords' ; Properties = [Ordered]@{ query = (& $text 'McpArgKeywordQuery') } }
		@{ Name = 'enable_keyword' ; Key = 'McpKeywordOn' ; Properties = [Ordered]@{ keyword = (& $text 'McpArgKeywordOn') } ; Required = @('keyword') ; Write = $true ; Open = $true }
		@{ Name = 'disable_keyword' ; Key = 'McpKeywordOff' ; Properties = [Ordered]@{ keyword = (& $text 'McpArgKeywordOff') } ; Required = @('keyword') ; Write = $true }
		@{ Name = 'start_download' ; Key = 'McpStart' ; Properties = [Ordered]@{ mode = (& $choice 'McpArgMode' @('loop', 'once')) } ; Write = $true ; Open = $true }
		@{ Name = 'stop_download' ; Key = 'McpStop' ; Properties = [Ordered]@{} ; Write = $true ; Destructive = $true }
		@{ Name = 'find_cleanup_candidates' ; Key = 'McpCleanup' ; Properties = [Ordered]@{
				watched = (& $choice 'McpArgWatched' @('yes', 'partly', 'no', 'any')) ; older_than_days = (& $number 'McpArgOlder' 0 3650 0) ; sort = (& $choice 'McpArgSort' @('largest', 'oldest')) ; query = (& $text 'McpArgDownloadQuery')
				limit = (& $number 'McpArgLimit' 1 100 30) ; offset = (& $number 'McpArgOffset' 0 1000000 0)
			}
		}
		@{ Name = 'propose_cleanup' ; Key = 'McpProposeCleanup' ; Properties = [Ordered]@{ ids = (& $names 'McpArgCleanupIds') ; reason = (& $text 'McpArgReason') } ; Required = @('ids', 'reason') ; Write = $true }
		@{ Name = 'find_ignore_candidates' ; Key = 'McpIgnore' ; Properties = [Ordered]@{ min_count = (& $number 'McpArgMinCount' 2 100 5) } }
		@{ Name = 'propose_ignore' ; Key = 'McpProposeIgnore' ; Properties = [Ordered]@{ text = (& $text 'McpArgIgnoreText') ; reason = (& $text 'McpArgReason') } ; Required = @('text', 'reason') ; Write = $true }
		@{ Name = 'get_settings' ; Key = 'McpSetting' ; Properties = [Ordered]@{} }
		@{ Name = 'propose_settings' ; Key = 'McpProposeSetting' ; Properties = [Ordered]@{ changes = $changes ; reason = (& $text 'McpArgReason') } ; Required = @('changes', 'reason') ; Write = $true }
	)
	return @($definitions.Where({ !$Basic -or ($_.Name -cin $script:webMcpBasicTools) }).ForEach({
				$titleKey = '{0}Title' -f $_.Key
				$textKey = '{0}Text' -f $_.Key
				# 「基本だけ」で見せない操作に触れている説明と、返す内容が違う操作の説明は、別の文にする
				if ($Basic -and ($_.Name -cin 'start_download', 'list_keywords')) { $textKey += 'Basic' }
				$title = [String]$script:msg.$titleKey
				$schema = [Ordered]@{ type = 'object' ; properties = $_.Properties ; additionalProperties = $false }
				if ($_.ContainsKey('Required')) { $schema.required = $_.Required }
				[Ordered]@{
					name = $_.Name ; title = $title ; description = [String]$script:msg.$textKey ; inputSchema = $schema
					annotations = [Ordered]@{ title = $title ; readOnlyHint = !$_.ContainsKey('Write') ; destructiveHint = $_.ContainsKey('Destructive') ; idempotentHint = $true ; openWorldHint = $_.ContainsKey('Open') }
				}
			}))
}

#----------------------------------------------------------------------
# 操作の実行
#----------------------------------------------------------------------
function Invoke-WebMcpTool {
	<#
		.SYNOPSIS
			AIから頼まれた操作を行い、結果をMCPの形で返します。

		.PARAMETER Name
			操作の名前(Get-WebMcpToolにあるもの)。

		.PARAMETER Arguments
			AIが指定した値。

		.PARAMETER Basic
			「基本だけ」でつないだAIなら付けます。一度に読める量の少ないモデルでも扱えるように、返す量を減らします。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param (
		[Parameter(Mandatory = $true)][String]$Name,
		[Parameter(Mandatory = $true)][System.Collections.IDictionary]$Arguments,
		[Switch]$Basic
	)
	$now = [DateTime]::UtcNow
	while (($script:webMcpCalls.Count -gt 0) -and (($now - $script:webMcpCalls.Peek()).TotalSeconds -ge 60)) { $script:webMcpCalls.Dequeue() | Out-Null }
	if ($script:webMcpCalls.Count -ge $script:webMcpMaxCall) { return (New-WebMcpToolResult -Data ([String]$script:msg.McpTooMany) -IsError) }
	$script:webMcpCalls.Enqueue($now)
	try {
		$result = switch -CaseSensitive ($Name) {
			'check_health' { Get-WebMcpHealth }
			'get_status' { Get-WebMcpStatus -LogLines (Get-WebMcpNumber -Value $Arguments['log_lines'] -Min 0 -Max 100 -Default $(if ($Basic) { 5 } else { 20 })) }
			'search_saved_videos' { Find-WebMcpVideo -Text (Get-WebMcpText -Value $Arguments['query']) -Watched (Get-WebMcpText -Value $Arguments['watched']) -Limit (Get-WebMcpNumber -Value $Arguments['limit'] -Min 1 -Max 50 -Default 20) -Offset (Get-WebMcpNumber -Value $Arguments['offset'] -Min 0 -Max 1000000 -Default 0) }
			'list_downloads' {
				Get-WebMcpDownload -From (Get-WebMcpText -Value $Arguments['from']) -To (Get-WebMcpText -Value $Arguments['to']) -FailedOnly:($Arguments['result'] -ceq 'failed') -Text (Get-WebMcpText -Value $Arguments['query']) `
					-Limit (Get-WebMcpNumber -Value $Arguments['limit'] -Min 1 -Max 100 -Default 50) -Offset (Get-WebMcpNumber -Value $Arguments['offset'] -Min 0 -Max 1000000 -Default 0)
			}
			'get_statistics' {
				Initialize-DownloadStats
				Get-WebStats -Period (Get-WebMcpText -Value $Arguments['period'])
			}
			'get_problems' { Get-WebMcpProblem -Days (Get-WebMcpNumber -Value $Arguments['days'] -Min 1 -Max 30 -Default 3) }
			'run_diagnosis' { Get-WebMcpDiagnosis }
			'search_tver' { Search-WebMcpTver -Text (Get-WebMcpText -Value $Arguments['query']) }
			'list_keywords' { Get-WebMcpKeyword -Text (Get-WebMcpText -Value $Arguments['query']) -Basic:$Basic }
			'enable_keyword' { Set-WebMcpKeyword -Text (Get-WebMcpText -Value $Arguments['keyword']) -Enable }
			'disable_keyword' { Set-WebMcpKeyword -Text (Get-WebMcpText -Value $Arguments['keyword']) }
			'start_download' { Start-WebMcpDownload -Mode (Get-WebMcpText -Value $Arguments['mode']) }
			'stop_download' { Stop-WebMcpDownload }
			'list_episodes' { Get-WebMcpEpisode -Text (Get-WebMcpText -Value $Arguments['program']) }
			'find_expiring' { Get-WebMcpExpiring -Days (Get-WebMcpNumber -Value $Arguments['days'] -Min 1 -Max 14 -Default 3) }
			'save_video' { Add-WebMcpSave -Text (Get-WebMcpText -Value $Arguments['episode']) }
			'search_subtitles' {
				Search-WebMcpSubtitle -Text (Get-WebMcpText -Value $Arguments['query']) -Title (Get-WebMcpText -Value $Arguments['title']) `
					-Limit (Get-WebMcpNumber -Value $Arguments['limit'] -Min 1 -Max 20 -Default 10) -Offset (Get-WebMcpNumber -Value $Arguments['offset'] -Min 0 -Max 1000000 -Default 0)
			}
			'list_series_episodes' { Get-WebMcpSeries -Text (Get-WebMcpText -Value $Arguments['series']) -Limit (Get-WebMcpNumber -Value $Arguments['limit'] -Min 1 -Max 100 -Default 50) -Offset (Get-WebMcpNumber -Value $Arguments['offset'] -Min 0 -Max 1000000 -Default 0) }
			'read_subtitles' { Get-WebMcpSubtitleText -Id (Get-WebMcpText -Value $Arguments['id']) -From (Get-WebMcpNumber -Value $Arguments['from_seconds'] -Min 0 -Max 1000000 -Default 0) }
			'set_chapters' {
				# 指定を忘れたときに、前の目次を消さない
				if ($Arguments['chapters'] -isnot [System.Collections.IList]) { [String]$script:msg.McpChapterInvalid }
				else { Set-WebMcpChapter -Id (Get-WebMcpText -Value $Arguments['id']) -Chapter @($Arguments['chapters']) }
			}
			'get_now_playing' { Get-WebMcpNowPlaying -Minutes (Get-WebMcpNumber -Value $Arguments['minutes'] -Min 1 -Max 180 -Default 10) }
			'set_highlights' {
				if ($Arguments['scenes'] -isnot [System.Collections.IList]) { [String]$script:msg.McpHighlightInvalid }
				else { Set-WebMcpHighlight -Id (Get-WebMcpText -Value $Arguments['id']) -Scene @($Arguments['scenes']) }
			}
			'read_subtitle_lines' { Get-WebMcpSubtitleLine -Id (Get-WebMcpText -Value $Arguments['id']) -From (Get-WebMcpNumber -Value $Arguments['from_line'] -Min 1 -Max 100000 -Default 1) }
			'save_translation' {
				if (($Arguments['lines'] -isnot [System.Collections.IList]) -or ($Arguments['lines'].Count -gt $script:webTranslationMax)) { [String]$script:msg.McpTranslationInvalid }
				else { Add-WebMcpTranslation -Id (Get-WebMcpText -Value $Arguments['id']) -Language (Get-WebMcpText -Value $Arguments['language']) -Line @($Arguments['lines']) }
			}
			'set_watch_list' {
				if (($Arguments['ids'] -isnot [System.Collections.IList]) -or ($Arguments['ids'].Count -gt $script:webWatchListMax)) { [String]$script:msg.McpWatchListInvalid -f $script:webWatchListMax }
				else { Set-WebMcpWatchList -Title (Get-WebMcpText -Value $Arguments['title']) -Id @($Arguments['ids'].ForEach({ [String]$_ })) }
			}
			'find_missing_episodes' { Get-WebMcpMissing -Text (Get-WebMcpText -Value $Arguments['series']) -Days (Get-WebMcpNumber -Value $Arguments['days'] -Min 1 -Max 3650 -Default 60) }
			'suggest_videos' { Get-WebMcpSuggestion -Text (Get-WebMcpText -Value $Arguments['query']) -MaxMinutes (Get-WebMcpNumber -Value $Arguments['max_minutes'] -Min 0 -Max 1000 -Default 0) -Limit (Get-WebMcpNumber -Value $Arguments['limit'] -Min 1 -Max 30 -Default 12) }
			'get_viewing_habits' { Get-WebMcpHabit }
			'get_settings' { Get-WebMcpSetting }
			'propose_settings' { Add-WebMcpSetting -Change @(@($Arguments['changes']).Where({ $_ -is [System.Collections.IDictionary] }) | Select-Object -First 20) -Reason (Get-WebMcpText -Value $Arguments['reason']) }
			'find_cleanup_candidates' {
				Get-WebMcpCleanup -Watched (Get-WebMcpText -Value $Arguments['watched']) -OlderThanDays (Get-WebMcpNumber -Value $Arguments['older_than_days'] -Min 0 -Max 3650 -Default 0) -Sort (Get-WebMcpText -Value $Arguments['sort']) `
					-Text (Get-WebMcpText -Value $Arguments['query']) -Limit (Get-WebMcpNumber -Value $Arguments['limit'] -Min 1 -Max 100 -Default 30) -Offset (Get-WebMcpNumber -Value $Arguments['offset'] -Min 0 -Max 1000000 -Default 0)
			}
			'propose_cleanup' { Add-WebMcpCleanup -Id @(@($Arguments['ids']).Where({ ($_ -is [String]) -and $_ }) | Select-Object -First 200) -Reason (Get-WebMcpText -Value $Arguments['reason']) }
			'find_ignore_candidates' { Get-WebMcpIgnoreCandidate -MinCount (Get-WebMcpNumber -Value $Arguments['min_count'] -Min 2 -Max 100 -Default 5) }
			'propose_ignore' { Add-WebMcpIgnore -Text (Get-WebMcpText -Value $Arguments['text']) -Reason (Get-WebMcpText -Value $Arguments['reason']) }
		}
		# 文字列は、操作できなかった理由
		return (New-WebMcpToolResult -Data $result -IsError:($result -is [String]))
	} catch {
		# 例外の内容には、フォルダの場所などが入ることがあるので、AIには返さず、このPCにだけ表示する
		Write-Warning ('MCP {0}: {1}' -f $Name, $_.Exception.Message)
		return (New-WebMcpToolResult -Data ([String]$script:msg.McpFailed) -IsError)
	}
}

#----------------------------------------------------------------------
# AIが指定した値の読み取り
#----------------------------------------------------------------------
function Get-WebMcpText {
	<#
		.SYNOPSIS
			AIが指定した値を、1行の文字列にします。長すぎる分は、切り捨てます。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowNull()]$Value)
	# ConvertFrom-Jsonは、日時の形の文字列を、日時に変える
	$text = if ($Value -is [DateTime]) { $Value.ToString('yyyy-MM-dd') } else { ([String]$Value -replace '[\s\p{C}]+', ' ').Trim() }
	return $text.Substring(0, [Math]::Min($text.Length, 200))
}

function Get-WebMcpNumber {
	<#
		.SYNOPSIS
			AIが指定した値を、範囲の中の整数にします。数字でなければ、Defaultを返します。

		.OUTPUTS
			[Int]
	#>
	[OutputType([Int])]
	Param (
		[Parameter(Mandatory = $true)][AllowNull()]$Value,
		[Parameter(Mandatory = $true)][Int]$Min,
		[Parameter(Mandatory = $true)][Int]$Max,
		[Parameter(Mandatory = $true)][Int]$Default
	)
	$number = [Double]0
	if (($null -eq $Value) -or ![Double]::TryParse([String]$Value, [Ref]$number) -or [Double]::IsNaN($number)) { return $Default }
	return [Int][Math]::Truncate([Math]::Min([Math]::Max($number, $Min), $Max))
}

#----------------------------------------------------------------------
# AIに見せない文字を除く
#----------------------------------------------------------------------
function Hide-WebMcpSecret {
	<#
		.SYNOPSIS
			AIに返す文字から、認証情報と合言葉を取り除きます。操作の結果は、すべて、返す直前にここを通します。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	$secrets = @(foreach ($name in 'myPlatformUID', 'myPlatformToken', 'myMemberSID', 'platformUID', 'platformToken', 'proxyUrl', 'webToken', 'webRemoteToken') { '{0}' -f (Get-Variable -Name $name -Scope Script -ValueOnly -ErrorAction SilentlyContinue) })
	$secrets += [String]$script:webRemoteSaved.Secret
	foreach ($value in $secrets) {
		if (!$value) { continue }
		# JSONにしたあとの形でも探す
		foreach ($form in $value, (ConvertTo-Json -InputObject $value -Compress).Trim('"')) { $Text = $Text.Replace($form, '***') }
	}
	return $Text
}

function Protect-WebMcpText {
	<#
		.SYNOPSIS
			実行ログなどの文字から、認証情報と、このPCのフォルダの場所を取り除きます。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	if (!$Text) { return '' }
	$values = { Param ($Names) foreach ($name in $Names) { ('{0}' -f (Get-Variable -Name $name -Scope Script -ValueOnly -ErrorAction SilentlyContinue)).Split(';').Trim() } }
	$Text = Hide-WebMcpSecret -Text $Text
	# 長いものから順に置き換える(ホームフォルダの中に、保存先などがあるため)
	$folders = @(& $values @('downloadBaseDir', 'downloadWorkDir', 'saveBaseDir')) + @([System.IO.Path]::GetFullPath((Join-Path $script:scriptRoot '..')), [Environment]::GetFolderPath('UserProfile'))
	foreach ($folder in ($folders | Sort-Object -Property Length -Descending)) {
		$folder = $folder.TrimEnd('/', '\')
		if ($folder.Length -gt 2) { $Text = $Text.Replace($folder, '…', [StringComparison]::OrdinalIgnoreCase) }
	}
	return $Text
}

#----------------------------------------------------------------------
# 進み具合
#----------------------------------------------------------------------
function Get-WebMcpProgress {
	<#
		.SYNOPSIS
			画面に渡す進み具合を、AIに返す形にします。進み具合がなければ、$nullを返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ([Parameter(Mandatory = $true)][AllowNull()]$Progress)
	if ($null -eq $Progress) { return $null }
	$result = [Ordered]@{ step = (Protect-WebMcpText -Text $Progress.text) ; count = $Progress.count ; percent = [Int]($Progress.rate * 100) ; waiting_for_next_run = $Progress.waiting }
	if ($null -ne $Progress.endAt) {
		$end = [DateTimeOffset]::FromUnixTimeMilliseconds($Progress.endAt)
		$result.expected_end = $end.ToLocalTime().ToString('yyyy-MM-dd HH:mm')
		# 時刻の引き算を間違えるAIがあるので、残りの時間も返す
		$result.minutes_left = [Int][Math]::Max(0, [Math]::Ceiling(($end - [DateTimeOffset]::UtcNow).TotalMinutes))
	}
	return $result
}

#----------------------------------------------------------------------
# フォルダの空き容量
#----------------------------------------------------------------------
function Get-WebMcpDisk {
	<#
		.SYNOPSIS
			作業用・ダウンロード先・移動先のフォルダの空き容量を、フォルダの場所を含めずに返します。

		.DESCRIPTION
			空き容量は、ダウンロードを止めるかどうかの判断と同じ方法で調べます。
			繰り返し聞かれても調べ直しすぎないよう、1分間は、前の結果を返します。

		.OUTPUTS
			[Object[]]
			フォルダごとの name(work、download、save1～)、state(ok、low、full、unavailable、unknown)、free_gb、stops_below_gb(これを下回ると、ダウンロードを止める)。
	#>
	[OutputType([Object[]])]
	Param ()
	if (($null -ne $script:webMcpDisk) -and (([DateTime]::UtcNow - $script:webMcpDisk.At).TotalSeconds -lt 60)) { return $script:webMcpDisk.Data }
	$targets = [System.Collections.Generic.List[Object]]::new()
	$targets.Add(@{ Name = 'work' ; Path = [String]$script:downloadWorkDir ; Limit = [Int64]$script:minDownloadWorkDirCapacity })
	$targets.Add(@{ Name = 'download' ; Path = [String]$script:downloadBaseDir ; Limit = [Int64]$script:minDownloadBaseDirCapacity })
	$number = 0
	foreach ($path in @(([String]$script:saveBaseDir).Split(';').Trim().Where({ $_ }))) { $number++ ; $targets.Add(@{ Name = 'save{0}' -f $number ; Path = $path ; Limit = [Int64]0 }) }
	# 止まる容量まで、この容量(MB)を切ったら、残りが少ないとみなす
	$margin = 10240
	$data = @(foreach ($target in $targets.Where({ $_.Path })) {
			$item = [Ordered]@{ name = $target.Name ; state = 'unavailable' }
			if (Test-Path -LiteralPath $target.Path -PathType Container) {
				# 調べられないときは、大きな値と一緒に、メッセージが返る
				$notice = $null
				$free = Get-RemainingCapacity -TargetDir $target.Path -InformationVariable notice -InformationAction SilentlyContinue
				if ($notice) { $item.state = 'unknown' }
				else {
					$item.state = if ($free -lt $target.Limit) { 'full' } elseif ($free -lt ($target.Limit + $margin)) { 'low' } else { 'ok' }
					$item.free_gb = [Math]::Round($free / 1024, 1)
				}
			}
			if ($target.Limit -gt 0) { $item.stops_below_gb = [Math]::Round($target.Limit / 1024, 1) }
			$item
		})
	$script:webMcpDisk = @{ At = [DateTime]::UtcNow ; Data = $data }
	return $data
}

#----------------------------------------------------------------------
# 見守り
#----------------------------------------------------------------------
function Get-WebMcpHealth {
	<#
		.SYNOPSIS
			ダウンロードが止まっていないか、空き容量が足りているかを、短くまとめて返します。

		.DESCRIPTION
			AIが、定期的に確かめたり、ウィジェットに表示したりするためのものです。
			resultは、problem(止まっているか、止まるおそれが大きい)、attention(念のため確かめたほうがよい)、okのどれかで、reasonsに理由が入ります。
			処理が動いていないのは、わざと止めているときもあるので、attentionにします。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$state = Get-WebStateData -Since $script:webLogSeq -Generation $script:webLogGeneration
	$isRunning = [Boolean]$state.running
	$disks = @(Get-WebMcpDisk)
	Initialize-DownloadStats
	$downloads = @(Import-WebStatsRecord)
	$dayAgo = [DateTime]::Now.AddDays(-1)
	$recent = @($downloads.Where({ $_.Time -ge $dayAgo }))
	$failed = @($recent.Where({ $_.Result -cin 'ng', 'missing' })).Count
	$last = if ($downloads.Count -gt 0) { ($downloads | Measure-Object -Property Time -Maximum).Maximum } else { $null }
	$quietMinutes = if ($isRunning -and ($null -ne $script:webActiveAt)) { [Int][Math]::Floor(([DateTime]::UtcNow - $script:webActiveAt).TotalMinutes) } else { $null }
	$problems = @(
		if (!$isRunning -and ($script:webStatusKind -eq 'failed')) { 'process_failed' }
		# 停止する時間帯の間は、1時間に1回だけ出力するので、それより長く待つ
		if (($null -ne $quietMinutes) -and ($quietMinutes -ge 90)) { 'no_output_for_90_minutes' }
		foreach ($disk in $disks) { if ($disk.state -in 'full', 'unavailable') { 'disk_{0}:{1}' -f $disk.state, $disk.name } }
	)
	$attentions = @(
		# 強制停止は、利用者が止めたとき。止まっていても、異常ではない
		if (!$isRunning -and ($script:webStatusKind -eq 'stopped')) { 'stopped_on_request' }
		elseif (!$isRunning -and ($script:webStatusKind -ne 'failed')) { 'not_running' }
		foreach ($disk in $disks) { if ($disk.state -in 'low', 'unknown') { 'disk_{0}:{1}' -f $disk.state, $disk.name } }
		if ($failed -gt 0) { 'validation_failed_in_24h' }
	)
	return [Ordered]@{
		now                   = [DateTime]::Now.ToString('yyyy-MM-dd HH:mm')
		result                = if ($problems.Count -gt 0) { 'problem' } elseif ($attentions.Count -gt 0) { 'attention' } else { 'ok' }
		reasons               = @($problems + $attentions)
		running               = $isRunning
		status                = Protect-WebMcpText -Text $state.status
		progress              = Get-WebMcpProgress -Progress $state.progress
		minutes_since_output  = $quietMinutes
		next_start            = if ($null -ne $script:webLoopStartAt) { $script:webLoopStartAt.ToLocalTime().ToString('yyyy-MM-dd HH:mm') } else { $null }
		last_download         = if ($null -ne $last) { ([DateTime]$last).ToString('yyyy-MM-dd HH:mm') } else { $null }
		downloads_24h         = $recent.Count
		validation_failed_24h = $failed
		disks                 = $disks
	}
}

#----------------------------------------------------------------------
# 状況
#----------------------------------------------------------------------
function Get-WebMcpStatus {
	<#
		.SYNOPSIS
			実行中の処理、進み具合、実行ログの最後の部分を返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ([Parameter(Mandatory = $true)][Int]$LogLines)
	$state = Get-WebStateData -Since ([Math]::Max(0, $script:webLogSeq - $LogLines)) -Generation $script:webLogGeneration
	return [Ordered]@{
		version         = [String]$script:appVersion
		now             = [DateTime]::Now.ToString('yyyy-MM-dd HH:mm')
		running         = [Boolean]$state.running
		status          = Protect-WebMcpText -Text $state.status
		progress        = Get-WebMcpProgress -Progress $state.progress
		waiting_to_save = @(Get-WebMcpWaiting)
		processes       = @((Get-WebProcessData).processes.ForEach({ [Ordered]@{ name = $_.name ; target = (Protect-WebMcpText -Text $_.target) ; minutes = [Math]::Round($_.seconds / 60, 1) } }))
		log             = @(if ($LogLines -gt 0) { $state.logs.ForEach({ Protect-WebMcpText -Text $_.m }) })
	}
}

#----------------------------------------------------------------------
# 保存した番組
#----------------------------------------------------------------------
function Find-WebMcpVideo {
	<#
		.SYNOPSIS
			保存した番組を、フォルダの名前、番組の名前、説明文から探し、新しい順に返します。

		.DESCRIPTION
			番組が多いと、説明文を読み終わるまでに時間がかかります。まだ読んでいない番組は、名前だけで探します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		# 見た記録で絞り込む(no、partly、yes)。ほかの値なら、絞り込まない
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Watched,
		[Parameter(Mandatory = $true)][Int]$Limit,
		[Parameter(Mandatory = $true)][Int]$Offset
	)
	$state = Get-WebMcpVideoState
	$index = $script:webVideoIndex
	if ($null -eq $index) { return [String]$(if ($state.scanning) { $script:msg.McpVideosNotReady } else { $script:msg.McpVideosNoFolder }) }
	$found = $script:webVideoDetail.Found
	$ids = @($index.Order)
	if ($Text) {
		$matched = [System.Collections.Generic.HashSet[String]]::new([String[]]@(Find-WebVideoText -Text $Text))
		$words = @($Text.Normalize([System.Text.NormalizationForm]::FormKC).ToLowerInvariant().Split([Char[]]$null, [System.StringSplitOptions]::RemoveEmptyEntries))
		$ids = @(foreach ($id in $ids) {
				if ($matched.Contains($id)) { $id ; continue }
				if ($found.ContainsKey($id)) { continue }
				$path = [String]$index.Paths[$id]
				$name = ('{0} {1}' -f [System.IO.Path]::GetFileName([System.IO.Path]::GetDirectoryName($path)), [System.IO.Path]::GetFileNameWithoutExtension($path)).Normalize([System.Text.NormalizationForm]::FormKC).ToLowerInvariant()
				if ($words.Where({ !$name.Contains($_) }).Count -eq 0) { $id }
			})
	}
	$records = Get-WebWatchRecord
	$getWatched = { Param ($Name) if (!$records.ContainsKey($Name)) { 'no' } elseif ($records[$Name].done) { 'yes' } else { 'partly' } }
	if ($Watched -cin 'no', 'partly', 'yes') { $ids = @(foreach ($id in $ids) { if ((& $getWatched ([System.IO.Path]::GetFileNameWithoutExtension([String]$index.Paths[$id]))) -ceq $Watched) { $id } }) }
	$roots = @($script:webVideoRoots.ForEach({ [System.IO.Path]::TrimEndingDirectorySeparator($_) }))
	$items = @(foreach ($id in ($ids | Select-Object -Skip $Offset -First $Limit)) {
			$path = [String]$index.Paths[$id]
			$folder = [System.IO.Path]::GetDirectoryName($path)
			$name = [System.IO.Path]::GetFileNameWithoutExtension($path)
			$file = [System.IO.FileInfo]::new((Resolve-WebVideoPath -Path $path))
			$item = [Ordered]@{ id = $id ; title = $name ; series = $(if ($folder -cin $roots) { '' } else { [System.IO.Path]::GetFileName($folder) }) }
			if ($file.Exists) { $item.saved = $file.LastWriteTime.ToString('yyyy-MM-dd') ; $item.megabytes = [Int]($file.Length / 1MB) }
			if ($found.ContainsKey($id)) {
				if ($found[$id][0] -gt 0) { $item.minutes = [Int][Math]::Round($found[$id][0] / 60) }
				# 件数を絞ったときだけ、説明文を全部返す(返す量を増やしすぎないため)
				$description = [String]$found[$id][2]
				$item.description = if (($Limit -gt 5) -and ($description.Length -gt 200)) { $description.Substring(0, 200) + '…' } else { $description }
			}
			$item.watched = & $getWatched $name
			$item
		})
	$result = [Ordered]@{ total = $ids.Count ; offset = $Offset ; videos = $items }
	if ($state.scanning -or ($state.detailed -ne -1)) { $result.note = [String]$script:msg.McpVideosPartial }
	return $result
}

#----------------------------------------------------------------------
# ダウンロードの記録
#----------------------------------------------------------------------
function Get-WebMcpDownload {
	<#
		.SYNOPSIS
			ダウンロードの記録を、日付や検証の結果で絞り込んで、新しい順に返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$From,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$To,
		[Switch]$FailedOnly,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		[Parameter(Mandatory = $true)][Int]$Limit,
		[Parameter(Mandatory = $true)][Int]$Offset
	)
	$start = [DateTime]::MinValue
	$end = [DateTime]::MaxValue
	$culture = [Globalization.CultureInfo]::InvariantCulture
	if ($From -and ![DateTime]::TryParseExact($From, 'yyyy-MM-dd', $culture, 'None', [Ref]$start)) { return [String]$script:msg.McpDateInvalid }
	if ($To) {
		if (![DateTime]::TryParseExact($To, 'yyyy-MM-dd', $culture, 'None', [Ref]$end)) { return [String]$script:msg.McpDateInvalid }
		if ($end.Date -lt [DateTime]::MaxValue.Date) { $end = $end.AddDays(1) }
	}
	$simplify = { Param ($Value) ([String]$Value).Normalize([System.Text.NormalizationForm]::FormKC).ToLowerInvariant() }
	$words = @((& $simplify $Text).Split([Char[]]$null, [System.StringSplitOptions]::RemoveEmptyEntries))
	Initialize-DownloadStats
	$records = @(foreach ($record in @(Import-WebStatsRecord)) {
			if (($record.Time -lt $start) -or ($record.Time -ge $end)) { continue }
			if ($FailedOnly -and ($record.Result -cnotin 'ng', 'missing')) { continue }
			if ($words.Count -gt 0) {
				$name = & $simplify ('{0} {1}' -f $record.Series, $record.Title)
				if ($words.Where({ !$name.Contains($_) }).Count -gt 0) { continue }
			}
			$record
		})
	return [Ordered]@{
		total     = $records.Count
		offset    = $Offset
		downloads = @($records | Sort-Object -Property Time -Descending -Stable | Select-Object -Skip $Offset -First $Limit | ForEach-Object {
				[Ordered]@{ time = $_.Time.ToString('yyyy-MM-dd HH:mm') ; series = $_.Series ; title = $_.Title ; media = $_.Media ; keyword = $_.Keyword ; result = $(if ($_.Result) { $_.Result } else { 'not_checked' }) }
			})
	}
}

#----------------------------------------------------------------------
# 警告とエラー
#----------------------------------------------------------------------
function Hide-WebMcpUrl {
	<#
		.SYNOPSIS
			ツールのエラーなどの文字から、認証情報が入ることのある、URLの細かい部分やヘッダーの値を取り除きます。

		.DESCRIPTION
			TVerとTVerRecのページ以外のURLは、サーバーの名前だけを残します(動画のURLには、場所の部分にも、署名が入ることがあるため)。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	$Text = $Text -replace '(?i)(\b(?:proxy-)?authorization|\b(?:set-)?cookie)\b.*', '$1 ***'
	$Text = $Text -replace '(?i)\b([a-z][a-z0-9+.-]*://)[^/\s@]+@', '$1***@'
	$Text = $Text -replace '(?i)\b(https?://(?:[a-z0-9-]+\.)*tver\.jp(?::\d+)?(?:/[^\s?#"''<>]*)?)[?#][^\s"''<>]*', '$1'
	$Text = $Text -replace '(?i)\b(https?://(?!(?:[a-z0-9-]+\.)*tver\.jp(?:[:/\s"''<>]|$)|github\.com/dongaba/TVerRec/)[^/\s?#"''<>]+)[/?#][^\s"''<>]*', '$1/…'
	return ($Text -replace '(?i)([a-z0-9_.-]*(?:token|secret|password|passwd|signature|session|api_?key|_uid|_sid)["'']?\s*[=:]\s*)("[^"]*"|''[^'']*''|[^\s&,;]+)', '$1***')
}

function Get-WebMcpProblem {
	<#
		.SYNOPSIS
			原因を調べるために、実行ログの警告とエラー、yt-dlpとffmpegが残したエラーの最後の部分を返します。

		.DESCRIPTION
			ツールのエラーのファイルは、同じフォルダを使うほかのPCの分も混ざります。
			返す量を増やしすぎないように、実行ログは新しいほうから50件、ファイルは新しいほうから5つ、それぞれ最後の10行だけを返します。

		.PARAMETER Days
			ツールのエラーを、何日前までさかのぼるか。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ([Parameter(Mandatory = $true)][Int]$Days)
	$clean = {
		Param ($Line)
		$safe = (Hide-WebMcpUrl -Text (Protect-WebMcpText -Text ([String]$Line))).Trim()
		$safe.Substring(0, [Math]::Min($safe.Length, 500))
	}
	$oldest = [DateTime]::Now.AddDays(-$Days)
	$files = @(Get-ChildItem -Path (Join-Path $script:logDir '*') -Include 'ytdl_err_*.log', 'ffmpeg_err_*.log' -File -ErrorAction SilentlyContinue |
			Where-Object { ($_.Length -gt 0) -and ($_.LastWriteTime -ge $oldest) } | Sort-Object -Property LastWriteTime -Descending)
	return [Ordered]@{
		log              = @($script:webLog.Where({ $_.t -in 'Warning', 'Error' }) | Select-Object -Last 50 | ForEach-Object { [Ordered]@{ type = $_.t.ToLowerInvariant() ; text = (& $clean $_.m) } })
		tool_errors      = @(foreach ($file in ($files | Select-Object -First 5)) {
				# ツールが書いている途中や、消したあとのファイルは、読めないことがある
				$lines = @(Get-Content -LiteralPath $file.FullName -Tail 10 -Encoding UTF8 -ErrorAction SilentlyContinue).Where({ ![String]::IsNullOrWhiteSpace($_) })
				if ($lines.Count -eq 0) { continue }
				[Ordered]@{ tool = $(if ($file.Name.StartsWith('ytdl')) { 'yt-dlp' } else { 'ffmpeg' }) ; time = $file.LastWriteTime.ToString('yyyy-MM-dd HH:mm') ; lines = @($lines.ForEach({ & $clean $_ })) }
			})
		tool_error_files = $files.Count
		wiki             = 'https://github.com/dongaba/TVerRec/wiki'
	}
}

#----------------------------------------------------------------------
# 診断
#----------------------------------------------------------------------
function Get-WebMcpDiagnosis {
	<#
		.SYNOPSIS
			環境の診断を始めるか、始めてあれば、その結果を返します。

		.DESCRIPTION
			診断には数秒かかり、待つと画面の応答も止まるので、1回目は始めるだけにし、2回目で結果を返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$data = Get-WebDiagnosis
	if (!$data.running -and !$script:webMcpDiagnosing) { Start-WebDiagnosis ; $data.running = $true }
	$script:webMcpDiagnosing = [Boolean]$data.running
	if ($data.running) { return [Ordered]@{ finished = $false ; note = [String]$script:msg.McpDiagnosisRunning } }
	if ($data.error) { return (Protect-WebMcpText -Text $data.error) }
	return [Ordered]@{
		finished = $true
		summary  = [String]$data.summary
		items    = @($data.items.ForEach({ [Ordered]@{ name = $_.name ; status = $_.status ; detail = (Protect-WebMcpText -Text $_.detail) ; fix = (Protect-WebMcpText -Text $_.fix) ; wiki = $_.wiki } }))
	}
}

#----------------------------------------------------------------------
# TVerの番組の検索
#----------------------------------------------------------------------
function Search-WebMcpTver {
	<#
		.SYNOPSIS
			TVerで番組を探し、キーワードと、登録してあるかどうかを返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	if (!$Text) { return [String]$script:msg.McpQueryRequired }
	$search = Search-WebKeyword -Text $Text
	if ($search.error) { return [String]$script:msg.WebKeywordSearchFailed }
	$enabled = @((Get-WebMcpKeyword).enabled.ForEach({ $_.keyword }))
	return [Ordered]@{
		programs = @($search.items.ForEach({ [Ordered]@{ keyword = $_.keyword ; name = $_.name ; broadcaster = $_.note ; enabled = $_.keyword -cin $enabled } }))
		more     = [Boolean]$search.more
	}
}

#----------------------------------------------------------------------
# キーワード
#----------------------------------------------------------------------
function Get-WebMcpKeyword {
	<#
		.SYNOPSIS
			有効なキーワードと、無効にしてあるキーワード(選べるジャンルや放送局などを含む)を、それぞれの件数と一緒に返します。

		.PARAMETER Text
			探す言葉。キーワードか名前に含むものだけを返します。件数は、絞り込む前のものです。空なら、絞り込みません。

		.PARAMETER Basic
			返す量を減らします。無効なものは、言葉を指定したときだけ返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param (
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Text = '',
		[Switch]$Basic
	)
	$data = Get-WebKeyword
	$items = @($data.favorite) + @($data.groups.ForEach({ $_.items })) + @($data.others)
	$enabled = @($items.Where({ $_.on }))
	$disabled = @($items.Where({ !$_.on }))
	$result = [Ordered]@{ enabled_count = $enabled.Count ; disabled_count = $disabled.Count }
	$normalize = { Param ($Value) ([String]$Value).Normalize([System.Text.NormalizationForm]::FormKC).ToLowerInvariant() }
	$word = (& $normalize $Text).Trim()
	if ($word) {
		$enabled = @($enabled.Where({ (& $normalize ('{0} {1}' -f $_.keyword, $_.name)).Contains($word) }))
		$disabled = @($disabled.Where({ (& $normalize ('{0} {1}' -f $_.keyword, $_.name)).Contains($word) }))
	}
	if ($Basic) {
		$enabled = @($enabled | Select-Object -First 100)
		$disabled = @(if ($word) { $disabled | Select-Object -First 20 })
	}
	$simplify = { [Ordered]@{ keyword = $_.keyword ; name = $_.name } }
	$result.enabled = @($enabled.ForEach($simplify))
	if (!$Basic -or $word) { $result.disabled = @($disabled.ForEach($simplify)) }
	elseif ($result.disabled_count) { $result.note = [String]$script:msg.McpKeywordsNote }
	return $result
}

function Set-WebMcpKeyword {
	<#
		.SYNOPSIS
			キーワードを、有効か無効にします。無効にしても、行は残るので、元に戻せます。

		.DESCRIPTION
			新しく足せるのは、番組(series/～)とタレント(talents/～)だけです。名前は、AIの指定ではなく、TVerに問い合わせたものを使います。
			変えたことが、このPCを使う人に分かるように、実行ログに残します。

		.PARAMETER Text
			キーワードか、TVerのページのURL。

		.PARAMETER Enable
			有効にするなら付けます。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			変えられなければ、理由の文字列。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'AIの操作からのみ呼び出し、確認はAIのアプリが行う')]
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		[Switch]$Enable
	)
	$url = if ($Text -match '\A(https?://)?((www\.)?tver\.jp/.+)\z') { 'https://{0}' -f $Matches[2] } elseif ($Enable -and ($Text -cmatch '\A(series|talents)/\w+\z')) { 'https://tver.jp/{0}' -f $Text } else { '' }
	$keyword = $Text
	$name = ''
	if ($url) {
		$found = Find-WebKeyword -Url $url
		if ($found.error -eq 'failed') { return [String]$script:msg.WebKeywordLookupFailed }
		if ($found.error) { return [String]$script:msg.WebKeywordUrlInvalid }
		$keyword = $found.keyword
		$name = $found.name
	}
	$data = Get-WebKeyword
	$known = @(@($data.favorite) + @($data.groups.ForEach({ $_.items })) + @($data.others)).Where({ $_.keyword -ceq $keyword }, 'First')
	if ($known.Count -gt 0) {
		if (!$name) { $name = [String]$known[0].name }
		if ($known[0].on -eq [Boolean]$Enable) { return [Ordered]@{ changed = $false ; keyword = $keyword ; name = $name ; enabled = [Boolean]$Enable } }
	} elseif (!$Enable) { return [String]$script:msg.McpKeywordUnknown }
	# 実在しない番組の番号を、AIが作って登録しないように、名前を確かめられたものだけを足す
	elseif (!$url -or !$name) { return [String]$script:msg.McpKeywordNotFound }
	switch (Set-WebKeyword -Changes @(@{ keyword = $keyword ; on = [Boolean]$Enable ; name = $name }) -Stamp $data.stamp) {
		'saved' {
			Add-WebLog -Type 'Information' -Text ([String]$(if ($Enable) { $script:msg.McpKeywordOnLog } else { $script:msg.McpKeywordOffLog }) -f $keyword, $name)
			return [Ordered]@{ changed = $true ; keyword = $keyword ; name = $name ; enabled = [Boolean]$Enable }
		}
		'invalid' { return [String]$script:msg.WebKeywordInvalid }
	}
	return [String]$script:msg.WebFileBusy
}

#endregion 操作

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 画面に出す内容

#----------------------------------------------------------------------
# AIとつなぐ方法
#----------------------------------------------------------------------
function Start-WebMcpDownload {
	<#
		.SYNOPSIS
			画面のボタンと同じように、ループ実行か、1回だけの一括ダウンロードを始めます。

		.DESCRIPTION
			始められるのは、この2つだけです。削除や移動だけの処理は、AIからは始められません。

		.PARAMETER Mode
			loop(ループ実行)か、once(1回だけの一括ダウンロード)。空文字列なら、loop。

		.OUTPUTS
			[Object]
			始めたら結果、始められなければ理由の文字列。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'AIから頼まれたときにのみ呼び出す')]
	[OutputType([Object])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Mode)
	if (!$Mode) { $Mode = 'loop' }
	if ($Mode -cnotin 'loop', 'once') { return [String]$script:msg.McpModeInvalid }
	if ((Start-WebJob -Name $(if ($Mode -ceq 'loop') { 'btnLoop' } else { 'btnBulk' })) -ne 'started') { return [String]$script:msg.McpStartBusy }
	Add-WebLog -Text ([String]$script:msg.McpStartLog) -Type 'Information'
	return [Ordered]@{ result = 'started' ; mode = $Mode }
}

#----------------------------------------------------------------------
# ダウンロードの停止
#----------------------------------------------------------------------
function Stop-WebMcpDownload {
	<#
		.SYNOPSIS
			画面の強制停止と同じように、実行中のダウンロードを止めます。ダウンロード以外の処理は止めません。

		.OUTPUTS
			[Object]
			止めたら結果、止められなければ理由の文字列。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'AIから頼まれたときにのみ呼び出す')]
	[OutputType([Object])]
	Param ()
	# 始め直しの予定があれば、取り消す
	$hasSchedule = $null -ne $script:webLoopStartAt
	if ($script:webRunning -and ($script:webRunning -notin 'btnLoop', 'btnBulk', 'btnSingle', 'btnList')) { return [String]$script:msg.McpStopOther }
	$script:webLoopStartAt = $null
	if (!(Stop-WebJob) -and !$hasSchedule) { return [String]$script:msg.McpStopNone }
	Add-WebLog -Text ([String]$script:msg.McpStopLog) -Type 'Information'
	return [Ordered]@{ result = 'stopping' }
}

#----------------------------------------------------------------------
# ほかの端末のAIに設定する内容
#----------------------------------------------------------------------
function Get-WebMcpRemoteSetup {
	<#
		.SYNOPSIS
			ほかの端末のAIに設定する内容を、AIごとに、URLを入れた完成形で返します。

		.DESCRIPTION
			Claudeのデスクトップアプリは、設定ファイルにURLを書けず、コネクタの画面に入れたURLにはAnthropicのサーバーからつなぐので、
			その端末で動く中継ソフト(mcp-remote)を通します。ほかのソフトなので、つながることを確かめた版に固定します。

		.PARAMETER Url
			AI専用の窓口のURL。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary[]]
			id(AIの種類。文言のキーの一部)とtext(設定する内容)の一覧。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary[]])]
	Param ([Parameter(Mandatory = $true)][String]$Url)
	$relay = 'npx', '-y', 'mcp-remote@0.1.38', $Url
	$toConfig = { Param ($Command, $Arguments) ConvertTo-Json -InputObject ([Ordered]@{ mcpServers = @{ tverrec = [Ordered]@{ command = $Command ; args = $Arguments } } }) -Depth 5 }
	return @(
		# 配布ファイル(New-WebMcpBundle)を使うので、コピーする内容はない
		[Ordered]@{ id = 'Claude' ; text = '' }
		# Macのアプリは、ターミナルと違うPATHで動くことがあるので、ログインシェルに、Node.jsの主な入れ場所も加えて探させる
		[Ordered]@{ id = 'ClaudeMac' ; text = [String](& $toConfig '/bin/zsh' @('-lc', ('export PATH=$PATH:/opt/homebrew/bin:/usr/local/bin; exec {0}' -f ($relay -join ' ')))) }
		# Windowsのnpxは、バッチファイルなので、cmdから動かす
		[Ordered]@{ id = 'ClaudeWindows' ; text = [String](& $toConfig 'cmd' (@('/c') + $relay)) }
		[Ordered]@{ id = 'ClaudeCode' ; text = 'claude mcp add --transport http --scope user tverrec {0}' -f $Url }
		[Ordered]@{ id = 'ChatGpt' ; text = $Url }
		[Ordered]@{ id = 'Codex' ; text = 'codex mcp add tverrec --url {0}' -f $Url }
		[Ordered]@{ id = 'Antigravity' ; text = $Url }
		[Ordered]@{ id = 'Muse' ; text = [String]$script:msg.McpMuseRequest -f $Url }
		[Ordered]@{ id = 'GrokBuild' ; text = 'grok mcp add --transport http tverrec {0}' -f $Url }
		[Ordered]@{ id = 'LmStudio' ; text = [String](ConvertTo-Json -InputObject @{ mcpServers = @{ tverrec = @{ url = $Url } } } -Depth 5) }
		[Ordered]@{ id = 'Other' ; text = $Url }
	)
}

#----------------------------------------------------------------------
# このPCのAIアプリから、起動中のGUIにつなぐコマンド
#----------------------------------------------------------------------
function Get-WebMcpLocalCommand {
	<#
		.SYNOPSIS
			このPCのAIアプリが、起動中のGUIにつなぐためのコマンド(mcp_bridge.ps1)を返します。

		.PARAMETER Basic
			「基本だけ」でつなぐコマンドにします。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			command(PowerShellの場所)とargs(引数の一覧)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ([Switch]$Basic)
	# AIのアプリは、PATHの設定を読まずに起動することがあるので、PowerShellの場所を書く
	# 動いているものの場所は、版の番号を含むことがあり(HomebrewやMicrosoft Store)、PowerShellを更新すると使えなくなるので、PATHにある場所を優先する
	# PowerShellは、起動すると、自分の場所($PSHOME)をPATHの先頭に加えるので、それは除いて探す
	$command = @(Get-Command -Name 'pwsh' -CommandType Application -All -ErrorAction SilentlyContinue).Where({ (Split-Path -Parent -Path $_.Source) -ne $PSHOME }, 'First')
	$shell = if ($command.Count -gt 0) { [String]$command[0].Source } else { [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName }
	$arguments = @('-NoProfile') + @(if ($IsWindows) { '-ExecutionPolicy', 'Bypass' }) + @('-File', [System.IO.Path]::GetFullPath((Join-Path $script:scriptRoot 'gui/mcp_bridge.ps1'))) + @(if ($Basic) { '-Basic' })
	return [Ordered]@{ command = $shell ; args = $arguments }
}

#----------------------------------------------------------------------
# Claudeのデスクトップアプリ用の配布ファイル
#----------------------------------------------------------------------
function New-WebMcpBundle {
	<#
		.SYNOPSIS
			Claudeのデスクトップアプリに、TVerRecとのつなぎ方を入れる配布ファイル(TVerRec.mcpb)を作り、その中身を返します。

		.DESCRIPTION
			.mcpbは、Claudeのデスクトップアプリの拡張機能の形式で、manifest.jsonと中継(resources/mcpb/server.js)を入れたzipです。
			開いてインストールするだけで使え、設定ファイルの編集も、Node.jsのインストールも要りません(アプリの中のNode.jsで動くため)。
			つなぐ相手(URLか、このPCのコマンド)は、作るときに入れます。合言葉や認証情報は入れません。
			相手につながらないときに返す操作の一覧は、mcp_bridge.ps1と同じ応答を、作るときに入れます。

		.PARAMETER Url
			AI専用の窓口のURL。省略すると、このPCのClaude用のファイルを作ります。

		.PARAMETER Token
			コンテナで動いているときに、窓口の確認に使う合言葉。ほかの端末用のファイルには入れません。

		.PARAMETER Basic
			「基本だけ」でつなぐファイルにします。Urlには、/mcp/basicで終わるものを渡してください。

		.OUTPUTS
			[Byte[]]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'ファイルの中身を作るだけで、システムの状態は変更しない')]
	[OutputType([Byte[]])]
	Param (
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Url = '',
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Token = '',
		[Switch]$Basic
	)
	# つながらないときの応答。前の版の手順と、2026-07-28版の手順では、形が違う
	$offline = [Ordered]@{ versions = $script:webMcpOldVersions ; reason = [String]$script:msg.McpBundleOffline ; old = [Ordered]@{} ; modern = [Ordered]@{} }
	$meta = @{ 'io.modelcontextprotocol/protocolVersion' = $script:webMcpVersion ; 'io.modelcontextprotocol/clientCapabilities' = @{} }
	$toolName = [String]@(Get-WebMcpTool -Basic:$Basic)[0].name
	foreach ($item in @('old', 'initialize'), @('old', 'ping'), @('old', 'tools/list'), @('old', 'tools/call'), @('modern', 'server/discover'), @('modern', 'tools/list'), @('modern', 'tools/call')) {
		$params = @{}
		$header = @{}
		if ($item[1] -eq 'tools/call') { $params.name = $toolName }
		if ($item[0] -eq 'modern') {
			$params._meta = $meta
			$header = @{ Version = $script:webMcpVersion ; Method = $item[1] ; Name = [String]$params['name'] }
		}
		$text = ConvertTo-Json -InputObject @{ jsonrpc = '2.0' ; id = 1 ; method = $item[1] ; params = $params } -Depth 5 -Compress
		$answer = [System.Text.Encoding]::UTF8.GetString((Invoke-WebMcpMessage -Text $text -Offline -Basic:$Basic @header).Bytes) | ConvertFrom-Json -AsHashtable
		$offline[$item[0]][$item[1]] = $answer['result']
	}

	$manifest = [Ordered]@{
		manifest_version = '0.3' ; name = 'tverrec' ; display_name = 'TVerRec'
		version          = $(if ([String]$script:appVersion -match '\A\d+\.\d+\.\d+\z') { [String]$script:appVersion } else { '0.0.0' })
		description      = [String]$script:msg.McpBundleText
		author           = [Ordered]@{ name = 'dongaba' ; url = 'https://github.com/dongaba' }
		repository       = [Ordered]@{ type = 'git' ; url = 'https://github.com/dongaba/TVerRec' }
		homepage         = 'https://github.com/dongaba/TVerRec' ; license = 'MIT' ; icon = 'icon.png'
		server           = [Ordered]@{
			type       = 'node' ; entry_point = 'server.js'
			mcp_config = [Ordered]@{ command = 'node' ; args = @('${__dirname}/server.js') ; env = @{} }
		}
		tools            = @((Get-WebMcpTool -Basic:$Basic).ForEach({ [Ordered]@{ name = $_.name ; description = [String]$_.title } }))
		tools_generated  = $true
		compatibility    = [Ordered]@{ platforms = @('darwin', 'win32', 'linux') ; runtimes = @{ node = '>=18.0.0' } }
	}
	$resourceDir = Join-Path $script:scriptRoot '../resources'
	$files = [Ordered]@{
		'manifest.json' = ConvertTo-Json -InputObject $manifest -Depth 6
		'config.json'   = ConvertTo-Json -InputObject $(if ($Url -and $Token) { [Ordered]@{ url = $Url ; token = $Token } } elseif ($Url) { @{ url = $Url } } else { Get-WebMcpLocalCommand -Basic:$Basic }) -Depth 3
		'offline.json'  = ConvertTo-Json -InputObject $offline -Depth 20 -Compress
		'server.js'     = [System.IO.File]::ReadAllBytes((Join-Path $resourceDir 'mcpb/server.js'))
		'icon.png'      = [System.IO.File]::ReadAllBytes((Join-Path $resourceDir 'img/TVerRec-Toast.png'))
	}
	$stream = [System.IO.MemoryStream]::new()
	try {
		# zipの目次は、閉じたときに書かれる
		$zip = [System.IO.Compression.ZipArchive]::new($stream, [System.IO.Compression.ZipArchiveMode]::Create, $true)
		try {
			foreach ($name in $files.Keys) {
				$bytes = if ($files[$name] -is [String]) { [System.Text.UTF8Encoding]::new($false).GetBytes($files[$name]) } else { $files[$name] }
				$entry = $zip.CreateEntry($name).Open()
				try { $entry.Write($bytes, 0, $bytes.Length) } finally { $entry.Dispose() }
			}
		} finally { $zip.Dispose() }
		return , $stream.ToArray()
	} finally { $stream.Dispose() }
}

#----------------------------------------------------------------------
# 「AIとつなぐ」の画面に表示する内容
#----------------------------------------------------------------------
function Get-WebMcpState {
	<#
		.SYNOPSIS
			「AIとつなぐ」の画面に出す、つなぎ方を返します。

		.PARAMETER Remote
			許可済みの端末から開いているとき。このPCのフォルダの場所を含むものは、返しません。

		.PARAMETER ContainerHost
			コンテナで動いているときに、画面を開いているアドレス(127.0.0.1:8765など)。PC側のポート番号は、コンテナの中からは分からないので、画面から届いたものを使います。
			コンテナの中のコマンドは、PCのAIからは動かせないので、URLと、合言葉を入れたヘッダーを返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			container(コンテナで動いているかどうか)、config(AIのアプリの設定ファイルに書く内容)、command(同じ内容のコマンド)、url(ほかの端末のAIに設定するURL。使えなければ空文字列)、remotes(ほかの端末のAIごとの、設定する内容)、basic(「基本だけ」のときの、config・command・url・remotes)、toolCount(操作の数。allとbasic)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param (
		[Switch]$Remote,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$ContainerHost = ''
	)
	# コンテナでは、「ほかの端末で開く」を使えない
	$remoteState = if ($ContainerHost) { @{ url = '' } } elseif ($Remote) { Get-WebRemoteState -Remote } else { Get-WebRemoteState }
	# 「全部」と「基本だけ」の、それぞれの内容
	$sets = foreach ($isBasic in $false, $true) {
		$set = [Ordered]@{ config = '' ; command = '' ; url = '' ; remotes = @() }
		if ($ContainerHost) {
			$header = 'Bearer {0}' -f $script:webToken
			$address = 'http://{0}/mcp{1}' -f $ContainerHost, $(if ($isBasic) { '/basic' } else { '' })
			$set.config = ConvertTo-Json -InputObject ([Ordered]@{ mcpServers = @{ tverrec = [Ordered]@{ url = $address ; headers = @{ Authorization = $header } } } }) -Depth 5
			$set.command = 'claude mcp add --transport http --scope user tverrec {0} --header "Authorization: {1}"' -f $address, $header
		} elseif (!$Remote) {
			$local = Get-WebMcpLocalCommand -Basic:$isBasic
			$set.config = ConvertTo-Json -InputObject ([Ordered]@{ mcpServers = @{ tverrec = $local } }) -Depth 5
			$set.command = @(@($local.command) + $local.args).ForEach({ if ($_ -match '[^\w./:\\-]') { '"{0}"' -f $_ } else { $_ } }) -join ' '
		}
		if ($remoteState.url) {
			$set.url = '{0}mcp{1}' -f $remoteState.url, $(if ($isBasic) { '/basic' } else { '' })
			$set.remotes = @(Get-WebMcpRemoteSetup -Url $set.url)
		}
		$set
	}
	$data = $sets[0]
	$data.container = [Boolean]$ContainerHost
	$data.basic = $sets[1]
	$data.toolCount = [Ordered]@{ all = @(Get-WebMcpTool).Count ; basic = @(Get-WebMcpTool -Basic).Count }
	return $data
}

#endregion 画面に出す内容
