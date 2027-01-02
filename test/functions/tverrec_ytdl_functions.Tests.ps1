Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	. (Join-Path $PSScriptRoot 'tverrec_functions.TestSetup.ps1')
}

AfterAll {
	if ($script:cleanupUserSetting) { Remove-Item -LiteralPath $script:userSettingPath -ErrorAction SilentlyContinue }
}

Describe 'サムネイル埋め込み設定(embedThumbnail)' {
	BeforeAll {
		# * 実際にはyt-dlpを起動せず、Start-Processに渡された引数だけを捕捉する
		Mock Invoke-StatisticsCheck {}
		Mock Start-Process {
			$script:capturedYtdlArgs = $ArgumentList
			return [PSCustomObject]@{ Id = 1 ; ExitCode = 0 ; Handle = 0 }
		}
		Mock Start-MinimizedProcess {
			$script:capturedYtdlArgs = $ArgumentList
			return [PSCustomObject]@{ Id = 1 ; ExitCode = 0 ; Handle = 0 }
		}
		$script:backup = @{}
		foreach ($name in @('debugMode', 'ytdlTimeoutSec', 'ytdlPath', 'ytdlStdOutLogPath', 'ytdlStdErrLogPath', 'videoContainerFormat', 'downloadWorkDir', 'ffmpegPath', 'embedThumbnail', 'embedSubtitle', 'embedMetatag', 'jobList')) {
			$script:backup[$name] = if (Test-Path ('Variable:Script:{0}' -f $name)) { (Get-Variable -Name $name -Scope Script).Value } else { '__UNDEFINED__' }
		}
		$script:debugMode = $true	# * ログファイルを作る分岐を避ける
		$script:ytdlTimeoutSec = 0
		$script:ytdlPath = 'yt-dlp'
		$script:ytdlStdOutLogPath = Join-Path $TestDrive 'stdout.log'
		$script:ytdlStdErrLogPath = Join-Path $TestDrive 'stderr.log'
		New-Item -ItemType File -Path $script:ytdlStdOutLogPath, $script:ytdlStdErrLogPath -Force | Out-Null
		$script:videoContainerFormat = 'mp4'
		$script:downloadWorkDir = Join-Path $TestDrive 'work'
		$script:ffmpegPath = 'ffmpeg'
		$script:embedSubtitle = $true
		$script:embedMetatag = $true
		$script:jobList = @()
		$script:videoInfo = [PSCustomObject]@{
			fileDir        = (Join-Path $TestDrive 'download').Replace('\', '/')
			filePath       = (Join-Path $TestDrive 'download/番組 第1話.mp4').Replace('\', '/')
			fileName       = '番組 第1話.mp4'
			fileTitle      = '番組 第1話'
			episodeID      = 'epabcd1234'
			episodePageURL = 'https://tver.jp/episodes/epabcd1234'
		}
	}
	AfterAll {
		foreach ($name in $script:backup.Keys) {
			if ($script:backup[$name] -is [String] -and $script:backup[$name] -eq '__UNDEFINED__') { Remove-Variable -Name $name -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $name -Scope Script -Value $script:backup[$name] }
		}
	}
	BeforeEach { $script:capturedYtdlArgs = $null }

	It 'system_setting.ps1の既定値は$true(従来どおり埋め込む)' {
		$setting = Get-Content -LiteralPath (Join-Path $script:confDir 'system_setting.ps1') -Raw
		$setting | Should -Match '(?m)^\$script:embedThumbnail = \$true\s*$'
	}
	It 'Invoke-Ytdl: $trueなら--embed-thumbnailを渡す' {
		$script:embedThumbnail = $true
		$videoInfo = $script:videoInfo
		Invoke-Ytdl -videoInfo $videoInfo 6>$null 3>$null
		$script:capturedYtdlArgs | Should -Match '--embed-thumbnail'
		$script:capturedYtdlArgs | Should -Match '--embed-chapters'
		$script:capturedYtdlArgs | Should -Match '--merge-output-format mp4'
	}
	It 'Invoke-Ytdl: $falseなら--embed-thumbnailを渡さず、他の埋め込みは維持する' {
		$script:embedThumbnail = $false
		$videoInfo = $script:videoInfo
		Invoke-Ytdl -videoInfo $videoInfo 6>$null 3>$null
		$script:capturedYtdlArgs | Should -Not -Match '--embed-thumbnail'
		$script:capturedYtdlArgs | Should -Match '--embed-chapters'
		$script:capturedYtdlArgs | Should -Match '--embed-subs'
		$script:capturedYtdlArgs | Should -Match '--embed-metadata'
	}
	It 'Invoke-NonTverYtdl: $trueなら--embed-thumbnailを渡す' {
		$script:embedThumbnail = $true
		Invoke-NonTverYtdl -videoPageURL 'https://example.com/video' 6>$null 3>$null
		$script:capturedYtdlArgs | Should -Match '--embed-thumbnail'
		$script:capturedYtdlArgs | Should -Match '--embed-chapters'
	}
	It 'Invoke-NonTverYtdl: $falseなら--embed-thumbnailを渡さず、他の埋め込みは維持する' {
		$script:embedThumbnail = $false
		Invoke-NonTverYtdl -videoPageURL 'https://example.com/video' 6>$null 3>$null
		$script:capturedYtdlArgs | Should -Not -Match '--embed-thumbnail'
		$script:capturedYtdlArgs | Should -Match '--embed-chapters'
		$script:capturedYtdlArgs | Should -Match '--embed-subs'
	}
	It 'Discussionsで案内したyoutube-dlオプション「<_>」を、TVerRecの初期値より後ろに、そのまま渡すこと' -ForEach @(
		'--no-embed-thumbnail'	# #13
		'-f "best[height<=480] / bestvideo[height<=480]+bestaudio"'	# #93
		'-f "bv[height<=720]+ba/b[height<=720]"'	# #292
	) {
		# * yt-dlpは後ろの指定を優先する。初期値の--formatや--embed-thumbnailより前に渡すと、案内した指定が効かない
		$savedOption = $script:ytdlOption
		try {
			$script:embedThumbnail = $true
			$script:ytdlOption = $_
			Invoke-Ytdl -videoInfo $script:videoInfo 6>$null 3>$null
			$line = $script:capturedYtdlArgs -join ' '
			$index = $line.IndexOf($_, [StringComparison]::Ordinal)
			foreach ($default in '--format ', '--embed-thumbnail') {
				$line.IndexOf($default, [StringComparison]::Ordinal) | Should -BeGreaterOrEqual 0 -Because $default
				$index | Should -BeGreaterThan ($line.LastIndexOf($default, [StringComparison]::Ordinal)) -Because $default
			}
		} finally { $script:ytdlOption = $savedOption }
	}
}

Describe 'yt-dlpのプラグインのディレクトリの指定' {
	BeforeAll {
		$script:pluginSavedKind = if (Test-Path Variable:Script:preferredYoutubedl) { $script:preferredYoutubedl } else { $null }
		# * Get-YtdlCommonArgumentは--ffmpeg-locationにffmpegのパスを使う
		$script:pluginSavedFfmpegPath = if (Test-Path Variable:Script:ffmpegPath) { $script:ffmpegPath } else { $null }
		$script:ffmpegPath = 'ffmpeg'
		$script:pluginDir = Join-Path $script:binDir 'yt-dlp-plugins'
		# * 受け取った引数を1行ずつファイルに書き出してから、字幕なし(NA)を返す偽物のyt-dlpで、字幕判定に渡された引数を取り出す
		function script:Get-SubtitleCheckArgument {
			$argsFile = Join-Path $TestDrive ('ytdl-args{0}.txt' -f [Guid]::NewGuid().ToString('N'))
			$fakeYtdl = Join-Path $TestDrive ('yt-dlp-args{0}' -f [Guid]::NewGuid().ToString('N'))
			Set-Content -LiteralPath $fakeYtdl -Value ("#!/bin/sh`nfor a in `"`$@`"; do echo `"`$a`" >> '{0}'; done`necho NA`n" -f $argsFile) -NoNewline
			& chmod a+x $fakeYtdl
			$saved = if (Test-Path Variable:Script:ytdlPath) { $script:ytdlPath } else { $null }
			try {
				$script:ytdlPath = $fakeYtdl
				Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Should -Be '0'
			} finally { if ($null -eq $saved) { Remove-Variable -Name ytdlPath -Scope Script -ErrorAction SilentlyContinue } else { $script:ytdlPath = $saved } }
			return @(Get-Content -LiteralPath $argsFile)
		}
	}
	AfterAll {
		if ($null -eq $script:pluginSavedKind) { Remove-Variable -Name preferredYoutubedl -Scope Script -ErrorAction SilentlyContinue }
		else { $script:preferredYoutubedl = $script:pluginSavedKind }
		if ($null -eq $script:pluginSavedFfmpegPath) { Remove-Variable -Name ffmpegPath -Scope Script -ErrorAction SilentlyContinue }
		else { $script:ffmpegPath = $script:pluginSavedFfmpegPath }
	}

	It 'Get-YtdlCommonArgument: <Kind>では、bin直下のyt-dlp-pluginsだけを--plugin-dirsで渡し、個人用の設定ファイルを読ませないこと' -ForEach @(@{ Kind = 'yt-dlp' }, @{ Kind = 'yt-dlp-nightly' }) {
		$script:preferredYoutubedl = $Kind
		$ytdlArgs = @(Get-YtdlCommonArgument -BaseArgs '' -SaveDir 'home:/save' -TempDir 'temp:/work')
		$ytdlArgs | Should -Contain '--ignore-config'
		[Array]::IndexOf($ytdlArgs, '--no-plugin-dirs') | Should -Be ([Array]::IndexOf($ytdlArgs, ('--plugin-dirs "{0}"' -f $script:pluginDir)) - 1)
		$ytdlArgs | Should -Contain ('--plugin-dirs "{0}"' -f $script:pluginDir)
		@($ytdlArgs | Where-Object { $_ -like '--plugin-dirs*' }).Count | Should -Be 1
	}
	It 'Get-YtdlCommonArgument: ytdl-patchedでは、--plugin-dirsを渡さないこと' {
		$script:preferredYoutubedl = 'ytdl-patched'
		$ytdlArgs = @(Get-YtdlCommonArgument -BaseArgs '' -SaveDir 'home:/save' -TempDir 'temp:/work')
		@($ytdlArgs | Where-Object { $_ -like '*--plugin-dirs*' }).Count | Should -Be 0
		@($ytdlArgs | Where-Object { $null -eq $_ }).Count | Should -Be 0
	}
	It 'Get-VideoSubtitleStatus: <Kind>では、字幕の有無を調べるときも、bin直下のyt-dlp-pluginsだけを渡し、個人用の設定ファイルを読ませないこと' -Skip:$IsWindows -ForEach @(@{ Kind = 'yt-dlp' }, @{ Kind = 'yt-dlp-nightly' }) {
		$script:preferredYoutubedl = $Kind
		$passed = Get-SubtitleCheckArgument
		$index = [Array]::IndexOf($passed, $script:pluginDir)
		$index | Should -BeGreaterThan 0
		$passed[$index - 1] | Should -Be '--plugin-dirs'
		@($passed | Where-Object { $_ -eq '--plugin-dirs' }).Count | Should -Be 1
		$passed | Should -Contain '--ignore-config'
		$passed[$index - 2] | Should -Be '--no-plugin-dirs'
	}
	It 'Get-VideoSubtitleStatus: ytdl-patchedでは、--plugin-dirsを渡さず、空の引数も渡さないこと' -Skip:$IsWindows {
		$script:preferredYoutubedl = 'ytdl-patched'
		$passed = Get-SubtitleCheckArgument
		$passed | Should -Not -Contain '--plugin-dirs'
		$passed | Should -Not -Contain ''
		$passed[-1] | Should -Be 'https://tver.jp/episodes/epx'
	}
}

Describe 'Format-YtdlDirPath' {
	It 'Windowsでは、ドライブ名だけのパス(C:)の末尾に\\を付けること' -Skip:(-not $IsWindows) {
		Format-YtdlDirPath -Path 'C:' | Should -BeExactly 'C:\\'
	}
	It 'Windows以外では、C:をそのまま返すこと' -Skip:$IsWindows {
		Format-YtdlDirPath -Path 'C:' | Should -BeExactly 'C:'
	}
	It 'ドライブ名だけではないパス「<Path>」は、そのまま返すこと' -ForEach @(
		@{ Path = '/mnt/video' }
		@{ Path = 'C:\video' }
	) {
		Format-YtdlDirPath -Path $Path | Should -BeExactly $Path
	}
	It '空文字は、空文字のまま返すこと' {
		Format-YtdlDirPath -Path '' | Should -BeExactly ''
	}
}

Describe 'Get-ProcessCountByPath / Get-YtdlProcessCount / Get-FfmpegProcessCount' -Skip:$IsWindows {
	BeforeAll {
		$script:procDir = Join-Path ([IO.Path]::GetTempPath()) ('TVerRecProc{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:procDir | Out-Null
		# * Linuxでは、sleepが名前で動作を切り替える1つのバイナリ(uutilsなど)の場合、別名でコピーすると起動直後に終了するため、shのコピーで待機する
		# * 「; :」は、shがsleepをexecで置き換えて、コマンドラインが変わるのを防ぐため
		$fakeSrcName = if ($IsLinux) { 'sh' } else { 'sleep' }
		$script:fakeArgs = if ($IsLinux) { @('-c', '"sleep 60; :"') } else { @('60') }
		$fakeSrc = Get-Item -LiteralPath (Get-Command $fakeSrcName -CommandType Application | Select-Object -First 1).Source
		if ($fakeSrc.LinkTarget) { $fakeSrc = $fakeSrc.ResolveLinkTarget($true) }
		$script:fakeFfmpeg = Join-Path $script:procDir 'ffmpeg'
		Copy-Item -LiteralPath $fakeSrc.FullName -Destination $script:fakeFfmpeg
		$script:otherFfmpeg = Join-Path $script:procDir 'other-bin/ffmpeg'
		New-Item -ItemType Directory -Path (Split-Path $script:otherFfmpeg) | Out-Null
		Copy-Item -LiteralPath $fakeSrc.FullName -Destination $script:otherFfmpeg
		# * macOSでは、コピーしたシステムのコマンドは署名が無効になり、起動直後に強制終了される場合があるため、署名し直す
		if ($IsMacOS) { foreach ($fake in @($script:fakeFfmpeg, $script:otherFfmpeg)) { & codesign --force --sign - $fake *> $null } }
		$script:fakeYtdl = Join-Path $script:procDir 'yt-dlp'
		Set-Content -LiteralPath $script:fakeYtdl -Value "#!/usr/bin/env python3`nimport time`ntime.sleep(60)`n"
		chmod +x $script:fakeYtdl
		$script:started = @()
		$script:saveFfmpegPath = if (Test-Path Variable:Script:ffmpegPath) { $script:ffmpegPath } else { $null }
		$script:saveYtdlPath = if (Test-Path Variable:Script:ytdlPath) { $script:ytdlPath } else { $null }
	}
	AfterAll {
		foreach ($p in $script:started) { try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch { Write-Debug $_ } }
		Remove-Item -LiteralPath $script:procDir -Recurse -Force -ErrorAction SilentlyContinue
		$script:ffmpegPath = $script:saveFfmpegPath
		$script:ytdlPath = $script:saveYtdlPath
	}
	AfterEach {
		foreach ($p in $script:started) { try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch { Write-Debug $_ } }
		$script:started = @()
		Start-Sleep -Milliseconds 300
	}
	It 'プロセスがなければ0' {
		Get-ProcessCountByPath -Path $script:fakeFfmpeg | Should -Be 0
	}
	It '指定した実行ファイルのプロセスだけを数える(別パスの同名プロセスは数えない)' {
		$script:started += Start-Process -FilePath $script:fakeFfmpeg -ArgumentList $script:fakeArgs -PassThru
		$script:started += Start-Process -FilePath $script:otherFfmpeg -ArgumentList $script:fakeArgs -PassThru
		Start-Sleep -Milliseconds 500
		Get-ProcessCountByPath -Path $script:fakeFfmpeg | Should -Be 1
		Get-ProcessCountByPath -Path $script:otherFfmpeg | Should -Be 1
	}
	It '引数にパスが含まれているだけのプロセスは数えない' {
		$script:started += Start-Process -FilePath 'sh' -ArgumentList @('-c', '"sleep 60"', ('"{0}"' -f $script:fakeFfmpeg)) -PassThru
		Start-Sleep -Milliseconds 500
		$script:started[-1].HasExited | Should -BeFalse	# 起動直後に終了して素通りしていないことの確認
		Get-ProcessCountByPath -Path $script:fakeFfmpeg | Should -Be 0
	}
	It '-AllowInterpreter指定時はpython経由のスクリプトも数える' -Skip:(-not (Get-Command python3 -ErrorAction Ignore)) {
		$script:started += Start-Process -FilePath $script:fakeYtdl -PassThru
		Start-Sleep -Milliseconds 800
		Get-ProcessCountByPath -Path $script:fakeYtdl -AllowInterpreter | Should -Be 1
		Get-ProcessCountByPath -Path $script:fakeYtdl | Should -Be 0
	}
	It 'Get-FfmpegProcessCountは$script:ffmpegPathのプロセスだけを数える' {
		$script:ffmpegPath = $script:fakeFfmpeg
		$script:started += Start-Process -FilePath $script:fakeFfmpeg -ArgumentList $script:fakeArgs -PassThru
		$script:started += Start-Process -FilePath $script:otherFfmpeg -ArgumentList $script:fakeArgs -PassThru
		Start-Sleep -Milliseconds 500
		Get-FfmpegProcessCount | Should -Be 1
	}
	It 'Get-YtdlProcessCountは$script:ytdlPathのプロセスだけを数える' -Skip:(-not (Get-Command python3 -ErrorAction Ignore)) {
		$script:ytdlPath = $script:fakeYtdl
		Get-YtdlProcessCount | Should -Be 0
		$script:started += Start-Process -FilePath $script:fakeYtdl -PassThru
		Start-Sleep -Milliseconds 800
		Get-YtdlProcessCount | Should -Be 1
	}
	Context '起動元が終了して取り残されたyt-dlp' -Skip:(-not (Get-Command python3 -ErrorAction Ignore)) {
		BeforeEach {
			$script:ytdlPath = $script:fakeYtdl
			$script:reportedOrphanIds = @()
			# shに起動させ、shだけを先に終わらせて、取り残された状態にする
			$script:orphanId = [Int](& /bin/sh -c '"$1" > /dev/null 2>&1 & echo $!' sh $script:fakeYtdl)
			$script:started += Get-Process -Id $script:orphanId
			Start-Sleep -Milliseconds 800
		}
		It 'ダウンロード中には数えず、プロセスIDを添えて、1回だけ知らせること' {
			Get-ProcessCountByPath -Path $script:fakeYtdl -AllowInterpreter | Should -Be 1
			$first = @(Get-YtdlProcessCount 3>&1)
			@($first.Where({ $_ -isnot [System.Management.Automation.WarningRecord] })) | Should -Be 0
			$warnings = @($first.Where({ $_ -is [System.Management.Automation.WarningRecord] }))
			$warnings.Count | Should -Be 1
			$warnings[0].Message | Should -Be ($script:msg.OrphanProcessFound -f 'yt-dlp', 1, $script:orphanId)
			@(Get-YtdlProcessCount 3>&1) | Should -Be 0
		}
		It 'TVerRecが起動したものは、そのまま数えること' {
			$script:started += Start-Process -FilePath $script:fakeYtdl -PassThru
			Start-Sleep -Milliseconds 800
			Get-YtdlProcessCount 3>$null | Should -Be 1
		}
		It '取り残されたものだけなら、ダウンロードの終了を待たないこと' {
			Mock Start-Sleep { if ($Seconds -eq 10) { throw '待っている' } }
			Mock Receive-YtdlMonitorJob {}
			{ Wait-DownloadCompletion 3>$null } | Should -Not -Throw
		}
	}
}

#----------------------------------------------------------------------
# youtube-dlプロセスの空き待ち
#----------------------------------------------------------------------
Describe 'Wait-YtdlProcess' {
	BeforeEach {
		$script:wypCalls = [System.Collections.Generic.List[String]]::new()
		Mock Receive-YtdlMonitorJob { $script:wypCalls.Add($(if ($Wait) { 'wait' } else { 'receive' })) }
	}
	It '空きを確認するたびに、その前に、タイムアウト監視ジョブの警告を表示すること(監視ジョブの終了は待たない)' {
		$script:ytdlCountQueue = [System.Collections.Generic.Queue[Int32]]::new([Int32[]]@(5, 5, 0))
		Mock Get-YtdlProcessCount { $script:wypCalls.Add('count') ; $script:ytdlCountQueue.Dequeue() }
		Mock Start-Sleep {}
		Wait-YtdlProcess 5 6>$null | Out-Null
		($script:wypCalls -join ',') | Should -Be 'receive,count,receive,count,receive,count'
	}
	It '同時実行数が上限に達している間は、5秒間隔で空きを確認する' {
		$script:ytdlCountQueue = [System.Collections.Generic.Queue[Int32]]::new([Int32[]]@(5, 5, 0))
		Mock Get-YtdlProcessCount { $script:ytdlCountQueue.Dequeue() }
		Mock Start-Sleep {}
		Wait-YtdlProcess 5 6>$null | Out-Null
		Should -Invoke Start-Sleep -Times 2 -Exactly -ParameterFilter { $Seconds -eq 5 }
	}
	It '上限未満なら待たない' {
		Mock Get-YtdlProcessCount { 4 }
		Mock Start-Sleep {}
		Wait-YtdlProcess 5 6>$null | Out-Null
		Should -Invoke Start-Sleep -Times 0 -Exactly
	}
}

#----------------------------------------------------------------------
# youtube-dl / ffmpegのプロセスが終わるまで待機
#----------------------------------------------------------------------
Describe 'Wait-DownloadCompletion' {
	BeforeEach {
		Mock Start-Sleep {}
		Mock Write-Information {}
		$script:wdcCalls = [System.Collections.Generic.List[String]]::new()
		Mock Receive-YtdlMonitorJob { $script:wdcCalls.Add($(if ($Wait) { 'wait' } else { 'receive' })) }
	}
	It '待っている間は、確認のたびにタイムアウト監視ジョブの警告を表示し、すべて終了したあとは、監視ジョブの終了を待ってから表示すること' {
		$script:wdcQueue = [System.Collections.Generic.Queue[Int32]]::new([Int32[]]@(3, 2, 0))
		Mock Get-YtdlProcessCount { $script:wdcCalls.Add('count') ; $script:wdcQueue.Dequeue() }
		Wait-DownloadCompletion
		($script:wdcCalls -join ',') | Should -Be 'count,receive,count,receive,count,wait'
	}
	It 'プロセスがなくても、監視ジョブの終了を待って、残った警告を表示すること' {
		Mock Get-YtdlProcessCount { $script:wdcCalls.Add('count') ; 0 }
		Wait-DownloadCompletion
		($script:wdcCalls -join ',') | Should -Be 'count,wait'
	}
	It 'プロセスがなければ待機しない' {
		Mock Get-YtdlProcessCount { 0 }
		Wait-DownloadCompletion
		Should -Invoke Start-Sleep -Times 0 -Exactly
		Should -Invoke Write-Information -Times 0 -Exactly
	}
	It 'プロセスが0になるまで、10秒ごとに確認し、プロセス数を表示すること' {
		$script:wdcQueue = [System.Collections.Generic.Queue[Int32]]::new([Int32[]]@(3, 2, 0))
		Mock Get-YtdlProcessCount { $script:wdcQueue.Dequeue() }
		Wait-DownloadCompletion
		Should -Invoke Start-Sleep -Times 2 -Exactly -ParameterFilter { $Seconds -eq 10 }
		Should -Invoke Write-Information -Times 2 -Exactly
		Should -Invoke Get-YtdlProcessCount -Times 3 -Exactly
	}
}

Describe 'Invoke-Ytdl / Invoke-NonTverYtdl のyt-dlp起動方法' {
	BeforeAll {
		$script:ysSaved = @{}
		foreach ($n in 'debugMode', 'ytdlTimeoutSec', 'ytdlPath', 'ytdlStdOutLogPath', 'ytdlStdErrLogPath', 'videoContainerFormat', 'downloadWorkDir', 'ffmpegPath', 'embedThumbnail', 'embedSubtitle', 'embedMetatag', 'jobList', 'rateLimit', 'parallelDownloadNumPerFile', 'windowShowStyle', 'proxyUrl', 'ytdlRandomIp') {
			$script:ysSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		function script:Invoke-YtdlVariant {
			Param ([String]$Name)
			if ($Name -eq 'Invoke-Ytdl') {
				$vi = [PSCustomObject]@{ fileDir = (Join-Path $TestDrive 'download').Replace('\', '/') ; filePath = (Join-Path $TestDrive 'download/番組.mp4').Replace('\', '/') ; fileName = '番組.mp4' ; fileTitle = '番組' ; episodeID = 'epabcd1234' ; episodePageURL = 'https://tver.jp/episodes/epabcd1234' }
				Invoke-Ytdl -videoInfo $vi
			} else { Invoke-NonTverYtdl -videoPageURL 'https://example.com/video' }
		}
	}
	AfterAll {
		foreach ($n in $script:ysSaved.Keys) {
			if ('__unset__' -eq $script:ysSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:ysSaved[$n] }
		}
	}
	BeforeEach {
		$script:debugMode = $false
		$script:ytdlTimeoutSec = 0
		$script:ytdlPath = 'yt-dlp'
		$script:ytdlStdOutLogPath = Join-Path $TestDrive 'ytdl_stdout.log'
		$script:ytdlStdErrLogPath = Join-Path $TestDrive 'ytdl_stderr.log'
		$script:videoContainerFormat = 'mp4'
		$script:downloadWorkDir = Join-Path $TestDrive 'work'
		$script:ffmpegPath = 'ffmpeg'
		$script:embedThumbnail = $true
		$script:embedSubtitle = $true
		$script:embedMetatag = $true
		$script:jobList = @()
		$script:rateLimit = 0
		$script:parallelDownloadNumPerFile = 2
		$script:windowShowStyle = 'Minimized'
		$script:proxyUrl = ''
		$script:ytdlRandomIp = $false
		$script:spParams = $null
		$script:spCalls = 0
		Mock Invoke-StatisticsCheck {}
		Mock Write-Warning {}
		Mock Start-Process {
			$script:spCalls++
			# * 渡された引数を保持する(指定されなかった項目は$null)
			$script:spParams = @{ ArgumentList = $ArgumentList ; Wait = $Wait ; RedirectStandardOutput = $RedirectStandardOutput ; RedirectStandardError = $RedirectStandardError ; WindowStyle = $WindowStyle }
			return [PSCustomObject]@{ Id = 1 ; ExitCode = 0 ; Handle = 0 ; StartTime = $script:ysStartTime }
		}
		# * WindowsでMinimizedのときは、Start-Processの代わりにこちらで起動する。ほかの項目の確認は、どちらで起動しても同じように行えるようにする
		Mock Start-MinimizedProcess {
			$script:minimizedCalls++
			return (Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -PassThru)
		}
		$script:minimizedCalls = 0
		Mock Start-Job { return [PSCustomObject]@{ Id = 77 } }
		$script:ysStartTime = [DateTime]::new(2026, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
	}
	Context 'ダウンロード速度の制限(rateLimit)' {
		It '<Name>: 0または空なら--limit-rateを渡さないこと' -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			foreach ($v in @(0, '')) {
				$script:rateLimit = $v
				Invoke-YtdlVariant -Name $Name 6>$null
				$script:spParams['ArgumentList'] | Should -Not -Match '--limit-rate'
			}
		}
		It '<Name>: 指定値(Mbps)を「同時ダウンロード数」で割って、1スレッドあたりのバイト/秒(単位なし)で渡すこと' -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			$script:rateLimit = 100	# 100,000,000 / 8 / 2 = 6,250,000
			Invoke-YtdlVariant -Name $Name 6>$null
			$script:spParams['ArgumentList'] | Should -Match '--limit-rate 6250000( |$)'
		}
		It '<Name>: 設定値が小さくても、MB/sに切り上げず、設定値に見合う速度で渡すこと' -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			# * 以前はMB/sの整数に切り上げていたため、10Mbps・同時数10でも1M×10≒80Mbps(8倍)出ていた
			$script:rateLimit = 10 ; $script:parallelDownloadNumPerFile = 10	# 10,000,000 / 8 / 10 = 125,000
			Invoke-YtdlVariant -Name $Name 6>$null
			$script:spParams['ArgumentList'] | Should -Match '--limit-rate 125000( |$)'
			$script:rateLimit = 100 ; $script:parallelDownloadNumPerFile = 10	# 100,000,000 / 8 / 10 = 1,250,000
			Invoke-YtdlVariant -Name $Name 6>$null
			$script:spParams['ArgumentList'] | Should -Match '--limit-rate 1250000( |$)'
			$script:rateLimit = 1 ; $script:parallelDownloadNumPerFile = 3	# 1,000,000 / 8 / 3 = 41,666.6… → 41,667
			Invoke-YtdlVariant -Name $Name 6>$null
			$script:spParams['ArgumentList'] | Should -Match '--limit-rate 41667( |$)'
		}
		It '<Name>: 同時ダウンロード数が0・空でも例外にならず、1として計算した--limit-rateを渡すこと' -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			foreach ($v in @(0, '')) {
				$script:rateLimit = 100	# 100,000,000 / 8 / 1 = 12,500,000
				$script:parallelDownloadNumPerFile = $v
				{ Invoke-YtdlVariant -Name $Name 6>$null } | Should -Not -Throw
				$script:spParams['ArgumentList'] | Should -Match '--limit-rate 12500000( |$)'
			}
		}
	}
	It 'Invoke-Ytdl: 記号を含む名前でも、ダウンロード後に、エピソードIDの名前から番組名に変える命令を、正しく組み立てること(<FileName>)' -ForEach @(
		@{ FileName = "It's Dad's & co [新] 100%.mp4" }
		@{ FileName = 'あ{}い #1 (字).mp4' }
	) {
		$dir = (Join-Path $TestDrive "King & Prince's [1]").Replace('\', '/')
		Invoke-Ytdl -videoInfo ([PSCustomObject]@{ fileDir = $dir ; filePath = ('{0}/{1}' -f $dir, $FileName) ; fileName = $FileName ; fileTitle = 'T' ; episodeID = 'epabcd1234' ; episodePageURL = 'https://tver.jp/episodes/epabcd1234' }) 6>$null
		$match = [Regex]::Match($script:spParams['ArgumentList'], '--exec "after_video:pwsh -NoProfile -Command \\"(?<command>.+?)\\""')
		$match.Success | Should -BeTrue
		$parseErrors = $null
		$ast = [System.Management.Automation.Language.Parser]::ParseInput($match.Groups['command'].Value, [Ref]$null, [Ref]$parseErrors)
		@($parseErrors).Count | Should -Be 0
		$commands = @($ast.FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] }, $true))
		$commands.ForEach({ $_.GetCommandName() }) | Should -Be @('Remove-Item', 'Rename-Item')
		# 同じ名前の古いファイルを消してから、エピソードIDの名前のファイルの名前を変える。角かっこを文字として扱うよう、-LiteralPathを使う
		$commands.ForEach({ $_.CommandElements[1].ParameterName }) | Should -Be @('LiteralPath', 'LiteralPath')
		# * 「%」などを含む名前は、「+」でつないだ式になるため、実行した結果で確かめる
		$getValue = { Param ($Element) & ([ScriptBlock]::Create($Element.Extent.Text)) }
		& $getValue $commands[0].CommandElements[2] | Should -BeExactly ('{0}/{1}' -f $dir, $FileName)
		& $getValue $commands[1].CommandElements[2] | Should -BeExactly ('{0}/epabcd1234.mp4' -f $dir)
		& $getValue $commands[1].CommandElements[4] | Should -BeExactly $FileName
		$script:spParams['ArgumentList'] | Should -Match '--output "epabcd1234\.mp4"'
	}
	It '<Name>: 「youtube-dlオプション」の引用符と角かっこを変えずに、URLより前に渡すこと' -ForEach @(@{ Name = 'Invoke-Ytdl' ; Url = 'https://tver.jp/episodes/epabcd1234' }, @{ Name = 'Invoke-NonTverYtdl' ; Url = 'https://example.com/video' }) {
		$saved = $script:ytdlOption
		$script:ytdlOption = '-f "bv[height<=480]+ba/b[height<=480]"'
		try { Invoke-YtdlVariant -Name $Name 6>$null } finally { $script:ytdlOption = $saved }
		$script:spParams['ArgumentList'] | Should -BeLike ('* {0} {1} *' -f [WildcardPattern]::Escape('-f "bv[height<=480]+ba/b[height<=480]"'), $Url)
	}
	It 'Invoke-NonTverYtdl: TVer以外の番組のファイル名の設定を、そのまま渡すこと' {
		$saved = $script:ytdlNonTVerFileName
		$script:ytdlNonTVerFileName = '%(title)s [%(id)s].%(ext)s'
		try { Invoke-YtdlVariant -Name 'Invoke-NonTverYtdl' 6>$null } finally { $script:ytdlNonTVerFileName = $saved }
		$script:spParams['ArgumentList'] | Should -BeLike ('*--output "{0}"' -f [WildcardPattern]::Escape('%(title)s [%(id)s].%(ext)s'))
	}
	It 'Invoke-Ytdl: 番組名に「%(」があっても、yt-dlpの置き換えの指定として渡さないこと(<_>)' -ForEach @('視聴率20%(関東) SP', '20%(title)s') {
		# * yt-dlpが、危険な置き換えとしてエラーにし、ダウンロードできない
		$dir = (Join-Path $TestDrive 'download').Replace('\', '/')
		Invoke-Ytdl -videoInfo ([PSCustomObject]@{ fileDir = $dir ; filePath = ('{0}/{1}.mp4' -f $dir, $_) ; fileName = ('{0}.mp4' -f $_) ; fileTitle = 'T' ; episodeID = 'epabcd1234' ; episodePageURL = 'https://tver.jp/episodes/epabcd1234' }) 6>$null
		[Regex]::Match($script:spParams['ArgumentList'], '--exec "after_video:.+?\\""').Value | Should -Not -Match '%\('
	}
	It 'Invoke-Ytdl: 保存先のフォルダ名に、PowerShellが引用符とみなす文字(<Code>)があっても、名前を変える命令が壊れないこと' -ForEach @(@{ Code = 0x2018 }, @{ Code = 0x2019 }, @{ Code = 0x201A }, @{ Code = 0x201B }) {
		$dir = '/d{0}x' -f [char]$Code
		Invoke-Ytdl -videoInfo ([PSCustomObject]@{ fileDir = $dir ; filePath = ('{0}/a.mp4' -f $dir) ; fileName = 'a.mp4' ; fileTitle = 'T' ; episodeID = 'epabcd1234' ; episodePageURL = 'https://tver.jp/episodes/epabcd1234' }) 6>$null
		$command = [Regex]::Match($script:spParams['ArgumentList'], '-Command \\"(?<command>.+?)\\""').Groups['command'].Value
		$command | Should -Not -BeNullOrEmpty
		$ast = [System.Management.Automation.Language.Parser]::ParseInput($command, [Ref]$null, [Ref]$null)
		$commands = @($ast.FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] }, $true))
		$commands.ForEach({ $_.GetCommandName() }) | Should -Be @('Remove-Item', 'Rename-Item')
		$commands[1].CommandElements[2].Value | Should -BeExactly ('{0}/epabcd1234.mp4' -f $dir)
	}
	It 'ConvertTo-YtdlExecLiteral: 「<_>」を、yt-dlpやcmdに置き換えられない形にし、PowerShellが読むと元の名前に戻ること' -ForEach @('視聴率20%(関東)', '%d%s', '{}', '%TEMP%', '100%', "It's {} %(id)s", '普通の名前') {
		$literal = ConvertTo-YtdlExecLiteral -Text $_
		$literal | Should -Not -Match "%[^']"
		$literal | Should -Not -Match '\{\}'
		& ([ScriptBlock]::Create($literal)) | Should -BeExactly $_
	}
	It 'Invoke-Ytdl: 保存先のフォルダ名に「$」があっても、シェルで展開されない形で渡すこと' -Skip:$IsWindows {
		Invoke-Ytdl -videoInfo ([PSCustomObject]@{ fileDir = '/d$HOMEx' ; filePath = '/d$HOMEx/a.mp4' ; fileName = 'a.mp4' ; fileTitle = 'T' ; episodeID = 'epabcd1234' ; episodePageURL = 'https://tver.jp/episodes/epabcd1234' }) 6>$null
		[Regex]::Match($script:spParams['ArgumentList'], '--exec "after_video:.+?\\""').Value | Should -Not -Match '(?<!\\)\$HOMEx'
	}
	It 'Invoke-Ytdl: 保存先がドライブの直下のときも、作業フォルダと同じ変換を通して渡すこと' {
		Mock Format-YtdlDirPath { 'CONVERTED({0})' -f $Path }
		Invoke-Ytdl -videoInfo ([PSCustomObject]@{ fileDir = 'D:' ; filePath = 'D:/a.mp4' ; fileName = 'a.mp4' ; fileTitle = 'T' ; episodeID = 'epabcd1234' ; episodePageURL = 'https://tver.jp/episodes/epabcd1234' }) 6>$null
		$script:spParams['ArgumentList'] | Should -Match 'home:CONVERTED\(D:\)'
	}
	It 'Invoke-Ytdl: mp4以外では、マージ形式や埋め込みのオプションを渡さないこと' {
		$script:videoContainerFormat = 'ts'
		Invoke-YtdlVariant -Name 'Invoke-Ytdl' 6>$null
		$script:spParams['ArgumentList'] | Should -Not -Match '--merge-output-format'
		$script:spParams['ArgumentList'] | Should -Not -Match '--embed-'
	}
	It 'Invoke-Ytdl: 字幕ファイルを残す設定では、番組ファイルと同じ場所・同じ名前で保存する引数を、最後に付けること(<_>)' -ForEach @('mp4', 'ts') {
		$script:videoContainerFormat = $_
		$script:saveSubtitleFile = $true
		try { Invoke-YtdlVariant -Name 'Invoke-Ytdl' 6>$null } finally { $script:saveSubtitleFile = $false }
		$arguments = $script:spParams['ArgumentList']
		$arguments | Should -Match '--write-subs --sub-langs all --convert-subs srt'
		$arguments | Should -Match '--output "subtitle:番組\.%\(ext\)s"'
		[Regex]::Matches($arguments, '--paths "subtitle:([^"]+)"')[-1].Groups[1].Value | Should -BeLike '*download'
	}
	It 'Invoke-Ytdl: 字幕ファイルを残さない設定では、字幕ファイルの引数を付けないこと' {
		$script:videoContainerFormat = 'ts'
		$script:saveSubtitleFile = $false
		Invoke-YtdlVariant -Name 'Invoke-Ytdl' 6>$null
		$script:spParams['ArgumentList'] | Should -Not -Match 'subtitle:|--write-subs'
	}
	It 'Get-YtdlSubtitleFileArgument: 番組名の「%」を二重にすること' {
		$script:saveSubtitleFile = $true
		try { Get-YtdlSubtitleFileArgument -SaveDir '/tmp' -FileName '100%.mp4' | Should -Contain '--output "subtitle:100%%.%(ext)s"' } finally { $script:saveSubtitleFile = $false }
	}
	Context '動画に書き込む題名と、番組ページのURL' {
		BeforeEach { $script:embedFileNameAsTitle = $false ; $script:embedWithoutPageUrl = $false }
		AfterAll { $script:embedFileNameAsTitle = $false ; $script:embedWithoutPageUrl = $false }
		It '既定では、題名もURLも変えないこと' {
			Get-YtdlMp4Argument -Title '番組 Ep1' | Should -Not -Match '--replace-in-metadata|--parse-metadata'
		}
		It '題名をファイル名に合わせる設定では、題名を置き換える引数を付けること' {
			$script:embedFileNameAsTitle = $true
			Get-YtdlMp4Argument -Title '番組 100% Ep1' | Should -Contain '--replace-in-metadata title "(?s)^.*$" "番組 100% Ep1"'
		}
		It '題名の「\」と「"」で、引数や置き換えの指定が壊れないこと' {
			$script:embedFileNameAsTitle = $true
			Get-YtdlMp4Argument -Title 'a\1"b' | Should -Contain '--replace-in-metadata title "(?s)^.*$" "a\\1b"'
		}
		It 'URLを書き込まない設定では、URLを空にする引数を付けること' {
			$script:embedWithoutPageUrl = $true
			Get-YtdlMp4Argument | Should -Contain '--parse-metadata ":(?P<meta_comment>)" --parse-metadata ":(?P<meta_purl>)"'
		}
		It 'メタタグを埋め込まない設定では、どちらの引数も付けないこと' {
			$script:embedMetatag = $false ; $script:embedFileNameAsTitle = $true ; $script:embedWithoutPageUrl = $true
			Get-YtdlMp4Argument -Title '番組' | Should -Not -Match '--replace-in-metadata|--parse-metadata'
		}
		It 'Invoke-Ytdl: 切り詰める前の題名を渡すこと' {
			$script:embedFileNameAsTitle = $true
			$vi = [PSCustomObject]@{ fileDir = 'd' ; filePath = 'd/番組…….mp4' ; fileName = '番組…….mp4' ; fileTitle = '番組の長い名前' ; episodeID = 'epabcd1234' ; episodePageURL = 'https://tver.jp/episodes/epabcd1234' }
			Invoke-Ytdl -videoInfo $vi 6>$null
			$script:spParams['ArgumentList'] | Should -BeLike '*"番組の長い名前"*'
		}
		It 'Invoke-NonTverYtdl: 題名は変えず、URLを書き込まない設定だけが効くこと' {
			$script:embedFileNameAsTitle = $true ; $script:embedWithoutPageUrl = $true
			Invoke-YtdlVariant -Name 'Invoke-NonTverYtdl' 6>$null
			$script:spParams['ArgumentList'] | Should -Not -Match '--replace-in-metadata'
			$script:spParams['ArgumentList'] | Should -Match 'meta_purl'
		}
	}
	Context 'デバッグモード' {
		BeforeEach {
			$script:debugMode = $true
			Set-Content -LiteralPath $script:ytdlStdOutLogPath -Value 'OUT-LINE' -Encoding UTF8
			Set-Content -LiteralPath $script:ytdlStdErrLogPath -Value 'ERR-LINE' -Encoding UTF8
		}
		It '終了を待ち、標準出力・標準エラーのログと終了コードを表示すること' -Skip:$IsWindows {
			$out = @(Invoke-YtdlVariant -Name 'Invoke-Ytdl' 3>$null)
			$script:spParams['Wait'] | Should -BeTrue
			$script:spParams['RedirectStandardOutput'] | Should -Be $script:ytdlStdOutLogPath
			$script:spParams['RedirectStandardError'] | Should -Be $script:ytdlStdErrLogPath
			$out | Should -Contain 'OUT-LINE'
			$out | Should -Contain 'ERR-LINE'
			$out | Should -Contain 'Exit Code: 0'
		}
		It '起動に失敗したときは、警告を出し、例外にならず、終了コードは表示しないこと' {
			Mock Start-Process { throw 'cannot start' }
			{ $script:dbgOut = @(Invoke-YtdlVariant -Name 'Invoke-Ytdl') } | Should -Not -Throw
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ExecFailed -f 'youtube-dl') }
			($script:dbgOut -join "`n") | Should -Not -Match 'Exit Code'
		}
	}
	Context 'ログファイルの用意(Windows以外、またはウィンドウを非表示にする設定)' {
		It '<Name>: 標準出力・標準エラーのログを、同じ乱数を付けた名前で作成して渡すこと' -Skip:$IsWindows -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			Invoke-YtdlVariant -Name $Name 6>$null
			$out = $script:spParams['RedirectStandardOutput']
			$err = $script:spParams['RedirectStandardError']
			$out | Should -Match 'ytdl_stdout_(\d{16})\.log$'
			$num = [Regex]::Match($out, '_(\d{16})\.log$').Groups[1].Value
			$err | Should -BeLike ('*ytdl_stderr_{0}.log' -f $num)
			Test-Path -LiteralPath $out | Should -BeTrue
			Test-Path -LiteralPath $err | Should -BeTrue
			$script:spParams['WindowStyle'] | Should -BeNullOrEmpty
		}
		It '<Name>: ログファイルを作れなければ、警告を出し、yt-dlpを起動しないこと' -Skip:$IsWindows -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			Mock New-Item { throw 'denied' }
			Invoke-YtdlVariant -Name $Name 6>$null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.YtdlLogFileInitializeFailed }
			$script:spCalls | Should -Be 0
		}
	}
	Context 'Windowsのウィンドウ表示' {
		It '<Name>: 最小化なら、フォーカスを奪わない方法で起動し、ログへはリダイレクトしないこと(タイムアウト <Timeout>秒)' -Skip:(-not $IsWindows) -ForEach @(
			@{ Name = 'Invoke-Ytdl' ; Timeout = 0 }, @{ Name = 'Invoke-Ytdl' ; Timeout = 30 }, @{ Name = 'Invoke-NonTverYtdl' ; Timeout = 0 }, @{ Name = 'Invoke-NonTverYtdl' ; Timeout = 30 }
		) {
			$script:windowShowStyle = 'Minimized'
			$script:ytdlTimeoutSec = $Timeout
			Invoke-YtdlVariant -Name $Name 6>$null
			$script:minimizedCalls | Should -Be 1
			Should -Invoke Start-MinimizedProcess -Times 1 -Exactly -ParameterFilter { ($FilePath -eq 'yt-dlp') -and ($ArgumentList -match '--output') -and !$RedirectStandardError }
		}
		It '<Name>: <Style>なら、そのウィンドウスタイルで起動し、ログへはリダイレクトしないこと' -Skip:(-not $IsWindows) -ForEach @(
			@{ Name = 'Invoke-Ytdl' ; Style = 'Normal' }, @{ Name = 'Invoke-Ytdl' ; Style = 'Maximized' }, @{ Name = 'Invoke-NonTverYtdl' ; Style = 'Normal' }, @{ Name = 'Invoke-NonTverYtdl' ; Style = 'Maximized' }
		) {
			$script:windowShowStyle = $Style
			Invoke-YtdlVariant -Name $Name 6>$null
			$script:spParams['WindowStyle'] | Should -Be $Style
			$script:spParams['RedirectStandardOutput'] | Should -BeNullOrEmpty
			$script:minimizedCalls | Should -Be 0
		}
		It '<Name>: 最小化で起動に失敗したときは、警告を出すこと' -Skip:(-not $IsWindows) -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			Mock Start-MinimizedProcess { throw 'cannot start' }
			Invoke-YtdlVariant -Name $Name 6>$null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ExecFailed -f 'youtube-dl') }
		}
		It '<Name>: 非表示なら、Hiddenで起動し、ログへリダイレクトすること' -Skip:(-not $IsWindows) -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			$script:windowShowStyle = 'Hidden'
			Invoke-YtdlVariant -Name $Name 6>$null
			$script:minimizedCalls | Should -Be 0
			$script:spParams['WindowStyle'] | Should -Be 'Hidden'
			$script:spParams['RedirectStandardOutput'] | Should -Match 'ytdl_stdout_\d{16}\.log$'
		}
	}
	Context '起動(タイムアウト監視)' {
		It '<Name>: タイムアウトが0なら監視ジョブを作らず、起動だけすること' -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			Invoke-YtdlVariant -Name $Name 6>$null
			$script:spCalls | Should -Be 1
			Should -Invoke Start-Job -Times 0 -Exactly
			$script:jobList.Count | Should -Be 0
		}
		It '<Name>: タイムアウトを指定したら、プロセスID・タイムアウト秒・プロセスの開始時刻で監視ジョブを作り、ジョブIDを記録すること' -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			$script:ytdlTimeoutSec = 30
			Invoke-YtdlVariant -Name $Name 6>$null
			$script:spCalls | Should -Be 1
			Should -Invoke Start-Job -Times 1 -Exactly -ParameterFilter { ($ArgumentList[0] -eq 1) -and ($ArgumentList[1] -eq 30) -and ($ArgumentList[3] -eq $script:ysStartTime.Ticks) }
			$script:jobList | Should -Contain 77
		}
		It '<Name>: 起動したプロセスの開始時刻を取得できなければ(すでに終了しているなど)、監視ジョブを作らず、警告も出さないこと' -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			# * 開始時刻がわからないままPIDだけで監視すると、PIDが再利用されたときに別のプロセスを強制終了するおそれがある
			Mock Start-Process {
				$script:spCalls++
				$p = [PSCustomObject]@{ Id = 1 ; ExitCode = 0 ; Handle = 0 }
				$p | Add-Member -MemberType ScriptProperty -Name StartTime -Value { throw 'Process has exited' }
				return $p
			}
			$script:ytdlTimeoutSec = 30
			Invoke-YtdlVariant -Name $Name 6>$null
			$script:spCalls | Should -Be 1
			Should -Invoke Start-Job -Times 0 -Exactly
			Should -Invoke Write-Warning -Times 0 -Exactly
			$script:jobList.Count | Should -Be 0
		}
		It '<Name>: 監視ジョブは、タイムアウトを過ぎたら実際にプロセスを強制終了すること' -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			# * Start-Jobに渡されたスクリプトを取り出し、別に起動した長時間のプロセスに対して、本物のRunspaceで実行する
			#   (このDescribeではStart-Process/Start-Jobをモックしているため、.NETのAPIを直接使う)
			Mock Start-Job { $script:capturedJobScript = $ScriptBlock ; $script:capturedJobArgs = $ArgumentList ; [PSCustomObject]@{ Id = 77 } }
			$script:ytdlTimeoutSec = 2
			Invoke-YtdlVariant -Name $Name 6>$null
			$script:capturedJobArgs.Count | Should -Be 5
			$script:capturedJobArgs[0] | Should -Be 1
			$script:capturedJobArgs[1] | Should -Be 2
			$script:capturedJobArgs[2] | Should -Be ($script:msg.TerminateDueToTimeout -f 'youtube-dl', 2)
			$script:capturedJobArgs[3] | Should -Be $script:ysStartTime.Ticks
			$psi = if ($IsWindows) { [Diagnostics.ProcessStartInfo]::new('ping', '-n 60 127.0.0.1') } else { [Diagnostics.ProcessStartInfo]::new('sleep', '60') }
			$psi.UseShellExecute = $false ; $psi.CreateNoWindow = $true ; $psi.RedirectStandardOutput = $true
			$target = [Diagnostics.Process]::Start($psi)
			$ps = $null
			try {
				$ps = [PowerShell]::Create()
				$ps.AddScript($script:capturedJobScript.ToString()).AddArgument($target.Id).AddArgument(2).AddArgument($script:capturedJobArgs[2]).AddArgument($target.StartTime.ToUniversalTime().Ticks).AddArgument($script:capturedJobArgs[4]) | Out-Null
				$async = $ps.BeginInvoke()
				$async.AsyncWaitHandle.WaitOne(30000) | Out-Null
				$target.WaitForExit(5000) | Out-Null
				$target.HasExited | Should -BeTrue
				($ps.Streams.Warning | ForEach-Object { $_.Message }) | Should -Contain $script:capturedJobArgs[2]
			} finally {
				if ($ps) { $ps.Dispose() }
				if (!$target.HasExited) { $target.Kill() }
				$target.Dispose()
			}
		}
		It '<Name>: 監視ジョブは、タイムアウトを過ぎたら、yt-dlpが起動したプロセス(ffmpegなど)も、その子孫まで強制終了すること' -Skip:$IsWindows -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			# * yt-dlpの代わりに、「子を起動して待つ」シェルを起動する。その子も、さらに子(孫)を起動して待つ
			#   macOS・Linuxでは、親だけを強制終了しても、子と孫は終了せずに動き続ける(Windowsは、taskkill /T が子孫も終了させる)
			Mock Start-Job { $script:capturedJobScript = $ScriptBlock ; $script:capturedJobArgs = $ArgumentList ; [PSCustomObject]@{ Id = 77 } }
			$script:ytdlTimeoutSec = 2
			Invoke-YtdlVariant -Name $Name 6>$null
			# プロセスが動いているか(終了して回収を待っているだけのものは、動いていないものとする)
			$testAlive = { Param ([Int32]$Id) $state = (@(& ps -o stat= -p $Id 2>$null) -join '').Trim() ; ($state -ne '') -and (-not $state.StartsWith('Z')) }
			$psi = [Diagnostics.ProcessStartInfo]::new('sh')
			$psi.ArgumentList.Add('-c') ; $psi.ArgumentList.Add('sh -c "sleep 60 & echo \$! ; wait" & echo $! ; wait')
			$psi.UseShellExecute = $false ; $psi.CreateNoWindow = $true ; $psi.RedirectStandardOutput = $true
			$target = [Diagnostics.Process]::Start($psi)
			$descendantIds = @()
			$ps = $null
			try {
				# 子と孫が起動して、それぞれのプロセスIDが書き出されるのを待つ(書き出される順番は決まっていない)
				foreach ($i in 1..2) {
					$line = $target.StandardOutput.ReadLineAsync()
					if (!$line.Wait(10000) -or ($line.Result -notmatch '^\d+$')) { throw '子と孫のプロセスIDを受け取れませんでした' }
					$descendantIds += [Int32]$line.Result
				}
				@($descendantIds | Where-Object { & $testAlive $_ }).Count | Should -Be 2
				$ps = [PowerShell]::Create()
				$ps.AddScript($script:capturedJobScript.ToString()).AddArgument($target.Id).AddArgument(2).AddArgument($script:capturedJobArgs[2]).AddArgument($target.StartTime.ToUniversalTime().Ticks).AddArgument($script:capturedJobArgs[4]) | Out-Null
				$async = $ps.BeginInvoke()
				$async.AsyncWaitHandle.WaitOne(30000) | Out-Null
				$target.WaitForExit(5000) | Out-Null
				$target.HasExited | Should -BeTrue
				$limit = (Get-Date).AddSeconds(5)
				while ((@($descendantIds | Where-Object { & $testAlive $_ }).Count -gt 0) -and ((Get-Date) -lt $limit)) { Start-Sleep -Milliseconds 100 }
				@($descendantIds | Where-Object { & $testAlive $_ }) | Should -BeNullOrEmpty
				($ps.Streams.Warning | ForEach-Object { $_.Message }) | Should -Contain $script:capturedJobArgs[2]
			} finally {
				if ($ps) { $ps.Dispose() }
				if (!$target.HasExited) { $target.Kill() }
				$target.Dispose()
				foreach ($id in $descendantIds) { if (& $testAlive $id) { Stop-Process -Id $id -Force -ErrorAction SilentlyContinue } }
			}
		}
		It '<Name>: 監視ジョブは、プロセスを強制終了する前に、警告を出すこと' -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			# * 強制終了のコマンドが標準出力に文字を書くと(Windowsのtaskkillは、結果を標準出力に書く)、ジョブと本体の間の通信に混ざってジョブが失敗し、それ以降に出した警告は本体に届かない
			#   そのため、警告は強制終了の前に出す。ここでは、監視ジョブのスクリプトを実行するRunspaceのWrite-Warningを同名の関数に差し替え、
			#   警告が出た時点から1秒待っても、対象のプロセスがまだ動いていることを確かめる
			Mock Start-Job { $script:capturedJobScript = $ScriptBlock ; $script:capturedJobArgs = $ArgumentList ; [PSCustomObject]@{ Id = 77 } }
			$script:ytdlTimeoutSec = 2
			Invoke-YtdlVariant -Name $Name 6>$null
			$psi = if ($IsWindows) { [Diagnostics.ProcessStartInfo]::new('ping', '-n 60 127.0.0.1') } else { [Diagnostics.ProcessStartInfo]::new('sleep', '60') }
			$psi.UseShellExecute = $false ; $psi.CreateNoWindow = $true ; $psi.RedirectStandardOutput = $true
			$target = [Diagnostics.Process]::Start($psi)
			$ps = $null
			try {
				$ps = [PowerShell]::Create()
				$ps.AddScript({
						Param ($targetId)
						$global:probeTargetId = $targetId
						$global:probeResults = [System.Collections.Generic.List[Object]]::new()
						function global:Write-Warning {
							Param ($Message)
							$targetProcess = Get-Process -Id $global:probeTargetId -ErrorAction SilentlyContinue
							$global:probeResults.Add([PSCustomObject]@{ Message = $Message ; TargetExited = $(if ($targetProcess) { $targetProcess.WaitForExit(1000) } else { $true }) })
						}
					}.ToString(), $false).AddArgument($target.Id).Invoke() | Out-Null
				$ps.Commands.Clear()
				$ps.AddScript($script:capturedJobScript.ToString()).AddArgument($target.Id).AddArgument(2).AddArgument($script:capturedJobArgs[2]).AddArgument($target.StartTime.ToUniversalTime().Ticks).AddArgument($script:capturedJobArgs[4]) | Out-Null
				$async = $ps.BeginInvoke()
				$async.AsyncWaitHandle.WaitOne(30000) | Should -BeTrue
				$ps.Commands.Clear()
				$probeResults = @($ps.AddScript('$global:probeResults').Invoke())
				$probeResults.Count | Should -Be 1
				$probeResults[0].Message | Should -Be $script:capturedJobArgs[2]
				$probeResults[0].TargetExited | Should -BeFalse
				# 警告のあとで、強制終了されていること
				$target.WaitForExit(5000) | Out-Null
				$target.HasExited | Should -BeTrue
			} finally {
				if ($ps) { $ps.Dispose() }
				if (!$target.HasExited) { $target.Kill() }
				$target.Dispose()
			}
		}
		It '本物のジョブとして動かした監視ジョブがプロセスを強制終了したら、Receive-YtdlMonitorJobで警告が表示されること' {
			# * 監視ジョブのスクリプトを、本物のStart-Job(別のプロセス)で動かして、ジョブから本体へ警告が届くことを確かめる
			#   (このDescribeではStart-Jobをモックしているため、コマンドレットを取り出して呼ぶ)
			Mock Start-Job { $script:capturedJobScript = $ScriptBlock ; $script:capturedJobArgs = $ArgumentList ; [PSCustomObject]@{ Id = 77 } }
			$script:ytdlTimeoutSec = 2
			Invoke-YtdlVariant -Name 'Invoke-Ytdl' 6>$null
			$psi = if ($IsWindows) { [Diagnostics.ProcessStartInfo]::new('ping', '-n 60 127.0.0.1') } else { [Diagnostics.ProcessStartInfo]::new('sleep', '60') }
			$psi.UseShellExecute = $false ; $psi.CreateNoWindow = $true ; $psi.RedirectStandardOutput = $true
			$target = [Diagnostics.Process]::Start($psi)
			$job = $null
			try {
				$job = & (Get-Command -Name Start-Job -CommandType Cmdlet) -ScriptBlock $script:capturedJobScript -ArgumentList $target.Id, 2, $script:capturedJobArgs[2], $target.StartTime.ToUniversalTime().Ticks, $script:capturedJobArgs[4]
				$job | Should -BeOfType ([System.Management.Automation.Job])
				$script:jobList = @($job.Id)
				$target.WaitForExit(30000) | Should -BeTrue
				Receive-YtdlMonitorJob -Wait
				Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:capturedJobArgs[2] }
				@($script:jobList).Count | Should -Be 0
				Get-Job -Id $job.Id -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
			} finally {
				if ($job) { Remove-Job -Job $job -Force -ErrorAction SilentlyContinue }
				if (!$target.HasExited) { $target.Kill() }
				$target.Dispose()
			}
		}
		It '<Name>: 監視ジョブは、プロセスがタイムアウト前に終了していれば、何も出力せずに終了すること' -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			Mock Start-Job { $script:capturedJobScript = $ScriptBlock ; $script:capturedJobArgs = $ArgumentList ; [PSCustomObject]@{ Id = 77 } }
			$script:ytdlTimeoutSec = 30
			Invoke-YtdlVariant -Name $Name 6>$null
			$psi = if ($IsWindows) { [Diagnostics.ProcessStartInfo]::new('ping', '-n 1 127.0.0.1') } else { [Diagnostics.ProcessStartInfo]::new('true') }
			$psi.UseShellExecute = $false ; $psi.CreateNoWindow = $true ; $psi.RedirectStandardOutput = $true
			$target = [Diagnostics.Process]::Start($psi)
			$target.WaitForExit()
			$ps = $null
			try {
				$ps = [PowerShell]::Create()
				$ps.AddScript($script:capturedJobScript.ToString()).AddArgument($target.Id).AddArgument(30).AddArgument('msg').AddArgument($script:ysStartTime.Ticks).AddArgument($script:capturedJobArgs[4]) | Out-Null
				$async = $ps.BeginInvoke()
				$async.AsyncWaitHandle.WaitOne(20000) | Should -BeTrue
				$ps.Streams.Warning.Count | Should -Be 0
				$ps.Streams.Error.Count | Should -Be 0
			} finally {
				if ($ps) { $ps.Dispose() }
				$target.Dispose()
			}
		}
		It '<Name>: 監視ジョブは、同じPIDでも開始時刻が違うプロセス(PIDの再利用)なら、タイムアウトしても強制終了しないこと' -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			Mock Start-Job { $script:capturedJobScript = $ScriptBlock ; $script:capturedJobArgs = $ArgumentList ; [PSCustomObject]@{ Id = 77 } }
			$script:ytdlTimeoutSec = 1
			Invoke-YtdlVariant -Name $Name 6>$null
			$psi = if ($IsWindows) { [Diagnostics.ProcessStartInfo]::new('ping', '-n 60 127.0.0.1') } else { [Diagnostics.ProcessStartInfo]::new('sleep', '60') }
			$psi.UseShellExecute = $false ; $psi.CreateNoWindow = $true ; $psi.RedirectStandardOutput = $true
			$target = [Diagnostics.Process]::Start($psi)
			$ps = $null
			try {
				# * 起動したyt-dlpの開始時刻として、1時間前を渡す(このPIDは、別のプロセスに再利用されたものとみなされる)
				$otherTicks = $target.StartTime.ToUniversalTime().AddHours(-1).Ticks
				$ps = [PowerShell]::Create()
				$ps.AddScript($script:capturedJobScript.ToString()).AddArgument($target.Id).AddArgument(1).AddArgument('msg').AddArgument($otherTicks).AddArgument($script:capturedJobArgs[4]) | Out-Null
				$async = $ps.BeginInvoke()
				$async.AsyncWaitHandle.WaitOne(20000) | Should -BeTrue
				$target.HasExited | Should -BeFalse
				$ps.Streams.Warning.Count | Should -Be 0
			} finally {
				if ($ps) { $ps.Dispose() }
				if (!$target.HasExited) { $target.Kill() }
				$target.Dispose()
			}
		}
		It '<Name>: タイムアウトなしでの起動に失敗したときは、警告を出すこと' -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			Mock Start-Process { throw 'cannot start' }
			Invoke-YtdlVariant -Name $Name 6>$null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ExecFailed -f 'youtube-dl') }
			Should -Invoke Start-Job -Times 0 -Exactly
		}
		It '<Name>: タイムアウトありでの起動に失敗したときは、警告を出し、監視ジョブを作らないこと' -ForEach @(@{ Name = 'Invoke-Ytdl' }, @{ Name = 'Invoke-NonTverYtdl' }) {
			$script:ytdlTimeoutSec = 30
			Mock Start-Process { throw 'cannot start' }
			Invoke-YtdlVariant -Name $Name 6>$null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ExecFailed -f 'youtube-dl') }
			Should -Invoke Start-Job -Times 0 -Exactly
		}
	}
}

Describe 'Get-ProcessCountByPath / Get-YtdlProcessCount / Get-FfmpegProcessCount(OS非依存・Windows)' {
	BeforeAll {
		$script:pcSaved = @{}
		foreach ($n in 'ytdlPath', 'ffmpegPath') { $script:pcSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' } }
	}
	AfterAll {
		foreach ($n in $script:pcSaved.Keys) {
			if ('__unset__' -eq $script:pcSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:pcSaved[$n] }
		}
	}
	It 'Get-FfmpegProcessCount: $script:ffmpegPathのプロセス数をそのまま返すこと' {
		$script:ffmpegPath = Join-Path $TestDrive 'ffmpeg'
		Mock Get-ProcessCountByPath { 3 }
		Get-FfmpegProcessCount | Should -Be 3
		Should -Invoke Get-ProcessCountByPath -Times 1 -Exactly -ParameterFilter { ($Path -eq $script:ffmpegPath) -and !$AllowInterpreter }
	}
	It 'Get-FfmpegProcessCount: 数えるのに失敗したときは0を返すこと' {
		$script:ffmpegPath = Join-Path $TestDrive 'ffmpeg'
		Mock Get-ProcessCountByPath { throw 'failed' }
		Get-FfmpegProcessCount | Should -Be 0
	}
	It 'Get-YtdlProcessCount: $script:ytdlPathのプロセスを、インタープリタ経由も含めて数えること' {
		$script:ytdlPath = Join-Path $TestDrive 'yt-dlp'
		Mock Get-ProcessCountByPath { 2 }
		Get-YtdlProcessCount | Should -BeGreaterThan 0
		Should -Invoke Get-ProcessCountByPath -Times 1 -Exactly -ParameterFilter { ($Path -eq $script:ytdlPath) -and $AllowInterpreter -and $ExcludeOrphan }
	}
	It 'Get-YtdlProcessCount: 数えるのに失敗したときは0を返すこと' {
		$script:ytdlPath = Join-Path $TestDrive 'yt-dlp'
		Mock Get-ProcessCountByPath { throw 'failed' }
		Get-YtdlProcessCount | Should -Be 0
	}
	It 'Get-YtdlProcessCount(Windows以外): 数えた数をそのまま返すこと' -Skip:$IsWindows {
		$script:ytdlPath = Join-Path $TestDrive 'yt-dlp'
		Mock Get-ProcessCountByPath { 3 }
		Get-YtdlProcessCount | Should -Be 3
	}
	It 'Get-YtdlProcessCount(Windows以外): Pythonを内蔵したyt-dlpは親子の2プロセスになるため、<Count>なら<Expected>を返すこと' -Skip:$IsWindows -ForEach @(
		@{ Count = 0 ; Expected = 0 }
		@{ Count = 1 ; Expected = 1 }
		@{ Count = 2 ; Expected = 1 }
		@{ Count = 4 ; Expected = 2 }
	) {
		$script:ytdlPath = Join-Path $TestDrive 'yt-dlp-standalone'
		[IO.File]::WriteAllBytes($script:ytdlPath, [Byte[]](0x7f, 0x45, 0x4c, 0x46))
		$script:pcCount = $Count
		Mock Get-ProcessCountByPath { $script:pcCount }
		Get-YtdlProcessCount | Should -Be $Expected
	}
	It 'Get-YtdlProcessCount(Windows以外): Pythonのスクリプトのyt-dlpは、数えた数をそのまま返すこと' -Skip:$IsWindows {
		$script:ytdlPath = Join-Path $TestDrive 'yt-dlp-script'
		Set-Content -LiteralPath $script:ytdlPath -Value '#!/usr/bin/env python3'
		Mock Get-ProcessCountByPath { 2 }
		Get-YtdlProcessCount | Should -Be 2
	}
	It 'Get-YtdlProcessCount(Windows): 1回の実行で2プロセス(親子)になるため、数えた数の半分(0.5は切り上げ)を返すこと' -Skip:(-not $IsWindows) -ForEach @(
		@{ Count = 0 ; Expected = 0 }
		@{ Count = 1 ; Expected = 1 }
		@{ Count = 2 ; Expected = 1 }
		@{ Count = 3 ; Expected = 2 }
		@{ Count = 4 ; Expected = 2 }
	) {
		$script:ytdlPath = Join-Path $TestDrive 'yt-dlp'
		$script:pcCount = $Count
		Mock Get-ProcessCountByPath { $script:pcCount }
		Get-YtdlProcessCount | Should -Be $Expected
	}
	Context 'Select-NonOrphanProcess' {
		BeforeEach { $script:reportedOrphanIds = @() }
		It '<Name>' -ForEach @(
			@{ Name = '起動元が動いていれば、すべて残すこと(親子の2プロセスも)' ; Entries = @(@(10, 5), @(11, 10), @(20, 5)) ; Orphans = @() ; Expected = '10,11,20' }
			@{ Name = '取り残されたものは、その子も一緒に外すこと' ; Entries = @(@(10, 1), @(11, 10), @(20, 5), @(21, 20)) ; Orphans = @(1) ; Expected = '20,21' }
			@{ Name = '親が強制終了されて、子だけが残ったときも外すこと' ; Entries = @(@(11, 1), @(20, 5), @(21, 20)) ; Orphans = @(1) ; Expected = '20,21' }
			@{ Name = 'すべて取り残されていれば、何も返さないこと' ; Entries = @(@(11, 1), @(12, 1)) ; Orphans = @(1) ; Expected = '' }
		) {
			$script:orphanParents = $Orphans
			Mock Test-OrphanParent { $ParentId -in $script:orphanParents }
			$list = @($Entries.ForEach({ [PSCustomObject]@{ Id = $_[0] ; ParentId = $_[1] } }))
			@(Select-NonOrphanProcess -Entry $list -ToolName 'yt-dlp' 3>$null).ForEach({ $_.Id }) -join ',' | Should -Be $Expected
		}
		It '前に知らせたものは知らせず、新しく見つけたものだけを知らせること' {
			Mock Test-OrphanParent { $true }
			$one = [PSCustomObject]@{ Id = 11 ; ParentId = 1 }
			$two = [PSCustomObject]@{ Id = 12 ; ParentId = 1 }
			@(Select-NonOrphanProcess -Entry $one -ToolName 'yt-dlp' 3>&1).Message | Should -Be ($script:msg.OrphanProcessFound -f 'yt-dlp', 1, '11')
			@(Select-NonOrphanProcess -Entry $one, $two -ToolName 'yt-dlp' 3>&1).Message | Should -Be ($script:msg.OrphanProcessFound -f 'yt-dlp', 1, '12')
		}
		It 'プロセスが1つもなければ、何も返さないこと' { @(Select-NonOrphanProcess -Entry @() -ToolName 'yt-dlp').Count | Should -Be 0 }
	}
	Context 'Test-OrphanParent' {
		It '起動元がこのTVerRec自身なら、$falseを返すこと(コンテナの中で、番号が1のときも)' { Test-OrphanParent -Id $PID -ParentId $PID | Should -BeFalse }
		It '起動元の番号のプロセスがないときは、$trueを返すこと' { Test-OrphanParent -Id $PID -ParentId 2147483000 | Should -BeTrue }
		It '起動元が動いていれば、$falseを返すこと' {
			$child = Start-Process -FilePath ([Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) -ArgumentList '-NoProfile -Command "Start-Sleep -Seconds 30"' -PassThru
			try { Test-OrphanParent -Id $PID -ParentId $child.Id | Should -Be ([Bool]$IsWindows) }	# Windowsでは、自分より後に始まったプロセスは、番号が使い回された別のもの
			finally { Stop-Process -Id $child.Id -Force -ErrorAction SilentlyContinue }
		}
		It 'initが引き取ったものは、$trueを返すこと' -Skip:$IsWindows { Test-OrphanParent -Id $PID -ParentId 1 | Should -BeTrue }
	}
	Context 'Get-ProcessCountByPath(Windows)' -Skip:(-not $IsWindows) {
		It '-ExcludeOrphan: 起動元が動いているプロセスは、そのまま数えること' {
			$exe = Join-Path $TestDrive 'orphanping.exe'
			Copy-Item -LiteralPath (Join-Path $env:SystemRoot 'System32\PING.EXE') -Destination $exe
			$proc = Start-Process -FilePath $exe -ArgumentList '-n 30 127.0.0.1' -PassThru -WindowStyle Hidden
			try { Get-ProcessCountByPath -Path $exe -ExcludeOrphan | Should -Be 1 }
			finally { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
		}
		It '-ExcludeOrphan: 起動元が終了したプロセスは、数えないこと' {
			$exe = Join-Path $TestDrive 'orphanping2.exe'
			Copy-Item -LiteralPath (Join-Path $env:SystemRoot 'System32\PING.EXE') -Destination $exe
			$command = '(Start-Process -FilePath ''{0}'' -ArgumentList ''-n 60 127.0.0.1'' -PassThru -WindowStyle Hidden).Id' -f $exe
			$orphanId = [Int](& ([Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) -NoProfile -Command $command)
			try {
				Get-ProcessCountByPath -Path $exe | Should -Be 1
				Get-ProcessCountByPath -Path $exe -ExcludeOrphan 3>$null | Should -Be 0
			} finally { Stop-Process -Id $orphanId -Force -ErrorAction SilentlyContinue }
		}
		It 'プロセス名(拡張子なし)でGet-Processを絞り、実行ファイルのパスが一致するものだけを数えること(大文字小文字は区別しない)' {
			Mock Get-Process {
				@(
					[PSCustomObject]@{ Path = 'C:\tools\ffmpeg.exe' }
					[PSCustomObject]@{ Path = 'c:\TOOLS\FFMPEG.EXE' }
					[PSCustomObject]@{ Path = 'D:\other\ffmpeg.exe' }
					[PSCustomObject]@{ Path = $null }
				)
			}
			Get-ProcessCountByPath -Path 'C:\tools\ffmpeg.exe' | Should -Be 2
			Should -Invoke Get-Process -Times 1 -Exactly -ParameterFilter { $Name -eq 'ffmpeg' }
		}
		It '一致するプロセスがなければ0を返すこと' {
			Mock Get-Process { @() }
			Get-ProcessCountByPath -Path 'C:\tools\ffmpeg.exe' | Should -Be 0
		}
		It '実際に起動したプロセスを、実行ファイルのパスごとに数えること(別フォルダの同名プロセスは数えない)' {
			$exe = @()
			foreach ($name in 'a', 'b') {
				$dir = Join-Path $TestDrive ('pc{0}' -f $name)
				New-Item -ItemType Directory -Path $dir -Force | Out-Null
				$exe += (Join-Path $dir 'fakeping.exe')
				Copy-Item -LiteralPath (Join-Path $env:SystemRoot 'System32\PING.EXE') -Destination $exe[-1]
			}
			$procs = @()
			try {
				$procs += Start-Process -FilePath $exe[0] -ArgumentList '-n 30 127.0.0.1' -PassThru -WindowStyle Hidden
				$procs += Start-Process -FilePath $exe[1] -ArgumentList '-n 30 127.0.0.1' -PassThru -WindowStyle Hidden
				$procs += Start-Process -FilePath $exe[1] -ArgumentList '-n 30 127.0.0.1' -PassThru -WindowStyle Hidden
				Start-Sleep -Seconds 2
				Get-ProcessCountByPath -Path $exe[0] | Should -Be 1
				Get-ProcessCountByPath -Path $exe[1] | Should -Be 2
			} finally { foreach ($pr in $procs) { Stop-Process -Id $pr.Id -Force -ErrorAction SilentlyContinue } }
		}
	}
}

Describe 'Register-JobCleanup' {
	BeforeAll {
		$script:rjcSavedJobList = if (Test-Path Variable:Script:jobList) { $script:jobList } else { '__unset__' }
	}
	AfterAll {
		if ('__unset__' -eq $script:rjcSavedJobList) { Remove-Variable -Name jobList -Scope Script -ErrorAction SilentlyContinue }
		else { $script:jobList = $script:rjcSavedJobList }
	}
	AfterEach {
		Get-EventSubscriber -SourceIdentifier 'PowerShell.Exiting' -ErrorAction SilentlyContinue | Unregister-Event -Force -ErrorAction SilentlyContinue
		Get-Job | Remove-Job -Force -ErrorAction SilentlyContinue
	}
	It 'ジョブ一覧を空にして、PowerShellの終了時の処理を登録すること' {
		$script:jobList = @(1, 2, 3)
		Register-JobCleanup
		@($script:jobList).Count | Should -Be 0
		@(Get-EventSubscriber -SourceIdentifier 'PowerShell.Exiting').Count | Should -Be 1
	}
	It '終了時の処理が、実行中のジョブを停止して削除すること' {
		Register-JobCleanup
		$job = Start-Job -ScriptBlock { Start-Sleep -Seconds 60 }
		New-Event -SourceIdentifier 'PowerShell.Exiting' | Out-Null
		# * イベントの処理は非同期のため、最大5秒待つ
		for ($i = 0; ($i -lt 50) -and (Get-Job -Id $job.Id -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 100 }
		Get-Job -Id $job.Id -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
	}
}

Describe 'Receive-YtdlMonitorJob' {
	# * タイムアウト監視ジョブの代わりに、警告を出すだけの本物のジョブ(Start-Job)を使う
	BeforeAll {
		$script:rymSavedJobList = if (Test-Path Variable:Script:jobList) { $script:jobList } else { '__unset__' }
		# 呼び出して、呼び出し元に出てきた警告とエラーを返す
		function script:Invoke-ReceiveYtdlMonitorJob {
			Param ([Hashtable]$Params = @{})
			$records = @(Receive-YtdlMonitorJob @Params *>&1)
			[PSCustomObject]@{
				Warnings = @($records | Where-Object { $_ -is [System.Management.Automation.WarningRecord] } | ForEach-Object { $_.Message })
				Errors   = @($records | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
				Others   = @($records | Where-Object { ($_ -isnot [System.Management.Automation.WarningRecord]) -and ($_ -isnot [System.Management.Automation.ErrorRecord]) })
			}
		}
	}
	AfterAll {
		if ('__unset__' -eq $script:rymSavedJobList) { Remove-Variable -Name jobList -Scope Script -ErrorAction SilentlyContinue }
		else { $script:jobList = $script:rymSavedJobList }
	}
	BeforeEach {
		$script:rymJobs = @()
		$script:jobList = @()
	}
	AfterEach {
		# このテストが起動したジョブだけを片付ける
		foreach ($job in $script:rymJobs) { Remove-Job -Job $job -Force -ErrorAction SilentlyContinue }
	}
	It '終了した監視ジョブの警告を、呼び出し元の警告として出し、ジョブを削除して、ジョブ一覧から外すこと' {
		$job = Start-Job -ScriptBlock { Write-Warning 'タイムアウトの警告' ; exit }
		$script:rymJobs += $job
		Wait-Job -Job $job -Timeout 60 | Out-Null
		$script:jobList = @($job.Id)
		$result = Invoke-ReceiveYtdlMonitorJob
		$result.Warnings | Should -Be @('タイムアウトの警告')
		$result.Errors | Should -BeNullOrEmpty
		$result.Others | Should -BeNullOrEmpty
		Get-Job -Id $job.Id -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
		@($script:jobList).Count | Should -Be 0
	}
	It '実行中の監視ジョブは、届いている警告だけを出して、ジョブ一覧に残すこと(同じ警告を二度出さない)' {
		$job = Start-Job -ScriptBlock { Write-Warning '先に出した警告' ; Start-Sleep -Seconds 60 }
		$script:rymJobs += $job
		# 警告が本体に届くまで待つ(最大30秒)
		for ($i = 0; ($i -lt 300) -and (@($job.ChildJobs[0].Warning).Count -eq 0); $i++) { Start-Sleep -Milliseconds 100 }
		$script:jobList = @($job.Id)
		$first = Invoke-ReceiveYtdlMonitorJob
		$second = Invoke-ReceiveYtdlMonitorJob
		$first.Warnings | Should -Be @('先に出した警告')
		$second.Warnings | Should -BeNullOrEmpty
		@($script:jobList) | Should -Be @($job.Id)
		(Get-Job -Id $job.Id).State | Should -Be 'Running'
	}
	It 'ジョブ一覧が<Name>でも、何も出さずに戻ること' -ForEach @(@{ Name = '空' ; Unset = $false }, @{ Name = '未定義' ; Unset = $true }) {
		Set-StrictMode -Version Latest
		if ($Unset) { Remove-Variable -Name jobList -Scope Script -ErrorAction SilentlyContinue }
		$result = Invoke-ReceiveYtdlMonitorJob
		$result.Warnings | Should -BeNullOrEmpty
		$result.Errors | Should -BeNullOrEmpty
		$result.Others | Should -BeNullOrEmpty
		$resultWait = Invoke-ReceiveYtdlMonitorJob -Params @{ Wait = $true }
		$resultWait.Errors | Should -BeNullOrEmpty
		@($script:jobList).Count | Should -Be 0
	}
	It 'ジョブ一覧にあるIDのジョブがもうなければ、何も出さずに、ジョブ一覧から外すこと' {
		$job = Start-Job -ScriptBlock { exit }
		$script:rymJobs += $job
		Wait-Job -Job $job -Timeout 60 | Out-Null
		Remove-Job -Job $job -Force
		$script:jobList = @($job.Id)
		$result = Invoke-ReceiveYtdlMonitorJob
		$result.Warnings | Should -BeNullOrEmpty
		$result.Errors | Should -BeNullOrEmpty
		@($script:jobList).Count | Should -Be 0
	}
	It '-Wait を付けると、監視ジョブが終了するのを待ってから、警告を出すこと' {
		$job = Start-Job -ScriptBlock { Start-Sleep -Seconds 2 ; Write-Warning 'あとから出した警告' ; exit }
		$script:rymJobs += $job
		$script:jobList = @($job.Id)
		$result = Invoke-ReceiveYtdlMonitorJob -Params @{ Wait = $true ; TimeoutSec = 60 }
		$result.Warnings | Should -Be @('あとから出した警告')
		Get-Job -Id $job.Id -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
		@($script:jobList).Count | Should -Be 0
	}
	It '-Wait を付けても、TimeoutSec秒を過ぎたら待つのをやめ、終了していない監視ジョブはジョブ一覧に残すこと' {
		$job = Start-Job -ScriptBlock { Start-Sleep -Seconds 60 }
		$script:rymJobs += $job
		$script:jobList = @($job.Id)
		$stopwatch = [Diagnostics.Stopwatch]::StartNew()
		$result = Invoke-ReceiveYtdlMonitorJob -Params @{ Wait = $true ; TimeoutSec = 1 }
		$stopwatch.Stop()
		$stopwatch.Elapsed.TotalSeconds | Should -BeLessThan 30
		$result.Warnings | Should -BeNullOrEmpty
		@($script:jobList) | Should -Be @($job.Id)
		Get-Job -Id $job.Id -ErrorAction SilentlyContinue | Should -Not -BeNullOrEmpty
	}
	It '通信が壊れて失敗した監視ジョブでも、その前に届いた警告を出し、エラーを出さずに削除すること' {
		# * ジョブの中で起動した子プロセスが標準出力に文字を書くと、ジョブと本体の間の通信に混ざって、ジョブは失敗(Failed)になる
		#   Windowsの監視ジョブでは、強制終了に使うtaskkillの出力で、これが起きる
		$job = Start-Job -ScriptBlock {
			Write-Warning '強制終了の前の警告'
			if ($IsWindows) { Start-Process -FilePath 'cmd.exe' -ArgumentList '/c echo SUCCESS: plain text from a child process' -NoNewWindow -Wait }
			else { Start-Process -FilePath '/bin/echo' -ArgumentList 'SUCCESS: plain text from a child process' -NoNewWindow -Wait }
		}
		$script:rymJobs += $job
		Wait-Job -Job $job -Timeout 60 | Out-Null
		$script:jobList = @($job.Id)
		$result = Invoke-ReceiveYtdlMonitorJob
		$result.Warnings | Should -Contain '強制終了の前の警告'
		$result.Errors | Should -BeNullOrEmpty
		Get-Job -Id $job.Id -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
		@($script:jobList).Count | Should -Be 0
	}
	It 'スレッドジョブの中(GUIからの実行と同じ)で呼ばれても、警告が、外側のジョブの警告として届くこと' {
		# * GUIは、処理のスクリプトをStart-ThreadJobで動かし、そのジョブの出力だけを受け取って、ログに表示する
		$functionsPath = Join-Path $script:scriptRoot 'functions/tverrec_ytdl_functions.ps1'
		$outerJob = Start-ThreadJob -ArgumentList $functionsPath -ScriptBlock {
			. $args[0]
			$monitorJob = Start-Job -ScriptBlock { Write-Warning 'GUIに届ける警告' ; exit }
			$script:jobList = @($monitorJob.Id)
			Receive-YtdlMonitorJob -Wait -TimeoutSec 60
		}
		$script:rymJobs += $outerJob
		Wait-Job -Job $outerJob -Timeout 120 | Out-Null
		$records = @(Receive-Job -Job $outerJob *>&1)
		@($records | Where-Object { $_ -is [System.Management.Automation.WarningRecord] } | ForEach-Object { $_.Message }) | Should -Be @('GUIに届ける警告')
		@($records | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }) | Should -BeNullOrEmpty
	}
}
