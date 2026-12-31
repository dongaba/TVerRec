###################################################################################
#
#		GUI(ブラウザー版)関数スクリプト: 起動中の画面の開き直し
#
###################################################################################
<#
	.SYNOPSIS
		ブラウザーで表示するGUI(gui_web.ps1)が、すでに起動しているかどうかを確かめる関数を定義します。

	.DESCRIPTION
		ブラウザーを閉じてしまっても、TVerRecをもう一度起動すれば、起動中の画面に戻れるようにするための関数です。
		- GUIは、待ち受けを始めたら、待ち受けの情報(ポート番号と合言葉)を、このPCのユーザー専用のフォルダに保存します。
		- もう一度起動されたGUIは、その情報を読み、今も起動していることを確かめてから、2つ目を起動せずに、起動中の画面を開き直します。
		- 終了するときに、自分が保存した情報を消します。消さずに終了しても(強制終了など)、次の起動のときに、起動していないと分かります。

	.NOTES
		このファイルは、gui_web.ps1が、initialize.ps1より前に読み込みます。読み込んだだけでは、何も実行しません。
		開き直すだけのときに、初期化(設定の読み込み、更新の確認など)をしないためです。
		このため、このファイルの関数は、gui_web.ps1が最初に決めるフォルダ($script:scriptRoot)のほかに、
		initialize.ps1が用意する変数(メッセージや設定)を使いません。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 起動中のGUIの情報

#----------------------------------------------------------------------
# 情報の置き場所
#----------------------------------------------------------------------
function Get-WebInstanceFilePath {
	<#
		.SYNOPSIS
			起動中のGUIの情報(待ち受けているポート番号と、合言葉)を置くファイルのパスを返します。

		.DESCRIPTION
			- 置き場所は、このPCのユーザー専用のフォルダの下です
			  (Windows: %LOCALAPPDATA%\TVerRec、macOS: ~/Library/Application Support/TVerRec、Linux: ~/.local/share/TVerRec)。
			  TVerRecのフォルダは、ほかのPCと共有していることがあるので、合言葉を置きません。
			- ファイルの名前は、PCの名前と、TVerRecのフォルダから決めます。
			  別のフォルダのTVerRecや、(ホームフォルダを共有している)別のPCで起動中のものと、取り違えません。

		.PARAMETER BaseDir
			置き場所の元になるフォルダ。指定しなければ、このPCのユーザー専用のフォルダ。

		.OUTPUTS
			[String]
			ファイルのパス。置き場所が決まらないときは、空文字列。
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $false)][String]$BaseDir = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData, [Environment+SpecialFolderOption]::DoNotVerify))
	if ([String]::IsNullOrEmpty($BaseDir)) { return '' }
	# * 置き場所を決められなくても、GUIの起動は止めない(開き直しができないだけ)
	try {
		$root = ([String]$script:scriptRoot).TrimEnd('\', '/')
		# Windowsは、フォルダの名前の大文字と小文字を区別しない
		if ($IsWindows) { $root = $root.ToLowerInvariant() }
		$sha256 = [System.Security.Cryptography.SHA256]::Create()
		try { $hashBytes = $sha256.ComputeHash([System.Text.Encoding]::UTF8.GetBytes(('{0}|{1}' -f [Environment]::MachineName, $root))) }
		finally { $sha256.Dispose() }
		$fileName = 'gui-{0}.json' -f (-join $hashBytes[0..7].ForEach({ $_.ToString('x2') }))
		return (Join-Path (Join-Path $BaseDir 'TVerRec') $fileName)
	} catch {
		Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
		return ''
	}
}

#----------------------------------------------------------------------
# 情報の保存
#----------------------------------------------------------------------
function Save-WebInstanceInfo {
	<#
		.SYNOPSIS
			起動中のGUIの情報(待ち受けているポート番号、合言葉、表示している言語)を、ファイルに保存します。

		.DESCRIPTION
			合言葉を含むので、macOSとLinuxでは、フォルダとファイルを、自分だけが読み書きできるようにします
			(Windowsでは、置き場所が、もともとユーザー専用です)。
			保存できなくても、GUIは使えます(もう一度起動したときに、開き直しができないだけです)。このため、失敗しても例外にしません。

		.PARAMETER Port
			待ち受けているポート番号。

		.PARAMETER Token
			合言葉。

		.PARAMETER Language
			表示している言語(例: ja-JP)。開き直すときのメッセージを、同じ言語で表示するために残します。

		.PARAMETER Path
			保存するファイルのパス。指定しなければ、Get-WebInstanceFilePathが返すパス。

		.OUTPUTS
			[Boolean]
			保存できたら$true。
	#>
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $true)][Int]$Port,
		[Parameter(Mandatory = $true)][String]$Token,
		[Parameter(Mandatory = $false)][String]$Language = '',
		[Parameter(Mandatory = $false)][String]$Path = (Get-WebInstanceFilePath)
	)
	if ([String]::IsNullOrEmpty($Path)) { return $false }
	try {
		$dir = Split-Path -Parent -Path $Path
		New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null
		# 先に、フォルダを自分専用にしてから書く(書いてから読めなくするまでの間も、ほかのユーザーには読めない)
		if (!$IsWindows) {
			& chmod 700 $dir 2>$null
			if ($LASTEXITCODE -ne 0) { throw ('chmod failed: {0}' -f $dir) }
		}
		[System.IO.File]::WriteAllText($Path, ([PSCustomObject]@{ port = $Port ; token = $Token ; language = $Language } | ConvertTo-Json -Compress))
		if (!$IsWindows) {
			& chmod 600 $Path 2>$null
			if ($LASTEXITCODE -ne 0) { throw ('chmod failed: {0}' -f $Path) }
		}
		return $true
	} catch {
		Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
		# 途中まで書けたものは、残さない
		try { if (Test-Path -LiteralPath $Path -PathType Leaf) { Remove-Item -LiteralPath $Path -Force -ErrorAction Stop } }
		catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
		return $false
	}
}

#----------------------------------------------------------------------
# 情報の読み込み
#----------------------------------------------------------------------
function Get-WebInstanceInfo {
	<#
		.SYNOPSIS
			保存してある、起動中のGUIの情報を返します。

		.DESCRIPTION
			ファイルの内容をそのまま信用せず、ポート番号と合言葉の形を確かめます。
			開くURLは、ファイルから読むのではなく、確かめた値から組み立てます(このPCの中のアドレス以外を、開かないようにするため)。
			この関数は、ファイルを読むだけです。そのGUIが今も起動しているかどうかは、Test-WebInstanceAliveで確かめます。

		.PARAMETER Path
			読み込むファイルのパス。指定しなければ、Get-WebInstanceFilePathが返すパス。

		.OUTPUTS
			[PSCustomObject]
			Port(ポート番号)、Token(合言葉)、Language(表示している言語。分からなければ空文字列)、Url(合言葉付きの、最初に開くURL)。
			情報が無いときや、内容が想定と違うときは、$null。
	#>
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $false)][String]$Path = (Get-WebInstanceFilePath))
	if ([String]::IsNullOrEmpty($Path) -or !(Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
	try {
		$data = [System.IO.File]::ReadAllText($Path) | ConvertFrom-Json -ErrorAction Stop
		$portText = [String]$data.port
		$token = [String]$data.token
		$language = if ($data.PSObject.Properties['language']) { [String]$data.language } else { '' }
	} catch {
		Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
		return $null
	}
	if (($portText -notmatch '\A\d{1,5}\z') -or ($token -cnotmatch '\A[0-9a-f]{64}\z')) { return $null }
	$port = [Int]$portText
	if (($port -lt 1) -or ($port -gt 65535)) { return $null }
	if ($language -notmatch '\A[A-Za-z0-9-]{1,20}\z') { $language = '' }
	return [PSCustomObject]@{
		Port     = $port
		Token    = $token
		Language = $language
		# * Start-WebListenerが返すURLと同じ形
		Url      = 'http://127.0.0.1:{0}/?token={1}' -f $port, $token
	}
}

#----------------------------------------------------------------------
# 情報の削除
#----------------------------------------------------------------------
function Remove-WebInstanceInfo {
	<#
		.SYNOPSIS
			終了するときに、自分が保存した、起動中のGUIの情報を消します。

		.DESCRIPTION
			保存してある合言葉が、自分のものと同じときだけ消します。
			後から起動した別のGUIが、同じファイルに自分の情報を保存していたら、残します。

		.PARAMETER Token
			自分の合言葉。

		.PARAMETER Path
			消すファイルのパス。指定しなければ、Get-WebInstanceFilePathが返すパス。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'gui_web.ps1の終了時にのみ呼び出す')]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$Token,
		[Parameter(Mandatory = $false)][String]$Path = (Get-WebInstanceFilePath)
	)
	$info = Get-WebInstanceInfo -Path $Path
	if (($null -eq $info) -or ($info.Token -cne $Token)) { return }
	try { Remove-Item -LiteralPath $Path -Force -ErrorAction Stop }
	catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
}

#endregion 起動中のGUIの情報

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 起動中かどうかの確認

#----------------------------------------------------------------------
# 保存してある情報のGUIが、今も起動しているかどうかの確認
#----------------------------------------------------------------------
function Test-WebInstanceAlive {
	<#
		.SYNOPSIS
			指定したポート番号で、その合言葉のGUIが、今も待ち受けているかどうかを返します。

		.DESCRIPTION
			合言葉付きのURLに、実際に要求を送って確かめます。起動中で、合言葉が合っていれば、
			合言葉をCookieに移して、合言葉のないURLに移動させる応答が返ります(gui_web_server_functions.ps1のInvoke-WebRequestHandler)。
			次の場合は、$falseを返します。
			- 待ち受けが無い(前回、情報を消さずに終了した)
			- 同じポート番号で、別のプログラムや、別のTVerRec(合言葉が違う)が待ち受けている
			- 待ち時間の中で、応答が返らない

		.PARAMETER Port
			確かめるポート番号。

		.PARAMETER Token
			確かめる合言葉。

		.PARAMETER TimeoutMs
			応答を待つ時間(ミリ秒)。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $true)][Int]$Port,
		[Parameter(Mandatory = $true)][String]$Token,
		[Parameter(Mandatory = $false)][Int]$TimeoutMs = 3000
	)
	$handler = [System.Net.Http.HttpClientHandler]::new()
	# このPCの中への要求なので、プロキシは通さない。Cookieと移動(リダイレクト)は、応答をそのまま見て確かめる
	$handler.UseProxy = $false
	$handler.UseCookies = $false
	$handler.AllowAutoRedirect = $false
	$client = [System.Net.Http.HttpClient]::new($handler)
	try {
		$client.Timeout = [TimeSpan]::FromMilliseconds($TimeoutMs)
		$response = $client.GetAsync(('http://127.0.0.1:{0}/?token={1}' -f $Port, $Token)).GetAwaiter().GetResult()
		try {
			$cookies = $null
			if (([Int]$response.StatusCode -ne 302) -or !$response.Headers.TryGetValues('Set-Cookie', [ref]$cookies)) { return $false }
			return (@($cookies).Where({ ([String]$_).Contains(('={0};' -f $Token)) }).Count -gt 0)
		} finally { $response.Dispose() }
	} catch {
		Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
		return $false
	} finally { $client.Dispose() }
}

#----------------------------------------------------------------------
# 起動中のGUIを探す
#----------------------------------------------------------------------
function Find-WebRunningInstance {
	<#
		.SYNOPSIS
			このTVerRecのフォルダのGUIが、すでに起動していれば、その情報を返します。

		.DESCRIPTION
			保存してある情報を読み、そのGUIが今も起動していることを確かめてから返します。
			gui_web.ps1が、初期化と待ち受けの開始より前に呼び出します。起動中のものがあれば、2つ目を起動せずに、その画面を開き直します。

		.PARAMETER Path
			情報を保存してあるファイルのパス。指定しなければ、Get-WebInstanceFilePathが返すパス。

		.PARAMETER TimeoutMs
			起動しているかどうかの確認で、応答を待つ時間(ミリ秒)。

		.OUTPUTS
			[PSCustomObject]
			Get-WebInstanceInfoが返す情報。起動中のものが無ければ、$null。
	#>
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $false)][String]$Path = (Get-WebInstanceFilePath),
		[Parameter(Mandatory = $false)][Int]$TimeoutMs = 3000
	)
	$info = Get-WebInstanceInfo -Path $Path
	if ($null -eq $info) { return $null }
	if (!(Test-WebInstanceAlive -Port $info.Port -Token $info.Token -TimeoutMs $TimeoutMs)) { return $null }
	return $info
}

#----------------------------------------------------------------------
# 開き直すときに表示するメッセージ
#----------------------------------------------------------------------
function Get-WebInstanceMessage {
	<#
		.SYNOPSIS
			起動中の画面を開き直すときに表示するメッセージ(指定した言語のメッセージ一式)を返します。

		.DESCRIPTION
			開き直すだけのときは、initialize.ps1を読み込まないので、メッセージが読み込まれていません。
			起動中のGUIが保存した言語のメッセージを、メッセージファイルから読みます。
			言語が分からないときはOSの言語、メッセージファイルに無い言語のときは英語にします(initialize.ps1と同じ決め方)。

		.PARAMETER Language
			表示する言語(例: ja-JP)。

		.OUTPUTS
			[PSCustomObject]
			メッセージファイル(resources/lang/messages.json)の、その言語のメッセージ一式。
	#>
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $false)][String]$Language = '')
	$langFile = Get-Content -LiteralPath (Join-Path $script:scriptRoot '../resources/lang/messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json
	$languages = @($langFile.PSObject.Properties.Name)
	if ($Language -notin $languages) { $Language = [System.Globalization.CultureInfo]::CurrentUICulture.Name }
	if ($Language -notin $languages) { $Language = 'en-US' }
	return $langFile.$Language
}

#endregion 起動中かどうかの確認
