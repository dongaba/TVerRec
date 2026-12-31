Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$script:msg = (Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json).'ja-JP'
	$script:fileInfo = @{} ; $script:fileStream = @{}
	. (Join-Path $script:repoRoot 'src/functions/common_time_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/common_file_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/tverrec_history_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/tverrec_stats_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/tverrec_integrity_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/tverrec_rebroadcast_functions.ps1')
	$script:skipRebroadcastEpisode = $false
	Write-Host ('　テスト対象の関数を読み込みました')

	function script:New-TestHist {
		Param ([String]$Id, [String]$Validated = '1', [String]$Path = 'a/b.mp4', [String]$Name = 'b.mp4', [String]$Time = '2026-12-01 10:00:00')
		return [PSCustomObject]@{
			videoPage = "https://tver.jp/episodes/$Id" ; videoSeriesPage = '' ; genre = 'tag/anime' ; series = '番組,"A"' ; season = '' ; title = "第1話 $Id" ; media = 'テスト局' ; broadcastDate = ''
			downloadDate = $Time ; videoDir = 'a' ; videoName = $Name ; videoPath = $Path ; videoValidated = $Validated ; subtitle = ''
		}
	}
	function script:Get-TestStats { return @(Import-Csv -LiteralPath $script:statsFilePath -Encoding UTF8) }
}

Describe 'ダウンロードの記録' {
	BeforeEach {
		$script:root = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:root | Out-Null
		$script:histFilePath = Join-Path $script:root 'history.csv'
		$script:histLockFilePath = Join-Path $script:root 'history.lock'
		New-Item -ItemType File -Path $script:histLockFilePath | Out-Null
		$script:statsFilePath = Join-Path $script:root 'download_stats.csv'
		$script:statsLockFilePath = Join-Path $script:root 'stats.lock'
		$script:ffprobePath = Join-Path $script:root 'no-ffprobe'
	}

	Context 'Initialize-DownloadStats' {
		It 'ダウンロードした番組だけを、古い順に引き継ぐこと。対象外・スキップ・検証失敗は引き継がないこと' {
			@(
				New-TestHist 'ep2' -Time '2026-12-02 10:00:00' -Validated '0'
				New-TestHist 'ep1'
				New-TestHist 'ep3' -Path '-- IGNORED --' -Name '-- IGNORED --' -Validated '0'
				New-TestHist 'ep4' -Name '-- SKIPPED --'
				New-TestHist 'ep5' -Validated '3'
			) | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
			Initialize-DownloadStats
			$rows = Get-TestStats
			$rows.event | Should -Be @('download', 'ok', 'download')
			$rows.videoPage | Should -Be @('https://tver.jp/episodes/ep1', 'https://tver.jp/episodes/ep1', 'https://tver.jp/episodes/ep2')
			$rows[0].keyword | Should -Be 'tag/anime'
			$rows[0].series | Should -Be '番組,"A"'
			@(Get-ChildItem -LiteralPath $script:root -Filter '*.tmp').Count | Should -Be 0
		}
		It '履歴がなくても、見出しだけのファイルを作り、追記できること' {
			Initialize-DownloadStats
			Add-DownloadStats -Hist @(New-TestHist 'ep1') -EventName 'download'
			(Get-TestStats).event | Should -Be 'download'
		}
		It 'ファイルがあれば、作り直さないこと' {
			Set-Content -LiteralPath $script:statsFilePath -Value 'x'
			Initialize-DownloadStats
			Get-Content -LiteralPath $script:statsFilePath | Should -Be 'x'
		}
		It '履歴を読めないときは、例外にせず警告を出し、ファイルを作らないこと' {
			New-TestHist 'ep1' | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
			Mock Get-LatestHistoryCached { throw '読めない' }
			$warnings = @(Initialize-DownloadStats 3>&1)
			"$warnings" | Should -BeLike '*読めない*'
			Add-DownloadStats -Hist @(New-TestHist 'ep1') -EventName 'download'
			Test-Path -LiteralPath $script:statsFilePath | Should -BeFalse
		}
		It '統計用のファイルのパスが決まっていなければ、何もしないこと' {
			$script:statsFilePath = ''
			{ Initialize-DownloadStats ; Add-DownloadStats -Hist @(New-TestHist 'ep1') -EventName 'download' } | Should -Not -Throw
			@(Get-ChildItem -LiteralPath $script:root -Filter '*stats*').Count | Should -Be 0
		}
	}

	Context 'Add-DownloadStats' {
		It '書き込めなくても、例外にせず警告を出すこと' {
			Initialize-DownloadStats
			Mock Add-CsvRecordWithRetry { throw '書けない' }
			$warnings = @(Add-DownloadStats -Hist @(New-TestHist 'ep1') -EventName 'download' 3>&1)
			"$warnings" | Should -BeLike '*書けない*'
		}
		It '検証の結果には、日時・番組のURL・大きさ・長さだけを記録すること' {
			Initialize-DownloadStats
			$video = Join-Path $script:root 'v.mp4'
			[System.IO.File]::WriteAllBytes($video, [Byte[]]::new(1234))
			Mock Get-VideoDuration { '2700' }
			Add-DownloadStats -Hist @(New-TestHist 'ep1') -EventName 'ok' -VideoPath $video
			$row = Get-TestStats
			$row.size | Should -Be '1234'
			$row.duration | Should -Be '2700'
			$row.title | Should -Be ''
			$row.videoPage | Should -Be 'https://tver.jp/episodes/ep1'
		}
	}

	Context '検証からの記録' {
		BeforeEach {
			$script:downloadBaseDir = $script:root
			$script:ffmpegErrorLogPath = Join-Path $script:root 'err.log'
			$script:simplifiedValidation = $false
			$script:ffmpegPath = 'x'
			$script:videoFile = Join-Path $script:root 'v.mp4'
			Set-Content -LiteralPath $script:videoFile -Value 'video' -NoNewline
			$script:hist = New-TestHist 'ep1' -Validated '0' -Path 'v.mp4'
			$script:hist | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
			$script:exitCode = 0
			Mock Invoke-FFmpegProcess { return $script:exitCode }
			Mock Start-Sleep {}
			Mock Write-Warning {}
		}
		It '問題がなければ、引き継いだ番組に続けて ok を1行だけ記録すること' {
			Invoke-IntegrityCheck -videoHist $script:hist | Out-Null
			$rows = Get-TestStats
			$rows.event | Should -Be @('download', 'ok')
			$rows[1].size | Should -Be '5'
		}
		It '壊れていて削除したら ng を記録し、削除できなければ記録しないこと' {
			$script:exitCode = 1
			Mock Remove-VideoFileSafely { return $false }
			Invoke-IntegrityCheck -videoHist $script:hist | Out-Null
			(Get-TestStats).event | Should -Be @('download')
			Mock Remove-VideoFileSafely { return $true }
			Invoke-IntegrityCheck -videoHist $script:hist | Out-Null
			(Get-TestStats).event | Should -Be @('download', 'ng')
		}
		It 'ファイルがなければ missing を記録すること' {
			Remove-Item -LiteralPath $script:videoFile
			Update-MissingVideoHistory -VideoHists @($script:hist) | Out-Null
			(Get-TestStats).event | Should -Be @('download', 'missing')
		}
	}
}
