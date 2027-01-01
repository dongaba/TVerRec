###################################################################################
#
#		TVerRec固有関数スクリプト(ffmpegの起動、字幕の修復、番組ファイルの整合性チェック)
#
###################################################################################
<#
	.SYNOPSIS
		ffmpegの起動、字幕の修復、番組ファイルの整合性チェックの関数を定義します。

	.NOTES
		このファイルはtverrec_functions.ps1から読み込まれます。
		単体で読み込まず、tverrec_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#region 整合性チェック関連処理
#----------------------------------------------------------------------
# ダウンロードプロセスの待機
#----------------------------------------------------------------------
function Wait-DownloadProcess {
	<#
		.SYNOPSIS
			ダウンロードプロセスが完了するまで待機します。

		.DESCRIPTION
			現在実行中のダウンロードプロセス（yt-dlpとffmpeg）が
			すべて完了するまで待機します。

		.NOTES
			この関数は以下の処理を行います：
			1. 現在のダウンロードプロセス数を取得
			2. プロセス数が0になるまで60秒ごとにチェック
			3. プロセス数が0になったら待機を終了
	#>
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$ytdlCount = [Int](Get-YtdlProcessCount)
	# ffmpegでのダウンロード機能を有効化時に必要
	$ffmpegCount = [Int](Get-FfmpegProcessCount)
	while (($ytdlCount + $ffmpegCount) -ne 0) {
		Write-Output ($script:msg.WaitingDownloadProcess -f ($ytdlCount + $ffmpegCount))
		Start-Sleep -Seconds 60
		$ytdlCount = [Int](Get-YtdlProcessCount)
		# ffmpegでのダウンロード機能を有効化時に必要
		$ffmpegCount = [Int](Get-FfmpegProcessCount)
	}
}

#----------------------------------------------------------------------
# ffmpeg/ffprobeプロセスの起動
#----------------------------------------------------------------------
function Invoke-FFmpegProcess {
	<#
		.SYNOPSIS
			ffmpegまたはffprobeプロセスを起動します。

		.DESCRIPTION
			ffmpegまたはffprobeプロセスを起動し、指定された引数で実行します。
			エラーログを記録し、プロセスの終了コードを返します。

		.PARAMETER FilePath
			実行するffmpegまたはffprobeのパスを指定します。

		.PARAMETER FfmpegArgs
			ffmpegまたはffprobeに渡す引数を指定します。

		.PARAMETER ExecName
			実行するコマンドの名前（'ffmpeg'または'ffprobe'）を指定します。

		.OUTPUTS
			[Int]
			プロセスの終了コードを返します。
			プロセスを起動できなかった場合は$nullを返します(終了コード0以外と区別するため、呼び出し元で$nullを確認すること)。

		.EXAMPLE
			Invoke-FFmpegProcess -FilePath 'ffmpeg' -FfmpegArgs '-i input.mp4 output.mp4' -ExecName 'ffmpeg'

		.NOTES
			この関数は以下の処理を行います：
			1. プロセス起動用のパラメータを設定
			2. エラーログの出力先を設定
			3. プロセスを起動し、終了を待機
			4. プロセスの終了コードを返す
	#>
	Param (
		[String]$FilePath,
		[String]$FfmpegArgs,
		[String]$ExecName
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$commonParams = @{
		FilePath              = $FilePath
		ArgumentList          = $FfmpegArgs
		PassThru              = $true
		RedirectStandardError = $script:ffmpegErrorLogPath
		Wait                  = $true
	}
	Invoke-StatisticsCheck -Operation 'validate'
	if ($IsWindows) { $commonParams.WindowStyle = $script:windowShowStyle }
	else { $commonParams.RedirectStandardOutput = '/dev/null' }
	try {
		# プロセスの開始
		if ($IsWindows -and ($script:windowShowStyle -eq 'Minimized')) {
			# * Start-Processで最小化すると、入力中のウィンドウからフォーカスが移るため、アクティブにしないで起動する
			$process = Start-MinimizedProcess -FilePath $FilePath -ArgumentList $FfmpegArgs -RedirectStandardError $script:ffmpegErrorLogPath
			# * 引数なしのWaitForExit()は、終了するまで中断(Ctrl+Cや、GUIの強制停止)を受け付けないため、区切りながら待つ
			do { $exited = $process.WaitForExit(500) } until ($exited)
		} else {
			$process = Start-Process @commonParams
			$process.Handle | Out-Null  # プロセスハンドルをキャッシュ。PS7.4.0の終了コードを捕捉しないバグのために必要
			$process.WaitForExit()
		}
	} catch { Write-Warning ($script:msg.ExecFailed -f $ExecName) ; return }
	return $process.ExitCode
}

#----------------------------------------------------------------------
# SRT字幕の「0秒字幕」を次の字幕にマージ
#----------------------------------------------------------------------
function Merge-ZeroDurationSubtitle {
	<#
		.SYNOPSIS
			SRT字幕の中で表示時間が0秒になっている字幕を、同時刻に始まる次の字幕へマージします。

		.DESCRIPTION
			yt-dlpで字幕をmp4に埋め込むと、同一タイミングの字幕(2行表示)のうち1つ目が
			「開始時刻 --> 開始時刻」の0秒字幕になり、表示されなくなることがあります。
			0秒字幕と、同じ開始時刻を持つ直後の字幕を1つにまとめ、テキストを改行でつなぎます。
			マージ対象がない場合は、内容を変更しません。

		.PARAMETER SrtText
			SRT形式の字幕テキスト全体を指定します。

		.OUTPUTS
			[PSCustomObject]
			Content: マージ後のSRTテキスト、MergedCount: マージした件数

		.EXAMPLE
			$result = Merge-ZeroDurationSubtitle -SrtText (Get-Content -LiteralPath 'a.srt' -Raw -Encoding UTF8)
	#>
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$SrtText)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$timePattern = '^\s*(\d{1,2}:\d{2}:\d{2}[,.]\d{3})\s*-->\s*(\d{1,2}:\d{2}:\d{2}[,.]\d{3})'
	$cues = [System.Collections.Generic.List[PSCustomObject]]::new()
	foreach ($block in ($SrtText.Trim() -split '(?:\r?\n){2,}')) {
		$lines = @($block -split '\r?\n')
		$timeLineIndex = -1
		for ($i = 0; $i -lt [Math]::Min($lines.Count, 2); $i++) {
			if ($lines[$i] -match $timePattern) { $timeLineIndex = $i ; break }
		}
		if ($timeLineIndex -lt 0) { continue }
		$lines[$timeLineIndex] -match $timePattern | Out-Null
		$cues.Add([PSCustomObject]@{
				Start = $Matches[1]
				End   = $Matches[2]
				Text  = @($lines | Select-Object -Skip ($timeLineIndex + 1))
			})
	}

	$merged = [System.Collections.Generic.List[PSCustomObject]]::new()
	$mergedCount = 0
	$idx = 0
	while ($idx -lt $cues.Count) {
		$cue = $cues[$idx]
		# 0秒字幕が連続していても、同じ開始時刻の字幕であれば順にたぐり寄せる
		while (($cue.Start -eq $cue.End) -and (($idx + 1) -lt $cues.Count) -and ($cues[$idx + 1].Start -eq $cue.Start)) {
			$next = $cues[$idx + 1]
			$cue = [PSCustomObject]@{ Start = $cue.Start ; End = $next.End ; Text = @($cue.Text) + @($next.Text) }
			$mergedCount++
			$idx++
		}
		$merged.Add($cue)
		$idx++
	}

	$sb = [System.Text.StringBuilder]::new()
	$no = 1
	foreach ($cue in $merged) {
		$sb.Append(('{0}' -f $no)).Append("`n") | Out-Null
		$sb.Append(('{0} --> {1}' -f $cue.Start, $cue.End)).Append("`n") | Out-Null
		foreach ($line in $cue.Text) { $sb.Append($line).Append("`n") | Out-Null }
		$sb.Append("`n") | Out-Null
		$no++
	}
	return [PSCustomObject]@{ Content = $sb.ToString() ; MergedCount = $mergedCount }
}

#----------------------------------------------------------------------
# 番組ファイルに埋め込まれた字幕の「0秒字幕」を修復
#----------------------------------------------------------------------
function Repair-SubtitleTiming {
	<#
		.SYNOPSIS
			mp4に埋め込まれた字幕から0秒字幕を検出し、マージして埋め込み直します。

		.DESCRIPTION
			ffprobeで字幕ストリームを調べ、ffmpegでSRTとして取り出して0秒字幕をマージします。
			マージ対象があった場合のみ、映像・音声はコピーのまま字幕だけを差し替えます。
			いずれかの手順に失敗した場合は、元のファイルを変更しません。

		.PARAMETER VideoPath
			対象のmp4ファイルのフルパスを指定します。

		.OUTPUTS
			[Boolean]
			字幕を修復してファイルを差し替えた場合は$true、それ以外は$falseを返します。

		.NOTES
			この関数は以下の処理を行います：
			1. ffprobeで字幕ストリームと言語を取得
			2. 各字幕ストリームをSRTとして一時ディレクトリに書き出し
			3. 0秒字幕をマージ(対象がなければ終了)
			4. 映像・音声をコピーしつつ、マージ後の字幕で新しいmp4を作成
			5. 同じディレクトリに複製してから元のファイルを置き換え
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)][String]$VideoPath)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (!(Test-Path -LiteralPath $VideoPath -PathType Leaf)) { return $false }
	if (!(Test-Path -LiteralPath $script:ffprobePath -PathType Leaf)) { return $false }
	$workDir = Join-Path ([System.IO.Path]::GetTempPath()) ('tverrec_sub_{0}' -f [Guid]::NewGuid().ToString('N'))
	$stagedPath = ('{0}.subfix.tmp' -f $VideoPath)
	try {
		New-Item -ItemType Directory -Path $workDir -Force | Out-Null

		# 字幕ストリームの一覧(出現順のindexと言語)を取得
		$probeOutPath = Join-Path $workDir 'probe.txt'
		$probeArgs = ('-v error -select_streams s -show_entries stream=index:stream_tags=language -of csv=p=0 "{0}"' -f $VideoPath)
		Write-Debug ($script:msg.ExecCommand -f 'ffprobe', $script:ffprobePath, $probeArgs)
		$probe = Start-Process -FilePath $script:ffprobePath -ArgumentList $probeArgs -RedirectStandardOutput $probeOutPath -NoNewWindow -Wait -PassThru
		if (($probe.ExitCode -ne 0) -or !(Test-Path -LiteralPath $probeOutPath)) { return $false }
		$languages = @(Get-Content -LiteralPath $probeOutPath -Encoding UTF8 | Where-Object { $_.Trim() -ne '' } | ForEach-Object { ('{0},' -f $_).Split(',')[1] })	# * 言語が設定されていない字幕では「,」以降がない
		if ($languages.Count -eq 0) { return $false }

		# 字幕を取り出して0秒字幕をマージ
		$totalMerged = 0
		for ($i = 0 ; $i -lt $languages.Count ; $i++) {
			$srtPath = Join-Path $workDir ('sub{0}.srt' -f $i)
			$extractArgs = ('-hide_banner -v error -y -i "{0}" -map 0:s:{1} -c:s srt "{2}"' -f $VideoPath, $i, $srtPath)
			Write-Debug ($script:msg.ExecCommand -f 'ffmpeg', $script:ffmpegPath, $extractArgs)
			$extract = Start-Process -FilePath $script:ffmpegPath -ArgumentList $extractArgs -NoNewWindow -Wait -PassThru
			if (($extract.ExitCode -ne 0) -or !(Test-Path -LiteralPath $srtPath)) { return $false }
			$result = Merge-ZeroDurationSubtitle -SrtText (Get-Content -LiteralPath $srtPath -Raw -Encoding UTF8)
			[System.IO.File]::WriteAllText($srtPath, $result.Content, [System.Text.UTF8Encoding]::new($false))
			$totalMerged += $result.MergedCount
		}
		if ($totalMerged -eq 0) { return $false }

		# 映像・音声などはそのまま、字幕のみ差し替えた新しいmp4を作成
		$outPath = Join-Path $workDir 'out.mp4'
		$inputArgs = ('-i "{0}"' -f $VideoPath)
		# * チャプターはデータストリームとしても複製されるため、-map_chapters側に任せてデータストリームは除外する
		$mapArgs = '-map 0 -map -0:s -map -0:d'
		for ($i = 0 ; $i -lt $languages.Count ; $i++) {
			$inputArgs += (' -i "{0}"' -f (Join-Path $workDir ('sub{0}.srt' -f $i)))
			$mapArgs += (' -map {0}:0' -f ($i + 1))
		}
		$metaArgs = ''
		for ($i = 0 ; $i -lt $languages.Count ; $i++) {
			if ($languages[$i] -and ($languages[$i] -ne 'und')) { $metaArgs += (' -metadata:s:s:{0} language={1}' -f $i, $languages[$i]) }
		}
		$remuxArgs = ('-hide_banner -v error -y {0} {1} -map_metadata 0 -map_chapters 0 -c copy -c:s mov_text{2} "{3}"' -f $inputArgs, $mapArgs, $metaArgs, $outPath)
		Write-Debug ($script:msg.ExecCommand -f 'ffmpeg', $script:ffmpegPath, $remuxArgs)
		$remux = Start-Process -FilePath $script:ffmpegPath -ArgumentList $remuxArgs -NoNewWindow -Wait -PassThru
		if (($remux.ExitCode -ne 0) -or !(Test-Path -LiteralPath $outPath)) { return $false }
		if ((Get-Item -LiteralPath $outPath).Length -lt ((Get-Item -LiteralPath $VideoPath).Length * 0.9)) { return $false }

		# 字幕ストリーム数が変わっていないことを確認してから置き換え
		$checkOutPath = Join-Path $workDir 'check.txt'
		$checkArgs = ('-v error -select_streams s -show_entries stream=index -of csv=p=0 "{0}"' -f $outPath)
		$check = Start-Process -FilePath $script:ffprobePath -ArgumentList $checkArgs -RedirectStandardOutput $checkOutPath -NoNewWindow -Wait -PassThru
		if (($check.ExitCode -ne 0) -or (@(Get-Content -LiteralPath $checkOutPath | Where-Object { $_.Trim() -ne '' }).Count -ne $languages.Count)) { return $false }

		Copy-Item -LiteralPath $outPath -Destination $stagedPath -Force
		Move-Item -LiteralPath $stagedPath -Destination $VideoPath -Force
		return $true
	} catch {
		Write-Warning ($script:msg.SubtitleTimingRepairFailed)
		Write-Verbose $_.Exception.Message
		return $false
	} finally {
		Remove-Item -LiteralPath $stagedPath -Force -ErrorAction SilentlyContinue
		Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
	}
}

#----------------------------------------------------------------------
# 番組ファイルの隣に保存した字幕ファイルの0秒字幕の修復
#----------------------------------------------------------------------
function Repair-SubtitleFile {
	<#
		.SYNOPSIS
			番組ファイルの隣に保存した字幕ファイル(.srt)から0秒字幕を検出し、マージして保存し直します。

		.DESCRIPTION
			0秒字幕がない字幕ファイルは変更しません。保存し直すときも、更新日時は変えません。

		.PARAMETER VideoPath
			番組ファイルのパスを指定します。

		.OUTPUTS
			[Boolean]
			1つ以上の字幕ファイルを直した場合は$true、それ以外は$falseを返します。
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)][String]$VideoPath)
	$isRepaired = $false
	foreach ($subtitleFile in @(Get-VideoSubtitleFile -VideoPath $VideoPath)) {
		$stagedPath = '{0}.tmp' -f $subtitleFile.Path
		try {
			$text = [String](Get-Content -LiteralPath $subtitleFile.Path -Raw -Encoding UTF8 -ErrorAction Stop)
			$result = Merge-ZeroDurationSubtitle -SrtText $text
			if ($result.MergedCount -eq 0) { continue }
			[IO.File]::WriteAllText($stagedPath, $result.Content, [Text.UTF8Encoding]::new($false))
			[IO.File]::SetLastWriteTime($stagedPath, [IO.File]::GetLastWriteTime($subtitleFile.Path))
			Move-Item -LiteralPath $stagedPath -Destination $subtitleFile.Path -Force -ErrorAction Stop
			$isRepaired = $true
		} catch {
			Write-Warning ($script:msg.SubtitleTimingRepairFailed)
			Write-Verbose $_.Exception.Message
			Remove-Item -LiteralPath $stagedPath -Force -ErrorAction SilentlyContinue
		}
	}
	return $isRepaired
}

#----------------------------------------------------------------------
# 番組の整合性チェック
#----------------------------------------------------------------------
function Invoke-IntegrityCheck {
	<#
		.SYNOPSIS
			ダウンロードした番組の整合性をチェックします。

		.DESCRIPTION
			ダウンロードした番組の整合性をチェックします。
			ffmpegまたはffprobeを使用して、ビデオファイルのエラーを検出します。

		.PARAMETER VideoHist
			チェックする番組の履歴情報を指定します。

		.PARAMETER DecodeOption
			デコードオプションを指定します。デフォルトは空文字列です。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.NOTES
			この関数は以下の処理を行います：
			1. ビデオファイルのパスを取得
			2. チェックステータスを確認
			3. ffmpegまたはffprobeを使用してエラーを検出
			4. 終了コードに基づいてチェック結果を記録(出力行数は判定に使わず、多い場合は警告のみ)
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)]$VideoHist,
		[Parameter(Mandatory = $false)][String]$DecodeOption = ''
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$ffmpegProcessExitCode = 0
	$errorCount = 0
	$videoFilePath = Resolve-ExistingPath -Path (Join-Path (Convert-Path -LiteralPath $script:downloadBaseDir) $VideoHist.videoPath)
	try { New-Item -Path $script:ffmpegErrorLogPath -ItemType File -Force -ErrorAction Stop | Out-Null }
	catch { Write-Warning ($script:msg.FfmpegErrFileInitializeFailed) ; return }

	Initialize-DownloadStats
	# これからチェックする番組のステータスをチェック
	$latestHists = Get-LatestHistory
	$targetHist = $latestHists.Where({ $_.videoPage -eq $VideoHist.videoPage }) | Select-Object -First 1
	if ($targetHist) {
		$checkStatus = $targetHist.videoValidated
		if ($null -ne $checkStatus) {
			# 0:未チェック、1:チェック済、2:チェック中、3:チェック失敗、レコードなしは履歴が削除済み
			switch ($checkStatus) {
				# 「0:未チェック」のレコードは「2:チェック中」に変更したレコードを追記。(downloadDateは現在日時)
				'0' {
					# 該当のレコードを複製
					$targetHist.videoValidated = '2'
					if (!(Add-HistoryRecord -Record $targetHist)) { return }
					break
				}
				# 「0:未チェック」以外のステータスの際はスキップして次を処理
				'1' { Write-Output ($script:msg.ValidationCompleted) ; return }
				'2' { Write-Output ($script:msg.ValidationInProgress) ; return }
				'3' { Write-Output ($script:msg.ValidationFailed) ; return }
				default { Write-Warning ($script:msg.HistRecordRemoved -f $VideoHist.videoPage) ; return }
			}
		}
	}

	if ($script:simplifiedValidation) {
		# ffprobeを使った簡易検査
		$ffprobeArgs = ('-hide_banner -v error -err_detect explode -i "{0}"' -f $videoFilePath)
		Write-Debug ($script:msg.ExecCommand -f 'ffprobe', $script:ffprobePath, $ffprobeArgs)
		$ffmpegProcessExitCode = Invoke-FFmpegProcess -FilePath $script:ffprobePath -FfmpegArgs $ffprobeArgs -ExecName 'ffprobe'
	} else {
		# ffmpegを使った完全検査
		$ffmpegArgs = ('-hide_banner -v error -xerror {0} -i "{1}" -f null - ' -f $DecodeOption, $videoFilePath)
		Write-Debug ($script:msg.ExecCommand -f 'ffmpeg', $script:ffmpegPath, $ffmpegArgs)
		$ffmpegProcessExitCode = Invoke-FFmpegProcess -FilePath $script:ffmpegPath -FfmpegArgs $ffmpegArgs -ExecName 'ffmpeg'
	}
	# ffprobe/ffmpegを起動できなかった場合(更新中で存在しない、別OS・別アーキテクチャ用のバイナリ、実行権限がないなど)は、
	# 番組ファイルの良否を判定できていないため、NG扱いにして削除してはいけない。
	# ステータスを「0:未チェック」に戻し、検証処理全体を中断する(呼び出し元でFullyQualifiedErrorIdを判定する)
	if ($null -eq $ffmpegProcessExitCode) {
		Remove-Item -LiteralPath $script:ffmpegErrorLogPath -Force -ErrorAction SilentlyContinue
		$latestHists = Get-LatestHistory
		$targetHist = $latestHists.Where({ $_.videoPage -eq $VideoHist.videoPage }) | Select-Object -First 1
		if ($targetHist -and ($targetHist.videoValidated -eq '2')) {
			$targetHist.videoValidated = '0'
			Add-HistoryRecord -Record $targetHist | Out-Null
		}
		$toolPath = if ($script:simplifiedValidation) { $script:ffprobePath } else { $script:ffmpegPath }
		Write-Error -Message ($script:msg.ValidationToolUnavailable -f $toolPath) -ErrorId 'TVerRecValidationToolUnavailable' -Category ResourceUnavailable -ErrorAction Stop
	}
	# ffmpegが正常終了しても、大量の出力が出ることがあるので出力行数をカウント
	# * 行数は合否の判定には使わない(警告や非推奨の通知など、エラーではない行も含まれ、ffmpegのバージョンで増減するため)。合否は終了コードで判定する
	# * ログを読み込めなかったことは、番組ファイルが壊れていることを意味しないため、行数は0として扱う
	$stderrHead = @()
	try {
		if (Test-Path $script:ffmpegErrorLogPath) {
			$stderrLines = @(Get-Content -LiteralPath $script:ffmpegErrorLogPath -Encoding UTF8 -ErrorAction Stop | Where-Object { $_.Trim() -ne '' })
			$errorCount = $stderrLines.Count
			$stderrLines | Write-Debug
			$stderrHead = @($stderrLines | Select-Object -First 5)
		}
	} catch { Write-Warning ($script:msg.ErrorCountFailed) ; $errorCount = 0 }
	# エラーをカウントしたらファイルを削除
	try { if (Test-Path $script:ffmpegErrorLogPath) { Remove-Item -LiteralPath $script:ffmpegErrorLogPath -Force -ErrorAction Stop | Out-Null } }
	catch { Write-Warning ($script:msg.DeleteErrorFailed) }

	$latestHists = Get-LatestHistory
	$targetHist = $latestHists.Where({ $_.videoPage -eq $VideoHist.videoPage }) | Select-Object -First 1
	if ($targetHist) {
		# 終了コードが0以外のときだけNGとする(出力行数だけでは、正常な番組ファイルを削除してしまうため)
		if ($ffmpegProcessExitCode -ne 0) {
			Write-Warning ($script:msg.ValidationNG) ; Write-Verbose ($script:msg.ErrorCount -f $ffmpegProcessExitCode, $errorCount)
			# ファイルを削除
			$isDeleted = Remove-VideoFileSafely -Path $videoFilePath
			# 削除できたら「3:チェック失敗」、削除できなかったら「0:未チェック」に戻したレコードを追記。(downloadDateは現在日時)
			# * 削除できなかったファイルを「3」にすると、次回以降チェックされず、壊れたファイルが残り続けるため
			$targetHist.videoValidated = if ($isDeleted) { '3' } else { '0' }
			Add-HistoryRecord -Record $targetHist | Out-Null
			# 削除できなかった番組は、次回もう一度チェックするので、まだ記録しない
			if ($isDeleted) { Add-DownloadStats -Hist @($targetHist) -EventName 'ng' ; Remove-SavedEpisode -VideoPage $targetHist.videoPage }
		} else {
			# 終了コードが0のときはダウンロード履歴にチェック済フラグを立てる
			# * 出力が多い場合は、原因調査のために警告と先頭の数行を残す(ファイルは削除しない)
			if ($errorCount -gt 30) { Write-Warning ($script:msg.ValidationManyOutputLines -f $errorCount, ($stderrHead -join ' | ')) }
			Write-Output ($script:msg.ValidationOK)
			$targetHist.videoValidated = '1'
			Add-HistoryRecord -Record $targetHist | Out-Null
			Add-DownloadStats -Hist @($targetHist) -EventName 'ok' -VideoPath $videoFilePath
		}
	} else {
		Write-Warning ($script:msg.HistRecordNotFound)
		# 該当のレコードがない場合は履歴が削除済み。念の為ファイルも消しておく
		Remove-VideoFileSafely -Path $videoFilePath | Out-Null
	}
	Remove-Variable -Name videoFilePath, ffmpegProcessExitCode, errorCount, stderrLines, stderrHead, targetHist, checkStatus, latestHists -ErrorAction SilentlyContinue
}
#----------------------------------------------------------------------
# 番組ファイルの削除(失敗時は原因を警告に含める)
#----------------------------------------------------------------------
function Remove-VideoFileSafely {
	<#
		.SYNOPSIS
			番組ファイルを削除します。失敗した場合は、警告に原因(例外メッセージ)も表示します。
			番組ファイルの隣に字幕ファイル(.srt)があれば、一緒に削除します。

		.PARAMETER Path
			削除するファイルのパスを指定します(Resolve-ExistingPathで解決済みのパスを渡してください)。

		.OUTPUTS
			[Boolean] 削除できた(またはすでに存在しない)場合は$true、できなかった場合は$false
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '番組ファイルを削除する内部関数のため')]
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	try {
		$subtitleFiles = @(Get-VideoSubtitleFile -VideoPath $Path)
		Remove-Item -LiteralPath $Path -Force -ErrorAction Stop | Out-Null
		foreach ($subtitleFile in $subtitleFiles) { Remove-Item -LiteralPath $subtitleFile.Path -Force -ErrorAction SilentlyContinue }
		return $true
	} catch {
		Write-Warning ($script:msg.DeleteVideoFailed -f $Path)
		Write-Warning ('　{0}' -f $_.Exception.Message)
	}
	return $false
}

#----------------------------------------------------------------------
# ファイルが存在しない番組の履歴更新
#----------------------------------------------------------------------
function Update-MissingVideoHistory {
	<#
		.SYNOPSIS
			ファイルが存在しない番組を「3:チェック失敗」として履歴に記録し、ファイルが存在する番組だけを返します。

		.DESCRIPTION
			整合性チェックの前に、番組ファイルの存在を全件確認します。
			ファイルが存在しない番組は、ffprobe・ffmpegによる検証をせずに警告を出し、
			「3:チェック失敗」のレコードをまとめて1回で履歴ファイルに追記します。

		.PARAMETER VideoHists
			チェック対象の番組の履歴情報を指定します。

		.OUTPUTS
			[Object[]]
			ファイルが存在する番組の履歴情報を返します。

		.NOTES
			この関数は以下の処理を行います：
			1. 番組ファイルの存在を全件確認
			2. ファイルがない番組があれば、保存先にアクセスできることを再確認(切断で全件を失敗扱いにしないため)
			3. ファイルがない番組を、警告を出して「3:チェック失敗」で履歴に追記
			4. ファイルがある番組のみ返す
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'ダウンロード履歴に追記するだけの内部関数のため')]
	[OutputType([Object[]])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][Object[]]$VideoHists)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if ($VideoHists.Count -eq 0) { return @() }
	if (!(Test-Path -LiteralPath $script:downloadBaseDir -PathType Container)) { throw ($script:msg.DownloadDirNotAccessible) }
	$baseDir = Convert-Path -LiteralPath $script:downloadBaseDir
	$existingHists = [System.Collections.Generic.List[Object]]::new()
	$missingHists = [System.Collections.Generic.List[Object]]::new()
	foreach ($hist in $VideoHists) {
		# macOSのSMB共有で、ファイル名が分解形式(NFD)で保存されている場合も、存在するものとして扱う
		if (Test-Path -LiteralPath (Resolve-ExistingPath -Path (Join-Path $baseDir $hist.videoPath)) -PathType Leaf) { $existingHists.Add($hist) }
		else { $missingHists.Add($hist) }
	}
	if ($missingHists.Count -ne 0) {
		# 途中で保存先が切断された場合に、全件を失敗扱いにしないよう再確認
		if (!(Test-Path -LiteralPath $script:downloadBaseDir -PathType Container)) { throw ($script:msg.DownloadDirNotAccessible) }
		foreach ($hist in $missingHists) {
			Write-Warning ('{0} - {1}' -f $script:msg.ValidationFileNotFound, $hist.videoPath)
			$hist.videoValidated = '3'
			$hist.downloadDate = Get-TimeStamp
		}
		Initialize-DownloadStats
		Wait-FileLock $script:histLockFilePath
		try { $missingHists | Add-CsvRecordWithRetry -Path $script:histFilePath }
		catch { throw ($script:msg.UpdateFailed -f $script:msg.HistFile) }
		finally { Unlock-File $script:histLockFilePath | Out-Null }
		Add-DownloadStats -Hist $missingHists.ToArray() -EventName 'missing'
		Remove-SavedEpisode -VideoPage $missingHists.ToArray().videoPage
	}
	return $existingHists.ToArray()
}

#----------------------------------------------------------------------
# 整合性チェックの対象の番組の抽出
#----------------------------------------------------------------------
function Select-UnvalidatedHistory {
	<#
		.SYNOPSIS
			ダウンロード履歴から、整合性チェックの対象(「0:未チェック」)の番組を取り出します。

		.DESCRIPTION
			ダウンロード対象外(videoPathが「-- IGNORED --」)の番組は、対象にしません。
			ExcludeVideoPageに指定した番組(この実行ですでにチェックを試みた番組)も、対象にしません。
			チェックNGなのに削除できなかった番組は「0:未チェック」に戻すため、除かないと、同じ番組を同じ実行の中でチェックし続け、処理が終わらなくなります。

		.PARAMETER Hist
			videoPageごとの最新の履歴(Get-LatestHistoryの結果)を指定します。

		.PARAMETER ExcludeVideoPage
			対象から除く番組のvideoPageを指定します。

		.OUTPUTS
			[Object[]]
			整合性チェックの対象の番組の履歴情報を、履歴の並びのまま返します。
	#>
	[OutputType([Object[]])]
	Param (
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyCollection()][Object[]]$Hist,
		[Parameter(Mandatory = $false)][AllowNull()][System.Collections.Generic.HashSet[String]]$ExcludeVideoPage = $null
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$targetHists = [System.Collections.Generic.List[Object]]::new()
	foreach ($record in @($Hist)) {
		if ($null -eq $record) { continue }
		if (($record.videoPath -eq '-- IGNORED --') -or ($record.videoValidated -ne '0')) { continue }
		if (($null -ne $ExcludeVideoPage) -and $ExcludeVideoPage.Contains([String]$record.videoPage)) { continue }
		$targetHists.Add($record)
	}
	return $targetHists.ToArray()
}

#----------------------------------------------------------------------
# 途中で止まった整合性チェックのやり直し
#----------------------------------------------------------------------
function Test-StalledValidation {
	<#
		.SYNOPSIS
			「2:チェック中」のまま、指定した時間が過ぎた番組かどうかを判定します。

		.PARAMETER Record
			番組の最新の履歴を指定します。

		.PARAMETER StalledHours
			チェックが途中で止まったとみなす時間を指定します。

		.OUTPUTS
			[Boolean]
			チェックを始めた日時(downloadDate)から、指定した時間が過ぎていれば$trueを返します。日時を読み取れない場合も$trueを返します。
	#>
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $true)][PSCustomObject]$Record,
		[Parameter(Mandatory = $true)][Int]$StalledHours
	)
	if ($Record.videoValidated -ne '2') { return $false }
	$startedAt = [DateTime]::MinValue
	if (![DateTime]::TryParseExact([String]$Record.downloadDate, 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [Ref]$startedAt)) { return $true }
	return ($startedAt -le (Get-Date).AddHours(-$StalledHours))
}
function Reset-StalledValidation {
	<#
		.SYNOPSIS
			整合性チェックの途中で止まり、「2:チェック中」のまま残っている番組を、「0:未チェック」に戻します。

		.DESCRIPTION
			チェックの途中でTVerRecやPCが止まると、履歴は「2:チェック中」のまま残り、チェックの対象になりません。
			履歴は複数のPCで共有していることがあり、「2:チェック中」には、別のPCが今チェックしている番組も含まれます。
			それを二重にチェックしないよう、チェックを始めてから一定の時間が過ぎたものだけを、途中で止まったものとみなします。

		.PARAMETER StalledHours
			チェックが途中で止まったとみなす時間を指定します。既定は6時間です。
			(1番組のチェックがこれより長くかかると、別のPCが同じ番組をもう一度チェックすることがあります)

		.OUTPUTS
			[String]
			「0:未チェック」に戻す番組があるときだけ、メッセージを出力します。

		.NOTES
			この関数は以下の処理を行います：
			1. 途中で止まった番組がなければ、何もせずに終了
			2. 履歴ファイルをロックし、最新の履歴を読み直す(確認してからロックするまでに、別のPCがチェックを始めていることがあるため)
			3. 途中で止まった番組を「0:未チェック」に変更したレコードを追記(downloadDateは現在日時)
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'スクリプトブロックの中で使っている(StalledHours)')]
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'ダウンロード履歴に追記するだけの内部関数のため')]
	[OutputType([String])]
	Param ([Parameter(Mandatory = $false)][Int]$StalledHours = 6)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (!(Test-Path -LiteralPath $script:histFilePath -PathType Leaf)) { return }
	if (@(Get-LatestHistory).Where({ $_ -and (Test-StalledValidation -Record $_ -StalledHours $StalledHours) }).Count -eq 0) { return }
	Write-Output ($script:msg.ClearValidationStatus)
	Wait-FileLock $script:histLockFilePath
	try {
		$stalledHists = @(@(Import-LatestHistoryRecord).Where({ $_ -and (Test-StalledValidation -Record $_ -StalledHours $StalledHours) }))
		foreach ($stalledHist in $stalledHists) {
			$stalledHist.videoValidated = '0'
			$stalledHist.downloadDate = Get-TimeStamp
		}
		if ($stalledHists.Count -ne 0) { $stalledHists | Add-CsvRecordWithRetry -Path $script:histFilePath }
	} catch { Write-Warning ($script:msg.HistUpdateFailed) ; Write-Warning ('　{0}' -f $_.Exception.Message) }
	finally { Unlock-File $script:histLockFilePath | Out-Null }
}

#endregion 整合性チェック関連処理
