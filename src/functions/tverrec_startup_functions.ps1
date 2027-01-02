###################################################################################
#
#		TVerRec固有関数スクリプト(起動時の確認処理)
#
###################################################################################
<#
	.SYNOPSIS
		起動時の確認処理(バージョン確認、更新確認、必須ファイル・ディレクトリの確認)の関数を定義します。

	.NOTES
		このファイルはtverrec_functions.ps1から読み込まれます。
		単体で読み込まず、tverrec_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#region 起動時関連
#----------------------------------------------------------------------
# TVerRec Logo表示
#----------------------------------------------------------------------
function Show-Logo {
	<#
		.SYNOPSIS
			TVerRecのロゴを表示します。

		.DESCRIPTION
			TVerRecのロゴをコンソールに表示します。
			出力をファイルなどに送る場合と、環境変数NO_COLORがある場合は、色を付けません。

		.PARAMETER Color
			色を付けるかどうかを指定します。

		.EXAMPLE
			Show-Logo
	#>
	[OutputType([Void])]
	Param ([Boolean]$Color = !([Console]::IsOutputRedirected -or $env:NO_COLOR))
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# * macOSのターミナルなど、24ビットの色を使えない端末があるため、256色で指定する
	$gray, $red, $reset = if ($Color) { "`e[38;5;244m", "`e[38;5;167m", "`e[39m" } else { '', '', '' }
	foreach ($line in $script:logoLines) { Write-Output $line.Replace('{g}', $gray).Replace('{r}', $red).Replace('{0}', $reset) }
	Write-Output (" {0,$(69 - $script:appVersion.Length)}Version. {1}  " -f ' ', $script:appVersion)
}

#----------------------------------------------------------------------
# バージョン比較
#----------------------------------------------------------------------
function Compare-Version {
	<#
		.SYNOPSIS
			バージョン文字列を比較します。

		.DESCRIPTION
			2つのバージョン文字列を、「.」の区切りごとに数値として比較し、大小関係を返します。

		.PARAMETER Remote
			比較対象のリモートバージョン文字列です。

		.PARAMETER Local
			比較対象のローカルバージョン文字列です。

		.OUTPUTS
			[Int] バージョンの大小関係を示す整数値。
			リモートバージョンが新しい場合は1、ローカルバージョンが新しい場合は-1、同じ場合は0を返します。

		.EXAMPLE
			$result = Compare-Version -Remote "1.2.3" -Local "1.2.2"
			Write-Output $result

		.NOTES
			先頭の区切りから順に比べ、最初に違った区切りの大小で決めます(3.10.0は3.9.0より新しい)。
			区切りの数が違う場合は、足りない区切りを0とみなします(4.0と4.0.0は同じ)。
			先頭の「v」は無視します(v4.0.0と4.0.0は同じ)。
			番号の後ろに「beta 1」などが付いた版は、付いていない同じ番号の版より古いとみなします(4.0.0 beta 1は4.0.0より古い)。
			番号で始まらない文字列は、どの版よりも古いとみなします。
	#>
	[OutputType([Int])]
	Param (
		[String]$Remote,
		[String]$Local
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# 番号(4.0.0)と、その後ろの文字(beta 1)に分ける。番号で始まらない場合は、どの版よりも古くなるように-1とする
	$remoteVersion, $localVersion = @($Remote, $Local).ForEach{
		$isVersion = $_ -match '^\s*v?(?<number>\d+(\.\d+)*)(?<label>.*)$'
		[PSCustomObject]@{
			Units = [Int64[]]$(if ($isVersion) { $Matches['number'] -split '\.' } else { -1 })
			# 後ろの文字は、beta 10がbeta 9より新しくなるように、数字の桁をそろえる
			Label = $(if ($isVersion) { [Regex]::Matches($Matches['label'], '\d+|[A-Za-z]+').ForEach{ if ($_.Value -match '^\d') { $_.Value.PadLeft(10, '0') } else { $_.Value } } }) -join ' '
		}
	}
	# 番号を、区切りごとに数値として比較する
	for ($i = 0; $i -lt [Math]::Max($remoteVersion.Units.Count, $localVersion.Units.Count); $i++) {
		$remoteUnit = if ($i -lt $remoteVersion.Units.Count) { $remoteVersion.Units[$i] } else { 0 }
		$localUnit = if ($i -lt $localVersion.Units.Count) { $localVersion.Units[$i] } else { 0 }
		if ($remoteUnit -gt $localUnit) { return 1 }
		if ($remoteUnit -lt $localUnit) { return -1 }
	}
	# 番号が同じ場合は、betaなどが付いていないほうを新しいとする
	if (!$remoteVersion.Label -and $localVersion.Label) { return 1 }
	if ($remoteVersion.Label -and !$localVersion.Label) { return -1 }
	return [Math]::Sign([String]::Compare($remoteVersion.Label, $localVersion.Label, [StringComparison]::OrdinalIgnoreCase))
}

#----------------------------------------------------------------------
# PowerShellを更新するコマンド
#----------------------------------------------------------------------
function Get-PowerShellUpdateCommand {
	<#
		.SYNOPSIS
			実行中のPowerShellの入れ方を見分けて、更新するコマンドを返します。

		.DESCRIPTION
			winget(Windows)、Homebrew(macOS)、Microsoftの配布元を登録したapt(Debian・Ubuntu)を見分けます。
			見分けられない場合(ほかの方法で入れた場合)は、空文字を返します。

		.PARAMETER Platform
			OSの種類。省略すると、実行中のOSを使います。

		.PARAMETER PwshHome
			PowerShellが入っているフォルダ。省略すると、実行中のPowerShellのフォルダを使います。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param (
		[ValidateSet('Windows', 'macOS', 'Linux')][String]$Platform = $(if ($IsWindows) { 'Windows' } elseif ($IsMacOS) { 'macOS' } else { 'Linux' }),
		[String]$PwshHome = $PSHOME
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	switch ($Platform) {
		'Windows' {
			if (Get-Command -Name 'winget' -ErrorAction SilentlyContinue) { return 'winget upgrade --id Microsoft.PowerShell' }
		}
		'macOS' {
			# Homebrewのformulaは Cellar、caskは Caskroom に記録が残る(caskの本体は、公式のインストーラーと同じ場所に入る)
			$isFormula = $PwshHome -match '/Cellar/powershell/'
			$isCask = @('/opt/homebrew/Caskroom/powershell', '/usr/local/Caskroom/powershell').Where({ Test-Path -LiteralPath $_ -PathType Container }).Count -gt 0
			if ($isFormula -or $isCask) { return 'brew upgrade powershell' }
		}
		'Linux' {
			# 配布元を登録せずに.debだけで入れた場合は、aptでは更新されない
			if (@(Get-ChildItem -Path '/etc/apt/sources.list.d/microsoft-prod.*' -ErrorAction SilentlyContinue).Count -eq 0) { return '' }
			if (!(Get-Command -Name 'dpkg-query' -ErrorAction SilentlyContinue)) { return '' }
			$owner = [String](& dpkg-query -S (Join-Path $PwshHome 'pwsh') 2>$null)
			if ($owner -match '^powershell:') { return 'sudo apt update && sudo apt install --only-upgrade powershell' }
		}
	}
	return ''
}

#----------------------------------------------------------------------
# PowerShellの新バージョンの確認
#----------------------------------------------------------------------
function Invoke-PowerShellUpdateCheck {
	<#
		.SYNOPSIS
			PowerShellの新しいバージョンが公開されているかを確認し、あれば案内を表示します。

		.DESCRIPTION
			GitHubのPowerShellリポジトリから最新の正式版を取得し、実行中のPowerShellと比較します。
			PowerShellはインストール方法が複数あるため、自動更新は行わず、新しいバージョンがあることの案内だけを表示します。
			入れ方を見分けられた場合は更新するコマンドを、見分けられない場合は入れ方のページのURLを表示します。
			GitHubへの問い合わせは24時間に1回とし、結果は`log/powershell_update_check.txt`に保存します。
			(それ以外の起動時は保存した結果で判定します)
			取得に失敗した場合は何も表示せず、処理を継続します。

		.OUTPUTS
			[Void]

		.NOTES
			`$script:disableCheckPowerShellUpdate`が`$true`の場合は確認しません。
	#>
	[OutputType([Void])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if ($script:disableCheckPowerShellUpdate) { return }
	$cachePath = Join-Path $script:logDir 'powershell_update_check.txt'
	$latestVersion = $null
	$checkedAt = [DateTime]::MinValue
	try {
		if (Test-Path -LiteralPath $cachePath -PathType Leaf) {
			$lines = @(Get-Content -LiteralPath $cachePath -TotalCount 2)
			if ($lines.Count -ge 2) {
				$checkedAt = [DateTime]::Parse($lines[0], [CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
				$latestVersion = $lines[1].Trim()
			}
		}
	} catch { $latestVersion = $null ; $checkedAt = [DateTime]::MinValue }
	$elapsedHours = ([DateTime]::UtcNow - $checkedAt.ToUniversalTime()).TotalHours
	if (!$latestVersion -or $elapsedHours -ge 24 -or $elapsedHours -lt 0) {
		$progressPreference = 'SilentlyContinue'
		try {
			$release = Invoke-RestMethod -Uri 'https://api.github.com/repos/PowerShell/PowerShell/releases/latest' -Method 'GET' -TimeoutSec $script:timeoutSec
			$latestVersion = ([String]$release.tag_name).Trim('v', ' ')
			if ($latestVersion -match '^\d+\.\d+\.\d+$') {
				Set-Content -LiteralPath $cachePath -Value @([DateTime]::UtcNow.ToString('o'), $latestVersion) -ErrorAction SilentlyContinue
			}
		} catch { Write-Debug $_ ; return }
		finally { $progressPreference = 'Continue' }
	}
	if ($latestVersion -notmatch '^\d+\.\d+\.\d+$') { return }
	$localVersion = $PSVersionTable.PSVersion.ToString().Split('-')[0]	# 7.6.0-preview.1 → 7.6.0
	if ((Compare-Version $latestVersion $localVersion) -gt 0) {
		[Console]::ForegroundColor = 'Green'
		Write-Output ('')
		Write-Warning ($script:msg.ToolOutdated -f 'PowerShell')
		Write-Warning ($script:msg.ToolLocalVersion -f $localVersion)
		Write-Warning ($script:msg.ToolRemoteVersion -f $latestVersion)
		$updateCommand = Get-PowerShellUpdateCommand
		if ($updateCommand) {
			Write-Warning ($script:msg.PowerShellUpdateCommand)
			Write-Warning ('　{0}' -f $updateCommand)
		} else {
			Write-Warning ($script:msg.PowerShellUpdateHint)
			Write-Warning ('　{0}' -f 'https://github.com/dongaba/TVerRec/wiki/PowerShell%E3%81%AE%E3%82%A4%E3%83%B3%E3%82%B9%E3%83%88%E3%83%BC%E3%83%AB')
		}
		Write-Output ('')
		[Console]::ResetColor()
	}
}

#----------------------------------------------------------------------
# TVerRec最新化確認
#----------------------------------------------------------------------
function Invoke-TVerRecUpdateCheck {
	<#
		.SYNOPSIS
			TVerRecの最新バージョンを確認し、必要に応じて更新を促します。

		.DESCRIPTION
			GitHubのリリースページからTVerRecの最新バージョンを取得し、
			現在のバージョンと比較します。新しいバージョンが存在する場合は、
			更新を促すメッセージを表示し、変更履歴を表示します。

		.EXAMPLE
			Invoke-TVerRecUpdateCheck

		.NOTES
			この関数は以下の処理を行います：
			1. GitHubから最新リリース情報を取得
			2. 現在のバージョンと比較
			3. 新しいバージョンがある場合は更新を促す
			4. 変更履歴を表示
			5. 必要に応じてアップデーターを取得
			最新バージョンは、ブラウザー版GUIの画面の上にも出すために、`$script:updateCheckFilePath`に残します。
			`$script:disableCheckTVerRecUpdate`が`$true`の場合は確認しません。
	#>
	[OutputType([Void])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$progressPreference = 'silentlyContinue'
	Invoke-StatisticsCheck -Operation 'launch'
	if ($script:disableCheckTVerRecUpdate) { return }
	# TVerRecの最新バージョン取得
	$repo = 'dongaba/TVerRec'
	$releases = ('https://api.github.com/repos/{0}/releases' -f $repo)
	try {
		$appReleases = (Invoke-RestMethod -Uri $releases -Method 'GET' -TimeoutSec $script:timeoutSec).where{ !$_.prerelease }
		if (!$appReleases) { Write-Warning ($script:msg.ToolLatestNotIdentified -f 'TVerRec') ; return }
	} catch { Write-Warning ($script:msg.ToolLatestNotRetrieved -f 'TVerRec') ; return }
	finally { $progressPreference = 'Continue' }
	# GitHub側最新バージョンの整形
	$latestVersion = $appReleases[0].Tag_Name.Trim('v', ' ')	# v1.2.3 → 1.2.3
	# バージョン判定
	$versionUp = (Compare-Version $latestVersion $script:appVersion) -gt 0
	# ブラウザー版GUIの画面の上に出すために、確認した結果を残す
	if ((Test-Path Variable:Script:updateCheckFilePath) -and $script:updateCheckFilePath) { Save-TVerRecUpdateCheck -Path $script:updateCheckFilePath -Tag ([String]$appReleases[0].Tag_Name) }
	# バージョンアップメッセージ
	if ($versionUp) {
		[Console]::ForegroundColor = 'Green'
		Write-Output ('')
		Write-Warning ($script:msg.ToolOutdated -f 'TVerRec')
		Write-Warning ($script:msg.ToolLocalVersion -f $script:appVersion)
		Write-Warning ($script:msg.ToolRemoteVersion -f $latestVersion)
		Write-Output ('')
		[Console]::ResetColor()
		# 変更履歴の表示
		foreach ($appRelease in @($appReleases.Where({ (Compare-Version $_.Tag_Name $script:appVersion) -gt 0 }))) {
			[Console]::ForegroundColor = 'Green'
			Write-Output ($script:msg.MediumBoldBorder)
			Write-Output ($script:msg.ToolUpdateLog -f $appRelease.tag_name)
			Write-Output ($script:msg.MediumBoldBorder)
			Write-Output $appRelease.body.Replace('###', '■')
			Write-Output ('')
			[Console]::ResetColor()
		}
		# 最新のアップデータを取得
		$latestUpdater = 'https://raw.githubusercontent.com/dongaba/TVerRec/master/src/functions/update_tverrec.ps1'
		Invoke-WebRequest -Uri $latestUpdater -OutFile (Join-Path $script:scriptRoot 'functions//update_tverrec.ps1') -TimeoutSec $script:timeoutSec
		if (!($IsLinux)) { Unblock-File -LiteralPath (Join-Path $script:scriptRoot 'functions//update_tverrec.ps1') }
		# アップデート実行
		Write-Warning ($script:msg.ToolUpdateInstruction -f 'TVerRec', 'update_tverrec')
		foreach ($i in (1..10)) {
			$complete = ('█' * $i) * 5
			$remaining = ('▁' * (10 - $i)) * 5
			Write-Warning ($script:msg.SecWaitRemaining -f $complete, $remaining, (10 - $i) )
			Start-Sleep -Second 1
		}
	}
	Remove-Variable -Name versionUp, repo, releases, appReleases, latestVersion, appRelease, latestUpdater, i, complete, remaining -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# ytdl/ffmpegの最新化確認
#----------------------------------------------------------------------
function Invoke-ToolUpdateCheck {
	<#
		.SYNOPSIS
			ytdlまたはffmpegの更新スクリプトを実行します。

		.DESCRIPTION
			指定されたツールの更新スクリプトを実行し、更新処理を行います。
			更新に失敗した場合はエラーをスローします。

		.PARAMETER ScriptName
			実行する更新スクリプトの名前を指定します。

		.PARAMETER TargetName
			更新対象のツール名を指定します。

		.EXAMPLE
			Invoke-ToolUpdateCheck -ScriptName "update_ytdl.ps1" -TargetName "youtube-dl"

		.NOTES
			この関数は以下の処理を行います：
			1. 指定された更新スクリプトを実行
			2. 更新の成功/失敗を確認
			3. 失敗した場合はエラーをスロー
	#>
	[CmdletBinding()]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$ScriptName,
		[Parameter(Mandatory = $true)][String]$TargetName
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	& (Join-Path $scriptRoot ('functions/{0}' -f $ScriptName) )
	if (!$?) { throw ($script:msg.ToolUpdateFailed -f $TargetName) }
	Remove-Variable -Name scriptName, targetName -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# yt-dlpが使うPythonの特定
#----------------------------------------------------------------------
function Get-YtdlPython {
	<#
		.SYNOPSIS
			yt-dlpの1行目(shebang)から、使用されるPythonを特定します。

		.PARAMETER YtdlPath
			yt-dlpのパスを指定します。

		.OUTPUTS
			[PSCustomObject] Interpreter(shebangに書かれた名前)、Path(見つからない場合は空文字)
			shebangがない(Pythonを使わない)場合や、ファイルを読めない場合は、何も返しません。
	#>
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $true)][String]$YtdlPath)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$shebang = ''
	try {
		$stream = [System.IO.File]::OpenRead($YtdlPath)
		try {
			$buffer = New-Object byte[] 256
			$readLength = $stream.Read($buffer, 0, $buffer.Length)
			$shebang = ([System.Text.Encoding]::ASCII.GetString($buffer, 0, $readLength) -split '\r?\n')[0]
		} finally { $stream.Dispose() }
	} catch { Write-Debug $_ ; return }
	if ($shebang -notmatch '^#!\s*(\S+)(?:\s+(\S+))?') { return }
	$interpreter = $Matches[1]
	if ((Split-Path -Leaf $interpreter) -eq 'env' -and $Matches[2]) { $interpreter = $Matches[2] }
	$command = Get-Command -Name $interpreter -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
	return [PSCustomObject]@{ Interpreter = $interpreter ; Path = $(if ($command) { $command.Source } else { '' }) }
}

#----------------------------------------------------------------------
# pycryptodomex(暗号化ストリームの復号に必要)の導入確認
#----------------------------------------------------------------------
function Test-YtdlCryptoModule {
	<#
		.SYNOPSIS
			yt-dlpが使うPythonにpycryptodomexが導入されているかを確認し、未導入なら警告します。

		.DESCRIPTION
			AES-128で暗号化された動画ストリームは、pycryptodomexがないとyt-dlp内蔵の
			ダウンローダーで処理できず、ffmpegに処理が引き渡されます。
			その場合、証明書チェック回避設定がffmpegに引き継がれず、SSL証明書の検証エラーで
			番組が取得できなくなります。
			yt-dlpのshebangからPythonを特定し、Cryptodomeモジュールをimportできるかを確認します。
			確認のみで、環境の変更は行いません。Windowsではyt-dlp.exeが依存を同梱しているため対象外です。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.NOTES
			この関数は以下の処理を行います：
			1. Windows、またはyt-dlp系以外のツールの場合は何もしない
			2. yt-dlpの1行目(shebang)から使用されるPythonを特定
			3. 特定したPythonでCryptodomeをimportできるか確認
			4. importできない場合のみ警告を表示(Pythonを特定できない場合は何もしない)
	#>
	[CmdletBinding()]
	[OutputType([Void])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if ($IsWindows) { return }
	if ($script:preferredYoutubedl -notin @('yt-dlp', 'yt-dlp-nightly')) { return }
	if (!(Test-Path -LiteralPath $script:ytdlPath -PathType Leaf)) { return }

	# yt-dlpの1行目(shebang)から使用されるPythonを特定
	$python = Get-YtdlPython -YtdlPath $script:ytdlPath
	if (!$python) { return }
	if (!$python.Path) { Write-Debug ('Python not found: {0}' -f $python.Interpreter) ; return }

	# Cryptodomeをimportできるか確認
	try {
		& $python.Path -c 'import Cryptodome' *> $null
		$exitCode = $LASTEXITCODE
	} catch { Write-Debug $_ ; return }
	if ($exitCode -ne 0) { Write-Warning ($script:msg.CryptoModuleNotFound -f $python.Path) }

	Remove-Variable -Name python, exitCode -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# ffmpegが使う証明書の一覧の指定
#----------------------------------------------------------------------
function Initialize-FfmpegCertificate {
	<#
		.SYNOPSIS
			ffmpegが接続先の証明書を検証できるように、OSの証明書の一覧を環境変数SSL_CERT_FILEで指定します。

		.DESCRIPTION
			ffmpegは9.0から、接続先の証明書を既定で検証します。
			macOS用に配布されているffmpegは、証明書の一覧の場所としてビルドした環境のパスを持っているため、
			利用者の環境では一覧が見つからず、すべてのHTTPSの接続が「certificate verify failed」で失敗します。
			pycryptodomexがなく、暗号化された番組の取得がyt-dlpからffmpegに引き渡されると、番組を取得できません。
			環境変数はこのプロセスと、ここから起動するプロセスだけに有効です。検証そのものは無効にしません。

		.PARAMETER Path
			証明書の一覧のパスを指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.NOTES
			利用者がSSL_CERT_FILEかSSL_CERT_DIRを設定している場合と、一覧が存在しない場合は、何もしません。
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $false)][String]$Path = '/etc/ssl/cert.pem')
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if ($env:SSL_CERT_FILE -or $env:SSL_CERT_DIR) { return }
	if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { return }
	$env:SSL_CERT_FILE = $Path
}

#----------------------------------------------------------------------
# GUIのスクリプトから起動されたかの判定
#----------------------------------------------------------------------
function Test-GuiScriptPath {
	<#
		.SYNOPSIS
			スクリプトのパスが、GUIのスクリプト(gui_web.ps1など)のものかを返します。

		.DESCRIPTION
			ファイル名が「gui_」で始まるスクリプトを、GUIのスクリプトとして扱います。
			パスの途中(フォルダ名やユーザー名)に「gui」が含まれていても、ファイル名が該当しなければ、GUIのスクリプトとは扱いません。

		.PARAMETER ScriptPath
			判定するスクリプトのパスを指定します。区切り文字は「/」「\」のどちらでも構いません。

		.OUTPUTS
			[Boolean]
			GUIのスクリプトなら$true、それ以外(空や$nullを含む)は$false。

		.EXAMPLE
			Test-GuiScriptPath -ScriptPath $myInvocation.ScriptName
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$ScriptPath)
	# パスの最後の要素(ファイル名)だけで判定する。区切り文字は、実行しているOSに関係なく「/」と「\」の両方を扱う
	return [Boolean]($ScriptPath -match '(^|[\\/])gui_[^\\/]*$')
}

#----------------------------------------------------------------------
# ファイル・ディレクトリの存在チェック、なければサンプルファイルコピー
#----------------------------------------------------------------------
function Invoke-TverrecPathCheck {
	<#
		.SYNOPSIS
			指定されたパスのファイルまたはディレクトリの存在を確認し、必要に応じてサンプルファイルをコピーします。

		.DESCRIPTION
			指定されたパスのファイルまたはディレクトリが存在するか確認します。
			存在しない場合、サンプルファイルが指定されていればそれをコピーします。
			サンプルファイルも存在しない場合は、エラーメッセージを表示します。

		.PARAMETER Path
			確認するファイルまたはディレクトリのパスを指定します。

		.PARAMETER ErrorMessage
			パスが存在しない場合に表示するエラーメッセージを指定します。

		.PARAMETER IsFile
			パスがファイルかディレクトリかを指定します。デフォルトはディレクトリです。

		.PARAMETER SampleFilePath
			サンプルファイルのパスを指定します。省略可能です。

		.PARAMETER Continue
			エラーが発生した場合に処理を続行するかどうかを指定します。デフォルトは$falseです。

		.PARAMETER Fix
			パスが存在しない場合に、エラーメッセージとあわせて表示する直し方を指定します。省略可能です。

		.PARAMETER WikiPage
			直し方とあわせて表示する、Wikiのページ名を指定します。省略可能です。

		.EXAMPLE
			Invoke-TverrecPathCheck -Path "C:\TVerRec\config" -ErrorMessage "設定ディレクトリ" -IsFile $false

		.NOTES
			この関数は以下の処理を行います：
			1. 指定されたパスの存在確認
			2. 存在しない場合、サンプルファイルのコピーを試みる
			3. サンプルファイルも存在しない場合、エラーメッセージを表示
	#>
	Param (
		[Parameter(Mandatory = $true )][String]$Path,
		[Parameter(Mandatory = $true )][String]$ErrorMessage,
		[Parameter(Mandatory = $false)][Switch]$IsFile,
		[Parameter(Mandatory = $false)][String]$SampleFilePath,
		[Parameter(Mandatory = $false)][Boolean]$Continue,
		[Parameter(Mandatory = $false)][String]$Fix,
		[Parameter(Mandatory = $false)][String]$WikiPage
	)
	Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $Path)
	$pathType = if ($IsFile) { 'Leaf' } else { 'Container' }
	if (!(Test-Path -LiteralPath $Path -PathType $pathType)) {
		if (!($SampleFilePath -and (Test-Path -LiteralPath $SampleFilePath -PathType 'Leaf'))) {
			if ($Continue) { Write-Warning ($script:msg.NotExistContinue -f $ErrorMessage) ; return }
			elseif ($Fix) { throw (New-GuidedError -Message ($script:msg.NotExist -f $ErrorMessage) -Location $Path -Fix $Fix -WikiPage $WikiPage) }
			else { throw ($script:msg.NotExist -f $ErrorMessage) }
		}
		Copy-Item -LiteralPath $SampleFilePath -Destination $Path -Force | Out-Null
	}
	Remove-Variable -Name path, errorMessage, isFile, sampleFilePath, continue, fix, wikiPage, pathType -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# 作業ディレクトリとダウンロード先ディレクトリの重複判定
#----------------------------------------------------------------------
function Test-WorkDirOverlap {
	<#
		.SYNOPSIS
			作業ディレクトリがダウンロード先ディレクトリと同一、またはダウンロード先ディレクトリを含むかを判定します。

		.DESCRIPTION
			不要ファイル削除処理は作業ディレクトリ配下の`*.jpg`や`*.part*`などを再帰的に削除するため、
			作業ディレクトリがダウンロード先と同一、またはダウンロード先を含むフォルダだと、
			ダウンロード済みの他のファイルまで削除する恐れがあります。
			そのような設定を検出するための判定を行います。
			パスの大文字小文字はWindowsとmacOSでは区別せず、Linuxでは区別します。

		.PARAMETER BaseDir
			ダウンロード先ディレクトリのパスを指定します。

		.PARAMETER WorkDir
			作業ディレクトリのパスを指定します。

		.OUTPUTS
			System.Boolean. 同一または包含している場合は$true、それ以外は$falseを返します。
	#>
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $true)][String]$BaseDir,
		[Parameter(Mandatory = $true)][String]$WorkDir
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$sep = [IO.Path]::DirectorySeparatorChar
	$comparison = if ($IsWindows -or $IsMacOS) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
	$base = [IO.Path]::GetFullPath($BaseDir).TrimEnd('\', '/')
	$work = [IO.Path]::GetFullPath($WorkDir).TrimEnd('\', '/')
	if ($base -eq '' -or $work -eq '') { return $true }	# ルート直下指定は常に包含とみなす
	if ([String]::Equals($base, $work, $comparison)) { return $true }
	return $base.StartsWith(($work + $sep), $comparison)
}

#----------------------------------------------------------------------
# 設定で指定したファイル・ディレクトリの存在チェック
#----------------------------------------------------------------------
function Invoke-RequiredFileCheck {
	<#
		.SYNOPSIS
			設定で指定された必須ファイルとディレクトリの存在を確認します。

		.DESCRIPTION
			設定ファイルで指定された必須のファイルとディレクトリが存在するか確認します。
			存在しない場合はエラーをスローします。

		.EXAMPLE
			Invoke-RequiredFileCheck

		.NOTES
			この関数は以下のファイルとディレクトリの存在を確認します：
			1. ダウンロードベースディレクトリ
			2. 作業ディレクトリ
			3. 保存ベースディレクトリ
			4. youtube-dl実行ファイル
			5. ffmpeg実行ファイル
			6. ffprobe実行ファイル（簡易検証、字幕の確認に使用）
			7. キーワードファイル
			8. 無視ファイル
			9. 履歴ファイル
			10. リストファイル
	#>
	[OutputType([Void])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$settingFilePath = Join-Path $script:confDir 'user_setting.ps1'
	if (!$script:downloadBaseDir) { throw (New-GuidedError -Message ($script:msg.DirNotSpecified -f $script:msg.DownloadDir) -Location $settingFilePath -Fix ($script:msg.FixDirNotSpecified -f '$script:downloadBaseDir') -WikiPage '基本的な設定') }
	else { Invoke-TverrecPathCheck -Path $script:downloadBaseDir -ErrorMessage $script:msg.DownloadDir -Fix ($script:msg.FixDirNotExist -f '$script:downloadBaseDir', $settingFilePath) -WikiPage '基本的な設定' }
	$script:downloadBaseDir = $script:downloadBaseDir.TrimEnd('\/')
	if (!$script:downloadWorkDir) { throw (New-GuidedError -Message ($script:msg.DirNotSpecified -f $script:msg.WorkDir) -Location $settingFilePath -Fix ($script:msg.FixDirNotSpecified -f '$script:downloadWorkDir') -WikiPage '基本的な設定') }
	else { Invoke-TverrecPathCheck -Path $script:downloadWorkDir -ErrorMessage $script:msg.WorkDir -Fix ($script:msg.FixDirNotExist -f '$script:downloadWorkDir', $settingFilePath) -WikiPage '基本的な設定' }
	$script:downloadWorkDir = $script:downloadWorkDir.TrimEnd('\/')
	if (Test-WorkDirOverlap -BaseDir $script:downloadBaseDir -WorkDir $script:downloadWorkDir) { throw ($script:msg.WorkDirOverlap -f $script:downloadWorkDir, $script:downloadBaseDir) }
	if ($script:saveBaseDir) {
		# * 「;」が余っていると空の項目ができるため、除く
		$script:saveBaseDirArray = @($script:saveBaseDir.Split(';').Trim().TrimEnd('\/').Where({ $_ }))
		foreach ($saveDir in $script:saveBaseDirArray) { Invoke-TverrecPathCheck -Path $saveDir -ErrorMessage $script:msg.SaveDir -Continue $true }
	}
	# キーワードごとの保存先。接続していないだけのこともあるので、フォルダがなくても、ほかの処理は続ける
	foreach ($saveDir in @(ConvertFrom-NamedSaveDirSetting -Setting ([String]$script:namedSaveDir))) {
		if (Test-NamedSaveDirUsable -Path $saveDir.Path) { Invoke-TverrecPathCheck -Path $saveDir.Path -ErrorMessage ('{0} {1}' -f $script:msg.SaveDir, $saveDir.Name) -Continue $true }
		else { Write-Warning ($script:msg.NamedSaveDirOverlap -f $saveDir.Name, $saveDir.Path) }
	}
	Invoke-TverrecPathCheck -Path $script:ytdlPath -ErrorMessage 'youtube-dl' -IsFile -Fix ($script:msg.FixToolNotExist -f (Split-Path -Leaf $script:ytdlPath)) -WikiPage 'CUI版の使い方'
	Invoke-TverrecPathCheck -Path $script:ffmpegPath -ErrorMessage 'ffmpeg' -IsFile -Fix ($script:msg.FixToolNotExist -f (Split-Path -Leaf $script:ffmpegPath)) -WikiPage 'CUI版の使い方'
	Invoke-TverrecPathCheck -Path $script:ffprobePath -ErrorMessage 'ffprobe' -IsFile -Fix ($script:msg.FixToolNotExist -f (Split-Path -Leaf $script:ffprobePath)) -WikiPage 'CUI版の使い方'
	Invoke-TverrecPathCheck -Path $script:keywordFilePath -ErrorMessage $script:msg.KeywordFile -IsFile -SampleFilePath $script:keywordFileSamplePath
	Invoke-TverrecPathCheck -Path $script:ignoreFilePath -ErrorMessage $script:msg.IgnoreFile -IsFile -SampleFilePath $script:ignoreFileSamplePath
	Invoke-TverrecPathCheck -Path $script:histFilePath -ErrorMessage $script:msg.HistFile -IsFile -SampleFilePath $script:histFileSamplePath
	Invoke-TverrecPathCheck -Path $script:listFilePath -ErrorMessage $script:msg.ListFile -IsFile -SampleFilePath $script:listFileSamplePath
	# 履歴に字幕の有無を記録する列(subtitle)がなければ追加(v3.4.9のレイアウト。通常はupdate_tverrec.ps1で追加済み)
	switch (Add-HistorySubtitleColumn) {
		'Added' { Write-Output ($script:msg.HistorySubtitleColumnAdded) }
		'Failed' { Write-Warning ($script:msg.HistorySubtitleColumnAddFailed) ; $script:redownloadWhenSubtitleAdded = $false }
	}
	Remove-Variable -Name saveDir, settingFilePath -ErrorAction SilentlyContinue
}
#endregion 起動時関連
