###################################################################################
#
#		共通関数スクリプト(実行ログのファイルへの保存)
#
###################################################################################
<#
	.SYNOPSIS
		実行ログを、日付ごとのファイルに保存するための関数を定義します。

	.DESCRIPTION
		saveExecLogを有効にしたときに、logフォルダの「exec_PC名_日付.log」に保存します。
		コンソールで実行したときは、画面に表示したものをPowerShellの機能(Start-Transcript)で保存します。
		ブラウザー版GUIから実行したときは、画面の実行ログに表示するものを、時刻を付けて保存します。

	.NOTES
		このファイルはcommon_functions.ps1から読み込まれます。
		単体で読み込まず、common_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#region 実行ログの保存
#----------------------------------------------------------------------
# 実行ログのファイルのパス
#----------------------------------------------------------------------
function Get-ExecLogPath {
	<#
		.SYNOPSIS
			今日の実行ログを保存するファイルのパスを返します。

		.DESCRIPTION
			複数のPCで同じフォルダを使っても混ざらないように、ファイル名にPCの名前を入れます。

		.PARAMETER Suffix
			ファイル名の最後に付ける文字列。ほかの処理が同じファイルを使っているときに指定します。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $false)][String]$Suffix = '')
	$machineName = [Environment]::MachineName -replace '[^\p{L}\p{N}._-]', '_'
	return (Join-Path $script:logDir ('exec_{0}_{1}{2}.log' -f $machineName, [DateTime]::Now.ToString('yyyyMMdd', [CultureInfo]::InvariantCulture), $Suffix))
}

#----------------------------------------------------------------------
# 実行ログのファイルを使っている目印の名前
#----------------------------------------------------------------------
function Get-ExecLogMutexName {
	<#
		.SYNOPSIS
			実行ログのファイルを、このPCのほかの処理が使っているかどうかを調べるための、目印(名前付きミューテックス)の名前を返します。

		.DESCRIPTION
			macOS・Linuxでは、2つの処理が同じファイルに同時に保存してもエラーにならず、内容が壊れるため、目印で見分けます。

		.PARAMETER Path
			実行ログのファイルのパス。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	$sha = [Security.Cryptography.SHA256]::Create()
	try { $hash = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes([IO.Path]::GetFullPath($Path))) }
	finally { $sha.Dispose() }
	return ('Global\TVerRec_log_{0}' -f [BitConverter]::ToString($hash, 0, 12).Replace('-', ''))
}

#----------------------------------------------------------------------
# 古い実行ログのファイルの削除
#----------------------------------------------------------------------
function Remove-OldExecLog {
	<#
		.SYNOPSIS
			execLogRetentionDaysで指定した日数より古い、実行ログのファイルを削除します。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '設定で決めた日数を過ぎたログだけを削除する内部関数のため')]
	[OutputType([Void])]
	Param ()
	if ([Int]$script:execLogRetentionDays -le 0) { return }
	$limit = [DateTime]::Now.AddDays(-[Int]$script:execLogRetentionDays)
	foreach ($file in @(Get-ChildItem -LiteralPath $script:logDir -Filter 'exec_*.log' -File -ErrorAction SilentlyContinue)) {
		if (($file.Name -match '^exec_.+_\d{8}(_\d+)?\.log$') -and ($file.LastWriteTime -lt $limit)) { Remove-Item -LiteralPath $file.FullName -Force -ErrorAction SilentlyContinue }
	}
}

#----------------------------------------------------------------------
# コンソールで実行したときの、実行ログの保存の開始
#----------------------------------------------------------------------
function Start-ExecLog {
	<#
		.SYNOPSIS
			これから画面に表示するものを、実行ログのファイルにも保存します。

		.DESCRIPTION
			連続実行では、1つの処理を始めるたびに呼び出されます。保存を始めていれば何もせず、日付が変わっていればファイルを切り替えます。
			ほかの処理が同じファイルを使っているときは、プロセスIDを付けた別のファイルに保存します。
			保存できなくても、処理は続けます。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '処理の始めにだけ呼び出す内部関数のため')]
	[OutputType([Void])]
	Param ()
	# * 連続実行では、処理ごとに$script:の変数が別になるため、グローバル変数で覚える
	$logPath = Get-ExecLogPath
	$current = Get-Variable -Name tverrecExecLog -Scope Global -ValueOnly -ErrorAction SilentlyContinue
	if ($current -and ($current.Path -eq $logPath)) { return }
	if ($current) {
		try { Stop-Transcript | Out-Null } catch { Write-Debug $_.Exception.Message }
		$current.Mutex.Dispose()
	}
	Remove-OldExecLog
	$isNew = $false
	try {
		# 目印は、この処理が終わるまで持っておく
		$mutex = [Threading.Mutex]::new($false, (Get-ExecLogMutexName -Path $logPath), [Ref]$isNew)
		$path = if ($isNew) { $logPath } else { Get-ExecLogPath -Suffix ('_{0}' -f $PID) }
		# * Start-Transcriptは、書き込めないファイルを指定しても、エラーにならないことがあるため、先に書き込めるか確かめる
		[IO.File]::AppendAllText($path, '')
		Start-Transcript -LiteralPath $path -Append -UseMinimalHeader -ErrorAction Stop | Out-Null
		Set-Variable -Name tverrecExecLog -Value @{ Path = $logPath ; Mutex = $mutex } -Scope Global
	} catch {
		Write-Debug $_.Exception.Message
		Write-Warning ($script:msg.ExecLogSaveFailed -f $logPath)
	}
}

#----------------------------------------------------------------------
# ブラウザー版GUIの実行ログの保存
#----------------------------------------------------------------------
function Add-ExecLog {
	<#
		.SYNOPSIS
			実行ログの行を、時刻を付けてファイルに追記します。

		.PARAMETER Line
			追記する行。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][AllowEmptyString()][String[]]$Line)
	if ($Line.Count -eq 0) { return }
	$time = [DateTime]::Now.ToString('HH:mm:ss', [CultureInfo]::InvariantCulture)
	$text = $Line.ForEach({ '{0} {1}{2}' -f $time, $_, [Environment]::NewLine }) -join ''
	try {
		$path = Get-ExecLogPath
		$mutex = $null
		# 同じPCのコンソールで実行している処理が使っていれば、別のファイルに保存する
		if ([Threading.Mutex]::TryOpenExisting((Get-ExecLogMutexName -Path $path), [Ref]$mutex)) {
			$mutex.Dispose()
			$path = Get-ExecLogPath -Suffix ('_{0}' -f $PID)
		}
		[IO.File]::AppendAllText($path, $text)
	} catch { Write-Debug $_.Exception.Message }
}
#endregion 実行ログの保存
