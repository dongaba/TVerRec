Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	# * パスに「test」「src」を含むディレクトリ配下でも正しく解決できるよう、リポジトリルートから組み立てる
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$targetFile = Join-Path $script:repoRoot 'src/functions/tverrec_functions.ps1'
	Write-Host ('　テスト対象: {0}' -f $targetFile)
	$script:scriptRoot = Convert-Path (Join-Path $script:repoRoot 'src')
	Set-Location $script:scriptRoot
	$script:confDir = Convert-Path (Join-Path $script:repoRoot 'conf')
	$script:msg = (Get-Content -Path (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json).'ja-JP'
	# common_functions.ps1は読み込み時(Windowsのトースト通知の初期化)にこれらを参照するため、読み込む前に定義する
	$script:libDir = Join-Path $script:repoRoot 'resources/lib'
	$script:disableToastNotification = $false
	. (Join-Path $script:scriptRoot 'functions/common_functions.ps1')
	. (Join-Path $script:confDir 'system_setting.ps1')
	# user_setting.ps1がない環境(クローン直後やCI)では一時的に作成し、テスト後に削除する
	$script:userSettingPath = Join-Path $script:confDir 'user_setting.ps1'
	$script:cleanupUserSetting = -not (Test-Path $script:userSettingPath)
	if ($script:cleanupUserSetting) {
		@(
			'$script:downloadBaseDir = "./download"'
			'$script:downloadWorkDir = "./work"'
			'$script:saveBaseDir = "./save"'
		) | Set-Content -LiteralPath $script:userSettingPath
	}
	. $script:userSettingPath
	# * 利用者のuser_setting.ps1の値に左右されないよう、テストに影響する設定を固定する(ランダムIPが有効だと、未設定のjpIPを参照して失敗するため)
	$script:ytdlRandomIp = $false
	. $targetFile
	Write-Host ('　テスト対象の読み込みを行いました')
	$script:downloadBaseDir = Join-Path $TestDrive 'download'
	$script:sortVideoByMedia = $false
	$script:sortVideoBySeries = $false
	$script:addSeriesName = $false
	$script:addSeasonName = $false
	$script:addBroadcastDate = $false
	$script:addEpisodeNumber = $false
	$script:videoContainerFormat = 'mp4'
	$script:fileNameLengthMax = 255
	New-Item -ItemType Directory -Path $script:downloadBaseDir -Force | Out-Null
}

Describe 'Show-Logo' {
	BeforeAll {
		$script:tstAppVersion = Get-Variable -Name appVersion -Scope Script -ValueOnly -ErrorAction Ignore
		$script:logoLines = @('{g}⣿⣿{0}⣿{r}⣿{0}')
		$script:appVersion = '1.2.3'
	}
	AfterAll { $script:appVersion = $script:tstAppVersion ; Remove-Variable -Name logoLines -Scope Script }

	It '色を付ける場合は、灰色・赤・元の色の指定に置き換えること' {
		(Show-Logo -color $true)[0] | Should -Be "`e[38;5;244m⣿⣿`e[39m⣿`e[38;5;167m⣿`e[39m"
	}
	It '色を付けない場合は、点字の文字だけを表示すること' {
		(Show-Logo -color $false)[0] | Should -Be '⣿⣿⣿⣿'
	}
	It 'バージョンを表示すること' { (Show-Logo -color $false)[-1] | Should -BeLike '*Version. 1.2.3*' }
	It 'ロゴの各行は、色の指定を除いて80文字で、色の指定が行の中で元に戻ること' {
		$source = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../../src/functions/initialize.ps1') -Encoding UTF8
		$lines = @($source | Where-Object { $_ -match "^\t'((?:\{[gr0]\}|[\u2800-\u28FF])+)',?$" } | ForEach-Object { $_.Trim("`t", ',').Trim("'") })
		$lines.Count | Should -Be 10
		foreach ($line in $lines) {
			($line -replace '\{[gr0]\}', '').Length | Should -Be 80
			if ($line -match '\{') { ([Regex]::Matches($line, '\{[gr0]\}'))[-1].Value | Should -Be '{0}' }
		}
	}
}

Describe 'Format-VideoFileInfo' {
	It 'ベースディレクトリのみを返すこと' {
		$videoInfo = [PSCustomObject]@{
			mediaName     = 'Media'
			seriesName    = 'Series'
			seasonName    = 'Season1'
			episodeName   = 'Episode'
			broadcastDate = '2025-04-18'
			episodeNum    = 1
		}
		Format-VideoFileInfo -videoInfo $videoInfo
		# fileDirは区切り文字を「/」に正規化して返す(Windowsでは\を/に置換)
		$videoInfo.fileDir | Should -BeExactly $script:downloadBaseDir.Replace('\', '/')
	}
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

Describe 'Initialize-FfmpegCertificate' {
	BeforeEach {
		$script:originalCertFile = $env:SSL_CERT_FILE
		$script:originalCertDir = $env:SSL_CERT_DIR
		$env:SSL_CERT_FILE = $null
		$env:SSL_CERT_DIR = $null
		$script:caPath = Join-Path $TestDrive 'cert.pem'
		Set-Content -LiteralPath $script:caPath -Value 'dummy'
	}
	AfterEach {
		$env:SSL_CERT_FILE = $script:originalCertFile
		$env:SSL_CERT_DIR = $script:originalCertDir
	}

	It '証明書の一覧があれば、SSL_CERT_FILEに設定すること' {
		Initialize-FfmpegCertificate -Path $script:caPath
		$env:SSL_CERT_FILE | Should -Be $script:caPath
	}
	It '証明書の一覧がなければ、何も設定しないこと' {
		Initialize-FfmpegCertificate -Path (Join-Path $TestDrive 'none.pem')
		$env:SSL_CERT_FILE | Should -BeNullOrEmpty
	}
	It '利用者が設定した<_>を優先すること' -ForEach @('SSL_CERT_FILE', 'SSL_CERT_DIR') {
		Set-Item -Path ('Env:{0}' -f $_) -Value '/custom/path'
		Initialize-FfmpegCertificate -Path $script:caPath
		(Get-Item -Path ('Env:{0}' -f $_)).Value | Should -Be '/custom/path'
		if ($_ -eq 'SSL_CERT_DIR') { $env:SSL_CERT_FILE | Should -BeNullOrEmpty }
	}
}

Describe 'Test-YtdlCryptoModule' -Skip:$IsWindows {
	BeforeAll {
		# * 実際のPythonに依存しないよう、終了コードだけを返す偽のPythonを用意する
		$script:fakeBinDir = Join-Path $TestDrive 'fakebin'
		New-Item -ItemType Directory -Path $script:fakeBinDir -Force | Out-Null
		foreach ($case in @{ fakepyok = 0; fakepyng = 1 }.GetEnumerator()) {
			$fakePython = Join-Path $script:fakeBinDir $case.Key
			Set-Content -LiteralPath $fakePython -Value ("#!/bin/sh`nexit {0}`n" -f $case.Value) -NoNewline
			& chmod +x $fakePython
		}
		$script:newYtdl = {
			Param ([String]$Shebang)
			$ytdl = Join-Path $TestDrive 'yt-dlp'
			Set-Content -LiteralPath $ytdl -Value ("{0}`nprint(1)`n" -f $Shebang) -NoNewline
			return $ytdl
		}
		$script:originalPath = $env:PATH
		$script:originalYoutubedl = $script:preferredYoutubedl
		$script:hadYtdlPath = Test-Path Variable:Script:ytdlPath
		if ($script:hadYtdlPath) { $script:originalYtdlPath = $script:ytdlPath }
	}
	BeforeEach { $script:preferredYoutubedl = 'yt-dlp' }
	AfterAll {
		$env:PATH = $script:originalPath
		$script:preferredYoutubedl = $script:originalYoutubedl
		if ($script:hadYtdlPath) { $script:ytdlPath = $script:originalYtdlPath }
		else { Remove-Variable -Name ytdlPath -Scope Script -ErrorAction SilentlyContinue }
	}

	It 'importに失敗するPythonでは警告し、Pythonのパスを含める(shebangが絶対パス)' {
		$script:ytdlPath = & $script:newYtdl ('#!{0}' -f (Join-Path $script:fakeBinDir 'fakepyng'))
		Test-YtdlCryptoModule -WarningVariable warn -WarningAction SilentlyContinue
		$warn | Should -HaveCount 1
		$warn[0].Message | Should -BeLike ('*{0}*' -f (Join-Path $script:fakeBinDir 'fakepyng'))
		$warn[0].Message | Should -BeLike '*pycryptodomex*'
	}
	It 'importに失敗するPythonでは警告する(shebangが/usr/bin/env形式)' {
		$env:PATH = '{0}:{1}' -f $script:fakeBinDir, $script:originalPath
		$script:ytdlPath = & $script:newYtdl '#!/usr/bin/env fakepyng'
		Test-YtdlCryptoModule -WarningVariable warn -WarningAction SilentlyContinue
		$warn | Should -HaveCount 1
	}
	It 'importに成功するPythonでは警告しない' {
		$script:ytdlPath = & $script:newYtdl ('#!{0}' -f (Join-Path $script:fakeBinDir 'fakepyok'))
		Test-YtdlCryptoModule -WarningVariable warn -WarningAction SilentlyContinue
		$warn | Should -HaveCount 0
	}
	It 'Pythonを特定できない場合は警告しない' {
		$script:ytdlPath = & $script:newYtdl '#!/usr/bin/env nosuchpython'
		Test-YtdlCryptoModule -WarningVariable warn -WarningAction SilentlyContinue
		$warn | Should -HaveCount 0
	}
	It 'shebangがない場合は警告しない' {
		$script:ytdlPath = & $script:newYtdl 'not a shebang'
		Test-YtdlCryptoModule -WarningVariable warn -WarningAction SilentlyContinue
		$warn | Should -HaveCount 0
	}
	It 'yt-dlpが存在しない場合は警告しない' {
		$script:ytdlPath = Join-Path $TestDrive 'not-exist'
		Test-YtdlCryptoModule -WarningVariable warn -WarningAction SilentlyContinue
		$warn | Should -HaveCount 0
	}
	It 'yt-dlp系以外のツールでは確認しない' {
		$script:ytdlPath = & $script:newYtdl ('#!{0}' -f (Join-Path $script:fakeBinDir 'fakepyng'))
		$script:preferredYoutubedl = 'ytdl-patched'
		Test-YtdlCryptoModule -WarningVariable warn -WarningAction SilentlyContinue
		$warn | Should -HaveCount 0
	}
}

Describe 'Find-IgnoreMatchedIndex' {
	BeforeEach { $script:ignoreRegexCache = @{} }

	Context '基本動作' {
		It '部分一致した番組名の位置と、使用された行を返す' {
			$r = Find-IgnoreMatchedIndex -Name @('ちいかわ', 'ニュース', 'ちいかわ 特別編', 'ドラマ') -IgnoreTitle @('ちいかわ', '存在しない番組')
			$r.Index | Should -Be @(0, 2)
			$r.UsedTitle | Should -Be @('ちいかわ')
		}
		It '大文字小文字を区別しない' {
			$r = Find-IgnoreMatchedIndex -Name @('xxABCxx', 'def') -IgnoreTitle @('abc')
			$r.Index | Should -Be @(0)
		}
		It 'マッチしなければ空(Index・UsedTitleとも0件)' {
			$r = Find-IgnoreMatchedIndex -Name @('a', 'b') -IgnoreTitle @('zzz')
			@($r.Index) | Should -HaveCount 0
			@($r.UsedTitle) | Should -HaveCount 0
		}
		It '番組名またはリストが空でも例外にならない' {
			@((Find-IgnoreMatchedIndex -Name @() -IgnoreTitle @('a')).Index) | Should -HaveCount 0
			@((Find-IgnoreMatchedIndex -Name @('a') -IgnoreTitle @()).Index) | Should -HaveCount 0
		}
		It '複数の行が同じ番組名にマッチしても位置は重複しない' {
			$r = Find-IgnoreMatchedIndex -Name @('ちいかわ 第1話') -IgnoreTitle @('ちいかわ', '第1話')
			$r.Index | Should -Be @(0)
			$r.UsedTitle | Should -Be @('ちいかわ', '第1話')
		}
		It '行をまたいだ誤マッチをしない(連結文字列の境界)' {
			$r = Find-IgnoreMatchedIndex -Name @('abc', 'def') -IgnoreTitle @('cde', 'c d')
			@($r.Index) | Should -HaveCount 0
		}
	}

	Context 'ワイルドカード・正規表現' {
		It '*がワイルドカードとして働く' {
			$r = Find-IgnoreMatchedIndex -Name @('あいかきくけこえお', 'あいえお') -IgnoreTitle @('あい*えお')
			$r.Index | Should -Be @(0, 1)
		}
		It '[ ]は、ただの文字として扱うこと(中の1文字だけで、関係のない番組にマッチしないこと)' {
			$r = Find-IgnoreMatchedIndex -Name @('数字の番組', '[字]の番組', '解説の番組') -IgnoreTitle @('[字]')
			$r.Index | Should -Be @(1)
		}
		It '[ ]と*を両方含む行では、*だけがワイルドカードになること' {
			$r = Find-IgnoreMatchedIndex -Name @('[字]A番組', '字A番組') -IgnoreTitle @('[字]*番組')
			$r.Index | Should -Be @(0)
		}
		It '「[」だけがある行でも、エラーにならないこと' {
			(Find-IgnoreMatchedIndex -Name @('[新番組', '新番組') -IgnoreTitle @('[新*')).Index | Should -Be @(0)
		}
		It 'regex:行はTest-IgnoreMatchと同じ判定' {
			$r = Find-IgnoreMatchedIndex -Name @('冷凍庫に眠っている 第3話', '冷凍庫に眠っている 特別編') -IgnoreTitle @('regex:冷凍庫に眠っている (第|最終)')
			$r.Index | Should -Be @(0)
		}
	}

	Context 'Unicode正規化' {
		It 'NFD(濁点が分離)の番組名でもNFCのリスト行にマッチする' {
			$nfd = 'テレビ'.Normalize([Text.NormalizationForm]::FormD) + ' 第1話'
			$nfd.Length | Should -BeGreaterThan 'テレビ 第1話'.Length
			$r = Find-IgnoreMatchedIndex -Name @($nfd) -IgnoreTitle @('テレビ')
			$r.Index | Should -Be @(0)
		}
	}

	Context 'Test-IgnoreMatch -Mode Wildcard との結果一致' {
		It '様々な行・番組名の組み合わせで、全件の判定が一致する' {
			$names = @(
				'ちいかわ', 'ちいかわ 第1話', 'ニュース7', 'NEWS ZERO', '[新]ドラマ', '大奥～誕生[有功･家光篇]',
				'あいうえお', 'あい*えお', 'a1', 'b1', 'テレビ'.Normalize([Text.NormalizationForm]::FormD), '', '冷凍庫に眠っている 第3話'
			)
			$titles = @(
				'ちいかわ', 'news', 'ニュース', '[新]', '[ab]1', 'あい*えお', 'あい?えお', '*', '?', '大奥～誕生',
				'テレビ', 'regex:^NEWS', 'regex:(?i)^news', 'regex:冷凍庫に眠っている (第|最終)', '存在しない', 'zzz*'
			)
			$expected = New-Object System.Collections.Generic.List[Int]
			$expectedTitles = New-Object System.Collections.Generic.List[String]
			foreach ($title in $titles) {
				$tn = $title.Normalize([Text.NormalizationForm]::FormC)
				$hit = $false
				for ($i = 0 ; $i -lt $names.Count ; $i++) {
					if (Test-IgnoreMatch -Pattern $tn -Target @($names[$i].Normalize([Text.NormalizationForm]::FormC)) -Mode Wildcard) {
						if (!$expected.Contains($i)) { $expected.Add($i) }
						$hit = $true
					}
				}
				if ($hit) { $expectedTitles.Add($tn) }
			}
			$script:ignoreRegexCache = @{}
			$r = Find-IgnoreMatchedIndex -Name $names -IgnoreTitle $titles
			$r.Index | Should -Be @($expected | Sort-Object)
			$r.UsedTitle | Should -Be @($expectedTitles)
		}
	}

	Context '性能' {
		It '無視行3,000 x フォルダ1,500でも10秒以内に終わる' {
			$names = 1..1500 | ForEach-Object { 'フォルダ{0:D4} 番組名サンプル' -f $_ }
			$titles = (1..2990 | ForEach-Object { '存在しない番組{0:D4}' -f $_ }) + @('フォルダ0100', 'フォルダ1500', '番組名*0042')
			$sw = [Diagnostics.Stopwatch]::StartNew()
			$r = Find-IgnoreMatchedIndex -Name $names -IgnoreTitle $titles
			$sw.Stop()
			$sw.Elapsed.TotalSeconds | Should -BeLessThan 10
			$r.Index | Should -Be @(99, 1499)
			$r.UsedTitle | Should -Be @('フォルダ0100', 'フォルダ1500')
		}
	}
}

Describe 'Test-IgnoreMatch' {
	It 'ワイルドカードの判定で、[ ]を文字として扱い、「[」だけでもエラーにならないこと' {
		Test-IgnoreMatch -Pattern '[字]' -Target '数字の番組' -Mode Wildcard | Should -BeFalse
		Test-IgnoreMatch -Pattern '[字]*回' -Target '番組[字]第1回' -Mode Wildcard | Should -BeTrue
		Test-IgnoreMatch -Pattern '[新番組' -Target '[新番組] 第1回' -Mode Wildcard | Should -BeTrue
	}
	BeforeEach { $script:ignoreRegexCache = @{} }

	Context 'regex:で始まらない行(従来動作)' {
		It 'Literal: 部分一致する' {
			Test-IgnoreMatch -Pattern 'ちいかわ' -Target @('シリーズ', 'ちいかわ 第1話') -Mode Literal | Should -BeTrue
		}
		It 'Literal: 大文字小文字を区別する' {
			Test-IgnoreMatch -Pattern 'abc' -Target @('ABC') -Mode Literal | Should -BeFalse
		}
		It 'Literal: *やの[ ]を通常の文字として扱う' {
			Test-IgnoreMatch -Pattern 'あい*えお' -Target @('あいうえお') -Mode Literal | Should -BeFalse
			Test-IgnoreMatch -Pattern 'あい*えお' -Target @('あい*えお') -Mode Literal | Should -BeTrue
		}
		It 'Wildcard: *がワイルドカードとして働く' {
			Test-IgnoreMatch -Pattern 'あい*えお' -Target @('あいかきくけこえお') -Mode Wildcard | Should -BeTrue
		}
		It 'Wildcard: 大文字小文字を区別しない' {
			Test-IgnoreMatch -Pattern 'abc' -Target @('xxABCxx') -Mode Wildcard | Should -BeTrue
		}
		It 'いずれのTargetにもマッチしなければ$false、Targetが空・nullでも$false' {
			Test-IgnoreMatch -Pattern 'zzz' -Target @('abc', 'def') -Mode Wildcard | Should -BeFalse
			Test-IgnoreMatch -Pattern 'zzz' -Target @($null, '') -Mode Wildcard | Should -BeFalse
			Test-IgnoreMatch -Pattern 'zzz' -Target $null -Mode Literal | Should -BeFalse
		}
	}

	Context 'regex:で始まる行' {
		It '選択(a|b)で1行にまとめられる' {
			$p = 'regex:私の夫は冷凍庫に眠っている (第|最終)'
			Test-IgnoreMatch -Pattern $p -Target @('私の夫は冷凍庫に眠っている 第3話') -Mode Wildcard | Should -BeTrue
			Test-IgnoreMatch -Pattern $p -Target @('私の夫は冷凍庫に眠っている 最終話') -Mode Wildcard | Should -BeTrue
			Test-IgnoreMatch -Pattern $p -Target @('私の夫は冷凍庫に眠っている 特別編') -Mode Wildcard | Should -BeFalse
		}
		It 'どのモードでも同じ結果になる' {
			Test-IgnoreMatch -Pattern 'regex:^abc\d+$' -Target @('abc123') -Mode Literal | Should -BeTrue
			Test-IgnoreMatch -Pattern 'regex:^abc\d+$' -Target @('abc123') -Mode Wildcard | Should -BeTrue
		}
		It '大文字小文字を区別し、(?i)で区別しなくできる' {
			Test-IgnoreMatch -Pattern 'regex:abc' -Target @('ABC') -Mode Wildcard | Should -BeFalse
			Test-IgnoreMatch -Pattern 'regex:(?i)abc' -Target @('ABC') -Mode Wildcard | Should -BeTrue
		}
		It '[ ]は文字クラスとして働く(エスケープした[ ]は通常の文字)' {
			Test-IgnoreMatch -Pattern 'regex:大奥～誕生\[有功･家光篇\]' -Target @('大奥～誕生[有功･家光篇] 第1話') -Mode Wildcard | Should -BeTrue
		}
		It 'いずれかのTargetにマッチすれば$true' {
			Test-IgnoreMatch -Pattern 'regex:^シリーズA$' -Target @('エピソード.mp4', 'シリーズA') -Mode Wildcard | Should -BeTrue
		}
		It '不正な正規表現は警告して$false(警告は1回だけ)' {
			$r1 = Test-IgnoreMatch -Pattern 'regex:(' -Target @('abc') -Mode Wildcard -WarningVariable w1 -WarningAction SilentlyContinue
			$r2 = Test-IgnoreMatch -Pattern 'regex:(' -Target @('abc') -Mode Wildcard -WarningVariable w2 -WarningAction SilentlyContinue
			$r1 | Should -BeFalse
			$r2 | Should -BeFalse
			$w1 | Should -HaveCount 1
			$w2 | Should -HaveCount 0
		}
		It '本文が空の「regex:」はすべてにマッチさせず、警告して$false' {
			Test-IgnoreMatch -Pattern 'regex:' -Target @('abc') -Mode Wildcard -WarningVariable w -WarningAction SilentlyContinue | Should -BeFalse
			$w | Should -HaveCount 1
		}
		It '合成文字(NFD)の対象でもNFCの正規表現にマッチする' {
			$nfd = 'が'.Normalize([Text.NormalizationForm]::FormD)
			Test-IgnoreMatch -Pattern 'regex:が' -Target @($nfd) -Mode Wildcard | Should -BeTrue
		}
	}
}

Describe 'Update-IgnoreList' {
	BeforeEach {
		$script:fileInfo = @{}
		$script:fileStream = @{}
		$script:ignoreFilePath = Join-Path $TestDrive 'ignore.conf'
		$script:ignoreFileSamplePath = Join-Path $TestDrive 'ignore.sample.conf'
		$script:ignoreLockFilePath = Join-Path $TestDrive 'ignore.lock'
		New-Item -Path $script:ignoreLockFilePath -ItemType File -Force | Out-Null
		[IO.File]::WriteAllText($script:ignoreFileSamplePath, ";; sample`n", [Text.UTF8Encoding]::new($false))
		[IO.File]::WriteAllText($script:ignoreFilePath, "番組A`n番組B`n番組C`n", [Text.UTF8Encoding]::new($false))
	}

	It '使用した番組を先頭(コメントの直後)に移動し、LF・BOMなしで保存すること' {
		Update-IgnoreList -ignoreTitle '番組B' -WarningAction SilentlyContinue
		$bytes = [IO.File]::ReadAllBytes($script:ignoreFilePath)
		($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) | Should -BeFalse
		$text = [IO.File]::ReadAllText($script:ignoreFilePath)
		$text | Should -Be ";; sample`n番組B`n番組A`n番組C`n"
	}
	It '大文字小文字だけが違う行を、消さずに残すこと' {
		[IO.File]::WriteAllText($script:ignoreFilePath, "番組A`nregex:\d話`nregex:\D話`n", [Text.UTF8Encoding]::new($false))
		Update-IgnoreList -ignoreTitle 'regex:\D話' -WarningAction SilentlyContinue
		[IO.File]::ReadAllText($script:ignoreFilePath) | Should -BeExactly ";; sample`nregex:\D話`n番組A`nregex:\d話`n"
	}
	It '一時ファイルが残らず、ロックも解放されること' {
		Update-IgnoreList -ignoreTitle '番組C' -WarningAction SilentlyContinue
		@(Get-ChildItem -LiteralPath $TestDrive -Filter 'ignore.conf.*.tmp').Count | Should -Be 0
		$script:fileStream.ContainsKey($script:ignoreLockFilePath) | Should -BeFalse
		{ [IO.File]::Open($script:ignoreLockFilePath, 'Open', 'ReadWrite', 'None').Dispose() } | Should -Not -Throw
	}
	It 'ロックの取得に失敗したら、警告して元のファイルを変更せず、ロックの解放を試みること' {
		Mock Wait-FileLock { throw 'lock timeout' }
		Mock Unlock-File {}
		Mock Start-Sleep {}
		Mock Write-Warning {}
		{ Update-IgnoreList -ignoreTitle '番組B' } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.IgnoreFileSortFailed }
		Should -Invoke Unlock-File -Times 1 -Exactly
		[IO.File]::ReadAllText($script:ignoreFilePath) | Should -Be "番組A`n番組B`n番組C`n"
	}
	It '-WhatIfでは、ファイルを変更しないこと' {
		Update-IgnoreList -ignoreTitle '番組C' -WhatIf
		[IO.File]::ReadAllText($script:ignoreFilePath) | Should -Be "番組A`n番組B`n番組C`n"
	}
	It '対象外リストのファイルがなければ、何もせず例外にもならないこと' {
		Remove-Item -LiteralPath $script:ignoreFilePath -Force
		{ Update-IgnoreList -ignoreTitle '番組A' } | Should -Not -Throw
		Test-Path -LiteralPath $script:ignoreFilePath | Should -BeFalse
	}
	It 'リストにない番組名を渡しても、既存の番組を失わずに保存すること' {
		Update-IgnoreList -ignoreTitle '存在しない番組' -WarningAction SilentlyContinue
		[IO.File]::ReadAllText($script:ignoreFilePath) | Should -Be ";; sample`n番組A`n番組B`n番組C`n"
	}
	It '対象外リストを読み込めなければ、警告して元のファイルを変更しないこと(読み込めなかった空の内容で上書きして、登録済みの番組を失わないこと)' {
		Mock Start-Sleep {}
		Mock Write-Warning {}
		# 他の処理がファイルを排他的に開いていて、読み込めない状態にする
		$exclusive = [IO.File]::Open($script:ignoreFilePath, 'Open', 'ReadWrite', 'None')
		try { { Update-IgnoreList -ignoreTitle '番組B' } | Should -Not -Throw }
		finally { $exclusive.Dispose() }
		[IO.File]::ReadAllText($script:ignoreFilePath) | Should -Be "番組A`n番組B`n番組C`n"
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.IgnoreFileSortFailed }
		@(Get-ChildItem -LiteralPath $TestDrive -Filter 'ignore.conf.*.tmp').Count | Should -Be 0
	}
}

Describe 'Move-VideoFileToDestination' {
	BeforeEach {
		$script:srcDir = Join-Path $TestDrive 'src'
		$script:dstDir = Join-Path $TestDrive 'dst'
		Remove-Item -LiteralPath $script:srcDir, $script:dstDir -Recurse -Force -ErrorAction SilentlyContinue
		New-Item -ItemType Directory -Path $script:srcDir, $script:dstDir -Force | Out-Null
		$script:srcFile = Join-Path $script:srcDir '番組 第1話.mp4'
		$script:dstFile = Join-Path $script:dstDir '番組 第1話.mp4'
		Set-Content -LiteralPath $script:srcFile -Value 'new' -NoNewline
		# ffprobeが存在しない場合は字幕の有無を確認できず(null)、従来どおりの動作になる
		$script:ffprobePath = Join-Path $TestDrive 'ffprobe-not-exist'
	}

	It '移動先に、分解形式(NFD)の同名ファイルがあるときも、同名として扱うこと(Skip)' {
		$nfdName = '番組 ガイド.mp4'.Normalize([System.Text.NormalizationForm]::FormD)
		$nfcName = '番組 ガイド.mp4'.Normalize([System.Text.NormalizationForm]::FormC)
		Set-Content -LiteralPath (Join-Path $script:dstDir $nfdName) -Value 'old' -NoNewline
		$src = Join-Path $script:srcDir $nfcName
		Set-Content -LiteralPath $src -Value 'new' -NoNewline
		$result = Move-VideoFileToDestination -Path $src -DestinationDir $script:dstDir -ConflictAction 'Skip'
		$result.Result | Should -BeExactly 'Skipped'
		Test-Path -LiteralPath $src | Should -BeTrue
	}
	It '移動先のフォルダがNFDで存在するときは、そのフォルダに移動すること' {
		$nfdDir = Join-Path $TestDrive ('保存先ガ'.Normalize([System.Text.NormalizationForm]::FormD))
		New-Item -ItemType Directory -Path $nfdDir | Out-Null
		$nfcDir = Join-Path $TestDrive '保存先ガ'.Normalize([System.Text.NormalizationForm]::FormC)
		$result = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $nfcDir
		$result.Result | Should -BeExactly 'Moved'
		@(Get-ChildItem -LiteralPath $nfdDir -File).Count | Should -Be 1
	}
	It '同名ファイルがなければ、どの設定でも移動する' {
		foreach ($action in @('Overwrite', 'Skip', 'Rename')) {
			Set-Content -LiteralPath $script:srcFile -Value 'new' -NoNewline
			Remove-Item -LiteralPath $script:dstFile -Force -ErrorAction SilentlyContinue
			$r = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction $action
			$r.Result | Should -Be 'Moved'
			$r.Destination | Should -Be $script:dstFile
			Test-Path -LiteralPath $script:srcFile | Should -BeFalse
			Get-Content -LiteralPath $script:dstFile -Raw | Should -Be 'new'
		}
	}
	It 'Overwrite: 同名ファイルを上書きする' {
		Set-Content -LiteralPath $script:dstFile -Value 'old' -NoNewline
		$r = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite'
		$r.Result | Should -Be 'Overwritten'
		Get-Content -LiteralPath $script:dstFile -Raw | Should -Be 'new'
		Test-Path -LiteralPath $script:srcFile | Should -BeFalse
	}
	It '既定値と未知の値はOverwriteとして扱う' {
		Set-Content -LiteralPath $script:dstFile -Value 'old' -NoNewline
		(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir).Result | Should -Be 'Overwritten'
		Set-Content -LiteralPath $script:srcFile -Value 'new' -NoNewline
		Set-Content -LiteralPath $script:dstFile -Value 'old' -NoNewline
		(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Unknown').Result | Should -Be 'Overwritten'
	}
	It 'Skip: 移動せず、移動先も移動元も変更しない' {
		Set-Content -LiteralPath $script:dstFile -Value 'old' -NoNewline
		$r = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Skip'
		$r.Result | Should -Be 'Skipped'
		$r.Destination | Should -BeNullOrEmpty
		Get-Content -LiteralPath $script:dstFile -Raw | Should -Be 'old'
		Get-Content -LiteralPath $script:srcFile -Raw | Should -Be 'new'
	}
	It 'Rename: 既存ファイルを残し、連番を付けて移動する' {
		Set-Content -LiteralPath $script:dstFile -Value 'old' -NoNewline
		$r = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Rename'
		$r.Result | Should -Be 'Renamed'
		$r.Destination | Should -Be (Join-Path $script:dstDir '番組 第1話 (1).mp4')
		Get-Content -LiteralPath $script:dstFile -Raw | Should -Be 'old'
		Get-Content -LiteralPath $r.Destination -Raw | Should -Be 'new'
		Test-Path -LiteralPath $script:srcFile | Should -BeFalse
	}
	It 'Rename: 連番も重複している場合は次の番号を使う' {
		Set-Content -LiteralPath $script:dstFile -Value 'old' -NoNewline
		Set-Content -LiteralPath (Join-Path $script:dstDir '番組 第1話 (1).mp4') -Value 'old1' -NoNewline
		$r = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Rename'
		$r.Destination | Should -Be (Join-Path $script:dstDir '番組 第1話 (2).mp4')
		Get-Content -LiteralPath (Join-Path $script:dstDir '番組 第1話 (1).mp4') -Raw | Should -Be 'old1'
	}
	Context '字幕の有無による上書き防止' {
		BeforeEach {
			Set-Content -LiteralPath $script:dstFile -Value 'old' -NoNewline
			Mock Test-VideoFileHasSubtitle { $script:subtitleMap[$VideoPath] }
		}
		It 'Overwrite: 移動先に字幕があり、移動元に字幕がなければ上書きしない' {
			$script:subtitleMap = @{ $script:dstFile = $true ; $script:srcFile = $false }
			$r = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite'
			$r.Result | Should -Be 'SubtitleKept'
			$r.Destination | Should -BeNullOrEmpty
			Get-Content -LiteralPath $script:dstFile -Raw | Should -Be 'old'
			Get-Content -LiteralPath $script:srcFile -Raw | Should -Be 'new'
		}
		It 'Overwrite + DeleteSubtitleLess: 移動先に字幕があり移動元になければ移動元を削除する' {
			$script:subtitleMap = @{ $script:dstFile = $true ; $script:srcFile = $false }
			$r = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite' -DeleteSubtitleLess
			$r.Result | Should -Be 'SubtitleDiscarded'
			$r.Destination | Should -BeNullOrEmpty
			Get-Content -LiteralPath $script:dstFile -Raw | Should -Be 'old'
			Test-Path -LiteralPath $script:srcFile | Should -BeFalse
		}
		It 'Overwrite + DeleteSubtitleLess: 移動元に字幕があれば削除せず上書きする' {
			$script:subtitleMap = @{ $script:dstFile = $false ; $script:srcFile = $true }
			$r = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite' -DeleteSubtitleLess
			$r.Result | Should -Be 'Overwritten'
			Get-Content -LiteralPath $script:dstFile -Raw | Should -Be 'new'
		}
		It 'Overwrite: 移動先と移動元の両方に字幕があれば上書きする' {
			$script:subtitleMap = @{ $script:dstFile = $true ; $script:srcFile = $true }
			(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite').Result | Should -Be 'Overwritten'
			Get-Content -LiteralPath $script:dstFile -Raw | Should -Be 'new'
		}
		It 'Overwrite: 移動先に字幕がなく、移動元に字幕があれば上書きする' {
			$script:subtitleMap = @{ $script:dstFile = $false ; $script:srcFile = $true }
			(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite').Result | Should -Be 'Overwritten'
		}
		It 'Overwrite: 両方とも字幕がなければ上書きする' {
			$script:subtitleMap = @{ $script:dstFile = $false ; $script:srcFile = $false }
			(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite').Result | Should -Be 'Overwritten'
		}
		It 'Overwrite: 字幕の有無を確認できない(ffprobeが使えないなど)場合は従来どおり上書きする' {
			$script:subtitleMap = @{ $script:dstFile = $null ; $script:srcFile = $null }
			(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite').Result | Should -Be 'Overwritten'
			Set-Content -LiteralPath $script:srcFile -Value 'new' -NoNewline
			Set-Content -LiteralPath $script:dstFile -Value 'old' -NoNewline
			$script:subtitleMap = @{ $script:dstFile = $true ; $script:srcFile = $null }
			(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite').Result | Should -Be 'Overwritten'
		}
		It 'Rename: 既存ファイルは上書きされないため、字幕の確認をせず別名で移動する' {
			$script:subtitleMap = @{ $script:dstFile = $true ; $script:srcFile = $false }
			(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Rename').Result | Should -Be 'Renamed'
			Should -Invoke Test-VideoFileHasSubtitle -Times 0 -Exactly
		}
		It '同名ファイルがなければ字幕の確認をせず移動する' {
			Remove-Item -LiteralPath $script:dstFile -Force
			$script:subtitleMap = @{}
			(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite').Result | Should -Be 'Moved'
			Should -Invoke Test-VideoFileHasSubtitle -Times 0 -Exactly
		}
	}
	It 'ファイル名に[ ]などを含んでも移動できる' {
		$src = Join-Path $script:srcDir '大奥[有功] 第1話.mp4'
		Set-Content -LiteralPath $src -Value 'x' -NoNewline
		$r = Move-VideoFileToDestination -Path $src -DestinationDir $script:dstDir -ConflictAction 'Skip'
		$r.Result | Should -Be 'Moved'
		Test-Path -LiteralPath (Join-Path $script:dstDir '大奥[有功] 第1話.mp4') | Should -BeTrue
	}
	It '移動元がなければ例外にする(呼び出し側で警告)' {
		{ Move-VideoFileToDestination -Path (Join-Path $script:srcDir 'none.mp4') -DestinationDir $script:dstDir } | Should -Throw
	}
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

	It 'Get-YtdlCommonArgument: <Kind>では、既定の探索先と、bin直下のyt-dlp-pluginsの2つを--plugin-dirsで渡すこと' -ForEach @(@{ Kind = 'yt-dlp' }, @{ Kind = 'yt-dlp-nightly' }) {
		$script:preferredYoutubedl = $Kind
		$ytdlArgs = @(Get-YtdlCommonArgument -BaseArgs '' -SaveDir 'home:/save' -TempDir 'temp:/work')
		$ytdlArgs | Should -Contain '--plugin-dirs default'
		$ytdlArgs | Should -Contain ('--plugin-dirs "{0}"' -f $script:pluginDir)
		@($ytdlArgs | Where-Object { $_ -like '--plugin-dirs*' }).Count | Should -Be 2
	}
	It 'Get-YtdlCommonArgument: ytdl-patchedでは、--plugin-dirsを渡さないこと' {
		$script:preferredYoutubedl = 'ytdl-patched'
		$ytdlArgs = @(Get-YtdlCommonArgument -BaseArgs '' -SaveDir 'home:/save' -TempDir 'temp:/work')
		@($ytdlArgs | Where-Object { $_ -like '*--plugin-dirs*' }).Count | Should -Be 0
		@($ytdlArgs | Where-Object { $null -eq $_ }).Count | Should -Be 0
	}
	It 'Get-VideoSubtitleStatus: <Kind>では、字幕の有無を調べるときも、2つの--plugin-dirsを渡すこと' -Skip:$IsWindows -ForEach @(@{ Kind = 'yt-dlp' }, @{ Kind = 'yt-dlp-nightly' }) {
		$script:preferredYoutubedl = $Kind
		$passed = Get-SubtitleCheckArgument
		$index = [Array]::IndexOf($passed, $script:pluginDir)
		$index | Should -BeGreaterThan 0
		$passed[$index - 1] | Should -Be '--plugin-dirs'
		(($passed -join "`n") -match "--plugin-dirs`ndefault") | Should -BeTrue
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

Describe 'Get-Setting' {
	BeforeAll {
		$script:gsSavedConfDir = $script:confDir
		$script:gsConfDir = Join-Path $TestDrive 'gsconf'
		New-Item -ItemType Directory -Path $script:gsConfDir -Force | Out-Null
		@('$script:gsTestLoopCycle = 3600', '$script:gsTestFormat = ''mp4''') | Set-Content -LiteralPath (Join-Path $script:gsConfDir 'system_setting.ps1') -Encoding UTF8
		@('$script:gsTestLoopCycle = 7200', '$gsTestNasAddress = ''192.168.1.10''', '$script:gsTestPrivateNote = ''secret''') | Set-Content -LiteralPath (Join-Path $script:gsConfDir 'user_setting.ps1') -Encoding UTF8
		# 設定ファイルを読み込んだあとの状態(変数が定義されている状態)にする
		$script:gsTestLoopCycle = 7200
		$script:gsTestFormat = 'mp4'
		$script:gsTestNasAddress = '192.168.1.10'
		$script:gsTestPrivateNote = 'secret'
		$script:confDir = $script:gsConfDir
	}
	AfterAll {
		$script:confDir = $script:gsSavedConfDir
		Remove-Variable -Name gsTestLoopCycle, gsTestFormat, gsTestNasAddress, gsTestPrivateNote, gsConfDir, gsSavedConfDir -Scope Script -ErrorAction SilentlyContinue
	}
	It 'system_setting.ps1の設定項目を、user_setting.ps1で変更したあとの値で返すこと' {
		$settings = @(Get-Setting)
		@($settings.Where({ $_.Key -eq 'gsTestLoopCycle' })).Count | Should -Be 1
		$settings.Where({ $_.Key -eq 'gsTestLoopCycle' })[0].Value | Should -Be 7200
		$settings.Where({ $_.Key -eq 'gsTestFormat' })[0].Value | Should -Be 'mp4'
	}
	It 'user_setting.ps1に書かれた、設定項目以外の変数(利用者が独自に定義した変数)は、含めないこと' {
		# * ここで返した項目は、統計情報として送信される。利用者が独自に定義した変数には、何が入っているか分からない
		$settings = @(Get-Setting)
		$settings.Key | Should -Not -Contain 'gsTestNasAddress'
		$settings.Key | Should -Not -Contain 'gsTestPrivateNote'
	}
}

Describe 'Get-StatisticsEventParam' {
	BeforeAll {
		$script:sepNames = @('clientSettings', 'proxyUrl', 'guiRemoteHost', 'ytdlOption', 'ytdlHttpHeader', 'loopCycle', 'videoContainerFormat', 'downloadBaseDir', 'myPlatformUID', 'ffmpegDecodeOption', 'guiRefreshIntervalMs', 'multithreadNum', 'rateLimit', 'windowShowStyle', 'simplifiedValidation', 'preferredYoutubedl')
		$script:sepSaved = @{}
		foreach ($n in $script:sepNames) {
			$script:sepSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
	}
	AfterAll {
		foreach ($n in $script:sepSaved.Keys) {
			if (($script:sepSaved[$n] -is [String]) -and ($script:sepSaved[$n] -eq '__unset__')) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:sepSaved[$n] }
		}
	}
	BeforeEach {
		$script:proxyUrl = 'http://user:secret-proxy@proxy.example.com:8080'
		$script:guiRemoteHost = 'secret-pc.example.ts.net'
		$script:ytdlOption = '--username me --password secret-option'
		$script:ytdlHttpHeader = 'Cookie: session=secret-header'
		$script:loopCycle = 3600
		$script:videoContainerFormat = 'mp4'
		$script:downloadBaseDir = '/home/secret-user/TVer'
		$script:myPlatformUID = 'secret-uid'
		$script:ffmpegDecodeOption = '-vaapi_device /dev/dri/secret-device'
		$script:guiRefreshIntervalMs = 10
		$script:multithreadNum = 10
		$script:rateLimit = 0
		$script:windowShowStyle = 'Minimized'
		$script:simplifiedValidation = $true
		$script:preferredYoutubedl = 'yt-dlp' + ('x' * 200)
		# Get-Settingと同じ形(名前と値の組の並び)にする
		$settings = [Ordered]@{}
		foreach ($n in 'downloadBaseDir', 'ffmpegDecodeOption', 'guiRefreshIntervalMs', 'guiRemoteHost', 'loopCycle', 'multithreadNum', 'myPlatformUID', 'preferredYoutubedl', 'proxyUrl', 'rateLimit', 'simplifiedValidation', 'videoContainerFormat', 'windowShowStyle', 'ytdlHttpHeader', 'ytdlOption') { $settings[$n] = (Get-Variable -Name $n -Scope Script).Value }
		$script:clientSettings = @($settings.GetEnumerator())
	}
	It 'プロキシのURL、youtube-dlの追加オプション・HTTPヘッダ(認証情報を書ける自由記述の設定)は、送信する内容に含めないこと' {
		$eventParams = Get-StatisticsEventParam
		$eventParams.Keys | Should -Not -Contain 'proxyUrl'
		$eventParams.Keys | Should -Not -Contain 'ytdlOption'
		$eventParams.Keys | Should -Not -Contain 'ytdlHttpHeader'
		(@($eventParams.Values) -join ' ') | Should -Not -Match 'secret'
	}
	It 'ディレクトリやTVerのIDなど、これまでも送信していない設定は、引き続き含めないこと' {
		$eventParams = Get-StatisticsEventParam
		$eventParams.Keys | Should -Not -Contain 'downloadBaseDir'
		$eventParams.Keys | Should -Not -Contain 'myPlatformUID'
	}
	It 'ffmpegのデコードオプション(自由に記述できる設定)は、送信する内容に含めないこと' {
		$eventParams = Get-StatisticsEventParam
		$eventParams.Keys | Should -Not -Contain 'ffmpegDecodeOption'
		(@($eventParams.Values) -join ' ') | Should -Not -Match 'secret'
	}
	It '数値の調整項目(ループの間隔、スレッド数、GUIの更新間隔、帯域制限)と、ウィンドウの表示方法は、送信する内容に含めないこと' {
		# * Googleアナリティクスに送れる設定値は、1イベントあたり25項目まで。機能の利用状況が分かる項目(オン・オフや選択肢)を優先する
		$eventParams = Get-StatisticsEventParam
		foreach ($name in 'loopCycle', 'multithreadNum', 'guiRefreshIntervalMs', 'rateLimit', 'windowShowStyle') { $eventParams.Keys | Should -Not -Contain $name }
	}
	It 'それ以外の設定は、現在の値を文字列にして含めること' {
		$eventParams = Get-StatisticsEventParam
		$eventParams['simplifiedValidation'] | Should -Be 'True'
		$eventParams['videoContainerFormat'] | Should -Be 'mp4'
		@($eventParams.Keys | Sort-Object) | Should -Be @('preferredYoutubedl', 'simplifiedValidation', 'videoContainerFormat')
	}
	It '値は、先頭の99文字までにすること' {
		$eventParams = Get-StatisticsEventParam
		$eventParams['preferredYoutubedl'].Length | Should -Be 99
		$eventParams['preferredYoutubedl'] | Should -Be $script:preferredYoutubedl.Substring(0, 99)
	}
	It 'system_setting.ps1の設定項目から送信する設定値が、Googleアナリティクスの上限(1イベントあたり25項目)を超えないこと(設定項目を追加したときの、対応もれの検出)' {
		# * 上限を超えた分は、Googleアナリティクスに記録されない
		#   設定項目を追加して、このテストが失敗したときは、Get-StatisticsEventParamの送信しない項目($excludePattern)を見直す
		$script:clientSettings = @(Get-Setting)
		$eventParams = Get-StatisticsEventParam
		$eventParams.Count | Should -BeGreaterThan 0
		$eventParams.Count | Should -BeLessOrEqual 25 -Because ('送信する項目は、{0}' -f (@($eventParams.Keys | Sort-Object) -join ', '))
	}
	It 'system_setting.ps1の設定項目から送信する設定値の名前が、Googleアナリティクスの上限(40文字)を超えないこと' {
		$script:clientSettings = @(Get-Setting)
		$eventParams = Get-StatisticsEventParam
		@($eventParams.Keys.Where({ $_.Length -gt 40 })) | Should -Be @()
	}
}

Describe 'Test-GuiScriptPath' {
	It 'GUIのスクリプト(ファイル名がgui_で始まるもの)なら、$trueを返すこと' {
		Test-GuiScriptPath -ScriptPath '/opt/TVerRec/src/gui/gui_main.ps1' | Should -BeTrue
		Test-GuiScriptPath -ScriptPath 'C:\TVerRec\src\gui\gui_main.ps1' | Should -BeTrue
	}
	It 'GUI以外のスクリプトなら、$falseを返すこと' {
		Test-GuiScriptPath -ScriptPath '/opt/TVerRec/src/download_bulk.ps1' | Should -BeFalse
		Test-GuiScriptPath -ScriptPath 'C:\TVerRec\src\loop.ps1' | Should -BeFalse
	}
	It 'フォルダ名やユーザー名に「gui」が含まれていても、GUI以外のスクリプトなら、$falseを返すこと' {
		# * ここで$trueになると、起動時のロゴの表示と、youtube-dl・ffmpeg・PowerShellなどの確認が、すべて行われなくなる
		$paths = @(
			'/home/guido/TVerRec/src/download_bulk.ps1',
			'C:\Users\Miguel\TVerRec\src\loop.ps1',
			'/Volumes/gui_tools/TVerRec/src/validate_video.ps1',
			'D:\Apps\TVerRec-gui\src\move_video.ps1',
			'/opt/TVerRec/src/gui/../delete_trash.ps1'
		)
		foreach ($path in $paths) { Test-GuiScriptPath -ScriptPath $path | Should -BeFalse -Because $path }
	}
	It 'パスが空や$nullでも、例外にならず、$falseを返すこと' {
		Test-GuiScriptPath -ScriptPath '' | Should -BeFalse
		Test-GuiScriptPath -ScriptPath $null | Should -BeFalse
	}
}

Describe 'Test-WorkDirOverlap' {
	BeforeAll {
		$script:root = Join-Path ([IO.Path]::GetTempPath()) 'TVerRecOverlapTest'
		$script:base = Join-Path $script:root 'Video'
	}
	It '同じフォルダならtrue' {
		Test-WorkDirOverlap -BaseDir $script:base -WorkDir $script:base | Should -BeTrue
	}
	It '末尾の区切り文字の有無が違っても同じフォルダならtrue' {
		Test-WorkDirOverlap -BaseDir ($script:base + [IO.Path]::DirectorySeparatorChar) -WorkDir $script:base | Should -BeTrue
	}
	It '..を含む表記でも同じフォルダならtrue' {
		$indirect = Join-Path (Join-Path $script:base 'sub') '..'
		Test-WorkDirOverlap -BaseDir $script:base -WorkDir $indirect | Should -BeTrue
	}
	It '作業ディレクトリがダウンロード先を含むフォルダならtrue' {
		Test-WorkDirOverlap -BaseDir $script:base -WorkDir $script:root | Should -BeTrue
	}
	It '作業ディレクトリがダウンロード先の配下ならfalse' {
		Test-WorkDirOverlap -BaseDir $script:base -WorkDir (Join-Path $script:base 'work') | Should -BeFalse
	}
	It '別フォルダならfalse' {
		Test-WorkDirOverlap -BaseDir $script:base -WorkDir (Join-Path $script:root 'Work') | Should -BeFalse
	}
	It '名前の先頭が同じだけの別フォルダならfalse' {
		Test-WorkDirOverlap -BaseDir (Join-Path $script:root 'Video2') -WorkDir (Join-Path $script:root 'Video') | Should -BeFalse
	}
	It 'WindowsとmacOSでは大文字小文字を区別しない' -Skip:(-not ($IsWindows -or $IsMacOS)) {
		Test-WorkDirOverlap -BaseDir $script:base -WorkDir $script:base.ToUpper() | Should -BeTrue
	}
	It 'Linuxでは大文字小文字を区別する' -Skip:($IsWindows -or $IsMacOS) {
		Test-WorkDirOverlap -BaseDir $script:base -WorkDir $script:base.ToUpper() | Should -BeFalse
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
}

Describe 'Group-DirectoryPathByLeaf' {
	It '名前の濁点などの形式(NFC・NFD)が違っても、同じ合成形式(NFC)のキーにし、パスは元の形式のまま返すこと' {
		$nfd = '/lib/がぎ番組'.Normalize([Text.NormalizationForm]::FormD)
		$r = Group-DirectoryPathByLeaf -Path @($nfd)
		$r.ContainsKey('がぎ番組'.Normalize([Text.NormalizationForm]::FormC)) | Should -BeTrue
		[String]::Equals(@($r.Values)[0][0], $nfd, [StringComparison]::Ordinal) | Should -BeTrue
	}
	It '同じフォルダ名のパスをすべて保持する' {
		$r = Group-DirectoryPathByLeaf -Path @('/lib/ドラマ/地獄先生', '/lib/アニメ/地獄先生', '/lib/ドラマ/別番組')
		@($r['地獄先生']).Count | Should -Be 2
		$r['地獄先生'] | Should -Contain '/lib/ドラマ/地獄先生'
		$r['地獄先生'] | Should -Contain '/lib/アニメ/地獄先生'
		@($r['別番組']).Count | Should -Be 1
	}
	It '同じパスの重複や末尾の区切り文字の違いは1つにまとめる' {
		$r = Group-DirectoryPathByLeaf -Path @('/lib/番組', '/lib/番組/', '/LIB/番組')
		@($r['番組']).Count | Should -Be 1
	}
	It 'キーの大文字小文字は区別しない' {
		$r = Group-DirectoryPathByLeaf -Path @('/lib/Show')
		$r.ContainsKey('show') | Should -BeTrue
	}
	It '空文字・$null・空配列でも例外にならず空を返す' {
		(Group-DirectoryPathByLeaf -Path @()).Count | Should -Be 0
		(Group-DirectoryPathByLeaf -Path @('', $null)).Count | Should -Be 0
		(Group-DirectoryPathByLeaf -Path $null).Count | Should -Be 0
	}
}

Describe 'Get-PowerShellUpdateCommand' {
	It 'Windowsでは、wingetがあれば、そのコマンドを返す' {
		Mock Get-Command { [PSCustomObject]@{ Name = 'winget' } } -ParameterFilter { $Name -eq 'winget' }
		Get-PowerShellUpdateCommand -Platform 'Windows' | Should -Be 'winget upgrade --id Microsoft.PowerShell'
	}
	It 'Windowsで、wingetがなければ空文字を返す' {
		Mock Get-Command { } -ParameterFilter { $Name -eq 'winget' }
		Get-PowerShellUpdateCommand -Platform 'Windows' | Should -Be ''
	}
	It 'macOSで、「<pwshHome>」(caskの記録: <cask>)なら「<expected>」を返す' -ForEach @(
		@{ pwshHome = '/opt/homebrew/Cellar/powershell/7.7.0/libexec'; cask = $false; expected = 'brew upgrade powershell' }
		@{ pwshHome = '/usr/local/microsoft/powershell/7'; cask = $true; expected = 'brew upgrade powershell' }
		@{ pwshHome = '/usr/local/microsoft/powershell/7'; cask = $false; expected = '' }
	) {
		Mock Test-Path { $cask } -ParameterFilter { $LiteralPath -like '*/Caskroom/powershell' }
		Get-PowerShellUpdateCommand -Platform 'macOS' -PwshHome $pwshHome | Should -Be $expected
	}
	It 'Linuxで、配布元の登録が<repo>、パッケージが「<owner>」なら「<expected>」を返す' -ForEach @(
		@{ repo = $true; owner = 'powershell: /opt/microsoft/powershell/7/pwsh'; expected = 'sudo apt update && sudo apt install --only-upgrade powershell' }
		@{ repo = $false; owner = 'powershell: /opt/microsoft/powershell/7/pwsh'; expected = '' }
		@{ repo = $true; owner = ''; expected = '' }
	) {
		function dpkg-query { $owner }
		Mock Get-ChildItem { if ($repo) { 'microsoft-prod.list' } } -ParameterFilter { $Path -like '/etc/apt/*' }
		Get-PowerShellUpdateCommand -Platform 'Linux' -PwshHome '/opt/microsoft/powershell/7' | Should -Be $expected
	}
}

Describe 'Invoke-PowerShellUpdateCheck' {
	BeforeEach {
		$script:saveLogDir = if (Test-Path Variable:Script:logDir) { $script:logDir } else { $null }
		$script:saveDisable = if (Test-Path Variable:Script:disableCheckPowerShellUpdate) { $script:disableCheckPowerShellUpdate } else { $null }
		$script:logDir = Join-Path $TestDrive ('log{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:logDir | Out-Null
		$script:cacheFile = Join-Path $script:logDir 'powershell_update_check.txt'
		$script:disableCheckPowerShellUpdate = $false
		$script:timeoutSec = 5
		$script:restCalls = 0
		$script:restVersion = 'v99.0.0'
		Mock Invoke-RestMethod { $script:restCalls++ ; [PSCustomObject]@{ tag_name = $script:restVersion } }
	}
	AfterEach {
		$script:logDir = $script:saveLogDir
		$script:disableCheckPowerShellUpdate = $script:saveDisable
	}
	It '新しいバージョンがあれば案内を表示し、結果をキャッシュする' {
		$out = Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-String
		$out | Should -Match '99\.0\.0'
		$script:restCalls | Should -Be 1
		(Get-Content -LiteralPath $script:cacheFile)[1] | Should -Be '99.0.0'
	}
	It '更新のコマンドが分かるときは、それを表示する' {
		Mock Get-PowerShellUpdateCommand { 'brew upgrade powershell' }
		$out = Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-String -Width 500
		$out | Should -Match 'brew upgrade powershell'
		$out | Should -Not -Match 'github\.com/dongaba/TVerRec/wiki'
	}
	It '更新のコマンドが分からないときは、入れ方のページのURLを表示する' {
		Mock Get-PowerShellUpdateCommand { '' }
		$out = Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-String -Width 500
		$out | Should -Match 'github\.com/dongaba/TVerRec/wiki/PowerShell'
	}
	It '同じか古いバージョンなら案内を表示しない' {
		$script:restVersion = 'v1.0.0'
		$out = Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-String
		$out | Should -Not -Match 'PowerShell'
	}
	It '24時間以内ならGitHubに問い合わせずキャッシュで判定する' {
		Set-Content -LiteralPath $script:cacheFile -Value @([DateTime]::UtcNow.AddHours(-1).ToString('o'), '99.0.0')
		$out = Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-String
		$script:restCalls | Should -Be 0
		$out | Should -Match '99\.0\.0'
	}
	It '24時間を超えていたら再度問い合わせる' {
		Set-Content -LiteralPath $script:cacheFile -Value @([DateTime]::UtcNow.AddHours(-25).ToString('o'), '1.0.0')
		Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-Null
		$script:restCalls | Should -Be 1
	}
	It '無効化設定なら何もしない' {
		$script:disableCheckPowerShellUpdate = $true
		Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-Null
		$script:restCalls | Should -Be 0
	}
	It '取得に失敗しても例外にならず何も表示しない' {
		Mock Invoke-RestMethod { throw 'network error' }
		{ Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-Null } | Should -Not -Throw
	}
	It '壊れたキャッシュや想定外のバージョン文字列でも例外にならない' {
		Set-Content -LiteralPath $script:cacheFile -Value @('not-a-date', 'x.y.z')
		$script:restVersion = 'nightly'
		{ Invoke-PowerShellUpdateCheck 3>&1 6>&1 | Out-Null } | Should -Not -Throw
	}
}

Describe '字幕の有無の記録と再ダウンロード(#312)' {
	BeforeAll {
		$script:subSaved = @{}
		foreach ($n in 'redownloadWhenSubtitleAdded', 'embedSubtitle', 'videoContainerFormat', 'ytdlPath', 'histFilePath', 'histLockFilePath', 'histHasSubtitleColumn', 'proxyUrl', 'ytdlRandomIp') {
			$script:subSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		$script:subDir = Join-Path ([IO.Path]::GetTempPath()) ('TVerRecSub{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:subDir | Out-Null
	}
	AfterAll {
		foreach ($n in $script:subSaved.Keys) {
			if ('__unset__' -eq $script:subSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:subSaved[$n] }
		}
		Remove-Item -LiteralPath $script:subDir -Recurse -Force -ErrorAction SilentlyContinue
		Remove-Item Env:FAKE_YTDL_OUT, Env:FAKE_YTDL_EXIT -ErrorAction SilentlyContinue
	}
	BeforeEach {
		$script:redownloadWhenSubtitleAdded = $true
		$script:embedSubtitle = $true
		$script:videoContainerFormat = 'mp4'
		$script:histHasSubtitleColumn = $false
		$script:proxyUrl = ''
		$script:ytdlRandomIp = $false
	}

	Context 'Test-SubtitleTrackingEnabled' {
		It '設定が有効・字幕埋め込み有効・mp4なら有効' { Test-SubtitleTrackingEnabled | Should -BeTrue }
		It '設定が無効なら無効' { $script:redownloadWhenSubtitleAdded = $false ; Test-SubtitleTrackingEnabled | Should -BeFalse }
		It '字幕を埋め込まない設定なら無効' { $script:embedSubtitle = $false ; Test-SubtitleTrackingEnabled | Should -BeFalse }
		It 'mp4以外なら無効' { $script:videoContainerFormat = 'ts' ; Test-SubtitleTrackingEnabled | Should -BeFalse }
	}

	Context 'Get-VideoSubtitleStatus' -Skip:$IsWindows {
		BeforeAll {
			$script:ytdlPath = Join-Path $script:subDir 'yt-dlp'
			Set-Content -LiteralPath $script:ytdlPath -Value "#!/bin/sh`nprintf '%s' `"`$FAKE_YTDL_OUT`"`nexit `${FAKE_YTDL_EXIT:-0}`n"
			chmod +x $script:ytdlPath
		}
		It '字幕のJSONが返れば1' {
			$env:FAKE_YTDL_OUT = '{"ja": [{"url": "https://example.com/a.vtt", "ext": "vtt"}]}' ; $env:FAKE_YTDL_EXIT = '0'
			Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Should -Be '1'
		}
		It 'NAが返れば0' {
			$env:FAKE_YTDL_OUT = 'NA' ; $env:FAKE_YTDL_EXIT = '0'
			Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Should -Be '0'
		}
		It '空のJSONオブジェクトなら0' {
			$env:FAKE_YTDL_OUT = '{}' ; $env:FAKE_YTDL_EXIT = '0'
			Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Should -Be '0'
		}
		It 'yt-dlpが失敗した場合は不明(空文字)' {
			$env:FAKE_YTDL_OUT = '' ; $env:FAKE_YTDL_EXIT = '1'
			Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Should -Be ''
		}
		It '想定外の出力は不明(空文字)' {
			$env:FAKE_YTDL_OUT = 'unexpected output' ; $env:FAKE_YTDL_EXIT = '0'
			Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Should -Be ''
		}
		It '出力がない場合は不明(空文字)' {
			$env:FAKE_YTDL_OUT = '' ; $env:FAKE_YTDL_EXIT = '0'
			Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Should -Be ''
		}
	}

	Context '履歴ファイルの列追加' {
		BeforeEach {
			$script:histFilePath = Join-Path $script:subDir ('history{0}.csv' -f [Guid]::NewGuid().ToString('N'))
			$script:histLockFilePath = Join-Path $script:subDir 'history.lock'
			Mock Wait-FileLock {}
			Mock Unlock-File {}
			$header = '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated"'
			@($header, '"https://tver.jp/episodes/ep1","","tag/drama","番組A","","第1話","局","2026年01月01日放送","2026-01-01 00:00:00","d","a.mp4","a/a.mp4","1"') | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
		}
		It '列がなければTest-HistorySubtitleColumnは$false' { Test-HistorySubtitleColumn | Should -BeFalse }
		It 'Add-HistorySubtitleColumn: 列を追加し、既存の行の値は変えず、空の列を持たせる' {
			Add-HistorySubtitleColumn | Should -Be 'Added'
			Test-HistorySubtitleColumn | Should -BeTrue
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].series | Should -Be '番組A'
			$rows[0].videoValidated | Should -Be '1'
			$rows[0].subtitle | Should -Be ''
			Test-Path ('{0}.bak' -f $script:histFilePath) | Should -BeTrue
		}
		It 'Add-HistorySubtitleColumn: すでに列があれば何もしない(冪等)' {
			Add-HistorySubtitleColumn | Out-Null
			$before = Get-Content -LiteralPath $script:histFilePath -Raw
			$script:histHasSubtitleColumn = $false
			Add-HistorySubtitleColumn | Should -Be 'Exists'
			Get-Content -LiteralPath $script:histFilePath -Raw | Should -Be $before
		}
		It 'Add-HistorySubtitleColumn: ヘッダーだけの履歴にも列を追加できる' {
			(Get-Content -LiteralPath $script:histFilePath -TotalCount 1) | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
			Add-HistorySubtitleColumn | Should -Be 'Added'
			Test-HistorySubtitleColumn | Should -BeTrue
			(Get-Content -LiteralPath $script:histFilePath -TotalCount 1) | Should -Match '"subtitle"$'
		}
		It 'Add-HistorySubtitleColumn: 追加後は新しい形式のレコードを追記できる' {
			Add-HistorySubtitleColumn | Out-Null
			$videoInfo = [PSCustomObject]@{ episodePageURL = 'https://tver.jp/episodes/ep2' ; seriesPageURL = '' ; keyword = 'k' ; seriesName = 's' ; seasonName = '' ; episodeName = 'e' ; mediaName = 'm' ; broadcastDate = 'b' ; fileDir = 'd' ; fileName = 'f.mp4' ; fileRelPath = 'd/f.mp4' ; validated = '0' ; subtitle = '1' }
			$record = Format-HistoryRecord $videoInfo
			$record.subtitle | Should -Be '1'
			{ $record | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8 -Append } | Should -Not -Throw
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 2
		}
		It 'Format-HistoryRecord: 字幕の再確認の設定にかかわらず、常にsubtitle列を持つ(videoInfoにsubtitleがなければ空)' {
			$videoInfo = [PSCustomObject]@{ episodePageURL = 'u' ; seriesPageURL = '' ; keyword = 'k' ; seriesName = 's' ; seasonName = '' ; episodeName = 'e' ; mediaName = 'm' ; broadcastDate = 'b' ; fileDir = 'd' ; fileName = 'f.mp4' ; fileRelPath = 'd/f.mp4' ; validated = '0' }
			$script:redownloadWhenSubtitleAdded = $false
			(Format-HistoryRecord $videoInfo).PSObject.Properties['subtitle'] | Should -Not -BeNullOrEmpty
			(Format-HistoryRecord $videoInfo).subtitle | Should -Be ''
			$script:redownloadWhenSubtitleAdded = $true
			(Format-HistoryRecord $videoInfo).subtitle | Should -Be ''
		}
		It 'Format-HistoryRecord: レコードの列の並びは履歴ファイルの列の並びと一致する' {
			$videoInfo = [PSCustomObject]@{ episodePageURL = 'u' ; seriesPageURL = '' ; keyword = 'k' ; seriesName = 's' ; seasonName = '' ; episodeName = 'e' ; mediaName = 'm' ; broadcastDate = 'b' ; fileDir = 'd' ; fileName = 'f.mp4' ; fileRelPath = 'd/f.mp4' ; validated = '0' }
			$sampleHeader = (Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/sample/history.sample.csv') -TotalCount 1) -replace '"', ''
			(Format-HistoryRecord $videoInfo).PSObject.Properties.Name -join ',' | Should -Be $sampleHeader
		}
	}

	Context '字幕の再確認の対象を「ダウンロード済み」から除く' {
		BeforeAll {
			$script:subHists = @(
				[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_has' ; subtitle = '1' },
				[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_none' ; subtitle = '0' },
				[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_unknown' ; subtitle = '' }
			)
		}
		It 'Remove-SubtitleRecheckTarget: 有効なら字幕なし(0)の行だけ除く' {
			$r = @(Remove-SubtitleRecheckTarget $script:subHists)
			$r.Count | Should -Be 2
			$r.videoPage | Should -Not -Contain 'https://tver.jp/episodes/ep_none'
		}
		It 'Remove-SubtitleRecheckTarget: 字幕の追加で再ダウンロード済み(2)の行は除かない(再確認の対象にしない)' {
			$hists = @($script:subHists) + @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_redownloaded' ; subtitle = '2' })
			$r = @(Remove-SubtitleRecheckTarget $hists)
			$r.Count | Should -Be 3
			$r.videoPage | Should -Contain 'https://tver.jp/episodes/ep_redownloaded'
		}
		It 'Remove-SubtitleRecheckTarget: 無効なら何も除かない' {
			$script:redownloadWhenSubtitleAdded = $false
			@(Remove-SubtitleRecheckTarget $script:subHists).Count | Should -Be 3
		}
		It 'Remove-SubtitleRecheckTarget: subtitle列がない履歴は何も除かない' {
			$old = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_old' })
			@(Remove-SubtitleRecheckTarget $old).Count | Should -Be 1
		}
		It 'Invoke-HistoryMatchCheck: 字幕なしの番組は未ダウンロードとして返し、字幕あり・不明は除外する' {
			Mock Get-LatestHistory { $script:subHists }
			$videoLinks, $processedCount = Invoke-HistoryMatchCheck @('ep_has', 'ep_none', 'ep_unknown', 'ep_new')
			@($videoLinks) | Should -Contain 'ep_none'
			@($videoLinks) | Should -Contain 'ep_new'
			@($videoLinks) | Should -Not -Contain 'ep_has'
			@($videoLinks) | Should -Not -Contain 'ep_unknown'
			$processedCount | Should -Be 2
		}
		It 'Invoke-HistoryMatchCheck: 設定が無効なら従来どおり履歴にある番組はすべて除外する' {
			$script:redownloadWhenSubtitleAdded = $false
			Mock Get-LatestHistory { $script:subHists }
			$videoLinks, $processedCount = Invoke-HistoryMatchCheck @('ep_has', 'ep_none', 'ep_unknown', 'ep_new')
			@($videoLinks) | Should -Be @('ep_new')
			$processedCount | Should -Be 3
		}
	}
}

Describe 'Invoke-VideoDownloadの字幕の分岐(#312)' {
	BeforeAll {
		$script:vdSaved = @{}
		foreach ($n in 'redownloadWhenSubtitleAdded', 'downloadWhenEpisodeIdChanged', 'embedSubtitle', 'videoContainerFormat', 'histFilePath', 'histLockFilePath', 'histHasSubtitleColumn', 'downloadBaseDir', 'sortVideoBySeries', 'sortVideoByMedia') {
			$script:vdSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		$script:vdDir = Join-Path ([IO.Path]::GetTempPath()) ('TVerRecVd{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:vdDir | Out-Null
		# Get-VideoInfoとShow-VideoInfoはtver_functions.ps1にあり、このテストでは読み込まないため、Mockできるようにスタブを用意する
		if (-not (Get-Command Get-VideoInfo -ErrorAction Ignore)) { function script:Get-VideoInfo { Param ($episodeID) } }
		if (-not (Get-Command Show-VideoInfo -ErrorAction Ignore)) { function script:Show-VideoInfo { Param ($videoInfo) } }
		function script:New-TestVideoInfo {
			Param ([String]$Id)
			[PSCustomObject]@{ episodeID = $Id ; episodePageURL = "https://tver.jp/episodes/$Id" ; seriesPageURL = 'https://tver.jp/series/sr1' ; seriesName = 'テスト番組' ; seasonName = '' ; episodeName = '第1話' ; episodeNum = '1' ; mediaName = 'テスト局' ; broadcastDate = '2026年01月01日放送' ; isSubtitle = $null }
		}
		$script:histHeader = '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated","subtitle"'
	}
	AfterAll {
		foreach ($n in $script:vdSaved.Keys) {
			if ('__unset__' -eq $script:vdSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:vdSaved[$n] }
		}
		Remove-Item -LiteralPath $script:vdDir -Recurse -Force -ErrorAction SilentlyContinue
	}
	BeforeEach {
		$script:redownloadWhenSubtitleAdded = $true
		$script:downloadWhenEpisodeIdChanged = $true
		$script:embedSubtitle = $true
		$script:videoContainerFormat = 'mp4'
		$script:histHasSubtitleColumn = $false
		$script:sortVideoBySeries = $true
		$script:sortVideoByMedia = $false
		$script:downloadBaseDir = Join-Path $script:vdDir 'dl'
		$script:histFilePath = Join-Path $script:vdDir ('history{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:histLockFilePath = Join-Path $script:vdDir 'history.lock'
		$script:videoInfoToReturn = New-TestVideoInfo 'ep00000001'
		$script:ytdlCalls = 0
		$script:subtitleStatusToReturn = '1'
		$script:subtitleProbeCalls = 0
		$tmp = New-TestVideoInfo 'ep00000001'
		Format-VideoFileInfo $tmp
		$script:expectedRelPath = $tmp.fileRelPath
		Set-Content -LiteralPath $script:histFilePath -Value $script:histHeader -Encoding UTF8
		Mock Invoke-StatisticsCheck {}
		Mock Show-VideoInfo {}
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Start-Sleep {}
		Mock Read-IgnoreList { @() }
		Mock Get-VideoInfo { $script:videoInfoToReturn }
		Mock Invoke-Ytdl { $script:ytdlCalls++ }
		Mock Get-VideoSubtitleStatus { $script:subtitleProbeCalls++ ; $script:subtitleStatusToReturn }
	}
	It '新規のダウンロード: ダウンロード前に字幕の有無を確認し、履歴に記録する' {
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 1
		$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
		$rows.Count | Should -Be 1
		$rows[0].subtitle | Should -Be '1'
		$rows[0].videoValidated | Should -Be '0'
	}
	It '番組を集めたあとに、別のPCが先に始めていれば、-SkipIfRegistered のときだけ、ダウンロードしない' {
		$row = '"https://tver.jp/episodes/ep00000001","","k","テスト番組","","第1話","テスト局","b","2026-01-01 00:00:00","d","n.mp4","x.mp4","0","1"'
		Add-Content -LiteralPath $script:histFilePath -Value $row -Encoding UTF8
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false -SkipIfRegistered 6>$null 3>$null
		$script:ytdlCalls | Should -Be 0
		@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 1
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 1
	}
	It '新規のダウンロード: 設定が無効なら字幕の確認をしない' {
		$script:redownloadWhenSubtitleAdded = $false
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 1
		$script:subtitleProbeCalls | Should -Be 0
	}
	It '字幕なしで保存済みの番組: まだ字幕がなければダウンロードせず、履歴も変えない' {
		Add-Content -LiteralPath $script:histFilePath -Value ('"https://tver.jp/episodes/ep00000001","","k","テスト番組","","第1話","テスト局","b","2026-01-01 00:00:00","d","n.mp4","{0}","1","0"' -f $script:expectedRelPath) -Encoding UTF8
		$script:subtitleStatusToReturn = '0'
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 0
		@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 1
	}
	It '字幕なしで保存済みの番組: 確認に失敗(不明)した場合もダウンロードしない' {
		Add-Content -LiteralPath $script:histFilePath -Value ('"https://tver.jp/episodes/ep00000001","","k","テスト番組","","第1話","テスト局","b","2026-01-01 00:00:00","d","n.mp4","{0}","1","0"' -f $script:expectedRelPath) -Encoding UTF8
		$script:subtitleStatusToReturn = ''
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 0
	}
	It '字幕なしで保存済みの番組: 字幕が追加されていれば再ダウンロードし、再ダウンロード済み(2)として記録する' {
		# * 字幕あり(1)と記録すると、ファイルに字幕が入らなかったときに、検証で字幕なし(0)に訂正され、毎回再ダウンロードし続けてしまう
		Add-Content -LiteralPath $script:histFilePath -Value ('"https://tver.jp/episodes/ep00000001","","k","テスト番組","","第1話","テスト局","b","2026-01-01 00:00:00","d","n.mp4","{0}","1","0"' -f $script:expectedRelPath) -Encoding UTF8
		$script:subtitleStatusToReturn = '1'
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 1
		$script:subtitleProbeCalls | Should -Be 1	# 再確認の1回だけで、ダウンロード前の確認を重ねない
		$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
		$rows.Count | Should -Be 2
		$rows[1].subtitle | Should -Be '2'
		$rows[1].videoValidated | Should -Be '0'
	}
	It '字幕付きで保存済みの同名番組が別のエピソードIDで再配信: ダウンロードする(上書き防止は番組移動時に行う)' {
		Add-Content -LiteralPath $script:histFilePath -Value ('"https://tver.jp/episodes/ep_old","","k","テスト番組","","第1話","テスト局","b","2026-01-01 00:00:00","d","n.mp4","{0}","1","1"' -f $script:expectedRelPath) -Encoding UTF8
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 1
	}
	It '字幕なしで保存済みの同名番組が別のエピソードIDで再配信: 従来どおりダウンロードする' {
		Add-Content -LiteralPath $script:histFilePath -Value ('"https://tver.jp/episodes/ep_old","","k","テスト番組","","第1話","テスト局","b","2026-01-01 00:00:00","d","n.mp4","{0}","1","0"' -f $script:expectedRelPath) -Encoding UTF8
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 1
	}
	It '新規のダウンロード: yt-dlp起動後の待機は1秒(5秒待たない)' {
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
		$script:ytdlCalls | Should -Be 1
		Should -Invoke Start-Sleep -Times 0 -Exactly -ParameterFilter { $Seconds -eq 5 }
		Should -Invoke Start-Sleep -Times 1 -ParameterFilter { $Seconds -eq 1 }
	}
	It '履歴・無視リストのキャッシュがあるとき: ファイルを読み直さず、ダウンロードした番組の履歴をキャッシュに反映する' {
		$script:histCache = @()
		$script:ignoreCache = @()
		Mock Get-LatestHistory { throw 'キャッシュがあるのに履歴ファイルを読んだ' }
		Mock Read-IgnoreList { throw 'キャッシュがあるのに無視リストを読んだ' }
		try {
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null 3>$null
			$script:ytdlCalls | Should -Be 1
			Should -Invoke Get-LatestHistory -Times 0 -Exactly
			Should -Invoke Read-IgnoreList -Times 0 -Exactly
			@($script:histCache).Count | Should -Be 1
			@($script:histCache)[0].videoPage | Should -Be 'https://tver.jp/episodes/ep00000001'
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 1	# 履歴ファイルにも書かれている
		} finally { Remove-Variable -Name histCache, histCacheStamp, histIdSet, ignoreCache -Scope Script -ErrorAction SilentlyContinue }
	}
}

#----------------------------------------------------------------------
# 一括ダウンロード用のキャッシュ(履歴・無視リスト)
# * download_bulk.ps1が実行開始時に$script:histCache/$script:ignoreCacheを設定し、番組ごとの全件読み込みを避ける
#----------------------------------------------------------------------
Describe '一括ダウンロード用のキャッシュ' {
	BeforeAll {
		$script:cacheSaved = @{}
		foreach ($n in 'redownloadWhenSubtitleAdded', 'embedSubtitle', 'videoContainerFormat') {
			$script:cacheSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		function script:Remove-TestCacheVariable { Remove-Variable -Name histCache, histCacheStamp, histIdSet, ignoreCache -Scope Script -ErrorAction SilentlyContinue }
	}
	AfterAll {
		Remove-TestCacheVariable
		foreach ($n in $script:cacheSaved.Keys) {
			if ('__unset__' -eq $script:cacheSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:cacheSaved[$n] }
		}
	}
	BeforeEach {
		Remove-TestCacheVariable
		$script:redownloadWhenSubtitleAdded = $true
		$script:embedSubtitle = $true
		$script:videoContainerFormat = 'mp4'
		$script:cacheHists = @(
			[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_has' ; subtitle = '1' },
			[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_none' ; subtitle = '0' },
			[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_unknown' ; subtitle = '' }
		)
		Mock Get-LatestHistory { $script:cacheHists }
		Mock Read-IgnoreList { @('ignoreA', 'ignoreB') }
	}
	AfterEach { Remove-TestCacheVariable }

	Context 'Get-LatestHistoryCached' {
		It 'キャッシュがなければ履歴ファイルを読む' {
			@(Get-LatestHistoryCached).Count | Should -Be 3
			Should -Invoke Get-LatestHistory -Times 1 -Exactly
		}
		It 'キャッシュがあれば履歴ファイルを読まずにキャッシュを返す' {
			$script:histCache = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_cached' ; subtitle = '1' })
			$r = @(Get-LatestHistoryCached)
			$r.Count | Should -Be 1
			$r[0].videoPage | Should -Be 'https://tver.jp/episodes/ep_cached'
			Should -Invoke Get-LatestHistory -Times 0 -Exactly
		}
		It '空のキャッシュでも履歴ファイルを読まない(履歴が空の環境)' {
			$script:histCache = @()
			@(Get-LatestHistoryCached).Count | Should -Be 0
			Should -Invoke Get-LatestHistory -Times 0 -Exactly
		}
	}

	Context 'Add-LatestHistoryCache' {
		It 'キャッシュがなければ何もしない(キャッシュ変数を作らない)' {
			Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_x' })
			Test-Path Variable:Script:histCache | Should -BeFalse
		}
		It '同じvideoPageのレコードは置き換え、なければ追加し、ダウンロード済みIDの集合は差分で更新する' {
			$script:histCache = @(
				[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; subtitle = '0' },
				[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_b' ; subtitle = '1' }
			)
			$script:histIdSet = [System.Collections.Generic.HashSet[String]]::new()
			Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; subtitle = '1' })
			Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_c' ; subtitle = '0' })
			@($script:histCache).Count | Should -Be 3
			@($script:histCache).Where({ $_.videoPage -eq 'https://tver.jp/episodes/ep_a' }).Count | Should -Be 1
			@($script:histCache).Where({ $_.videoPage -eq 'https://tver.jp/episodes/ep_a' })[0].subtitle | Should -Be '1'
			$script:histIdSet.Contains('ep_a') | Should -BeTrue
		}
		It 'レコードがnullなら何もしない' {
			$script:histCache = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; subtitle = '0' })
			Add-LatestHistoryCache $null
			@($script:histCache).Count | Should -Be 1
		}
	}

	Context 'Get-IgnoreListCached' {
		It 'キャッシュがなければ無視リストのファイルを読む' {
			@(Get-IgnoreListCached) | Should -Be @('ignoreA', 'ignoreB')
			Should -Invoke Read-IgnoreList -Times 1 -Exactly
		}
		It 'キャッシュがあればファイルを読まずにキャッシュを返す' {
			$script:ignoreCache = @('cached')
			@(Get-IgnoreListCached) | Should -Be @('cached')
			Should -Invoke Read-IgnoreList -Times 0 -Exactly
		}
		It '空のキャッシュでもファイルを読まない(無視リストが空の環境)' {
			$script:ignoreCache = @()
			@(Get-IgnoreListCached).Count | Should -Be 0
			Should -Invoke Read-IgnoreList -Times 0 -Exactly
		}
	}

	Context 'Invoke-HistoryMatchCheck(履歴キャッシュあり)' {
		It 'キャッシュなしと同じ結果を返す(字幕なしは未ダウンロード扱い)' {
			$noCacheLinks, $noCacheCount = Invoke-HistoryMatchCheck @('ep_has', 'ep_none', 'ep_unknown', 'ep_new')
			$script:histCache = $script:cacheHists
			$links, $count = Invoke-HistoryMatchCheck @('ep_has', 'ep_none', 'ep_unknown', 'ep_new')
			@($links) | Should -Be @($noCacheLinks)
			$count | Should -Be $noCacheCount
			@($links) | Should -Be @('ep_none', 'ep_new')
			$count | Should -Be 2
		}
		It '設定が無効なら、字幕なしも含めて履歴にある番組をすべて除外する' {
			$script:redownloadWhenSubtitleAdded = $false
			$script:histCache = $script:cacheHists
			$links, $count = Invoke-HistoryMatchCheck @('ep_has', 'ep_none', 'ep_unknown', 'ep_new')
			@($links) | Should -Be @('ep_new')
			$count | Should -Be 3
		}
		It '履歴ファイルを読まず、ダウンロード済みIDのHashSetを使い回す' {
			$script:histCache = $script:cacheHists
			Invoke-HistoryMatchCheck @('ep_new') | Out-Null
			$first = $script:histIdSet
			($first -is [System.Collections.Generic.HashSet[String]]) | Should -BeTrue
			Invoke-HistoryMatchCheck @('ep_has') | Out-Null
			[Object]::ReferenceEquals($first, $script:histIdSet) | Should -BeTrue
			Should -Invoke Get-LatestHistory -Times 0 -Exactly
		}
		It '大文字小文字を区別しない(Compare-Objectと同じ)' {
			$script:histCache = $script:cacheHists
			$links, $count = Invoke-HistoryMatchCheck @('EP_HAS')
			@($links).Count | Should -Be 0
			$count | Should -Be 1
		}
		It 'Add-LatestHistoryCacheで追加した番組は、次の判定でダウンロード済みになる' {
			$script:histCache = $script:cacheHists
			$links, $count = Invoke-HistoryMatchCheck @('ep_new')
			@($links) | Should -Be @('ep_new')
			Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_new' ; subtitle = '1' })
			$links, $count = Invoke-HistoryMatchCheck @('ep_new')
			@($links).Count | Should -Be 0
			$count | Should -Be 1
		}
		It '履歴が空のキャッシュなら、すべて未ダウンロードとして返す' {
			$script:histCache = @()
			$links, $count = Invoke-HistoryMatchCheck @('ep_a', 'ep_b')
			@($links) | Should -Be @('ep_a', 'ep_b')
			$count | Should -Be 0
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
	It '同時実行数が上限に達している間は、10秒間隔で空きを確認する' {
		$script:ytdlCountQueue = [System.Collections.Generic.Queue[Int32]]::new([Int32[]]@(5, 5, 0))
		Mock Get-YtdlProcessCount { $script:ytdlCountQueue.Dequeue() }
		Mock Start-Sleep {}
		Wait-YtdlProcess 5 6>$null | Out-Null
		Should -Invoke Start-Sleep -Times 2 -Exactly -ParameterFilter { $Seconds -eq 10 }
	}
	It '上限未満なら待たない' {
		Mock Get-YtdlProcessCount { 4 }
		Mock Start-Sleep {}
		Wait-YtdlProcess 5 6>$null | Out-Null
		Should -Invoke Start-Sleep -Times 0 -Exactly
	}
}

#----------------------------------------------------------------------
# ダウンロード履歴の安全な保存・字幕の有無の更新
#----------------------------------------------------------------------
Describe 'ダウンロード履歴の書き込み' {
	BeforeAll {
		$script:wSaved = @{}
		foreach ($n in 'histFilePath', 'histLockFilePath', 'histHasSubtitleColumn') {
			$script:wSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		$script:wHeader = '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated","subtitle"'
		$script:wHeaderNoSubtitle = '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated"'
		function script:Get-TestWriteRow {
			Param ([String]$Id, [String]$Subtitle = '0')
			return ('"https://tver.jp/episodes/{0}"' -f $Id) + (',""' * 7) + ',"2026-01-01 00:00:00"' + (',""' * 3) + (',"1","{0}"' -f $Subtitle)
		}
	}
	AfterAll {
		foreach ($n in $script:wSaved.Keys) {
			if ('__unset__' -eq $script:wSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:wSaved[$n] }
		}
	}
	BeforeEach {
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Start-Sleep {}
		Mock Write-Warning {}
		Remove-Variable -Name histHasSubtitleColumn -Scope Script -ErrorAction SilentlyContinue	# 列の有無はファイルごとに判定し直す
		$script:wDir = Join-Path $TestDrive ('write{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:wDir -Force | Out-Null
		$script:histFilePath = Join-Path $script:wDir 'history.csv'
		$script:histLockFilePath = Join-Path $script:wDir 'history.lock'
	}

	Context 'Save-HistoryFile' {
		It 'レコードをCSVで保存し、直前の履歴を.bakに退避すること' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader, (Get-TestWriteRow 'epAAAAAAAA'), (Get-TestWriteRow 'epBBBBBBBB'))
			$records = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8 | Where-Object { $_.videoPage -like '*epAAAAAAAA' })
			Save-HistoryFile -Records $records
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].videoPage | Should -Be 'https://tver.jp/episodes/epAAAAAAAA'
			$bak = $script:histFilePath + '.bak'
			Test-Path -LiteralPath $bak | Should -BeTrue
			@(Import-Csv -LiteralPath $bak -Encoding UTF8).Count | Should -Be 2
		}
		It '保存後に一時ファイルが残らないこと' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader, (Get-TestWriteRow 'epAAAAAAAA'))
			Save-HistoryFile -Records @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			@(Get-ChildItem -LiteralPath $script:wDir -Filter '*.tmp').Count | Should -Be 0
		}
		It 'レコードが0件なら、元のCSVヘッダーだけを残すこと' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader, (Get-TestWriteRow 'epAAAAAAAA'))
			Save-HistoryFile -Records @()
			@(Get-Content -LiteralPath $script:histFilePath).Count | Should -Be 1
			(Get-Content -LiteralPath $script:histFilePath -TotalCount 1) | Should -Be $script:wHeader
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 0
		}
		It 'レコードが$nullでも、元のCSVヘッダーだけを残すこと' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader, (Get-TestWriteRow 'epAAAAAAAA'))
			Save-HistoryFile -Records $null
			(Get-Content -LiteralPath $script:histFilePath -TotalCount 1) | Should -Be $script:wHeader
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 0
		}
		It 'ヘッダーだけに整理したあとも、新しいレコードを追記して読み取れること' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader, (Get-TestWriteRow 'epAAAAAAAA'))
			Save-HistoryFile -Records @()
			Add-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value (Get-TestWriteRow 'epNEW00001')
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].videoPage | Should -Be 'https://tver.jp/episodes/epNEW00001'
		}
		It 'テキスト行で保存できること' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader)
			Save-HistoryFile -Lines @('line1', 'line2')
			@(Get-Content -LiteralPath $script:histFilePath) | Should -Be @('line1', 'line2')
		}
		It 'テキスト行が空なら、空のファイルになること' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader)
			Save-HistoryFile -Lines @()
			(Get-Item -LiteralPath $script:histFilePath).Length | Should -Be 0
		}
		It '履歴ファイルのヘッダーが読めず保存に失敗したときは、例外にして元の履歴を変更しないこと' {
			Set-Content -LiteralPath $script:histFilePath -Value ''	# ヘッダーのない履歴
			$before = [IO.File]::ReadAllText($script:histFilePath)
			{ Save-HistoryFile -Records @() } | Should -Throw
			[IO.File]::ReadAllText($script:histFilePath) | Should -Be $before
			@(Get-ChildItem -LiteralPath $script:wDir -Filter '*.tmp').Count | Should -Be 0
		}
		It 'ファイルの置き換えに対応しない環境でも保存でき、直前の履歴を.bakに退避すること' {
			Mock Invoke-FileReplace { throw 'not supported' }
			Mock Start-Sleep {}
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader, (Get-TestWriteRow 'epAAAAAAAA'), (Get-TestWriteRow 'epBBBBBBBB'))
			Save-HistoryFile -Records @((Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)[0])
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 1
			@(Import-Csv -LiteralPath ($script:histFilePath + '.bak') -Encoding UTF8).Count | Should -Be 2
			@(Get-ChildItem -LiteralPath $script:wDir -Filter '*.tmp').Count | Should -Be 0
		}
	}

	Context 'ファイルの置き換えに対応しない環境での履歴の更新' {
		BeforeEach { Mock Invoke-FileReplace { throw 'not supported' } ; Mock Start-Sleep {} }
		It 'Add-HistorySubtitleColumn: 字幕の列を追加できること' {
			$saved = if (Test-Path Variable:Script:histHasSubtitleColumn) { $script:histHasSubtitleColumn } else { $false }
			try {
				$script:histHasSubtitleColumn = $false
				Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @('"videoPage","videoValidated"', '"https://tver.jp/episodes/epAAAAAAAA","1"')
				Add-HistorySubtitleColumn | Should -Be 'Added'
				$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
				$rows.Count | Should -Be 1
				$rows[0].PSObject.Properties.Name | Should -Contain 'subtitle'
			} finally { $script:histHasSubtitleColumn = $saved }
		}
		It 'Repair-HistoryFile: 警告を出さずに重複を削除できること' {
			$row = (Get-TestWriteRow 'epAAAAAAAA')
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader, $row, $row)
			$warnings = @(Repair-HistoryFile 3>&1)
			$warnings.Count | Should -Be 0
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 1
		}
	}

	Context 'Set-HistorySubtitleStatus' {
		BeforeEach {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeader, (Get-TestWriteRow 'epAAAAAAAA' '0'))
			$script:wHist = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)[0]
		}
		It '履歴のレコードをコピーして、字幕の有無とダウンロード日時を更新したレコードを追記すること' {
			Set-HistorySubtitleStatus -VideoHist $script:wHist -Status '1'
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 2
			$rows[0].subtitle | Should -Be '0'	# 元のレコードは変わらない
			$rows[1].subtitle | Should -Be '1'
			$rows[1].videoPage | Should -Be 'https://tver.jp/episodes/epAAAAAAAA'
			$rows[1].downloadDate | Should -Not -Be '2026-01-01 00:00:00'
			[DateTime]::TryParse($rows[1].downloadDate, [Ref][DateTime]::MinValue) | Should -BeTrue
		}
		It '渡したレコード自体は変更しないこと' {
			Set-HistorySubtitleStatus -VideoHist $script:wHist -Status '1'
			$script:wHist.subtitle | Should -Be '0'
			$script:wHist.downloadDate | Should -Be '2026-01-01 00:00:00'
		}
		It '字幕の有無が不明(空文字)でも記録できること' {
			Set-HistorySubtitleStatus -VideoHist $script:wHist -Status ''
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 2
			$rows[1].subtitle | Should -Be ''
		}
		It '履歴ファイルのロックを取得して、処理後に解放すること' {
			Set-HistorySubtitleStatus -VideoHist $script:wHist -Status '1'
			Should -Invoke Wait-FileLock -Times 1 -Exactly
			Should -Invoke Unlock-File -Times 1 -Exactly
		}
		It 'subtitle列がない履歴には何も追記しないこと' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:wHeaderNoSubtitle, ('"https://tver.jp/episodes/epAAAAAAAA"' + (',""' * 7) + ',"2026-01-01 00:00:00"' + (',""' * 3) + ',"1"'))
			$before = [IO.File]::ReadAllText($script:histFilePath)
			Set-HistorySubtitleStatus -VideoHist $script:wHist -Status '1'
			[IO.File]::ReadAllText($script:histFilePath) | Should -Be $before
			Should -Invoke Wait-FileLock -Times 0 -Exactly
		}
		It '-WhatIfでは追記しないこと' {
			$before = [IO.File]::ReadAllText($script:histFilePath)
			Set-HistorySubtitleStatus -VideoHist $script:wHist -Status '1' -WhatIf
			[IO.File]::ReadAllText($script:histFilePath) | Should -Be $before
		}
		It '追記に失敗したときは警告を出し、例外にせず、ロックも解放すること' {
			Mock Export-Csv { throw 'disk full' }
			Mock Start-Sleep {}
			$script:capturedWarnings = [System.Collections.Generic.List[String]]::new()
			Mock Write-Warning { $script:capturedWarnings.Add([String]$Message) }
			{ Set-HistorySubtitleStatus -VideoHist $script:wHist -Status '1' } | Should -Not -Throw
			# 警告は、再試行の4回分(試行回数の上限5回の手前まで)に続けて、「履歴を更新できない」と、その原因(例外メッセージ)の2つ
			$script:capturedWarnings.Count | Should -Be 6
			$script:capturedWarnings[4] | Should -Be $script:msg.HistUpdateFailed
			$script:capturedWarnings[5].Trim() | Should -Not -BeNullOrEmpty
			Should -Invoke Unlock-File -Times 1 -Exactly
		}
	}
}

#----------------------------------------------------------------------
# ダウンロードリストへの追加
#----------------------------------------------------------------------
Describe 'Update-VideoList' {
	BeforeAll {
		$script:ulSaved = @{}
		foreach ($n in 'listFilePath', 'listLockFilePath', 'extractDescTextToList') {
			$script:ulSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		# Get-VideoInfoとShow-VideoInfoはtver_functions.ps1にあり、このテストでは読み込まないため、Mockできるようにスタブを用意する
		if (-not (Get-Command Get-VideoInfo -ErrorAction Ignore)) { function script:Get-VideoInfo { Param ($episodeID) } }
		if (-not (Get-Command Show-VideoInfo -ErrorAction Ignore)) { function script:Show-VideoInfo { Param ($videoInfo) } }
		function script:New-TestListVideoInfo {
			Param ([String]$Id = 'epLIST0001')
			[PSCustomObject]@{
				seriesName = 'テスト番組' ; seriesID = 'sr1' ; seriesPageURL = 'https://tver.jp/series/sr1'
				seasonName = '' ; seasonID = 'ss1' ; episodeNum = '03' ; episodeName = '第3話'
				episodeID = $Id ; episodePageURL = "https://tver.jp/episodes/$Id"
				mediaName = 'テスト局' ; providerName = 'テスト提供' ; broadcastDate = '2026年10月24日放送' ; endTime = '2026/11/01 00:00'
				descriptionText = '説明文です'
			}
		}
	}
	AfterAll {
		foreach ($n in $script:ulSaved.Keys) {
			if ('__unset__' -eq $script:ulSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:ulSaved[$n] }
		}
	}
	BeforeEach {
		Mock Invoke-StatisticsCheck {}
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Write-Warning {}
		Mock Update-IgnoreList {}
		Mock Read-IgnoreList { @() }
		Mock Get-VideoInfo { New-TestListVideoInfo }
		$script:ulDir = Join-Path $TestDrive ('ul{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:ulDir -Force | Out-Null
		$script:listFilePath = Join-Path $script:ulDir 'list.csv'
		$script:listLockFilePath = Join-Path $script:ulDir 'list.lock'
		$script:extractDescTextToList = $false
	}
	It '対象外ではない番組は、キーワードを付けてダウンロードリストに追加すること' {
		Update-VideoList -keyword 'tag/drama' -episodeID 'epLIST0001' | Out-Null
		$rows = @(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8)
		$rows.Count | Should -Be 1
		$rows[0].episodeID | Should -Be 'epLIST0001'
		$rows[0].seriesName | Should -Be 'テスト番組'
		$rows[0].episodeName | Should -Be '第3話'
		$rows[0].keyword | Should -Be 'tag/drama'
		$rows[0].ignoreWord | Should -Be ''
		Should -Invoke Update-IgnoreList -Times 0 -Exactly
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '呼ぶたびに追記され、ヘッダーは1回だけになること' {
		Mock Get-VideoInfo { New-TestListVideoInfo $episodeID }
		Update-VideoList -keyword 'k' -episodeID 'epLIST0001' | Out-Null
		Update-VideoList -keyword 'k' -episodeID 'epLIST0002' | Out-Null
		$rows = @(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8)
		$rows.episodeID | Should -Be @('epLIST0001', 'epLIST0002')
		@(Get-Content -LiteralPath $script:listFilePath).Count | Should -Be 3
	}
	It 'ダウンロード対象外に合致する番組は、エピソードIDの先頭に#を付け、合致した語を記録し、無視リストを更新すること' {
		Mock Read-IgnoreList { @('テスト番組') }
		Update-VideoList -keyword 'k' -episodeID 'epLIST0001' 3>$null | Out-Null
		$rows = @(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8)
		$rows.Count | Should -Be 1
		$rows[0].episodeID | Should -Be '#epLIST0001'
		$rows[0].ignoreWord | Should -Be 'テスト番組'
		Should -Invoke Update-IgnoreList -Times 1 -Exactly -ParameterFilter { $ignoreTitle -eq 'テスト番組' }
		Should -Invoke Write-Warning -Times 1 -Exactly
	}
	It 'エピソード名だけに合致する場合も対象外として扱うこと' {
		Mock Read-IgnoreList { @('第3話') }
		Update-VideoList -keyword 'k' -episodeID 'epLIST0001' 3>$null | Out-Null
		(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8)[0].episodeID | Should -Be '#epLIST0001'
	}
	It '空の行や合致しない語は無視し、対象外にしないこと' {
		Mock Read-IgnoreList { @('', '別の番組') }
		Update-VideoList -keyword 'k' -episodeID 'epLIST0001' | Out-Null
		(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8)[0].episodeID | Should -Be 'epLIST0001'
		Should -Invoke Update-IgnoreList -Times 0 -Exactly
	}
	It '説明文の出力が有効なら、説明文もリストに含めること' {
		$script:extractDescTextToList = $true
		Update-VideoList -keyword 'k' -episodeID 'epLIST0001' | Out-Null
		(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8)[0].descriptionText | Should -Be '説明文です'
	}
	It '番組情報が取得できなかったときは警告を出し、リストに追加しないこと' {
		Mock Get-VideoInfo { $null }
		Update-VideoList -keyword 'k' -episodeID 'epLIST0001' | Out-Null
		Test-Path -LiteralPath $script:listFilePath | Should -BeFalse
		Should -Invoke Write-Warning -Times 1 -Exactly
		Should -Invoke Wait-FileLock -Times 0 -Exactly
	}
	It 'リストへの書き込みに失敗したときは警告を出し、例外にせず、ロックも解放すること' {
		Mock Export-Csv { throw 'disk full' }
		{ Update-VideoList -keyword 'k' -episodeID 'epLIST0001' | Out-Null } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 1 -Exactly
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
	It '-WhatIfではリストに追加しないこと' {
		Update-VideoList -keyword 'k' -episodeID 'epLIST0001' -WhatIf | Out-Null
		Test-Path -LiteralPath $script:listFilePath | Should -BeFalse
	}
	It 'リストファイルのロックを取得して、処理後に解放すること' {
		Update-VideoList -keyword 'k' -episodeID 'epLIST0001' | Out-Null
		Should -Invoke Wait-FileLock -Times 1 -Exactly
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
	Context '無視リストのキャッシュあり(リスト作成)' {
		AfterEach { Remove-Variable -Name ignoreCache -Scope Script -ErrorAction SilentlyContinue }
		It '無視リストのファイルを読まず、キャッシュで対象外を判定すること' {
			Mock Get-VideoInfo { New-TestListVideoInfo $episodeID }
			$script:ignoreCache = @('テスト番組')
			Update-VideoList -keyword 'k' -episodeID 'epLIST0001' 3>$null | Out-Null
			Update-VideoList -keyword 'k' -episodeID 'epLIST0002' 3>$null | Out-Null
			@(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8).episodeID | Should -Be @('#epLIST0001', '#epLIST0002')
			Should -Invoke Read-IgnoreList -Times 0 -Exactly
		}
		It 'キャッシュが空なら、ファイルを読まずにすべてリストに追加すること' {
			Mock Read-IgnoreList { @('テスト番組') }
			$script:ignoreCache = @()
			Update-VideoList -keyword 'k' -episodeID 'epLIST0001' | Out-Null
			(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8)[0].episodeID | Should -Be 'epLIST0001'
			Should -Invoke Read-IgnoreList -Times 0 -Exactly
		}
	}
}

#----------------------------------------------------------------------
# バージョン比較
#----------------------------------------------------------------------
Describe 'Compare-Version' {
	It 'remote=<remote> と local=<local> を比較すると <expected>' -ForEach @(
		@{ remote = '1.2.3' ; local = '1.2.3' ; expected = 0 }
		@{ remote = '1.2.4' ; local = '1.2.3' ; expected = 1 }
		@{ remote = '1.2.3' ; local = '1.2.4' ; expected = -1 }
		@{ remote = '1.10' ; local = '1.9' ; expected = 1 }	# 文字列ではなく数値として比較する
		@{ remote = '1.9' ; local = '1.10' ; expected = -1 }
		@{ remote = '3.4.10' ; local = '3.4.9' ; expected = 1 }
		@{ remote = '2' ; local = '1.9.9' ; expected = 1 }
		@{ remote = '1.2' ; local = '1.2.3' ; expected = -1 }	# 前半が同じなら、ユニット数が多い方が新しい
		@{ remote = '1.2.3' ; local = '1.2' ; expected = 1 }
	) {
		Compare-Version -remote $remote -local $local | Should -Be $expected
	}
}

#----------------------------------------------------------------------
# ダウンロード履歴ファイルの整理(Optimize / Limit / Repair)
#----------------------------------------------------------------------
Describe 'ダウンロード履歴ファイルの整理' {
	BeforeAll {
		$script:histSaved = @{}
		foreach ($n in 'histFilePath', 'histLockFilePath') {
			$script:histSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		$script:histTestHeader = '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated","subtitle"'
		function script:Get-TestHistRow {
			Param ([String]$Id, [String]$Date, [String]$Validated = '1')
			return ('"https://tver.jp/episodes/{0}"' -f $Id) + (',""' * 7) + (',"{0}"' -f $Date) + (',""' * 3) + (',"{0}"' -f $Validated) + ',""'
		}
		$script:dateFormat = 'yyyy-MM-dd HH:mm:ss'
	}
	AfterAll {
		foreach ($n in $script:histSaved.Keys) {
			if ('__unset__' -eq $script:histSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:histSaved[$n] }
		}
	}
	BeforeEach {
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Start-Sleep {}
		$script:histTestDir = Join-Path $TestDrive ('hist{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:histTestDir -Force | Out-Null
		$script:histFilePath = Join-Path $script:histTestDir 'history.csv'
		$script:histLockFilePath = Join-Path $script:histTestDir 'history.lock'
		$script:now = Get-Date
	}

	Context 'Optimize-HistoryFile' {
		It 'NULL文字を含む行を取り除く' {
			$good1 = Get-TestHistRow -Id 'epAAAAAAAA' -Date $script:now.ToString($script:dateFormat)
			$good2 = Get-TestHistRow -Id 'epBBBBBBBB' -Date $script:now.ToString($script:dateFormat)
			Set-Content -LiteralPath $script:histFilePath -Value @($script:histTestHeader, $good1, "broken`0line", $good2) -Encoding UTF8
			Optimize-HistoryFile 3>$null
			(Get-Content -LiteralPath $script:histFilePath -Raw) | Should -Not -Match "`0"
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 2
			$rows.videoPage | Should -Be @('https://tver.jp/episodes/epAAAAAAAA', 'https://tver.jp/episodes/epBBBBBBBB')
		}
		It 'videoValidatedが整数でない行と、downloadDateが日付でない行を取り除く' {
			$date = $script:now.ToString($script:dateFormat)
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @(
				$script:histTestHeader
				(Get-TestHistRow -Id 'epOK000001' -Date $date -Validated '1')
				(Get-TestHistRow -Id 'epBadVal01' -Date $date -Validated 'abc')
				(Get-TestHistRow -Id 'epEmptyVal' -Date $date -Validated '')
				(Get-TestHistRow -Id 'epBadDate1' -Date 'invalid')
				(Get-TestHistRow -Id 'epBadDate2' -Date '2026-13-45 00:00:00')
			)
			Optimize-HistoryFile 3>$null
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].videoPage | Should -Be 'https://tver.jp/episodes/epOK000001'
		}
		It '問題のない履歴は内容を変えない' {
			$date = $script:now.ToString($script:dateFormat)
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:histTestHeader, (Get-TestHistRow -Id 'epAAAAAAAA' -Date $date -Validated '0'), (Get-TestHistRow -Id 'epBBBBBBBB' -Date $date -Validated '3'))
			Optimize-HistoryFile 3>$null
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 2
			$rows[0].videoValidated | Should -Be '0'
			$rows[1].videoValidated | Should -Be '3'
			$rows[0].downloadDate | Should -Be $date
		}
		It '処理の前後でロックを取得・解除する' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:histTestHeader, (Get-TestHistRow -Id 'epAAAAAAAA' -Date $script:now.ToString($script:dateFormat)))
			Optimize-HistoryFile 3>$null
			Should -Invoke Wait-FileLock -Times 2 -Exactly
			Should -Invoke Unlock-File -Times 2 -Exactly
		}
	}

	Context 'Limit-HistoryFile' {
		It '指定日数より前の履歴を取り除き、期間内の履歴は残す' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @(
				$script:histTestHeader
				(Get-TestHistRow -Id 'epRecent01' -Date $script:now.AddDays(-10).ToString($script:dateFormat))
				(Get-TestHistRow -Id 'epOld00001' -Date $script:now.AddDays(-40).ToString($script:dateFormat))
				(Get-TestHistRow -Id 'epToday001' -Date $script:now.ToString($script:dateFormat))
			)
			Limit-HistoryFile -retentionPeriod 30 3>$null
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.videoPage | Should -Be @('https://tver.jp/episodes/epRecent01', 'https://tver.jp/episodes/epToday001')
		}
		It '保持期間が短ければ、より新しい履歴も取り除く' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @(
				$script:histTestHeader
				(Get-TestHistRow -Id 'epRecent01' -Date $script:now.AddDays(-10).ToString($script:dateFormat))
				(Get-TestHistRow -Id 'epToday001' -Date $script:now.ToString($script:dateFormat))
			)
			Limit-HistoryFile -retentionPeriod 5 3>$null
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].videoPage | Should -Be 'https://tver.jp/episodes/epToday001'
		}
		It '日付を解釈できない行がある場合は、履歴を変更しない' {
			$lines = @($script:histTestHeader, (Get-TestHistRow -Id 'epRecent01' -Date $script:now.AddDays(-10).ToString($script:dateFormat)), (Get-TestHistRow -Id 'epBadDate1' -Date 'invalid'))
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value $lines
			$before = Get-Content -LiteralPath $script:histFilePath -Raw
			{ Limit-HistoryFile -retentionPeriod 30 3>$null } | Should -Not -Throw
			Get-Content -LiteralPath $script:histFilePath -Raw | Should -Be $before
		}
		It '失敗してもロックを解除する' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:histTestHeader, (Get-TestHistRow -Id 'epBadDate1' -Date 'invalid'))
			Limit-HistoryFile -retentionPeriod 30 3>$null
			Should -Invoke Unlock-File -Times 1 -Exactly
		}
	}

	Context 'Repair-HistoryFile' {
		It 'videoPageが重複している場合は、最新のdownloadDateのレコードだけ残す' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @(
				$script:histTestHeader
				(Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-01 00:00:00' -Validated '0')
				(Get-TestHistRow -Id 'epBBBBBBBB' -Date '2026-01-02 00:00:00' -Validated '1')
				(Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-03 00:00:00' -Validated '1')
			)
			Repair-HistoryFile 3>$null
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 2
			($rows.Where({ $_.videoPage -like '*epAAAAAAAA' })).downloadDate | Should -Be '2026-01-03 00:00:00'
			($rows.Where({ $_.videoPage -like '*epAAAAAAAA' })).videoValidated | Should -Be '1'
		}
		It 'downloadDateが同じレコードは、後から追記したほうを残す(先のチェック失敗で、後のチェック済みを消さない)' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @(
				$script:histTestHeader
				(Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-01 00:00:00' -Validated '3')
				(Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-01 00:00:00' -Validated '1')
			)
			Repair-HistoryFile 3>$null
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].videoValidated | Should -Be '1'
		}
		It '最新のレコードがvideoValidated=3(検証失敗)の番組は、履歴から取り除く' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @(
				$script:histTestHeader
				(Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-01 00:00:00' -Validated '1')
				(Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-02 00:00:00' -Validated '3')
				(Get-TestHistRow -Id 'epBBBBBBBB' -Date '2026-01-02 00:00:00' -Validated '1')
			)
			Repair-HistoryFile 3>$null
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].videoPage | Should -Be 'https://tver.jp/episodes/epBBBBBBBB'
		}
		It '全件が取り除かれても、CSVのヘッダーを残す' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:histTestHeader, (Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-01 00:00:00' -Validated '3'))
			Repair-HistoryFile 3>$null
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 0
			(Get-Content -LiteralPath $script:histFilePath -TotalCount 1) | Should -Match 'videoPage'
			# 次の追記を読み取れること
			Add-Content -LiteralPath $script:histFilePath -Value (Get-TestHistRow -Id 'epCCCCCCCC' -Date '2026-02-01 00:00:00') -Encoding UTF8
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)[0].videoPage | Should -Be 'https://tver.jp/episodes/epCCCCCCCC'
		}
		It '直前の履歴を.bakに退避し、一時ファイルを残さない' {
			$lines = @($script:histTestHeader, (Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-01 00:00:00' -Validated '1'), (Get-TestHistRow -Id 'epAAAAAAAA' -Date '2026-01-02 00:00:00' -Validated '1'))
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value $lines
			$before = Get-Content -LiteralPath $script:histFilePath -Raw
			Repair-HistoryFile 3>$null
			Get-Content -LiteralPath ($script:histFilePath + '.bak') -Raw | Should -Be $before
			@(Get-ChildItem -LiteralPath $script:histTestDir -Filter '*.tmp').Count | Should -Be 0
		}
		It '履歴ファイルがない場合は例外にせず、警告だけ出してロックを解除する' {
			{ Repair-HistoryFile 3>$null } | Should -Not -Throw
			Test-Path -LiteralPath $script:histFilePath | Should -BeFalse
			Should -Invoke Unlock-File -Times 1 -Exactly
		}
	}
}

#----------------------------------------------------------------------
# ダウンロードリスト・キーワードリストの読み込み
#----------------------------------------------------------------------
Describe 'ダウンロードリストとキーワードリスト' {
	BeforeAll {
		$script:listSaved = @{}
		foreach ($n in 'listFilePath', 'listLockFilePath', 'keywordFilePath', 'extractDescTextToList') {
			$script:listSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		$script:listHeader = '"seriesName","seriesID","seriesPageURL","seasonName","seasonID","episodeNo","episodeName","episodeID","episodePageURL","media","provider","broadcastDate","endTime","keyword","ignoreWord","descriptionText"'
		function script:Get-TestListRow { Param ([String]$Id) return '"s"' + (',""' * 6) + (',"{0}"' -f $Id) + (',""' * 8) }
	}
	AfterAll {
		foreach ($n in $script:listSaved.Keys) {
			if ('__unset__' -eq $script:listSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:listSaved[$n] }
		}
	}
	BeforeEach {
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		$script:listTestDir = Join-Path $TestDrive ('list{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:listTestDir -Force | Out-Null
		$script:listFilePath = Join-Path $script:listTestDir 'list.csv'
		$script:listLockFilePath = Join-Path $script:listTestDir 'list.lock'
		$script:keywordFilePath = Join-Path $script:listTestDir 'keyword.conf'
	}

	Context 'Read-DownloadList' {
		It 'ダウンロードリストのレコードを返す' {
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @($script:listHeader, (Get-TestListRow 'epAAAAAAAA'), (Get-TestListRow '#epBBBBBBBB'))
			$rows = @(Read-DownloadList)
			$rows.Count | Should -Be 2
			$rows.episodeID | Should -Be @('epAAAAAAAA', '#epBBBBBBBB')
		}
		It 'ファイルがない場合は例外にして、ロックを解除する' {
			{ Read-DownloadList } | Should -Throw
			Should -Invoke Unlock-File -Times 1 -Exactly
		}
	}

	Context 'Get-LinkFromDownloadList' {
		It '#で始まるダウンロード対象外を除き、エピソードIDだけを返す' {
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @($script:listHeader, (Get-TestListRow 'epAAAAAAAA'), (Get-TestListRow '#epBBBBBBBB'), (Get-TestListRow 'epCCCCCCCC'))
			Get-LinkFromDownloadList | Should -Be @('epAAAAAAAA', 'epCCCCCCCC')
		}
		It 'リストファイルがなければ空を返す' {
			@(Get-LinkFromDownloadList).Count | Should -Be 0
		}
		It '有効な行がない(ヘッダーのみ)場合も、例外にせず空を返す' {
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @($script:listHeader)
			@(Get-LinkFromDownloadList).Count | Should -Be 0
		}
		It 'すべての行がダウンロード対象外(#)の場合も、例外にせず空を返す' {
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @($script:listHeader, (Get-TestListRow '#epAAAAAAAA'), (Get-TestListRow '#epBBBBBBBB'))
			@(Get-LinkFromDownloadList).Count | Should -Be 0
		}
	}

	Context 'Get-LinkFromDownloadList(配信が終了した番組のスキップ)' {
		BeforeAll {
			$script:skipSaved = $script:skipEndedEpisodeInList
			$script:cultureSaved = [CultureInfo]::CurrentCulture
			function script:Get-TestEndTimeRow { Param ([String]$Id, [String]$EndTime) return '"s"' + (',""' * 6) + (',"{0}"' -f $Id) + (',""' * 4) + (',"{0}"' -f $EndTime) + (',""' * 3) }
		}
		AfterAll { $script:skipEndedEpisodeInList = $script:skipSaved }
		BeforeEach { $script:jstNow = [DateTimeOffset]::UtcNow.ToOffset([TimeSpan]::FromHours(9)).DateTime }
		AfterEach { [CultureInfo]::CurrentCulture = $script:cultureSaved }
		It '有効なら、日本時間で配信終了日時を過ぎた番組だけを除き、除いた件数を記録する' {
			$script:skipEndedEpisodeInList = $true
			$fmt = 'yyyy/MM/dd HH:mm:ss'
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @(
				$script:listHeader
				(Get-TestEndTimeRow 'epENDED001' $script:jstNow.AddMinutes(-5).ToString($fmt))
				(Get-TestEndTimeRow 'epACTIVE01' $script:jstNow.AddMinutes(5).ToString($fmt))
				(Get-TestEndTimeRow 'epEMPTY001' '')
				(Get-TestEndTimeRow 'epBROKEN01' '未定')
				(Get-TestEndTimeRow '#epIGNORE1' $script:jstNow.AddDays(-5).ToString($fmt))
			)
			$before = Get-Content -LiteralPath $script:listFilePath -Raw
			Get-LinkFromDownloadList | Should -Be @('epACTIVE01', 'epEMPTY001', 'epBROKEN01')
			$script:endedEpisodeCount | Should -Be 1
			Get-Content -LiteralPath $script:listFilePath -Raw | Should -Be $before
		}
		It '無効なら、配信終了日時を過ぎた番組も返す' {
			$script:skipEndedEpisodeInList = $false
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @($script:listHeader, (Get-TestEndTimeRow 'epENDED001' '2020/01/01 00:00:00'))
			Get-LinkFromDownloadList | Should -Be @('epENDED001')
			$script:endedEpisodeCount | Should -Be 0
		}
		It 'すべての番組が終了していれば、例外にせず空を返す' {
			$script:skipEndedEpisodeInList = $true
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @($script:listHeader, (Get-TestEndTimeRow 'epENDED001' '2020/01/01 00:00:00'))
			@(Get-LinkFromDownloadList).Count | Should -Be 0
			$script:endedEpisodeCount | Should -Be 1
		}
		It 'endTime列のない古い形式のリストは、スキップせずに返す' {
			$script:skipEndedEpisodeInList = $true
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @('"episodeID","episodeName"', '"epAAAAAAAA","n"')
			Get-LinkFromDownloadList | Should -Be @('epAAAAAAAA')
		}
		It 'Export-Csvで書き出した日時を、言語設定が<_>でも読み取れる' -ForEach @('ja-JP', 'en-US', 'en-GB', '') {
			$script:skipEndedEpisodeInList = $true
			[CultureInfo]::CurrentCulture = [CultureInfo]::GetCultureInfo($_)
			@(
				[PSCustomObject]@{ episodeID = 'epENDED001' ; endTime = $script:jstNow.AddDays(-20) }
				[PSCustomObject]@{ episodeID = 'epACTIVE01' ; endTime = $script:jstNow.AddDays(20) }
			) | Export-Csv -LiteralPath $script:listFilePath -Encoding UTF8
			Get-LinkFromDownloadList | Should -Be @('epACTIVE01')
		}
	}

	Context 'Format-ListRecord' {
		BeforeEach {
			$script:testVideoInfo = [PSCustomObject]@{
				seriesName = 'テスト番組' ; seriesID = 'sr1' ; seriesPageURL = 'https://tver.jp/series/sr1'
				seasonName = 'シーズン1' ; seasonID = 'ss1' ; episodeNum = '3' ; episodeName = '第3話'
				episodeID = 'epAAAAAAAA' ; episodePageURL = 'https://tver.jp/episodes/epAAAAAAAA'
				mediaName = 'テスト局' ; providerName = 'テスト提供' ; broadcastDate = '10/24(土) 放送分' ; endTime = '2026/11/01 00:00'
				keyword = 'k' ; ignoreWord = '' ; descriptionText = '説明文です'
			}
		}
		It 'ビデオ情報をダウンロードリストの列に対応付ける' {
			$script:extractDescTextToList = $false
			$r = Format-ListRecord $script:testVideoInfo
			$r.seriesName | Should -Be 'テスト番組'
			$r.episodeNo | Should -Be '3'
			$r.episodeID | Should -Be 'epAAAAAAAA'
			$r.media | Should -Be 'テスト局'
			$r.provider | Should -Be 'テスト提供'
			$r.keyword | Should -Be 'k'
		}
		It '説明文の出力が無効なら、説明文の列は空にする' {
			$script:extractDescTextToList = $false
			(Format-ListRecord $script:testVideoInfo).descriptionText | Should -Be ''
		}
		It '説明文の出力が有効なら、説明文を含める' {
			$script:extractDescTextToList = $true
			(Format-ListRecord $script:testVideoInfo).descriptionText | Should -Be '説明文です'
		}
		It 'ダウンロードリストのヘッダーと同じ列の並びになる' {
			$script:extractDescTextToList = $true
			(Format-ListRecord $script:testVideoInfo).PSObject.Properties.Name -join ',' | Should -Be (($script:listHeader -replace '"', '') )
		}
	}

	Context 'Read-KeywordList' {
		It '先頭に空白やタブがあるコメントの行も、読み飛ばすこと' {
			[IO.File]::WriteAllText($script:keywordFilePath, " # コメント`n`t#コメント`n　`nドラマ`t#x`n")
			Read-KeywordList | Should -Be @("ドラマ`t#x")
		}
		It 'コメント行と空行を除き、キーワードだけを返す' {
			Set-Content -LiteralPath $script:keywordFilePath -Encoding UTF8 -Value @('# コメント', '', 'tag/ドラマ', '   ', 'series/sr1', '#tag/無効', 'episodes/epAAAAAAAA')
			Read-KeywordList | Should -Be @('tag/ドラマ', 'series/sr1', 'episodes/epAAAAAAAA')
		}
		It 'ファイルがない場合は例外にする' {
			{ Read-KeywordList } | Should -Throw
		}
	}
}

#----------------------------------------------------------------------
# ダウンロード済み・リスト登録済みの番組の除外
#----------------------------------------------------------------------
Describe 'ダウンロード済み・リスト登録済みの番組の除外' {
	BeforeAll {
		$script:matchSaved = @{}
		foreach ($n in 'listFilePath', 'listLockFilePath', 'histFilePath', 'histLockFilePath', 'redownloadWhenSubtitleAdded') {
			$script:matchSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		$script:matchListHeader = '"episodeID","seriesName"'
		$script:matchHistHeader = '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated","subtitle"'
		function script:Get-TestMatchHistRow { Param ([String]$Id) return ('"https://tver.jp/episodes/{0}"' -f $Id) + (',""' * 7) + ',"2026-01-01 00:00:00"' + (',""' * 3) + ',"1",""' }
	}
	AfterAll {
		foreach ($n in $script:matchSaved.Keys) {
			if ('__unset__' -eq $script:matchSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:matchSaved[$n] }
		}
	}
	BeforeEach {
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		$script:redownloadWhenSubtitleAdded = $false
		$script:matchTestDir = Join-Path $TestDrive ('match{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:matchTestDir -Force | Out-Null
		$script:listFilePath = Join-Path $script:matchTestDir 'list.csv'
		$script:listLockFilePath = Join-Path $script:matchTestDir 'list.lock'
		$script:histFilePath = Join-Path $script:matchTestDir 'history.csv'
		$script:histLockFilePath = Join-Path $script:matchTestDir 'history.lock'
		Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @($script:matchListHeader, '"epAAAAAAAA","s1"', '"#epBBBBBBBB","s2"')
	}

	Context 'Invoke-ListMatchCheck' {
		It 'ダウンロードリストにない番組だけを返し、登録済みの件数を数える(#で始まる対象外の番組も登録済みとして扱う)' {
			$videoLinks, $processedCount = Invoke-ListMatchCheck -resultLinks @('epAAAAAAAA', 'epBBBBBBBB', 'epNEW00001')
			@($videoLinks) | Should -Be @('epNEW00001')
			$processedCount | Should -Be 2
		}
		It 'すべてが未登録なら、すべて返し、件数は0' {
			$videoLinks, $processedCount = Invoke-ListMatchCheck -resultLinks @('epNEW00001', 'epNEW00002')
			@($videoLinks) | Should -Be @('epNEW00001', 'epNEW00002')
			$processedCount | Should -Be 0
		}
		It 'すべてが登録済みなら、何も返さず、件数だけ数える' {
			$videoLinks, $processedCount = Invoke-ListMatchCheck -resultLinks @('epAAAAAAAA', 'epBBBBBBBB')
			@($videoLinks).Count | Should -Be 0
			$processedCount | Should -Be 2
		}
		It 'ダウンロード履歴は見ない(履歴にあってもリストになければ未登録として返す)' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:matchHistHeader, (Get-TestMatchHistRow 'epHIST00001'))
			$videoLinks, $processedCount = Invoke-ListMatchCheck -resultLinks @('epHIST00001')
			@($videoLinks) | Should -Be @('epHIST00001')
			$processedCount | Should -Be 0
		}
		It 'ダウンロードリストが1件だけでも動作する' {
			Set-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value @($script:matchListHeader, '"epAAAAAAAA","s1"')
			$videoLinks, $processedCount = Invoke-ListMatchCheck -resultLinks @('epAAAAAAAA', 'epNEW00001')
			@($videoLinks) | Should -Be @('epNEW00001')
			$processedCount | Should -Be 1
		}
	}

	Context 'Invoke-HistoryAndListMatchCheck' {
		It 'ダウンロードリストにもダウンロード履歴にもない番組だけを返す' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:matchHistHeader, (Get-TestMatchHistRow 'epHIST00001'), (Get-TestMatchHistRow 'epHIST00002'))
			$videoLinks, $processedCount = Invoke-HistoryAndListMatchCheck -resultLinks @('epAAAAAAAA', 'epBBBBBBBB', 'epHIST00001', 'epHIST00002', 'epNEW00001')
			@($videoLinks) | Should -Be @('epNEW00001')
			$processedCount | Should -Be 4
		}
		It 'ダウンロード履歴が1件だけでも動作する' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:matchHistHeader, (Get-TestMatchHistRow 'epHIST00001'))
			$videoLinks, $processedCount = Invoke-HistoryAndListMatchCheck -resultLinks @('epHIST00001', 'epNEW00001')
			@($videoLinks) | Should -Be @('epNEW00001')
			$processedCount | Should -Be 1
		}
		It 'ダウンロード履歴が空でも、ダウンロードリストだけで判定できる' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:matchHistHeader)
			$videoLinks, $processedCount = Invoke-HistoryAndListMatchCheck -resultLinks @('epAAAAAAAA', 'epNEW00001')
			@($videoLinks) | Should -Be @('epNEW00001')
			$processedCount | Should -Be 1
		}
		It '大文字小文字を区別しない(リスト・履歴とも)' {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:matchHistHeader, (Get-TestMatchHistRow 'epHIST00001'))
			$videoLinks, $processedCount = Invoke-HistoryAndListMatchCheck -resultLinks @('EPAAAAAAAA', 'ephist00001', 'epNEW00001')
			@($videoLinks) | Should -Be @('epNEW00001')
			$processedCount | Should -Be 2
		}
	}

	Context '履歴キャッシュあり(リスト作成)' {
		BeforeEach {
			Set-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value @($script:matchHistHeader, (Get-TestMatchHistRow 'epHIST00001'))
			$script:histCacheStamp = Get-HistoryFileStamp
			$script:histCache = @(Get-LatestHistory)
		}
		AfterEach { Remove-Variable -Name histCache, histCacheStamp, histIdSet -Scope Script -ErrorAction SilentlyContinue }
		It 'キャッシュなしと同じ結果を返す' {
			$links, $count = Invoke-HistoryAndListMatchCheck -resultLinks @('epAAAAAAAA', 'epBBBBBBBB', 'epHIST00001', 'epNEW00001')
			@($links) | Should -Be @('epNEW00001')
			$count | Should -Be 3
		}
		It '履歴ファイルを読み直さず、ダウンロード済みIDのHashSetを使い回す' {
			Mock Get-LatestHistory { throw 'should not be called' }
			Invoke-HistoryAndListMatchCheck -resultLinks @('epNEW00001') | Out-Null
			$first = $script:histIdSet
			($first -is [System.Collections.Generic.HashSet[String]]) | Should -BeTrue
			Invoke-HistoryAndListMatchCheck -resultLinks @('epNEW00002') | Out-Null
			[Object]::ReferenceEquals($first, $script:histIdSet) | Should -BeTrue
			Should -Invoke Get-LatestHistory -Times 0 -Exactly
		}
		It '他の処理が履歴ファイルに追記したら、読み直して判定に反映する' {
			Invoke-HistoryAndListMatchCheck -resultLinks @('epNEW00001') | Out-Null
			# * 更新日時の精度が粗くても検知できるよう、サイズも変わる追記で確認する
			Add-Content -LiteralPath $script:histFilePath -Encoding UTF8 -Value (Get-TestMatchHistRow 'epNEW00001')
			$links, $count = Invoke-HistoryAndListMatchCheck -resultLinks @('epNEW00001')
			@($links).Count | Should -Be 0
			$count | Should -Be 1
		}
		It 'ダウンロードリストはキャッシュせず、追加された番組をすぐに登録済みとして扱う' {
			Invoke-HistoryAndListMatchCheck -resultLinks @('epNEW00001') | Out-Null
			Add-Content -LiteralPath $script:listFilePath -Encoding UTF8 -Value '"epNEW00001","s3"'
			$links, $count = Invoke-HistoryAndListMatchCheck -resultLinks @('epNEW00001')
			@($links).Count | Should -Be 0
			$count | Should -Be 1
		}
	}

	Context 'Select-UnregisteredEpisodeID' {
		BeforeAll {
			function script:New-TestIdSet { Param ([String[]]$Ids) $set = [System.Collections.Generic.HashSet[String]]::new([System.StringComparer]::OrdinalIgnoreCase) ; foreach ($id in $Ids) { $set.Add($id) | Out-Null } ; return , $set }
		}
		It 'いずれかの集合に含まれる番組を除き、元の順序のまま返す' {
			$links, $count = Select-UnregisteredEpisodeID -EpisodeLinks @('ep3', 'ep1', 'ep4', 'ep2') -IdSets @((New-TestIdSet 'ep1'), (New-TestIdSet 'ep2'))
			@($links) | Should -Be @('ep3', 'ep4')
			$count | Should -Be 2
		}
		It '両方の集合に含まれる番組も1件として数える' {
			$links, $count = Select-UnregisteredEpisodeID -EpisodeLinks @('ep1') -IdSets @((New-TestIdSet 'ep1'), (New-TestIdSet 'ep1'))
			@($links).Count | Should -Be 0
			$count | Should -Be 1
		}
		It '空の集合や空のリストでも動作する' {
			$links, $count = Select-UnregisteredEpisodeID -EpisodeLinks @('ep1') -IdSets @((New-TestIdSet @()))
			@($links) | Should -Be @('ep1')
			$count | Should -Be 0
			$links, $count = Select-UnregisteredEpisodeID -EpisodeLinks @() -IdSets @((New-TestIdSet 'ep1'))
			@($links).Count | Should -Be 0
			$count | Should -Be 0
		}
	}
}

#----------------------------------------------------------------------
# リネームに失敗したファイルの削除(#297)
# * ファイルの検索にcmd(Windows)またはfind(それ以外)を使うため、Linux/macOSでのみ検証する
#----------------------------------------------------------------------
Describe 'Remove-UnRenamedTempFile(#297)' {
	BeforeAll {
		$script:unrenSaved = @{}
		foreach ($n in 'deleteUnrenamedFile', 'downloadBaseDir') {
			$script:unrenSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
	}
	AfterAll {
		foreach ($n in $script:unrenSaved.Keys) {
			if ('__unset__' -eq $script:unrenSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:unrenSaved[$n] }
		}
	}
	BeforeEach {
		$script:unrenDir = Join-Path $TestDrive ('unren{0}' -f [Guid]::NewGuid().ToString('N'))
		# * Windowsでは、dirの出力が文字コードに依存するため、サブフォルダ名は英数字にする
		$script:unrenSub = Join-Path $script:unrenDir $(if ($IsWindows) { 'drama' } else { 'ドラマ' })
		New-Item -ItemType Directory -Path $script:unrenSub -Force | Out-Null
		$script:downloadBaseDir = $script:unrenDir
		$script:unrenTargets = @((Join-Path $script:unrenSub 'epa1b2c3d4.mp4'), (Join-Path $script:unrenDir 'epz9y8x7w6.ts'), (Join-Path $script:unrenSub 'epa1b2c3d4e.mp4'))	# IDは10文字と11文字がある
		$script:unrenKeeps = @((Join-Path $script:unrenSub '番組 第1話.mp4'), (Join-Path $script:unrenDir 'episode.mp4'), (Join-Path $script:unrenSub 'epshort.mp4'), (Join-Path $script:unrenSub 'epa1b2c3d4e5.mp4'), (Join-Path $script:unrenSub 'episode001.mp4'), (Join-Path $script:unrenSub 'episode0001.mp4'))
		foreach ($f in ($script:unrenTargets + $script:unrenKeeps)) { Set-Content -LiteralPath $f -Value 'x' -NoNewline }
	}

	It '削除する設定(既定)では、エピソードIDのままのファイルを削除し、通常のファイルは残す' {
		$script:deleteUnrenamedFile = $true
		$out = @(Remove-UnRenamedTempFile 3>&1)
		foreach ($f in $script:unrenTargets) { Test-Path -LiteralPath $f | Should -BeFalse }
		foreach ($f in $script:unrenKeeps) { Test-Path -LiteralPath $f | Should -BeTrue }
		$out | Should -Contain $script:msg.DeleteFilesFailedToRename
	}
	It '削除しない設定では、ファイルを削除せず、残したファイルごとに警告を出す' {
		$script:deleteUnrenamedFile = $false
		$out = @(Remove-UnRenamedTempFile 3>&1)
		foreach ($f in ($script:unrenTargets + $script:unrenKeeps)) { Test-Path -LiteralPath $f | Should -BeTrue }
		$warnings = @($out.Where({ $_ -is [Management.Automation.WarningRecord] }))
		$warnings.Count | Should -Be 3
		foreach ($f in $script:unrenTargets) { ($warnings.Message -join "`n") | Should -Match ([regex]::Escape((Split-Path -Leaf $f))) }
	}
	It '削除しない設定では、「削除しています」というメッセージを出さない' {
		$script:deleteUnrenamedFile = $false
		$out = @(Remove-UnRenamedTempFile 3>&1)
		$out | Should -Not -Contain $script:msg.DeleteFilesFailedToRename
	}
	It '削除しない設定で対象のファイルがなければ、何も警告しない' {
		$script:deleteUnrenamedFile = $false
		foreach ($f in $script:unrenTargets) { Remove-Item -LiteralPath $f -Force }
		@(Remove-UnRenamedTempFile 3>&1).Where({ $_ -is [Management.Automation.WarningRecord] }).Count | Should -Be 0
	}
	It '-WhatIfでは、削除する設定でも削除しない' {
		$script:deleteUnrenamedFile = $true
		Remove-UnRenamedTempFile -WhatIf | Out-Null
		foreach ($f in $script:unrenTargets) { Test-Path -LiteralPath $f | Should -BeTrue }
	}
}

#----------------------------------------------------------------------
# ダウンロードスケジュールに合わせた一時停止
#----------------------------------------------------------------------
Describe 'Suspend-Process' {
	BeforeAll {
		$script:spSaved = @{}
		foreach ($n in 'scheduleStop', 'stopSchedule') {
			$script:spSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
	}
	AfterAll {
		foreach ($n in $script:spSaved.Keys) {
			if ('__unset__' -eq $script:spSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:spSaved[$n] }
		}
	}
	BeforeEach {
		$script:scheduleStop = $true
		$script:stopSchedule = @{ 'Mon' = @(10) ; 'Sat' = @(23) }
		$script:spNow = [DateTime]'2026-10-26 10:30:00'	# 月曜日
		Mock Get-Date { $script:spNow }
		Mock Start-Sleep { $script:spNow = $script:spNow.AddSeconds($Seconds) }	# 待機した分だけ時刻を進める
	}
	It 'スケジュール停止が無効なら、待機しない' {
		$script:scheduleStop = $false
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 0 -Exactly
	}
	It '停止時間帯なら、次の正時まで待機し、停止時間外になったら戻ること' {
		$out = @(Suspend-Process)
		Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 1800 }
		$out.Count | Should -Be 1	# 待機中のメッセージを1回表示
		$script:spNow | Should -Be ([DateTime]'2026-10-26 11:00:00')
	}
	It '停止時間帯でなければ、待機しない' {
		$script:stopSchedule = @{ 'Mon' = @(9) }
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 0 -Exactly
	}
	It '曜日が停止スケジュールになければ、待機しない' {
		$script:stopSchedule = @{ 'Tue' = @(10) }
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 0 -Exactly
	}
	It '停止時間帯が連続する場合は、停止時間外になるまで1時間ずつ待機すること' {
		$script:stopSchedule = @{ 'Mon' = @(10, 11) }
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 2 -Exactly
		Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 1800 }
		Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 3600 }
	}
	It '正時ちょうどなら、1時間待機すること' {
		$script:spNow = [DateTime]'2026-10-26 10:00:00'
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 3600 }
	}
	It '待機秒数は切り上げること' {
		$script:spNow = [DateTime]'2026-10-26 10:59:30.5'
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 30 }
	}
	It '23時台が停止時間帯でも、翌日0時までの時間だけ待機すること' {
		$script:spNow = [DateTime]'2026-10-24 23:30:00'	# 土曜日
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 1800 }
		$script:spNow | Should -Be ([DateTime]'2026-10-25 00:00:00')
	}
	It '日をまたいで停止時間帯が続く場合は、翌日の停止時間帯も考慮すること' {
		$script:stopSchedule = @{ 'Sat' = @(23) ; 'Sun' = @(0, 1) }
		$script:spNow = [DateTime]'2026-10-24 23:30:00'
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 3 -Exactly
		$script:spNow | Should -Be ([DateTime]'2026-10-25 02:00:00')
	}
	It '週をまたいで停止時間帯が続く場合は、日曜の次の月曜の停止時間帯も考慮すること' {
		$script:stopSchedule = @{ 'Sun' = @(23) ; 'Mon' = @(0) }
		$script:spNow = [DateTime]'2026-10-25 23:30:00'	# 日曜日
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 2 -Exactly
		Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 1800 }
		Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 3600 }
		$script:spNow | Should -Be ([DateTime]'2026-10-26 01:00:00')
	}
	It '停止スケジュールが空のハッシュテーブルなら、待機しない' {
		$script:stopSchedule = @{}
		{ Suspend-Process | Out-Null } | Should -Not -Throw
		Should -Invoke Start-Sleep -Times 0 -Exactly
	}
	It '該当曜日の停止時間帯が空配列なら、待機しない' {
		$script:stopSchedule = @{ 'Mon' = @() }
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 0 -Exactly
	}
	It '24時間すべてが停止時間帯でも、1時間ずつ待機を続け、最終的に停止時間外の曜日で戻ること' {
		$script:stopSchedule = @{ 'Mon' = @(0..23) }
		$script:spNow = [DateTime]'2026-10-26 22:00:00'
		Suspend-Process | Out-Null
		Should -Invoke Start-Sleep -Times 2 -Exactly
		$script:spNow | Should -Be ([DateTime]'2026-10-27 00:00:00')	# 火曜日は停止対象外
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
	It 'プロセスが0になるまで、60秒ごとに確認し、プロセス数を表示すること' {
		$script:wdcQueue = [System.Collections.Generic.Queue[Int32]]::new([Int32[]]@(3, 2, 0))
		Mock Get-YtdlProcessCount { $script:wdcQueue.Dequeue() }
		Wait-DownloadCompletion
		Should -Invoke Start-Sleep -Times 2 -Exactly -ParameterFilter { $Seconds -eq 60 }
		Should -Invoke Write-Information -Times 2 -Exactly
		Should -Invoke Get-YtdlProcessCount -Times 3 -Exactly
	}
}

Describe 'Wait-DownloadProcess' {
	BeforeEach {
		Mock Start-Sleep {}
		Mock Get-YtdlProcessCount { $script:wdpYtdl.Dequeue() }
		Mock Get-FfmpegProcessCount { $script:wdpFfmpeg.Dequeue() }
	}
	It 'yt-dlpもffmpegもなければ、待機も表示もしない' {
		$script:wdpYtdl = [System.Collections.Generic.Queue[Int32]]::new([Int32[]]@(0))
		$script:wdpFfmpeg = [System.Collections.Generic.Queue[Int32]]::new([Int32[]]@(0))
		$out = @(Wait-DownloadProcess)
		$out.Count | Should -Be 0
		Should -Invoke Start-Sleep -Times 0 -Exactly
	}
	It 'yt-dlpとffmpegの合計数を表示し、60秒ごとに確認して、両方0になったら終了すること' {
		$script:wdpYtdl = [System.Collections.Generic.Queue[Int32]]::new([Int32[]]@(2, 0))
		$script:wdpFfmpeg = [System.Collections.Generic.Queue[Int32]]::new([Int32[]]@(1, 0))
		$out = @(Wait-DownloadProcess)
		$out.Count | Should -Be 1
		$out[0] | Should -Be ($script:msg.WaitingDownloadProcess -f 3)
		Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 60 }
	}
	It 'yt-dlpが先に終わっても、ffmpegが残っている間は待機を続けること' {
		$script:wdpYtdl = [System.Collections.Generic.Queue[Int32]]::new([Int32[]]@(1, 0, 0))
		$script:wdpFfmpeg = [System.Collections.Generic.Queue[Int32]]::new([Int32[]]@(0, 1, 0))
		Wait-DownloadProcess | Out-Null
		Should -Invoke Start-Sleep -Times 2 -Exactly
	}
}

#----------------------------------------------------------------------
# 移動に失敗したファイルの削除(作業フォルダ)
#----------------------------------------------------------------------
Describe 'Remove-UnMovedTempFile' {
	BeforeAll {
		$script:unmSaved = if (Test-Path Variable:Script:downloadWorkDir) { $script:downloadWorkDir } else { '__unset__' }
	}
	AfterAll {
		if ('__unset__' -eq $script:unmSaved) { Remove-Variable -Name downloadWorkDir -Scope Script -ErrorAction SilentlyContinue }
		else { $script:downloadWorkDir = $script:unmSaved }
	}
	BeforeEach {
		Mock Write-Information {}
		$script:downloadWorkDir = Join-Path $TestDrive ('unm{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path (Join-Path $script:downloadWorkDir 'sub') -Force | Out-Null
		$script:unmTargets = @('epa1b2c3d4.mp4', 'epa1b2c3d4.ts', 'epa1b2c3d4.f137.mp4', 'epz9y8x7w6.temp.ts', 'epa1b2c3d4e.mp4', 'epa1b2c3d4e.f137.mp4')	# IDは10文字と11文字がある
		$script:unmKeeps = @('番組 第1話.mp4', 'episode.mp4', 'epshort.mp4', 'epa1b2c3d4.mp4.part', 'epa1b2c3d4.jpg', 'epa1b2c3d4.mkv', 'epa1b2c3d4e5.mp4', 'episode001.mp4', 'episode0001.mp4')
		foreach ($f in ($script:unmTargets + $script:unmKeeps)) { Set-Content -LiteralPath (Join-Path $script:downloadWorkDir $f) -Value 'x' -NoNewline }
		Set-Content -LiteralPath (Join-Path $script:downloadWorkDir 'sub/epa1b2c3d4.mp4') -Value 'x' -NoNewline	# サブフォルダは対象外
	}
	It 'エピソードIDのままの.mp4/.tsだけを削除し、それ以外のファイルは残すこと' {
		Remove-UnMovedTempFile
		foreach ($f in $script:unmTargets) { Test-Path -LiteralPath (Join-Path $script:downloadWorkDir $f) | Should -BeFalse -Because $f }
		foreach ($f in $script:unmKeeps) { Test-Path -LiteralPath (Join-Path $script:downloadWorkDir $f) | Should -BeTrue -Because $f }
		Should -Invoke Write-Information -Times 6 -Exactly
	}
	It 'サブフォルダの中のファイルは削除しないこと' {
		Remove-UnMovedTempFile
		Test-Path -LiteralPath (Join-Path $script:downloadWorkDir 'sub/epa1b2c3d4.mp4') | Should -BeTrue
	}
	It '-WhatIfでは削除しないこと' {
		Remove-UnMovedTempFile -WhatIf
		foreach ($f in $script:unmTargets) { Test-Path -LiteralPath (Join-Path $script:downloadWorkDir $f) | Should -BeTrue -Because $f }
	}
	It '対象のファイルがなければ、例外にならず何もしないこと' {
		foreach ($f in $script:unmTargets) { Remove-Item -LiteralPath (Join-Path $script:downloadWorkDir $f) }
		{ Remove-UnMovedTempFile } | Should -Not -Throw
		Should -Invoke Write-Information -Times 0 -Exactly
	}
	It '作業フォルダが空でも、例外にならないこと' {
		Get-ChildItem -LiteralPath $script:downloadWorkDir -Recurse -File | Remove-Item
		{ Remove-UnMovedTempFile } | Should -Not -Throw
	}
}

#----------------------------------------------------------------------
# ファイル・ディレクトリの存在チェック
#----------------------------------------------------------------------
Describe 'Invoke-TverrecPathCheck' {
	BeforeEach {
		Mock Write-Warning {}
		$script:pcDir = Join-Path $TestDrive ('pc{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:pcDir -Force | Out-Null
		$script:pcSample = Join-Path $script:pcDir 'sample.conf'
		Set-Content -LiteralPath $script:pcSample -Value 'sample' -NoNewline
	}
	It 'ディレクトリが存在すれば、何もしないこと' {
		{ Invoke-TverrecPathCheck -Path $script:pcDir -errorMessage 'ディレクトリ' } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It 'ファイルが存在すれば、サンプルがあっても上書きしないこと' {
		$target = Join-Path $script:pcDir 'target.conf'
		Set-Content -LiteralPath $target -Value 'mine' -NoNewline
		Invoke-TverrecPathCheck -Path $target -errorMessage 'ファイル' -isFile -sampleFilePath $script:pcSample
		[IO.File]::ReadAllText($target) | Should -Be 'mine'
	}
	It 'ディレクトリが存在せずサンプルもなければ、例外にすること' {
		{ Invoke-TverrecPathCheck -Path (Join-Path $script:pcDir 'nodir') -errorMessage '保存先' } | Should -Throw -ExpectedMessage ($script:msg.NotExist -f '保存先')
	}
	It 'ファイルが存在せずサンプルもなければ、例外にすること' {
		{ Invoke-TverrecPathCheck -Path (Join-Path $script:pcDir 'no.conf') -errorMessage '設定' -isFile } | Should -Throw -ExpectedMessage ($script:msg.NotExist -f '設定')
	}
	It 'サンプルのパスが指定されていても、サンプル自体がなければ例外にすること' {
		{ Invoke-TverrecPathCheck -Path (Join-Path $script:pcDir 'no.conf') -errorMessage '設定' -isFile -sampleFilePath (Join-Path $script:pcDir 'nosample') } | Should -Throw
	}
	It 'ファイルを指定したのにディレクトリしかなければ、存在しないものとして扱うこと' {
		{ Invoke-TverrecPathCheck -Path $script:pcDir -errorMessage '設定' -isFile } | Should -Throw
	}
	It '直し方を指定すると、探した場所と直し方とWikiのリンクを付けた例外にすること' {
		$target = Join-Path $script:pcDir 'nodir'
		$err = $null
		try { Invoke-TverrecPathCheck -Path $target -errorMessage '保存先' -fix '直し方の説明' -wikiPage '基本的な設定' } catch { $err = $_ }
		Test-GuidedError $err | Should -BeTrue
		$lines = $err.Exception.Message -split "`n"
		$lines[0] | Should -Be ($script:msg.NotExist -f '保存先')
		$lines[1] | Should -BeLike ('*{0}' -f $target)
		$lines[2] | Should -BeLike '*直し方の説明'
		$lines[3] | Should -BeLike '*https://github.com/dongaba/TVerRec/wiki/%*'
	}
	It '-continueを指定すると、存在しなくても警告だけで続行し、何も作らないこと' {
		$target = Join-Path $script:pcDir 'nodir'
		{ Invoke-TverrecPathCheck -Path $target -errorMessage '保存先' -continue $true } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 1 -Exactly
		Test-Path -LiteralPath $target | Should -BeFalse
	}
	It 'ファイルが存在せずサンプルがあれば、サンプルをコピーして作成すること' {
		$target = Join-Path $script:pcDir 'new.conf'
		Invoke-TverrecPathCheck -Path $target -errorMessage '設定' -isFile -sampleFilePath $script:pcSample
		[IO.File]::ReadAllText($target) | Should -Be 'sample'
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
}

#----------------------------------------------------------------------
# 設定で指定したファイル・ディレクトリの存在チェック
#----------------------------------------------------------------------
Describe 'Invoke-RequiredFileCheck' {
	BeforeAll {
		$script:rfNames = @('downloadBaseDir', 'downloadWorkDir', 'saveBaseDir', 'saveBaseDirArray', 'ytdlPath', 'ffmpegPath', 'ffprobePath', 'keywordFilePath', 'keywordFileSamplePath', 'ignoreFilePath', 'ignoreFileSamplePath', 'histFilePath', 'histFileSamplePath', 'listFilePath', 'listFileSamplePath', 'redownloadWhenSubtitleAdded')
		$script:rfSaved = @{}
		foreach ($n in $script:rfNames) {
			$script:rfSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
	}
	AfterAll {
		foreach ($n in $script:rfSaved.Keys) {
			if ('__unset__' -eq $script:rfSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:rfSaved[$n] }
		}
	}
	BeforeEach {
		Mock Write-Warning {}
		Mock Add-HistorySubtitleColumn { 'Exists' }
		$root = Join-Path $TestDrive ('rf{0}' -f [Guid]::NewGuid().ToString('N'))
		$script:rfRoot = $root
		foreach ($d in 'download', 'work', 'save1', 'save2') { New-Item -ItemType Directory -Path (Join-Path $root $d) -Force | Out-Null }
		foreach ($f in 'ytdl', 'ffmpeg', 'ffprobe', 'keyword.conf', 'ignore.conf', 'history.csv', 'list.csv', 'keyword.sample', 'ignore.sample', 'history.sample', 'list.sample') {
			Set-Content -LiteralPath (Join-Path $root $f) -Value ('content of {0}' -f $f) -NoNewline
		}
		$script:downloadBaseDir = Join-Path $root 'download'
		$script:downloadWorkDir = Join-Path $root 'work'
		$script:saveBaseDir = ''
		$script:ytdlPath = Join-Path $root 'ytdl'
		$script:ffmpegPath = Join-Path $root 'ffmpeg'
		$script:ffprobePath = Join-Path $root 'ffprobe'
		$script:keywordFilePath = Join-Path $root 'keyword.conf' ; $script:keywordFileSamplePath = Join-Path $root 'keyword.sample'
		$script:ignoreFilePath = Join-Path $root 'ignore.conf' ; $script:ignoreFileSamplePath = Join-Path $root 'ignore.sample'
		$script:histFilePath = Join-Path $root 'history.csv' ; $script:histFileSamplePath = Join-Path $root 'history.sample'
		$script:listFilePath = Join-Path $root 'list.csv' ; $script:listFileSamplePath = Join-Path $root 'list.sample'
		$script:redownloadWhenSubtitleAdded = $true
	}
	It '必要なファイルとディレクトリがそろっていれば、例外にならず警告も出ないこと' {
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It 'ダウンロード先と作業ディレクトリの末尾の区切り文字を取り除くこと' {
		$script:downloadBaseDir = (Join-Path $script:rfRoot 'download') + '/'
		$script:downloadWorkDir = (Join-Path $script:rfRoot 'work') + '/'
		Invoke-RequiredFileCheck | Out-Null
		$script:downloadBaseDir | Should -Be (Join-Path $script:rfRoot 'download')
		$script:downloadWorkDir | Should -Be (Join-Path $script:rfRoot 'work')
	}
	It 'ダウンロード先が未設定なら、例外にすること' {
		$script:downloadBaseDir = ''
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage (($script:msg.DirNotSpecified -f $script:msg.DownloadDir) + '*')
	}
	It 'ダウンロード先が存在しなければ、例外にすること' {
		$script:downloadBaseDir = Join-Path $script:rfRoot 'nodownload'
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage (($script:msg.NotExist -f $script:msg.DownloadDir) + '*')
	}
	It '作業ディレクトリが未設定なら、例外にすること' {
		$script:downloadWorkDir = ''
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage (($script:msg.DirNotSpecified -f $script:msg.WorkDir) + '*')
	}
	It '作業ディレクトリがダウンロード先と同じなら、例外にすること' {
		$script:downloadWorkDir = $script:downloadBaseDir
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage ($script:msg.WorkDirOverlap -f $script:downloadBaseDir, $script:downloadBaseDir)
	}
	It '作業ディレクトリがダウンロード先を含むフォルダなら、例外にすること' {
		$script:downloadWorkDir = $script:rfRoot
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage ($script:msg.WorkDirOverlap -f $script:rfRoot, $script:downloadBaseDir)
	}
	It '番組移動先は「;」区切りで複数指定でき、空白や末尾の区切り文字を取り除くこと' {
		$s1 = Join-Path $script:rfRoot 'save1' ; $s2 = Join-Path $script:rfRoot 'save2'
		$script:saveBaseDir = ('{0} ; {1}/' -f $s1, $s2)
		Invoke-RequiredFileCheck | Out-Null
		$script:saveBaseDirArray | Should -Be @($s1, $s2)
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '番組移動先が存在しなくても、警告だけで続行すること' {
		$script:saveBaseDir = ('{0};{1}' -f (Join-Path $script:rfRoot 'save1'), (Join-Path $script:rfRoot 'nosave'))
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 1 -Exactly
	}
	It 'youtube-dlの実行ファイルがなければ、例外にすること' {
		$script:ytdlPath = Join-Path $script:rfRoot 'noytdl'
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage (($script:msg.NotExist -f 'youtube-dl') + '*')
	}
	It 'ffmpegまたはffprobeの実行ファイルがなければ、例外にすること' {
		$script:ffmpegPath = Join-Path $script:rfRoot 'noffmpeg'
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage (($script:msg.NotExist -f 'ffmpeg') + '*')
	}
	It 'ffprobeの実行ファイルがなければ、例外にすること' {
		$script:ffprobePath = Join-Path $script:rfRoot 'noffprobe'
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage (($script:msg.NotExist -f 'ffprobe') + '*')
	}
	It 'フォルダやツールがないときの例外には、探した場所と、直す設定またはファイル名を含めること' {
		$script:downloadBaseDir = Join-Path $script:rfRoot 'nodownload'
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage ('*{0}*$script:downloadBaseDir*' -f $script:downloadBaseDir)
		$script:downloadBaseDir = Join-Path $script:rfRoot 'download'
		$script:ffmpegPath = Join-Path $script:rfRoot 'noffmpeg'
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage ('*{0}*noffmpeg*' -f $script:ffmpegPath)
	}
	It 'キーワード・無視・履歴・リストのファイルがなければ、サンプルからコピーして作成すること' {
		foreach ($f in 'keyword.conf', 'ignore.conf', 'history.csv', 'list.csv') { Remove-Item -LiteralPath (Join-Path $script:rfRoot $f) }
		Invoke-RequiredFileCheck | Out-Null
		[IO.File]::ReadAllText($script:keywordFilePath) | Should -Be 'content of keyword.sample'
		[IO.File]::ReadAllText($script:ignoreFilePath) | Should -Be 'content of ignore.sample'
		[IO.File]::ReadAllText($script:histFilePath) | Should -Be 'content of history.sample'
		[IO.File]::ReadAllText($script:listFilePath) | Should -Be 'content of list.sample'
	}
	It '既存のキーワードファイルは、サンプルで上書きしないこと' {
		Invoke-RequiredFileCheck | Out-Null
		[IO.File]::ReadAllText($script:keywordFilePath) | Should -Be 'content of keyword.conf'
	}
	It 'ファイルもサンプルもなければ、例外にすること' {
		Remove-Item -LiteralPath $script:keywordFilePath
		Remove-Item -LiteralPath $script:keywordFileSamplePath
		{ Invoke-RequiredFileCheck | Out-Null } | Should -Throw -ExpectedMessage ($script:msg.NotExist -f $script:msg.KeywordFile)
	}
	It '履歴に字幕の列を追加したときは、そのメッセージを表示すること' {
		Mock Add-HistorySubtitleColumn { 'Added' }
		$out = @(Invoke-RequiredFileCheck)
		$out | Should -Contain $script:msg.HistorySubtitleColumnAdded
		$script:redownloadWhenSubtitleAdded | Should -BeTrue
	}
	It '履歴に字幕の列を追加できなかったときは、警告を出し、字幕追加時の再ダウンロードを無効にすること' {
		Mock Add-HistorySubtitleColumn { 'Failed' }
		Invoke-RequiredFileCheck | Out-Null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.HistorySubtitleColumnAddFailed }
		$script:redownloadWhenSubtitleAdded | Should -BeFalse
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
			$p | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value {} -PassThru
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
			($FilePath -eq 'ffmpeg-x') -and ($ArgumentList -eq '-i a') -and ($RedirectStandardError -eq $script:ffmpegErrorLogPath) -and $PassThru -and $Wait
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
		Invoke-IntegrityCheck -videoHist $script:icVideoHist | Out-Null
		(& $script:icGetExported) | Should -Be @('2', '3')
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.ValidationNG }
		Test-Path -LiteralPath $script:icVideo | Should -BeFalse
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
		Update-MissingVideoHistory -VideoHists $hists | Out-Null
		$exported = @(& $script:umGetExported)
		$exported.Count | Should -Be 2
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

Describe 'Resolve-ExistingPath' {
	BeforeEach {
		$script:rdRoot = Join-Path $TestDrive ('rd{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:rdRoot -Force | Out-Null
		$script:rdName = 'ハヤブサ消防団'
		$script:rdNfc = $script:rdName.Normalize([System.Text.NormalizationForm]::FormC)
		$script:rdNfd = $script:rdName.Normalize([System.Text.NormalizationForm]::FormD)
	}
	It 'そのままのパスが存在すれば、そのパスを返すこと' {
		New-Item -ItemType Directory -Path (Join-Path $script:rdRoot $script:rdNfc) | Out-Null
		$path = ('{0}/{1}' -f $script:rdRoot.Replace('\', '/'), $script:rdNfc)
		Resolve-ExistingPath -Path $path | Should -BeExactly $path
	}
	It '合成形式(NFC)で指定され、分解形式(NFD)のディレクトリだけが存在するときは、実在するNFDのパスを返すこと' {
		New-Item -ItemType Directory -Path (Join-Path $script:rdRoot $script:rdNfd) | Out-Null
		$path = ('{0}/{1}' -f $script:rdRoot.Replace('\', '/'), $script:rdNfc)
		# * 存在確認が通る環境でも、一覧に出てくる実在の名前(NFD)のパスを返す
		Resolve-ExistingPath -Path $path | Should -BeExactly ('{0}/{1}' -f $script:rdRoot.Replace('\', '/'), $script:rdNfd)
	}
	It '分解形式(NFD)で指定され、合成形式(NFC)のディレクトリだけが存在するときは、実在するNFCのパスを返すこと' {
		New-Item -ItemType Directory -Path (Join-Path $script:rdRoot $script:rdNfc) | Out-Null
		$path = ('{0}/{1}' -f $script:rdRoot.Replace('\', '/'), $script:rdNfd)
		Resolve-ExistingPath -Path $path | Should -BeExactly ('{0}/{1}' -f $script:rdRoot.Replace('\', '/'), $script:rdNfc)
	}
	It '同じ名前のディレクトリがなければ、指定のパスをそのまま返すこと' {
		New-Item -ItemType Directory -Path (Join-Path $script:rdRoot '別の番組') | Out-Null
		$path = ('{0}/{1}' -f $script:rdRoot.Replace('\', '/'), $script:rdNfc)
		Resolve-ExistingPath -Path $path | Should -BeExactly $path
	}
	It '同じ名前のファイルがなくても、親ディレクトリが実在する名前(NFD)なら、それを使ったパスを返すこと' {
		New-Item -ItemType Directory -Path (Join-Path $script:rdRoot $script:rdNfd) | Out-Null
		$path = ('{0}/{1}/new.mp4' -f $script:rdRoot.Replace('\\', '/'), $script:rdNfc)
		Resolve-ExistingPath -Path $path | Should -BeExactly ('{0}/{1}/new.mp4' -f $script:rdRoot.Replace('\\', '/'), $script:rdNfd)
	}
	It '親ディレクトリが存在しなければ、指定のパスをそのまま返すこと' {
		$path = ('{0}/no-parent/{1}' -f $script:rdRoot.Replace('\', '/'), $script:rdNfc)
		Resolve-ExistingPath -Path $path | Should -BeExactly $path
	}
	It '同じ名前のファイルも、実在する名前のパスに解決すること' {
		Set-Content -LiteralPath (Join-Path $script:rdRoot $script:rdNfd) -Value 'x' -NoNewline
		$path = ('{0}/{1}' -f $script:rdRoot.Replace('\\', '/'), $script:rdNfc)
		Resolve-ExistingPath -Path $path | Should -BeExactly ('{0}/{1}' -f $script:rdRoot.Replace('\\', '/'), $script:rdNfd)
	}
	It '階層のすべてがNFDで存在するときも、ファイルまで実在する名前のパスに解決すること' {
		$dirNfd = Join-Path $script:rdRoot $script:rdNfd
		New-Item -ItemType Directory -Path $dirNfd | Out-Null
		$fileNfd = 'ガイドの番組.mp4'.Normalize([System.Text.NormalizationForm]::FormD)
		Set-Content -LiteralPath (Join-Path $dirNfd $fileNfd) -Value 'x' -NoNewline
		$path = ('{0}/{1}/{2}' -f $script:rdRoot.Replace('\\', '/'), $script:rdNfc, 'ガイドの番組.mp4'.Normalize([System.Text.NormalizationForm]::FormC))
		$resolved = Resolve-ExistingPath -Path $path
		Test-Path -LiteralPath $resolved -PathType Leaf | Should -BeTrue
	}
}

Describe 'Read-IgnoreList' {
	BeforeAll {
		$script:ril = @{}
		foreach ($n in 'ignoreFilePath', 'ignoreLockFilePath') { $script:ril[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' } }
	}
	AfterAll {
		foreach ($n in $script:ril.Keys) {
			if ('__unset__' -eq $script:ril[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:ril[$n] }
		}
	}
	BeforeEach {
		$dir = Join-Path $TestDrive ('ril{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $dir -Force | Out-Null
		$script:ignoreFilePath = Join-Path $dir 'ignore.conf'
		$script:ignoreLockFilePath = Join-Path $dir 'ignore.lock'
		Mock Wait-FileLock {}
		Mock Unlock-File {}
	}
	It 'コメント行(;)と空行・空白だけの行を除き、番組名だけを順に返すこと' {
		[IO.File]::WriteAllText($script:ignoreFilePath, "; コメント`n番組A`n`n   `n;番組B`n番組C`n", [Text.UTF8Encoding]::new($false))
		@(Read-IgnoreList) | Should -Be @('番組A', '番組C')
	}
	It '番組が1件だけでも、@()で包めば配列として扱えること' {
		[IO.File]::WriteAllText($script:ignoreFilePath, "番組A`n", [Text.UTF8Encoding]::new($false))
		$r = @(Read-IgnoreList)
		$r.Count | Should -Be 1
		$r[0] | Should -BeExactly '番組A'
	}
	It '有効な行がなければ、空を返すこと' {
		[IO.File]::WriteAllText($script:ignoreFilePath, "; コメントだけ`n`n", [Text.UTF8Encoding]::new($false))
		@(Read-IgnoreList).Count | Should -Be 0
	}
	It '先頭が空白の行はコメントとして扱わず、そのまま返すこと' {
		[IO.File]::WriteAllText($script:ignoreFilePath, " ;番組A`n", [Text.UTF8Encoding]::new($false))
		@(Read-IgnoreList) | Should -Be @(' ;番組A')
	}
	It 'ファイルのロックを取得して、処理後に解放すること' {
		[IO.File]::WriteAllText($script:ignoreFilePath, "番組A`n", [Text.UTF8Encoding]::new($false))
		Read-IgnoreList | Out-Null
		Should -Invoke Wait-FileLock -Times 1 -Exactly
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
	It '読み込みに失敗したときは、読み込み失敗として例外にし、ロックも解放すること' {
		Mock Get-Content { throw 'disk error' }
		{ Read-IgnoreList } | Should -Throw -ExpectedMessage ($script:msg.LoadFailed -f $script:msg.IgnoreFile)
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
	It 'ファイルがなければ、読み込み失敗として例外にし、ロックも解放すること' {
		# * Get-Contentの「パスが存在しない」エラーは-ErrorAction Stopがないと例外にならず、catchに入らず空を返していた
		{ Read-IgnoreList } | Should -Throw -ExpectedMessage ($script:msg.LoadFailed -f $script:msg.IgnoreFile)
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
}

Describe 'Invoke-VideoDownloadの履歴・ダウンロード対象外・失敗の分岐' {
	BeforeAll {
		$script:vbSaved = @{}
		foreach ($n in 'redownloadWhenSubtitleAdded', 'downloadWhenEpisodeIdChanged', 'embedSubtitle', 'videoContainerFormat', 'histFilePath', 'histLockFilePath', 'histHasSubtitleColumn', 'downloadBaseDir', 'sortVideoBySeries', 'sortVideoByMedia', 'ytdlRandomIp', 'proxyUrl', 'ignoreCache', 'histCache') {
			$script:vbSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		$script:vbDir = Join-Path ([IO.Path]::GetTempPath()) ('TVerRecVb{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:vbDir | Out-Null
		# Get-VideoInfoとShow-VideoInfoはtver_functions.ps1にあり、このテストでは読み込まないため、Mockできるようにスタブを用意する
		if (-not (Get-Command Get-VideoInfo -ErrorAction Ignore)) { function script:Get-VideoInfo { Param ($episodeID) } }
		if (-not (Get-Command Show-VideoInfo -ErrorAction Ignore)) { function script:Show-VideoInfo { Param ($videoInfo) } }
		function script:New-VbVideoInfo {
			Param ([String]$Id)
			[PSCustomObject]@{ episodeID = $Id ; episodePageURL = "https://tver.jp/episodes/$Id" ; seriesPageURL = 'https://tver.jp/series/sr1' ; seriesName = 'テスト番組' ; seasonName = '' ; episodeName = '第1話' ; episodeNum = '1' ; mediaName = 'テスト局' ; broadcastDate = '2026年01月01日放送' ; isSubtitle = $null }
		}
		function script:Add-VbHistoryRow {
			Param ([String]$Id, [String]$RelPath, [String]$Subtitle = '1')
			Add-Content -LiteralPath $script:histFilePath -Value ('"https://tver.jp/episodes/{0}","","k","テスト番組","","第1話","テスト局","b","2026-01-01 00:00:00","d","n.mp4","{1}","1","{2}"' -f $Id, $RelPath, $Subtitle) -Encoding UTF8
		}
		$script:vbHistHeader = '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated","subtitle"'
	}
	AfterAll {
		foreach ($n in $script:vbSaved.Keys) {
			if ('__unset__' -eq $script:vbSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:vbSaved[$n] }
		}
		Remove-Item -LiteralPath $script:vbDir -Recurse -Force -ErrorAction SilentlyContinue
	}
	BeforeEach {
		$script:redownloadWhenSubtitleAdded = $false	# * 既定では字幕の記録・再確認を行わない(字幕の分岐は別のDescribeで確認)
		$script:downloadWhenEpisodeIdChanged = $true
		$script:embedSubtitle = $true
		$script:videoContainerFormat = 'mp4'
		$script:histHasSubtitleColumn = $false
		$script:sortVideoBySeries = $true
		$script:sortVideoByMedia = $false
		$script:ytdlRandomIp = $false
		$script:proxyUrl = ''
		Remove-Variable -Name ignoreCache, histCache, histCacheStamp -Scope Script -ErrorAction SilentlyContinue
		$script:downloadBaseDir = Join-Path $script:vbDir ('dl{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:downloadBaseDir -Force | Out-Null
		$script:histFilePath = Join-Path $script:vbDir ('history{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:histLockFilePath = Join-Path $script:vbDir 'history.lock'
		Set-Content -LiteralPath $script:histFilePath -Value $script:vbHistHeader -Encoding UTF8
		$script:videoInfoToReturn = New-VbVideoInfo 'ep00000001'
		$script:ytdlCalls = 0
		$script:ignoreToReturn = @()
		$tmp = New-VbVideoInfo 'ep00000001'
		Format-VideoFileInfo $tmp
		$script:vbRelPath = $tmp.fileRelPath
		$script:vbFilePath = $tmp.filePath
		Mock Invoke-StatisticsCheck {}
		Mock Show-VideoInfo {}
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Start-Sleep {}
		Mock Write-Warning {}
		Mock Update-IgnoreList {}
		Mock Read-IgnoreList { $script:ignoreToReturn }
		Mock Get-VideoInfo { $script:videoInfoToReturn }
		Mock Invoke-Ytdl { $script:ytdlCalls++ }
		Mock Get-VideoSubtitleStatus { '1' }
	}
	Context '統計用の記録' {
		BeforeEach {
			$script:statsFilePath = Join-Path $script:vbDir ('stats{0}.csv' -f [Guid]::NewGuid().ToString('N'))
			$script:statsLockFilePath = Join-Path $script:vbDir 'stats.lock'
		}
		AfterEach { $script:statsFilePath = '' ; $script:statsLockFilePath = '' }
		It 'ダウンロードを始めた番組を、これまでの履歴に続けて1回だけ記録すること' {
			Add-VbHistoryRow -Id 'ep_old' -RelPath 'd/other.mp4'
			Invoke-VideoDownload -Keyword 'tag/anime' -episodeID 'ep00000001' -Force $false 6>$null
			$script:ytdlCalls | Should -Be 1
			$rows = @(Import-Csv -LiteralPath $script:statsFilePath -Encoding UTF8)
			$rows.event | Should -Be @('download', 'ok', 'download')
			$rows[2].videoPage | Should -Be 'https://tver.jp/episodes/ep00000001'
			$rows[2].keyword | Should -Be 'tag/anime'
			$rows[2].series | Should -Be 'テスト番組'
			$rows[2].media | Should -Be 'テスト局'
		}
		It 'ダウンロード対象外の番組は記録しないこと' {
			$script:ignoreToReturn = @('*テスト番組*')
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			@(Import-Csv -LiteralPath $script:statsFilePath -Encoding UTF8).Count | Should -Be 0
		}
	}
	Context 'エピソードIDが変わったときもダウンロードする設定(downloadWhenEpisodeIdChanged)' {
		It '同名の番組が履歴にあっても、ダウンロード対象外リストに合致すれば、ダウンロードせず対象外として履歴に記録すること' {
			Add-VbHistoryRow -Id 'ep_old' -RelPath $script:vbRelPath
			$script:ignoreToReturn = @('*テスト番組*')
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			$script:ytdlCalls | Should -Be 0
			Should -Invoke Update-IgnoreList -Times 1 -Exactly -ParameterFilter { $ignoreTitle -eq '*テスト番組*' }
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.IgnoreEpisodeAdded }
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 2
			$rows[1].videoName | Should -Be '-- IGNORED --'
			$rows[1].videoPath | Should -Be '-- IGNORED --'
			$rows[1].videoValidated | Should -Be '0'
		}
		It '履歴にも実ファイルにもなくても、ダウンロード対象外リストに合致すれば、ダウンロードせず対象外として履歴に記録すること' {
			$script:ignoreToReturn = @('*テスト番組*')
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			$script:ytdlCalls | Should -Be 0
			Should -Invoke Update-IgnoreList -Times 1 -Exactly
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].videoName | Should -Be '-- IGNORED --'
		}
		It '履歴になくても、実ファイルがあれば、エピソードID変更としてダウンロードすること' {
			New-Item -ItemType File -Path $script:vbFilePath -Force | Out-Null
			$out = @(Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null)
			$out | Should -Contain $script:msg.DownloadEpisodeIdChanged
			$script:ytdlCalls | Should -Be 1
		}
	}
	Context 'エピソードIDが変わったらダウンロードしない設定' {
		BeforeEach { $script:downloadWhenEpisodeIdChanged = $false }
		It '同名の番組が履歴にあれば、ダウンロードせず、検証済みのスキップとして履歴に記録すること' {
			Add-VbHistoryRow -Id 'ep_old' -RelPath $script:vbRelPath
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			$script:ytdlCalls | Should -Be 0
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.DownloadHistExists }
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 2
			$rows[1].videoName | Should -Be '-- SKIPPED --'
			$rows[1].videoValidated | Should -Be '1'
		}
		It '履歴になくても実ファイルがあれば、ダウンロードせず、未検証のスキップとして履歴に記録すること(整合性検証の対象)' {
			New-Item -ItemType File -Path $script:vbFilePath -Force | Out-Null
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			$script:ytdlCalls | Should -Be 0
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.DownloadFileExists }
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows.Count | Should -Be 1
			$rows[0].videoName | Should -Be '-- SKIPPED --'
			$rows[0].videoValidated | Should -Be '0'
		}
		It '履歴にも実ファイルにもなくても、ダウンロード対象外リストに合致すれば、ダウンロードせず対象外として履歴に記録すること' {
			$script:ignoreToReturn = @('*テスト番組*')
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			$script:ytdlCalls | Should -Be 0
			Should -Invoke Update-IgnoreList -Times 1 -Exactly
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows[0].videoName | Should -Be '-- IGNORED --'
			$rows[0].videoPath | Should -Be '-- IGNORED --'
		}
		It '履歴にも実ファイルにもなく、ダウンロード対象外にも合致しなければ、ダウンロードすること' {
			$out = @(Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null)
			$out | Should -Contain $script:msg.DownloadEpisodeAdded
			$script:ytdlCalls | Should -Be 1
			$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
			$rows[0].videoValidated | Should -Be '0'
			$rows[0].videoPath | Should -Be $script:vbRelPath
		}
		It '-Forceなら、履歴にあってもダウンロードすること' {
			Add-VbHistoryRow -Id 'ep_old' -RelPath $script:vbRelPath
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $true 6>$null
			$script:ytdlCalls | Should -Be 1
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 2
		}
	}
	Context '失敗時の動作' {
		It '保存ファイルの相対パスが取得できなければ、警告を出し、履歴に記録せずダウンロードもしないこと' {
			Mock Format-VideoFileInfo {}
			$script:videoInfoToReturn | Add-Member -NotePropertyName fileName -NotePropertyValue 'x.mp4'
			$script:videoInfoToReturn | Add-Member -NotePropertyName fileRelPath -NotePropertyValue ''
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.FileNameRetrievalFailed }
			$script:ytdlCalls | Should -Be 0
			@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 0
		}
		It '履歴の書き込みに失敗したときは、警告を出し、ダウンロードせず、ロックを解放すること' {
			Mock Export-Csv { throw 'disk full' }
			Mock Start-Sleep {}
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.HistUpdateFailed }
			$script:ytdlCalls | Should -Be 0
			# * 履歴の読み込み(Get-LatestHistory)も同じロックを使うため、書き込み用の取得と解放が対になっていることを確認する
			Should -Invoke Wait-FileLock -ParameterFilter { $path -eq $script:histLockFilePath } -Times 2 -Exactly
			Should -Invoke Unlock-File -ParameterFilter { $path -eq $script:histLockFilePath } -Times 2 -Exactly
		}
		It '番組ディレクトリを作成できなければ、警告を出し、ダウンロードしないこと' {
			Remove-Item -LiteralPath $script:downloadBaseDir -Recurse -Force
			Mock New-Item { throw 'denied' }
			Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.CreateEpisodeDirFailed }
			$script:ytdlCalls | Should -Be 0
		}
		It 'yt-dlpの起動で例外になっても、警告を出して処理を続けること' {
			Mock Invoke-Ytdl { throw 'boom' }
			{ Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null } | Should -Not -Throw
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.InvokeYtdlFailed }
		}
	}
	It 'ランダムIPとProxyを両方設定しているときは、yt-dlpの起動前にその旨を案内すること' {
		$script:ytdlRandomIp = $true
		$script:proxyUrl = 'http://proxy.example:8080'
		$out = @(Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null)
		$out | Should -Contain $script:msg.NotifyYtdlOptions1
		$out | Should -Contain $script:msg.NotifyYtdlOptions2
		$out | Should -Contain $script:msg.NotifyYtdlOptions3
		$script:ytdlCalls | Should -Be 1
	}
	It 'ランダムIPだけの設定なら、案内しないこと' {
		$script:ytdlRandomIp = $true
		$out = @(Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null)
		$out | Should -Not -Contain $script:msg.NotifyYtdlOptions1
	}
	It '字幕を再確認する番組でも、ダウンロード対象外リストに合致すれば、確認せずダウンロードもしないこと' {
		$script:redownloadWhenSubtitleAdded = $true
		Add-VbHistoryRow -Id 'ep00000001' -RelPath $script:vbRelPath -Subtitle '0'
		$script:ignoreToReturn = @('*テスト番組*')
		Invoke-VideoDownload -Keyword 'k' -episodeID 'ep00000001' -Force $false 6>$null
		$script:ytdlCalls | Should -Be 0
		Should -Invoke Get-VideoSubtitleStatus -Times 0 -Exactly
		@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 1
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
				$vi = [PSCustomObject]@{ fileDir = (Join-Path $TestDrive 'download').Replace('\', '/') ; filePath = (Join-Path $TestDrive 'download/番組.mp4').Replace('\', '/') ; fileName = '番組.mp4' ; episodeID = 'epabcd1234' ; episodePageURL = 'https://tver.jp/episodes/epabcd1234' }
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
	It 'Invoke-Ytdl: mp4以外では、マージ形式や埋め込みのオプションを渡さないこと' {
		$script:videoContainerFormat = 'ts'
		Invoke-YtdlVariant -Name 'Invoke-Ytdl' 6>$null
		$script:spParams['ArgumentList'] | Should -Not -Match '--merge-output-format'
		$script:spParams['ArgumentList'] | Should -Not -Match '--embed-'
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
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.FfmpegErrFileInitializeFailed }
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

Describe 'Test-YtdlCryptoModule(Windows)' -Skip:(-not $IsWindows) {
	BeforeAll {
		$script:tycSaved = @{}
		foreach ($n in 'preferredYoutubedl', 'ytdlPath') { $script:tycSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' } }
	}
	AfterAll {
		foreach ($n in $script:tycSaved.Keys) {
			if ('__unset__' -eq $script:tycSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:tycSaved[$n] }
		}
	}
	It 'Windowsでは確認せず、警告も出さないこと' {
		$script:preferredYoutubedl = 'yt-dlp'
		$script:ytdlPath = Join-Path $TestDrive 'yt-dlp'
		Set-Content -LiteralPath $script:ytdlPath -Value "#!nosuchpython`nprint(1)`n" -NoNewline
		Mock Get-Command {}
		Test-YtdlCryptoModule -WarningVariable warn -WarningAction SilentlyContinue
		$warn | Should -HaveCount 0
		Should -Invoke Get-Command -Times 0 -Exactly
	}
}

Describe 'Get-VideoSubtitleStatus(OS非依存)' {
	BeforeAll {
		$script:gvsSaved = @{}
		foreach ($n in 'ytdlPath', 'proxyUrl', 'ytdlRandomIp', 'jpIP') { $script:gvsSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' } }
		# * 実際のyt-dlpを使わず、関数のMockで出力と終了コードを再現する(Windowsでも動かすため、シェルスクリプトを使わない)
		function script:Invoke-FakeYtdl { }
	}
	AfterAll {
		foreach ($n in $script:gvsSaved.Keys) {
			if ('__unset__' -eq $script:gvsSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:gvsSaved[$n] }
		}
	}
	BeforeEach {
		$script:ytdlPath = 'Invoke-FakeYtdl'
		$script:proxyUrl = ''
		$script:ytdlRandomIp = $false
		$script:jpIP = '203.0.113.7'
		$script:fakeOut = ''
		$script:fakeExit = 0
		Mock Invoke-FakeYtdl { $global:LASTEXITCODE = $script:fakeExit ; $script:fakeOut }
	}
	It 'IsSubtitleが$true/$falseで渡されていれば、yt-dlpを起動せずに1/0を返すこと' {
		Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' -IsSubtitle $true | Should -Be '1'
		Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' -IsSubtitle $false | Should -Be '0'
		Should -Invoke Invoke-FakeYtdl -Times 0 -Exactly
	}
	It '<Name>' -ForEach @(
		@{ Name = '字幕のJSONが返れば1' ; Out = '{"ja": [{"url": "https://example.com/a.vtt", "ext": "vtt"}]}' ; Exit = 0 ; Expected = '1' }
		@{ Name = 'NAが返れば0' ; Out = 'NA' ; Exit = 0 ; Expected = '0' }
		@{ Name = 'nullが返れば0' ; Out = 'null' ; Exit = 0 ; Expected = '0' }
		@{ Name = '空のJSONオブジェクトなら0' ; Out = '{}' ; Exit = 0 ; Expected = '0' }
		@{ Name = 'yt-dlpが失敗した(終了コードが0以外)場合は不明(空文字)' ; Out = '{"ja": [{}]}' ; Exit = 1 ; Expected = '' }
		@{ Name = '想定外の出力は不明(空文字)' ; Out = 'unexpected output' ; Exit = 0 ; Expected = '' }
		@{ Name = 'JSONでもオブジェクトでなければ不明(空文字)' ; Out = '[1, 2]' ; Exit = 0 ; Expected = '' }
		@{ Name = '出力がない場合は不明(空文字)' ; Out = '' ; Exit = 0 ; Expected = '' }
	) {
		$script:fakeOut = $Out ; $script:fakeExit = $Exit
		Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Should -BeExactly $Expected
	}
	It 'yt-dlpには、ダウンロードせず字幕情報だけを出力する引数と、番組のURL(最後)を渡すこと' {
		Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Out-Null
		Should -Invoke Invoke-FakeYtdl -Times 1 -Exactly -ParameterFilter {
			($args -contains '--skip-download') -and ($args -contains '--print') -and ($args -contains '%(subtitles)j') -and ($args[-1] -eq 'https://tver.jp/episodes/epx') -and ($args -notcontains '--geo-verification-proxy') -and ($args -notcontains '--xff')
		}
	}
	It 'Proxyを設定していれば、--geo-verification-proxyで渡し、ランダムIPは使わないこと' {
		$script:proxyUrl = 'http://proxy.example:8080'
		$script:ytdlRandomIp = $true
		Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Out-Null
		Should -Invoke Invoke-FakeYtdl -Times 1 -Exactly -ParameterFilter {
			($args -contains '--geo-verification-proxy') -and ($args -contains 'http://proxy.example:8080') -and ($args -notcontains '--xff')
		}
	}
	It 'ランダムIPだけを設定していれば、--xffで日本のIPアドレスを渡すこと' {
		$script:ytdlRandomIp = $true
		Get-VideoSubtitleStatus -EpisodePageURL 'https://tver.jp/episodes/epx' | Out-Null
		Should -Invoke Invoke-FakeYtdl -Times 1 -Exactly -ParameterFilter {
			($args -contains '--xff') -and ($args -contains '203.0.113.7/32') -and ($args -notcontains '--geo-verification-proxy')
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
		Should -Invoke Get-ProcessCountByPath -Times 1 -Exactly -ParameterFilter { ($Path -eq $script:ytdlPath) -and $AllowInterpreter }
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
	Context 'Get-ProcessCountByPath(Windows)' -Skip:(-not $IsWindows) {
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

Describe 'Invoke-TVerRecUpdateCheck' {
	BeforeAll {
		$script:utc = @{}
		$script:utcDefinedUnblock = $false
		foreach ($n in 'timeoutSec', 'appVersion', 'scriptRoot') { $script:utc[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' } }
		# * Linux/macOSにはUnblock-Fileがないため、モックできるよう関数を用意する
		if (!(Get-Command Unblock-File -ErrorAction SilentlyContinue)) { function global:Unblock-File { param($LiteralPath) } ; $script:utcDefinedUnblock = $true }
	}
	AfterAll {
		foreach ($n in $script:utc.Keys) {
			if ('__unset__' -eq $script:utc[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:utc[$n] }
		}
		if ($script:utcDefinedUnblock) { Remove-Item Function:\Unblock-File -ErrorAction SilentlyContinue }
	}
	BeforeEach {
		$script:timeoutSec = 5
		$script:appVersion = '3.5.0'
		$script:scriptRoot = Join-Path $TestDrive 'src'
		New-Item -ItemType Directory -Path (Join-Path $script:scriptRoot 'functions') -Force | Out-Null
		Mock Invoke-StatisticsCheck {}
		Mock Invoke-WebRequest {}
		Mock Unblock-File {}
		Mock Start-Sleep {}
		Mock Write-Warning {}
		function script:New-FakeRelease { param($Tag, $Body = 'body', [Boolean]$Pre = $false) [PSCustomObject]@{ Tag_Name = $Tag ; body = $Body ; prerelease = $Pre } }
	}
	It '最新リリースが現在と同じなら、警告も更新スクリプトの取得もしないこと' {
		Mock Invoke-RestMethod { @(New-FakeRelease 'v3.5.0') }
		$out = @(Invoke-TVerRecUpdateCheck)
		Should -Invoke Write-Warning -Times 0 -Exactly
		Should -Invoke Invoke-WebRequest -Times 0 -Exactly
		Should -Invoke Invoke-StatisticsCheck -Times 1 -Exactly -ParameterFilter { $Operation -eq 'launch' }
	}
	It '現在のバージョンのほうが新しい(開発版)なら、更新を促さないこと' {
		$script:appVersion = '3.6.0 beta 1'
		Mock Invoke-RestMethod { @(New-FakeRelease 'v3.5.0') }
		Invoke-TVerRecUpdateCheck | Out-Null
		Should -Invoke Write-Warning -Times 0 -Exactly
		Should -Invoke Invoke-WebRequest -Times 0 -Exactly
	}
	It 'プレリリースは無視して、正式リリースの最新と比較すること' {
		Mock Invoke-RestMethod { @((New-FakeRelease 'v9.9.9' -Pre $true), (New-FakeRelease 'v3.5.0')) }
		Invoke-TVerRecUpdateCheck | Out-Null
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '新しいリリースがあれば、バージョンを警告し、変更履歴を表示し、更新スクリプトを取得すること' {
		Mock Invoke-RestMethod { @((New-FakeRelease 'v3.6.0' '### 追加'), (New-FakeRelease 'v3.5.0' 'old')) }
		$out = (Invoke-TVerRecUpdateCheck) -join "`n"
		Should -Invoke Write-Warning -ParameterFilter { $Message -eq ($script:msg.ToolOutdated -f 'TVerRec') } -Times 1 -Exactly
		Should -Invoke Write-Warning -ParameterFilter { $Message -eq ($script:msg.ToolLocalVersion -f '3.5.0') } -Times 1 -Exactly
		Should -Invoke Write-Warning -ParameterFilter { $Message -eq ($script:msg.ToolRemoteVersion -f '3.6.0') } -Times 1 -Exactly
		$out | Should -Match ([regex]::Escape(($script:msg.ToolUpdateLog -f 'v3.6.0')))
		$out | Should -Match '■ 追加'
		$out | Should -Not -Match ([regex]::Escape(($script:msg.ToolUpdateLog -f 'v3.5.0')))
		Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -match 'master/src/functions/update_tverrec\.ps1$' -and $OutFile -match 'update_tverrec\.ps1$' -and $TimeoutSec -eq 5 }
		Should -Invoke Write-Warning -ParameterFilter { $Message -eq ($script:msg.ToolUpdateInstruction -f 'TVerRec', 'update_tverrec') } -Times 1 -Exactly
		Should -Invoke Start-Sleep -Times 10 -Exactly
	}
	It '現在より新しい複数のリリースがあれば、変更履歴をすべて表示すること' {
		Mock Invoke-RestMethod { @((New-FakeRelease 'v3.7.0'), (New-FakeRelease 'v3.6.0'), (New-FakeRelease 'v3.5.0')) }
		$out = (Invoke-TVerRecUpdateCheck) -join "`n"
		$out | Should -Match ([regex]::Escape(($script:msg.ToolUpdateLog -f 'v3.7.0')))
		$out | Should -Match ([regex]::Escape(($script:msg.ToolUpdateLog -f 'v3.6.0')))
	}
	It 'マイナーバージョンが2桁になっても、新しいリリースの変更履歴を表示すること(3.10.0 > 3.9.0)' {
		$script:appVersion = '3.9.0'
		Mock Invoke-RestMethod { @((New-FakeRelease 'v3.10.0'), (New-FakeRelease 'v3.9.0')) }
		$out = (Invoke-TVerRecUpdateCheck) -join "`n"
		$out | Should -Match ([regex]::Escape(($script:msg.ToolUpdateLog -f 'v3.10.0')))
	}
	It 'リリースが取得できなければ、警告して終了し、更新スクリプトは取得しないこと' {
		Mock Invoke-RestMethod { @() }
		Invoke-TVerRecUpdateCheck | Out-Null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ToolLatestNotIdentified -f 'TVerRec') }
		Should -Invoke Invoke-WebRequest -Times 0 -Exactly
	}
	It 'GitHubへの問い合わせが失敗したら、例外にならず警告して終了すること' {
		Mock Invoke-RestMethod { throw 'network down' }
		{ Invoke-TVerRecUpdateCheck | Out-Null } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ToolLatestNotRetrieved -f 'TVerRec') }
		Should -Invoke Invoke-WebRequest -Times 0 -Exactly
	}
	It '終了後は、進捗表示の設定を元に戻すこと(問い合わせ失敗時も)' {
		Mock Invoke-RestMethod { throw 'network down' }
		Invoke-TVerRecUpdateCheck | Out-Null
		$progressPreference | Should -Be 'Continue'
	}
}

Describe 'Invoke-ToolUpdateCheck' {
	BeforeAll {
		$script:tuc = if (Test-Path 'Variable:Script:scriptRoot') { $script:scriptRoot } else { '__unset__' }
	}
	AfterAll {
		if ('__unset__' -eq $script:tuc) { Remove-Variable -Name scriptRoot -Scope Script -ErrorAction SilentlyContinue }
		else { $script:scriptRoot = $script:tuc }
	}
	BeforeEach {
		$script:scriptRoot = Join-Path $TestDrive ('tuc{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path (Join-Path $script:scriptRoot 'functions') -Force | Out-Null
	}
	It '指定した更新スクリプトを実行し、成功すれば例外にならないこと' {
		$marker = Join-Path $TestDrive 'ran.txt'
		Set-Content -Path (Join-Path $script:scriptRoot 'functions/upd_ok.ps1') -Value "Set-Content -Path '$marker' -Value ran"
		{ Invoke-ToolUpdateCheck -scriptName 'upd_ok.ps1' -targetName 'ffmpeg' } | Should -Not -Throw
		Test-Path $marker | Should -BeTrue
	}
	It '更新スクリプトが失敗したら、更新失敗として例外にすること' {
		Set-Content -Path (Join-Path $script:scriptRoot 'functions/upd_ng.ps1') -Value 'exit 1'
		{ Invoke-ToolUpdateCheck -scriptName 'upd_ng.ps1' -targetName 'ffmpeg' } | Should -Throw -ExpectedMessage ($script:msg.ToolUpdateFailed -f 'ffmpeg')
	}
}


Describe 'Test-VideoFileHasSubtitle' {
	BeforeAll {
		$script:tvs = if (Test-Path 'Variable:Script:ffprobePath') { $script:ffprobePath } else { '__unset__' }
	}
	AfterAll {
		if ('__unset__' -eq $script:tvs) { Remove-Variable -Name ffprobePath -Scope Script -ErrorAction SilentlyContinue }
		else { $script:ffprobePath = $script:tvs }
	}
	BeforeEach {
		$script:tvsVideo = Join-Path $TestDrive 'video.mp4'
		Set-Content -LiteralPath $script:tvsVideo -Value 'dummy' -NoNewline
		$script:ffprobePath = Join-Path $TestDrive 'ffprobe'
		Set-Content -LiteralPath $script:ffprobePath -Value 'dummy' -NoNewline
		$script:tvsOut = ''
		$script:tvsExit = 0
		$script:tvsOutPath = $null
		$script:tvsArgs = $null
		Mock Start-Process {
			$script:tvsArgs = $ArgumentList
			$script:tvsOutPath = $RedirectStandardOutput
			if ($null -ne $script:tvsOut) { [IO.File]::WriteAllText($RedirectStandardOutput, $script:tvsOut) }
			[PSCustomObject]@{ ExitCode = $script:tvsExit }
		}
	}
	It '動画ファイルがなければ、$nullを返し、ffprobeを起動しないこと' {
		Test-VideoFileHasSubtitle -VideoPath (Join-Path $TestDrive 'nothing.mp4') | Should -BeNullOrEmpty
		Should -Invoke Start-Process -Times 0 -Exactly
	}
	It 'ffprobeがなければ、$nullを返し、ffprobeを起動しないこと' {
		Remove-Item -LiteralPath $script:ffprobePath -Force
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Should -BeNullOrEmpty
		Should -Invoke Start-Process -Times 0 -Exactly
	}
	It '字幕ストリームが1つ以上あれば、$trueを返すこと' {
		$script:tvsOut = "2`n"
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Should -BeTrue
	}
	It '字幕ストリームが複数あっても、$trueを返すこと' {
		$script:tvsOut = "2`n3`n"
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Should -BeTrue
	}
	It '出力が空、または空白行だけなら、$falseを返すこと' {
		$script:tvsOut = ''
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Should -BeFalse
		$script:tvsOut = "  `n`n"
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Should -BeFalse
	}
	It 'ffprobeの終了コードが0以外なら、字幕なしとは判断せず$nullを返すこと' {
		$script:tvsOut = "2`n"
		$script:tvsExit = 1
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Should -BeNullOrEmpty
	}
	It '出力ファイルが作られなければ、$nullを返すこと' {
		$script:tvsOut = $null
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Should -BeNullOrEmpty
	}
	It 'ffprobeの起動に失敗しても、例外にならず$nullを返すこと' {
		Mock Start-Process { throw 'cannot start' }
		{ Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo } | Should -Not -Throw
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Should -BeNullOrEmpty
	}
	It '字幕ストリームだけを調べる引数で、動画のパスを二重引用符で囲んで渡すこと' {
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Out-Null
		$script:tvsArgs | Should -Match '-select_streams s'
		$script:tvsArgs | Should -Match ([regex]::Escape(('"{0}"' -f $script:tvsVideo)))
	}
	It '一時出力ファイルは、結果にかかわらず削除されること' {
		$script:tvsOut = "2`n"
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Out-Null
		Test-Path -LiteralPath $script:tvsOutPath | Should -BeFalse
		$script:tvsExit = 1
		Test-VideoFileHasSubtitle -VideoPath $script:tvsVideo | Out-Null
		Test-Path -LiteralPath $script:tvsOutPath | Should -BeFalse
	}
}

Describe 'Get-SysInfo' {
	BeforeAll {
		$script:gsiNames = 'os', 'kernel', 'arch', 'guid', 'locale', 'tz', 'tzId', 'clientEnvs', 'appId'
		$script:gsi = @{}
		foreach ($n in $script:gsiNames) { $script:gsi[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' } }
	}
	AfterAll {
		foreach ($n in $script:gsiNames) {
			if ($script:gsi[$n] -is [String] -and $script:gsi[$n] -eq '__unset__') { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:gsi[$n] }
		}
	}
	BeforeEach { Mock Invoke-RestMethod { [PSCustomObject]@{ country = 'Japan' ; query = '203.0.113.1' } } }
	It '位置情報APIの結果を、clientEnvsに項目名と値の組として格納すること' {
		Get-SysInfo
		$script:clientEnvs['country'] | Should -Be 'Japan'
		$script:clientEnvs['query'] | Should -Be '203.0.113.1'
		Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -match 'ip-api\.com' -and $TimeoutSec -eq 5 }
	}
	It '位置情報APIが失敗しても、例外にならずclientEnvsは空で、進捗表示の設定を元に戻すこと' {
		Mock Invoke-RestMethod { throw 'offline' }
		{ Get-SysInfo } | Should -Not -Throw
		$script:clientEnvs.Count | Should -Be 0
		$progressPreference | Should -Be 'Continue'
	}
	It 'ロケールとタイムゾーンのオフセットを設定すること' {
		Get-SysInfo
		$script:locale | Should -Be (Get-Culture).Name
		$script:tz | Should -Be ([String][TimeZoneInfo]::Local.BaseUtcOffset)
	}
	It 'タイムゾーン名を、OSによらずAsia/Tokyoの形式で設定すること' {
		Get-SysInfo
		$script:tzId | Should -Not -BeNullOrEmpty
		$script:tzId.Length | Should -BeLessOrEqual 36
		# * Windowsの「Tokyo Standard Time」のような名前が残っていないこと
		$windowsId = ''
		if ($IsWindows) { [TimeZoneInfo]::TryConvertIanaIdToWindowsId($script:tzId, [ref]$windowsId) | Should -BeTrue }
		# * タイムゾーンが「UTC」の環境では、Windowsの名前と同じなので「Etc/UTC」に変換される
		elseif ([TimeZoneInfo]::Local.Id -eq 'UTC') { $script:tzId | Should -BeExactly 'Etc/UTC' }
		else { $script:tzId | Should -BeExactly ([TimeZoneInfo]::Local.Id) }
	}
	It 'OS・カーネル・アーキテクチャ・GUIDを、空でない文字列として設定すること' {
		Get-SysInfo
		foreach ($n in 'os', 'kernel', 'arch', 'guid') { [String](Get-Variable -Name $n -Scope Script -ValueOnly) | Should -Not -BeNullOrEmpty }
	}
	Context 'Linux' -Skip:(-not $IsLinux) {
		It 'アーキテクチャは小文字で、uname -mと一致すること' {
			Get-SysInfo
			$script:arch | Should -BeExactly ((& uname -m).ToLower())
		}
		It '/etc/os-releaseがあれば、PRETTY_NAMEをOS名にすること' -Skip:(-not (Test-Path '/etc/os-release')) {
			Get-SysInfo
			$expected = (& grep 'PRETTY_NAME' /etc/os-release).Replace('PRETTY_NAME=', '').Replace('"', '')
			$script:os | Should -BeExactly $expected
		}
		It '/etc/machine-idがあれば、GUIDにすること' -Skip:(-not (Test-Path '/etc/machine-id')) {
			Get-SysInfo
			$script:guid | Should -BeExactly (Get-Content /etc/machine-id)
		}
	}
	Context 'macOS' -Skip:(-not $IsMacOS) {
		It 'OS名にsw_versの製品名とバージョンを含み、GUIDにハイフンが含まれないこと' {
			Get-SysInfo
			$script:os | Should -BeExactly ('{0} {1}' -f (& sw_vers -productName), (& sw_vers -productVersion))
			$script:guid | Should -Not -Match '-'
		}
	}
}

Describe 'Invoke-StatisticsCheck(送信内容)' {
	BeforeAll {
		$script:iscClient = if (Test-Path Variable:Script:statisticsHttpClient) { $script:statisticsHttpClient } else { $null }
		$script:iscPester = $env:PESTER
		$script:iscSettings = $script:clientSettings
		$script:clientSettings = @()	# 設定値の送信は、ここでは対象にしない
	}
	AfterEach { $env:PESTER = $script:iscPester }
	AfterAll {
		$script:statisticsHttpClient = $script:iscClient
		$script:clientSettings = $script:iscSettings
	}
	BeforeEach {
		# 実際には送信せず、送信する内容だけを控える
		$script:iscBody = $null
		$script:statisticsHttpClient = [PSCustomObject]@{}
		$script:statisticsHttpClient | Add-Member -MemberType ScriptMethod -Name GetAsync -Value { param($url) }
		$script:statisticsHttpClient | Add-Member -MemberType ScriptMethod -Name PostAsync -Value { param($url, $content) $script:iscBody = $content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json }
	}
	It 'タイムゾーンは、時差と名前の両方を送ること' {
		$env:PESTER = ''
		Invoke-StatisticsCheck -operation 'launch'
		$env:PESTER = $script:iscPester
		$script:iscBody.user_properties.TimeZone.value | Should -Be $script:tz
		$script:iscBody.user_properties.TimeZoneId.value | Should -BeExactly $script:tzId
	}
}

Describe 'Get-LatestHistory' {
	BeforeAll {
		$script:glhNames = 'histFilePath', 'histLockFilePath'
		$script:glh = @{}
		foreach ($n in $script:glhNames) { $script:glh[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' } }
		$script:glhHeader = '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated"'
		function script:New-HistRow { Param ([String]$Page, [String]$Date, [String]$Validated = '0') ; '"{0}","","tag/drama","番組","","話","局","2026年01月01日放送","{1}","d","a.mp4","a/a.mp4","{2}"' -f $Page, $Date, $Validated }
	}
	AfterAll {
		foreach ($n in $script:glhNames) {
			if ($script:glh[$n] -is [String] -and $script:glh[$n] -eq '__unset__') { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:glh[$n] }
		}
	}
	BeforeEach {
		$script:histFilePath = Join-Path $TestDrive ('history{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:histLockFilePath = Join-Path $TestDrive 'history.lock'
		Mock Wait-FileLock {}
		Mock Unlock-File {}
	}
	It '番組ごとに、downloadDateが最新のレコードだけを返すこと' {
		@($script:glhHeader, (New-HistRow 'https://tver.jp/episodes/a' '2026-01-01 00:00:00'), (New-HistRow 'https://tver.jp/episodes/a' '2026-03-01 00:00:00'), (New-HistRow 'https://tver.jp/episodes/b' '2026-02-01 00:00:00'), (New-HistRow 'https://tver.jp/episodes/a' '2026-02-01 00:00:00')) | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
		$r = @(Get-LatestHistory)
		$r.Count | Should -Be 2
		($r | Where-Object { $_.videoPage -eq 'https://tver.jp/episodes/a' }).downloadDate | Should -Be '2026-03-01 00:00:00'
		($r | Where-Object { $_.videoPage -eq 'https://tver.jp/episodes/b' }).downloadDate | Should -Be '2026-02-01 00:00:00'
	}
	It 'downloadDateが同じなら、後から追記したほうを返すこと' {
		@($script:glhHeader, (New-HistRow 'https://tver.jp/episodes/a' '2026-01-01 00:00:00' '0'), (New-HistRow 'https://tver.jp/episodes/a' '2026-01-01 00:00:00' '1')) | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
		$r = @(Get-LatestHistory)
		$r.Count | Should -Be 1
		$r[0].videoValidated | Should -Be '1'
	}
	It 'downloadDateが同じなら、videoValidatedが小さくても、後から追記したほうを返すこと' {
		# * 先に追記した「3:チェック失敗」が、後から追記した「1:チェック済」を覆わないこと
		@($script:glhHeader, (New-HistRow 'https://tver.jp/episodes/a' '2026-01-01 00:00:00' '3'), (New-HistRow 'https://tver.jp/episodes/a' '2026-01-01 00:00:00' '1'), (New-HistRow 'https://tver.jp/episodes/b' '2026-01-01 00:00:00' '2'), (New-HistRow 'https://tver.jp/episodes/b' '2026-01-01 00:00:00' '0')) | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
		$r = @(Get-LatestHistory)
		$r.Count | Should -Be 2
		($r | Where-Object { $_.videoPage -eq 'https://tver.jp/episodes/a' }).videoValidated | Should -Be '1'
		($r | Where-Object { $_.videoPage -eq 'https://tver.jp/episodes/b' }).videoValidated | Should -Be '0'
	}
	It 'downloadDateが新しいレコードが前の行にあっても、downloadDateが新しいほうを返すこと' {
		@($script:glhHeader, (New-HistRow 'https://tver.jp/episodes/a' '2026-02-01 00:00:00' '3'), (New-HistRow 'https://tver.jp/episodes/a' '2026-01-01 00:00:00' '1')) | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
		$r = @(Get-LatestHistory)
		$r[0].videoValidated | Should -Be '3'
	}
	It 'ヘッダーだけの履歴ファイルなら、空を返し、例外にならないこと' {
		$script:glhHeader | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
		{ Get-LatestHistory } | Should -Not -Throw
		@(Get-LatestHistory).Count | Should -Be 0
	}
	It 'ファイルのロックを取得して、処理後に解放すること' {
		@($script:glhHeader, (New-HistRow 'https://tver.jp/episodes/a' '2026-01-01 00:00:00')) | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
		Get-LatestHistory | Out-Null
		Should -Invoke Wait-FileLock -Times 1 -Exactly -ParameterFilter { $path -eq $script:histLockFilePath }
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
	It '履歴ファイルがなければ、空で続行せず、読み込み失敗として例外にし、ロックも解放すること' {
		# * 履歴を読めないまま空で続行すると、全番組が未ダウンロード扱いになってしまう
		{ Get-LatestHistory } | Should -Throw -ExpectedMessage ($script:msg.LoadFailed -f $script:msg.HistFile)
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
	It 'ロックの取得に失敗したときも、読み込み失敗として例外にし、ロックの解放を試みること' {
		@($script:glhHeader, (New-HistRow 'https://tver.jp/episodes/a' '2026-01-01 00:00:00')) | Set-Content -LiteralPath $script:histFilePath -Encoding UTF8
		Mock Wait-FileLock { throw 'lock timeout' }
		{ Get-LatestHistory } | Should -Throw -ExpectedMessage ($script:msg.LoadFailed -f $script:msg.HistFile)
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
}

#----------------------------------------------------------------------
# 異常系の分岐(履歴の置換リトライ・整理の失敗・リスト読み込み失敗・削除失敗・正規表現タイムアウト)
Describe '異常系の分岐' {
	BeforeAll {
		$script:abSaved = @{}
		foreach ($n in 'histFilePath', 'histLockFilePath', 'listFilePath', 'listLockFilePath', 'deleteUnrenamedFile', 'downloadBaseDir', 'ignoreRegexCache') {
			$script:abSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
	}
	AfterAll {
		foreach ($n in $script:abSaved.Keys) {
			if ('__unset__' -eq $script:abSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:abSaved[$n] }
		}
	}
	BeforeEach {
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Start-Sleep {}
		Mock Write-Warning {}
		$script:abDir = Join-Path $TestDrive ('ab{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:abDir -Force | Out-Null
		$script:histFilePath = Join-Path $script:abDir 'history.csv'
		$script:histLockFilePath = Join-Path $script:abDir 'history.lock'
		$script:listFilePath = Join-Path $script:abDir 'list.csv'
		$script:listLockFilePath = Join-Path $script:abDir 'list.lock'
	}

	It 'Save-HistoryFile: 置換に失敗し続けたら5回試して例外を返し、一時ファイルを残さない' {
		# 置換先(履歴ファイル)がないと[IO.File]::Replaceは失敗する
		{ Save-HistoryFile -Lines @('a', 'b') } | Should -Throw
		Should -Invoke Start-Sleep -Times 4 -Exactly
		@(Get-ChildItem -LiteralPath $script:abDir -Filter '*.tmp').Count | Should -Be 0
	}

	It 'Optimize-HistoryFile: 履歴ファイルを処理できなくても例外にせず、警告を出してロックを解除する' {
		{ Optimize-HistoryFile } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 2 -Exactly -ParameterFilter { $Message -eq $script:msg.OptimizeHistFailed }
		Should -Invoke Unlock-File -Times 2 -Exactly
	}

	It 'Get-LinkFromDownloadList: リストを読み込めなければ例外を返し、ロックを解除する' {
		Set-Content -LiteralPath $script:listFilePath -Value '"EpisodeID"' -Encoding UTF8
		Mock Import-Csv { throw 'broken' }
		{ Get-LinkFromDownloadList } | Should -Throw -ExpectedMessage ($script:msg.LoadFailed -f $script:msg.ListFile)
		Should -Invoke Unlock-File -Times 1 -Exactly
	}

	It 'Remove-UnRenamedTempFile: 削除に失敗しても例外にせず、警告を出す' -Skip:$IsWindows {
		$script:downloadBaseDir = $script:abDir
		$script:deleteUnrenamedFile = $true
		Set-Content -LiteralPath (Join-Path $script:abDir 'epa1b2c3d4.mp4') -Value 'x' -NoNewline
		Mock Write-Information {}
		Mock Write-Output {}
		Mock Remove-Item { throw 'locked' }
		{ Remove-UnRenamedTempFile } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like ('*' + $script:msg.FileCannotBeDeleted) }
	}

	It 'Test-IgnoreMatch: 正規表現の評価がタイムアウトしたら警告を出し、マッチしない扱いにする' {
		$script:ignoreRegexCache = @{}
		$target = ('a' * 40) + '!'
		Test-IgnoreMatch -Pattern 'regex:^(a+)+$' -Target @($target) -Mode Literal | Should -BeFalse
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.IgnoreRegexTimeout -f 'regex:^(a+)+$') }
	}
}


Describe 'Remove-UnMovedTempFile(削除失敗)' {
	BeforeAll {
		$script:unfSaved = if (Test-Path Variable:Script:downloadWorkDir) { $script:downloadWorkDir } else { '__unset__' }
	}
	AfterAll {
		if ('__unset__' -eq $script:unfSaved) { Remove-Variable -Name downloadWorkDir -Scope Script -ErrorAction SilentlyContinue }
		else { $script:downloadWorkDir = $script:unfSaved }
	}
	It '削除に失敗しても例外にせず、ファイルごとに警告を出すこと' {
		$script:downloadWorkDir = Join-Path $TestDrive ('unf{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:downloadWorkDir -Force | Out-Null
		foreach ($f in @('epa1b2c3d4.mp4', 'epz9y8x7w6.ts')) { Set-Content -LiteralPath (Join-Path $script:downloadWorkDir $f) -Value 'x' -NoNewline }
		Mock Write-Information {}
		Mock Write-Warning {}
		# * -ErrorAction Stopがないと非終了エラーはcatchに届かず、警告が出ない
		Mock Remove-Item { Write-Error 'locked' }
		{ Remove-UnMovedTempFile } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 2 -Exactly -ParameterFilter { $Message -like ('*' + $script:msg.FileCannotBeDeleted) }
	}
}

Describe 'Format-VideoFileInfo(ファイル名の組み立てと長さ制限)' {
	BeforeAll {
		$script:fviNames = @('downloadBaseDir', 'addSeriesName', 'addSeasonName', 'addBroadcastDate', 'addEpisodeNumber', 'fileNameLengthMax', 'sortVideoByMedia', 'sortVideoBySeries', 'videoContainerFormat')
		$script:fviSaved = @{}
		foreach ($n in $script:fviNames) {
			$script:fviSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
	}
	AfterAll {
		foreach ($n in $script:fviSaved.Keys) {
			if ('__unset__' -eq $script:fviSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:fviSaved[$n] }
		}
	}
	BeforeEach {
		$script:downloadBaseDir = Join-Path $TestDrive 'fvi'
		$script:addSeriesName = $true
		$script:addSeasonName = $true
		$script:addBroadcastDate = $true
		$script:addEpisodeNumber = $true
		$script:fileNameLengthMax = 255
		$script:sortVideoByMedia = $false
		$script:sortVideoBySeries = $true
		$script:videoContainerFormat = 'mp4'
	}
	It '放送日とエピソード番号をファイル名に含めること(スラッシュはハイフンにする)' {
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = 'Series' ; seasonName = 'Season1' ; episodeName = 'Episode' ; broadcastDate = '2025/04/18' ; episodeNum = 3 }
		Format-VideoFileInfo -videoInfo $videoInfo
		$videoInfo.fileName | Should -BeExactly 'Series Season1 2025-04-18 Ep3 Episode.mp4'
	}
	It 'ファイル名が長すぎるときは、バイト数の上限に収まるように切り詰めて「……」を付けること' {
		$script:fileNameLengthMax = 60	# * 上限は60-30=30バイト
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = 'S' ; seasonName = 'T' ; episodeName = ('あ' * 20) ; broadcastDate = '2025/04/18' ; episodeNum = 1 }
		Format-VideoFileInfo -videoInfo $videoInfo
		$base = $videoInfo.fileName -replace '\.mp4$', ''
		$base | Should -BeLike '*……'
		[Text.Encoding]::UTF8.GetByteCount($base.Substring(0, $base.Length - 2)) | Should -BeLessOrEqual 30
	}
	It '濁点付きの文字は、分解(NFD)した形のバイト数で数えて切り詰めること(macOSで255バイトを超えて開けなくなるのを防ぐ)' {
		$script:fileNameLengthMax = 255
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = 'S' ; seasonName = '' ; episodeName = ('ゲ' * 120) ; broadcastDate = '2025/04/18' ; episodeNum = 1 }
		Format-VideoFileInfo -videoInfo $videoInfo
		$videoInfo.fileName | Should -BeLike '*…….mp4'
		[Text.Encoding]::UTF8.GetByteCount($videoInfo.fileName.Normalize([Text.NormalizationForm]::FormD)) | Should -BeLessOrEqual 255
	}
	It 'シリーズのフォルダ名も、NFDのバイト数で255バイトに収まること' {
		$script:fileNameLengthMax = 255
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = ('ボ' * 120) ; seasonName = '' ; episodeName = 'Episode' ; broadcastDate = '2025/04/18' ; episodeNum = 1 }
		Format-VideoFileInfo -videoInfo $videoInfo
		$dirName = ($videoInfo.fileDir -split '/')[-1]
		[Text.Encoding]::UTF8.GetByteCount($dirName.Normalize([Text.NormalizationForm]::FormD)) | Should -BeLessOrEqual 255
	}
	It 'シリーズのフォルダ名が長すぎるときも、切り詰めて「……」を付けること' {
		$script:fileNameLengthMax = 60
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = ('い' * 30) ; seasonName = '' ; episodeName = 'Episode' ; broadcastDate = '2025/04/18' ; episodeNum = 1 }
		Format-VideoFileInfo -videoInfo $videoInfo
		$dirName = ($videoInfo.fileDir -split '/')[-1]
		$dirName | Should -BeLike '*……'
		[Text.Encoding]::UTF8.GetByteCount($dirName.Substring(0, $dirName.Length - 2)) | Should -BeLessOrEqual 30
	}
	It '絵文字(サロゲートペア)を含む長い名前でも、絵文字を途中で切らずに切り詰め、例外にならないこと' {
		# * 1文字(UTF-16の1単位)ずつ削ると、絵文字の片方だけが残り、Normalizeが例外になってダウンロードが中断していた
		$script:fileNameLengthMax = 60	# * 上限は60-30=30バイト
		foreach ($pad in '', 'a', 'aa', 'aaa') {
			$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = 'S' ; seasonName = '' ; episodeName = ('{0}{1}' -f $pad, ('😀' * 20)) ; broadcastDate = '' ; episodeNum = 1 }
			{ Format-VideoFileInfo -videoInfo $videoInfo } | Should -Not -Throw
			$base = $videoInfo.fileName -replace '\.mp4$', ''
			$base | Should -BeLike '*……'
			$trimmed = $base.Substring(0, $base.Length - 2)
			# 対になっていないサロゲートが残っていないこと(残っていればNormalizeが例外になる)
			{ $trimmed.Normalize([Text.NormalizationForm]::FormD) } | Should -Not -Throw
			[Text.Encoding]::UTF8.GetByteCount($trimmed) | Should -BeLessOrEqual 30
		}
	}
	It 'シリーズのフォルダ名に絵文字が含まれていても、途中で切らずに切り詰めること' {
		$script:fileNameLengthMax = 60
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = ('a' + ('🎬' * 20)) ; seasonName = '' ; episodeName = 'Episode' ; broadcastDate = '' ; episodeNum = 1 }
		{ Format-VideoFileInfo -videoInfo $videoInfo } | Should -Not -Throw
		$dirName = ($videoInfo.fileDir -split '/')[-1]
		{ $dirName.Normalize([Text.NormalizationForm]::FormD) } | Should -Not -Throw
	}
	It '上限が0以下(fileNameLengthMaxが30以下)でも、例外にならないこと' {
		$script:fileNameLengthMax = 20
		$videoInfo = [PSCustomObject]@{ mediaName = 'Media' ; seriesName = 'Series' ; seasonName = '' ; episodeName = 'Episode' ; broadcastDate = '' ; episodeNum = 1 }
		{ Format-VideoFileInfo -videoInfo $videoInfo } | Should -Not -Throw
		$videoInfo.fileName | Should -BeExactly '…….mp4'
	}
}

Describe 'Limit-FileNameByteCount' {
	It '上限以下ならそのまま返すこと' {
		Limit-FileNameByteCount -Name 'abc' -Limit 3 | Should -BeExactly 'abc'
	}
	It '絵文字の途中では切らないこと' {
		# * '😀'はUTF-8で4バイト。上限5なら'a'+'😀'(5バイト)までは残り、上限4なら'a'だけになる
		Limit-FileNameByteCount -Name 'a😀😀' -Limit 5 | Should -BeExactly 'a😀'
		Limit-FileNameByteCount -Name 'a😀😀' -Limit 4 | Should -BeExactly 'a'
	}
	It '上限が0以下なら空文字を返すこと' {
		Limit-FileNameByteCount -Name 'abc' -Limit 0 | Should -BeExactly ''
		Limit-FileNameByteCount -Name 'abc' -Limit -5 | Should -BeExactly ''
	}
}

Describe '履歴・プロセス数・Pythonの確認の異常系' {
	BeforeAll {
		$script:hxNames = @('histFilePath', 'histLockFilePath', 'histHasSubtitleColumn', 'ytdlPath', 'preferredYoutubedl')
		$script:hxSaved = @{}
		foreach ($n in $script:hxNames) {
			$script:hxSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
	}
	AfterAll {
		foreach ($n in $script:hxSaved.Keys) {
			if ('__unset__' -eq $script:hxSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:hxSaved[$n] }
		}
	}
	BeforeEach {
		$script:histHasSubtitleColumn = $false
		$script:histLockFilePath = Join-Path $TestDrive 'hx.lock'
	}
	It 'Test-HistorySubtitleColumn: 履歴ファイルを読み込めなければ、列なし($false)を返すこと' {
		$script:histFilePath = Join-Path $TestDrive 'hx_missing.csv'
		Test-HistorySubtitleColumn | Should -BeFalse
	}
	It 'Add-HistorySubtitleColumn: ヘッダーが読み取れない履歴ファイルでは、Failedを返し、ロックを解放すること' {
		$script:histFilePath = Join-Path $TestDrive 'hx_empty.csv'
		New-Item -ItemType File -Path $script:histFilePath -Force | Out-Null
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Add-HistorySubtitleColumn | Should -Be 'Failed'
		Should -Invoke Unlock-File -Times 1 -Exactly
		Get-Item -LiteralPath $script:histFilePath | ForEach-Object Length | Should -Be 0
	}
	It 'Get-YtdlProcessCount: プロセス数を取得できなければ、0を返すこと' {
		Mock Get-ProcessCountByPath { throw 'failed' }
		Get-YtdlProcessCount | Should -Be 0
	}
	It 'Test-YtdlCryptoModule: Pythonを起動できなければ、警告せずに終了すること' -Skip:$IsWindows {
		# * 実行権限があるがshebangのインタプリタが存在しないファイルは、起動時に例外になる
		$fakePython = Join-Path $TestDrive 'fakepybroken'
		Set-Content -LiteralPath $fakePython -Value "#!/nonexistent/interpreter`n" -NoNewline
		& chmod +x $fakePython
		$ytdl = Join-Path $TestDrive 'yt-dlp-broken'
		Set-Content -LiteralPath $ytdl -Value ("#!{0}`nprint(1)`n" -f $fakePython) -NoNewline
		$script:preferredYoutubedl = 'yt-dlp'
		$script:ytdlPath = $ytdl
		$warn = @()
		{ Test-YtdlCryptoModule -WarningVariable warn -WarningAction SilentlyContinue } | Should -Not -Throw
		@($warn).Count | Should -Be 0
	}
}

Describe 'Update-IgnoreList(並べ替えの失敗)' {
	BeforeAll {
		$script:uiNames = @('ignoreFilePath', 'ignoreFileSamplePath', 'ignoreLockFilePath')
		$script:uiSaved = @{}
		foreach ($n in $script:uiNames) {
			$script:uiSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
	}
	AfterAll {
		foreach ($n in $script:uiSaved.Keys) {
			if ('__unset__' -eq $script:uiSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:uiSaved[$n] }
		}
	}
	It '書き出す内容を正規化できなければ、警告を出し、元のファイルを変更せず、一時ファイルも残さないこと' {
		$script:ignoreFilePath = Join-Path $TestDrive 'uiignore.conf'
		$script:ignoreFileSamplePath = Join-Path $TestDrive 'uiignore.sample.conf'
		$script:ignoreLockFilePath = Join-Path $TestDrive 'uiignore.lock'
		# * ロックを取得できないと、60秒待ったうえで、正規化とは別の理由(ロックの失敗)で警告が出てしまうため、ロックできる状態にしておく
		$script:fileInfo = @{}
		$script:fileStream = @{}
		New-Item -Path $script:ignoreLockFilePath -ItemType File -Force | Out-Null
		[IO.File]::WriteAllText($script:ignoreFileSamplePath, ";; sample`n", [Text.UTF8Encoding]::new($false))
		[IO.File]::WriteAllText($script:ignoreFilePath, "番組A`n番組B`n", [Text.UTF8Encoding]::new($false))
		Mock Start-Sleep {}
		Mock Write-Warning {}
		# * 単独のサロゲート文字はUnicode正規化で例外になる。UTF-8のファイルには保存できない文字のため、読み込んだ内容として渡す
		Mock Get-Content { @('番組A', ('番組B' + [String][Char]0xD800)) }
		{ Update-IgnoreList -ignoreTitle '番組A' } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.IgnoreFileSortFailed }
		[IO.File]::ReadAllText($script:ignoreFilePath) | Should -Be "番組A`n番組B`n"
		@(Get-ChildItem -LiteralPath $TestDrive -Filter 'uiignore.conf.*.tmp').Count | Should -Be 0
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

Describe 'Resolve-SubtitleRecheck' {
	BeforeEach {
		$script:rsrVideoInfo = [PSCustomObject]@{ episodePageURL = 'https://tver.jp/episodes/ep1' ; fileName = 'a.mp4' ; seriesName = 's' ; isSubtitle = $true }
		$script:rsrHist = @()
		$script:rsrIgnore = @()
		$script:rsrStatus = '1'
		Mock Get-LatestHistoryCached { $script:rsrHist }
		Mock Get-IgnoreListCached { $script:rsrIgnore }
		Mock Get-VideoSubtitleStatus { $script:rsrStatus }
	}
	It '同じ番組の履歴がなければ、何もせず、履歴だけ読み込んで返すこと' {
		$hist = $null ; $result = $null
		Resolve-SubtitleRecheck -VideoInfo $script:rsrVideoInfo -HistFileData ([Ref]$hist) -Result ([Ref]$result) | Out-Null
		$result.Stop | Should -BeFalse
		$result.Recheck | Should -BeFalse
		$result.Status | Should -BeNullOrEmpty
		@($hist).Count | Should -Be 0
		Should -Invoke Get-VideoSubtitleStatus -Times 0 -Exactly
	}
	It '字幕ありで保存済みの番組なら、字幕の確認をしないこと' {
		$script:rsrHist = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep1' ; subtitle = '1' })
		$hist = $null ; $result = $null
		Resolve-SubtitleRecheck -VideoInfo $script:rsrVideoInfo -HistFileData ([Ref]$hist) -Result ([Ref]$result) | Out-Null
		$result.Recheck | Should -BeFalse
		$result.Stop | Should -BeFalse
		@($hist).Count | Should -Be 1
		Should -Invoke Get-VideoSubtitleStatus -Times 0 -Exactly
	}
	It '字幕の追加で再ダウンロード済み(2)の番組なら、字幕が提供されていても、字幕の確認も再ダウンロードの指示もしないこと' {
		$script:rsrHist = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep1' ; subtitle = '2' })
		$hist = $null ; $result = $null
		Resolve-SubtitleRecheck -VideoInfo $script:rsrVideoInfo -HistFileData ([Ref]$hist) -Result ([Ref]$result) | Out-Null
		$result.Recheck | Should -BeFalse
		$result.Stop | Should -BeFalse
		Should -Invoke Get-VideoSubtitleStatus -Times 0 -Exactly
	}
	It '字幕なしで保存済みで、字幕が追加されていれば、再ダウンロードを指示すること' {
		$script:rsrHist = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep1' ; subtitle = '0' })
		$hist = $null ; $result = $null
		Resolve-SubtitleRecheck -VideoInfo $script:rsrVideoInfo -HistFileData ([Ref]$hist) -Result ([Ref]$result) | Out-Null
		$result.Recheck | Should -BeTrue
		$result.Stop | Should -BeFalse
		$result.Status | Should -Be '1'
	}
	It '字幕なしで保存済みで、字幕が追加されていなければ、中止を指示すること' {
		$script:rsrHist = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep1' ; subtitle = '0' })
		$script:rsrStatus = '0'
		$hist = $null ; $result = $null
		Resolve-SubtitleRecheck -VideoInfo $script:rsrVideoInfo -HistFileData ([Ref]$hist) -Result ([Ref]$result) | Out-Null
		$result.Stop | Should -BeTrue
		$result.Recheck | Should -BeFalse
	}
	It '字幕なしで保存済みでも、ダウンロード対象外リストに合致すれば、字幕を確認せず中止を指示すること' {
		$script:rsrHist = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep1' ; subtitle = '0' })
		$script:rsrIgnore = @('*a.mp4*')
		$hist = $null ; $result = $null
		Resolve-SubtitleRecheck -VideoInfo $script:rsrVideoInfo -HistFileData ([Ref]$hist) -Result ([Ref]$result) | Out-Null
		$result.Stop | Should -BeTrue
		Should -Invoke Get-VideoSubtitleStatus -Times 0 -Exactly
	}
}

Describe 'Resolve-DownloadDecision' {
	BeforeEach {
		$script:rddFile = Join-Path $TestDrive ('v{0}.mp4' -f [Guid]::NewGuid().ToString('N'))
		$script:rddVideoInfo = [PSCustomObject]@{ fileRelPath = 'series/a.mp4' ; filePath = $script:rddFile ; fileName = 'a.mp4' }
		$script:downloadWhenEpisodeIdChanged = $false
		Mock Write-Warning {}
		Mock Format-HistoryRecord { [PSCustomObject]@{ videoName = $script:rddVideoInfo.fileName ; videoValidated = $script:rddVideoInfo.validated } }
		Mock Register-IgnoredVideo {}
	}
	It '番組のファイル名が取得できていなければ、警告を出して中止を指示すること' {
		$script:rddVideoInfo.fileRelPath = ''
		$result = $null
		Resolve-DownloadDecision -VideoInfo $script:rddVideoInfo -HistFileData @() -Result ([Ref]$result) | Out-Null
		$result.Stop | Should -BeTrue
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.FileNameRetrievalFailed }
	}
	It '履歴にあれば、検証済みのスキップとして記録し、ダウンロードしないこと' {
		$hist = @([PSCustomObject]@{ videoPath = 'series/a.mp4' })
		$result = $null
		Resolve-DownloadDecision -VideoInfo $script:rddVideoInfo -HistFileData $hist -Result ([Ref]$result) | Out-Null
		$result.Stop | Should -BeFalse
		$result.SkipDownload | Should -BeTrue
		$result.NewVideo.videoName | Should -Be '-- SKIPPED --'
		$result.NewVideo.videoValidated | Should -Be '1'
		$script:rddVideoInfo.fileName | Should -Be '-- SKIPPED --'
	}
	It '履歴になくても実ファイルがあれば、未検証のスキップとして記録し、ダウンロードしないこと' {
		New-Item -ItemType File -Path $script:rddFile -Force | Out-Null
		$result = $null
		Resolve-DownloadDecision -VideoInfo $script:rddVideoInfo -HistFileData @() -Result ([Ref]$result) | Out-Null
		$result.SkipDownload | Should -BeTrue
		$result.NewVideo.videoValidated | Should -Be '0'
	}
	It '履歴にも実ファイルにもなく、対象外リストにも合致しなければ、ダウンロードすることを知らせること' {
		$result = $null
		$out = @(Resolve-DownloadDecision -VideoInfo $script:rddVideoInfo -HistFileData @() -Result ([Ref]$result))
		$out | Should -Contain $script:msg.DownloadEpisodeAdded
		$result.Stop | Should -BeFalse
		$result.SkipDownload | Should -BeFalse
		$result.NewVideo.videoName | Should -Be 'a.mp4'
		$result.NewVideo.videoValidated | Should -Be '0'
	}
	It 'ダウンロード対象外リストに合致すれば、その記録を返し、ダウンロードしないこと' {
		Mock Register-IgnoredVideo { $Result.Value = [PSCustomObject]@{ videoName = '-- IGNORED --' } }
		$result = $null
		Resolve-DownloadDecision -VideoInfo $script:rddVideoInfo -HistFileData @() -Result ([Ref]$result) | Out-Null
		$result.SkipDownload | Should -BeTrue
		$result.NewVideo.videoName | Should -Be '-- IGNORED --'
	}
}

Describe 'Save-VideoHistory' {
	BeforeEach {
		$script:svhHist = Join-Path $TestDrive ('h{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:histFilePath = $script:svhHist
		$script:histLockFilePath = Join-Path $TestDrive 'h.lock'
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		Mock Start-Sleep {}
		Mock Write-Warning {}
		Mock Add-LatestHistoryCache {}
	}
	It '履歴CSVに1行追記し、キャッシュにも反映して、成功を返すこと' {
		$row = [PSCustomObject]@{ videoName = 'a.mp4' ; videoPath = 'a.mp4' }
		$ok = $false
		Save-VideoHistory -NewVideo $row -Result ([Ref]$ok)
		$ok | Should -BeTrue
		@(Import-Csv -LiteralPath $script:svhHist -Encoding UTF8).Count | Should -Be 1
		Should -Invoke Add-LatestHistoryCache -Times 1 -Exactly
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
	It '追記に失敗したら、警告を出して失敗を返し、ロックは解除すること' {
		Mock Export-Csv { throw 'boom' }
		Mock Start-Sleep {}
		$ok = $true
		Save-VideoHistory -NewVideo ([PSCustomObject]@{ videoName = 'a.mp4' }) -Result ([Ref]$ok)
		$ok | Should -BeFalse
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.HistUpdateFailed }
		Should -Invoke Add-LatestHistoryCache -Times 0 -Exactly
		Should -Invoke Unlock-File -Times 1 -Exactly
	}
	Context '別の処理が、先に同じ番組を登録しているとき(-SkipIfRegistered)' {
		BeforeEach {
			$script:svhSavedHist = if (Test-Path Variable:Script:histFilePath) { $script:histFilePath } else { $null }
			$script:histFilePath = Join-Path $TestDrive ('svh{0}.csv' -f [Guid]::NewGuid().ToString('N'))
			$script:svhRow = { param($id, $subtitle = '') [PSCustomObject]@{ videoPage = "https://tver.jp/episodes/$id" ; videoName = 'a.mp4' ; videoPath = 'a.mp4' ; downloadDate = '2026-01-01 00:00:00' ; videoValidated = '0' ; subtitle = $subtitle } }
			Mock Wait-FileLock {}
			Mock Unlock-File {}
			Mock Start-Sleep {}
			Mock Write-Warning {}
			Mock Add-CsvRecordWithRetry {}
		}
		AfterEach { $script:histFilePath = $script:svhSavedHist }
		It '追記せず、警告を出し、Resultを$falseにして、ロックを解除すること' {
			(& $script:svhRow 'ep1') | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
			$ok = $true
			Save-VideoHistory -NewVideo (& $script:svhRow 'ep1') -Result ([Ref]$ok) -SkipIfRegistered
			$ok | Should -BeFalse
			Should -Invoke Add-CsvRecordWithRetry -Times 0 -Exactly
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.DownloadStartedByOther }
			Should -Invoke Unlock-File -Times 1 -Exactly
		}
		It '別の番組だけが登録されていれば、追記すること' {
			(& $script:svhRow 'ep2') | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
			$ok = $false
			Save-VideoHistory -NewVideo (& $script:svhRow 'ep1') -Result ([Ref]$ok) -SkipIfRegistered
			$ok | Should -BeTrue
			Should -Invoke Add-CsvRecordWithRetry -Times 1 -Exactly
		}
		It '指定しなければ(個別ダウンロードなど)、これまでどおり追記すること' {
			(& $script:svhRow 'ep1') | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
			$ok = $false
			Save-VideoHistory -NewVideo (& $script:svhRow 'ep1') -Result ([Ref]$ok)
			$ok | Should -BeTrue
		}
		It '字幕の追加による再ダウンロードは、履歴が「<subtitle>」なら、追記が<expected>になること' -ForEach @(
			@{ subtitle = '0' ; expected = $true }
			@{ subtitle = '2' ; expected = $false }
		) {
			(& $script:svhRow 'ep1' $subtitle) | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
			$ok = $null
			Save-VideoHistory -NewVideo (& $script:svhRow 'ep1' '2') -Result ([Ref]$ok) -SkipIfRegistered -SubtitleRecheck
			$ok | Should -Be $expected
		}
		It '字幕なし(0)で登録されたばかりの番組は、字幕の追加による再ダウンロードでなければ、追記しないこと' {
			(& $script:svhRow 'ep1' '0') | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
			$ok = $true
			Save-VideoHistory -NewVideo (& $script:svhRow 'ep1' '0') -Result ([Ref]$ok) -SkipIfRegistered
			$ok | Should -BeFalse
		}
		It '履歴を読めなければ、追記せず、警告を出すこと(ダウンロードも始めない)' {
			$ok = $true
			Save-VideoHistory -NewVideo (& $script:svhRow 'ep1') -Result ([Ref]$ok) -SkipIfRegistered
			$ok | Should -BeFalse
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.HistUpdateFailed }
		}
	}
}

Describe 'Add-ListRecordToHistory' {
	BeforeAll {
		$script:lhSaved = @{}
		foreach ($n in 'histFilePath', 'histLockFilePath') { $script:lhSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' } }
		function script:New-LhListRecord {
			Param ([String]$Id)
			[PSCustomObject]@{ episodeID = $Id ; seriesName = 'シリーズ' ; seriesPageURL = 'https://tver.jp/series/sr1' ; seasonName = '本編' ; episodeName = '第1話 "春", 前編' ; media = 'テスト局' ; broadcastDate = '1月1日(木)放送分' ; keyword = 'tag/anime' }
		}
		function script:Add-LhHistoryRow {
			Param ([String]$Id, [String]$Validated, [String]$Date = '2026-01-01 00:00:00')
			Add-Content -LiteralPath $script:histFilePath -Value ('"https://tver.jp/episodes/{0}","","k","s","","t","m","b","{1}","d","n.mp4","d/n.mp4","{2}","1"' -f $Id, $Date, $Validated) -Encoding UTF8
		}
	}
	AfterAll {
		foreach ($n in $script:lhSaved.Keys) {
			if ('__unset__' -eq $script:lhSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:lhSaved[$n] }
		}
	}
	BeforeEach {
		$script:histFilePath = Join-Path $TestDrive ('hist{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:histLockFilePath = '{0}.lock' -f $script:histFilePath
		Set-Content -LiteralPath $script:histFilePath -Value '"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated","subtitle"' -Encoding UTF8
		Mock Start-Sleep {}
		Mock Wait-FileLock {}
		Mock Unlock-File {}
	}
	It 'リストの番組を、対象外の印(#)を除いて、ダウンロード対象外と同じ形の履歴として追記すること' {
		Add-ListRecordToHistory -ListRecord @((New-LhListRecord 'ep1'), (New-LhListRecord '#ep2'))
		$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
		$rows.videoPage | Should -Be @('https://tver.jp/episodes/ep1', 'https://tver.jp/episodes/ep2')
		$rows[1].videoSeriesPage | Should -Be 'https://tver.jp/series/sr1'
		$rows[1].genre | Should -Be 'tag/anime'
		$rows[1].series | Should -Be 'シリーズ'
		$rows[1].season | Should -Be '本編'
		$rows[1].title | Should -Be '第1話 "春", 前編'
		$rows[1].media | Should -Be 'テスト局'
		$rows[1].broadcastDate | Should -Be '1月1日(木)放送分'
		$rows[1].videoName | Should -Be '-- IGNORED --'
		$rows[1].videoPath | Should -Be '-- IGNORED --'
		# 字幕の再確認の対象(0)にしない
		$rows[1].subtitle | Should -Be ''
	}
	It '履歴の整理で消えず、整合性検証の対象にならないこと' {
		Add-ListRecordToHistory -ListRecord @(New-LhListRecord 'ep1')
		Optimize-HistoryFile
		Limit-HistoryFile -retentionPeriod 30
		Repair-HistoryFile
		$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
		$rows.Count | Should -Be 1
		@(Select-UnvalidatedHistory -Hist $rows).Count | Should -Be 0
	}
	It 'リストに無い列(古い版で作ったリスト)は、空にして追記すること' {
		Add-ListRecordToHistory -ListRecord @([PSCustomObject]@{ episodeID = 'ep1' ; episodeName = '第1話' })
		$row = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)[0]
		$row.title | Should -Be '第1話'
		$row.series | Should -Be ''
	}
	It 'すでに履歴にある番組は、ダウンロードの記録を隠さないよう、追記しないこと' {
		Add-LhHistoryRow -Id 'ep1' -Validated '1'
		Add-ListRecordToHistory -ListRecord @((New-LhListRecord 'ep1'), (New-LhListRecord 'ep2'), (New-LhListRecord '#ep2'))
		$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
		$rows.videoPage | Should -Be @('https://tver.jp/episodes/ep1', 'https://tver.jp/episodes/ep2')
		$rows[0].videoPath | Should -Be 'd/n.mp4'
	}
	It '最新の履歴が「3:チェック失敗」の番組は、また取り直されないよう、追記すること' {
		Add-LhHistoryRow -Id 'ep1' -Validated '1' -Date '2026-01-01 00:00:00'
		Add-LhHistoryRow -Id 'ep1' -Validated '3' -Date '2026-01-01 00:00:00'
		Add-ListRecordToHistory -ListRecord @(New-LhListRecord 'ep1')
		Repair-HistoryFile
		$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
		$rows.Count | Should -Be 1
		$rows[0].videoPath | Should -Be '-- IGNORED --'
	}
	It '履歴のファイルがまだ無くても、見出しを付けて作ること' {
		Remove-Item -LiteralPath $script:histFilePath
		Add-ListRecordToHistory -ListRecord @(New-LhListRecord 'ep1')
		@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)[0].videoPage | Should -Be 'https://tver.jp/episodes/ep1'
	}
	It '移した番組は、次のダウンロードの確認で、履歴にある番組として飛ばされること' {
		Add-ListRecordToHistory -ListRecord @(New-LhListRecord '#ep1')
		$episodeIDs, $processedCount = Invoke-HistoryMatchCheck @('ep1', 'ep9')
		@($episodeIDs) | Should -Be @('ep9')
		$processedCount | Should -Be 1
	}
	It 'エピソードIDが空の行は、例外にして、1件も追記しないこと' {
		{ Add-ListRecordToHistory -ListRecord @((New-LhListRecord 'ep1'), (New-LhListRecord '#')) } | Should -Throw -ExpectedMessage $script:msg.WebTableMoveInvalid
		@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 0
	}
}

Describe 'Start-VideoDownloadProcess' {
	BeforeEach {
		$script:sdpDir = Join-Path $TestDrive ('d{0}' -f [Guid]::NewGuid().ToString('N'))
		$script:sdpVideoInfo = [PSCustomObject]@{ fileDir = $script:sdpDir }
		$script:sortVideoBySeries = $true
		$script:ytdlRandomIp = $false
		$script:proxyUrl = ''
		Mock Invoke-Ytdl {}
		Mock Start-Sleep {}
		Mock Write-Warning {}
	}
	It '番組ごとのディレクトリを作成して、youtube-dlを起動すること' {
		Start-VideoDownloadProcess -VideoInfo $script:sdpVideoInfo 6>$null
		Test-Path -LiteralPath $script:sdpDir -PathType Container | Should -BeTrue
		Should -Invoke Invoke-Ytdl -Times 1 -Exactly
	}
	It '番組ごとのディレクトリが不要な設定なら、作成しないこと' {
		$script:sortVideoBySeries = $false
		Start-VideoDownloadProcess -VideoInfo $script:sdpVideoInfo 6>$null
		Test-Path -LiteralPath $script:sdpDir | Should -BeFalse
		Should -Invoke Invoke-Ytdl -Times 1 -Exactly
	}
	It 'ディレクトリを作れなければ、警告を出し、youtube-dlを起動しないこと' {
		Mock New-Item { throw 'boom' }
		Start-VideoDownloadProcess -VideoInfo $script:sdpVideoInfo 6>$null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.CreateEpisodeDirFailed }
		Should -Invoke Invoke-Ytdl -Times 0 -Exactly
	}
	It 'youtube-dlの起動に失敗したら、警告を出すこと' {
		Mock Invoke-Ytdl { throw 'boom' }
		Start-VideoDownloadProcess -VideoInfo $script:sdpVideoInfo 6>$null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.InvokeYtdlFailed }
	}
	It 'IPの偽装とプロキシを併用するときは、注意書きを表示すること' {
		$script:ytdlRandomIp = $true ; $script:proxyUrl = 'http://proxy.example:8080'
		$out = @(Start-VideoDownloadProcess -VideoInfo $script:sdpVideoInfo 6>$null)
		$out | Should -Contain $script:msg.NotifyYtdlOptions1
	}
}

#----------------------------------------------------------------------
# 履歴キャッシュの索引
#----------------------------------------------------------------------
Describe '履歴キャッシュの索引' {
	AfterEach { Remove-Variable -Name histCache, histIndex, histIdSet, histCacheStamp -Scope Script -ErrorAction SilentlyContinue }
	It 'Get-LatestHistoryRecord: キャッシュの索引からレコードを取得し、なければnullを返す' {
		$script:histCache = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a/a.mp4' ; subtitle = '0' })
		(Get-LatestHistoryRecord -VideoPage 'https://tver.jp/episodes/ep_a').subtitle | Should -Be '0'
		Get-LatestHistoryRecord -VideoPage 'https://tver.jp/episodes/ep_none' | Should -BeNullOrEmpty
	}
	It 'Add-LatestHistoryCache: 追加した番組が索引から引け、置き換え後は1件のまま' {
		$script:histCache = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a/a.mp4' ; subtitle = '0' })
		Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a/a2.mp4' ; subtitle = '1' })
		Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_b' ; videoPath = 'b/b.mp4' ; subtitle = '1' })
		@($script:histCache).Count | Should -Be 2
		(Get-LatestHistoryRecord -VideoPage 'https://tver.jp/episodes/ep_a').subtitle | Should -Be '1'
		(Get-HistoryCacheIndex).Paths.Contains('b/b.mp4') | Should -BeTrue
	}
	It 'Add-LatestHistoryCache: 保存パスが変わったレコードに置き換えたら、古いパスを索引から外し、新しいパスを入れる' {
		$script:histCache = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a/old.mp4' ; subtitle = '1' })
		(Get-HistoryCacheIndex).Paths.Contains('a/old.mp4') | Should -BeTrue
		Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a/new.mp4' ; subtitle = '1' })
		(Get-HistoryCacheIndex).Paths.Contains('a/old.mp4') | Should -BeFalse
		(Get-HistoryCacheIndex).Paths.Contains('a/new.mp4') | Should -BeTrue
	}
	It 'Add-LatestHistoryCache: 別の番組が同じ保存パスを持っていれば、置き換えても古いパスを索引に残す' {
		$script:histCache = @(
			[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'x/same.mp4' ; subtitle = '1' }
			[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_b' ; videoPath = 'x/same.mp4' ; subtitle = '1' }
		)
		Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'x/other.mp4' ; subtitle = '1' })
		(Get-HistoryCacheIndex).Paths.Contains('x/same.mp4') | Should -BeTrue
		# 残っていた番組も置き換えれば、外れること
		Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_b' ; videoPath = 'x/other2.mp4' ; subtitle = '1' })
		(Get-HistoryCacheIndex).Paths.Contains('x/same.mp4') | Should -BeFalse
	}
	It 'Add-LatestHistoryCache: 同じ保存パスのまま置き換えても、パスを索引に残す' {
		$script:histCache = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a/a.mp4' ; subtitle = '0' })
		Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a/a.mp4' ; subtitle = '1' })
		(Get-HistoryCacheIndex).Paths.Contains('a/a.mp4') | Should -BeTrue
	}
	It 'Add-LatestHistoryCache: キャッシュ未設定なら何もしない' {
		Add-LatestHistoryCache ([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_x' })
		Test-LatestHistoryCacheActive | Should -BeFalse
	}
}

Describe 'Get-VideoCountMessage' {
	BeforeAll {
		$script:savedMsg = $script:msg
		$script:msg = [PSCustomObject]@{ VideoCountWhenZero = 'Z{0}/{1}' ; VideoCountNonZero = 'N{0}/{1}' ; VideoCountWithRecheck = 'R{0}/{1}/{2}' }
	}
	AfterAll { $script:msg = $script:savedMsg }
	AfterEach { Remove-Variable -Name histCache, histIndex, histIdSet, histCacheStamp -Scope Script -ErrorAction SilentlyContinue }
	It '字幕の再確認の対象があれば新規と分けて表示する' {
		Mock Test-SubtitleTrackingEnabled { $true }
		$script:histCache = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a' ; subtitle = '0' })
		Get-VideoCountMessage -EpisodeIDs @('ep_a', 'ep_b') -ProcessedCount 5 | Should -Be 'R1/1/5'
	}
	It '再確認の対象がなければ従来の表示' {
		Mock Test-SubtitleTrackingEnabled { $true }
		$script:histCache = @([PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep_a' ; videoPath = 'a' ; subtitle = '1' })
		Get-VideoCountMessage -EpisodeIDs @('ep_a') -ProcessedCount 2 | Should -Be 'N1/2'
		Get-VideoCountMessage -EpisodeIDs @() -ProcessedCount 2 | Should -Be 'Z0/2'
	}
}

#----------------------------------------------------------------------
# フォルダをまとめて削除
#----------------------------------------------------------------------
Describe 'Remove-DirectoryWithProgress / Remove-EmptyDownloadDirectory' {
	BeforeEach {
		$script:savedDownloadBaseDir = $script:downloadBaseDir
		$script:savedEnableMultithread = $script:enableMultithread
		$script:savedMultithreadNum = $script:multithreadNum
		$script:multithreadNum = 2
		$script:downloadBaseDir = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($dir in 'empty1', 'empty2', 'hidden', 'video') { New-Item -ItemType Directory -Path (Join-Path $script:downloadBaseDir $dir) -Force | Out-Null }
		Set-Content -LiteralPath (Join-Path $script:downloadBaseDir 'video/a.mp4') -Value 'video'
		Set-Content -LiteralPath (Join-Path $script:downloadBaseDir 'hidden/.DS_Store') -Value 'hidden'
		if ($IsWindows) { (Get-Item -LiteralPath (Join-Path $script:downloadBaseDir 'hidden/.DS_Store')).Attributes = 'Hidden' }
		Mock Update-ProgressToast {}
	}
	AfterEach {
		$script:downloadBaseDir = $script:savedDownloadBaseDir
		$script:enableMultithread = $script:savedEnableMultithread
		$script:multithreadNum = $script:savedMultithreadNum
	}
	It '空のフォルダと、隠しファイルしかないフォルダだけを削除すること(並列処理: <_>)' -ForEach @($true, $false) {
		$script:enableMultithread = $_
		$output = @(Remove-EmptyDownloadDirectory -ToastGroup 'Move')
		@(Get-ChildItem -LiteralPath $script:downloadBaseDir -Force).Name | Should -Be @('video')
		$output.Count | Should -Be 3
		$output | Should -Contain ('　1/3 - {0}' -f (Join-Path $script:downloadBaseDir 'empty1'))
	}
	It '順番に削除するときは、指定したグループのトースト通知を更新し、1件目は残り時間を表示しないこと' {
		$script:enableMultithread = $false
		Remove-EmptyDownloadDirectory -ToastGroup 'Move' | Out-Null
		Should -Invoke Update-ProgressToast -Times 3 -Exactly -ParameterFilter { $Group -eq 'Move' }
		Should -Invoke Update-ProgressToast -Times 1 -Exactly -ParameterFilter { ($LeftText -eq '1/3') -and ($RightText -eq '') -and ($Rate -eq 0) }
		Should -Invoke Update-ProgressToast -Times 1 -Exactly -ParameterFilter { ($LeftText -eq '3/3') -and ($RightText -ne '') -and ($Rate -eq 1) }
	}
	It '削除できないフォルダは警告を出し、残りの削除を続けること(並列処理: <_>)' -ForEach @($true, $false) {
		$script:enableMultithread = $_
		$missing = [System.IO.DirectoryInfo]::new((Join-Path $script:downloadBaseDir 'missing'))
		$output = @(Remove-DirectoryWithProgress -Directory $missing, (Get-Item -LiteralPath (Join-Path $script:downloadBaseDir 'video')) -FailureMessage 'NG {0}' -ToastGroup 'Delete' -NameOnly 3>&1)
		@($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }).Message | Should -Be @('NG {0}' -f $missing.FullName)
		$output | Should -Contain '　2/2 - video'
		Test-Path -LiteralPath (Join-Path $script:downloadBaseDir 'video') | Should -BeFalse
	}
	It '削除するフォルダがないときは、何も表示しないこと' {
		$script:downloadBaseDir = Join-Path $script:downloadBaseDir 'video'
		Remove-EmptyDownloadDirectory -ToastGroup 'Delete' | Should -BeNullOrEmpty
		Should -Not -Invoke Update-ProgressToast
	}
}
