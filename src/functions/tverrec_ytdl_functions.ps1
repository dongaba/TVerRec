###################################################################################
#
#		TVerRec固有関数スクリプト(youtube-dlの起動、プロセス数の取得、終了待機)
#
###################################################################################
<#
	.SYNOPSIS
		youtube-dlの起動、プロセス数の取得、終了待機の関数を定義します。

	.NOTES
		このファイルはtverrec_functions.ps1から読み込まれます。
		単体で読み込まず、tverrec_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#region youtube-dl関連
#----------------------------------------------------------------------
# youtube-dlの共通引数の生成
#----------------------------------------------------------------------
function Get-YtdlCommonArgument {
	<#
		.SYNOPSIS
			TVer/TVer以外で共通のyoutube-dl引数を生成します。

		.PARAMETER BaseArgs
			呼び出し元ごとの基本引数を指定します。

		.PARAMETER SaveDir
			保存先ディレクトリ(home:付き)を指定します。

		.PARAMETER TempDir
			作業ディレクトリ(temp:付き)を指定します。

		.OUTPUTS
			[String[]]
			youtube-dlの引数の配列。
	#>
	[OutputType([String[]])]
	Param (
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()]$BaseArgs,
		[Parameter(Mandatory = $true)][String]$SaveDir,
		[Parameter(Mandatory = $true)][String]$TempDir
	)
	$ytdlCommonArgs = @(
		$BaseArgs
		('--concurrent-fragments {0}' -f $script:parallelDownloadNumPerFile)
		('--add-header {0}' -f $script:ytdlHttpHeader)
		('--paths "{0}"' -f $SaveDir)
		('--paths "{0}"' -f $TempDir)
		('--ffmpeg-location "{0}"' -f $script:ffmpegPath)
	)
	# * yt-dlpはOS・アーキテクチャごとの配置先に置くため、bin直下の共通のプラグインを明示して読み込ませる(yt-dlp・yt-dlp-nightlyのときだけ)
	$ytdlCommonArgs += @(Get-YtdlPluginArgument -AsCommandLine)
	if ($script:proxyUrl) { $ytdlCommonArgs += ('--geo-verification-proxy {0}' -f $script:proxyUrl) }
	if (($script:ytdlRandomIp) -and (!$script:proxyUrl)) { $ytdlCommonArgs += ('--xff "{0}/32"' -f $script:jpIP) }
	if ($script:rateLimit -notin @(0, '')) {
		# yt-dlpの--limit-rateは、同時にダウンロードする断片(スレッド)ごとの上限のため、設定値(Mbps)を同時ダウンロード数で割り、1スレッドあたりのバイト/秒で渡す
		# * 整数のMB/s(M)に切り上げると、設定値が小さいときに何倍もの速度が出る(同時数10なら80Mbps未満にできない)ため、単位なしのバイト/秒で渡す
		# * 同時ダウンロード数が0・空(設定の誤り)だとゼロ除算になるため、1未満なら1として計算する
		$parallelNum = [Math]::Max(1, [Int]$script:parallelDownloadNumPerFile)
		$rateLimit = [Int64][Math]::Ceiling([Double]$script:rateLimit * 1000000 / 8 / $parallelNum)
		$ytdlCommonArgs += ('--limit-rate {0}' -f $rateLimit)
	}
	return $ytdlCommonArgs
}

#----------------------------------------------------------------------
# youtube-dlに渡すディレクトリパスの整形
#----------------------------------------------------------------------
function Format-YtdlDirPath {
	<#
		.SYNOPSIS
			youtube-dlの--pathsに渡すディレクトリパスを整形します。

		.DESCRIPTION
			Windowsで「D:」のようなドライブ名だけのパスが指定された場合、
			ドライブのカレントディレクトリではなくルートを指すよう、末尾に「\\」を付けます。
			(「\」1文字だと、直後の「"」がエスケープされてしまうため「\\」とします)
			それ以外のパスやWindows以外の環境では、そのまま返します。

		.PARAMETER Path
			整形するディレクトリパスを指定します。

		.OUTPUTS
			[String]
			整形後のディレクトリパス。

		.EXAMPLE
			Format-YtdlDirPath -Path 'D:'
	#>
	[OutputType([String])]
	Param ([AllowEmptyString()][String]$Path)
	if ($IsWindows -and ($Path.Length -gt 0) -and ($Path[-1] -eq ':')) { return ('{0}\\' -f $Path) }
	return $Path
}

#----------------------------------------------------------------------
# youtube-dlのmp4用(マージ・埋め込み)引数の生成
#----------------------------------------------------------------------
function Get-YtdlMp4Argument {
	<#
		.SYNOPSIS
			mp4出力時のマージ形式と、サムネイル・字幕・メタデータ埋め込みの引数を生成します。

		.OUTPUTS
			[String[]]
			youtube-dlの引数の配列。
	#>
	[OutputType([String[]])]
	Param ()
	$ytdlMp4Args = @('--merge-output-format mp4 --embed-chapters')
	if ($script:embedThumbnail) { $ytdlMp4Args += '--embed-thumbnail' }
	$workDir = Format-YtdlDirPath -Path $script:downloadWorkDir
	$ytdlMp4Args += @('subtitle', 'thumbnail', 'chapter', 'description').ForEach{ '--paths "{0}:{1}"' -f $_, $workDir }
	if ($script:embedSubtitle) { $ytdlMp4Args += '--sub-langs all --convert-subs srt --embed-subs' }
	if ($script:embedMetatag) { $ytdlMp4Args += '--embed-metadata' }
	return $ytdlMp4Args
}

#----------------------------------------------------------------------
# スクリプト終了時にバックグラウンドジョブを停止する処理の登録
#----------------------------------------------------------------------
function Register-JobCleanup {
	<#
		.SYNOPSIS
			ジョブ一覧($script:jobList)を初期化し、PowerShellの終了時にバックグラウンドジョブを停止・削除する処理を登録します。

		.DESCRIPTION
			PowerShellの終了時(PowerShell.Exitingイベント)に、このセッションのジョブ(youtube-dlのタイムアウト監視ジョブなど)を強制停止して削除します。
			* -Actionのスクリプトブロックは別モジュールのスコープで実行され、$script:jobListを参照できないため、Get-Jobで対象を取得します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.EXAMPLE
			Register-JobCleanup
	#>
	[OutputType([Void])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$script:jobList = @()
	# * ループ処理などで繰り返し呼ばれても購読が増え続けないよう、登録済みの購読を解除してから登録する
	Get-EventSubscriber -SourceIdentifier 'PowerShell.Exiting' -ErrorAction SilentlyContinue | Unregister-Event -Force -ErrorAction SilentlyContinue
	Register-EngineEvent PowerShell.Exiting -Action {
		# * Get-Jobにはこのイベント購読自身のジョブ(PSEventJob)も含まれる。
		# * それをRemove-Jobで破棄すると、終了処理で購読を解除する際に破棄済みのジョブを操作してPSObjectDisposedExceptionでプロセスが異常終了するため除外する
		$jobs = @(Get-Job | Where-Object { $_ -isnot [System.Management.Automation.PSEventJob] })
		$jobs | Stop-Job -ErrorAction SilentlyContinue
		$jobs | Remove-Job -Force -ErrorAction SilentlyContinue
	} | Out-Null
}

#----------------------------------------------------------------------
# youtube-dlプロセスの起動とタイムアウト監視(デバッグモード以外)
#----------------------------------------------------------------------
function Start-YtdlProcess {
	<#
		.SYNOPSIS
			youtube-dlプロセスを起動し、必要に応じてタイムアウト監視ジョブを開始します。

		.PARAMETER ArgumentString
			youtube-dlに渡す引数の文字列を指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][String]$ArgumentString)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$startProcessParams = @{
		FilePath     = $script:ytdlPath
		ArgumentList = $ArgumentString
		PassThru     = $true
	}
	if ($IsWindows -and ($script:windowShowStyle -ne 'Hidden')) { $startProcessParams.WindowStyle = $script:windowShowStyle }
	else {
		if ($IsWindows -and ($script:windowShowStyle -eq 'Hidden')) { $startProcessParams.WindowStyle = $script:windowShowStyle }
		$randomNum = -join (1..16 | ForEach-Object { Get-Random -Minimum 0 -Maximum 10 })
		$logFiles = @(
			@{ Path = $script:ytdlStdOutLogPath; Redirect = 'RedirectStandardOutput' },
			@{ Path = $script:ytdlStdErrLogPath; Redirect = 'RedirectStandardError' }
		)
		foreach ($logFile in $logFiles) {
			$logFilePath = $logFile.Path.Replace('.log', ('_{0}.log' -f $randomNum))
			try { New-Item -Path $logFilePath -ItemType File -Force -ErrorAction Stop | Out-Null }
			catch { Write-Warning ($script:msg.FfmpegErrFileInitializeFailed) ; return }
			$startProcessParams[$logFile.Redirect] = $logFilePath
		}
	}
	if ($script:ytdlTimeoutSec -ne 0) {
		try {
			# youtube-dl プロセスを起動
			$ytdlProcess = Start-Process @startProcessParams
			$processId = $ytdlProcess.Id
			$ytdlProcess.Handle | Out-Null
			Write-Debug ('youtube-dl Process ID: {0}' -f $processId)
			# 起動したプロセスの開始時刻(UTCのTicks)を取得し、監視ジョブがPIDの再利用で別のプロセスを監視・強制終了しないようにする
			# * 取得できないのは、ほぼ起動直後にプロセスが終了した場合のため、監視は不要。別のプロセスを誤って強制終了しないよう、監視ジョブを作らない
			try { $processStartTicks = $ytdlProcess.StartTime.ToUniversalTime().Ticks }
			catch { Write-Debug ('youtube-dl StartTime unavailable: {0}' -f $_.Exception.Message) ; return }
			# タイムアウト監視ジョブを開始
			$monitorJob = Start-Job -ScriptBlock {
				Param ($processId, $timeoutSeconds, $timeoutMessage, $processStartTicks)
				# PIDが存在し、かつ開始時刻が起動したyt-dlpと同じ間だけ、監視対象とみなす(PIDが別のプロセスに再利用されたら対象外)
				# * 開始時刻はOSによってプロセスごとに計算され、わずかにずれることがあるため、1秒未満の差は同じとみなす
				function Test-TargetProcess {
					$p = Get-Process -Id $processId -ErrorAction SilentlyContinue
					if (!$p) { return $false }
					try { $ticks = $p.StartTime.ToUniversalTime().Ticks } catch { return $false }
					return ([Math]::Abs($ticks - [Int64]$processStartTicks) -lt [TimeSpan]::TicksPerSecond)
				}
				$startTime = Get-Date
				while (Test-TargetProcess) {
					# 指定時間が経過したら強制終了(直前にもう一度、同じプロセスかを確認する)
					if ((New-TimeSpan -Start $startTime -End (Get-Date)).TotalSeconds -ge $timeoutSeconds) {
						if (Test-TargetProcess) {
							# * 警告は、強制終了の前に出す(この警告は、Receive-YtdlMonitorJobが取り出して表示する)
							#   強制終了のコマンドが標準出力に文字を書くと(Windowsのtaskkillは、結果を標準出力に書く)、ジョブと本体の間の通信に混ざってジョブが失敗し、それ以降に出した警告は本体に届かないため
							Write-Warning $timeoutMessage
							if ($IsWindows) { Start-Process -FilePath 'taskkill' -ArgumentList "/F /T /PID $processId" -NoNewWindow -Wait }
							else {
								# * Stop-Processでは、yt-dlpだけが終了し、yt-dlpが起動したプロセス(後処理中のffmpegなど)は残って動き続けるため、子孫もまとめて終了する
								$targetProcess = Get-Process -Id $processId -ErrorAction SilentlyContinue
								if ($targetProcess) { $targetProcess.Kill($true) }
							}
						}
						break
					}
					Start-Sleep -Seconds 1
				}
				exit
			} -ArgumentList $processId, $script:ytdlTimeoutSec, ($script:msg.TerminateDueToTimeout -f 'youtube-dl', $script:ytdlTimeoutSec), $processStartTicks
			# ジョブIDを変数に追加
			$script:jobList += $monitorJob.Id
		} catch { Write-Warning ($script:msg.ExecFailed -f 'youtube-dl') ; return }
	} else {
		try {
			$ytdlProcess = Start-Process @startProcessParams
			$processId = $ytdlProcess.Id
			$ytdlProcess.Handle | Out-Null
			Write-Debug ('youtube-dl Process ID: {0}' -f $processId)
		} catch { Write-Warning ($script:msg.ExecFailed -f 'youtube-dl') ; return }
	}
}

#----------------------------------------------------------------------
# 実在する名前のパスへの解決
#----------------------------------------------------------------------
function Resolve-ExistingPath {
	<#
		.SYNOPSIS
			指定したパスを、ファイルシステム上に実在する名前(Unicodeの正規化形式を含む)のパスに解決して返します。

		.DESCRIPTION
			同じSMB共有をMac・Linux・Windowsから使うと、Macが作成した濁点・半濁点を含む名前は分解形式(NFD)で保存され、
			WindowsやLinuxが作成した名前は合成形式(NFC)のままになります(どちらのOSも名前を正規化しません)。
			このとき、合成形式(NFC)のパスは、存在確認(stat)が通る場合でも、ファイルを開く・削除するなどの処理に失敗することがあります。
			そのため、パスの各階層について、親ディレクトリの一覧から正規化後に同じ名前のものを探し、
			一覧に実際に出てくる名前を使ったパスを返します(一覧と完全に一致する名前があれば、それを優先します)。
			次の場合は、指定のパスをそのまま返します。
			- パスがASCII文字だけの場合(正規化の違いによる問題が起きないため)
			- 親ディレクトリが存在しない場合
			同じ名前が見つからない場合は、親ディレクトリだけを実在する名前に解決したパスを返します。

		.PARAMETER Path
			ファイルまたはディレクトリのパスを指定します。
			区切り文字は「/」です。Windowsでは「\」も使えます。

		.OUTPUTS
			[String]
			実在する名前のパス。見つからなければ指定のパス。
			区切り文字は、指定のパスで使われているものをそのまま使います(Windowsで「\」と「/」が混ざらないようにするため)。
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if ($Path -cmatch '^[\x00-\x7F]*$') { return $Path }
	# * Split-Pathは、Windowsでは区切り文字を「\」に変えてしまい、「/」で指定したパスと「\」が混ざるため使わない
	# * macOS・Linuxでは「\」はファイル名に使える文字のため、区切り文字として扱わない
	$separators = if ($IsWindows) { [Char[]]@('/', '\') } else { [Char[]]@('/') }
	$trimmedPath = $Path.TrimEnd($separators)
	$sepIndex = $trimmedPath.LastIndexOfAny($separators)
	if (($trimmedPath.Length -eq 0) -or ($sepIndex -lt 0)) { return $Path }
	$separator = $trimmedPath[$sepIndex]
	$leaf = $trimmedPath.Substring($sepIndex + 1)
	$parent = $trimmedPath.Substring(0, $sepIndex)
	# * ルート(「/」や「C:\」)が親の場合は、区切り文字も含めて親とする(「C:」だけではカレントディレクトリを指すため)
	if (($parent.Length -eq 0) -or $parent.EndsWith(':')) { $parent = $trimmedPath.Substring(0, $sepIndex + 1) }
	$resolvedParent = Resolve-ExistingPath -Path $parent
	if (!(Test-Path -LiteralPath $resolvedParent -PathType Container)) { return $Path }
	$leafNfc = $leaf.Normalize([System.Text.NormalizationForm]::FormC)
	$matchedName = $null
	try {
		foreach ($entry in [System.IO.Directory]::EnumerateFileSystemEntries($resolvedParent)) {
			$name = [System.IO.Path]::GetFileName($entry)
			if ($name -ceq $leaf) { $matchedName = $name ; break }
			if (($null -eq $matchedName) -and ($name.Normalize([System.Text.NormalizationForm]::FormC) -ceq $leafNfc)) { $matchedName = $name }
		}
	} catch { Write-Verbose $_.Exception.Message }
	if ($null -eq $matchedName) {
		# 同じ名前がなくても、親ディレクトリが実在する名前に解決できていれば、それを使ったパスを返す(これから作成・移動する先のため)
		if ($resolvedParent -ceq $parent) { return $Path }
		return ('{0}{1}{2}' -f $resolvedParent.TrimEnd($separators), $separator, $leaf)
	}
	return ('{0}{1}{2}' -f $resolvedParent.TrimEnd($separators), $separator, $matchedName)
}

#----------------------------------------------------------------------
# youtube-dlプロセスの起動
#----------------------------------------------------------------------
function Invoke-Ytdl {
	<#
		.SYNOPSIS
			youtube-dlを使用してTVer番組をダウンロードします。

		.DESCRIPTION
			youtube-dlを使用してTVer番組をダウンロードし、指定された形式で保存します。
			プロキシ設定、レート制限、字幕埋め込みなどのオプションをサポートします。

		.PARAMETER videoInfo
			ダウンロードする番組の情報を含むオブジェクトを指定します。この関数は内容を読み取るだけで、変更しません。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.EXAMPLE
			Invoke-Ytdl -videoInfo $videoInfo

		.NOTES
			この関数は以下の処理を行います：
			1. ダウンロード用の一時ディレクトリと保存ディレクトリを設定
			2. youtube-dlの引数を構築（プロキシ、レート制限、字幕設定など）
			3. 既存ファイルの削除とリネーム用のコマンドを設定
			4. youtube-dlプロセスを起動し、タイムアウト監視を開始
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$videoInfo)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	Invoke-StatisticsCheck -Operation 'download'
	$tmpDir = ('temp:{0}' -f (Format-YtdlDirPath -Path $script:downloadWorkDir))
	# macOSのSMB共有で、ディレクトリが分解形式(NFD)で存在する場合に、実在する名前を使う(使わないとyt-dlpがディレクトリ作成に失敗する)
	$fileDir = Resolve-ExistingPath -Path $videoInfo.fileDir
	# 既存の同名ファイルも、分解形式(NFD)で保存されていれば実在する名前で削除する(削除できないと、リネームが「すでに存在します」で失敗する)
	$filePath = Resolve-ExistingPath -Path $videoInfo.filePath
	$saveDir = ('home:{0}' -f $fileDir)

	$ytdlArgs = @(Get-YtdlCommonArgument -BaseArgs $script:ytdlBaseArgs -SaveDir $saveDir -TempDir $tmpDir)
	if ($script:videoContainerFormat -eq 'mp4') { $ytdlArgs += Get-YtdlMp4Argument }

	$pwshRemoveIfExists = 'Remove-Item -LiteralPath ''{0}'' -Force -ErrorAction SilentlyContinue' -f $filePath.Replace("'", "''")
	$ytdlTempOutFile = ('{0}/{1}.{2}' -f $fileDir.Replace("'", "''"), $videoInfo.episodeID, $script:videoContainerFormat)
	# リネーム失敗を握りつぶさず、エラー内容をyoutube-dlの標準エラー出力(ログ)に残す。$記号はシェルに展開されるため使わない
	$pwshRenameFile = 'Rename-Item -LiteralPath ''{0}'' -NewName ''{1}'' -Force -ErrorAction Continue' -f $ytdlTempOutFile, $videoInfo.fileName.Replace("'", "''")
	$ytdlExecArg = 'pwsh -Command \"{0} ; {1}\"' -f $pwshRemoveIfExists, $pwshRenameFile
	$ytdlArgs += ('--exec "after_video:{0}"' -f $ytdlExecArg)
	$ytdlArgs += $script:ytdlOption, $videoInfo.episodePageURL, ('--output "{0}.{1}"' -f $videoInfo.episodeID, $script:videoContainerFormat)

	$ytdlArgsString = $ytdlArgs -join ' '
	Write-Debug ($script:msg.ExecCommand -f 'youtube-dl', $script:ytdlPath, $ytdlArgsString)

	if ((Test-Path Variable:Script:debugMode) -and $script:debugMode) {
		$startProcessParams = @{
			FilePath               = $script:ytdlPath
			ArgumentList           = $ytdlArgsString
			PassThru               = $true
			Wait                   = $true
			NoNewWindow            = $true
			RedirectStandardOutput = $script:ytdlStdOutLogPath
			RedirectStandardError  = $script:ytdlStdErrLogPath
		}
		Write-Output 'youtube-dlの実行中...'
		$ytdlProcess = $null ; $stdOutContent = $null ; $stdErrContent = $null	# * 起動に失敗したときもfinallyで参照できるようにする
		try {
			$ytdlProcess = Start-Process @startProcessParams
			$ytdlProcess.Handle | Out-Null
			if ($IsWindows) {
				$stdOutContent = [System.Text.Encoding]::GetEncoding(932).GetString([System.IO.File]::ReadAllBytes($script:ytdlStdOutLogPath))
				$stdErrContent = [System.Text.Encoding]::GetEncoding(932).GetString([System.IO.File]::ReadAllBytes($script:ytdlStdErrLogPath))
			} else {
				$stdOutContent = Get-Content -Path $script:ytdlStdOutLogPath -Encoding UTF8
				$stdErrContent = Get-Content -Path $script:ytdlStdErrLogPath -Encoding UTF8
			}
		} catch { Write-Warning ($script:msg.ExecFailed -f 'youtube-dl') }
		finally {
			Write-Output $stdOutContent
			Write-Output $stdErrContent
			if ($ytdlProcess) { Write-Output ('Exit Code: {0}' -f $ytdlProcess.ExitCode) }
		}
	} else {
		Start-YtdlProcess -ArgumentString $ytdlArgsString
	}

	Remove-Variable -Name tmpDir, saveDir, ytdlArgs, ytdlArgsString, ytdlExecArg, pwshRemoveIfExists, pwshRenameFile, startProcessParams, ytdlProcess -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# youtube-dlプロセスの起動 (TVer以外のサイトへの対応)
#----------------------------------------------------------------------
function Invoke-NonTverYtdl {
	<#
		.SYNOPSIS
			youtube-dlを使用してTVer以外のサイトから動画をダウンロードします。

		.DESCRIPTION
			youtube-dlを使用してTVer以外のサイトから動画をダウンロードし、
			指定された形式で保存します。プロキシ設定やレート制限などの
			オプションをサポートします。

		.PARAMETER videoPageURL
			ダウンロードする動画のページURLを指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.EXAMPLE
			Invoke-NonTverYtdl -URL 'https://example.com/video'

		.NOTES
			この関数は以下の処理を行います：
			1. ダウンロード用の一時ディレクトリと保存ディレクトリを設定
			2. youtube-dlの引数を構築（プロキシ、レート制限など）
			3. 既存ファイルの削除とリネーム用のコマンドを設定
			4. youtube-dlプロセスを起動
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][Alias('URL')][String]$videoPageURL)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	Invoke-StatisticsCheck -Operation 'nontver'
	$tmpDir = ('temp:{0}' -f (Format-YtdlDirPath -Path $script:downloadWorkDir))
	$saveDir = ('home:{0}' -f (Format-YtdlDirPath -Path $script:downloadBaseDir))
	$saveFile = ('{0}' -f $script:ytdlNonTVerFileName)

	$ytdlArgs = @(Get-YtdlCommonArgument -BaseArgs $script:nonTVerYtdlBaseArgs -SaveDir $saveDir -TempDir $tmpDir)
	$ytdlArgs += Get-YtdlMp4Argument
	$ytdlArgs += $script:ytdlOption, "$videoPageURL", "--output `"$saveFile`""
	$ytdlArgsString = $ytdlArgs -join ' '
	Write-Debug ($script:msg.ExecCommand -f 'youtube-dl', $script:ytdlPath, $ytdlArgsString)
	Start-YtdlProcess -ArgumentString $ytdlArgsString
	Remove-Variable -Name videoPageURL, tmpDir, saveDir, saveFile, ytdlArgs, ytdlArgsString -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# 実行ファイルのパスごとのプロセス数を取得
#----------------------------------------------------------------------
function Get-ProcessCountByPath {
	<#
		.SYNOPSIS
			指定した実行ファイルから起動されているプロセスの数を取得します。

		.DESCRIPTION
			プロセス名ではなく実行ファイルのパスで絞り込んでプロセス数を数えます。
			TVerRec以外が起動している同名のプロセス(別途起動したyt-dlpやffmpegなど)を数えないために使用します。
			Windows: Get-Processの結果のPathが一致するものを数えます。
			Linux: /proc/<PID>/cmdlineのコマンドラインを参照します。(psコマンドが無い環境でも動作)
			macOS: ps -axo args= のコマンドラインを参照します。
			コマンドラインの先頭が実行ファイルのパスであるものだけを数え、
			他のプロセスの引数にパスが含まれているだけのものは数えません。

		.PARAMETER Path
			実行ファイルのパスを指定します。

		.PARAMETER AllowInterpreter
			指定すると、`python3 <Path>`のようにインタープリタ経由で起動されたプロセスも数えます。
			yt-dlpのようにPythonスクリプトとして実行される場合に使用します。

		.OUTPUTS
			[Int]
			該当するプロセスの数。取得できない場合は0。
	#>
	[OutputType([Int])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Switch]$AllowInterpreter
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	try {
		$fullPath = [IO.Path]::GetFullPath($Path)
		$processName = [IO.Path]::GetFileNameWithoutExtension($fullPath)
		if ($IsWindows) {
			return @(Get-Process -ErrorAction Ignore -Name $processName).Where({ $_.Path -and [String]::Equals($_.Path, $fullPath, [StringComparison]::OrdinalIgnoreCase) }).Count	# * @()で囲まないとプロセスが0/1個のときStrictModeで例外になる
		}
		if ($IsLinux) {
			$cmdLines = foreach ($procDir in [IO.Directory]::GetDirectories('/proc')) {
				if ([IO.Path]::GetFileName($procDir) -notmatch '^\d+$') { continue }
				try { [IO.File]::ReadAllText((Join-Path $procDir 'cmdline')).Replace([Char]0, ' ').TrimEnd() } catch { continue }	# * 取得中に終了したプロセスは無視する
			}
		} elseif ($IsMacOS) {
			$cmdLines = & ps -axo 'args=' 2>$null
		} else {
			Write-Debug ($script:msg.GetDownloadProcNumFailed)
			return 0
		}
		$candidates = @($Path, $fullPath | Select-Object -Unique)
		$count = 0
		foreach ($cmdLine in @($cmdLines)) {
			if (!$cmdLine) { continue }
			foreach ($candidate in $candidates) {
				if ($cmdLine -ceq $candidate -or $cmdLine.StartsWith($candidate + ' ', [StringComparison]::Ordinal)) { $count++ ; break }
				if ($AllowInterpreter -and $cmdLine -match ('^\S*python\S*\s+{0}(\s|$)' -f [RegEx]::Escape($candidate))) { $count++ ; break }
			}
		}
		return $count
	} catch { Write-Debug ($script:msg.GetDownloadProcNumFailed) ; return 0 }
}

#----------------------------------------------------------------------
# youtube-dlのプロセスカウントを取得
#----------------------------------------------------------------------
function Get-YtdlProcessCount {
	<#
		.SYNOPSIS
			現在実行中のyoutube-dlプロセスの数を取得します。

		.DESCRIPTION
			現在実行中のyoutube-dlプロセスの数を取得します。
			TVerRecが使用する実行ファイル(`$script:ytdlPath`)から起動されたプロセスだけを数えます。

		.OUTPUTS
			[Int]
			実行中のyoutube-dlプロセスの数。

		.NOTES
			この関数は以下の処理を行います：
			1. Get-ProcessCountByPathで実行ファイルのパスが一致するプロセスをカウント
			2. Windows: プロセスの数を2で割って返す
			3. Linux/macOS: プロセスの数をそのまま返す
	#>
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	try {
		$count = Get-ProcessCountByPath -Path $script:ytdlPath -AllowInterpreter
		if ($IsWindows) { return [Int][Math]::Round($count / 2, [MidpointRounding]::AwayFromZero) }	# * Windowsでは1回の実行で2プロセス(親子)になる
		return $count
	} catch { Write-Debug ($script:msg.GetDownloadProcNumFailed) ; return 0 }
}

#----------------------------------------------------------------------
# ffmpegプロセス数の取得
#----------------------------------------------------------------------
function Get-FfmpegProcessCount {
	<#
		.SYNOPSIS
			現在実行中のffmpegプロセスの数を取得します。

		.DESCRIPTION
			現在実行中のffmpegプロセスの数を取得します。
			TVerRecが使用する実行ファイル(`$script:ffmpegPath`)から起動されたプロセスだけを数えます。

		.OUTPUTS
			[Int]
			実行中のffmpegプロセスの数。

		.NOTES
			この関数は以下の処理を行います：
			1. Get-ProcessCountByPathで実行ファイルのパスが一致するプロセスをカウントして返す
	#>
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	try { return Get-ProcessCountByPath -Path $script:ffmpegPath }
	catch { Write-Debug ($script:msg.GetDownloadProcNumFailed) ; return 0 }
}

#----------------------------------------------------------------------
# タイムアウト監視ジョブの警告の表示
#----------------------------------------------------------------------
function Receive-YtdlMonitorJob {
	<#
		.SYNOPSIS
			タイムアウト監視ジョブが出した警告を表示し、終了した監視ジョブを片付けます。

		.DESCRIPTION
			タイムアウト監視ジョブ(Start-YtdlProcessがStart-Jobで作るジョブ)が出した警告は、ジョブの中にたまるだけで、そのままでは画面に表示されません。
			ジョブ一覧($script:jobList)のジョブにたまった警告を取り出して、呼び出し元の警告として出し直します。
			終了したジョブは削除して、ジョブ一覧から外します。実行中のジョブは、ジョブ一覧に残します。
			* Receive-Jobは使わない。Receive-Jobは、ジョブの警告をホストに直接書くため、
			  GUIのように、処理をスレッドジョブの中で動かして、その警告ストリームを受け取る呼び出し元には届かない

		.PARAMETER Wait
			指定すると、監視ジョブが終了するのを待ってから、警告を取り出します。
			監視ジョブは、youtube-dlのプロセスが終了すると、1秒ほどで終了します。
			すべてのyoutube-dlのプロセスが終了したあとに、最後の警告を取りこぼさないために使用します。

		.PARAMETER TimeoutSec
			Waitを指定したときに、監視ジョブの終了を待つ最大の秒数を指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.EXAMPLE
			Receive-YtdlMonitorJob

		.EXAMPLE
			Receive-YtdlMonitorJob -Wait
	#>
	[OutputType([Void])]
	Param (
		[Switch]$Wait,
		[Int32]$TimeoutSec = 10
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# * ジョブ一覧は、Register-JobCleanupを呼ぶまで定義されない。また、ジョブ一覧のIDのジョブが、もう残っていないこともある
	$jobs = @()
	if (Test-Path -Path 'Variable:Script:jobList') {
		$jobs = @(@($script:jobList) | Where-Object { $null -ne $_ } | ForEach-Object { Get-Job -Id $_ -ErrorAction SilentlyContinue })
	}
	if ($Wait -and ($jobs.Count -gt 0)) { $jobs | Wait-Job -Timeout $TimeoutSec | Out-Null }
	$runningJobIds = @()
	foreach ($job in $jobs) {
		# * 終了したかどうかは、警告を取り出す前に調べる(取り出したあとで調べると、その間に終了したジョブの警告を、表示しないまま削除してしまうため)
		$isFinished = [String]$job.State -in 'Completed', 'Failed', 'Stopped'
		# * Start-Jobのジョブでは、警告は子ジョブにたまる
		foreach ($childJob in @($job.ChildJobs)) {
			foreach ($warningRecord in @($childJob.Warning.ReadAll())) { Write-Warning $warningRecord.Message }
		}
		if ($isFinished) { Remove-Job -Job $job -Force -ErrorAction SilentlyContinue }
		else { $runningJobIds += $job.Id }
	}
	$script:jobList = $runningJobIds
}

#----------------------------------------------------------------------
# youtube-dlのプロセスが終わるまで待機
#----------------------------------------------------------------------
function Wait-DownloadCompletion () {
	<#
		.SYNOPSIS
			youtube-dlプロセスが終了するまで待機します。

		.DESCRIPTION
			youtube-dlプロセスが終了するまで待機します。
			1分ごとにプロセス数を確認し、すべてのプロセスが終了するまで待機します。
			確認のたびと、すべてのプロセスが終了したあとに、タイムアウト監視ジョブが出した警告を表示します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.NOTES
			この関数は以下の処理を行います：
			1. 現在のyoutube-dlプロセス数を取得
			2. プロセス数が0になるまで1分ごとに確認
			3. プロセス数をコンソールに表示
			4. タイムアウト監視ジョブが出した警告を表示(確認のたびと、すべてのプロセスが終了したあと)
	#>
	[OutputType([Void])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$ytdlCount = [Int](Get-YtdlProcessCount)
	<# * ffmpegでのダウンロード機能を有効化時に必要
		$ffmpegCount = [Int](Get-FfmpegProcessCount)
		while (($ytdlCount + $ffmpegCount) -ne 0) {
	#>
	while ($ytdlCount -ne 0) {
		# Write-Information ($script:msg.NumDownloadProc -f (Get-Date), ($ytdlCount + $ffmpegCount))
		Write-Information ($script:msg.NumDownloadProc -f (Get-Date), $ytdlCount)
		Start-Sleep -Seconds 60
		# タイムアウトで強制終了したものがあれば、その警告を表示
		Receive-YtdlMonitorJob
		$ytdlCount = [Int](Get-YtdlProcessCount)
		<# * ffmpegでのダウンロード機能を有効化時に必要
			# $ffmpegCount = [Int](Get-FfmpegProcessCount)
		#>
	}
	# 監視ジョブの終了を待って、残っている警告を表示
	Receive-YtdlMonitorJob -Wait
	Remove-Variable -Name ytdlCount -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# youtube-dlプロセスの確認と待機
#----------------------------------------------------------------------
function Wait-YtdlProcess {
	<#
		.SYNOPSIS
			youtube-dlプロセスの数を確認し、指定された数以下になるまで待機します。

		.DESCRIPTION
			youtube-dlプロセスの数を監視し、指定された並列ダウンロード数以下になるまで
			待機します。定期的にプロセス数を表示しながら、10秒間隔でチェックします。
			チェックのたびに、タイムアウト監視ジョブが出した警告を表示します。

		.PARAMETER parallelDownloadFileNum
			並列ダウンロードの最大数を指定します。

		.EXAMPLE
			Wait-YtdlProcess -parallelDownloadFileNum 3

		.NOTES
			この関数は以下の処理を行います：
			1. youtube-dlプロセスの数を取得
			2. 指定された数以下になるまで待機
			3. プロセス数を表示
			4. 10秒間隔でチェックを繰り返す
			5. チェックのたびに、タイムアウト監視ジョブが出した警告を表示
	#>
	[OutputType([Void])]
	Param ([Int32]$parallelDownloadFileNum)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# youtube-dlのプロセスが設定値を超えたら一時待機
	while ($true) {
		# タイムアウトで強制終了したものがあれば、その警告を表示
		Receive-YtdlMonitorJob
		$ytdlCount = [Int](Get-YtdlProcessCount)
		# $ffmpegCount = [Int](Get-FfmpegProcessCount)
		# if (([Int]$ytdlCount + [Int]$ffmpegCount) -lt [Int]$parallelDownloadFileNum ) { break }
		if ([Int]$ytdlCount -lt [Int]$parallelDownloadFileNum ) { break }
		Write-Output ($script:msg.WaitingNumDownloadProc -f $parallelDownloadFileNum)
		# Write-Information ($script:msg.NumDownloadProc -f (Get-Date), ($ytdlCount + $ffmpegCount))
		Write-Information ($script:msg.NumDownloadProc -f (Get-Date), $ytdlCount)
		Start-Sleep -Seconds 10
	}
	Remove-Variable -Name parallelDownloadFileNum, ytdlCount -ErrorAction SilentlyContinue
}
#endregion youtube-dl関連
