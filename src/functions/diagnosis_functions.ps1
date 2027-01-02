###################################################################################
#
#		診断関連の関数スクリプト
#
###################################################################################
<#
	.SYNOPSIS
		TVerRecを動かすための準備ができているかを確認する関数を定義します。

	.DESCRIPTION
		確認だけを行い、設定の変更・ツールの更新・番組のダウンロードは行いません。
		(フォルダに書き込めるかを確かめるために、空の一時ファイルを作り、すぐに削除します)
		確認の結果はオブジェクトで返すため、CUIとGUIのどちらでも表示できます。

	.NOTES
		設定ファイルがない状態でも動くように、initialize.ps1には依存しません。
		使う前に、メッセージ($script:msg)と、common_error_functions.ps1・common_system_functions.ps1・tver_access_functions.ps1・tverrec_startup_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#----------------------------------------------------------------------
# 確認の結果の作成
#----------------------------------------------------------------------
function New-DiagnosisResult {
	<#
		.SYNOPSIS
			1項目分の確認の結果を作成します。

		.PARAMETER Id
			項目を識別する名前を指定します。(言語に関係なく同じ値)

		.PARAMETER Name
			表示する項目名を指定します。

		.PARAMETER Status
			結果を指定します。
			- OK: 問題なし
			- Warning: 動くが、確認したほうがよい
			- Error: このままでは動かない
			- Skipped: ほかの問題のために確認できない

		.PARAMETER Detail
			結果の内容を指定します。

		.PARAMETER Location
			確認する場所(ファイルやフォルダのパス)を指定します。

		.PARAMETER Fix
			直し方を指定します。

		.PARAMETER WikiPage
			詳しい説明があるWikiのページ名を指定します。

		.PARAMETER ReportDetail
			問い合わせ用の出力に書く内容を指定します。省略した場合は、Detailと同じ内容になります。

		.OUTPUTS
			[PSCustomObject]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '結果のオブジェクトを作成するだけで、システムの状態は変更しない')]
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][String]$Id,
		[Parameter(Mandatory = $true)][String]$Name,
		[Parameter(Mandatory = $true)][ValidateSet('OK', 'Warning', 'Error', 'Skipped')][String]$Status,
		[Parameter(Mandatory = $false)][String]$Detail = '',
		[Parameter(Mandatory = $false)][String]$Location = '',
		[Parameter(Mandatory = $false)][String]$Fix = '',
		[Parameter(Mandatory = $false)][String]$WikiPage = '',
		[Parameter(Mandatory = $false)][String]$ReportDetail = $Detail
	)
	return [PSCustomObject]@{
		Id           = $Id
		Name         = $Name
		Status       = $Status
		Detail       = $Detail
		Location     = $Location
		Fix          = $Fix
		WikiPage     = $WikiPage
		ReportDetail = $ReportDetail
	}
}

#----------------------------------------------------------------------
# フォルダに書き込めるかの確認
#----------------------------------------------------------------------
function Test-DirectoryWritable {
	<#
		.SYNOPSIS
			フォルダに書き込めるかを返します。

		.DESCRIPTION
			空の一時ファイルを作成し、閉じると同時に削除します。

		.PARAMETER Path
			確認するフォルダのパスを指定します。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	try {
		$testFile = Join-Path $Path ('.tverrec-diagnosis-{0}.tmp' -f [Guid]::NewGuid().ToString('N'))
		$stream = [IO.FileStream]::new($testFile, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None, 4096, [IO.FileOptions]::DeleteOnClose)
		$stream.Dispose()
		return $true
	} catch { Write-Debug $_ ; return $false }
}

#----------------------------------------------------------------------
# 外部コマンドの試し起動
#----------------------------------------------------------------------
function Invoke-DiagnosisCommand {
	<#
		.SYNOPSIS
			外部コマンドを起動し、終了コードと出力の1行目を返します。

		.DESCRIPTION
			制限時間内に終わらない場合は、プロセスを終了させます。

		.PARAMETER Path
			実行するファイルのパスを指定します。

		.PARAMETER ArgumentList
			引数を指定します。

		.PARAMETER TimeoutSec
			制限時間(秒)を指定します。

		.OUTPUTS
			[PSCustomObject] Success(正常に終了したか)、Output(標準出力の1行目)、ErrorText(起動できなかった理由)、Killed(OSなどに強制終了されたか)
	#>
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][String[]]$ArgumentList,
		[Parameter(Mandatory = $false)][Int]$TimeoutSec = 60
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$result = [PSCustomObject]@{ Success = $false ; Output = '' ; ErrorText = '' ; Killed = $false }
	$process = [Diagnostics.Process]::new()
	try {
		$process.StartInfo.FileName = $Path
		foreach ($argument in $ArgumentList) { $process.StartInfo.ArgumentList.Add($argument) }
		$process.StartInfo.UseShellExecute = $false
		$process.StartInfo.CreateNoWindow = $true
		$process.StartInfo.RedirectStandardOutput = $true
		$process.StartInfo.RedirectStandardError = $true
		$process.Start() | Out-Null
		# * 片方の出力だけを待つと、もう片方のバッファがあふれたときに止まるため、両方を非同期で読む
		$stdOut = $process.StandardOutput.ReadToEndAsync()
		$stdErr = $process.StandardError.ReadToEndAsync()
		if (!$process.WaitForExit($TimeoutSec * 1000)) {
			if ($IsWindows) { $process.Kill($true) } else { Stop-ProcessTree -Id $process.Id }
			$result.ErrorText = $script:msg.DiagTimeout -f $TimeoutSec
			return $result
		}
		$result.Output = ($stdOut.GetAwaiter().GetResult() -split '\r?\n')[0].Trim()
		$result.Success = ($process.ExitCode -eq 0)
		if (!$result.Success) {
			# macOS・Linuxでは、シグナルで終了させられたプロセスの終了コードは「128+シグナルの番号」になる(例: 137はSIGKILL)
			$result.Killed = !$IsWindows -and ($process.ExitCode -gt 128) -and ($process.ExitCode -le 192)
			$lastLine = @(($stdErr.GetAwaiter().GetResult() -split '\r?\n').Where({ $_.Trim() }))
			$result.ErrorText = ('exit code {0} {1}' -f $process.ExitCode, $(if ($lastLine) { $lastLine[-1].Trim() } else { '' })).Trim()
		}
	} catch { $result.ErrorText = $_.Exception.GetBaseException().Message }
	finally { $process.Dispose() }
	return $result
}

#----------------------------------------------------------------------
# PowerShellの確認
#----------------------------------------------------------------------
function Test-DiagnosisPowerShell {
	<#
		.SYNOPSIS
			PowerShellのバージョンを確認します。

		.PARAMETER Version
			確認するバージョンを指定します。省略した場合は、実行中のPowerShellのバージョンです。
	#>
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $false)][String]$Version = [String]$PSVersionTable.PSVersion)
	$param = @{ Id = 'PowerShell' ; Name = $script:msg.DiagPowerShell ; Detail = $Version }
	if ([Int]($Version.Split('.')[0]) -ge 7) { return (New-DiagnosisResult @param -Status 'OK') }
	return (New-DiagnosisResult @param -Status 'Error' -Fix $script:msg.FixDiagPowerShell -WikiPage 'PowerShellのインストール')
}

#----------------------------------------------------------------------
# TVerRecの置き場所の確認
#----------------------------------------------------------------------
function Test-DiagnosisInstallDir {
	<#
		.SYNOPSIS
			TVerRecのフォルダのパスと、TVerRecが書き込むフォルダを確認します。

		.PARAMETER RootDir
			TVerRecのフォルダのパスを指定します。
	#>
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $true)][String]$RootDir)
	$param = @{ Id = 'InstallDir' ; Name = $script:msg.DiagInstallDir ; Location = $RootDir }
	foreach ($name in @('bin', 'conf', 'db', 'log', 'resources/lock')) {
		$dir = Join-Path $RootDir $name
		if (!(Test-Path -LiteralPath $dir -PathType Container)) {
			return (New-DiagnosisResult -Id $param.Id -Name $param.Name -Location $dir -Status 'Error' -Detail $script:msg.DiagNotFound -Fix $script:msg.FixDiagReinstall)
		}
		if (!(Test-DirectoryWritable -Path $dir)) {
			return (New-DiagnosisResult -Id $param.Id -Name $param.Name -Location $dir -Status 'Error' -Detail $script:msg.DiagNotWritable -Fix $script:msg.FixDiagNotWritable)
		}
	}
	return (New-DiagnosisResult @param -Status 'OK')
}

#----------------------------------------------------------------------
# 設定で指定するフォルダの確認
#----------------------------------------------------------------------
function Test-DiagnosisDirectory {
	<#
		.SYNOPSIS
			設定で指定したフォルダがあり、書き込めるかを確認します。

		.PARAMETER Id
			項目を識別する名前を指定します。

		.PARAMETER Name
			表示する項目名を指定します。

		.PARAMETER Path
			確認するフォルダのパスを指定します。

		.PARAMETER SettingName
			フォルダを指定する設定の変数名を指定します。

		.PARAMETER SettingFile
			設定ファイルのパスを指定します。

		.PARAMETER Optional
			なくても処理を続けられるフォルダの場合に指定します。問題があっても、Errorではなく、Warningにします。
	#>
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][String]$Id,
		[Parameter(Mandatory = $true)][String]$Name,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$Path,
		[Parameter(Mandatory = $true)][String]$SettingName,
		[Parameter(Mandatory = $true)][String]$SettingFile,
		[Parameter(Mandatory = $false)][Switch]$Optional
	)
	$ngStatus = if ($Optional) { 'Warning' } else { 'Error' }
	$param = @{ Id = $Id ; Name = $Name ; WikiPage = '基本的な設定' }
	if (!$Path) { return (New-DiagnosisResult @param -Status $ngStatus -Detail $script:msg.DiagNotSpecified -Location $SettingFile -Fix ($script:msg.FixDirNotSpecified -f $SettingName)) }
	if (!(Test-Path -LiteralPath $Path -PathType Container)) { return (New-DiagnosisResult @param -Status $ngStatus -Detail $script:msg.DiagNotFound -Location $Path -Fix ($script:msg.FixDirNotExist -f $SettingName, $SettingFile)) }
	if (!(Test-DirectoryWritable -Path $Path)) { return (New-DiagnosisResult @param -Status $ngStatus -Detail $script:msg.DiagNotWritable -Location $Path -Fix $script:msg.FixDiagNotWritable) }
	return (New-DiagnosisResult -Id $Id -Name $Name -Status 'OK' -Location $Path)
}

#----------------------------------------------------------------------
# youtube-dl・ffmpeg・ffprobeの確認
#----------------------------------------------------------------------
function Test-DiagnosisTool {
	<#
		.SYNOPSIS
			ツールがあり、起動できるかを確認します。

		.PARAMETER Id
			項目を識別する名前を指定します。

		.PARAMETER Path
			ツールのパスを指定します。

		.PARAMETER VersionArgument
			バージョンを表示する引数を指定します。

		.PARAMETER AutoUpdate
			TVerRecが自動でダウンロードする設定の場合に指定します。ツールがなくても、次の起動で入るため、Warningにします。
	#>
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][String]$Id,
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][String]$VersionArgument,
		[Parameter(Mandatory = $false)][Switch]$AutoUpdate
	)
	$param = @{ Id = $Id ; Name = $Id ; Location = $Path }
	if (!(Test-Path -LiteralPath $Path -PathType Leaf)) {
		if ($AutoUpdate) { return (New-DiagnosisResult @param -Status 'Warning' -Detail $script:msg.DiagToolNotYet -Fix $script:msg.FixDiagToolNotYet -WikiPage 'CUI版の使い方') }
		return (New-DiagnosisResult @param -Status 'Error' -Detail $script:msg.DiagNotFound -Fix ($script:msg.FixToolNotExist -f (Split-Path -Leaf $Path)) -WikiPage 'CUI版の使い方')
	}
	$run = Invoke-DiagnosisCommand -Path $Path -ArgumentList $VersionArgument
	if (!$run.Success) {
		# * ツールを入れ直しても直らない原因のときは、削除を案内しない(フォルダを共有しているほかのPCでは、同じファイルが正常に動いていることがある)
		$requiredPython = Get-YtdlRequiredPython -Text $run.ErrorText
		$detail = $script:msg.DiagToolNotRunnable -f $run.ErrorText
		$fix = $script:msg.FixDiagToolNotRunnable -f (Split-Path -Leaf $Path)
		if ($requiredPython) { $fix = $script:msg.FixDiagPythonVersion -f $requiredPython }
		elseif ($run.Killed) {
			$detail = $script:msg.DiagToolKilled -f $run.ErrorText
			$fix = $script:msg.FixDiagToolKilled -f (Split-Path -Leaf $Path)
		}
		return (New-DiagnosisResult @param -Status 'Error' -Detail $detail -Fix $fix -WikiPage 'CUI版の使い方')
	}
	# ffmpegとffprobeは「ffmpeg version 7.1 Copyright ...」の形なので、バージョンだけを取り出す
	$version = if ($run.Output -match 'version\s+(\S+)') { $Matches[1] } else { $run.Output }
	return (New-DiagnosisResult @param -Status 'OK' -Detail $version)
}

#----------------------------------------------------------------------
# yt-dlpが必要とするPythonのバージョンの取り出し
#----------------------------------------------------------------------
function Get-YtdlRequiredPython {
	<#
		.SYNOPSIS
			Pythonが古くて起動できなかったyt-dlpのエラーから、必要なPythonのバージョンを取り出します。

		.PARAMETER Text
			yt-dlpのエラーの内容を指定します。

		.OUTPUTS
			[String] 必要なバージョン(例: 3.11)。Pythonが古いことによるエラーでなければ、空の文字列
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	if ($Text -match 'unsupported version of Python.*?(\d+\.\d+) and above') { return $Matches[1] }
	return ''
}

#----------------------------------------------------------------------
# Pythonの確認(macOS・Linux)
#----------------------------------------------------------------------
function Test-DiagnosisPython {
	<#
		.SYNOPSIS
			yt-dlpが使うPythonと、pycryptodomexがあるかを確認します。

		.DESCRIPTION
			yt-dlpがまだない場合は、yt-dlpが使うことになるpython3を確認します。
			Pythonを使わない(実行ファイルに同梱している)場合は、何も返しません。

		.PARAMETER YtdlPath
			yt-dlpのパスを指定します。

		.PARAMETER RequiredVersion
			yt-dlpが起動時に示した、必要なPythonのバージョンを指定します。Pythonが原因のエラーが出ていなければ、空の文字列を指定します。

		.PARAMETER Kind
			自動でダウンロードするyt-dlpの種類($script:preferredYoutubedl)を指定します。自動でダウンロードしない場合は、空の文字列を指定します。
	#>
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][String]$YtdlPath,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$RequiredVersion = '',
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Kind = ''
	)
	# Pythonを内蔵したyt-dlpが自動でダウンロードされる(Pythonのスクリプトのyt-dlpがあれば入れ替わる)ので、Pythonは要らない
	if ($Kind -and (Get-YtdlStandaloneName -Kind $Kind)) { return }
	if (Test-Path -LiteralPath $YtdlPath -PathType Leaf) {
		$python = Get-YtdlPython -YtdlPath $YtdlPath
		if (!$python) { return }
	} else {
		$command = Get-Command -Name 'python3' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
		# yt-dlpがまだないときは、必要なバージョンをyt-dlpに聞けないため、2026年12月時点のyt-dlpが必要とするバージョンと比べる
		if (!$RequiredVersion) { $RequiredVersion = '3.11' }
		$python = [PSCustomObject]@{ Interpreter = 'python3' ; Path = $(if ($command) { $command.Source } else { '' }) }
	}
	$param = @{ Id = 'Python' ; Name = 'Python' }
	if (!$python.Path) { return (New-DiagnosisResult @param -Status 'Error' -Detail ($script:msg.DiagPythonNotFound -f $python.Interpreter) -Fix $script:msg.FixDiagPython) }
	$run = Invoke-DiagnosisCommand -Path $python.Path -ArgumentList '--version'
	if (!$run.Success) { return (New-DiagnosisResult @param -Status 'Error' -Location $python.Path -Detail ($script:msg.DiagToolNotRunnable -f $run.ErrorText) -Fix $script:msg.FixDiagPython) }
	$version = $run.Output -replace '^Python\s+', ''
	if ($RequiredVersion -and ($version -match '^\d+\.\d+') -and ([Version]$Matches[0] -lt [Version]$RequiredVersion)) {
		return (New-DiagnosisResult @param -Status 'Error' -Location $python.Path -Detail ($script:msg.DiagPythonTooOld -f $version, $RequiredVersion) -Fix ($script:msg.FixDiagPythonVersion -f $RequiredVersion))
	}
	if (!(Invoke-DiagnosisCommand -Path $python.Path -ArgumentList @('-c', 'import Cryptodome')).Success) {
		return (New-DiagnosisResult @param -Status 'Warning' -Location $python.Path -Detail ($script:msg.DiagCryptoNotFound -f $version) -Fix $script:msg.FixDiagCrypto)
	}
	return (New-DiagnosisResult @param -Status 'OK' -Location $python.Path -Detail $version)
}

#----------------------------------------------------------------------
# キーワードの確認
#----------------------------------------------------------------------
function Test-DiagnosisKeyword {
	<#
		.SYNOPSIS
			一括ダウンロードのキーワードが設定されているかを確認します。

		.DESCRIPTION
			キーワードがなくても個別ダウンロードは使えるため、設定されていない場合はWarningにします。

		.PARAMETER Path
			キーワードファイルのパスを指定します。
	#>
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	$param = @{ Id = 'Keyword' ; Name = $script:msg.DiagKeyword ; Location = $Path }
	if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { return (New-DiagnosisResult @param -Status 'Warning' -Detail $script:msg.DiagKeywordFileNotYet -Fix $script:msg.FixDiagKeywordFileNotYet) }
	try { $count = @((Get-Content -LiteralPath $Path -Encoding UTF8 -ErrorAction Stop).Where({ $_ -notmatch '^\s*(#.*)?$' })).Count }
	catch { return (New-DiagnosisResult @param -Status 'Error' -Detail $_.Exception.Message -Fix $script:msg.FixDiagNotReadable) }
	if ($count -eq 0) { return (New-DiagnosisResult @param -Status 'Warning' -Detail $script:msg.DiagKeywordEmpty -Fix $script:msg.FixKeywordListEmpty) }
	return (New-DiagnosisResult @param -Status 'OK' -Detail ($script:msg.DiagKeywordCount -f $count))
}

#----------------------------------------------------------------------
# TVerへの接続の確認
#----------------------------------------------------------------------
function Test-DiagnosisConnection {
	<#
		.SYNOPSIS
			TVerに接続できるかを、APIのトークンを取得できるかで確認します。

		.DESCRIPTION
			取得したトークンは表示しません。番組を再生できる地域からの接続かどうかは確認しません。
	#>
	[OutputType([PSCustomObject])]
	Param ()
	$param = @{ Id = 'Connection' ; Name = $script:msg.DiagConnection }
	try {
		# * Get-JpIPは、選んだIPアドレスを外部のサービスで検証し、つながらないと何度も待つため、ここでは日本のIPアドレスの範囲から選ぶだけにする
		$script:jpIP = (Import-Csv -LiteralPath $script:jpIPList | Get-Random).start
		Get-Token
		return (New-DiagnosisResult @param -Status 'OK')
	} catch {
		# * 直し方つきのエラーの場合は、1行目(エラーの内容)以外を、結果の「直し方」と重ねて表示しない
		$innerMessage = $_.Exception.Message
		$fix = $script:msg.FixTokenRetrieval -f $innerMessage
		if (Test-GuidedError $_) {
			$fix = ($innerMessage -replace '(?s)^.*?{0}: ' -f [Regex]::Escape($script:msg.GuideFix), '') -replace '\n\s+', "`n"
		}
		return (New-DiagnosisResult @param -Status 'Error' -Detail $script:msg.DiagConnectionFailed -Fix $fix)
	}
}

#----------------------------------------------------------------------
# 診断結果の表示用の文字列
#----------------------------------------------------------------------
function Format-DiagnosisResult {
	<#
		.SYNOPSIS
			確認の結果を、画面に表示する文字列にします。

		.PARAMETER Result
			確認の結果(New-DiagnosisResultで作成したもの)を指定します。

		.OUTPUTS
			[String[]] 1行ずつの文字列
	#>
	[OutputType([String[]])]
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$Result)
	$mark = @{ OK = '✅' ; Warning = '⚠️' ; Error = '❌️' ; Skipped = '➖' }[$Result.Status]
	$lines = @(('{0} {1}{2}' -f $mark, $Result.Name, $(if ($Result.Detail) { ': {0}' -f $Result.Detail } else { '' })))
	if ($Result.Status -in @('Warning', 'Error')) {
		if ($Result.Location) { $lines += ('　　{0}: {1}' -f $script:msg.GuideLocation, $Result.Location) }
		if ($Result.Fix) { $lines += (('　　{0}: {1}' -f $script:msg.GuideFix, ($Result.Fix -replace '\r?\n', "`n　　　")) -split "`n") }
		if ($Result.WikiPage) { $lines += ('　　{0}: https://github.com/dongaba/TVerRec/wiki/{1}' -f $script:msg.GuideWiki, [Uri]::EscapeDataString($Result.WikiPage)) }
	}
	return $lines
}

#----------------------------------------------------------------------
# 問い合わせ用の出力で伏せる文字列
#----------------------------------------------------------------------
function Get-DiagnosisReplacement {
	<#
		.SYNOPSIS
			問い合わせ用の出力で伏せる文字列(ユーザー名、フォルダの場所、プロキシ、TVerのID・トークン)と、置き換え後の文字列を返します。

		.PARAMETER RootDir
			TVerRecのフォルダのパスを指定します。

		.OUTPUTS
			[Hashtable]
			伏せる文字列をキー、置き換え後の文字列を値にしたもの。
	#>
	[OutputType([Hashtable])]
	Param ([Parameter(Mandatory = $true)][String]$RootDir)
	$replacement = @{}
	# ユーザー名は、ほかの単語の一部を置き換えないように、3文字以上のときだけ対象にする(ホームフォルダのパスは、長さに関係なく対象)
	if ([Environment]::UserName.Length -ge 3) { $replacement[[Environment]::UserName] = '<user>' }
	$userHome = [Environment]::GetFolderPath('UserProfile')
	if ($userHome.Length -gt 1) { $replacement[$userHome] = '<home>' }
	$replacement[$RootDir] = '<TVerRec>'
	foreach ($name in @('downloadBaseDir', 'downloadWorkDir', 'saveBaseDir', 'proxyUrl', 'guiRemoteHost', 'myPlatformUID', 'myPlatformToken', 'myMemberSID', 'platformUID', 'platformToken')) {
		$value = [String](Get-Variable -Name $name -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
		$parts = if ($name -eq 'saveBaseDir') { $value.Split(';') } else { @($value) }
		foreach ($part in $parts) {
			$part = $part.Trim().TrimEnd('\', '/')
			if ($part.Length -gt 1) { $replacement[$part] = ('<{0}>' -f $name) }
		}
	}
	foreach ($saveDir in @(Get-NamedSaveDir)) { if ($saveDir.Path.Length -gt 1) { $replacement[$saveDir.Path.TrimEnd('\', '/')] = '<namedSaveDir>' } }
	return $replacement
}

#----------------------------------------------------------------------
# 問い合わせ用の出力
#----------------------------------------------------------------------
function Protect-DiagnosisText {
	<#
		.SYNOPSIS
			文字列に含まれる、公開したくない内容を伏せます。

		.PARAMETER Text
			対象の文字列を指定します。

		.PARAMETER Replacement
			伏せる文字列(キー)と、置き換え後の文字列(値)を指定します。空の文字列は無視します。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		[Parameter(Mandatory = $true)][Collections.IDictionary]$Replacement
	)
	# 長いものから置き換える(ホームフォルダの中の保存先などが、途中まで置き換わって残らないように)
	foreach ($key in @($Replacement.Keys | Where-Object { $_ } | Sort-Object -Property Length -Descending)) {
		$Text = $Text.Replace($key, $Replacement[$key], [StringComparison]::OrdinalIgnoreCase)
	}
	# 接続エラーの内容には、OSや環境変数で設定したプロキシのURL(ユーザー名とパスワードを含むことがある)が入ることがある
	$Text = $Text -replace "(?<=proxy ')[^']+", '<proxy>'
	return ($Text -replace '(?<=://)[^\s/@]+@', '<masked>@')
}

function Get-DiagnosisReport {
	<#
		.SYNOPSIS
			確認の結果を、GitHubのIssueなどに貼れる文字列にします。

		.DESCRIPTION
			ユーザー名を含むパス、TVerのトークン、プロキシの設定は伏せます。設定ファイルの内容は含めません。

		.PARAMETER Result
			確認の結果(New-DiagnosisResultで作成したもの)を指定します。

		.PARAMETER RootDir
			TVerRecのフォルダのパスを指定します。

		.PARAMETER AppVersion
			TVerRecのバージョンを指定します。

		.OUTPUTS
			[String[]] 1行ずつの文字列
	#>
	[OutputType([String[]])]
	Param (
		[Parameter(Mandatory = $true)][PSCustomObject[]]$Result,
		[Parameter(Mandatory = $true)][String]$RootDir,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$AppVersion
	)
	$replacement = Get-DiagnosisReplacement -RootDir $RootDir
	$lines = @(
		('TVerRec {0}' -f $AppVersion)
		('PowerShell {0} / {1} / {2}' -f $PSVersionTable.PSVersion, [Runtime.InteropServices.RuntimeInformation]::OSDescription, [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture)
	)
	foreach ($item in $Result) {
		$line = '[{0}] {1}' -f $item.Status, $item.Id
		if ($item.ReportDetail) { $line += ': {0}' -f $item.ReportDetail }
		if ($item.Location -and $item.Status -in @('Warning', 'Error')) { $line += ' ({0})' -f $item.Location }
		if ($item.Id -eq 'Connection' -and $item.Status -eq 'Error') { $line += ' {0}' -f (($item.Fix -split '\n')[-1]) }
		$lines += (Protect-DiagnosisText -Text $line -Replacement $replacement)
	}
	return $lines
}

#----------------------------------------------------------------------
# 困ったときに貼る内容(診断の結果、設定、最近のログ)
#----------------------------------------------------------------------
function Get-SupportReport {
	<#
		.SYNOPSIS
			原因を調べるのに役立つ情報(診断の結果、変えている設定、最近の警告とエラー、最近のログ)を、1つの文字列にまとめます。

		.DESCRIPTION
			GitHubのIssueなどに貼るためのものです。自動では、どこにも送りません。
			設定は、ユーザー設定ファイルに書かれている、TVerRecの設定項目(system_setting.ps1にある項目)だけを載せます。
			TVerのID・トークン、プロキシ、フォルダの場所、HTTPヘッダー、PCの名前などの値は「<hidden>」とし、ほかの値とログも、
			ユーザー名、フォルダの場所、認証情報を伏せます(Protect-DiagnosisText)。

		.PARAMETER DiagnosisReport
			診断の結果(Get-DiagnosisReportの出力)を指定します。

		.PARAMETER SettingContent
			ユーザー設定ファイル(user_setting.ps1)の各行を指定します。

		.PARAMETER LogLine
			最近の実行ログの各行(古い順)を指定します。

		.PARAMETER RootDir
			TVerRecのフォルダのパスを指定します。

		.PARAMETER MaxLogLine
			載せるログの行数(最後からの行数)を指定します。

		.OUTPUTS
			[String[]] 1行ずつの文字列
	#>
	[OutputType([String[]])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][AllowEmptyString()][String[]]$DiagnosisReport,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyCollection()][AllowEmptyString()][String[]]$SettingContent,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyCollection()][AllowEmptyString()][String[]]$LogLine,
		[Parameter(Mandatory = $true)][String]$RootDir,
		[Parameter(Mandatory = $false)][Int]$MaxLogLine = 80
	)
	$replacement = Get-DiagnosisReplacement -RootDir $RootDir
	$lines = [System.Collections.Generic.List[String]]::new()
	$lines.AddRange([String[]]@($DiagnosisReport))

	# 設定。TVerRecの設定項目だけを載せる(利用者が自分で足した変数は、何が入っているか分からないので載せない)
	$systemSettingPath = Join-Path $RootDir 'conf/system_setting.ps1'
	$knownNames = @(if (Test-Path -LiteralPath $systemSettingPath -PathType Leaf) { @(Get-Content -LiteralPath $systemSettingPath -Encoding UTF8).ForEach({ if ($_ -match '^\$script:(\w+)\s*=') { $Matches[1] } }) })
	$hiddenPattern = '(?i)^my|token|uid|sid|password|secret|cookie|header|proxy|remotehost|startloop|dir$|path$'
	$settingLines = @(foreach ($line in @(if ($null -ne $SettingContent) { $SettingContent })) {
			if ($line -notmatch '^\s*\$script:(?<name>\w+)\s*=\s*(?<value>.*)$') { continue }
			$name = $Matches['name'] ; $value = $Matches['value'].Trim()
			if ($name -cnotin $knownNames) { continue }
			# 複数行にわたる値(動作停止スケジュールなど)は、1行目だけなので載せない
			if ($value -match '^@?[{(]\s*$') { continue }
			if (($name -match $hiddenPattern) -and ($value -notin '$true', '$false')) { '{0} = <hidden>' -f $name ; continue }
			if ($value.Length -gt 200) { $value = '{0}...' -f $value.Substring(0, 200) }
			'{0} = {1}' -f $name, (Protect-DiagnosisText -Text $value -Replacement $replacement)
		})
	if ($settingLines.Count -gt 0) {
		$lines.Add('')
		$lines.Add('--- Settings (user_setting.ps1) ---')
		$lines.AddRange([String[]]$settingLines)
	}

	# ログ。警告とエラーは、流れてしまっていても見つかるように、別に抜き出す
	$logLines = @(@(if ($null -ne $LogLine) { $LogLine }).Where({ ![String]::IsNullOrWhiteSpace($_) }).ForEach({ Protect-DiagnosisText -Text $_ -Replacement $replacement }))
	$problemLines = @($logLines.Where({ $_ -match '^(Warning|Error):|WARNING:|ERROR:|⚠️|❌|Exception' }) | Select-Object -Last 30)
	if ($problemLines.Count -gt 0) {
		$lines.Add('')
		$lines.Add('--- Recent warnings and errors ---')
		$lines.AddRange([String[]]$problemLines)
	}
	if ($logLines.Count -gt 0) {
		$lines.Add('')
		$lines.Add(('--- Recent log (last {0} lines) ---' -f [Math]::Min($MaxLogLine, $logLines.Count)))
		$lines.AddRange([String[]]@($logLines | Select-Object -Last $MaxLogLine))
	}
	return [String[]]$lines.ToArray()
}
