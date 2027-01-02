###################################################################################
#
#		GUI(ブラウザー版)関数スクリプト(処理の起動・監視・停止)
#
###################################################################################
<#
	.SYNOPSIS
		ブラウザーで表示するGUI(gui_web.ps1)の、ダウンロードなどの処理を起動・監視・停止するための関数を定義します。

	.DESCRIPTION
		処理ボタンで選んだスクリプトをスレッドジョブで起動し、出力を実行ログに取り込みます。
		停止するときは、処理が起動したyt-dlp・ffmpegも終了します。

	.NOTES
		このファイルは、gui_web_functions.ps1から読み込まれます。読み込んだだけでは、何も実行しません。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#----------------------------------------------------------------------
# 処理の起動
#----------------------------------------------------------------------
function Start-WebJob {
	<#
		.SYNOPSIS
			処理ボタンに対応するスクリプトを、スレッドジョブで起動します。

		.DESCRIPTION
			同時に実行する処理は1つだけです。スクリプトには、ブラウザー版GUIから起動したことを示す'web'と、
			個別ダウンロードのURL入力を受け渡すための入れ物を渡します。

		.PARAMETER Name
			処理ボタンの名前(btnLoopなど)か、ytdlUpdate(yt-dlpの更新)。

		.PARAMETER Url
			個別ダウンロードで、入力を待たずにダウンロードする番組のURL。指定すると、その番組だけをダウンロードして終わります。

		.OUTPUTS
			[String]
			起動したら'started'、知らない名前なら'unknown'、他の処理が実行中なら'busy'。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面の処理ボタンからのみ呼び出す')]
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Name, [Parameter(Mandatory = $false)][String[]]$Url = @())
	$definition = Get-WebJobDefinition
	# 処理ボタンのない、yt-dlpの更新(ダウンロードの失敗が続いたときの案内から始める)
	$definition['ytdlUpdate'] = @{ Script = 'functions/update_youtube-dl.ps1' ; Message = 'WebYtdlUpdating' }
	if (!$definition.Contains($Name)) { return 'unknown' }
	if ($script:webRunning) { return 'busy' }
	$script:webRunning = $Name
	$script:webActiveAt = [DateTime]::UtcNow
	# 画面から先に始めたときは、自動開始の予定を取り消す
	if ($Name -eq 'btnLoop') { $script:webLoopStartAt = $null }
	$script:webForceStopRequested = $false
	$script:webBridge.Pending = $false
	$script:webBridge.Finished = $false
	$script:webBridge.Queue.Clear()
	if ($Url.Count -ne 0) {
		# 続けて空の入力を渡して、1回で終わらせる
		$script:webBridge.Queue.Enqueue($Url -join "`n")
		$script:webBridge.Queue.Enqueue('')
	}
	# 電源を切るまでの待ち時間に、次の処理を始めたときは、その処理が終わってから切る
	$script:webPowerOffAt = $null
	if ($script:saveExecLog) { Remove-OldExecLog }
	if ($script:preventSleep) { Start-SleepPrevention }
	# 止めた処理が、あとから進み具合を書き込んでも混ざらないように、入れ物ごと新しくする
	$script:webProgress = New-WebProgressHolder
	$script:webProgress.StopAfterRound = $script:webPowerOff
	$script:webStatusKey = $definition[$Name].Message
	$script:webStatusKind = 'running'
	$scriptPath = Join-Path $script:scriptRoot $definition[$Name].Script
	# 引数は、実行するスクリプトのパス、URL入力の受け渡し用の入れ物、進み具合の入れ物、先に保存する番組の待ち行列
	$script:webJob = Start-ThreadJob -Name $Name -ArgumentList $scriptPath, $script:webBridge, $script:webProgress, $script:webSaveQueue -ScriptBlock {
		Set-Variable -Name guiProgress -Value $args[2] -Scope Global
		Set-Variable -Name guiSaveQueue -Value $args[3] -Scope Global
		& $args[0] 'web' $args[1]
	}
	return 'started'
}

#----------------------------------------------------------------------
# 処理の出力の取り込みと、終了した処理の片付け
#----------------------------------------------------------------------
function Update-WebJobState {
	<#
		.SYNOPSIS
			実行中の処理の出力を実行ログに取り込み、処理が終了していれば片付けて、結果を状態に反映します。

		.DESCRIPTION
			待ち受けのループから、繰り返し呼び出します。
			処理が終了したかどうかは、出力を受け取る前に確かめます。受け取った後で確かめると、
			その間に出力して終了した処理を、最後の出力を受け取らないまま片付けてしまうためです。
			終了のしかたによって、状態を、終了(completed)・強制停止(stopped)・エラーで終了(failed)に分けます。
			例外で終了した処理の、終了の理由のエラーは、終了を確かめた回にだけ実行ログに入れます(Receive-Jobが、呼び出すたびに返すため)。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '待ち受けのループからのみ呼び出す')]
	[OutputType([Void])]
	Param ()
	$job = $script:webJob
	if ($null -eq $job) { return }
	$jobState = [String]$job.State
	$isJobFinished = $jobState -in 'Completed', 'Failed', 'Stopped'
	$logLines = [System.Collections.Generic.List[String]]::new()
	foreach ($record in @(Receive-Job -Job $job *>&1)) {
		# 例外で終了した処理では、Receive-Jobが、呼び出すたびに、終了の理由(同じ例外)をエラーとして返す。
		# 実行中と確かめた直後に処理が終了した回の分は入れずに、終了を確かめた回の分だけを入れる(同じエラーを、実行ログに2回入れない)
		if (!$isJobFinished -and ($record -is [System.Management.Automation.ErrorRecord]) -and ($null -ne $job.JobStateInfo.Reason) -and [Object]::ReferenceEquals($record.Exception, $job.JobStateInfo.Reason)) { continue }
		$script:webActiveAt = [DateTime]::UtcNow
		Add-WebLog -Text ([String]$record) -Type (Get-WebLogType -Record $record)
		$logLines.Add([String]$record)
		# コンテナでは、docker logs でも見られるように、標準出力にも出す
		if ($script:webContainer) { Write-WebConsoleLog -Record $record }
	}
	if ($script:saveExecLog) { Add-ExecLog -Line $logLines }
	if (!$isJobFinished) { return }
	# 自動で始めた無限一括ダウンロードが、強制停止していないのに止まったら、少し待って始め直す
	if ($script:webKeepLoop -and ($script:webRunning -eq 'btnLoop') -and !$script:webForceStopRequested -and !$script:webPowerOff) {
		$waitSec = 60
		$script:webLoopStartAt = [DateTime]::UtcNow.AddSeconds($waitSec)
		$retryMessage = [String]$script:msg.WebGuiLoopRetry -f $waitSec
		Add-WebLog -Text $retryMessage -Type 'Warning'
		if ($script:webContainer) { Write-Warning $retryMessage }
	}
	# yt-dlpを更新できたら、ダウンロードの失敗が続いたときの案内を消す
	if (($script:webRunning -eq 'ytdlUpdate') -and ($jobState -eq 'Completed') -and !$script:webForceStopRequested) {
		Save-DownloadFailureCount -Count 0
		$script:webNotice.At = [DateTime]::MinValue
	}
	Remove-Job -Job $job -Force
	$script:webJob = $null
	$script:webRunning = ''
	$script:webBridge.Pending = $false
	if ($script:webForceStopRequested) { $script:webStatusKey = 'ProcessForceStopped' ; $script:webStatusKind = 'stopped' }
	elseif ($jobState -eq 'Failed') { $script:webStatusKey = 'WebProcessFailed' ; $script:webStatusKind = 'failed' }
	else { $script:webStatusKey = 'ProcessCompleted' ; $script:webStatusKind = 'completed' }
	# 番組を移動している途中なら、移動が終わるまで、スリープの防止を続ける
	if (!(Test-WebVideoMoving)) { Stop-SleepPrevention }
	if ($script:webPowerOff) {
		# 強制停止したときは、続けてPCを使うとみなして、電源を切らない
		if ($script:webForceStopRequested) { Set-WebPowerOff -Enabled $false | Out-Null }
		else {
			$waitSec = 60
			$script:webPowerOffAt = [DateTime]::UtcNow.AddSeconds($waitSec)
			Add-WebLog -Text ([String]$script:msg.WebPowerOffSoon -f $waitSec) -Type 'Warning'
		}
	}
	$script:webForceStopRequested = $false
	Invoke-GarbageCollection
}

#----------------------------------------------------------------------
# 無限一括ダウンロードの自動開始
#----------------------------------------------------------------------
function Get-WebStartLoopPC {
	<#
		.SYNOPSIS
			設定($script:guiStartLoop)に書かれた、起動時にループ実行を自動で始めるPCの名前を返します。

		.OUTPUTS
			[String]
			PCの名前。設定がないときと、名前ではなく$true・$falseが書かれているときは、何も返しません。
	#>
	[OutputType([String])]
	Param ()
	$value = Get-Variable -Name guiStartLoop -Scope Script -ValueOnly -ErrorAction Ignore
	if (($null -eq $value) -or ($value -is [Boolean])) { return }
	return @($value).ForEach({ ([String]$_).Split([Char[]]', ;', [StringSplitOptions]::RemoveEmptyEntries) })
}

function Test-WebStartLoop {
	<#
		.SYNOPSIS
			このPCで、起動時にループ実行を自動で始める設定になっているかどうかを返します。

		.DESCRIPTION
			設定ファイルは、複数のPCで共有することがあるので、設定に、このPCの名前が書かれているときだけ始めます。

		.OUTPUTS
			[Boolean]
			このPCの名前が書かれているときと、$true(すべてのPCで始める)のときは$true。
	#>
	[OutputType([Boolean])]
	Param ()
	if ((Get-Variable -Name guiStartLoop -Scope Script -ValueOnly -ErrorAction Ignore) -is [Boolean]) { return $script:guiStartLoop }
	return ([Environment]::MachineName -in @(Get-WebStartLoopPC))
}

function Get-WebStartLoopCheckItem {
	<#
		.SYNOPSIS
			起動時にループ実行を自動で始めるPCを、設定画面で選ぶための選択肢を返します。

		.OUTPUTS
			[Hashtable]
			このPCと、すでに設定に書かれているほかのPCの、Value(PCの名前)とText(画面に表示する名前)。
	#>
	[OutputType([Hashtable])]
	Param ()
	$thisPC = [Environment]::MachineName
	@{ Value = $thisPC ; Text = [String]$script:msg.WebStartLoopThisPC -f $thisPC }
	foreach ($name in (Get-WebStartLoopPC | Sort-Object -Unique)) { if ($name -ne $thisPC) { @{ Value = $name ; Text = $name } } }
}

function Start-WebLoopIfDue {
	<#
		.SYNOPSIS
			ループ実行を始める時刻($script:webLoopStartAt)を過ぎていて、ほかの処理が動いていなければ、始めます。

		.DESCRIPTION
			待ち受けのループから、繰り返し呼び出します。
			起動時の自動開始と、エラーで止まったあとの始め直しに使います。ほかの処理が動いている間は、終わるのを待ちます。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '待ち受けのループからのみ呼び出す')]
	[OutputType([Void])]
	Param ()
	if (($null -eq $script:webLoopStartAt) -or ([DateTime]::UtcNow -lt $script:webLoopStartAt) -or $script:webRunning) { return }
	Start-WebJob -Name 'btnLoop' | Out-Null
}

#----------------------------------------------------------------------
# 終わったらPCの電源を切る
#----------------------------------------------------------------------
function Set-WebPowerOff {
	<#
		.SYNOPSIS
			実行中の処理が終わったらPCの電源を切るかどうかを切り替えます。

		.DESCRIPTION
			保存する設定ではなく、選んだときに実行している処理にだけ有効です。
			連続実行は、1周の終わりで止めます。処理が終わってから、電源を切るまでの待ち時間の間も、取り消せます。

		.PARAMETER Enabled
			電源を切るなら$true、取り消すなら$false。

		.OUTPUTS
			[String]
			切り替えたら空文字。切り替えられないときは、画面に表示する理由。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面の切り替えと、強制停止からのみ呼び出す')]
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][Boolean]$Enabled)
	if ($Enabled) {
		if (!$script:webRunning -or $script:webForceStopRequested) { return [String]$script:msg.WebPowerOffNotRunning }
		if ($script:webContainer -or !(Test-PowerOffAvailable)) { return [String]$script:msg.WebPowerOffUnavailable }
		Request-PowerOffPermission
	}
	$script:webPowerOff = $Enabled
	$script:webPowerOffAt = $null
	$script:webProgress.StopAfterRound = $Enabled
	return ''
}

function Get-WebPowerOffSecond {
	<#
		.SYNOPSIS
			PCの電源を切るまでの残りの秒数を返します。

		.OUTPUTS
			[Int]
			残りの秒数。電源を切る予定がないときと、処理がまだ終わっていないときは$null。
	#>
	[OutputType([Int])]
	Param ()
	if ($null -eq $script:webPowerOffAt) { return $null }
	return [Int][Math]::Max(0, [Math]::Ceiling(($script:webPowerOffAt - [DateTime]::UtcNow).TotalSeconds))
}

function Invoke-WebPowerOffIfDue {
	<#
		.SYNOPSIS
			PCの電源を切る時刻($script:webPowerOffAt)を過ぎていて、処理が動いていなければ、電源を切ります。

		.DESCRIPTION
			待ち受けのループから、繰り返し呼び出します。失敗したときは、実行ログに理由を表示して、やめます。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param ()
	if (($null -eq $script:webPowerOffAt) -or ([DateTime]::UtcNow -lt $script:webPowerOffAt) -or $script:webRunning) { return }
	# 番組を移動している途中なら、終わるまで待つ
	if (Test-WebVideoMoving) { return }
	Set-WebPowerOff -Enabled $false | Out-Null
	Add-WebLog -Text ([String]$script:msg.WebPowerOffNow)
	$reason = Invoke-ComputerPowerOff
	if ($reason) { Add-WebLog -Text ([String]$script:msg.WebPowerOffFailed -f $reason) -Type 'Warning' }
}

#----------------------------------------------------------------------
# 先に保存するよう頼まれた番組のダウンロードの開始
#----------------------------------------------------------------------
function Start-WebSaveIfDue {
	<#
		.SYNOPSIS
			先に保存するよう頼まれた番組が残っていて、ほかの処理が動いていなければ、個別ダウンロードで保存し始めます。

		.DESCRIPTION
			待ち受けのループから、繰り返し呼び出します。
			ダウンロードの実行中は、その処理が、次の番組に移るときに保存します(Invoke-SaveRequest)。検証や移動などの実行中は、終わるのを待ちます。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '待ち受けのループからのみ呼び出す')]
	[OutputType([Void])]
	Param ()
	if ($script:webSaveQueue.IsEmpty) { return }
	if ($script:webRunning) {
		# 個別ダウンロードの、URLの入力待ちの間は、入力されたものとして渡す
		if (($script:webRunning -eq 'btnSingle') -and $script:webBridge.Pending -and $script:webBridge.Queue.IsEmpty) {
			$episodeID = ''
			if ($script:webSaveQueue.TryDequeue([Ref]$episodeID)) { $script:webBridge.Queue.Enqueue(('https://tver.jp/episodes/{0}' -f $episodeID)) }
		}
		return
	}
	# 空の入力を渡し、頼まれた番組だけで終わらせる
	if ((Start-WebJob -Name 'btnSingle') -eq 'started') { $script:webBridge.Queue.Enqueue('') }
}

#----------------------------------------------------------------------
# 処理の強制停止
#----------------------------------------------------------------------
function Stop-WebJob {
	<#
		.SYNOPSIS
			実行中の処理に停止を要求し、処理が起動した子プロセスを終了します。

		.DESCRIPTION
			停止は非同期で要求します(停止を待つと、子プロセスの終了を待っている間、画面の要求に応えられなくなるため)。
			停止した処理は、Update-WebJobStateが片付けます。

		.OUTPUTS
			[Boolean]
			停止を要求したら$true、実行中の処理がなければ$false。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面の強制停止ボタンと、終了処理からのみ呼び出す')]
	[OutputType([Boolean])]
	Param ()
	if ($null -eq $script:webJob) { return $false }
	# 止めたのに、頼まれた番組のダウンロードがすぐに始まらないように、予定も取り消す
	$script:webSaveQueue.Clear()
	$script:webForceStopRequested = $true
	$script:webStatusKey = 'ProcessForceStopped'
	$script:webStatusKind = 'stopped'
	try { $script:webJob.StopJobAsync() } catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	Stop-WebJobChildProcess
	return $true
}

#----------------------------------------------------------------------
# プロセスのコマンドラインの取得
#----------------------------------------------------------------------
function Get-WebProcessCommandLine {
	<#
		.SYNOPSIS
			プロセスのコマンドライン(実行ファイルと引数)を、プロセスIDごとに返します。

		.DESCRIPTION
			Linuxでは/procから、macOSではpsコマンドから取得します(PowerShellのCommandLineプロパティは、macOSでは使えないため)。
			引数は、空白でつないだ1行にします。取得できなかったプロセス(すでに終了したプロセスなど)は、結果に含めません。

		.PARAMETER Id
			調べるプロセスのID。

		.OUTPUTS
			[Hashtable]
			キーがプロセスID([Int])、値がコマンドライン([String])。
	#>
	[OutputType([Hashtable])]
	Param ([Parameter(Mandatory = $false)][AllowEmptyCollection()][Int[]]$Id = @())
	$commandLines = @{}
	if ($Id.Count -eq 0) { return $commandLines }
	if ($IsLinux) {
		foreach ($processId in $Id) {
			# 引数は、NULL文字で区切られている
			try { $commandLine = ([System.IO.File]::ReadAllText(('/proc/{0}/cmdline' -f $processId))).Replace([String][Char]0, ' ').Trim() }
			catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) ; continue }
			if ($commandLine) { $commandLines[$processId] = $commandLine }
		}
	} elseif ($IsMacOS) {
		# -ww は、長いコマンドラインを途中で切らないための指定。「項目名=」は、見出しの行を出さないための指定
		try { $psLines = @(& '/bin/ps' -ww -o 'pid=' -o 'args=' -p ($Id -join ',') 2>$null) }
		catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) ; $psLines = @() }
		foreach ($psLine in $psLines) {
			if ([String]$psLine -match '^\s*(\d+)\s+(.*)$') { $commandLines[[Int]$Matches[1]] = $Matches[2].Trim() }
		}
	}
	return $commandLines
}

#----------------------------------------------------------------------
# コマンドラインが、ツール(youtube-dl・ffmpeg・ffprobe)のものかどうかの判定
#----------------------------------------------------------------------
function Test-WebToolCommandLine {
	<#
		.SYNOPSIS
			コマンドラインに、ツールのパスが1つの引数として含まれているかどうかを返します。

		.DESCRIPTION
			スクリプト形式のツールは、コマンドラインが「インタープリター ツールのパス 引数...」の形になります。
			ツールのパスで始まるだけ・終わるだけの別のパス(「<ツールのパス>-downloads」など)は、ツールとみなしません。

		.PARAMETER CommandLine
			調べるコマンドライン(引数を空白でつないだ1行)。

		.PARAMETER ToolPath
			ツールのパス。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$CommandLine = '',
		[Parameter(Mandatory = $false)][AllowEmptyCollection()][AllowNull()][String[]]$ToolPath = @()
	)
	if (!$CommandLine) { return $false }
	foreach ($path in @($ToolPath)) {
		if (!$path) { continue }
		if ($CommandLine -match ('(^|\s)' + [Regex]::Escape($path) + '(\s|$)')) { return $true }
	}
	return $false
}

#----------------------------------------------------------------------
# 処理が起動した子プロセスの強制終了
#----------------------------------------------------------------------
function Stop-WebJobChildProcess {
	<#
		.SYNOPSIS
			GUIのプロセスから起動されたyoutube-dl・ffmpeg・ffprobe・pwshを、プロセスツリーごと強制終了します。

		.DESCRIPTION
			処理が起動した子プロセスは、処理を停止しても終了せず、終了を待っている処理の停止も妨げるため、あわせて終了させます。
			ユーザーが開いたエディタやブラウザーなどを巻き込まないよう、対象は上記の実行ファイルに限ります。

			対象は、プロセスの名前に加えて、コマンドラインでも見分けます。
			macOS・Linuxで、Pythonを内蔵していないyt-dlpを使うと、プロセスの名前がインタープリターの名前(macOSでは「Python」)になり、
			名前だけでは見つけられないためです(見つけられないと、強制停止しても、ダウンロードが裏で続きます)。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面の強制停止ボタンと、終了処理からのみ呼び出す')]
	[OutputType([Void])]
	Param ()
	$toolPaths = @($script:ytdlPath, $script:ffmpegPath, $script:ffprobePath)
	$targetNames = $toolPaths.ForEach({ [System.IO.Path]::GetFileNameWithoutExtension($_) }) + @('pwsh')
	# このGUIのプロセスの、直接の子プロセス
	# * 親プロセスがすでに終了しているプロセスや、親プロセスを調べられないプロセスは、Parentが$nullになり、StrictModeでは$null.Idが例外になるため、先に$nullを除く
	$childProcesses = @(@(Get-Process -ErrorAction SilentlyContinue).Where({ $parentProcess = $_.Parent ; ($null -ne $parentProcess) -and ($parentProcess.Id -eq $PID) }))
	# 名前で見分けられなかった子プロセスは、コマンドラインにツールのパスが含まれるかどうかで見分ける
	$unnamedProcessIds = [Int[]]@($childProcesses.Where({ $_.Name -notin $targetNames }).ForEach({ $_.Id }))
	$commandLines = if ($unnamedProcessIds.Count -gt 0) { Get-WebProcessCommandLine -Id $unnamedProcessIds } else { @{} }
	$ytdlName = [System.IO.Path]::GetFileNameWithoutExtension($script:ytdlPath)
	$ytdlIds = [System.Collections.Generic.List[Int]]::new()
	$otherIds = [System.Collections.Generic.List[Int]]::new()
	foreach ($childProcess in $childProcesses) {
		$isTarget = ($childProcess.Name -in $targetNames) -or
		($commandLines.ContainsKey($childProcess.Id) -and (Test-WebToolCommandLine -CommandLine $commandLines[$childProcess.Id] -ToolPath $toolPaths))
		if (!$isTarget) { continue }
		# macOS・Linuxのyt-dlpは、強制終了すると一時ファイルが残るので、ほかのプロセスを止めた後に、片付けさせてから終わらせる
		if (!$IsWindows -and (($childProcess.Name -eq $ytdlName) -or
				($commandLines.ContainsKey($childProcess.Id) -and (Test-WebToolCommandLine -CommandLine $commandLines[$childProcess.Id] -ToolPath @($script:ytdlPath))))) { $ytdlIds.Add($childProcess.Id) ; continue }
		# * macOSでは、子を持つプロセスにKill($true)を使うと、処理が戻らなくなることがある
		if (!$IsWindows) { $otherIds.Add($childProcess.Id) ; continue }
		try { $childProcess.Kill($true) }	# 孫プロセス(youtube-dlが起動したffmpegなど)もまとめて終了
		catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	}
	if ($otherIds.Count -gt 0) { Stop-ProcessTree -Id $otherIds.ToArray() }
	if ($ytdlIds.Count -gt 0) { Stop-ProcessTree -Id $ytdlIds.ToArray() }
}
