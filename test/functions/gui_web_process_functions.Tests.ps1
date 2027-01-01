Import-Module Pester -MinimumVersion 6.0

# * ブラウザー版GUIのテストは、Windowsでも実行する。Windowsにない道具(chmod、sh、ファイルの権限など)を使うテストだけ、個別に -Skip:$IsWindows を付けている

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	foreach ($name in 'gui_web_functions', 'gui_web_process_functions') { . (Join-Path $script:repoRoot ('src/gui/{0}.ps1' -f $name)) }

	# テストで使う、ツールの場所と、GUIの状態の代わり
	function script:Reset-TestProcess {
		$script:ytdlPath = '/opt/tverrec/bin/yt-dlp'
		$script:ffmpegPath = '/opt/tverrec/bin/ffmpeg'
		$script:ffprobePath = '/opt/tverrec/bin/ffprobe'
		$script:webProgress = New-WebProgressHolder
		$script:webProcessCache = $null
		$script:webDownloadRate = @{ Samples = @{} ; Rates = @{} ; NextAt = [DateTime]::MinValue }
		$script:downloadWorkDir = Join-Path $TestDrive 'work'
		$script:webRunning = 'btnBulk'
		$script:webForceStopRequested = $false
		Remove-Item -LiteralPath $script:downloadWorkDir -Recurse -Force -ErrorAction SilentlyContinue
		New-Item -Path $script:downloadWorkDir -ItemType Directory -Force | Out-Null
	}

	# 作業フォルダに、指定した大きさのファイルを置く
	function script:Set-TestPart {
		Param ([String]$Name, [Int]$Size)
		[System.IO.File]::WriteAllBytes((Join-Path $script:downloadWorkDir $Name), [Byte[]]::new($Size))
	}

	function script:New-TestEntry {
		Param ([Int]$Id, [Int]$ParentId, [String]$CommandLine, [String]$Path = '')
		return [PSCustomObject]@{ Id = $Id ; ParentId = $ParentId ; Path = $Path ; CommandLine = $CommandLine }
	}
}

Describe 'Get-WebProcessToolName' {
	BeforeEach { Reset-TestProcess }

	It 'TVerRecが使うツールから起動されたプロセスだけを、ツールとみなすこと: <Name>' -ForEach @(
		@{ Name = 'yt-dlp' ; Line = '/opt/tverrec/bin/yt-dlp --format best' ; Expected = 'yt-dlp' }
		@{ Name = 'Pythonのスクリプトのyt-dlp' ; Line = '/usr/bin/python3 /opt/tverrec/bin/yt-dlp --format best' ; Expected = 'yt-dlp' }
		@{ Name = 'macOSのPython' ; Line = '/opt/homebrew/Python.app/Contents/MacOS/Python /opt/tverrec/bin/yt-dlp -v' ; Expected = 'yt-dlp' }
		@{ Name = 'ffmpegの場所を引数に持つyt-dlp' ; Line = '/opt/tverrec/bin/yt-dlp --ffmpeg-location /opt/tverrec/bin/ffmpeg -v' ; Expected = 'yt-dlp' }
		@{ Name = 'ffmpeg' ; Line = '/opt/tverrec/bin/ffmpeg -i a.mp4' ; Expected = 'ffmpeg' }
		@{ Name = 'ffprobe' ; Line = '/opt/tverrec/bin/ffprobe a.mp4' ; Expected = 'ffprobe' }
		@{ Name = 'ほかの場所のffmpeg' ; Line = '/usr/bin/ffmpeg -i a.mp4' ; Expected = '' }
		@{ Name = 'ツールの場所を引数に持つ、ほかのプロセス' ; Line = 'vi /opt/tverrec/bin/ffmpeg' ; Expected = '' }
		@{ Name = 'コマンドラインを読めないプロセス' ; Line = '' ; Expected = '' }
	) {
		Set-StrictMode -Version Latest
		Get-WebProcessToolName -Entry (New-TestEntry -Id 1 -ParentId 0 -CommandLine $Line) | Should -Be $Expected
	}

	It '実行ファイルの場所が分かるとき(Windows)は、それで判定すること' {
		Set-StrictMode -Version Latest
		Get-WebProcessToolName -Entry (New-TestEntry -Id 1 -ParentId 0 -CommandLine '"x"' -Path ([System.IO.Path]::GetFullPath($script:ffmpegPath))) | Should -Be 'ffmpeg'
		Get-WebProcessToolName -Entry (New-TestEntry -Id 1 -ParentId 0 -CommandLine '/opt/tverrec/bin/ffmpeg' -Path ([System.IO.Path]::GetFullPath('/usr/bin/ffmpeg'))) | Should -Be ''
	}
}

Describe 'Get-WebProcessTarget' {
	BeforeEach { Reset-TestProcess }

	It 'TVerの番組は、記録した名前を返し、記録がなければエピソードIDを返すこと' {
		Set-StrictMode -Version Latest
		$script:webProgress.Titles['epabc123'] = '番組 第1話.mp4'
		Get-WebProcessTarget -IsYtdl $true -CommandLine '/bin/yt-dlp --add-header Referer:https://tver.jp https://tver.jp/episodes/epabc123 --output epabc123.mp4' | Should -Be '番組 第1話.mp4'
		Get-WebProcessTarget -IsYtdl $true -CommandLine '/bin/yt-dlp https://tver.jp/episodes/epxyz --output epxyz.mp4' | Should -Be 'epxyz'
	}

	It 'TVer以外の動画は、サイトの名前だけを返し、プロキシやURLの認証情報を返さないこと' {
		Set-StrictMode -Version Latest
		$line = '/bin/yt-dlp --geo-verification-proxy http://user:proxypass@proxy.example.net:8080 https://me:secret@example.com/v/1?token=abc --output %(title)s.mp4'
		Get-WebProcessTarget -IsYtdl $true -CommandLine $line | Should -Be 'example.com'
		Get-WebProcessTarget -IsYtdl $true -CommandLine '/bin/yt-dlp --proxy http://user:proxypass@proxy.example.net --version' | Should -Be ''
	}

	It 'ffmpeg・ffprobeは、最初のファイルの名前だけを返すこと: <Name>' -ForEach @(
		@{ Name = '番組の検証' ; Line = '/bin/ffmpeg -hide_banner -v error -xerror  -i /Volumes/My TV/番組 A/番組 第1話 -前編-.mp4 -f null -' ; Expected = '番組 第1話 -前編-.mp4' }
		@{ Name = 'Windowsの引用符つきのパス' ; Line = '"C:\bin\ffmpeg.exe" -v error -i "D:\TV\番組 1.mp4" -f null -' ; Expected = '番組 1.mp4' }
		@{ Name = 'yt-dlpの後処理' ; Line = '/bin/ffmpeg -y -loglevel repeat+info -i file:/work/ep1.f1.mp4 -i file:/work/ep1.f2.m4a -c copy file:/work/ep1.temp.mp4' ; Expected = 'ep1.f1.mp4' }
		@{ Name = '行末のファイル' ; Line = '/bin/ffprobe -v error -show_entries format=duration -of csv=p=0 /tv/a b.ts' ; Expected = 'a b.ts' }
		@{ Name = '認証情報の付いたURL' ; Line = '/bin/ffmpeg -headers Cookie: a=secret -i https://example.com/a.mp4?token=secret -c copy pipe:1' ; Expected = '' }
		@{ Name = 'ファイルのないコマンドライン' ; Line = '/bin/ffmpeg -version' ; Expected = '' }
	) {
		Set-StrictMode -Version Latest
		Get-WebProcessTarget -IsYtdl $false -CommandLine $Line | Should -Be $Expected
	}
}

Describe 'Get-WebProcessData' {
	BeforeAll {
		# 開始時刻を調べられるように、実際に動いているプロセスのIDを使う
		# * Windowsにはsleepがないので、何もしないで待つpwshを使う
		$script:tpSleep = @(1..5 | ForEach-Object {
				if ($IsWindows) { Start-Process -FilePath ([System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) -ArgumentList '-NoProfile', '-NonInteractive', '-Command', 'Start-Sleep -Seconds 120' -WindowStyle Hidden -PassThru }
				else { Start-Process -FilePath 'sleep' -ArgumentList '120' -PassThru }
			})
		$script:tpId = @($script:tpSleep.ForEach({ $_.Id }) | Sort-Object)
	}
	AfterAll { foreach ($process in $script:tpSleep) { try { $process.Kill() } catch { Write-Verbose $_.Exception.Message } } }
	BeforeEach { Reset-TestProcess }

	It 'yt-dlpが起動したffmpegを、そのyt-dlpの子として返し、2つに分かれたyt-dlpは1つにまとめること' {
		Set-StrictMode -Version Latest
		Mock Get-WebProcessEntry {
			New-TestEntry -Id $script:tpId[0] -ParentId $PID -CommandLine '/opt/tverrec/bin/yt-dlp https://tver.jp/episodes/ep1'
			New-TestEntry -Id $script:tpId[1] -ParentId $script:tpId[0] -CommandLine '/opt/tverrec/bin/yt-dlp https://tver.jp/episodes/ep1'
			New-TestEntry -Id $script:tpId[2] -ParentId $script:tpId[1] -CommandLine '/opt/tverrec/bin/ffmpeg -i file:/work/ep1.mp4 -c copy'
			New-TestEntry -Id $script:tpId[3] -ParentId 1 -CommandLine '/opt/tverrec/bin/ffmpeg -i /tv/a.mp4 -f null -'
			New-TestEntry -Id $script:tpId[4] -ParentId $PID -CommandLine '/usr/bin/ffmpeg -i /tv/b.mp4'
		}
		$data = Get-WebProcessData
		$data.id | Should -Be $PID
		@($data.processes).ForEach({ '{0}<{1} {2} {3} {4}' -f $_.id, $_.parent, $_.name, $_.target, $_.own }) | Should -Be @(
			('{0}<0 yt-dlp ep1 True' -f $script:tpId[0])
			('{0}<{1} ffmpeg ep1.mp4 True' -f $script:tpId[2], $script:tpId[0])
			('{0}<0 ffmpeg a.mp4 False' -f $script:tpId[3])
		)
		$data.processes[0].seconds | Should -BeIn (0..110)
	}

	It 'ダウンロード中のyt-dlpにだけ、番組の速度を付けること' {
		Set-StrictMode -Version Latest
		Mock Get-WebDownloadRate { @{ ep1 = 47000000.5 } }
		Mock Get-WebProcessEntry {
			New-TestEntry -Id $script:tpId[0] -ParentId $PID -CommandLine '/opt/tverrec/bin/yt-dlp https://tver.jp/episodes/ep1 --output ep1.mp4'
			New-TestEntry -Id $script:tpId[1] -ParentId $PID -CommandLine '/opt/tverrec/bin/yt-dlp https://tver.jp/episodes/ep2 --output ep2.mp4'
			New-TestEntry -Id $script:tpId[2] -ParentId $script:tpId[1] -CommandLine '/opt/tverrec/bin/ffmpeg -i file:/work/ep2.mp4 -c copy'
		}
		$data = Get-WebProcessData
		$data.processes[0].bps | Should -Be 47000000
		$data.processes[1].bps | Should -BeNullOrEmpty
		$data.processes[2].bps | Should -BeNullOrEmpty
	}

	It '間に別のプロセスが入っていても、親のツールをたどり、終了したプロセスは除くこと' {
		Set-StrictMode -Version Latest
		$finished = if ($IsWindows) { Start-Process -FilePath 'cmd.exe' -ArgumentList '/c', 'exit 0' -WindowStyle Hidden -PassThru -Wait } else { Start-Process -FilePath 'sh' -ArgumentList '-c', 'exit 0' -PassThru -Wait }
		Mock Get-WebProcessEntry {
			New-TestEntry -Id $script:tpId[0] -ParentId $PID -CommandLine 'python3 /opt/tverrec/bin/yt-dlp -v'
			New-TestEntry -Id $script:tpId[1] -ParentId $script:tpId[0] -CommandLine '/bin/sh -c x'
			New-TestEntry -Id $script:tpId[2] -ParentId $script:tpId[1] -CommandLine '/opt/tverrec/bin/ffprobe /work/a.mp4'
			New-TestEntry -Id $finished.Id -ParentId $PID -CommandLine '/opt/tverrec/bin/ffmpeg -version'
		}
		@((Get-WebProcessData).processes).ForEach({ '{0}<{1}' -f $_.id, $_.parent }) | Should -Be @(('{0}<0' -f $script:tpId[0]), ('{0}<{1}' -f $script:tpId[2], $script:tpId[0]))
	}

	It '何も動いていなければ、空の一覧を返し、続けて呼ばれても、すぐには調べ直さないこと' {
		Set-StrictMode -Version Latest
		Mock Get-WebProcessEntry { }
		(Get-WebProcessData | ConvertTo-Json -Compress) | Should -Be ('{{"id":{0},"processes":[]}}' -f $PID)
		Get-WebProcessData | Out-Null
		Should -Invoke Get-WebProcessEntry -Times 1 -Exactly
	}
}

Describe 'Get-WebDownloadSize' {
	BeforeEach { Reset-TestProcess }

	It 'ダウンロード中のファイルだけを、番組ごとに合計すること' {
		Set-StrictMode -Version Latest
		Set-TestPart -Name 'ep1.mp4.part' -Size 1000
		Set-TestPart -Name 'ep1.mp4.part-Frag12' -Size 200
		Set-TestPart -Name 'ep1.mp4.part-Frag13.part' -Size 30
		Set-TestPart -Name 'ep1.f1.mp4' -Size 5000
		Set-TestPart -Name 'ep1.temp.mp4' -Size 5000
		Set-TestPart -Name 'ep1.mp4.ytdl' -Size 5000
		Set-TestPart -Name 'ep2.f2.m4a.part' -Size 7
		$sizes = Get-WebDownloadSize -Path $script:downloadWorkDir
		@($sizes.Keys | Sort-Object) | Should -Be @('ep1', 'ep2')
		$sizes['ep1'].Bytes | Should -Be 1230
		$sizes['ep1'].Parts | Should -Be @('ep1.mp4.part')
		$sizes['ep2'].Bytes | Should -Be 7
	}

	It '書き込み中のファイルの、今の大きさを返し、書き込みや名前の変更を妨げないこと' {
		Set-StrictMode -Version Latest
		$path = Join-Path $script:downloadWorkDir 'ep1.mp4.part'
		$stream = [System.IO.FileStream]::new($path, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::ReadWrite)
		try {
			$stream.Write([Byte[]]::new(300000), 0, 300000)
			$stream.Flush()
			(Get-WebDownloadSize -Path $script:downloadWorkDir)['ep1'].Bytes | Should -Be 300000
		} finally { $stream.Dispose() }
		{ Rename-Item -LiteralPath $path -NewName 'ep1.mp4' -ErrorAction Stop } | Should -Not -Throw
	}

	It '作業フォルダがないとき、設定されていないときは、空を返すこと' {
		Set-StrictMode -Version Latest
		(Get-WebDownloadSize -Path (Join-Path $TestDrive 'none')).Count | Should -Be 0
		(Get-WebDownloadSize -Path '').Count | Should -Be 0
	}
}

Describe 'Get-WebDownloadRate' {
	BeforeEach { Reset-TestProcess ; $script:tpStart = [DateTime]::new(2027, 1, 1, 0, 0, 0, [DateTimeKind]::Utc) }

	It '大きさの増え方から、約10秒の平均の速度を計算すること' {
		Set-StrictMode -Version Latest
		Set-TestPart -Name 'ep1.mp4.part' -Size 0
		(Get-WebDownloadRate -Now $script:tpStart)['ep1'] | Should -BeNullOrEmpty -Because '1回だけでは、計算できない'
		Set-TestPart -Name 'ep1.mp4.part' -Size 500000
		(Get-WebDownloadRate -Now $script:tpStart.AddSeconds(1))['ep1'] | Should -BeNullOrEmpty -Because 'すぐには調べ直さない'
		(Get-WebDownloadRate -Now $script:tpStart.AddSeconds(4))['ep1'] | Should -Be 1000000
		(Get-WebDownloadRate -Now $script:tpStart.AddSeconds(8))['ep1'] | Should -Be 500000
		(Get-WebDownloadRate -Now $script:tpStart.AddSeconds(14))['ep1'] | Should -Be 0 -Because '12秒より前の記録は使わない'
	}

	It '映像から音声に移ったときは、計算をやり直すこと' {
		Set-StrictMode -Version Latest
		Set-TestPart -Name 'ep1.f1.mp4.part' -Size 900000
		Get-WebDownloadRate -Now $script:tpStart | Out-Null
		Rename-Item -LiteralPath (Join-Path $script:downloadWorkDir 'ep1.f1.mp4.part') -NewName 'ep1.f1.mp4'
		Set-TestPart -Name 'ep1.f2.m4a.part' -Size 1000
		(Get-WebDownloadRate -Now $script:tpStart.AddSeconds(4))['ep1'] | Should -BeNullOrEmpty
		Set-TestPart -Name 'ep1.f2.m4a.part' -Size 501000
		(Get-WebDownloadRate -Now $script:tpStart.AddSeconds(8))['ep1'] | Should -Be 1000000
	}

	It 'つないだ断片が消えて小さくなっても、マイナスにしないこと' {
		Set-StrictMode -Version Latest
		Set-TestPart -Name 'ep1.mp4.part' -Size 100
		Set-TestPart -Name 'ep1.mp4.part-Frag1' -Size 100
		Get-WebDownloadRate -Now $script:tpStart | Out-Null
		Remove-Item -LiteralPath (Join-Path $script:downloadWorkDir 'ep1.mp4.part-Frag1')
		(Get-WebDownloadRate -Now $script:tpStart.AddSeconds(4))['ep1'] | Should -Be 0
	}

	It '作業フォルダを調べるのに時間がかかるときは、間隔をあけること' {
		Set-StrictMode -Version Latest
		Mock Get-WebDownloadSize { Start-Sleep -Milliseconds 300 ; return @{} }
		Get-WebDownloadRate -Now $script:tpStart | Out-Null
		Get-WebDownloadRate -Now $script:tpStart.AddSeconds(4) | Out-Null
		Should -Invoke Get-WebDownloadSize -Times 1 -Exactly
	}
}

Describe 'Get-WebDownloadSpeedData' {
	BeforeEach { Reset-TestProcess }

	It 'この処理でダウンロードを始めた番組だけを、合計すること' {
		Set-StrictMode -Version Latest
		$script:webProgress.Titles['epaaaaaaaa'] = '番組A.mp4'
		$script:webProgress.Titles['epbbbbbbbb'] = '番組B.mp4'
		Mock Get-WebDownloadRate { @{ epaaaaaaaa = 47000000 ; epbbbbbbbb = 35000000 ; epcccccccc = 9000000 ; 'ほかの動画' = 1000000 } }
		$speed = Get-WebDownloadSpeedData
		$speed.bps | Should -Be 82000000
		$speed.count | Should -Be 2
	}

	It '個別ダウンロードでは、TVer以外の動画も合計に入れること' {
		Set-StrictMode -Version Latest
		$script:webRunning = 'btnSingle'
		Mock Get-WebDownloadRate { @{ epcccccccc = 9000000 ; 'ほかの動画' = 1000000 } }
		(Get-WebDownloadSpeedData).bps | Should -Be 1000000
	}

	It '実行中でないとき、強制停止を要求したとき、まだ計算できないときは、何も返さないこと' {
		Set-StrictMode -Version Latest
		$script:webProgress.Titles['epaaaaaaaa'] = '番組A.mp4'
		Mock Get-WebDownloadRate { @{ epaaaaaaaa = $null } }
		Get-WebDownloadSpeedData | Should -BeNullOrEmpty
		Mock Get-WebDownloadRate { @{ epaaaaaaaa = 1000 } }
		$script:webForceStopRequested = $true
		Get-WebDownloadSpeedData | Should -BeNullOrEmpty
		$script:webForceStopRequested = $false
		$script:webRunning = ''
		Get-WebDownloadSpeedData | Should -BeNullOrEmpty
	}
}

Describe 'Get-WebProcessEntry' -Skip:$IsWindows {
	It '実際のプロセスの、親のIDと、日本語を含むコマンドラインを返すこと' {
		Set-StrictMode -Version Latest
		$process = Start-Process -FilePath 'sh' -ArgumentList '-c "sleep 60; exit" 番組' -PassThru
		try {
			Start-Sleep -Milliseconds 500
			$entry = @(Get-WebProcessEntry).Where({ $_.Id -eq $process.Id })[0]
			$entry.ParentId | Should -Be $PID
			$entry.CommandLine | Should -Match '^\S*sh -c sleep 60; exit 番組$'
		} finally { try { $process.Kill($true) } catch { Write-Verbose $_.Exception.Message } }
	}
}
