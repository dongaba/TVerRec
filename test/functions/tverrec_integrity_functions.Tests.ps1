Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	. (Join-Path $PSScriptRoot 'tverrec_functions.TestSetup.ps1')
}

AfterAll {
	if ($script:cleanupUserSetting) { Remove-Item -LiteralPath $script:userSettingPath -ErrorAction SilentlyContinue }
}

Describe 'Merge-ZeroDurationSubtitle' {
	It '0秒字幕を同じ開始時刻の次の字幕にマージする' {
		$srt = "1`n00:00:05,000 --> 00:00:05,000`n字幕1`n`n2`n00:00:05,000 --> 00:00:09,000`n字幕2`n"
		$result = Merge-ZeroDurationSubtitle -SrtText $srt
		$result.MergedCount | Should -Be 1
		$result.Content | Should -Be "1`n00:00:05,000 --> 00:00:09,000`n字幕1`n字幕2`n`n"
	}
	It '0秒字幕が連続しても1つにまとめ、通し番号を振り直す' {
		$srt = "1`n00:00:01,000 --> 00:00:02,000`nA`n`n2`n00:00:05,000 --> 00:00:05,000`nB`n`n3`n00:00:05,000 --> 00:00:05,000`nC`n`n4`n00:00:05,000 --> 00:00:08,000`nD`n"
		$result = Merge-ZeroDurationSubtitle -SrtText $srt
		$result.MergedCount | Should -Be 2
		$result.Content | Should -Be "1`n00:00:01,000 --> 00:00:02,000`nA`n`n2`n00:00:05,000 --> 00:00:08,000`nB`nC`nD`n`n"
	}
	It 'マージ対象がなければ件数0を返す' {
		$srt = "1`n00:00:01,000 --> 00:00:03,000`nあ`n`n2`n00:00:05,000 --> 00:00:09,000`nい`n"
		(Merge-ZeroDurationSubtitle -SrtText $srt).MergedCount | Should -Be 0
	}
	It '次に同じ開始時刻の字幕がない0秒字幕は削除せず残す' {
		$srt = "1`n00:00:05,000 --> 00:00:05,000`n孤立`n`n2`n00:00:07,000 --> 00:00:09,000`n次`n"
		$result = Merge-ZeroDurationSubtitle -SrtText $srt
		$result.MergedCount | Should -Be 0
		$result.Content | Should -Match '孤立'
	}
	It '空文字列でもエラーにならない' {
		(Merge-ZeroDurationSubtitle -SrtText '').MergedCount | Should -Be 0
	}
}

#----------------------------------------------------------------------
# ffmpeg/ffprobeプロセスの起動
#----------------------------------------------------------------------
Describe 'Invoke-FFmpegProcess' {
	BeforeAll {
		$script:ffNames = @('ffmpegErrorLogPath', 'windowShowStyle')
		$script:ffSaved = @{}
		foreach ($n in $script:ffNames) {
			$script:ffSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
	}
	AfterAll {
		foreach ($n in $script:ffSaved.Keys) {
			if ('__unset__' -eq $script:ffSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:ffSaved[$n] }
		}
	}
	BeforeEach {
		$script:ffmpegErrorLogPath = Join-Path $TestDrive 'ffmpeg_error.log'
		$script:windowShowStyle = 'Hidden'
		$script:ffExit = 0
		Mock Invoke-StatisticsCheck {}
		Mock Write-Warning {}
		Mock Start-Process {
			$p = [PSCustomObject]@{ Handle = 1 ; ExitCode = $script:ffExit }
			$p | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { return $true } -PassThru
		}
	}
	It 'プロセスの終了コードを返すこと' {
		$script:ffExit = 0
		Invoke-FFmpegProcess -filePath 'ffmpeg-x' -ffmpegArgs '-i a' -execName 'ffmpeg' | Should -Be 0
		$script:ffExit = 1
		Invoke-FFmpegProcess -filePath 'ffmpeg-x' -ffmpegArgs '-i a' -execName 'ffmpeg' | Should -Be 1
	}
	It '指定したパス・引数で、エラー出力をログに書き出し、終了を待って起動すること' {
		Invoke-FFmpegProcess -filePath 'ffmpeg-x' -ffmpegArgs '-i a' -execName 'ffmpeg' | Out-Null
		Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter {
			($FilePath -eq 'ffmpeg-x') -and ($ArgumentList -eq '-i a') -and ($RedirectStandardError -eq $script:ffmpegErrorLogPath) -and $PassThru -and ($Wait -or $IsWindows)
		}
	}
	It '統計情報の送信(validate)を呼ぶこと' {
		Invoke-FFmpegProcess -filePath 'ffmpeg-x' -ffmpegArgs '-i a' -execName 'ffmpeg' | Out-Null
		Should -Invoke Invoke-StatisticsCheck -Times 1 -Exactly -ParameterFilter { $Operation -eq 'validate' }
	}
	It 'Windows以外では、標準出力を/dev/nullに捨て、ウィンドウスタイルは指定しないこと' -Skip:$IsWindows {
		Invoke-FFmpegProcess -filePath 'ffmpeg-x' -ffmpegArgs '-i a' -execName 'ffmpeg' | Out-Null
		Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { ($RedirectStandardOutput -eq '/dev/null') -and !$WindowStyle }
	}
	It 'Windowsでは、設定したウィンドウスタイルで起動すること' -Skip:(-not $IsWindows) {
		Invoke-FFmpegProcess -filePath 'ffmpeg-x' -ffmpegArgs '-i a' -execName 'ffmpeg' | Out-Null
		Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $WindowStyle -eq 'Hidden' }
	}
	It 'WindowsでMinimizedなら、フォーカスを奪わない方法で起動し、終了を待って、終了コードを返すこと' -Skip:(-not $IsWindows) {
		$script:windowShowStyle = 'Minimized'
		$script:ffWaits = 0
		Mock Start-MinimizedProcess {
			$p = [PSCustomObject]@{ Handle = 1 ; ExitCode = 5 }
			# * 3回目の確認で終了する
			$p | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { $script:ffWaits++ ; return ($script:ffWaits -ge 3) } -PassThru
		}
		Invoke-FFmpegProcess -filePath 'ffmpeg-x' -ffmpegArgs '-i a' -execName 'ffmpeg' | Should -Be 5
		$script:ffWaits | Should -BeGreaterOrEqual 3
		Should -Invoke Start-MinimizedProcess -Times 1 -Exactly -ParameterFilter { ($FilePath -eq 'ffmpeg-x') -and ($ArgumentList -eq '-i a') -and ($RedirectStandardError -eq $script:ffmpegErrorLogPath) }
		Should -Invoke Start-Process -Times 0 -Exactly
	}
	It 'WindowsでMinimizedのとき、起動に失敗したら警告を出し、何も返さないこと' -Skip:(-not $IsWindows) {
		$script:windowShowStyle = 'Minimized'
		Mock Start-MinimizedProcess { throw 'cannot start' }
		Invoke-FFmpegProcess -filePath 'ffmpeg-x' -ffmpegArgs '-i a' -execName 'ffprobe' | Should -BeNullOrEmpty
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ExecFailed -f 'ffprobe') }
	}
	It '起動に失敗したときは警告を出し、何も返さないこと' {
		Mock Start-Process { throw 'cannot start' }
		$result = Invoke-FFmpegProcess -filePath 'ffmpeg-x' -ffmpegArgs '-i a' -execName 'ffprobe'
		$result | Should -BeNullOrEmpty
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ExecFailed -f 'ffprobe') }
	}
}

#----------------------------------------------------------------------
# 番組ファイルに埋め込まれた字幕の「0秒字幕」を修復
#----------------------------------------------------------------------
Describe 'Repair-SubtitleTiming' {
	BeforeAll {
		$script:rsNames = @('ffmpegPath', 'ffprobePath')
		$script:rsSaved = @{}
		foreach ($n in $script:rsNames) {
			$script:rsSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		$script:rsZeroSrt = "1`n00:00:01,000 --> 00:00:01,000`n行A`n`n2`n00:00:01,000 --> 00:00:03,000`n行B`n`n3`n00:00:05,000 --> 00:00:06,000`n行C`n"
		$script:rsPlainSrt = "1`n00:00:01,000 --> 00:00:02,000`n行A`n`n2`n00:00:03,000 --> 00:00:04,000`n行B`n"
		$script:rsTempCount = { @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Filter 'tverrec_sub_*' -Directory -ErrorAction SilentlyContinue).Count }
	}
	AfterAll {
		foreach ($n in $script:rsSaved.Keys) {
			if ('__unset__' -eq $script:rsSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:rsSaved[$n] }
		}
	}
	BeforeEach {
		Mock Write-Warning {}
		$dir = Join-Path $TestDrive ('rs{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $dir -Force | Out-Null
		$script:rsVideo = Join-Path $dir 'ep.mp4'
		[IO.File]::WriteAllBytes($script:rsVideo, [byte[]](, [byte]120 * 1000))	# 'x' x 1000
		$script:ffprobePath = Join-Path $dir 'ffprobe-fake'
		Set-Content -LiteralPath $script:ffprobePath -Value 'x'
		$script:ffmpegPath = Join-Path $dir 'ffmpeg-fake'
		# 各ツールの挙動を差し替えるための設定
		$script:rsProbeExit = 0 ; $script:rsProbeLines = @('2,jpn')
		$script:rsExtractExit = 0 ; $script:rsSrt = @($script:rsZeroSrt, $script:rsZeroSrt, $script:rsZeroSrt)
		$script:rsRemuxExit = 0 ; $script:rsOutSize = 1000
		$script:rsCheckExit = 0 ; $script:rsCheckCount = 1
		$script:rsRemuxArgs = $null ; $script:rsMergedSrt = $null ; $script:rsRemuxCalled = 0
		Mock Start-Process {
			$last = [regex]::Match($ArgumentList, '"([^"]+)"\s*$').Groups[1].Value
			$exit = 0
			if ($FilePath -eq $script:ffprobePath) {
				if ($ArgumentList -match 'stream_tags=language') {
					$exit = $script:rsProbeExit
					if ($exit -eq 0) { [IO.File]::WriteAllLines($RedirectStandardOutput, [string[]]@($script:rsProbeLines)) }
				} else {
					$exit = $script:rsCheckExit
					[IO.File]::WriteAllLines($RedirectStandardOutput, [string[]]@(1..$script:rsCheckCount | ForEach-Object { "$_" }))
				}
			} elseif ($ArgumentList -match 'mov_text') {
				$script:rsRemuxCalled++
				$script:rsRemuxArgs = $ArgumentList
				$workDir = Split-Path $last -Parent
				$script:rsMergedSrt = @(0..2 | ForEach-Object { $f = Join-Path $workDir ('sub{0}.srt' -f $_) ; if (Test-Path -LiteralPath $f) { [IO.File]::ReadAllText($f) } })
				$exit = $script:rsRemuxExit
				if ($exit -eq 0) { [IO.File]::WriteAllBytes($last, [byte[]](, [byte]82 * $script:rsOutSize)) }	# 'R'
			} else {
				$exit = $script:rsExtractExit
				$idx = [int][regex]::Match($ArgumentList, '-map 0:s:(\d+)').Groups[1].Value
				if ($exit -eq 0) { [IO.File]::WriteAllText($last, $script:rsSrt[$idx]) }
			}
			[PSCustomObject]@{ ExitCode = $exit }
		}
	}
	It '言語が設定されていない字幕でも、エラーにならずに修復すること' {
		$script:rsProbeLines = @('2')
		Repair-SubtitleTiming -VideoPath $script:rsVideo | Should -BeTrue
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '映像ファイルがなければ、何も起動せず$falseを返すこと' {
		Repair-SubtitleTiming -VideoPath (Join-Path $TestDrive 'nothing.mp4') | Should -BeFalse
		Should -Invoke Start-Process -Times 0 -Exactly
	}
	It 'ffprobeがなければ、何も起動せず$falseを返すこと' {
		Remove-Item -LiteralPath $script:ffprobePath
		Repair-SubtitleTiming -VideoPath $script:rsVideo | Should -BeFalse
		Should -Invoke Start-Process -Times 0 -Exactly
	}
	It 'ffprobeが失敗したときは、$falseを返し、元のファイルを変更しないこと' {
		$script:rsProbeExit = 1
		Repair-SubtitleTiming -VideoPath $script:rsVideo | Should -BeFalse
		[IO.File]::ReadAllBytes($script:rsVideo)[0] | Should -Be 120
	}
	It '字幕ストリームがなければ、$falseを返し、字幕の取り出しをしないこと' {
		$script:rsProbeLines = @()
		Repair-SubtitleTiming -VideoPath $script:rsVideo | Should -BeFalse
		Should -Invoke Start-Process -Times 1 -Exactly
	}
	It '0秒字幕がなければ、$falseを返し、埋め込み直さず、元のファイルを変更しないこと' {
		$script:rsSrt = @($script:rsPlainSrt, $script:rsPlainSrt, $script:rsPlainSrt)
		Repair-SubtitleTiming -VideoPath $script:rsVideo | Should -BeFalse
		$script:rsRemuxCalled | Should -Be 0
		[IO.File]::ReadAllBytes($script:rsVideo)[0] | Should -Be 120
	}
	It '0秒字幕があれば、マージした字幕で埋め込み直してファイルを差し替え、$trueを返すこと' {
		Repair-SubtitleTiming -VideoPath $script:rsVideo | Should -BeTrue
		[IO.File]::ReadAllBytes($script:rsVideo)[0] | Should -Be 82
		$script:rsRemuxCalled | Should -Be 1
		$script:rsMergedSrt[0] | Should -BeLike "*行A`n行B*"
		@(Get-ChildItem -LiteralPath (Split-Path $script:rsVideo -Parent) -Filter '*.subfix.tmp').Count | Should -Be 0
	}
	It '映像・音声はコピーし、字幕は差し替え、言語を引き継ぐこと' {
		Repair-SubtitleTiming -VideoPath $script:rsVideo | Should -BeTrue
		$script:rsRemuxArgs | Should -BeLike '*-c copy -c:s mov_text*'
		$script:rsRemuxArgs | Should -BeLike '*-map 0 -map -0:s -map -0:d -map 1:0*'
		$script:rsRemuxArgs | Should -BeLike '*-map_chapters 0*'
		$script:rsRemuxArgs | Should -BeLike '*-metadata:s:s:0 language=jpn*'
	}
	It '複数の字幕ストリームは順に取り出して埋め込み、言語が不明(und)のストリームには言語を指定しないこと' {
		$script:rsProbeLines = @('2,jpn', '3,und')
		$script:rsCheckCount = 2
		Repair-SubtitleTiming -VideoPath $script:rsVideo | Should -BeTrue
		$script:rsRemuxArgs | Should -BeLike '*-map 1:0 -map 2:0*'
		$script:rsRemuxArgs | Should -BeLike '*language=jpn*'
		$script:rsRemuxArgs | Should -Not -BeLike '*language=und*'
		$script:rsRemuxArgs | Should -Not -BeLike '*-metadata:s:s:1*'
	}
	It '字幕の取り出しに失敗したときは、$falseを返し、元のファイルを変更しないこと' {
		$script:rsExtractExit = 1
		Repair-SubtitleTiming -VideoPath $script:rsVideo | Should -BeFalse
		[IO.File]::ReadAllBytes($script:rsVideo)[0] | Should -Be 120
	}
	It '埋め込み直しに失敗したときは、$falseを返し、元のファイルを変更しないこと' {
		$script:rsRemuxExit = 1
		Repair-SubtitleTiming -VideoPath $script:rsVideo | Should -BeFalse
		[IO.File]::ReadAllBytes($script:rsVideo)[0] | Should -Be 120
	}
	It '作成したファイルが元の90%未満なら、$falseを返し、元のファイルを変更しないこと' {
		$script:rsOutSize = 800
		Repair-SubtitleTiming -VideoPath $script:rsVideo | Should -BeFalse
		[IO.File]::ReadAllBytes($script:rsVideo)[0] | Should -Be 120
	}
	It '作成したファイルが元の90%ちょうどなら、差し替えること' {
		$script:rsOutSize = 900
		Repair-SubtitleTiming -VideoPath $script:rsVideo | Should -BeTrue
		[IO.File]::ReadAllBytes($script:rsVideo)[0] | Should -Be 82
	}
	It '字幕ストリームの数が変わってしまったときは、$falseを返し、元のファイルを変更しないこと' {
		$script:rsCheckCount = 2
		Repair-SubtitleTiming -VideoPath $script:rsVideo | Should -BeFalse
		[IO.File]::ReadAllBytes($script:rsVideo)[0] | Should -Be 120
	}
	It '想定外の例外が起きたときは、警告を出し、$falseを返し、元のファイルを変更しないこと' {
		Mock Start-Process { throw 'unexpected' }
		Repair-SubtitleTiming -VideoPath $script:rsVideo | Should -BeFalse
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.SubtitleTimingRepairFailed }
		[IO.File]::ReadAllBytes($script:rsVideo)[0] | Should -Be 120
	}
	It '成功しても失敗しても、一時ディレクトリを残さないこと' {
		$before = & $script:rsTempCount
		Repair-SubtitleTiming -VideoPath $script:rsVideo | Out-Null
		$script:rsExtractExit = 1
		Repair-SubtitleTiming -VideoPath $script:rsVideo | Out-Null
		& $script:rsTempCount | Should -Be $before
	}
}

#----------------------------------------------------------------------
# 番組の整合性チェック
#----------------------------------------------------------------------
Describe 'Invoke-IntegrityCheck' {
	BeforeAll {
		$script:icNames = @('downloadBaseDir', 'ffmpegErrorLogPath', 'histFilePath', 'histLockFilePath', 'simplifiedValidation', 'ffmpegPath', 'ffprobePath')
		$script:icSaved = @{}
		foreach ($n in $script:icNames) {
			$script:icSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
	}
	AfterAll {
		foreach ($n in $script:icSaved.Keys) {
			if ('__unset__' -eq $script:icSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:icSaved[$n] }
		}
	}
	BeforeEach {
		$dir = Join-Path $TestDrive ('ic{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path (Join-Path $dir 'sub') -Force | Out-Null
		$script:icDir = $dir
		$script:downloadBaseDir = $dir
		$script:ffmpegErrorLogPath = Join-Path $dir 'ffmpeg_error.log'
		$script:histFilePath = Join-Path $dir 'history.csv'
		$script:histLockFilePath = Join-Path $dir 'history.lock'
		$script:simplifiedValidation = $false
		$script:ffmpegPath = 'ffmpeg-x'
		$script:ffprobePath = 'ffprobe-x'
		$script:icVideo = Join-Path $dir 'sub/ep.mp4'
		Set-Content -LiteralPath $script:icVideo -Value 'video' -NoNewline
		$script:icHist = [PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/epIC000001' ; videoPath = 'sub/ep.mp4' ; downloadDate = '2026-01-01 00:00:00' ; videoValidated = '0' }
		$script:icVideoHist = [PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/epIC000001' ; videoPath = 'sub/ep.mp4' }
		$script:icExit = 0 ; $script:icErrLines = 0
		# * Export-Csvはモックせず実際に履歴ファイルへ追記させ、書き込まれたvideoValidatedを読み戻して検証する
		$script:icGetExported = { if (Test-Path -LiteralPath $script:histFilePath) { @(Import-Csv -LiteralPath $script:histFilePath | ForEach-Object { $_.videoValidated }) } else { @() } }
		Mock Get-LatestHistory { @($script:icHist) }
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Start-Sleep {}
		Mock Write-Warning {}
		Mock Invoke-FFmpegProcess {
			if ($script:icErrLines -gt 0) { [IO.File]::WriteAllLines($script:ffmpegErrorLogPath, [string[]]@(1..$script:icErrLines | ForEach-Object { "error $_" })) }
			return $script:icExit
		}
	}
	It '履歴から消えた番組のファイルを削除したときに、削除の結果(True)を画面に出さないこと' {
		Mock Get-LatestHistory { @() }
		@(Invoke-IntegrityCheck -videoHist $script:icVideoHist).Where({ $_ -is [Boolean] }).Count | Should -Be 0
		Test-Path -LiteralPath $script:icVideo | Should -BeFalse
	}
	It '未チェックの番組は、チェック中(2)を記録してからチェックし、問題がなければチェック済み(1)を記録して、ファイルを残すこと' {
		$out = @(Invoke-IntegrityCheck -videoHist $script:icVideoHist)
		(& $script:icGetExported) | Should -Be @('2', '1')
		$out | Should -Contain $script:msg.ValidationOK
		Test-Path -LiteralPath $script:icVideo | Should -BeTrue
		Should -Invoke Invoke-FFmpegProcess -Times 1 -Exactly
		Should -Invoke Wait-FileLock -Times 2 -Exactly
		Should -Invoke Unlock-File -Times 2 -Exactly
	}
	It 'エラーログファイルを作成できなければ、警告を出して中断し、チェックも履歴の更新もしないこと' {
		# * 通常のファイルの下にはファイルを作成できない。New-Itemの失敗は非終了エラーのため、-ErrorAction Stopがないと捕捉されない
		$script:ffmpegErrorLogPath = Join-Path $script:icVideo 'ffmpeg_error.log'
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.FfmpegErrFileInitializeFailed }
		Should -Invoke Invoke-FFmpegProcess -Times 0 -Exactly
		(& $script:icGetExported) | Should -BeNullOrEmpty
	}
	It '終了コードが0以外なら、チェック失敗(3)を記録し、警告を出し、ファイルを削除すること' {
		$script:icExit = 1
		Mock Remove-SavedEpisode {}
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		(& $script:icGetExported) | Should -Be @('2', '3')
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.ValidationNG }
		Test-Path -LiteralPath $script:icVideo | Should -BeFalse
		# 再配信されたときにダウンロードできるように、保存した番組の一覧から外す
		Should -Invoke Remove-SavedEpisode -Times 1 -Exactly -ParameterFilter { $VideoPage -eq $script:icVideoHist.videoPage }
	}
	It 'ffprobe/ffmpegを起動できなければ(終了コードが$null)、ファイルを削除せず、未チェック(0)に戻して、検証の中断を知らせる例外にすること' {
		$script:icExit = $null
		$err = $null
		try { Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null } catch { $err = $_ }
		$err | Should -Not -BeNullOrEmpty
		$err.FullyQualifiedErrorId | Should -BeLike 'TVerRecValidationToolUnavailable*'
		$err.Exception.Message | Should -Be ($script:msg.ValidationToolUnavailable -f 'ffmpeg-x')
		Test-Path -LiteralPath $script:icVideo | Should -BeTrue
		Should -Invoke Write-Warning -Times 0 -Exactly -ParameterFilter { $Message -eq $script:msg.ValidationNG }
		(& $script:icGetExported) | Should -Be @('2', '0')
	}
	It 'ffprobeでの簡易検査でも、起動できなければファイルを削除しないこと' {
		$script:simplifiedValidation = $true
		$script:icExit = $null
		{ Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null } | Should -Throw -ExpectedMessage ($script:msg.ValidationToolUnavailable -f 'ffprobe-x')
		Test-Path -LiteralPath $script:icVideo | Should -BeTrue
	}
	It '終了コードが0なら、出力が31行以上でも、ファイルを削除せずチェック済み(1)を記録し、先頭の行を含む警告を出すこと' {
		$script:icErrLines = 31
		$out = @(Invoke-IntegrityCheck -videoHist $script:icVideoHist)
		$out | Should -Contain $script:msg.ValidationOK
		(& $script:icGetExported) | Should -Be @('2', '1')
		Test-Path -LiteralPath $script:icVideo | Should -BeTrue
		Should -Invoke Write-Warning -Times 0 -Exactly -ParameterFilter { $Message -eq $script:msg.ValidationNG }
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*31*error 1 | error 2*' }
	}
	It '終了コードが0で、出力が30行までなら、警告を出さずにチェック済み(1)を記録すること' {
		$script:icErrLines = 30
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		(& $script:icGetExported) | Should -Be @('2', '1')
		Test-Path -LiteralPath $script:icVideo | Should -BeTrue
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '音声が入っていない番組は、ファイルを削除せずチェック済み(1)を記録し、番組のURLを含む警告を出すこと(簡易検査: <simplified>)' -ForEach @(@{ simplified = $false }, @{ simplified = $true }) {
		$script:simplifiedValidation = $simplified
		Mock Test-VideoFileHasStream { $false }
		Invoke-IntegrityCheck -VideoHist $script:icVideoHist | Out-Null
		(& $script:icGetExported) | Should -Be @('2', '1')
		Test-Path -LiteralPath $script:icVideo | Should -BeTrue
		Should -Invoke Test-VideoFileHasStream -Times 1 -Exactly -ParameterFilter { ($VideoPath -eq $script:icVideo) -and ($StreamType -eq 'a') }
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ValidationNoAudio -f 'https://tver.jp/episodes/epIC000001') }
	}
	It '<name>は、音声がないという警告を出さないこと' -ForEach @(@{ name = '音声がある番組' ; result = $true }, @{ name = '音声の有無を確認できない番組' ; result = $null }) {
		Mock Test-VideoFileHasStream { $result }
		Invoke-IntegrityCheck -VideoHist $script:icVideoHist | Out-Null
		(& $script:icGetExported) | Should -Be @('2', '1')
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It 'チェック失敗(3)の番組は、音声の有無を調べないこと' {
		$script:icExit = 1
		Mock Test-VideoFileHasStream { $false }
		Invoke-IntegrityCheck -VideoHist $script:icVideoHist | Out-Null
		Should -Invoke Test-VideoFileHasStream -Times 0 -Exactly
	}
	It '終了コードが0以外なら、出力が0行でもチェック失敗(3)とすること' {
		$script:icExit = 183 ; $script:icErrLines = 0
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		(& $script:icGetExported) | Should -Be @('2', '3')
		Test-Path -LiteralPath $script:icVideo | Should -BeFalse
	}
	It 'チェックのあと、ffmpegのエラーログを削除すること' {
		$script:icErrLines = 3
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		Test-Path -LiteralPath $script:ffmpegErrorLogPath | Should -BeFalse
	}
	It '完全検査では、デコードオプションを付けてffmpegで検査すること' {
		Invoke-IntegrityCheck -videoHist $script:icVideoHist -decodeOption '-hwaccel auto' | Out-Null
		Should -Invoke Invoke-FFmpegProcess -Times 1 -Exactly -ParameterFilter {
			($filePath -eq 'ffmpeg-x') -and ($execName -eq 'ffmpeg') -and ($ffmpegArgs -like '*-xerror -hwaccel auto -i "*sub*ep.mp4" -f null -*')
		}
	}
	It '簡易検査では、ffprobeで検査すること' {
		$script:simplifiedValidation = $true
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		Should -Invoke Invoke-FFmpegProcess -Times 1 -Exactly -ParameterFilter {
			($filePath -eq 'ffprobe-x') -and ($execName -eq 'ffprobe') -and ($ffmpegArgs -like '*-err_detect explode -i "*sub*ep.mp4"')
		}
	}
	It 'チェック済み(1)の番組は、チェックせずに他プロセスでチェック済みと表示すること' {
		$script:icHist.videoValidated = '1'
		$out = @(Invoke-IntegrityCheck -videoHist $script:icVideoHist)
		$out | Should -Contain $script:msg.ValidationCompleted
		Should -Invoke Invoke-FFmpegProcess -Times 0 -Exactly
		@(& $script:icGetExported).Count | Should -Be 0
	}
	It 'チェック中(2)の番組は、チェックせずに他プロセスでチェック中と表示すること' {
		$script:icHist.videoValidated = '2'
		$out = @(Invoke-IntegrityCheck -videoHist $script:icVideoHist)
		$out | Should -Contain $script:msg.ValidationInProgress
		Should -Invoke Invoke-FFmpegProcess -Times 0 -Exactly
	}
	It 'チェック失敗(3)の番組は、チェックせずに他プロセスで整合性エラーがあったと表示すること' {
		$script:icHist.videoValidated = '3'
		$out = @(Invoke-IntegrityCheck -videoHist $script:icVideoHist)
		$out | Should -Contain $script:msg.ValidationFailed
		Should -Invoke Invoke-FFmpegProcess -Times 0 -Exactly
	}
	It '想定外のステータスなら、履歴から削除されたものとして警告し、チェックしないこと' {
		$script:icHist.videoValidated = '9'
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.HistRecordRemoved -f $script:icVideoHist.videoPage) }
		Should -Invoke Invoke-FFmpegProcess -Times 0 -Exactly
	}
	It '履歴にレコードがなければ、警告を出し、履歴は更新せず、ダウンロードしたファイルを削除すること' {
		Mock Get-LatestHistory { @() }
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.HistRecordNotFound }
		@(& $script:icGetExported).Count | Should -Be 0
		Test-Path -LiteralPath $script:icVideo | Should -BeFalse
	}
	It '別の番組の履歴しかなければ、レコードなしとして扱うこと' {
		$script:icHist.videoPage = 'https://tver.jp/episodes/epOTHER0001'
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		@(& $script:icGetExported).Count | Should -Be 0
		Test-Path -LiteralPath $script:icVideo | Should -BeFalse
	}
	It 'チェック中(2)の記録に失敗したときは、警告を出してチェックせず、ロックを解放すること' {
		Mock Export-Csv { throw 'disk full' }
		Mock Start-Sleep {}
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.HistUpdateFailed }
		Should -Invoke Invoke-FFmpegProcess -Times 0 -Exactly
		Should -Invoke Unlock-File -Times 1 -Exactly
		Test-Path -LiteralPath $script:icVideo | Should -BeTrue
	}
	# * 以下は-ErrorAction Stopがないと、非終了エラーがcatchに届かず警告も出ないことを確認するテスト。Write-Errorを出すモックで再現する
	It 'エラーログを読み込めなくても、終了コードが0なら、警告を出すだけでファイルを削除せず、チェック済み(1)を記録すること' {
		$script:icErrLines = 1
		Mock Get-Content { Write-Error 'locked' } -ParameterFilter { $LiteralPath -eq $script:ffmpegErrorLogPath }
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.ErrorCountFailed }
		Should -Invoke Write-Warning -Times 0 -Exactly -ParameterFilter { $Message -eq $script:msg.ValidationNG }
		(& $script:icGetExported) | Should -Be @('2', '1')
		Test-Path -LiteralPath $script:icVideo | Should -BeTrue
	}
	It 'エラーログを読み込めなくても、終了コードが0以外なら、チェック失敗(3)を記録し、ファイルを削除すること' {
		$script:icErrLines = 1 ; $script:icExit = 1
		Mock Get-Content { Write-Error 'locked' } -ParameterFilter { $LiteralPath -eq $script:ffmpegErrorLogPath }
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		(& $script:icGetExported) | Should -Be @('2', '3')
		Test-Path -LiteralPath $script:icVideo | Should -BeFalse
	}
	It 'エラーログを削除できなければ、警告を出すが、チェック結果は記録すること' {
		Mock Remove-Item { Write-Error 'locked' } -ParameterFilter { $LiteralPath -eq $script:ffmpegErrorLogPath }
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.DeleteErrorFailed }
		(& $script:icGetExported) | Should -Be @('2', '1')
	}
	It 'チェックに失敗した番組のファイルを削除できなければ、警告を出すこと' {
		$script:icExit = 1
		Mock Remove-Item { Write-Error 'locked' } -ParameterFilter { $LiteralPath -like '*ep.mp4' }
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*ep.mp4*' }
		# 削除できなかったときは「3:チェック失敗」にせず「0:未チェック」に戻し、次回再チェックされるようにする
		(& $script:icGetExported) | Should -Be @('2', '0')
		Test-Path -LiteralPath $script:icVideo | Should -BeTrue
	}
	It '履歴に該当のレコードがなく、番組のファイルを削除できなければ、警告を出すこと' {
		Mock Get-LatestHistory { @() }
		Mock Remove-Item { Write-Error 'locked' } -ParameterFilter { $LiteralPath -like '*ep.mp4' }
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.HistRecordNotFound }
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*ep.mp4*' }
		Test-Path -LiteralPath $script:icVideo | Should -BeTrue
	}
	It 'チェック失敗の履歴を書き込めなければ、警告を出し、それでもファイルは削除すること' {
		$script:icExit = 1
		# * 1回目(チェック中の記録)は成功させ、2回目の書き込み前に履歴ファイルをフォルダに置き換えて、書き込みを失敗させる
		$script:icWaitCalls = 0
		Mock Wait-FileLock {
			$script:icWaitCalls++
			if ($script:icWaitCalls -eq 2) { Remove-Item -LiteralPath $script:histFilePath -Force ; New-Item -ItemType Directory -Path $script:histFilePath | Out-Null }
		}
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.HistUpdateFailed }
		Test-Path -LiteralPath $script:icVideo | Should -BeFalse
	}
	It 'チェック済みの履歴を書き込めなければ、警告を出すこと' {
		# * 1回目(チェック中の記録)は成功させ、2回目の書き込み前に履歴ファイルをフォルダに置き換えて、書き込みを失敗させる
		$script:icWaitCalls = 0
		Mock Wait-FileLock {
			$script:icWaitCalls++
			if ($script:icWaitCalls -eq 2) { Remove-Item -LiteralPath $script:histFilePath -Force ; New-Item -ItemType Directory -Path $script:histFilePath | Out-Null }
		}
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.HistUpdateFailed }
		Test-Path -LiteralPath $script:icVideo | Should -BeTrue
	}
}

#----------------------------------------------------------------------
# ファイルが存在しない番組の履歴更新
#----------------------------------------------------------------------
Describe 'Update-MissingVideoHistory' {
	BeforeAll {
		$script:umNames = @('downloadBaseDir', 'histFilePath', 'histLockFilePath')
		$script:umSaved = @{}
		foreach ($n in $script:umNames) {
			$script:umSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
	}
	AfterAll {
		foreach ($n in $script:umSaved.Keys) {
			if ('__unset__' -eq $script:umSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:umSaved[$n] }
		}
	}
	BeforeEach {
		$dir = Join-Path $TestDrive ('um{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path (Join-Path $dir 'sub') -Force | Out-Null
		$script:downloadBaseDir = $dir
		$script:histFilePath = Join-Path $dir 'history.csv'
		$script:histLockFilePath = Join-Path $dir 'history.lock'
		Set-Content -LiteralPath (Join-Path $dir 'sub/exists1.mp4') -Value 'video' -NoNewline
		Set-Content -LiteralPath (Join-Path $dir 'sub/exists2.mp4') -Value 'video' -NoNewline
		$script:umMake = { param($name) [PSCustomObject]@{ videoPage = ('https://tver.jp/episodes/{0}' -f $name) ; videoPath = ('sub/{0}.mp4' -f $name) ; downloadDate = '2026-01-01 00:00:00' ; videoValidated = '0' } }
		$script:umGetExported = { if (Test-Path -LiteralPath $script:histFilePath) { @(Import-Csv -LiteralPath $script:histFilePath) } else { @() } }
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Write-Warning {}
	}
	It 'ファイルが存在する番組だけを返し、存在しない番組は返さないこと' {
		$hists = @((& $script:umMake 'exists1'), (& $script:umMake 'missing1'), (& $script:umMake 'exists2'))
		$result = @(Update-MissingVideoHistory -VideoHists $hists)
		$result.Count | Should -Be 2
		$result.videoPath | Should -Be @('sub/exists1.mp4', 'sub/exists2.mp4')
	}
	It 'ファイルが存在しない番組は、チェック失敗(3)として、まとめて1回で履歴に追記すること' {
		$hists = @((& $script:umMake 'missing1'), (& $script:umMake 'exists1'), (& $script:umMake 'missing2'))
		Mock Remove-SavedEpisode {}
		Update-MissingVideoHistory -VideoHists $hists | Out-Null
		$exported = @(& $script:umGetExported)
		$exported.Count | Should -Be 2
		Should -Invoke Remove-SavedEpisode -Times 1 -Exactly -ParameterFilter { ($VideoPage -join ',') -eq (@($hists[0], $hists[2]).videoPage -join ',') }
		$exported.videoPath | Should -Be @('sub/missing1.mp4', 'sub/missing2.mp4')
		$exported.videoValidated | Should -Be @('3', '3')
		$exported[0].downloadDate | Should -Not -Be '2026-01-01 00:00:00'
		Should -Invoke Wait-FileLock -Times 1 -Exactly
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
	It 'ファイル名・ディレクトリ名がNFDで保存されていて、履歴のパスがNFCでも、存在するものとして返し、履歴を更新しないこと' {
		$dirNfd = '孤独のグルメ'.Normalize([System.Text.NormalizationForm]::FormD)
		$fileNfd = 'ガイド.mp4'.Normalize([System.Text.NormalizationForm]::FormD)
		New-Item -ItemType Directory -Path (Join-Path $script:downloadBaseDir $dirNfd) | Out-Null
		Set-Content -LiteralPath (Join-Path $script:downloadBaseDir $dirNfd $fileNfd) -Value 'video' -NoNewline
		$hist = [PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/epNFD00001' ; videoPath = ('{0}/{1}' -f '孤独のグルメ'.Normalize([System.Text.NormalizationForm]::FormC), 'ガイド.mp4'.Normalize([System.Text.NormalizationForm]::FormC)) ; downloadDate = '2026-01-01 00:00:00' ; videoValidated = '0' }
		$result = @(Update-MissingVideoHistory -VideoHists @($hist))
		$result.Count | Should -Be 1
		@(& $script:umGetExported).Count | Should -Be 0
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It 'ファイルが存在しない番組ごとに、「ファイルが見つかりません」の警告を出すこと' {
		$hists = @((& $script:umMake 'missing1'), (& $script:umMake 'missing2'), (& $script:umMake 'exists1'))
		Update-MissingVideoHistory -VideoHists $hists | Out-Null
		Should -Invoke Write-Warning -Times 2 -Exactly -ParameterFilter { $Message -like ('{0}*' -f $script:msg.ValidationFileNotFound) }
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*sub/missing1.mp4' }
		Should -Invoke Write-Warning -Times 0 -Exactly -ParameterFilter { $Message -eq $script:msg.ValidationNG }
	}
	It 'すべてのファイルが存在するときは、履歴を更新せず、ロックも取らないこと' {
		$hists = @((& $script:umMake 'exists1'), (& $script:umMake 'exists2'))
		$result = @(Update-MissingVideoHistory -VideoHists $hists)
		$result.Count | Should -Be 2
		@(& $script:umGetExported).Count | Should -Be 0
		Should -Invoke Wait-FileLock -Times 0 -Exactly
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It 'すべてのファイルが存在しないときは、空を返し、全件を履歴に追記すること' {
		$hists = @((& $script:umMake 'missing1'), (& $script:umMake 'missing2'))
		$result = @(Update-MissingVideoHistory -VideoHists $hists)
		$result.Count | Should -Be 0
		@(& $script:umGetExported).Count | Should -Be 2
	}
	It '空の一覧を渡したときは、空を返し、何もしないこと' {
		$result = @(Update-MissingVideoHistory -VideoHists @())
		$result.Count | Should -Be 0
		@(& $script:umGetExported).Count | Should -Be 0
		Should -Invoke Wait-FileLock -Times 0 -Exactly
	}
	It '保存先フォルダにアクセスできないときは、例外を出し、全件を失敗扱いにしないこと' {
		$script:downloadBaseDir = Join-Path $TestDrive 'um-not-exist'
		{ Update-MissingVideoHistory -VideoHists @((& $script:umMake 'exists1')) } | Should -Throw -ExpectedMessage $script:msg.DownloadDirNotAccessible
		@(& $script:umGetExported).Count | Should -Be 0
	}
	It 'ファイルの確認後に保存先へアクセスできなくなったときは、例外を出し、履歴を更新しないこと' {
		$script:umCalls = 0
		Mock Test-Path {
			if ($PathType -eq 'Container') { $script:umCalls++ ; return ($script:umCalls -le 1) }
			return $false
		}
		{ Update-MissingVideoHistory -VideoHists @((& $script:umMake 'missing1')) } | Should -Throw -ExpectedMessage $script:msg.DownloadDirNotAccessible
		Should -Invoke Wait-FileLock -Times 0 -Exactly
	}
	It '履歴への追記に失敗したときは、例外を出し、ロックを解放すること' {
		Mock Export-Csv { throw 'disk full' }
		Mock Start-Sleep {}
		{ Update-MissingVideoHistory -VideoHists @((& $script:umMake 'missing1')) } | Should -Throw -ExpectedMessage ($script:msg.UpdateFailed -f $script:msg.HistFile)
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
}

#----------------------------------------------------------------------
# 整合性チェックの対象の番組の抽出
#----------------------------------------------------------------------
Describe 'Select-UnvalidatedHistory' {
	BeforeAll {
		$script:suMake = { param($name, $validated, $path = ('sub/{0}.mp4' -f $name)) [PSCustomObject]@{ videoPage = ('https://tver.jp/episodes/{0}' -f $name) ; videoPath = $path ; downloadDate = '2026-01-01 00:00:00' ; videoValidated = $validated } }
	}
	It '未チェック(0)の番組だけを、履歴の並びのまま返すこと' {
		$hists = @((& $script:suMake 'ep0' '0'), (& $script:suMake 'ep1' '1'), (& $script:suMake 'ep2' '2'), (& $script:suMake 'ep3' '3'), (& $script:suMake 'ep4' '0'))
		$result = @(Select-UnvalidatedHistory -Hist $hists)
		$result.videoPage | Should -Be @('https://tver.jp/episodes/ep0', 'https://tver.jp/episodes/ep4')
	}
	It 'ダウンロード対象外(-- IGNORED --)の番組は、未チェックでも返さないこと' {
		$hists = @((& $script:suMake 'ep0' '0' '-- IGNORED --'), (& $script:suMake 'ep1' '0'))
		$result = @(Select-UnvalidatedHistory -Hist $hists)
		$result.videoPage | Should -Be @('https://tver.jp/episodes/ep1')
	}
	It '除外する番組に指定したものは、未チェック(0)に戻っていても返さないこと(削除できなかった番組を、同じ実行の中で繰り返しチェックしないため)' {
		$hists = @((& $script:suMake 'ep0' '0'), (& $script:suMake 'ep1' '0'), (& $script:suMake 'ep2' '0'))
		$attempted = [System.Collections.Generic.HashSet[String]]::new()
		$attempted.Add('https://tver.jp/episodes/ep1') | Out-Null
		$result = @(Select-UnvalidatedHistory -Hist $hists -ExcludeVideoPage $attempted)
		$result.videoPage | Should -Be @('https://tver.jp/episodes/ep0', 'https://tver.jp/episodes/ep2')
	}
	It '未チェックの番組がすべて除外する番組のときは、空を返すこと(未チェックの残りを0件と数えられること)' {
		$hists = @((& $script:suMake 'ep0' '0'), (& $script:suMake 'ep1' '1'))
		$attempted = [System.Collections.Generic.HashSet[String]]::new()
		$attempted.Add('https://tver.jp/episodes/ep0') | Out-Null
		@(Select-UnvalidatedHistory -Hist $hists -ExcludeVideoPage $attempted).Count | Should -Be 0
	}
	It '履歴が空($null・空の配列)のときは、例外にならず空を返すこと' {
		@(Select-UnvalidatedHistory -Hist $null).Count | Should -Be 0
		@(Select-UnvalidatedHistory -Hist @()).Count | Should -Be 0
	}
	It '履歴が1件だけ(配列でない)でも、判定できること' {
		$result = @(Select-UnvalidatedHistory -Hist (& $script:suMake 'ep0' '0'))
		$result.Count | Should -Be 1
		$result[0].videoPage | Should -Be 'https://tver.jp/episodes/ep0'
	}
}

#----------------------------------------------------------------------
# 途中で止まった整合性チェックのやり直し
#----------------------------------------------------------------------
Describe 'Reset-StalledValidation' {
	BeforeAll {
		$script:rsvSaved = @{}
		foreach ($n in 'histFilePath', 'histLockFilePath') { $script:rsvSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' } }
		# 履歴の1行を作る(HoursAgo は、downloadDate が何時間前か)
		$script:rsvMake = {
			param($name, $validated, [Double]$hoursAgo, $date = (Get-Date).AddHours(-$hoursAgo).ToString('yyyy-MM-dd HH:mm:ss'))
			[PSCustomObject]@{ videoPage = ('https://tver.jp/episodes/{0}' -f $name) ; videoPath = ('sub/{0}.mp4' -f $name) ; downloadDate = $date ; videoValidated = $validated }
		}
		$script:rsvStatus = { param($name) @(Get-LatestHistory).Where({ $_.videoPage -eq ('https://tver.jp/episodes/{0}' -f $name) }).videoValidated }
	}
	AfterAll {
		foreach ($n in $script:rsvSaved.Keys) {
			if ('__unset__' -eq $script:rsvSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:rsvSaved[$n] }
		}
	}
	BeforeEach {
		$script:histFilePath = Join-Path $TestDrive ('rsv{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:histLockFilePath = Join-Path $TestDrive 'rsv.lock'
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Write-Warning {}
	}
	It 'チェック中(2)のまま6時間を過ぎた番組だけを、未チェック(0)に戻すこと(ほかに未チェックの番組がなくても戻す)' {
		@((& $script:rsvMake 'stalled' '2' 6.1), (& $script:rsvMake 'running' '2' 5.9), (& $script:rsvMake 'done' '1' 100), (& $script:rsvMake 'failed' '3' 100)) | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
		$out = @(Reset-StalledValidation)
		$out | Should -Be @($script:msg.ClearValidationStatus)
		& $script:rsvStatus 'stalled' | Should -Be '0'
		& $script:rsvStatus 'running' | Should -Be '2' -Because '別のPCが、今チェックしているかもしれない'
		& $script:rsvStatus 'done' | Should -Be '1'
		& $script:rsvStatus 'failed' | Should -Be '3'
		@(Select-UnvalidatedHistory -Hist (Get-LatestHistory)).videoPage | Should -Be @('https://tver.jp/episodes/stalled')
	}
	It '途中で止まった番組がなければ、履歴に追記せず、何も表示しないこと' {
		@((& $script:rsvMake 'running' '2' 1), (& $script:rsvMake 'done' '1' 100)) | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
		$before = [IO.File]::ReadAllText($script:histFilePath)
		@(Reset-StalledValidation).Count | Should -Be 0
		[IO.File]::ReadAllText($script:histFilePath) | Should -Be $before
	}
	It '古い「チェック中」のあとに「チェック済」が記録されていれば、戻さないこと' {
		@((& $script:rsvMake 'ep1' '2' 30), (& $script:rsvMake 'ep1' '1' 29)) | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
		@(Reset-StalledValidation).Count | Should -Be 0
		& $script:rsvStatus 'ep1' | Should -Be '1'
	}
	It '確認してからロックするまでの間に、別のPCがチェックを始めていれば、戻さないこと' {
		@((& $script:rsvMake 'ep1' '2' 30)) | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
		$script:rsvLockCount = 0
		# 1回目のロックは最初の確認、2回目のロックは戻すとき。2回目の直前に、別のPCが0に戻してチェックを始めたことにする
		Mock Wait-FileLock {
			$script:rsvLockCount++
			if ($script:rsvLockCount -eq 2) { (& $script:rsvMake 'ep1' '2' 0) | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8 -Append }
		}
		Reset-StalledValidation | Out-Null
		$script:rsvLockCount | Should -Be 2
		@(Import-Csv -LiteralPath $script:histFilePath).videoValidated | Should -Be @('2', '2')
	}
	It '日時を読み取れない「チェック中」は、途中で止まったものとして戻すこと' {
		@((& $script:rsvMake 'ep1' '2' 0 'broken')) | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
		Test-StalledValidation -Record (& $script:rsvMake 'ep1' '2' 0 'broken') -StalledHours 6 | Should -BeTrue
		Reset-StalledValidation | Out-Null
		@(Import-Csv -LiteralPath $script:histFilePath)[-1].videoValidated | Should -Be '0'
	}
	It '履歴に追記できなければ、警告を出し、例外にせず、ロックを解除すること' {
		@((& $script:rsvMake 'ep1' '2' 30)) | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
		Mock Add-CsvRecordWithRetry { throw 'locked by test' }
		{ Reset-StalledValidation | Out-Null } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.HistUpdateFailed }
		Should -Invoke Unlock-File -Times 2 -Exactly
	}
	It '履歴ファイルがなければ、何もしないこと' {
		{ Reset-StalledValidation } | Should -Not -Throw
		Should -Invoke Wait-FileLock -Times 0 -Exactly
	}
	It 'validate_video.ps1 は、未チェックの番組を数える前に呼び出すこと' {
		$text = Get-Content -LiteralPath (Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'src/validate_video.ps1') -Raw
		$call = [Regex]::Match($text, '(?m)^Reset-StalledValidation\r?$')
		$call.Success | Should -BeTrue
		$call.Index | Should -BeLessThan $text.IndexOf('$videoNotValidatedNum =')
	}
}

#----------------------------------------------------------------------
# 保存先ディレクトリの実在する名前への解決
#----------------------------------------------------------------------
Describe 'Remove-VideoFileSafely' {
	BeforeEach { $script:rmDir = Join-Path ([System.IO.Path]::GetTempPath()) ('rmtest_{0}' -f [Guid]::NewGuid().ToString('N')) ; New-Item -ItemType Directory -Path $script:rmDir | Out-Null }
	AfterEach { if (Test-Path -LiteralPath $script:rmDir) { [System.IO.Directory]::Delete($script:rmDir, $true) } }
	It '存在するファイルを削除して$trueを返すこと' {
		$f = Join-Path $script:rmDir 'a.mp4' ; Set-Content -LiteralPath $f -Value 'x'
		Remove-VideoFileSafely -Path $f | Should -BeTrue
		Test-Path -LiteralPath $f | Should -BeFalse
	}
	It '削除できないときは原因を含む警告を出して$falseを返すこと' {
		Mock Remove-Item { throw 'locked by test' }
		$f = Join-Path $script:rmDir 'b.mp4' ; Set-Content -LiteralPath $f -Value 'x'
		Remove-VideoFileSafely -Path $f -WarningVariable w -WarningAction SilentlyContinue | Should -BeFalse
		(@($w) -join "`n") | Should -BeLike '*locked by test*'
	}
}
