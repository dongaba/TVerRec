###################################################################################
#
#		AIのアプリと、起動中のブラウザー版GUIをつなぐスクリプト
#
###################################################################################
<#
	.SYNOPSIS
		このPCのAIのアプリ(Claude、ChatGPT、Antigravityなど)から、起動中のTVerRecを使えるようにします。

	.DESCRIPTION
		AIのアプリが、このスクリプトを起動します(自分で実行する必要はありません)。
		標準入力に届いた要求を、起動中のGUIのAI専用の窓口(/mcp)に渡し、応答を標準出力に書きます。
		GUIのポート番号と合言葉は、GUIが、このPCのユーザー専用のフォルダに残した情報から読みます。
		要求のたびに読み直すので、GUIを起動し直しても、そのまま使えます。
		GUIが起動していないときも、操作の一覧は返します(操作を頼まれたら、起動していないことを知らせます)。

		標準出力には、応答のほかには何も書きません(AIのアプリが、応答として読むため)。

	.PARAMETER Basic
		操作を「基本だけ」に絞ります。一度に読める量の少ないAI(ローカルLLMなど)のために使います。

	.EXAMPLE
		pwsh -NoProfile -File ./mcp_bridge.ps1

	.NOTES
		設定に書く内容は、画面の「AIとつなぐ」で表示します。
#>
Param ([Switch]$Basic)

Set-StrictMode -Version Latest

# gui_web.ps1と同じ場所(src)を基準にする。起動中のGUIの情報のファイル名は、この場所から決まる
$script:scriptRoot = Convert-Path (Join-Path $PSScriptRoot '..')
. (Join-Path $script:scriptRoot 'gui/gui_web_instance_functions.ps1')
. (Join-Path $script:scriptRoot 'gui/gui_web_server_functions.ps1')
. (Join-Path $script:scriptRoot 'gui/gui_web_mcp_functions.ps1')
$script:appVersion = [String](Get-Content -LiteralPath (Join-Path $script:scriptRoot '../VERSION') -TotalCount 1)

#----------------------------------------------------------------------
# GUIへの受け渡し
#----------------------------------------------------------------------
function Send-McpMessage {
	<#
		.SYNOPSIS
			1件の要求をGUIに渡し、応答の本文を返します。

		.PARAMETER Path
			AI専用の窓口のパス。「基本だけ」なら/mcp/basic。

		.OUTPUTS
			[String]
			応答の本文(1行のJSON)。応答のいらない知らせなら、空文字列。GUIが起動していなければ、$null。
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][System.Net.Http.HttpClient]$Client,
		[Parameter(Mandatory = $true)][String]$Text,
		[Parameter(Mandatory = $true)][Hashtable]$Header,
		[Parameter(Mandatory = $true)][String]$Path
	)
	$info = Get-WebInstanceInfo
	if ($null -eq $info) { return $null }
	$request = [System.Net.Http.HttpRequestMessage]::new('POST', ('http://127.0.0.1:{0}{1}' -f $info.Port, $Path))
	$request.Content = [System.Net.Http.StringContent]::new($Text, [System.Text.Encoding]::UTF8, 'application/json')
	$request.Headers.Add('Authorization', ('Bearer {0}' -f $info.Token))
	$request.Headers.Add('Accept', 'application/json, text/event-stream')
	foreach ($key in $Header.Keys) { if ($Header[$key]) { $request.Headers.TryAddWithoutValidation($key, $Header[$key]) | Out-Null } }
	try {
		$response = $Client.SendAsync($request).GetAwaiter().GetResult()
		$body = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
		# 合言葉が違うのは、同じポート番号を、別のプログラムか、別のTVerRecが使っているとき
		if (([Int]$response.StatusCode -eq 403) -or (($body -ne '') -and !$body.StartsWith('{"jsonrpc"'))) { return $null }
		return $body
	} catch {
		[Console]::Error.WriteLine(('TVerRec: {0}' -f $_.Exception.Message))
		return $null
	}
}

#----------------------------------------------------------------------
# メイン処理
$utf8 = [System.Text.UTF8Encoding]::new($false)
$reader = [System.IO.StreamReader]::new([Console]::OpenStandardInput(), $utf8)
$writer = [System.IO.StreamWriter]::new([Console]::OpenStandardOutput(), $utf8)
$writer.AutoFlush = $true
$writer.NewLine = "`n"
$handler = [System.Net.Http.HttpClientHandler]::new()
$handler.UseProxy = $false
$handler.UseCookies = $false
$handler.AllowAutoRedirect = $false
$client = [System.Net.Http.HttpClient]::new($handler)
$client.Timeout = [TimeSpan]::FromSeconds(120)
try {
	while ($null -ne ($line = $reader.ReadLine())) {
		if ([String]::IsNullOrWhiteSpace($line)) { continue }
		# 2026-07-28版では、本文と同じ内容を、ヘッダーにも付ける
		$header = @{}
		try {
			$message = $line | ConvertFrom-Json -AsHashtable -ErrorAction Stop
			$version = $message['params']['_meta']['io.modelcontextprotocol/protocolVersion']
			if ($version) {
				$header = @{ 'MCP-Protocol-Version' = [String]$version ; 'Mcp-Method' = [String]$message['method'] }
				if ($message['params']['name']) { $header['Mcp-Name'] = '=?base64?{0}?=' -f [Convert]::ToBase64String($utf8.GetBytes([String]$message['params']['name'])) }
			}
		} catch { $header = @{} }	# 版が書かれていない要求(前の手順)か、正しくない要求。どちらも、そのまま渡す
		$answer = Send-McpMessage -Client $client -Text $line -Header $header -Path $(if ($Basic) { '/mcp/basic' } else { '/mcp' })
		if ($null -eq $answer) {
			$script:msg = Get-WebInstanceMessage
			$offline = @{ Text = $line ; Offline = $true ; Basic = [Boolean]$Basic }
			if ($header.Count -gt 0) { $offline += @{ Version = $header['MCP-Protocol-Version'] ; Method = $header['Mcp-Method'] ; Name = [String]$header['Mcp-Name'] } }
			$answer = $utf8.GetString((Invoke-WebMcpMessage @offline).Bytes)
		}
		if ($answer) { $writer.WriteLine($answer) }
	}
} finally { $client.Dispose() }
