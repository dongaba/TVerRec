###################################################################################
#
#		診断処理スクリプト
#
###################################################################################
<#
	.SYNOPSIS
		TVerRecを動かすための準備ができているかを確認するスクリプト

	.DESCRIPTION
		次の項目を確認し、問題があれば直し方を表示します。設定ファイルがない状態でも実行できます。
		1. PowerShellのバージョン
		2. TVerRecの置き場所
		3. 設定ファイル
		4. 番組の保存先・作業用・移動先のフォルダ
		5. youtube-dl・ffmpeg・ffprobe
		6. Python(macOS・Linuxで、Pythonを使うyt-dlpのときのみ)
		7. キーワード
		8. TVerへの接続
		確認だけを行い、設定の変更・ツールの更新・番組のダウンロードは行いません。

	.PARAMETER outputMode
		オプションのパラメータ。
		- 指定なし: 結果を画面に表示し、問題(Error)があれば終了コード1で終了
		- 'object': 結果をオブジェクトで返す(GUIなどから使う場合)

	.EXAMPLE
		# 結果を画面に表示
		.\diagnose.ps1

		# 結果をオブジェクトで取得
		$result = & .\diagnose.ps1 'object'
		$result.Result	# 項目ごとの結果(Id・Name・Status・Detail・Location・Fix・WikiPage)
		$result.Report	# 問い合わせ用の文字列

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest
$script:outputMode = if ($args.Count -gt 0) { [String]$args[0] } else { '' }
# 2つ目の引数は、問い合わせ用の内容に載せる、最近の実行ログ(GUIが渡す)。なければ、保存してある実行ログから読む
$script:supportLogLines = if ($args.Count -gt 1) { [String[]]@($args[1]) } else { $null }

#----------------------------------------------------------------------
# 初期化
# * 設定ファイルがないと止まるinitialize.ps1は使わず、必要なものだけを読み込む
# * tverrec_functions.ps1は、読み込むと統計情報の処理が動くため、必要な関数のファイルだけを直接読み込む
#----------------------------------------------------------------------
$script:scriptRoot = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent -Path $MyInvocation.MyCommand.Definition }
Set-Location $script:scriptRoot
$script:rootDir = Split-Path -Parent $script:scriptRoot
$script:confDir = Join-Path $script:rootDir 'conf'

$langFile = Get-Content -LiteralPath (Join-Path $script:rootDir 'resources/lang/messages.json') -Encoding UTF8 -Raw | ConvertFrom-Json
function Get-DiagnosisMessage {
	Param ([String]$Culture)
	if ($langFile.PSObject.Properties.Name -contains $Culture) { return $langFile.$Culture }
	return $langFile.'en-US'
}
$script:msg = Get-DiagnosisMessage ([Globalization.CultureInfo]::CurrentUICulture.Name)
foreach ($file in @('common_error_functions.ps1', 'common_system_functions.ps1', 'tver_access_functions.ps1', 'tverrec_startup_functions.ps1', 'tverrec_destination_functions.ps1', 'diagnosis_functions.ps1')) { . (Join-Path $script:scriptRoot ('functions/{0}' -f $file)) }

$results = [Collections.Generic.List[PSCustomObject]]::new()
function Add-DiagnosisResult {
	Param ([Parameter(ValueFromPipeline = $true)][PSCustomObject]$Result)
	Process {
		if (!$Result) { return }
		$results.Add($Result)
		if ($script:outputMode -ne 'object') { Format-DiagnosisResult -Result $Result | Write-Output }
	}
}

#----------------------------------------------------------------------
# 設定ファイルの読み込み
#----------------------------------------------------------------------
$settingLoaded = $false
$systemSettingError = $null
$userSettingError = $null
$appVersion = [String](Get-Content -LiteralPath (Join-Path $script:rootDir 'VERSION') -ErrorAction SilentlyContinue | Select-Object -First 1)
try { . (Join-Path $script:confDir 'system_setting.ps1') | Out-Null } catch { $systemSettingError = $_ }
# * Dockerでは、下の行のフォルダが、system_setting.ps1で決まる別のフォルダに書き換わるため、system_setting.ps1の後に置く
$userSettingPath = Join-Path $script:confDir 'user_setting.ps1'
if (!$systemSettingError -and (Test-Path -LiteralPath $userSettingPath -PathType Leaf)) {
	try { . $userSettingPath | Out-Null ; $settingLoaded = $true } catch { $userSettingError = $_ }
	# 開発環境用の設定の上書き(initialize.ps1と同じ)
	$devSettingPath = Join-Path $script:rootDir 'dev/dev_setting.ps1'
	if ($settingLoaded -and (Test-Path -LiteralPath $devSettingPath -PathType Leaf)) { try { . $devSettingPath | Out-Null } catch { $userSettingError = $_ ; $settingLoaded = $false ; $userSettingPath = $devSettingPath } }
}
# 設定ファイルの中で変更された可能性があるものを、診断用に戻す
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
if (!$systemSettingError -and $script:preferredLanguage) { $script:msg = Get-DiagnosisMessage $script:preferredLanguage }

if ($script:outputMode -ne 'object') {
	Write-Output $script:msg.LongBoldBorder
	Write-Output $script:msg.DiagTitle
	Write-Output $script:msg.LongBoldBorder
}

#----------------------------------------------------------------------
# 確認
#----------------------------------------------------------------------
Test-DiagnosisPowerShell | Add-DiagnosisResult
if ($systemSettingError) {
	New-DiagnosisResult -Id 'InstallDir' -Name $script:msg.DiagInstallDir -Status 'Error' -Detail $systemSettingError.Exception.Message -Location (Join-Path $script:confDir 'system_setting.ps1') -Fix $script:msg.FixDiagReinstall | Add-DiagnosisResult
} else {
	Test-DiagnosisInstallDir -RootDir $script:rootDir | Add-DiagnosisResult

	# 設定ファイル
	$param = @{ Id = 'UserSetting' ; Name = $script:msg.DiagUserSetting ; Location = $userSettingPath }
	if ($settingLoaded) { New-DiagnosisResult @param -Status 'OK' | Add-DiagnosisResult }
	elseif ($userSettingError) {
		# * エラーの内容には、設定ファイルの行(トークンなど)が入ることがあるため、問い合わせ用の出力には、種類と行番号だけを書く
		$errorLine = if ($userSettingError.Exception -is [Management.Automation.ParseException]) { $userSettingError.Exception.Errors[0].Extent.StartLineNumber } else { $userSettingError.InvocationInfo.ScriptLineNumber }
		New-DiagnosisResult @param -Status 'Error' -Detail ($script:msg.DiagSettingLoadFailed -f $errorLine, ($userSettingError.Exception.Message.Trim() -split '\r?\n')[-1]) -ReportDetail ('{0} line {1}' -f $userSettingError.Exception.GetType().Name, $errorLine) -Fix $script:msg.FixDiagSettingLoadFailed -WikiPage '基本的な設定' | Add-DiagnosisResult
	} else {
		$userHome = [Environment]::GetFolderPath('UserProfile')
		$fix = if ($IsWindows) { $script:msg.FixUserSettingWindows } else { $script:msg.FixUserSettingUnix -f (Join-Path $userHome 'TVer'), (Join-Path $userHome 'TVer-work') }
		New-DiagnosisResult @param -Status 'Error' -Detail $script:msg.DiagNotFound -Fix $fix -WikiPage '基本的な設定' | Add-DiagnosisResult
	}

	# フォルダ
	if ($settingLoaded) {
		Test-DiagnosisDirectory -Id 'DownloadDir' -Name $script:msg.DownloadDir -Path $script:downloadBaseDir -SettingName '$script:downloadBaseDir' -SettingFile $userSettingPath | Add-DiagnosisResult
		$workDirResult = Test-DiagnosisDirectory -Id 'WorkDir' -Name $script:msg.WorkDir -Path $script:downloadWorkDir -SettingName '$script:downloadWorkDir' -SettingFile $userSettingPath
		if ($workDirResult.Status -eq 'OK' -and $script:downloadBaseDir -and (Test-WorkDirOverlap -BaseDir $script:downloadBaseDir -WorkDir $script:downloadWorkDir)) {
			$workDirResult = New-DiagnosisResult -Id 'WorkDir' -Name $script:msg.WorkDir -Status 'Error' -Detail $script:msg.DiagWorkDirOverlap -Location $script:downloadWorkDir -Fix ($script:msg.FixDiagWorkDirOverlap -f '$script:downloadWorkDir', $userSettingPath)
		}
		$workDirResult | Add-DiagnosisResult
		$saveDirs = @(([String]$script:saveBaseDir).Split(';').Trim().Where({ $_ }))
		for ($i = 0 ; $i -lt $saveDirs.Count ; $i++) {
			$saveDir = $saveDirs[$i]
			# 複数あるときは、どのフォルダの結果かが分かるように、設定に書いた順の番号を付ける
			$number = if ($saveDirs.Count -gt 1) { ' {0}' -f ($i + 1) } else { '' }
			Test-DiagnosisDirectory -Id ('SaveDir{0}' -f $number) -Name ('{0}{1}' -f $script:msg.SaveDir, $number) -Path $saveDir -SettingName '$script:saveBaseDir' -SettingFile $userSettingPath -Optional | Add-DiagnosisResult
		}
		foreach ($saveDir in @(Get-NamedSaveDir)) {
			Test-DiagnosisDirectory -Id ('SaveDir {0}' -f $saveDir.Name) -Name ('{0} {1}' -f $script:msg.SaveDir, $saveDir.Name) -Path $saveDir.Path -SettingName '$script:namedSaveDir' -SettingFile $userSettingPath -Optional | Add-DiagnosisResult
		}
	} else {
		New-DiagnosisResult -Id 'DownloadDir' -Name $script:msg.DownloadDir -Status 'Skipped' -Detail $script:msg.DiagSkipped | Add-DiagnosisResult
		New-DiagnosisResult -Id 'WorkDir' -Name $script:msg.WorkDir -Status 'Skipped' -Detail $script:msg.DiagSkipped | Add-DiagnosisResult
	}

	# ツール
	$exe = if ($IsWindows) { '.exe' } else { '' }
	$toolDir = Get-FfmpegBinDir
	$ytdlPath = Join-Path $toolDir ('yt-dlp{0}' -f $exe)
	$ytdlResult = Test-DiagnosisTool -Id 'yt-dlp' -Path $ytdlPath -VersionArgument '--version' -AutoUpdate:(!$script:disableUpdateYoutubedl)
	$ytdlResult | Add-DiagnosisResult
	foreach ($name in @('ffmpeg', 'ffprobe')) { Test-DiagnosisTool -Id $name -Path (Join-Path $toolDir ('{0}{1}' -f $name, $exe)) -VersionArgument '-version' -AutoUpdate:(!$script:disableUpdateFfmpeg) | Add-DiagnosisResult }
	if (!$IsWindows) { Test-DiagnosisPython -YtdlPath $ytdlPath -RequiredVersion (Get-YtdlRequiredPython -Text $ytdlResult.Detail) -Kind $(if ($script:disableUpdateYoutubedl) { '' } else { Get-YtdlKind -Kind $script:preferredYoutubedl }) | Add-DiagnosisResult }

	Test-DiagnosisKeyword -Path (Join-Path $script:confDir 'keyword.conf') | Add-DiagnosisResult

	$script:jpIPList = Join-Path $script:geoIPDir 'jp.csv'
	$script:timeoutSec = [Math]::Min([Int]$script:timeoutSec, 20)
	Test-DiagnosisConnection | Add-DiagnosisResult
}

#----------------------------------------------------------------------
# まとめ
#----------------------------------------------------------------------
$report = Get-DiagnosisReport -Result $results.ToArray() -RootDir $script:rootDir -AppVersion $appVersion
# 困ったときに貼る内容。診断の結果に、変えている設定と、最近の実行ログを足す(認証情報やフォルダの場所は伏せる)
$logDir = [String](Get-Variable -Name logDir -Scope Script -ValueOnly -ErrorAction Ignore)
if (($null -eq $script:supportLogLines) -and $logDir -and (Test-Path -LiteralPath $logDir -PathType Container)) {
	# 実行ログを保存する設定(saveExecLog)のときだけ、ファイルがある
	$logFile = @(Get-ChildItem -LiteralPath $logDir -Filter 'exec_*.log' -File -ErrorAction SilentlyContinue | Sort-Object -Property LastWriteTime | Select-Object -Last 1)
	if ($logFile.Count -gt 0) { $script:supportLogLines = [String[]]@(Get-Content -LiteralPath $logFile[0].FullName -Encoding UTF8 -Tail 300 -ErrorAction SilentlyContinue) }
}
$settingContent = [String[]]@(if (Test-Path -LiteralPath (Join-Path $script:confDir 'user_setting.ps1') -PathType Leaf) { Get-Content -LiteralPath (Join-Path $script:confDir 'user_setting.ps1') -Encoding UTF8 -ErrorAction SilentlyContinue })
$support = Get-SupportReport -DiagnosisReport $report -SettingContent $settingContent -LogLine $script:supportLogLines -RootDir $script:rootDir
if ($script:outputMode -eq 'object') { return [PSCustomObject]@{ Result = $results.ToArray() ; Report = $report ; Support = $support } }

$errorCount = $results.Where({ $_.Status -eq 'Error' }).Count
$warningCount = $results.Where({ $_.Status -eq 'Warning' }).Count
Write-Output ''
if ($errorCount -gt 0) { Write-Output ($script:msg.DiagSummaryError -f $errorCount) }
elseif ($warningCount -gt 0) { Write-Output ($script:msg.DiagSummaryWarning -f $warningCount) }
else { Write-Output $script:msg.DiagSummaryOK }
Write-Output ''
Write-Output $script:msg.DiagReportGuide
Write-Output '----------------------------------------'
Write-Output $support
Write-Output '----------------------------------------'
# 同じ内容を、ファイルにも保存する(長いと、画面からは写しにくいため)
if ($logDir -and (Test-Path -LiteralPath $logDir -PathType Container)) {
	$supportFile = Join-Path $logDir 'support_report.txt'
	try {
		$support | Out-File -LiteralPath $supportFile -Encoding UTF8 -Force -ErrorAction Stop
		Write-Output ($script:msg.DiagSupportSaved -f $supportFile)
	} catch { Write-Debug ('Failed to save support report: {0}' -f $_.Exception.Message) }
}
if ($errorCount -gt 0) { exit 1 }
exit 0
