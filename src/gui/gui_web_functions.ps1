###################################################################################
#
#		GUI(ブラウザー版)関数スクリプト
#
###################################################################################
<#
	.SYNOPSIS
		ブラウザーで表示するGUI(gui_web.ps1)の関数を定義します。

	.DESCRIPTION
		ブラウザー版のGUIは、このPCの中だけで待ち受ける小さなWebサーバー(System.Net.HttpListener)と、
		ブラウザーで表示する画面(resources/web)でできています。
		このファイルには、サーバー側の処理を、次のまとまりで定義しています。

		1. 定義(処理ボタンと、設定画面の項目)
		2. 状態と実行ログ
		3. 処理(スレッドジョブ)の起動・監視・停止
		4. 要求と応答(アクセスの確認、HttpListenerとの受け渡し)
		5. 画面に返す内容(初期表示、状態、設定、ファイル、フォルダ)
		6. 要求の振り分け
		7. 待ち受け

		要求の振り分け(Invoke-WebRequestHandler)は、HttpListenerに依存しない要求のオブジェクトを受け取り、
		応答のオブジェクトを返します。待ち受けを開始しなくても、テストできます。

	.NOTES
		このファイルは、gui_web.ps1から読み込まれます。読み込んだだけでは、何も実行しません。
		initialize.ps1と、user_setting_functions.ps1を、先に読み込んでおく必要があります。
		追加のモジュールは使いません(PowerShellに含まれるHttpListenerとThreadJobだけで動きます)。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 定義

#----------------------------------------------------------------------
# 処理ボタンと、実行するスクリプト・表示するメッセージの対応
#----------------------------------------------------------------------
function Get-WebJobDefinition {
	<#
		.SYNOPSIS
			処理ボタンの名前ごとに、実行するスクリプトと、実行中に表示するメッセージのキーを返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			キーがボタンの名前、値がScript(srcからの相対パス)とMessage(messages.jsonのキー)を持つハッシュテーブル。

		.NOTES
			WPF版(gui_main.ps1)と同じ対応です。メッセージのキーは、ProcessBulkDownloadが個別ダウンロード、
			ProcessSingleDownloadが一括ダウンロードの文言になっています。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	return [Ordered]@{
		btnLoop     = @{ Script = 'loop.ps1' ; Message = 'ProcessLoop' }
		btnSingle   = @{ Script = 'download_single.ps1' ; Message = 'ProcessBulkDownload' }
		btnBulk     = @{ Script = 'download_bulk.ps1' ; Message = 'ProcessSingleDownload' }
		btnListGen  = @{ Script = 'generate_list.ps1' ; Message = 'ProcessListGenerate' }
		btnList     = @{ Script = 'download_list.ps1' ; Message = 'ProcessListDownload' }
		btnDelete   = @{ Script = 'delete_trash.ps1' ; Message = 'ProcessDelete' }
		btnValidate = @{ Script = 'validate_video.ps1' ; Message = 'ProcessValidate' }
		btnMove     = @{ Script = 'move_video.ps1' ; Message = 'ProcessMove' }
	}
}

#----------------------------------------------------------------------
# 設定画面の項目・選択肢・入力例の定義
#----------------------------------------------------------------------
function Get-WebSettingDefinition {
	<#
		.SYNOPSIS
			設定画面で扱う項目の名前、選択肢、入力例のボタン、フォルダを選ぶ項目、曜日の一覧を返します。

		.OUTPUTS
			[Hashtable]
			Attributes(項目の名前。user_setting.ps1に書き出す順)、Options(選択肢を持つ項目と、その選択肢)、
			Presets(入力例のボタンを持つ項目と、ボタンのラベルのキー・入力する値)、
			FolderItems(フォルダを選ぶボタンを付ける項目)、SecretItems(値を伏せて表示する項目)、Days(動作停止スケジュールの曜日)、
			LegacyOnly(これまでのGUIだけが使う項目。ブラウザー版の設定画面には出さず、設定ファイルの行は残す)。

		.NOTES
			WPF版の設定画面(gui_setting.ps1)と同じ内容です。項目の並び・見出し・説明は、WPF版のXAMLから読み取るので、
			ここには持ちません。WPF版とずれていないことは、テスト(gui_web_functions.Tests.ps1)で確かめています。
			設定項目を増やすときは、gui_setting.ps1とあわせて、ここにも追加してください。
	#>
	[OutputType([Hashtable])]
	Param ()
	return @{
		Attributes  = @(
			'downloadBaseDir', 'downloadWorkDir', 'saveBaseDir', 'parallelDownloadFileNum', 'parallelDownloadNumPerFile', 'ytdlTimeoutSec',
			'minDownloadWorkDirCapacity', 'minDownloadBaseDirCapacity', 'loopCycle', 'myPlatformUID', 'myPlatformToken', 'myMemberSID',
			'enableMultithread', 'multithreadNum', 'disableToastNotification', 'guiRefreshIntervalMs', 'rateLimit', 'timeoutSec',
			'guiMaxExecLogLines', 'histRetentionPeriod', 'sortVideoBySeries', 'sortVideoByMedia', 'addSeriesName', 'addSeasonName',
			'addBroadcastDate', 'addEpisodeNumber', 'removeSpecialNote', 'preferredYoutubedl', 'disableUpdateYoutubedl', 'disableUpdateFfmpeg',
			'disableCheckPowerShellUpdate', 'forceSoftwareDecodeFlag', 'simplifiedValidation', 'disableValidation', 'sitemapParseEpisodeOnly',
			'downloadWhenEpisodeIdChanged', 'detailedProgress', 'embedSubtitle', 'embedMetatag', 'embedThumbnail', 'redownloadWhenSubtitleAdded',
			'windowShowStyle', 'ffmpegDecodeOption', 'ytdlOption', 'ytdlNonTVerFileName', 'forceSingleDownload', 'extractDescTextToList',
			'listGenHistoryCheck', 'skipEndedEpisodeInList', 'updateChannel', 'videoContainerFormat', 'cleanupDownloadBaseDir', 'cleanupSaveBaseDir', 'emptyDownloadBaseDir',
			'deleteUnrenamedFile', 'moveConflictAction', 'deleteSubtitleLessOnMove', 'ytdlHttpHeader', 'ytdlBaseArgs', 'nonTVerYtdlBaseArgs',
			'proxyUrl', 'ytdlRandomIp', 'scheduleStop', 'preferredLanguage'
		)
		# ここに無い選択式の項目は、「する」「しない」から選ぶ
		Options     = @{
			updateChannel        = @('release', 'prerelease', 'master', 'beta', 'dev')
			videoContainerFormat = @('mp4', 'ts')
			moveConflictAction   = @('Overwrite', 'Skip', 'Rename')
			windowShowStyle      = @('Minimized', 'Hidden', 'Normal', 'Maximized')
			preferredYoutubedl   = @('yt-dlp', 'yt-dlp-nightly')
			preferredLanguage    = @('日本語', 'English')
		}
		Presets     = @{
			ffmpegDecodeOption = @(
				@{ Label = 'btnFfmpegDecodeOptionClear' ; Value = '' }
				@{ Label = 'btnFfmpegDecodeOptionQsv' ; Value = '-hwaccel qsv -c:v h264_qsv' }
				@{ Label = 'btnFfmpegDecodeOptionD3d11' ; Value = '-hwaccel d3d11va -hwaccel_output_format d3d11' }
				@{ Label = 'btnFfmpegDecodeOptionD3d9' ; Value = '-hwaccel dxva2 -hwaccel_output_format dxva2_vld' }
				@{ Label = 'btnFfmpegDecodeOptionCuda' ; Value = '-hwaccel cuda -hwaccel_output_format cuda' }
				@{ Label = 'btnFfmpegDecodeOptionVTB' ; Value = '-hwaccel videotoolbox' }
				@{ Label = 'btnFfmpegDecodeOptionPi4' ; Value = '-c:v h264_v4l2m2m -num_output_buffers 32 -num_capture_buffers 32' }
				@{ Label = 'btnFfmpegDecodeOptionPi3' ; Value = '-c:v h264_omx' }
			)
			ytdlOption         = @(
				@{ Label = 'btnYtdlOptionClear' ; Value = '' }
				@{ Label = 'btnYtdlOption1080' ; Value = '-f "bv[height<=1080]+ba/b[height<=1080]"' }
				@{ Label = 'btnYtdlOption720' ; Value = '-f "bv[height<=720]+ba/b[height<=720]"' }
				@{ Label = 'btnYtdlOption480' ; Value = '-f "bv[height<=480]+ba/b[height<=480]"' }
				@{ Label = 'btnYtdlOption360' ; Value = '-f "bv[height<=360]+ba/b[height<=360]"' }
			)
		}
		FolderItems = @('downloadBaseDir', 'downloadWorkDir', 'saveBaseDir')
		SecretItems = @('myPlatformUID', 'myPlatformToken', 'myMemberSID')
		Days        = @('Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun')
		# GUIの更新間隔は、これまでのGUI(gui_main.ps1)の画面の更新にだけ使う。ブラウザー版は、決まった間隔で動く
		LegacyOnly  = @('guiRefreshIntervalMs')
	}
}

#endregion 定義

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 状態と実行ログ

#----------------------------------------------------------------------
# 状態の初期化
#----------------------------------------------------------------------
function Initialize-WebGuiState {
	<#
		.SYNOPSIS
			ブラウザー版GUIが使う変数($script:web～)を初期化します。

		.DESCRIPTION
			起動ごとに変わる合言葉、実行ログ、実行中の処理、個別ダウンロードのURL入力の受け渡し用の入れ物などを用意します。
			gui_web.ps1が、他の関数を呼ぶ前に、1回だけ呼び出します。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param ()
	$script:webDir = Convert-Path (Join-Path $script:scriptRoot '../resources/web')
	$script:webUserSettingFile = Join-Path $script:confDir 'user_setting.ps1'
	# 合言葉。起動時に表示するURLに付け、ブラウザーではCookieで持つ
	$script:webToken = New-WebToken
	$script:webCookieName = 'tverrec_token'
	$script:webAllowedHosts = @()
	$script:webAllowedOrigins = @()
	$script:webLog = [System.Collections.Generic.List[Object]]::new()
	$script:webLogSeq = 0
	$script:webLogGeneration = 0
	$script:webStatusKey = ''
	$script:webStatusKind = 'idle'
	$script:webRunning = ''
	$script:webJob = $null
	$script:webForceStopRequested = $false
	$script:webExitRequested = $false
	$script:webContextTask = $null
	$script:webLanguage = ''
	$script:webDiagnosisJob = $null
	$script:webDiagnosis = $null
	$script:webTrial = $null
	# 無限一括ダウンロードを自動で始めるとき(gui_web.ps1の-StartLoop、-Container)に使う。KeepLoopは、エラーで止まっても始め直すかどうか、LoopStartAtは、次に始める時刻(予定がなければ$null)
	$script:webKeepLoop = $false
	$script:webLoopStartAt = $null
	# コンテナの中で動いているかどうか(gui_web.ps1の-Container)
	$script:webContainer = $false
	# 番組を見る画面(gui_web_video_functions.ps1)。Videosは見つけた番組、VideoScanは番組を探している処理、StreamPumpは番組を送る処理
	$script:webVideoIndex = $null
	$script:webWatch = @{}
	$script:webWatchStamp = ''
	$script:webVideoRoots = @()
	$script:webVideoScan = $null
	$script:webVideoDetail = @{ Version = '' ; Known = [System.Collections.Concurrent.ConcurrentDictionary[String, Object]]::new() ; Found = @{} ; Shared = @{ Checked = 0 ; IsDone = $false ; Stop = $false } ; Background = $null }
	$script:webStreamPump = $null
	$script:webStreamShared = $null
	# ほかの端末から開くとき(gui_web_remote_functions.ps1)。Gateは、中継を通った要求かどうかを見分ける合図
	$script:webRemoteHosts = @()
	$script:webRemoteToken = ''
	$script:webRemoteGate = ''
	$script:webRemoteCookieName = 'tverrec_remote'
	$script:webRemoteRelay = $null
	$script:webRemoteShared = $null
	# 個別ダウンロードのURL入力を、処理(スレッドジョブ)と画面の間で受け渡すための入れ物(同じプロセスの中で共有する)
	$script:webBridge = [Hashtable]::Synchronized(@{
			Pending = $false
			Queue   = [System.Collections.Concurrent.ConcurrentQueue[String]]::new()
		})
}

#----------------------------------------------------------------------
# 合言葉の作成
#----------------------------------------------------------------------
function New-WebToken {
	<#
		.SYNOPSIS
			合言葉に使う、256ビットの乱数(16進数で64文字)を返します。

		.OUTPUTS
			[String]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '文字列を作るだけで、システムの状態は変更しない')]
	[OutputType([String])]
	Param ()
	$tokenBytes = [Byte[]]::new(32)
	$randomGenerator = [System.Security.Cryptography.RandomNumberGenerator]::Create()
	try { $randomGenerator.GetBytes($tokenBytes) } finally { $randomGenerator.Dispose() }
	return (-join $tokenBytes.ForEach({ $_.ToString('x2') }))
}

#----------------------------------------------------------------------
# 表示する言語の選び直し
#----------------------------------------------------------------------
function Update-WebLanguage {
	<#
		.SYNOPSIS
			設定(preferredLanguage)とOSの言語から、表示する言語を選び、メッセージ($script:msg)を切り替えます。

		.DESCRIPTION
			initialize.ps1と同じ決め方です。設定があればその言語、なければOSの言語を使い、
			メッセージファイルに無い言語のときは英語にします。設定を保存したあとに呼び出すと、再起動しなくても言語が切り替わります。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '表示に使うメッセージを選び直すだけで、システムの状態は変更しない')]
	[OutputType([Void])]
	Param ()
	$languages = @($script:langFile.PSObject.Properties.Name)
	$language = if ((Test-Path Variable:Script:preferredLanguage) -and $script:preferredLanguage) { [String]$script:preferredLanguage } else { [String]$script:uiCulture }
	if ($language -notin $languages) { $language = 'en-US' }
	$script:webLanguage = $language
	$script:msg = $script:langFile.$language
}

#----------------------------------------------------------------------
# 実行ログへの追加
#----------------------------------------------------------------------
function Add-WebLog {
	<#
		.SYNOPSIS
			実行ログに1件追加します。最大行数(guiMaxExecLogLines)を超えた分は、古いものから捨てます。

		.PARAMETER Text
			追加する内容。

		.PARAMETER Type
			出力の種類(Output、Error、Warning、Verbose、Debug、Information)。画面での色分けに使います。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Text = '',
		[Parameter(Mandatory = $false)][String]$Type = 'Output'
	)
	# 通し番号(s)は、画面が「どこまで受け取ったか」を伝えるのに使う
	$script:webLogSeq++
	$script:webLog.Add([PSCustomObject]@{ s = $script:webLogSeq ; t = $Type ; m = $Text })
	$limit = if ((Test-Path Variable:Script:guiMaxExecLogLines) -and ([Int]$script:guiMaxExecLogLines -gt 0)) { [Int]$script:guiMaxExecLogLines } else { 0 }
	if (($limit -gt 0) -and ($script:webLog.Count -gt $limit)) { $script:webLog.RemoveRange(0, $script:webLog.Count - $limit) }
}

#----------------------------------------------------------------------
# 実行ログの消去
#----------------------------------------------------------------------
function Clear-WebLog {
	<#
		.SYNOPSIS
			実行ログを空にします。画面にも消去が伝わるよう、ログの世代を1つ進めます。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param ()
	$script:webLog.Clear()
	$script:webLogGeneration++
}

#----------------------------------------------------------------------
# 処理の出力の種類の判定
#----------------------------------------------------------------------
function Get-WebLogType {
	<#
		.SYNOPSIS
			処理(スレッドジョブ)から受け取った出力の種類を、オブジェクトの型から判定します。

		.PARAMETER Record
			Receive-Jobで受け取った出力。

		.OUTPUTS
			[String]
			Error、Warning、Verbose、Debug、Informationのいずれか。どれでもなければOutput。
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowNull()]$Record)
	if ($Record -is [System.Management.Automation.ErrorRecord]) { return 'Error' }
	if ($Record -is [System.Management.Automation.WarningRecord]) { return 'Warning' }
	if ($Record -is [System.Management.Automation.VerboseRecord]) { return 'Verbose' }
	if ($Record -is [System.Management.Automation.DebugRecord]) { return 'Debug' }
	if ($Record -is [System.Management.Automation.InformationRecord]) { return 'Information' }
	return 'Output'
}

#----------------------------------------------------------------------
# 処理の出力を、標準出力にも出す
#----------------------------------------------------------------------
function Write-WebConsoleLog {
	<#
		.SYNOPSIS
			処理(スレッドジョブ)から受け取った出力を、コンソールで直接実行したときと同じように、コンソールに表示します。

		.PARAMETER Record
			Receive-Jobで受け取った出力。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'コンソールに表示するための関数')]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][AllowNull()]$Record)
	switch (Get-WebLogType -Record $Record) {
		'Warning' { Write-Warning ([String]$Record) -WarningAction Continue }
		'Error' { [Console]::Out.WriteLine(($Record | Out-String).TrimEnd()) }
		'Verbose' { [Console]::Out.WriteLine(('VERBOSE: {0}' -f $Record)) }
		'Debug' { [Console]::Out.WriteLine(('DEBUG: {0}' -f $Record)) }
		'Information' {
			# Write-Hostの出力は、文字の色と、改行の有無を引き継ぐ。Write-Informationの出力は、詳細な進捗を表示する設定のときだけ表示する
			if ($Record.MessageData -is [System.Management.Automation.HostInformationMessage]) {
				$hostParameter = @{ Object = $Record.MessageData.Message ; NoNewline = [Boolean]$Record.MessageData.NoNewLine }
				foreach ($name in 'ForegroundColor', 'BackgroundColor') { if ($null -ne $Record.MessageData.$name) { $hostParameter[$name] = $Record.MessageData.$name } }
				Write-Host @hostParameter
			} elseif ($InformationPreference -eq 'Continue') { [Console]::Out.WriteLine([String]$Record) }
		}
		default { [Console]::Out.WriteLine([String]$Record) }
	}
}

#endregion 状態と実行ログ

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 処理の起動・監視・停止

#----------------------------------------------------------------------
# 処理の起動
#----------------------------------------------------------------------
function Start-WebJob {
	<#
		.SYNOPSIS
			処理ボタンに対応するスクリプトを、スレッドジョブで起動します。

		.DESCRIPTION
			WPF版と同じく、同時に実行する処理は1つだけです。スクリプトには、ブラウザー版GUIから起動したことを示す'web'と、
			個別ダウンロードのURL入力を受け渡すための入れ物を渡します。

		.PARAMETER Name
			処理ボタンの名前(btnLoopなど)。

		.OUTPUTS
			[String]
			起動したら'started'、知らない名前なら'unknown'、他の処理が実行中なら'busy'。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面の処理ボタンからのみ呼び出す')]
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Name)
	$definition = Get-WebJobDefinition
	if (!$definition.Contains($Name)) { return 'unknown' }
	if ($script:webRunning) { return 'busy' }
	$script:webRunning = $Name
	# 画面から先に始めたときは、自動開始の予定を取り消す
	if ($Name -eq 'btnLoop') { $script:webLoopStartAt = $null }
	$script:webForceStopRequested = $false
	$script:webBridge.Pending = $false
	$script:webBridge.Queue.Clear()
	$script:webStatusKey = $definition[$Name].Message
	$script:webStatusKind = 'running'
	$scriptPath = Join-Path $script:scriptRoot $definition[$Name].Script
	# 引数は、実行するスクリプトのパスと、URL入力の受け渡し用の入れ物
	$script:webJob = Start-ThreadJob -Name $Name -ArgumentList $scriptPath, $script:webBridge -ScriptBlock { & $args[0] 'web' $args[1] }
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
	foreach ($record in @(Receive-Job -Job $job *>&1)) {
		# 例外で終了した処理では、Receive-Jobが、呼び出すたびに、終了の理由(同じ例外)をエラーとして返す。
		# 実行中と確かめた直後に処理が終了した回の分は入れずに、終了を確かめた回の分だけを入れる(同じエラーを、実行ログに2回入れない)
		if (!$isJobFinished -and ($record -is [System.Management.Automation.ErrorRecord]) -and ($null -ne $job.JobStateInfo.Reason) -and [Object]::ReferenceEquals($record.Exception, $job.JobStateInfo.Reason)) { continue }
		Add-WebLog -Text ([String]$record) -Type (Get-WebLogType -Record $record)
		# コンテナでは、docker logs でも見られるように、標準出力にも出す
		if ($script:webContainer) { Write-WebConsoleLog -Record $record }
	}
	if (!$isJobFinished) { return }
	# 自動で始めた無限一括ダウンロードが、強制停止していないのに止まったら、少し待って始め直す
	if ($script:webKeepLoop -and ($script:webRunning -eq 'btnLoop') -and !$script:webForceStopRequested) {
		$waitSec = 60
		$script:webLoopStartAt = [DateTime]::UtcNow.AddSeconds($waitSec)
		$retryMessage = [String]$script:msg.WebGuiLoopRetry -f $waitSec
		Add-WebLog -Text $retryMessage -Type 'Warning'
		if ($script:webContainer) { Write-Warning $retryMessage }
	}
	Remove-Job -Job $job -Force
	$script:webJob = $null
	$script:webRunning = ''
	$script:webBridge.Pending = $false
	if ($script:webForceStopRequested) { $script:webStatusKey = 'ProcessForceStopped' ; $script:webStatusKind = 'stopped' }
	elseif ($jobState -eq 'Failed') { $script:webStatusKey = 'WebProcessFailed' ; $script:webStatusKind = 'failed' }
	else { $script:webStatusKey = 'ProcessCompleted' ; $script:webStatusKind = 'completed' }
	$script:webForceStopRequested = $false
	Invoke-GarbageCollection
}

#----------------------------------------------------------------------
# 無限一括ダウンロードの自動開始
#----------------------------------------------------------------------
function Start-WebLoopIfDue {
	<#
		.SYNOPSIS
			無限一括ダウンロードを始める時刻($script:webLoopStartAt)を過ぎていて、ほかの処理が動いていなければ、始めます。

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
# 処理の強制停止
#----------------------------------------------------------------------
function Stop-WebJob {
	<#
		.SYNOPSIS
			実行中の処理に停止を要求し、処理が起動した子プロセスを終了します。

		.DESCRIPTION
			WPF版と同じく、停止は非同期で要求します(停止を待つと、子プロセスの終了を待っている間、画面の要求に応えられなくなるため)。
			停止した処理は、Update-WebJobStateが片付けます。

		.OUTPUTS
			[Boolean]
			停止を要求したら$true、実行中の処理がなければ$false。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面の強制停止ボタンと、終了処理からのみ呼び出す')]
	[OutputType([Boolean])]
	Param ()
	if ($null -eq $script:webJob) { return $false }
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
			WPF版(gui_main.ps1のStop-JobChildProcess)と同じ役割です。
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

#endregion 処理の起動・監視・停止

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
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'オブジェクトを作るだけで、システムの状態は変更しない')]
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)]$Data,
		[Parameter(Mandatory = $false)][Int]$Status = 200
	)
	$json = ConvertTo-Json -InputObject $Data -Depth 8 -Compress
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
			- Sec-Fetch-Site: 操作の要求(/api/)では、ブラウザーが「別のサイトから」と知らせてきたものを断ります。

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
	if (([String]$Request.Path).StartsWith('/api/') -and $Request.FetchSite -and ([String]$Request.FetchSite -ne 'same-origin')) { return $false }
	return $true
}

#----------------------------------------------------------------------
# 要求に、合言葉が付いているかどうかの確認
#----------------------------------------------------------------------
function Test-WebRequestAuthorized {
	<#
		.SYNOPSIS
			要求のCookieの合言葉が、TVerRecの合言葉と一致するかどうかを返します。ほかの端末からの要求には、専用の合言葉を使います。

		.PARAMETER Request
			ConvertTo-WebRequestが返す要求のオブジェクト。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)]$Request)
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
			RemoteHost(中継を通った要求の、元の宛先。このPCからの要求では空)、IsFunnelを持つオブジェクト。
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
		Method       = [String]$source.HttpMethod
		Path         = [String]$source.Url.AbsolutePath
		Query        = $query
		Host         = [String]$source.UserHostName
		Origin       = [String]$source.Headers['Origin']
		FetchSite    = [String]$source.Headers['Sec-Fetch-Site']
		ClientHeader = [String]$source.Headers['X-TVerRec']
		Token        = if ($null -ne $cookie) { [String]$cookie.Value } else { '' }
		Body         = $body
		BodyTooLarge = $isBodyTooLarge
		Range        = [String]$source.Headers['Range']
		IfRange      = [String]$source.Headers['If-Range']
		RemoteHost   = if ($isRemote) { [String]$source.Headers['X-TVerRec-Host'] } else { '' }
		IsFunnel     = [Boolean]$source.Headers['Tailscale-Funnel-Request']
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
#region 画面に返す内容

#----------------------------------------------------------------------
# このPCの画面でフォルダを開けるかどうか
#----------------------------------------------------------------------
function Test-WebDesktopAvailable {
	<#
		.SYNOPSIS
			このPCに、フォルダを開いて表示できる画面(デスクトップ)があるかどうかを返します。

		.OUTPUTS
			[Boolean]
			WindowsとmacOSは$true。Linuxは、画面の接続先(DISPLAY、WAYLAND_DISPLAY)があれば$true。
	#>
	[OutputType([Boolean])]
	Param ()
	return [Boolean]($IsWindows -or $IsMacOS -or $env:DISPLAY -or $env:WAYLAND_DISPLAY)
}

#----------------------------------------------------------------------
# 最初の設定が必要かどうか
#----------------------------------------------------------------------
function Test-WebSettingRequired {
	<#
		.SYNOPSIS
			処理を実行する前に、最初の設定が必要かどうかを返します。

		.OUTPUTS
			[Boolean]
			ダウンロード先(downloadBaseDir)か、作業フォルダ(downloadWorkDir)が未設定なら$true。
	#>
	[OutputType([Boolean])]
	Param ()
	foreach ($name in 'downloadBaseDir', 'downloadWorkDir') {
		if (!(Test-Path ('Variable:Script:{0}' -f $name)) -or [String]::IsNullOrWhiteSpace([String](Get-Variable -Name $name -Scope Script -ValueOnly))) { return $true }
	}
	return $false
}

#----------------------------------------------------------------------
# 画面の初期表示に必要な情報
#----------------------------------------------------------------------
function Get-WebInitData {
	<#
		.SYNOPSIS
			画面を表示するときに必要な情報(バージョン、言語、ラベル、処理ボタンの名前など)を返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			version、lang、labels、jobs、os、canOpen、canExit、isRemote、hostName、logLimit、needSetting。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ([Switch]$Remote)
	$labels = [Ordered]@{}
	foreach ($property in $script:msg.PSObject.Properties) { $labels[$property.Name] = [String]$property.Value }
	return [Ordered]@{
		version     = [String]$script:appVersion
		lang        = [String]$script:webLanguage
		labels      = $labels
		jobs        = @((Get-WebJobDefinition).Keys)
		os          = if ($IsWindows) { 'windows' } elseif ($IsMacOS) { 'macos' } else { 'linux' }
		canOpen     = !$Remote -and (Test-WebDesktopAvailable)
		# コンテナは、docker stop で止める(画面から終了しても、再起動の設定ですぐに起動し直すため、終了ボタンを出さない)
		# ほかの端末からは、終了すると起動し直せないので、出さない
		canExit     = !$script:webContainer -and !$Remote
		isRemote    = [Boolean]$Remote
		hostName    = [System.Net.Dns]::GetHostName()
		logLimit    = if ((Test-Path Variable:Script:guiMaxExecLogLines) -and ([Int]$script:guiMaxExecLogLines -gt 0)) { [Int]$script:guiMaxExecLogLines } else { 0 }
		needSetting = Test-WebSettingRequired
	}
}

#----------------------------------------------------------------------
# 画面に定期的に返す状態と、新しい実行ログ
#----------------------------------------------------------------------
function Get-WebStateData {
	<#
		.SYNOPSIS
			実行中の処理、状態の表示、URL入力待ちかどうかと、画面がまだ受け取っていない実行ログを返します。

		.PARAMETER Since
			画面が受け取り済みの、実行ログの通し番号。これより後のものを返します。

		.PARAMETER Generation
			画面が持っている、ログの世代。サーバー側と違えば(実行ログが消去されていれば)、最初から返します。

		.PARAMETER MaxLogs
			1回に返す実行ログの上限。残りがあれば、moreを$trueにします。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			gen、seq(返した最後の通し番号)、logs、more、running、status、statusKind、input。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param (
		[Parameter(Mandatory = $false)][Int]$Since = 0,
		[Parameter(Mandatory = $false)][Int]$Generation = 0,
		[Parameter(Mandatory = $false)][Int]$MaxLogs = 2000
	)
	if (($Generation -ne $script:webLogGeneration) -or ($Since -lt 0) -or ($Since -gt $script:webLogSeq)) { $Since = 0 }
	$logs = @()
	$hasMore = $false
	$lastSeq = $script:webLogSeq
	if ($script:webLog.Count -gt 0) {
		# 通し番号は連続しているので、先頭の番号から、返し始める位置を求める(毎回すべてを調べない)
		$startIndex = [Math]::Max(0, $Since - [Int]$script:webLog[0].s + 1)
		$count = $script:webLog.Count - $startIndex
		if ($count -gt $MaxLogs) { $count = $MaxLogs ; $hasMore = $true }
		if ($count -gt 0) {
			$logs = @($script:webLog.GetRange($startIndex, $count))
			$lastSeq = [Int]$logs[-1].s
		}
	}
	return [Ordered]@{
		gen        = $script:webLogGeneration
		seq        = $lastSeq
		logs       = $logs
		more       = $hasMore
		running    = [String]$script:webRunning
		status     = if ($script:webStatusKey) { [String]$script:msg.($script:webStatusKey) } else { '' }
		statusKind = [String]$script:webStatusKind
		input      = [Boolean]$script:webBridge.Pending
	}
}

#----------------------------------------------------------------------
# 設定項目の既定値(画面に表示する文字列)
#----------------------------------------------------------------------
function Get-WebSettingDefaultText {
	<#
		.SYNOPSIS
			system_setting.ps1の内容から、1つの設定項目の既定値を、画面に表示する文字列で返します。

		.DESCRIPTION
			設定画面で、未設定(「デフォルト値」)のときに使われる値を見せるために使います。
			system_setting.ps1は実行せずに、項目の行(行の先頭から書かれた、1行の代入文)を読み取ります。
			表示の形は、設定した値と同じです($trueは「する」、文字列は引用符なし。ConvertTo-SettingDisplayTextを使います)。
			既定値が空の文字列の項目(ffmpegDecodeOptionなど)と、言語(何も指定しなければOSの言語)は、空文字を返します。
			項目の行が無いとき、2つ以上あるとき、1行の代入文として読み取れないときは、$nullを返します(画面には、値を添えずに表示します)。

		.PARAMETER Attribute
			設定項目の変数名。例: $script:loopCycle

		.PARAMETER Content
			system_setting.ps1の各行。

		.OUTPUTS
			[String]
			既定値の、表示用の文字列(前後の空白は除く)。読み取れなければ$null。

		.EXAMPLE
			Get-WebSettingDefaultText -Attribute '$script:loopCycle' -Content (Get-Content ../conf/system_setting.ps1)
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][String]$Attribute,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyCollection()][AllowEmptyString()][String[]]$Content
	)
	# 名前の前半が同じ別の項目の行を拾わないように、等号までを照合する
	$matchedLines = @(@(if ($null -ne $Content) { $Content }) -match ('^{0}\s*=' -f [RegEx]::Escape($Attribute)))
	if ($matchedLines.Count -ne 1) { return $null }
	if ($null -eq (Get-UserSettingAssignment -Attribute $Attribute -Line $matchedLines[0])) { return $null }
	$text = ConvertTo-SettingDisplayText -Attribute $Attribute -Content $matchedLines
	# 言語は、既定値が空(OSの言語に合わせる)なので、ConvertTo-SettingDisplayTextが「デフォルト値」を返す
	if ($text -eq $script:msg.SettingDefault) { return '' }
	return $text.Trim()
}

#----------------------------------------------------------------------
# 設定画面の構成と、現在の設定
#----------------------------------------------------------------------
function Get-WebSettingSchema {
	<#
		.SYNOPSIS
			設定画面に表示する項目の一覧と、user_setting.ps1に書かれている現在の値を返します。

		.DESCRIPTION
			項目の並び・分類(タブ)・見出し・説明は、WPF版の設定画面のXAML(TVerRecSetting.xaml)から読み取ります。
			これまでのGUIだけが使う項目(Get-WebSettingDefinitionのLegacyOnly)は、返しません。
			値の読み取りは、WPF版と同じ関数(ConvertTo-SettingDisplayText)を使います。
			未設定の項目は、値を空にし、入力欄に薄く表示する文言(「デフォルト値」「未設定」)をplaceholderで返します。
			未設定のときに使われる値(system_setting.ps1の既定値)は、defaultTextで返します(既定値のない項目は$null)。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			tabs、items、days、schedule、file、overrides(設定ファイルの後ろの行にも書かれている項目の、名前・見出し・行番号)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$definition = Get-WebSettingDefinition
	$xaml = [Xml](Get-Content -LiteralPath (Join-Path $script:xamlDir 'TVerRecSetting.xaml') -Raw -Encoding UTF8)
	$userSettings = @(if (Test-Path -LiteralPath $script:webUserSettingFile) { Get-Content -LiteralPath $script:webUserSettingFile -Encoding UTF8 })
	$systemSettingFile = Join-Path $script:confDir 'system_setting.ps1'
	$systemSettings = @(if (Test-Path -LiteralPath $systemSettingFile) { Get-Content -LiteralPath $systemSettingFile -Encoding UTF8 })
	$messageKeys = @($script:msg.PSObject.Properties.Name)
	$trueFalseOptions = @($script:msg.SettingTrue, $script:msg.SettingFalse)
	$items = [System.Collections.Generic.List[Object]]::new()
	$header = ''
	# XAMLを上から順にたどる。項目の見出し(Expander)は、対応する入力欄のすぐ前に書かれている
	foreach ($node in $xaml.SelectNodes('//*[@Name]')) {
		$name = $node.GetAttribute('Name')
		switch ($node.LocalName) {
			'Expander' { if ($name -like '*Header') { $header = $name } }
			{ $_ -in 'TextBox', 'ComboBox' } {
				if (($name -notin $definition.Attributes) -or ($name -in $definition.LegacyOnly)) { break }
				$attribute = '$script:{0}' -f $name
				# 分類(タブ)の中に無い項目は、基本的な設定として、分類を空にする
				$tabNode = $node.SelectSingleNode("ancestor::*[local-name()='TabItem']")
				$tab = if ($null -ne $tabNode) { $tabNode.GetAttribute('Name') } else { '' }
				# XAMLのName属性とメッセージのキーは、大文字小文字が異なるものがある
				$labelKey = @($messageKeys.Where({ $_ -eq $header }))
				$descKey = @($messageKeys.Where({ $header -and ($_ -eq ($header -replace 'Header$', 'Text')) }))
				$placeholder = ConvertTo-SettingDisplayText -Attribute $attribute -Content @()
				$value = ConvertTo-SettingDisplayText -Attribute $attribute -Content $userSettings
				$items.Add([Ordered]@{
						name        = $name
						tab         = $tab
						kind        = if ($node.LocalName -eq 'ComboBox') { 'combo' } else { 'text' }
						label       = if ($labelKey.Count -gt 0) { [String]$script:msg.($labelKey[0]) } else { $name }
						desc        = if ($descKey.Count -gt 0) { [String]$script:msg.($descKey[0]) } else { '' }
						options     = @(if ($node.LocalName -ne 'ComboBox') { } elseif ($definition.Options.ContainsKey($name)) { $definition.Options[$name] } else { $trueFalseOptions })
						presets     = @(if ($definition.Presets.ContainsKey($name)) { $definition.Presets[$name].ForEach({ @{ label = [String]$script:msg.($_.Label) ; value = $_.Value } }) })
						folder      = [Boolean]($name -in $definition.FolderItems)
						secret      = [Boolean]($name -in $definition.SecretItems)
						placeholder = $placeholder
						# 未設定のときに使われる値。既定値のない項目(「未設定」と表示する項目)は$null
						defaultText = if ($placeholder -eq $script:msg.SettingDefault) { Get-WebSettingDefaultText -Attribute $attribute -Content $systemSettings } else { $null }
						value       = if ($value -eq $placeholder) { '' } else { $value }
					})
				$header = ''
			}
		}
	}
	$tabs = @(foreach ($node in $xaml.SelectNodes("//*[local-name()='TabItem']")) {
			$tabName = $node.GetAttribute('Name')
			$tabKey = @($messageKeys.Where({ $_ -eq $tabName }))
			[Ordered]@{ name = $tabName ; label = if ($tabKey.Count -gt 0) { [String]$script:msg.($tabKey[0]) } else { $tabName } }
		})
	$stopSchedule = Get-StopScheduleFromSetting -Content $userSettings -Days $definition.Days
	$schedule = [Ordered]@{}
	foreach ($day in $definition.Days) { $schedule[$day] = @(if ($stopSchedule.ContainsKey($day)) { $stopSchedule[$day] }) }
	$overrideLines = Get-UserSettingOverride -Content $userSettings
	$overrides = @(
		$items.Where({ $overrideLines.ContainsKey($_.name) }).ForEach({ [Ordered]@{ name = $_.name ; label = $_.label ; line = $overrideLines[$_.name] } })
		if ($overrideLines.ContainsKey('stopSchedule')) { [Ordered]@{ name = 'stopSchedule' ; label = [String]$tabs.Where({ $_.name -eq 'tabSchedule' })[0].label ; line = $overrideLines['stopSchedule'] } }
	)
	return [Ordered]@{
		tabs      = $tabs
		items     = @($items)
		days      = $definition.Days
		schedule  = $schedule
		file      = $script:webUserSettingFile
		overrides = $overrides
	}
}

#----------------------------------------------------------------------
# 設定ファイルの、自動生成の区間の中の行
#----------------------------------------------------------------------
function Get-WebGeneratedSettingContent {
	<#
		.SYNOPSIS
			user_setting.ps1の、自動生成の区間の中の行(保存のときに差し替えられる行)を返します。

		.DESCRIPTION
			区間の決め方は、保存のときに使うMerge-UserSettingContentと同じです(開始・終了とも、最初に見つかった印の行。
			開始の行が無ければ、先頭から)。終了の行が無ければ、既存の行はすべて残るので、何も返しません。

		.PARAMETER Content
			user_setting.ps1の各行。

		.OUTPUTS
			[String[]]
			区間の中の行(印の行は含まない)。
	#>
	[OutputType([String[]])]
	Param (
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyCollection()][AllowEmptyString()][String[]]$Content
	)
	$lines = @(if ($null -ne $Content) { $Content })
	$start = -1
	$end = -1
	for ($i = 0 ; $i -lt $lines.Count ; $i++) { if ($lines[$i] -match '##Start Setting Generated from GUI') { $start = $i ; break } }
	for ($i = 0 ; $i -lt $lines.Count ; $i++) { if ($lines[$i] -match '##End Setting Generated from GUI') { $end = $i ; break } }
	if (($end -lt 0) -or (($start + 1) -gt ($end - 1))) { return @() }
	return $lines[($start + 1)..($end - 1)]
}

#----------------------------------------------------------------------
# 設定の保存
#----------------------------------------------------------------------
function Save-WebUserSetting {
	<#
		.SYNOPSIS
			画面で入力された設定を、user_setting.ps1に保存します。

		.DESCRIPTION
			書き出す内容の組み立ては、WPF版と同じ関数(ConvertTo-UserSettingLine、ConvertTo-StopScheduleLine、
			Merge-UserSettingContent)を使います。自動生成の区間の外に書かれた行や、手で書かれた式は、そのまま残ります。
			画面に出さない項目(Get-WebSettingDefinitionのLegacyOnly)は、値が送られてこないので、設定ファイルの自動生成の区間に書かれている行を残します。
			保存する内容がPowerShellのスクリプトとして正しくない場合は、保存せずに、その理由を返します
			(TVerRecが起動できなくなる設定ファイルを作らないため)。

		.PARAMETER Values
			項目の名前と、入力された値。

		.PARAMETER Schedule
			曜日と、動作を停止する時(0～23)の一覧。

		.OUTPUTS
			[String]
			保存したら空文字。保存しなかった場合は、その理由。
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][AllowNull()]$Values,
		[Parameter(Mandatory = $false)][AllowNull()]$Schedule
	)
	$definition = Get-WebSettingDefinition
	if ($Values -isnot [System.Collections.IDictionary]) { return 'values' }
	$existingContent = @(if (Test-Path -LiteralPath $script:webUserSettingFile) { Get-Content -LiteralPath $script:webUserSettingFile -Encoding UTF8 })
	$replacedContent = @(Get-WebGeneratedSettingContent -Content $existingContent)
	$generatedLines = @()
	foreach ($name in $definition.Attributes) {
		$attribute = '$script:{0}' -f $name
		$sourceContent = $existingContent
		if ($Values.Contains($name)) { $text = [String]$Values[$name] }
		elseif ($name -in $definition.LegacyOnly) {
			# 画面に出さない項目は、自動生成の区間に書かれている値を、そのまま書き出す(書かれていなければ、書き出さない)
			# * 区間の外の行は、保存しても残るので、読まない(区間の中に書き出すと、後ろにある行が使われるため、実際に使われる値が変わることがある)
			$sourceContent = $replacedContent
			$text = ConvertTo-SettingDisplayText -Attribute $attribute -Content $sourceContent
			if ($text -eq (ConvertTo-SettingDisplayText -Attribute $attribute -Content @())) { continue }
		} else { continue }
		# 1つの項目は1行で書き出すので、改行を含む値は受け付けない
		if ($text -match '[\r\n]') { return $name }
		$line = ConvertTo-UserSettingLine -Attribute $attribute -Text $text -ExistingContent $sourceContent
		if ($line) { $generatedLines += $line }
	}
	$stopHours = @{}
	foreach ($day in $definition.Days) {
		$stopHours[$day] = @(if (($Schedule -is [System.Collections.IDictionary]) -and $Schedule.Contains($day)) { @($Schedule[$day]).ForEach({ [Int]$_ }).Where({ ($_ -ge 0) -and ($_ -le 23) }) | Sort-Object -Unique })
	}
	$generatedLines += ConvertTo-StopScheduleLine -StopHours $stopHours -Days $definition.Days
	$newSetting = @(Merge-UserSettingContent -ExistingContent $existingContent -GeneratedLines $generatedLines)
	$parseErrors = $null
	[System.Management.Automation.Language.Parser]::ParseInput(($newSetting -join "`n"), [Ref]$null, [Ref]$parseErrors) | Out-Null
	if (@($parseErrors).Count -gt 0) { return ('{0} (line {1})' -f $parseErrors[0].Message, $parseErrors[0].Extent.StartLineNumber) }
	$newSetting.ForEach({ "{0}`n" -f $_ }).Normalize([Text.NormalizationForm]::FormC) | Out-File -LiteralPath $script:webUserSettingFile -Encoding UTF8 -NoNewline
	return ''
}

#----------------------------------------------------------------------
# 設定の読み込み直し
#----------------------------------------------------------------------
function Update-WebSetting {
	<#
		.SYNOPSIS
			設定ファイルを読み込み直し、表示する言語を選び直します。

		.DESCRIPTION
			設定を保存したあとに呼び出します。画面で「デフォルト値」に戻した項目が、再起動しなくても既定値に戻るよう、
			system_setting.ps1から読み込み直します(開発用の設定があれば、それも読み込みます)。
			処理(スレッドジョブ)は、起動のたびに設定ファイルを読み込むので、この関数とは関係なく、保存した設定で動きます。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '設定ファイルを読み込み直すだけで、ファイルやシステムの状態は変更しない')]
	[OutputType([Void])]
	Param ()
	# * system_setting.ps1は、srcフォルダからの相対パスでファイルを読むので、srcフォルダに移動してから読み込む
	Push-Location -LiteralPath $script:scriptRoot
	try {
		. (Join-Path $script:confDir 'system_setting.ps1')
		if (Test-Path -LiteralPath $script:webUserSettingFile) { . $script:webUserSettingFile }
		$devSettingFile = Join-Path $script:devDir 'dev_setting.ps1'
		if (Test-Path -LiteralPath $devSettingFile) { . $devSettingFile }
	} finally { Pop-Location }
	Update-WebLanguage
}

#----------------------------------------------------------------------
# 画面で開けるファイル
#----------------------------------------------------------------------
function Get-WebFileDefinition {
	<#
		.SYNOPSIS
			ボタンの名前から、画面で開くファイルのパス、見本のファイルのパス、種類、編集できるかどうかを返します。

		.PARAMETER Name
			ボタンの名前(btnKeywordOpen、btnIgnoreOpen、btnListOpen、btnHistoryOpen、btnUserSettingOpen)。

		.OUTPUTS
			[Hashtable]
			Path、Sample、Kind、Editable、Lock。知らない名前なら$null。
			Kindは、text(文字のファイル。無ければ見本から作れる)、table(CSV。画面では表で開く)、script(PowerShellの設定ファイル)。
			Lockは、書き換えるときに取るロックのファイル(ほかの処理と同じものを使う)。ロックが要らなければ空文字。
	#>
	[OutputType([Hashtable])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Name)
	switch -CaseSensitive ($Name) {
		'btnKeywordOpen' { return @{ Path = $script:keywordFilePath ; Sample = $script:keywordFileSamplePath ; Kind = 'text' ; Editable = $true ; Lock = '' } }
		'btnIgnoreOpen' { return @{ Path = $script:ignoreFilePath ; Sample = $script:ignoreFileSamplePath ; Kind = 'text' ; Editable = $true ; Lock = '' } }
		'btnListOpen' { return @{ Path = $script:listFilePath ; Sample = '' ; Kind = 'table' ; Editable = $true ; Lock = $script:listLockFilePath } }
		# ダウンロード履歴は、ほかのPCの処理も書き足すので、画面では見るだけにする
		'btnHistoryOpen' { return @{ Path = $script:histFilePath ; Sample = '' ; Kind = 'table' ; Editable = $false ; Lock = '' } }
		'btnUserSettingOpen' { return @{ Path = $script:webUserSettingFile ; Sample = '' ; Kind = 'script' ; Editable = $true ; Lock = '' } }
	}
	return $null
}

function Get-WebFileStamp {
	<#
		.SYNOPSIS
			ファイルが、画面で開いたあとに書き換えられていないかを確かめるための目印(更新日時と大きさ)を返します。

		.DESCRIPTION
			共有フォルダでは更新日時が粗いことがあるので、大きさも合わせて見ます(処理が行を書き足すと、大きさが必ず変わります)。

		.OUTPUTS
			[String]
			ファイルがあれば「更新日時-大きさ」、なければ空文字。
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
	$item = Get-Item -LiteralPath $Path -Force
	return ('{0}-{1}' -f $item.LastWriteTimeUtc.Ticks, $item.Length)
}

function Read-WebFileText {
	<#
		.SYNOPSIS
			ファイルの文字を、ほかの処理が書き足している最中でも読めるように開いて返します(UTF-8。先頭のBOMは除く)。

		.DESCRIPTION
			ほかの処理がファイルを独占して開いている間は読めないので、少し待って数回試します。それでも読めなければ、例外をスローします。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	for ($retry = 1 ; ; $retry++) {
		try {
			$stream = [System.IO.FileStream]::new($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
			try {
				$reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::UTF8, $true)
				return $reader.ReadToEnd()
			} finally { $stream.Dispose() }
		} catch [System.IO.IOException], [System.UnauthorizedAccessException] {
			if ($retry -ge 3) { throw }
			Start-Sleep -Milliseconds 200
		}
	}
}

function Get-WebScriptSyntaxError {
	<#
		.SYNOPSIS
			PowerShellのスクリプトとして読めるかを確かめ、読めなければ、最初のエラーの行番号と内容を返します(実行はしません)。

		.OUTPUTS
			[String]
			読めれば空文字。
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	$tokens = $null
	$parseErrors = $null
	$null = [System.Management.Automation.Language.Parser]::ParseInput($Text, [ref]$tokens, [ref]$parseErrors)
	if (($null -eq $parseErrors) -or ($parseErrors.Count -eq 0)) { return '' }
	return ($script:msg.WebScriptErrorLine -f $parseErrors[0].Extent.StartLineNumber, $parseErrors[0].Message)
}

#----------------------------------------------------------------------
# ファイルの内容の取得
#----------------------------------------------------------------------
function Get-WebFileContent {
	<#
		.SYNOPSIS
			キーワード・ダウンロード対象外・ダウンロードリスト・ダウンロード履歴・ユーザー設定のファイルの内容を返します。

		.DESCRIPTION
			文字のファイル(キーワード・ダウンロード対象外)がまだ無い場合は、見本のファイルの内容を返します(保存すると、その内容でファイルを作ります)。
			それ以外のファイルは、まだ無ければ、空の内容を、編集できないものとして返します。
			ファイルを読めないとき(ほかの処理が独占して開いているとき)は、例外をスローします。

		.PARAMETER Name
			ボタンの名前(btnKeywordOpen、btnIgnoreOpen、btnListOpen、btnHistoryOpen、btnUserSettingOpen)。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			path、kind、text、exists、editable、stamp。知らない名前なら$null。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Name)
	$file = Get-WebFileDefinition -Name $Name
	if ($null -eq $file) { return $null }
	$exists = Test-Path -LiteralPath $file.Path -PathType Leaf
	$source = if ($exists) { $file.Path } elseif ($file.Sample -and (Test-Path -LiteralPath $file.Sample -PathType Leaf)) { $file.Sample } else { '' }
	# 目印は、内容より先に取る(読んでいる間に書き足されたら、保存のときに気付けるように)
	$stamp = Get-WebFileStamp -Path $file.Path
	return [Ordered]@{
		path     = [String]$file.Path
		kind     = [String]$file.Kind
		text     = if ($source) { Read-WebFileText -Path $source } else { '' }
		exists   = [Boolean]$exists
		editable = [Boolean]($file.Editable -and ($exists -or ($file.Kind -eq 'text')))
		stamp    = $stamp
	}
}

#----------------------------------------------------------------------
# ファイルの内容の保存
#----------------------------------------------------------------------
function Save-WebFileContent {
	<#
		.SYNOPSIS
			画面で編集した、キーワード・ダウンロード対象外・ダウンロードリスト・ユーザー設定のファイルの内容を保存します。

		.DESCRIPTION
			画面で開いたあとに、ファイルが書き換えられていた場合(処理が行を書き足した場合など)は、その変更を消さないよう、保存しません。
			文字のファイルとユーザー設定ファイルは、改行コードと、先頭のBOMの有無を、元のファイルに合わせます(新しく作るときは、LF・BOMなし)。
			ユーザー設定ファイルは、PowerShellのスクリプトとして読める内容だけを保存します。
			ダウンロードリストは、リスト作成の処理と同じロックを取ってから、受け取った文字をそのまま書きます
			(別のファイルに書いてから置き換え、置き換える前の内容を「リストのファイル名.bak」に残します)。見出しの行は変えられません。
			MovedTextを指定すると、その番組をダウンロード履歴に追記してから、リストを保存します。追記できなければ、リストは変えません。

		.PARAMETER Name
			ボタンの名前(btnKeywordOpen、btnIgnoreOpen、btnListOpen、btnUserSettingOpen)。

		.PARAMETER Text
			保存する内容。

		.PARAMETER Stamp
			画面で開いたときに受け取った目印(Get-WebFileContentのstamp)。

		.PARAMETER MovedText
			ダウンロードリストから履歴に移す番組(見出しの行を含むCSV)。リストのときだけ指定できます。

		.PARAMETER LockTimeoutSeconds
			ダウンロードリストと履歴のロックを待つ秒数。

		.OUTPUTS
			[String]
			保存したら'saved'、編集できないファイルや知らない名前なら'unknown'、開いたあとに書き換えられていたら'changed'、
			スクリプトとして読めなければ'syntax'、見出しの行が変わっていれば'invalid'、ロックを取れなければ'busy'、
			履歴に移す番組のエピソードIDを読み取れなければ'moveInvalid'、履歴に追記できなければ'moveFailed'。
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Name,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Stamp = '',
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$MovedText = '',
		[Parameter(Mandatory = $false)][Int]$LockTimeoutSeconds = 3
	)
	$file = Get-WebFileDefinition -Name $Name
	if (($null -eq $file) -or !$file.Editable) { return 'unknown' }
	if ($MovedText -and ($file.Kind -ne 'table')) { return 'unknown' }
	if ((Get-WebFileStamp -Path $file.Path) -ne $Stamp) { return 'changed' }
	$isExisting = Test-Path -LiteralPath $file.Path -PathType Leaf
	# 見本から作れるのは、文字のファイルだけ
	if (!$isExisting -and ($file.Kind -ne 'text')) { return 'unknown' }
	if ($file.Kind -eq 'table') { return (Save-WebTableFile -File $file -Text $Text -Stamp $Stamp -MovedText $MovedText -LockTimeoutSeconds $LockTimeoutSeconds) }
	if (($file.Kind -eq 'script') -and (Get-WebScriptSyntaxError -Text $Text)) { return 'syntax' }
	$hasBom = $false
	$newLine = "`n"
	if ($isExisting) {
		$bytes = [System.IO.File]::ReadAllBytes($file.Path)
		$hasBom = ($bytes.Length -ge 3) -and ($bytes[0] -eq 0xEF) -and ($bytes[1] -eq 0xBB) -and ($bytes[2] -eq 0xBF)
		if ([System.Text.Encoding]::UTF8.GetString($bytes).Contains("`r`n")) { $newLine = "`r`n" }
	}
	$normalizedText = $Text.Replace("`r`n", "`n").Replace("`r", "`n").Replace("`n", $newLine)
	[System.IO.File]::WriteAllText($file.Path, $normalizedText, [System.Text.UTF8Encoding]::new($hasBom))
	return 'saved'
}

function Wait-WebFileLock {
	<#
		.SYNOPSIS
			ファイルのロックを、指定した秒数だけ待って取ります(画面を長く待たせないよう、取れなければあきらめます)。

		.OUTPUTS
			[Boolean]
			ロックを取れたら$true。
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)][String]$Path, [Parameter(Mandatory = $true)][Int]$TimeoutSeconds)
	$deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
	while (!(Lock-File $Path).result) {
		if ([DateTime]::UtcNow -ge $deadline) { return $false }
		Start-Sleep -Milliseconds 200
	}
	return $true
}

function Save-WebTableFile {
	<#
		.SYNOPSIS
			表で開くファイル(ダウンロードリスト)を、ほかの処理と同じロックを取ってから、置き換えます。

		.DESCRIPTION
			Save-WebFileContentから呼び出します。ロックを取ったあとで、もう一度、画面で開いたあとに書き換えられていないかを確かめます。
			履歴に移す番組があれば、履歴への追記に成功してから、リストを置き換えます(途中で失敗しても、番組の情報は失われません)。

		.OUTPUTS
			[String]
			'saved'、'changed'、'invalid'、'busy'、'moveInvalid'、'moveFailed'。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面の保存ボタンから呼び出すため、確認は画面で行う')]
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][Hashtable]$File,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Stamp,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$MovedText = '',
		[Parameter(Mandatory = $true)][Int]$LockTimeoutSeconds
	)
	if (!(Wait-WebFileLock -Path $File.Lock -TimeoutSeconds $LockTimeoutSeconds)) { return 'busy' }
	$isHistoryLocked = $false
	$tempPath = '{0}.{1}.tmp' -f $File.Path, [Guid]::NewGuid().ToString('N')
	try {
		if ((Get-WebFileStamp -Path $File.Path) -ne $Stamp) { return 'changed' }
		$bytes = [System.IO.File]::ReadAllBytes($File.Path)
		$hasBom = ($bytes.Length -ge 3) -and ($bytes[0] -eq 0xEF) -and ($bytes[1] -eq 0xBB) -and ($bytes[2] -eq 0xBF)
		# 見出しの行(列の名前)は、処理が読むときの手がかりなので、変わっていたら保存しない
		$currentHeader = ([System.Text.Encoding]::UTF8.GetString($bytes).TrimStart([Char]0xFEFF) -split "`r`n|`r|`n", 2)[0]
		$newHeader = ($Text -split "`r`n|`r|`n", 2)[0]
		if (!$newHeader -or ($newHeader -cne $currentHeader)) { return 'invalid' }
		[System.IO.File]::WriteAllText($tempPath, $Text, [System.Text.UTF8Encoding]::new($hasBom))
		if ($MovedText) {
			$isHistoryLocked = Wait-WebFileLock -Path $script:histLockFilePath -TimeoutSeconds $LockTimeoutSeconds
			if (!$isHistoryLocked) { return 'busy' }
			try { Add-ListRecordToHistory -ListRecord @($MovedText | ConvertFrom-Csv) }
			catch [System.FormatException] { return 'moveInvalid' }
			catch { Write-Warning ('{0} {1}' -f $script:msg.WebTableMoveFailed, $_.Exception.Message) ; return 'moveFailed' }
		}
		Move-TempFileOver -TempPath $tempPath -Path $File.Path -BackupPath ('{0}.bak' -f $File.Path)
		return 'saved'
	} finally {
		if ([System.IO.File]::Exists($tempPath)) { try { [System.IO.File]::Delete($tempPath) } catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) } }
		if ($isHistoryLocked) { Unlock-File $script:histLockFilePath | Out-Null }
		Unlock-File $File.Lock | Out-Null
	}
}

#----------------------------------------------------------------------
# フォルダを開く
#----------------------------------------------------------------------
function Open-WebFolder {
	<#
		.SYNOPSIS
			作業フォルダ・ダウンロード先・保存先を、このPCの画面で開きます。

		.DESCRIPTION
			このPCに画面(デスクトップ)が無い場合や、開けなかった場合は、開かずに、フォルダの場所を返します
			(画面には、その場所を表示します)。

		.PARAMETER Target
			ボタンの名前(btnWorkOpen、btnDownloadOpen、btnSaveOpen)。

		.PARAMETER PathOnly
			開かずに、フォルダの場所だけを返します(ほかの端末から操作しているとき)。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			opened(開けたかどうか)、paths(フォルダの場所)、error(開けなかった理由)。
			知らない名前なら$null。フォルダが設定されていなければ、pathsが空になります。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Target,
		[Switch]$PathOnly
	)
	$names = @{ btnWorkOpen = 'downloadWorkDir' ; btnDownloadOpen = 'downloadBaseDir' ; btnSaveOpen = 'saveBaseDir' }
	if (!$names.ContainsKey($Target)) { return $null }
	$value = if (Test-Path ('Variable:Script:{0}' -f $names[$Target])) { [String](Get-Variable -Name $names[$Target] -Scope Script -ValueOnly) } else { '' }
	# 保存先は、「;」で区切って複数指定できる
	$paths = @($value.Split(';').Trim().Where({ $_ -ne '' }))
	$result = [Ordered]@{ opened = $false ; paths = $paths ; error = '' }
	if (($paths.Count -eq 0) -or $PathOnly -or !(Test-WebDesktopAvailable)) { return $result }
	try {
		foreach ($path in $paths) { Invoke-Item -LiteralPath $path -ErrorAction Stop }
		$result.opened = $true
	} catch { $result.error = [String]$_.Exception.Message }
	return $result
}

#----------------------------------------------------------------------
# フォルダ選択用の、フォルダの一覧
#----------------------------------------------------------------------
function Get-WebFolderList {
	<#
		.SYNOPSIS
			設定画面でフォルダを選ぶために、指定したフォルダの中にあるフォルダの一覧を返します。

		.PARAMETER Path
			一覧を取得するフォルダ。空か、存在しない場合は、ホームフォルダの一覧を返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			path(一覧を取得したフォルダ)、parent(上のフォルダ。なければ空)、dirs(中にあるフォルダの名前)、
			roots(起点にできる場所)、sep(パスの区切り文字)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ([Parameter(Mandatory = $false)][AllowEmptyString()][String]$Path = '')
	if ([String]::IsNullOrWhiteSpace($Path) -or !(Test-Path -LiteralPath $Path -PathType Container)) { $Path = [Environment]::GetFolderPath('UserProfile') }
	$item = Get-Item -LiteralPath $Path -Force
	$dirs = @(Get-ChildItem -LiteralPath $item.FullName -Directory -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object { $_.Name })
	$roots = @(
		if ($IsWindows) { [System.IO.DriveInfo]::GetDrives().ForEach({ $_.Name }) }
		elseif ($IsMacOS) { @('/', '/Volumes') }
		else { @('/', '/mnt', '/media').Where({ Test-Path -LiteralPath $_ -PathType Container }) }
	)
	return [Ordered]@{
		path   = [String]$item.FullName
		parent = if ($item.Parent) { [String]$item.Parent.FullName } else { '' }
		dirs   = $dirs
		roots  = $roots
		sep    = [String][System.IO.Path]::DirectorySeparatorChar
	}
}

#endregion 画面に返す内容

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 初期設定の案内

#----------------------------------------------------------------------
# 初期設定の案内で指定するフォルダの現在の値
#----------------------------------------------------------------------
function Get-WebWizardFolder {
	<#
		.SYNOPSIS
			番組の保存先と作業用のフォルダについて、現在の設定と、おすすめの場所を返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			downloadBaseDir、downloadWorkDir(設定ファイルに書かれている内容。未設定なら空)と、suggestedBaseDir、suggestedWorkDir。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$values = @{}
	foreach ($item in (Get-WebSettingSchema).items) { $values[$item.name] = $item.value }
	$userHome = [Environment]::GetFolderPath('UserProfile')
	return [Ordered]@{
		downloadBaseDir  = [String]$values['downloadBaseDir']
		downloadWorkDir  = [String]$values['downloadWorkDir']
		suggestedBaseDir = Join-Path $userHome 'TVer'
		suggestedWorkDir = Join-Path $userHome 'TVer-work'
	}
}

#----------------------------------------------------------------------
# 初期設定の案内で指定されたフォルダの確認と保存
#----------------------------------------------------------------------
function Set-WebWizardFolder {
	<#
		.SYNOPSIS
			番組の保存先と作業用のフォルダを確認し、問題がなければ設定ファイルに保存します。

		.DESCRIPTION
			フォルダがまだ無い場合は、保存せずに、無いフォルダの一覧を返します。Createを指定すると、作ってから保存します。
			ほかの設定は変更しません。設定ファイルに書かれている式を変更していない場合は、式を実行した結果のフォルダを確認します。

		.PARAMETER BaseDir
			番組の保存先。

		.PARAMETER WorkDir
			作業用のフォルダ。

		.PARAMETER Create
			フォルダが無ければ作る場合に指定します。

		.OUTPUTS
			[Hashtable]
			error(保存できない理由。無ければ空)、missing(無いフォルダの一覧)、saved(保存したかどうか)。

		.NOTES
			外付けディスクやNASがつながっていないときに、本体のディスクに作ってしまわないよう、1つ上のフォルダが無ければ作りません。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面で確認を取ってから呼び出す')]
	[OutputType([Hashtable])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$BaseDir,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$WorkDir,
		[Parameter(Mandatory = $false)][Switch]$Create
	)
	$result = @{ error = '' ; missing = @() ; saved = $false }
	$schema = Get-WebSettingSchema
	$values = @{}
	foreach ($item in $schema.items) { $values[$item.name] = $item.value }

	$texts = [Ordered]@{ downloadBaseDir = $BaseDir.Trim() ; downloadWorkDir = $WorkDir.Trim() }
	$paths = @{}
	foreach ($name in $texts.Keys) {
		# 設定ファイルに書かれているままなら、読み込み済みの値(式の場合は、式を実行した結果)を使う
		$path = $texts[$name]
		if ($path -and ($path -ceq $values[$name])) { $path = [String](Get-Variable -Name $name -Scope Script -ValueOnly -ErrorAction SilentlyContinue) }
		if (![System.IO.Path]::IsPathFullyQualified($path)) { $result.error = $script:msg.WebWizardNotAbsolute -f $(if ($texts[$name]) { $texts[$name] } elseif ($name -eq 'downloadBaseDir') { $script:msg.WebWizardDownloadDir } else { $script:msg.WebWizardWorkDir }) ; return $result }
		$paths[$name] = $path
	}
	if (Test-WorkDirOverlap -BaseDir $paths.downloadBaseDir -WorkDir $paths.downloadWorkDir) { $result.error = [String]$script:msg.WebWizardOverlap ; return $result }

	$missing = @(@($paths.downloadBaseDir, $paths.downloadWorkDir).Where({ !(Test-Path -LiteralPath $_ -PathType Container) }))
	foreach ($path in $missing) {
		$parent = [System.IO.Path]::GetDirectoryName([System.IO.Path]::TrimEndingDirectorySeparator($path))
		# 作業用のフォルダを、これから作る保存先の中に置く場合もある
		if (!$parent -or (!(Test-Path -LiteralPath $parent -PathType Container) -and ($parent -notin $missing))) { $result.error = $script:msg.WebWizardParentNotFound -f $path ; return $result }
	}
	if (($missing.Count -gt 0) -and !$Create) { $result.missing = $missing ; return $result }
	foreach ($path in $missing) {
		try { [System.IO.Directory]::CreateDirectory($path) | Out-Null }
		catch { $result.error = $script:msg.WebWizardCreateFailed -f $_.Exception.GetBaseException().Message ; return $result }
	}

	if (($texts.downloadBaseDir -cne $values['downloadBaseDir']) -or ($texts.downloadWorkDir -cne $values['downloadWorkDir'])) {
		# 後ろの行にも書かれている項目は、保存しても使われないので、保存せずに知らせる
		foreach ($override in $schema.overrides) {
			if ($texts.Contains($override.name) -and ($texts[$override.name] -cne $values[$override.name])) { $result.error = $script:msg.WebSettingOverrideError -f $override.label, $override.line ; return $result }
		}
		foreach ($name in $texts.Keys) { $values[$name] = $texts[$name] }
		$reason = Save-WebUserSetting -Values $values -Schedule $schema.schedule
		if ($reason) { $result.error = $script:msg.WebSettingNotSaved -f $reason ; return $result }
		try { Update-WebSetting }
		catch { $result.error = $script:msg.WebSettingLoadFailed -f $_.Exception.Message ; return $result }
	}
	$result.saved = $true
	return $result
}

#----------------------------------------------------------------------
# 診断の開始
#----------------------------------------------------------------------
function Start-WebDiagnosis {
	<#
		.SYNOPSIS
			診断(diagnose.ps1)を、画面の応答を止めないよう、別のスレッドで始めます。実行中なら何もしません。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '診断は確認だけを行い、設定やファイルを変更しない')]
	[OutputType([Void])]
	Param ()
	if ($null -ne $script:webDiagnosisJob) { return }
	$script:webDiagnosis = $null
	$script:webDiagnosisJob = Start-ThreadJob -Name 'diagnosis' -ArgumentList (Join-Path $script:scriptRoot 'diagnose.ps1') -ScriptBlock { & $args[0] 'object' }
}

#----------------------------------------------------------------------
# 診断の状態と結果
#----------------------------------------------------------------------
function Get-WebDiagnosis {
	<#
		.SYNOPSIS
			診断の状態と、終わっていれば結果を返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			running、items(id、name、status、detail、location、fix、wiki)、summary、report、error。

		.NOTES
			まだ入っていないツールや、まだ書かれていないキーワードは、初回には必ずそうなるため、
			問題(Warning)ではなく、あとで用意されるもの(Later)として返します。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$job = $script:webDiagnosisJob
	if (($null -ne $job) -and ([String]$job.State -in 'Completed', 'Failed', 'Stopped')) {
		$jobError = $null
		$output = @(Receive-Job -Job $job -ErrorAction SilentlyContinue -ErrorVariable jobError).Where({ ($null -ne $_) -and $_.PSObject.Properties['Result'] })
		$script:webDiagnosis = if ($output.Count -gt 0) { @{ Output = $output[-1] ; Error = '' } } else { @{ Output = $null ; Error = [String](@($jobError) + $job.State)[0] } }
		Remove-Job -Job $job -Force
		$script:webDiagnosisJob = $null
	}
	$data = [Ordered]@{ running = ($null -ne $script:webDiagnosisJob) ; items = @() ; summary = '' ; report = '' ; error = '' }
	if ($data.running -or ($null -eq $script:webDiagnosis)) { return $data }
	if ($script:webDiagnosis.Error) { $data.error = $script:msg.WebDiagnosisFailed -f $script:webDiagnosis.Error ; return $data }
	$laterDetails = @($script:msg.DiagToolNotYet, $script:msg.DiagKeywordFileNotYet, $script:msg.DiagKeywordEmpty)
	$data.items = @(foreach ($item in $script:webDiagnosis.Output.Result) {
			$isLater = ($item.Status -eq 'Warning') -and ($item.Detail -in $laterDetails)
			[Ordered]@{
				id       = [String]$item.Id
				name     = [String]$item.Name
				status   = if ($isLater) { 'Later' } else { [String]$item.Status }
				detail   = [String]$item.Detail
				location = [String]$item.Location
				fix      = if ($isLater) { [String]$script:msg.WebDiagnosisLater } else { [String]$item.Fix }
				wiki     = if ($item.WikiPage -and !$isLater) { 'https://github.com/dongaba/TVerRec/wiki/{0}' -f [Uri]::EscapeDataString($item.WikiPage) } else { '' }
			}
		})
	$errorCount = @($data.items.Where({ $_.status -eq 'Error' })).Count
	$warningCount = @($data.items.Where({ $_.status -eq 'Warning' })).Count
	$data.summary = if ($errorCount -gt 0) { $script:msg.DiagSummaryError -f $errorCount } elseif ($warningCount -gt 0) { $script:msg.DiagSummaryWarning -f $warningCount } else { [String]$script:msg.DiagSummaryOK }
	$data.report = @($script:webDiagnosis.Output.Report) -join "`n"
	return $data
}

#----------------------------------------------------------------------
# 試しに1本ダウンロード
#----------------------------------------------------------------------
function Start-WebTrial {
	<#
		.SYNOPSIS
			指定された番組を1本だけ、個別ダウンロードで取得し始めます。

		.PARAMETER Url
			TVerの番組のURL。

		.OUTPUTS
			[String]
			始めたら'started'、URLが正しくなければ'invalid'、ほかの処理の実行中なら'busy'。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面のボタンからのみ呼び出す')]
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Url)
	$Url = $Url.Trim()
	if ($Url -notmatch '^https?://(?:www\.)?tver\.jp/episodes/\w+\S*$') { return 'invalid' }
	# 履歴の日時は秒単位なので、開始の日時も秒単位にそろえる
	$startedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
	$status = Start-WebJob -Name 'btnSingle'
	if ($status -ne 'started') { return $status }
	$script:webTrial = @{ StartedAt = $startedAt ; Result = $null }
	# URLに続けて空の入力を渡し、1本だけで終わらせる
	$script:webBridge.Queue.Enqueue($Url)
	$script:webBridge.Queue.Enqueue('')
	return 'started'
}

#----------------------------------------------------------------------
# 試しのダウンロードの結果
#----------------------------------------------------------------------
function Get-WebTrial {
	<#
		.SYNOPSIS
			試しのダウンロードの状態と結果を返します。

		.OUTPUTS
			[Hashtable]
			state(none、running、done、notfound、failed、stopped)と、file(ダウンロードした番組のファイル)。

		.NOTES
			ダウンロードに失敗しても、個別ダウンロードの処理は正常に終わるため、
			開始後に履歴に書かれた番組のファイルが、実際にあるかどうかで確かめます。
	#>
	[OutputType([Hashtable])]
	Param ()
	if ($null -eq $script:webTrial) { return @{ state = 'none' ; file = '' } }
	if ($null -ne $script:webTrial.Result) { return $script:webTrial.Result }
	if ($script:webRunning) { return @{ state = 'running' ; file = '' } }
	$result = @{ state = 'notfound' ; file = '' }
	if ($script:webStatusKind -in 'failed', 'stopped') { $result.state = [String]$script:webStatusKind }
	elseif (Test-Path -LiteralPath $script:histFilePath -PathType Leaf) {
		try {
			foreach ($record in (Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Where({ ($_.downloadDate -ge $script:webTrial.StartedAt) -and $_.videoPath })) {
				$file = Join-Path $script:downloadBaseDir $record.videoPath
				if (Test-Path -LiteralPath $file -PathType Leaf) { $result = @{ state = 'done' ; file = $file } }
			}
		} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	}
	$script:webTrial.Result = $result
	return $result
}

#endregion 初期設定の案内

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
			2. 合言葉がCookieに付いていること(起動時に表示したURLを開くと、合言葉がCookieに移ります。/connect、/connect.js、/login.css は除きます)
			3. 表示以外の要求(POST)には、画面が付ける独自のヘッダー(X-TVerRec)があること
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

	# 起動時に開くURL(合言葉付き)。合言葉をCookieに移して、合言葉のないURLに移動させる(合言葉を、アドレスバーや履歴に残さない)
	if (($method -eq 'GET') -and ($path -eq '/') -and $Request.Query.ContainsKey('token')) {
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
	if ($isRemote -and ($method -eq 'GET') -and ($path -eq '/') -and !(Test-WebRequestAuthorized -Request $Request)) {
		# ホーム画面に追加したアイコンで開くと、ブラウザーとは別にCookieを持つことがあるので、合言葉を入力できるようにする
		$html = [System.IO.File]::ReadAllText((Join-Path $script:webDir 'login.html'))
		foreach ($key in 'WebRemoteLoginText', 'WebRemoteLoginToken', 'WebRemoteLoginOpen') { $html = $html.Replace(('{{{0}}}' -f $key), [System.Net.WebUtility]::HtmlEncode([String]$script:msg.$key)) }
		return (New-WebResponse -Status 401 -ContentType 'text/html; charset=utf-8' -Bytes ([System.Text.Encoding]::UTF8.GetBytes($html)))
	}
	if (!(Test-WebRequestAuthorized -Request $Request)) { return (New-WebTextResponse -Status 401 -Text ('TVerRec: {0}' -f $(if ($script:webContainer) { $script:msg.WebGuiUnauthorizedContainer } else { $script:msg.WebGuiUnauthorized }))) }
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

	$body = @{}
	if ($method -eq 'POST') {
		$body = Get-WebRequestBody -Request $Request
		if ($null -eq $body) { return (New-WebJsonResponse -Status 400 -Data @{ error = 'bad request' }) }
	}

	if (($method -eq 'GET') -and ($path -cmatch '\A/api/video/([0-9a-f]{16})\z')) { return (New-WebVideoResponse -Id $Matches[1] -Range ([String]$Request.Range) -IfRange ([String]$Request.IfRange)) }

	switch -CaseSensitive ('{0} {1}' -f $method, $path) {
		'GET /api/init' { return (New-WebJsonResponse -Data (Get-WebInitData -Remote:$isRemote)) }
		'GET /api/state' {
			$since = 0
			[Int]::TryParse([String]$Request.Query['since'], [Ref]$since) | Out-Null
			$generation = 0
			[Int]::TryParse([String]$Request.Query['gen'], [Ref]$generation) | Out-Null
			return (New-WebJsonResponse -Data (Get-WebStateData -Since $since -Generation $generation))
		}
		'POST /api/run' {
			switch (Start-WebJob -Name ([String]$body['name'])) {
				'unknown' { return (New-WebJsonResponse -Status 400 -Data @{ error = 'unknown job' }) }
				'busy' { return (New-WebJsonResponse -Status 409 -Data @{ error = 'busy' }) }
			}
			return (New-WebJsonResponse -Data @{ ok = $true })
		}
		'POST /api/stop' {
			Stop-WebJob | Out-Null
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
			return (New-WebJsonResponse -Data $content)
		}
		'POST /api/file' {
			$fileName = [String]$body['name']
			$fileText = [String]$body['text']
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
		'GET /api/keyword' { return (New-WebJsonResponse -Data (Get-WebKeyword)) }
		'POST /api/keyword' {
			switch (Set-WebKeyword -Changes @($body['changes']) -Stamp ([String]$body['stamp'])) {
				'invalid' { return (New-WebJsonResponse -Status 400 -Data @{ error = [String]$script:msg.WebKeywordInvalid }) }
				'changed' { return (New-WebJsonResponse -Status 409 -Data @{ error = [String]$script:msg.WebFileChanged }) }
			}
			return (New-WebJsonResponse -Data @{ ok = $true })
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
		'GET /api/videos' { return (New-WebJsonResponse -Data (Get-WebVideoState -Refresh:([String]$Request.Query['refresh'] -eq '1'))) }
		'GET /api/videos/list' { return (New-WebVideoListResponse) }
		'GET /api/videos/details' { return (New-WebVideoDetailResponse) }
		'GET /api/videos/search' { return (New-WebJsonResponse -Data @{ ids = @(Find-WebVideoText -Text ([String]$Request.Query['text'])) }) }
		'GET /api/videos/detail' {
			$detail = $script:webVideoDetail.Found[[String]$Request.Query['id']]
			return (New-WebJsonResponse -Data @{ text = $(if ($null -ne $detail) { $detail[2] } else { '' }) })
		}
		'GET /api/videos/watch' { return (New-WebJsonResponse -Data (Get-WebWatchRecord)) }
		'POST /api/videos/watch' {
			$status = Save-WebWatchRecord -Data $body
			return (New-WebJsonResponse -Status $status -Data @{ ok = $status -eq 200 })
		}
		'GET /api/remote' {
			if ($isRemote) { return (New-WebJsonResponse -Status 403 -Data @{ error = 'remote' }) }
			return (New-WebJsonResponse -Data @{ urls = @(Get-WebRemoteUrl) })
		}
		'GET /api/stats' {
			# 記録がまだなければ、いまの履歴から作る(新しい版にして、まだ1本もダウンロードしていないとき)
			Initialize-DownloadStats
			return (New-WebJsonResponse -Data (Get-WebStats -Period ([String]$Request.Query['period'])))
		}
		'GET /api/settings' { return (New-WebJsonResponse -Data (Get-WebSettingSchema)) }
		'POST /api/settings' {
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
		'GET /api/diagnosis' { return (New-WebJsonResponse -Data (Get-WebDiagnosis)) }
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
		'POST /api/exit' {
			if ($script:webContainer -or $isRemote) { return (New-WebJsonResponse -Status 403 -Data @{ error = 'not allowed' }) }
			if ($script:webRunning) { return (New-WebJsonResponse -Status 409 -Data @{ error = 'busy' }) }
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
		try {
			$response = Invoke-WebRequestHandler -Request (ConvertTo-WebRequest -Context $context)
			Send-WebResponse -Context $context -Response $response
		} catch {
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
	Stop-WebVideo
	if ($null -ne $Listener) {
		try { $Listener.Stop() ; $Listener.Close() } catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	}
	$script:webContextTask = $null
}

#endregion 待ち受け
