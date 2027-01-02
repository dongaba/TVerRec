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
		サーバー側の処理は、用途ごとに次のファイルへ分割しています。このファイルは、それらを読み込みます。

		- gui_web_job_functions.ps1 ........ 処理(スレッドジョブ)の起動・監視・停止
		- gui_web_setting_functions.ps1 .... 設定画面と、初期設定の案内
		- gui_web_file_functions.ps1 ....... ファイルの編集と、フォルダ
		- gui_web_server_functions.ps1 ..... 要求と応答、要求の振り分け、待ち受け

		このファイル自身には、処理ボタンの定義、全体の状態、実行ログの関数があります。

	.NOTES
		このファイルは、gui_web.ps1から読み込まれます。読み込んだだけでは、何も実行しません。
		initialize.ps1と、user_setting_functions.ps1を、先に読み込んでおく必要があります。
		追加のモジュールは使いません(PowerShellに含まれるHttpListenerとThreadJobだけで動きます)。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#----------------------------------------------------------------------
# 分割した関数ファイルの読み込み
#----------------------------------------------------------------------
. (Join-Path $PSScriptRoot 'gui_web_job_functions.ps1')
. (Join-Path $PSScriptRoot 'gui_web_setting_functions.ps1')
. (Join-Path $PSScriptRoot 'gui_web_file_functions.ps1')
. (Join-Path $PSScriptRoot 'gui_web_server_functions.ps1')
. (Join-Path $PSScriptRoot 'gui_web_connection_functions.ps1')
. (Join-Path $PSScriptRoot 'gui_web_activity_functions.ps1')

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
			メッセージのキーは、ProcessBulkDownloadが個別ダウンロード、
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
		btnRepair   = @{ Script = 'repair_subtitle.ps1' ; Message = 'ProcessRepair' }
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
	# 終わったらPCの電源を切るかどうかと、電源を切る時刻(処理が終わってから決まる)。保存はせず、1回だけ有効
	$script:webPowerOff = $false
	$script:webPowerOffAt = $null
	$script:webExitRequested = $false
	$script:webContextTask = $null
	# このPCのブラウザーに、画面が表示されたかどうか
	$script:webPageShown = $false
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
	$script:webVideoRebuild = $false
	# 視聴済みの番組の移動。Shared(進み具合)とBackground(裏で動く処理。終わればnull)
	$script:webVideoMove = $null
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
	# 画面から使えるようにしたとき(gui_web_tailscale_functions.ps1)。Savedは保存してある内容、Peersは端末を調べた結果、Pendingは許可を待っている端末
	$script:webRemotePort = 0
	$script:webRemoteTargetPort = 0
	$script:webRemoteSaved = @{ Secret = '' ; Host = '' ; Devices = @() }
	$script:webRemotePeers = @{}
	$script:webRemotePending = @{}
	# コンテナの中のTailscale。使っていなければ$null。Socketは、Tailscaleのコマンドがつなぐ先
	$script:webTailnet = $null
	$script:webTailnetSocket = '/tmp/tverrec-tailscaled.sock'
	# つないでいる端末とAIの控え(gui_web_connection_functions.ps1)
	$script:webConnections = @{}
	# ほかの端末とAIの操作の記録(gui_web_activity_functions.ps1)。Noteは、処理している要求のうち記録する内容、Blockedは、断った端末を最後に記録した時刻、Existsは、記録があるかどうか(まだ調べていなければ$null)
	$script:webActivityNote = $null
	$script:webActivityBlocked = @{}
	$script:webActivityExists = $null
	$script:webActivityFailed = $false
	# AI専用の窓口(gui_web_mcp_functions.ps1)。Callsは、最近の操作の時刻、Diagnosingは、AIが診断の結果を待っているかどうか
	$script:webMcpCalls = [System.Collections.Generic.Queue[DateTime]]::new()
	$script:webMcpDiagnosing = $false
	# 実行中の処理が、最後に何かを出力した時刻と、フォルダの空き容量を調べた結果(少しの間、使い回す)
	$script:webActiveAt = $null
	$script:webMcpDisk = $null
	# 個別ダウンロードのURL入力を、処理(スレッドジョブ)と画面の間で受け渡すための入れ物(同じプロセスの中で共有する)
	$script:webBridge = [Hashtable]::Synchronized(@{
			Pending  = $false
			Finished = $false
			Queue    = [System.Collections.Concurrent.ConcurrentQueue[String]]::new()
		})
	# 先に保存するよう頼まれた番組の、エピソードIDの待ち行列(処理と共有する)と、画面とAIに見せるための番組名
	$script:webSaveQueue = [System.Collections.Concurrent.ConcurrentQueue[String]]::new()
	$script:webSaveTitles = @{}
	# AIの便利機能(gui_web_assist_functions.ps1)。Expiringは、配信が終わりそうな番組を調べた結果、Proposalsは、確認を待っているAIからの提案、Subtitleは、字幕を調べている処理
	$script:webExpiring = $null
	# 運営からのお知らせ。Atは、控えを読んだ日時、Itemsは、画面に出すお知らせ、Jobは、取得し直している処理
	$script:webNotice = @{ At = [DateTime]::MinValue ; IsEnabled = $false ; Items = @() ; Job = $null }
	$script:webExpiringJob = $null
	# キーワードごとの番組の数(gui_web_keyword_functions.ps1)。Sharedは、調べている処理と共有する入れ物、Ruleは、ファイルの行の、コメントを除いた内容
	$script:webKeywordCount = @{ Job = $null ; Rule = @{} ; Shared = [Hashtable]::Synchronized(@{ Queue = @() ; AskedAt = [DateTime]::MinValue ; Found = [Hashtable]::Synchronized(@{}) ; IsBlocked = $false }) }
	$script:webProposals = [System.Collections.Generic.List[Object]]::new()
	$script:webSavedEpisode = $null
	$script:webVideoItems = $null
	# 番組の目次と見どころを読み込んだ結果(gui_web_library_functions.ps1)と、画面で見ている番組と位置(gui_web_player_functions.ps1)
	$script:webVideoNotes = @{}
	$script:webNowPlaying = $null
	# AIから聞かれて、番組を探し直した時刻
	$script:webMcpVideoAt = [DateTime]::MinValue
	$script:webSubtitle = @{ Version = '' ; Known = [System.Collections.Concurrent.ConcurrentDictionary[String, Object]]::new() ; Found = [System.Collections.Concurrent.ConcurrentDictionary[String, Object]]::new() ; Shared = @{ Checked = 0 ; Total = 0 ; IsDone = $false ; Stop = $false } ; Background = $null }
	# 処理の進み具合の入れ物(中身は、common_progress_functions.ps1の関数が入れる)
	$script:webProgress = New-WebProgressHolder
	# 実行中のプロセスの一覧(gui_web_process_functions.ps1)。少しの間、使い回す
	$script:webProcessCache = $null
	# ダウンロードの速度の計算(gui_web_process_functions.ps1)。Samplesは、番組ごとの、調べた日時と大きさ、Ratesは、計算した速度、Knownは、調べ終わった分割ファイルの大きさ、NextAtは、次に調べる日時、StartedAtとBackgroundは、裏で調べている処理
	$script:webDownloadRate = @{ Samples = @{} ; Rates = @{} ; Known = @{} ; NextAt = [DateTime]::MinValue ; StartedAt = [DateTime]::MinValue ; Background = $null }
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
# 画面の初期表示に必要な情報
#----------------------------------------------------------------------
function Get-WebInitData {
	<#
		.SYNOPSIS
			画面を表示するときに必要な情報(バージョン、言語、ラベル、処理ボタンの名前など)を返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			version、lang、labels、jobs、os、canOpen、canLauncher、canExit、canRemote、canMcp、container、videoOnly、isRemote、hostName、logLimit、needSetting。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param (
		[Switch]$Remote,
		# Tailscaleで見分けて、許可した端末から開いているとき
		[Switch]$Device,
		# 「番組を見る」だけを許可した端末から開いているとき
		[Switch]$VideoOnly
	)
	$labels = [Ordered]@{}
	foreach ($property in $script:msg.PSObject.Properties) { $labels[$property.Name] = [String]$property.Value }
	return [Ordered]@{
		version     = [String]$script:appVersion
		lang        = [String]$script:webLanguage
		labels      = $labels
		jobs        = @((Get-WebJobDefinition).Keys)
		os          = if ($IsWindows) { 'windows' } elseif ($IsMacOS) { 'macos' } else { 'linux' }
		canOpen     = !$Remote -and (Test-WebDesktopAvailable)
		# 起動用のアイコンは、TVerRecが動いているPCに作るので、ほかの端末とコンテナでは出さない
		canLauncher = !$script:webContainer -and !$Remote -and (Test-WebDesktopAvailable)
		# コンテナは、docker stop で止める(画面から終了しても、再起動の設定ですぐに起動し直すため、終了ボタンを出さない)
		# ほかの端末からは、終了すると起動し直せないので、出さない
		canExit     = !$script:webContainer -and !$Remote
		# 「ほかの端末で開く」の画面を使えるかどうか(合言葉で開いた端末からは、使えない)
		canRemote   = !$VideoOnly -and (!$Remote -or $Device) -and (!$script:webContainer -or (Get-WebTailscalePath))
		# 「AIとつなぐ」の画面を使えるかどうか。コンテナでは、Dockerを動かしているPCのAIだけをつなげる
		canMcp      = !$VideoOnly -and (!$Remote -or $Device)
		# コンテナで動いているかどうか。「Dockerでの違い」のボタンを出す
		container   = [Boolean]$script:webContainer
		videoOnly   = [Boolean]$VideoOnly
		canPowerOff = !$script:webContainer -and !$VideoOnly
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
			gen、seq(返した最後の通し番号)、logs、more、running、status、statusKind、progress、speed(ダウンロードの速度)、input、powerOff、proposals(確認を待っている、AIからの提案の数)、connections(つないでいる端末とAIの数)、moving(視聴済みの番組を移動している途中かどうか)。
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
		gen         = $script:webLogGeneration
		seq         = $lastSeq
		logs        = $logs
		more        = $hasMore
		running     = [String]$script:webRunning
		status      = if ($script:webStatusKey) { [String]$script:msg.($script:webStatusKey) } else { '' }
		statusKind  = [String]$script:webStatusKind
		progress    = Get-WebProgressData
		speed       = Get-WebDownloadSpeedData
		input       = [Boolean]$script:webBridge.Pending
		powerOff    = [Ordered]@{ on = [Boolean]$script:webPowerOff ; sec = Get-WebPowerOffSecond }
		proposals   = $script:webProposals.Count
		connections = Get-WebConnectionCount
		inputDone   = [Boolean]($script:webBridge.Pending -and $script:webBridge.Finished)
		moving      = Test-WebVideoMoving
		notices     = @(Get-WebNotice)
	}
}

#----------------------------------------------------------------------
# 運営からのお知らせ
#----------------------------------------------------------------------
function Get-WebNotice {
	<#
		.SYNOPSIS
			画面の上に出す、運営からのお知らせ、ダウンロードの失敗が続いたときの案内、新しい版のお知らせを返します。

		.DESCRIPTION
			画面は1秒ごとに状態を取りに来るので、控え(db/notice.json)を読むのは1分に1回にします。
			前に取得してから時間が過ぎていれば、裏で取得し直します(画面を止めないため)。新しいお知らせは、次に控えを読んだときから返します。
			新しい版のお知らせは、起動時と、各処理を始めたときに確認した結果(db/update_check.json)から作り、運営からのお知らせの後に並べます。

		.OUTPUTS
			[Object[]]
			id、level、title、body、url。ダウンロードの失敗が続いたときの案内には、actions(ボタン)も付きます。
	#>
	[OutputType([Object[]])]
	Param ()
	if (!(Test-Path Function:Test-TVerRecNoticeEnabled)) { return @() }
	$isEnabled = Test-TVerRecNoticeEnabled
	$now = [DateTime]::Now
	$job = $script:webNotice.Job
	if (($null -ne $job) -and ([String]$job.State -in 'Completed', 'Failed', 'Stopped')) {
		Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
		$script:webNotice.Job = $null
		$script:webNotice.At = [DateTime]::MinValue
	}
	# お知らせの確認の設定が変わったら、1分を待たずに読み直す
	if (([Math]::Abs(($now - $script:webNotice.At).TotalSeconds) -ge 60) -or ($isEnabled -ne $script:webNotice.IsEnabled)) {
		$script:webNotice.At = $now
		$script:webNotice.IsEnabled = $isEnabled
		$script:webNotice.Items = @(@(Get-TVerRecNotice -Now $now) + @(Get-DownloadFailureNotice) + @(Get-TVerRecUpdateNotice))
		if ($isEnabled -and ($null -eq $script:webNotice.Job) -and ($now -ge (Read-TVerRecNoticeCache -Path $script:noticeFilePath).nextCheckAt)) {
			$arguments = @(
				(Join-Path $script:scriptRoot 'functions/tverrec_notice_functions.ps1'), [String]$script:noticeFilePath,
				$(if (Test-Path Variable:Script:noticeUrl) { [String]$script:noticeUrl } else { '' }), $(if (Test-Path Variable:Script:timeoutSec) { [Int]$script:timeoutSec } else { 0 })
			)
			$script:webNotice.Job = Start-ThreadJob -Name 'notice' -ArgumentList $arguments -ScriptBlock {
				. $args[0]
				$script:noticeUrl = $args[2]
				$script:timeoutSec = $args[3]
				Update-TVerRecNoticeCache -Path $args[1] | Out-Null
			}
		}
	}
	return @($script:webNotice.Items)
}

function Hide-WebNotice {
	<#
		.SYNOPSIS
			画面で閉じたお知らせを、控えに残します。閉じたお知らせは、GUIにもCUIにも出しません。

		.DESCRIPTION
			新しい版のお知らせを閉じたときは、その版のお知らせを、画面の上に出さなくなります(起動したときの案内は、これまでどおり出します)。
			ダウンロードの失敗が続いたときの案内を閉じたときは、本数を0に戻します(また続けて失敗したら、出します)。

		.PARAMETER Id
			お知らせの番号。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][String]$Id)
	if (!(Test-Path Function:Test-TVerRecNoticeEnabled)) { return }
	$update = Get-TVerRecUpdateNotice
	if ($update -and ($Id -ceq $update.id)) { Save-TVerRecUpdateCheck -Path $script:updateCheckFilePath -Dismissed (Read-TVerRecUpdateCheck -Path $script:updateCheckFilePath).tag }
	elseif ($Id -ceq 'download-failure') { Save-DownloadFailureCount -Count 0 }
	elseif (Test-TVerRecNoticeEnabled) { Set-TVerRecNoticeDismissed -Path $script:noticeFilePath -Id $Id }
	$script:webNotice.At = [DateTime]::MinValue
}

function Invoke-WebYtdlAction {
	<#
		.SYNOPSIS
			ダウンロードの失敗が続いたときの案内のボタンから、yt-dlpを更新するか、開発版に切り替えます。

		.DESCRIPTION
			自動アップデートが有効なら、設定を変えるだけにします(次に始める処理が、切り替えたyt-dlpを取得するため)。無限一括ダウンロードの実行中も切り替えられます。
			自動アップデートが無効なら、yt-dlpの更新を、処理として始めます。ほかの処理の実行中は始められないので、設定も変えずに断ります。
			案内は、更新できたときに消します。更新に失敗したときは、もう一度押せるように残します。

		.PARAMETER Name
			update(更新する)か、nightly(開発版に切り替える)。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			ok(できたかどうか)とmessage(画面に出す文)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ([Parameter(Mandatory = $true)][ValidateSet('update', 'nightly')][String]$Name)
	$needUpdate = ($Name -eq 'update') -or $script:disableUpdateYoutubedl
	if ($needUpdate -and $script:webRunning) { return [Ordered]@{ ok = $false ; message = [String]$script:msg.WebYtdlBusy } }
	if ($Name -eq 'nightly') {
		$item = @((Get-WebSettingSchema).items).Where({ $_.name -ceq 'preferredYoutubedl' }, 'First')[0]
		$problem = Set-WebProposedSetting -Change @(@{ name = $item.name ; label = $item.label ; from = $item.value ; to = 'yt-dlp-nightly' })
		if ($problem) { return [Ordered]@{ ok = $false ; message = $problem } }
	}
	# 更新を始めたときは、更新できたことを確かめてから案内を消す(Update-WebJobState)
	if ($needUpdate) { Start-WebJob -Name 'ytdlUpdate' | Out-Null }
	else { Save-DownloadFailureCount -Count 0 }
	$script:webNotice.At = [DateTime]::MinValue
	return [Ordered]@{ ok = $true ; message = [String]$(if ($needUpdate) { $script:msg.WebYtdlStarted } else { $script:msg.WebYtdlNightly }) }
}

#----------------------------------------------------------------------
# 処理の進み具合の入れ物
#----------------------------------------------------------------------
function New-WebProgressHolder {
	<#
		.SYNOPSIS
			処理(スレッドジョブ)が進み具合を書き込み、画面に返すときに読む入れ物を作ります。

		.OUTPUTS
			[Hashtable]
			Current(進み具合。なければ$null)、StopAfterRound(連続実行を、1周の終わりで止めるかどうか)、Titles(ダウンロードを始めた番組の、エピソードIDとファイル名)。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '入れ物を作るだけ')]
	[OutputType([Hashtable])]
	Param ()
	return [Hashtable]::Synchronized(@{ Current = $null ; StopAfterRound = $false ; Titles = [System.Collections.Concurrent.ConcurrentDictionary[String, String]]::new() })
}

#----------------------------------------------------------------------
# 処理の進み具合
#----------------------------------------------------------------------
function Get-WebProgressData {
	<#
		.SYNOPSIS
			実行中の処理の進み具合と、終了の見込みを返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			text(処理の名前)、count(「何件目/全体の件数」)、rate(0から1)、endAt(終了か次の開始の見込み。1970年からのミリ秒。分からなければ$null)、waiting(次の開始を待っているか)。
			実行中でないとき、強制停止を要求したとき、進み具合の分からない処理のときは、$null。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$progress = $script:webProgress.Current
	if (!$script:webRunning -or $script:webForceStopRequested -or ($null -eq $progress)) { return $null }
	return [Ordered]@{
		text    = [String]$progress.Text
		count   = [String]$progress.Count
		rate    = [Double]$progress.Rate
		endAt   = if ($progress.EndAt) { [DateTimeOffset]::new($progress.EndAt).ToUnixTimeMilliseconds() } else { $null }
		waiting = [Boolean]$progress.IsWaiting
	}
}

#endregion 画面に返す内容
