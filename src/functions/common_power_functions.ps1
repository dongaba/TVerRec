###################################################################################
#
#		共通関数スクリプト(スリープの防止と、電源を切る処理)
#
###################################################################################
<#
	.SYNOPSIS
		処理をしている間にPCが自動でスリープしないようにする関数と、PCの電源を切る関数を定義します。

	.NOTES
		このファイルはcommon_functions.ps1から読み込まれます。
		単体で読み込まず、common_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#region スリープの防止
#----------------------------------------------------------------------
# Windowsのスリープまでの時間の数え方の変更
#----------------------------------------------------------------------
function Set-WindowsSleepState {
	<#
		.SYNOPSIS
			Windowsに、このPowerShellが動いている間は自動でスリープしないように伝えるか、それを取り消します。

		.PARAMETER Prevent
			$trueなら自動のスリープを防ぎ、$falseなら元に戻します。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '自動のスリープを一時的に防ぐだけの内部関数のため')]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][Boolean]$Prevent)
	if (!('TVerRec.SleepState' -as [Type])) {
		Add-Type -Namespace TVerRec -Name SleepState -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint state);'
	}
	# ES_CONTINUOUS(0x80000000)と、ES_SYSTEM_REQUIRED(0x00000001)
	[TVerRec.SleepState]::SetThreadExecutionState($(if ($Prevent) { [UInt32]2147483649 } else { [UInt32]2147483648 })) | Out-Null
}

#----------------------------------------------------------------------
# スリープを防ぐコマンド(macOS・Linux)
#----------------------------------------------------------------------
function Get-SleepPreventionCommand {
	<#
		.SYNOPSIS
			macOS・Linuxで、このPowerShellが動いている間、自動のスリープを防ぐコマンドを返します。

		.DESCRIPTION
			どちらのコマンドも、このPowerShellが終わると、自分で終了します。

		.OUTPUTS
			[PSCustomObject]
			FilePath(実行ファイルのパス)とArguments(引数)を持つオブジェクト。使えるコマンドがなければ$null。
	#>
	[OutputType([PSCustomObject])]
	Param ()
	$name = if ($IsMacOS) { 'caffeinate' } else { 'systemd-inhibit' }
	$command = Get-Command -Name $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
	if (!$command) { return $null }
	$arguments = if ($IsMacOS) { '-i -w {0}' -f $PID }
	else { '--what=idle:sleep --who=TVerRec --why=Downloading --mode=block tail --pid={0} -f /dev/null' -f $PID }
	return [PSCustomObject]@{ FilePath = $command.Source ; Arguments = $arguments }
}

#----------------------------------------------------------------------
# スリープの防止の開始
#----------------------------------------------------------------------
function Start-SleepPrevention {
	<#
		.SYNOPSIS
			PCが自動でスリープしないようにします。すでに防いでいれば、何もしません。

		.DESCRIPTION
			Stop-SleepPreventionを呼び出すか、このPowerShellが終わるまで続きます。
			防げない環境(systemdのないLinuxなど)でも、処理は続けます。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '自動のスリープを一時的に防ぐだけのため')]
	[OutputType([Void])]
	Param ()
	# * 連続実行では、処理ごとに$script:の変数が別になるため、グローバル変数で覚える
	$current = Get-Variable -Name tverrecSleepPrevention -Scope Global -ValueOnly -ErrorAction SilentlyContinue
	if (($current -is [Diagnostics.Process]) -and $current.HasExited) { $current = $null }
	if ($current) { return }
	try {
		if ($IsWindows) { Set-WindowsSleepState -Prevent $true ; $current = 'windows' }
		else {
			$command = Get-SleepPreventionCommand
			if (!$command) { Write-Debug 'No command to prevent sleep' ; return }
			$current = Start-Process -FilePath $command.FilePath -ArgumentList $command.Arguments -RedirectStandardError '/dev/null' -PassThru -ErrorAction Stop
		}
		Set-Variable -Name tverrecSleepPrevention -Value $current -Scope Global
	} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
}

#----------------------------------------------------------------------
# スリープの防止の終了
#----------------------------------------------------------------------
function Stop-SleepPrevention {
	<#
		.SYNOPSIS
			Start-SleepPreventionで始めた、スリープの防止をやめます。始めていなければ、何もしません。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'スリープの設定を元に戻すだけのため')]
	[OutputType([Void])]
	Param ()
	$current = Get-Variable -Name tverrecSleepPrevention -Scope Global -ValueOnly -ErrorAction SilentlyContinue
	if (!$current) { return }
	try {
		if ($current -is [Diagnostics.Process]) { if (!$current.HasExited) { Stop-ProcessTree -Id $current.Id } }
		else { Set-WindowsSleepState -Prevent $false }
	} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	Set-Variable -Name tverrecSleepPrevention -Value $null -Scope Global
}
#endregion スリープの防止

#region 電源を切る処理
#----------------------------------------------------------------------
# 電源を切るコマンド
#----------------------------------------------------------------------
function Get-PowerOffCommand {
	<#
		.SYNOPSIS
			PCの電源を切るコマンドを返します。

		.DESCRIPTION
			管理者の権限を必要としない方法だけを使います。
			保存していない文書があるときは、アプリが確認の画面を出して、電源が切れないことがあります(文書を失わないように、強制的には終了しません)。

		.OUTPUTS
			[PSCustomObject]
			FilePath(実行ファイルのパス)とArguments(引数の配列)を持つオブジェクト。使えるコマンドがなければ$null。
	#>
	[OutputType([PSCustomObject])]
	Param ()
	if ($IsWindows) { $name = 'shutdown.exe' ; $arguments = @('/s', '/t', '0') }
	elseif ($IsMacOS) { $name = 'osascript' ; $arguments = @('-e', 'tell application "System Events" to shut down') }
	else { $name = 'systemctl' ; $arguments = @('poweroff') }
	$command = Get-Command -Name $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
	if (!$command) { return $null }
	return [PSCustomObject]@{ FilePath = $command.Source ; Arguments = $arguments }
}

#----------------------------------------------------------------------
# 電源を切れるかどうかの確認
#----------------------------------------------------------------------
function Test-PowerOffAvailable {
	<#
		.SYNOPSIS
			TVerRecから、PCの電源を切れるかどうかを確認します。

		.DESCRIPTION
			Linuxでは、今のユーザーが電源を切ることを許されているかどうかを、systemdに問い合わせます。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ()
	if (!(Get-PowerOffCommand)) { return $false }
	if (!$IsLinux) { return $true }
	try { return ([String](& busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager CanPowerOff 2>$null) -match '"yes"') }
	catch { return $false }
}

#----------------------------------------------------------------------
# macOSの、ほかのアプリの操作の許可の確認
#----------------------------------------------------------------------
function Request-PowerOffPermission {
	<#
		.SYNOPSIS
			macOSで、電源を切るために必要な許可(System Eventsの操作)の確認画面を、先に出しておきます。

		.DESCRIPTION
			許可は、最初の1回だけ必要です。電源を切るときに初めて確認画面が出ると、誰も答えられずに電源が切れないため、
			画面で「電源を切る」を選んだときに、何も変えない操作をして、確認画面を出します。答えは待ちません。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param ()
	if (!$IsMacOS) { return }
	try { Start-Process -FilePath 'osascript' -ArgumentList '-e', '"tell application \"System Events\" to get name"' -RedirectStandardOutput '/dev/null' -ErrorAction Stop }
	catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
}

#----------------------------------------------------------------------
# 電源を切る
#----------------------------------------------------------------------
function Invoke-ComputerPowerOff {
	<#
		.SYNOPSIS
			PCの電源を切ります。

		.OUTPUTS
			[String]
			OSに受け付けられたら空文字、失敗したら、その理由。
	#>
	[OutputType([String])]
	Param ()
	$command = Get-PowerOffCommand
	if (!$command) { return 'command not found' }
	$arguments = $command.Arguments
	try {
		$output = & $command.FilePath @arguments 2>&1
		if ($LASTEXITCODE -ne 0) { return ('{0} ({1})' -f ([String]$output).Trim(), $LASTEXITCODE) }
		return ''
	} catch { return $_.Exception.Message }
}
#endregion 電源を切る処理
