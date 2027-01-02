Import-Module Pester -MinimumVersion 6.0

# region BeforeAll

#----------------------------------------------------------------------
# テスト対象ファイルの読み込み
#----------------------------------------------------------------------
BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$script:scriptRoot = Convert-Path (Join-Path $script:repoRoot 'src')
	$script:msg = (Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json).'ja-JP'
	foreach ($file in @('common_error_functions.ps1', 'common_system_functions.ps1', 'tver_access_functions.ps1', 'tverrec_startup_functions.ps1', 'tverrec_destination_functions.ps1', 'diagnosis_functions.ps1')) { . (Join-Path $script:scriptRoot ('functions/{0}' -f $file)) }
	Write-Host ('　テスト対象の読み込みを行いました')

	# 終了コードと出力を指定した、偽のコマンドを作る(macOS・Linux用)
	function New-FakeCommand {
		Param ([String]$Name, [String]$Body)
		$path = Join-Path $TestDrive $Name
		Set-Content -LiteralPath $path -Value ("#!/bin/sh`n{0}`n" -f $Body) -NoNewline
		& chmod +x $path
		return $path
	}
}

# endregion BeforeAll

Describe 'メッセージ' {
	It '診断のソースで使うメッセージが、日本語と英語の両方にあること' {
		$lang = Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json
		$source = (Get-Content -LiteralPath (Join-Path $script:scriptRoot 'diagnose.ps1') -Raw) + (Get-Content -LiteralPath (Join-Path $script:scriptRoot 'functions/diagnosis_functions.ps1') -Raw)
		$keys = [Regex]::Matches($source, '\$script:msg\.(\w+)').ForEach({ $_.Groups[1].Value }) | Sort-Object -Unique
		$keys.Count | Should -BeGreaterThan 30
		foreach ($culture in @('ja-JP', 'en-US')) { $keys.Where({ $lang.$culture.PSObject.Properties.Name -notcontains $_ }) | Should -BeNullOrEmpty }
	}
}

Describe 'Test-DiagnosisPowerShell' {
	It 'バージョン <Version> は <Expected>' -ForEach @(
		@{ Version = '5.1.19041.1' ; Expected = 'Error' }
		@{ Version = '7.0.0' ; Expected = 'OK' }
		@{ Version = '7.6.0-preview.1' ; Expected = 'OK' }
		@{ Version = '10.0.0' ; Expected = 'OK' }
	) { (Test-DiagnosisPowerShell -Version $Version).Status | Should -Be $Expected }
}

Describe 'Test-DiagnosisInstallDir' {
	BeforeEach {
		$script:root = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($name in @('bin', 'conf', 'db', 'log', 'resources/lock')) { New-Item -ItemType Directory -Path (Join-Path $script:root $name) -Force | Out-Null }
	}
	It '必要なフォルダがそろっていればOKで、一時ファイルを残さない' {
		(Test-DiagnosisInstallDir -RootDir $script:root).Status | Should -Be 'OK'
		Get-ChildItem -LiteralPath $script:root -Recurse -File -Force | Should -BeNullOrEmpty
	}
	It 'パスに空白があっても、必要なフォルダがそろっていればOK' {
		$spaced = Join-Path $TestDrive ('my app {0}' -f [Guid]::NewGuid().ToString('N'))
		Move-Item -LiteralPath $script:root -Destination $spaced
		(Test-DiagnosisInstallDir -RootDir $spaced).Status | Should -Be 'OK'
	}
	It 'フォルダが足りなければ、その場所を示す' {
		Remove-Item -LiteralPath (Join-Path $script:root 'db') -Recurse
		$r = Test-DiagnosisInstallDir -RootDir $script:root
		$r.Status | Should -Be 'Error'
		$r.Location | Should -Be (Join-Path $script:root 'db')
	}
	It '書き込めないフォルダがあればError' {
		Mock Test-DirectoryWritable { $Path -notlike '*log' }
		$r = Test-DiagnosisInstallDir -RootDir $script:root
		$r.Status | Should -Be 'Error'
		$r.Detail | Should -Be $script:msg.DiagNotWritable
		$r.Location | Should -Be (Join-Path $script:root 'log')
	}
}

Describe 'Test-DirectoryWritable' {
	It '存在しないフォルダは$false' { Test-DirectoryWritable -Path (Join-Path $TestDrive 'nothing') | Should -BeFalse }
	It '書き込めるフォルダは$true' { Test-DirectoryWritable -Path $TestDrive | Should -BeTrue }
}

Describe 'Test-DiagnosisDirectory' {
	BeforeAll { $script:dirParam = @{ Id = 'WorkDir' ; Name = 'work' ; SettingName = '$script:downloadWorkDir' ; SettingFile = '/conf/user_setting.ps1' } }
	It '未設定ならError' {
		$r = Test-DiagnosisDirectory @script:dirParam -Path ''
		$r.Status | Should -Be 'Error'
		$r.Fix | Should -BeLike '*$script:downloadWorkDir*'
	}
	It '存在しなければ、作成せずにError' {
		$path = Join-Path $TestDrive 'missing-dir'
		$r = Test-DiagnosisDirectory @script:dirParam -Path $path
		$r.Status | Should -Be 'Error'
		$r.Location | Should -Be $path
		Test-Path -LiteralPath $path | Should -BeFalse
	}
	It '任意のフォルダが存在しなければWarning' { (Test-DiagnosisDirectory @script:dirParam -Path (Join-Path $TestDrive 'missing-dir') -Optional).Status | Should -Be 'Warning' }
	It '[]を含むパスでも確認できる' {
		$path = (New-Item -ItemType Directory -Path (Join-Path $TestDrive 'video[1]')).FullName
		(Test-DiagnosisDirectory @script:dirParam -Path $path).Status | Should -Be 'OK'
	}
}

Describe 'Test-DiagnosisTool' {
	It 'なければ、自動更新が有効ならWarning、無効ならError' {
		$path = Join-Path $TestDrive 'no-tool'
		(Test-DiagnosisTool -Id 'ffmpeg' -Path $path -VersionArgument '-version' -AutoUpdate).Status | Should -Be 'Warning'
		(Test-DiagnosisTool -Id 'ffmpeg' -Path $path -VersionArgument '-version').Status | Should -Be 'Error'
	}
	It '起動できればバージョンを取り出す: <Expected>' -Skip:$IsWindows -ForEach @(
		@{ Text = 'ffmpeg version 7.1.1-static Copyright (c)' ; Expected = '7.1.1-static' }
		@{ Text = '2026.12.12' ; Expected = '2026.12.12' }
	) {
		$r = Test-DiagnosisTool -Id 'tool' -Path (New-FakeCommand 'tool-ok' "echo '$Text'; echo second") -VersionArgument '-version'
		$r.Status | Should -Be 'OK'
		$r.Detail | Should -Be $Expected
	}
	It '終了コードが0以外ならErrorで、理由を示す' -Skip:$IsWindows {
		$r = Test-DiagnosisTool -Id 'tool' -Path (New-FakeCommand 'tool-ng' 'echo broken >&2; exit 3') -VersionArgument '-version'
		$r.Status | Should -Be 'Error'
		$r.Detail | Should -BeLike '*exit code 3 broken*'
		$r.Fix | Should -Be ($script:msg.FixDiagToolNotRunnable -f 'tool-ng')
	}
	It 'Pythonが古くて起動できなければ、削除ではなくPythonの更新を案内する' -Skip:$IsWindows {
		$r = Test-DiagnosisTool -Id 'yt-dlp' -Path (New-FakeCommand 'yt-dlp-old-python' 'echo "ImportError: You are using an unsupported version of Python. Only Python versions 3.11 and above are supported by yt-dlp" >&2; exit 1') -VersionArgument '--version'
		$r.Status | Should -Be 'Error'
		$r.Fix | Should -Be ($script:msg.FixDiagPythonVersion -f '3.11')
	}
	It '強制終了されたら、そのことを示し、入れ直しを案内しない' -Skip:$IsWindows {
		$r = Test-DiagnosisTool -Id 'ffmpeg' -Path (New-FakeCommand 'tool-killed' 'kill -9 $$') -VersionArgument '-version'
		$r.Status | Should -Be 'Error'
		$r.Detail | Should -Be ($script:msg.DiagToolKilled -f 'exit code 137')
		$r.Fix | Should -Be ($script:msg.FixDiagToolKilled -f 'tool-killed')
	}
	It '実行ファイルでなければError' {
		$path = Join-Path $TestDrive 'not-executable.exe'
		Set-Content -LiteralPath $path -Value 'text'
		(Test-DiagnosisTool -Id 'tool' -Path $path -VersionArgument '-version').Status | Should -Be 'Error'
	}
}

Describe 'Invoke-DiagnosisCommand' -Skip:$IsWindows {
	It '制限時間を過ぎたら終了させる' {
		$watch = [Diagnostics.Stopwatch]::StartNew()
		$r = Invoke-DiagnosisCommand -Path (New-FakeCommand 'slow' 'sleep 30') -ArgumentList 'x' -TimeoutSec 1
		$r.Success | Should -BeFalse
		$r.ErrorText | Should -Be ($script:msg.DiagTimeout -f 1)
		$watch.Elapsed.TotalSeconds | Should -BeLessThan 15
	}
	It '標準エラー出力が多くても止まらない' {
		$r = Invoke-DiagnosisCommand -Path (New-FakeCommand 'noisy' 'i=0; while [ $i -lt 5000 ]; do echo "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" >&2; i=$((i+1)); done; echo done') -ArgumentList 'x' -TimeoutSec 20
		$r.Success | Should -BeTrue
		$r.Output | Should -Be 'done'
	}
}

Describe 'Test-DiagnosisPython' -Skip:$IsWindows {
	BeforeAll {
		$script:newYtdl = { Param ($Python) $p = Join-Path $TestDrive 'yt-dlp' ; Set-Content -LiteralPath $p -Value ("#!{0}`n" -f $Python) ; $p }
	}
	It 'pycryptodomexがあればOK' {
		$r = Test-DiagnosisPython -YtdlPath (& $script:newYtdl (New-FakeCommand 'py-ok' 'echo Python 3.13.1'))
		$r.Status | Should -Be 'OK'
		$r.Detail | Should -Be '3.13.1'
	}
	It 'pycryptodomexがなければWarning' {
		(Test-DiagnosisPython -YtdlPath (& $script:newYtdl (New-FakeCommand 'py-ng' '[ "$1" = "-c" ] && exit 1; echo Python 3.13.1'))).Status | Should -Be 'Warning'
	}
	It '<Version> で必要なバージョンが「<Required>」なら <Expected>' -ForEach @(
		@{ Version = '3.9.6' ; Required = '3.11' ; Expected = 'Error' }
		@{ Version = '3.11.0' ; Required = '3.11' ; Expected = 'OK' }
		@{ Version = '3.9.6' ; Required = '' ; Expected = 'OK' }
	) {
		$r = Test-DiagnosisPython -YtdlPath (& $script:newYtdl (New-FakeCommand 'py-version' "echo Python $Version")) -RequiredVersion $Required
		$r.Status | Should -Be $Expected
		if ($Expected -eq 'Error') { $r.Fix | Should -Be ($script:msg.FixDiagPythonVersion -f $Required) }
	}
	It 'yt-dlpがまだなくても、python3が古ければError' {
		$python = New-FakeCommand 'python3' 'echo Python 3.9.6'
		Mock Get-Command { [PSCustomObject]@{ Source = $python } } -ParameterFilter { $Name -eq 'python3' }
		$r = Test-DiagnosisPython -YtdlPath (Join-Path $TestDrive 'no-yt-dlp')
		$r.Status | Should -Be 'Error'
		$r.Detail | Should -BeLike '3.9.6*'
	}
	It 'Pythonを内蔵したyt-dlpが自動で入る環境なら、何も返さない' {
		Mock Get-YtdlStandaloneName { 'yt-dlp_test' }
		Test-DiagnosisPython -YtdlPath (Join-Path $TestDrive 'no-yt-dlp') -Kind 'yt-dlp' | Should -BeNullOrEmpty
	}
	It 'Pythonがなければ Error' {
		$r = Test-DiagnosisPython -YtdlPath (& $script:newYtdl '/usr/bin/env nosuchpython')
		$r.Status | Should -Be 'Error'
		$r.Detail | Should -BeLike 'nosuchpython*'
	}
	It 'Pythonを使わないyt-dlpなら何も返さない' {
		$path = Join-Path $TestDrive 'yt-dlp-binary'
		Set-Content -LiteralPath $path -Value 'binary'
		Test-DiagnosisPython -YtdlPath $path | Should -BeNullOrEmpty
	}
}

Describe 'Test-DiagnosisKeyword' {
	It '<Case> は <Expected>' -ForEach @(
		@{ Case = 'サンプルのまま' ; Text = $null ; Expected = 'Warning' }
		@{ Case = 'コメントと空行だけ' ; Text = "#a`n`n  `n" ; Expected = 'Warning' }
		@{ Case = '1件だけ有効' ; Text = "#a`ntag/anime`n" ; Expected = 'OK' }
	) {
		$path = Join-Path $TestDrive 'keyword.conf'
		if ($Text) { Set-Content -LiteralPath $path -Value $Text } else { Copy-Item (Join-Path $script:repoRoot 'resources/sample/keyword.sample.conf') $path -Force }
		(Test-DiagnosisKeyword -Path $path).Status | Should -Be $Expected
	}
	It 'ファイルがなければ、作成せずにWarning' {
		$path = Join-Path $TestDrive 'no-keyword.conf'
		(Test-DiagnosisKeyword -Path $path).Status | Should -Be 'Warning'
		Test-Path -LiteralPath $path | Should -BeFalse
	}
}

Describe 'Test-DiagnosisConnection' {
	BeforeEach { $script:timeoutSec = 5 ; $script:jpIPList = Join-Path $script:repoRoot 'resources/geoip/jp.csv' }
	It 'トークンを取得できればOKで、トークンを結果に含めない' {
		Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ platform_uid = 'uid-secret' ; platform_token = 'token-secret' } } }
		$r = Test-DiagnosisConnection
		$r.Status | Should -Be 'OK'
		($r | ConvertTo-Json) | Should -Not -BeLike '*secret*'
	}
	It '取得できなければErrorで、直し方だけを1回示す' {
		Mock Invoke-RestMethod { throw 'dns failure' }
		$r = Test-DiagnosisConnection
		$r.Status | Should -Be 'Error'
		$r.Fix | Should -Be ($script:msg.FixTokenRetrieval -f 'dns failure')
	}
}

Describe 'Format-DiagnosisResult' {
	It '問題があるときだけ、場所と直し方を表示する' {
		$param = @{ Id = 'a' ; Name = 'name' ; Detail = 'detail' ; Location = '/loc' ; Fix = "one`ntwo" ; WikiPage = '基本的な設定' }
		Format-DiagnosisResult -Result (New-DiagnosisResult @param -Status 'OK') | Should -Be @('✅ name: detail')
		$lines = Format-DiagnosisResult -Result (New-DiagnosisResult @param -Status 'Error')
		$lines | Should -HaveCount 5
		$lines[1] | Should -BeLike '*/loc'
		$lines[3] | Should -Be '　　　two'
		$lines[4] | Should -BeLike '*/wiki/%E5*'
	}
}

Describe 'Get-SupportReport' {
	BeforeEach {
		$script:downloadBaseDir = '/Volumes/my-nas/video' ; $script:downloadWorkDir = '/tmp/work-secret' ; $script:saveBaseDir = ''
		$script:proxyUrl = 'http://user:pass@proxy.example:8080' ; $script:myPlatformUID = 'UIDVALUE' ; $script:myPlatformToken = 'TOKENVALUE' ; $script:myMemberSID = 'SIDVALUE'
		$script:srSetting = @(
			'# $script:loopIntervalMin = 1'
			'##Start Setting Generated from GUI'
			'$script:downloadBaseDir = ''/Volumes/my-nas/video'''
			'$script:myPlatformUID = ''UIDVALUE'''
			'$script:myPlatformToken = if ($IsMacOS) { ''TOKENVALUE'' } else { ''OTHERTOKEN'' }'
			'$script:proxyUrl = ''http://user:pass@proxy.example:8080'''
			'$script:ytdlHttpHeader = ''Cookie: abc=COOKIEVALUE'''
			'$script:loopIntervalMin = 7200'
			'$script:guiStartLoop = ''HOME-PC,LIVING-PC'''
			'$script:skipNonMainEpisode = ''trailer,sign'''
			'$script:stopSchedule = @{'
			'	''Mon'' = @(1, 2)'
			'}'
			'##End Setting Generated from GUI'
			'$script:myOwnSecretThing = ''PRIVATEVALUE'''
		)
		$script:srLog = @((1..200).ForEach({ 'line {0}' -f $_ })) + @('Warning: ⚠️ /Volumes/my-nas/video/a.mp4 を検証できません', 'Error: TOKENVALUE で失敗', 'last line')
	}
	AfterAll { foreach ($n in 'downloadBaseDir', 'downloadWorkDir', 'saveBaseDir', 'proxyUrl', 'myPlatformUID', 'myPlatformToken', 'myMemberSID', 'srSetting', 'srLog') { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue } }
	It '診断の結果、変えている設定、最近の警告とエラー、最近のログを、1つにまとめること' {
		$report = @(Get-SupportReport -DiagnosisReport @('TVerRec 4.0.0', '[OK] PowerShell') -SettingContent $script:srSetting -LogLine $script:srLog -RootDir $script:repoRoot)
		$report[0] | Should -Be 'TVerRec 4.0.0'
		$text = $report -join "`n"
		$text | Should -Match '(?m)^loopIntervalMin = 7200$'
		$text | Should -Match "(?m)^skipNonMainEpisode = 'trailer,sign'$"
		$text | Should -Match '(?m)^Warning: .*<downloadBaseDir>/a\.mp4'
		$text | Should -Match '(?m)^last line$'
		# 古いログは、最後の80行だけにする
		$text | Should -Not -Match '(?m)^line 100$'
		$text | Should -Match '(?m)^line 200$'
	}
	It '認証情報、プロキシ、フォルダの場所、ヘッダー、知らない項目の値を、載せないこと' {
		$text = @(Get-SupportReport -DiagnosisReport @('TVerRec 4.0.0') -SettingContent $script:srSetting -LogLine $script:srLog -RootDir $script:repoRoot) -join "`n"
		foreach ($word in 'UIDVALUE', 'TOKENVALUE', 'OTHERTOKEN', 'SIDVALUE', 'user:pass', 'proxy.example', 'my-nas', 'COOKIEVALUE', 'HOME-PC', 'LIVING-PC', 'PRIVATEVALUE', 'myOwnSecretThing') { $text | Should -Not -BeLike ('*{0}*' -f $word) }
		$text | Should -Match '(?m)^myPlatformToken = <hidden>$'
		$text | Should -Match '(?m)^proxyUrl = <hidden>$'
		$text | Should -Match '(?m)^ytdlHttpHeader = <hidden>$'
		$text | Should -Match '(?m)^downloadBaseDir = <hidden>$'
		# 使っていない行(コメント)は、載せない
		$text | Should -Not -Match 'loopIntervalMin = 1\b'
	}
	It '設定もログもなくても、診断の結果だけで作れること' {
		$report = @(Get-SupportReport -DiagnosisReport @('TVerRec 4.0.0') -SettingContent @() -LogLine @() -RootDir '/opt/TVerRec')
		$report[0] | Should -Be 'TVerRec 4.0.0'
		($report -join "`n") | Should -Not -Match 'Recent log'
	}
}

Describe 'Get-DiagnosisReport' {
	BeforeEach {
		$script:downloadBaseDir = '/Volumes/my-nas/video/' ; $script:downloadWorkDir = '/Volumes/my-nas/video/work' ; $script:saveBaseDir = '/lib-one; /lib-two'
		$script:proxyUrl = 'http://user:pass@proxy.example:8080' ; $script:myPlatformUID = 'UIDVALUE' ; $script:myPlatformToken = 'TOKENVALUE' ; $script:myMemberSID = 'SIDVALUE'
	}
	AfterAll { foreach ($n in 'downloadBaseDir', 'downloadWorkDir', 'saveBaseDir', 'proxyUrl', 'myPlatformUID', 'myPlatformToken', 'myMemberSID') { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue } }
	It 'パス・トークン・プロキシ・ユーザー名を伏せる' {
		$userHome = [Environment]::GetFolderPath('UserProfile')
		$text = @('/Volumes/my-nas/video/work/x', '/volumes/MY-NAS/video/y', '/lib-two/z', 'http://user:pass@proxy.example:8080', 'UIDVALUE TOKENVALUE SIDVALUE', "proxy 'http://env-proxy.example:1/'", 'http://a:b@host/', (Join-Path $userHome 'secret-dir')) -join ' '
		$report = (Get-DiagnosisReport -Result @(New-DiagnosisResult -Id 'X' -Name 'x' -Status 'Error' -Detail $text) -RootDir '/opt/TVerRec' -AppVersion '3.5.0') -join "`n"
		foreach ($word in @('my-nas', 'lib-two', 'user:pass', 'proxy.example', 'UIDVALUE', 'TOKENVALUE', 'SIDVALUE', 'a:b@', $userHome)) { $report | Should -Not -BeLike ('*{0}*' -f $word) }
		$report | Should -BeLike '*<downloadWorkDir>/x <downloadBaseDir>/y <saveBaseDir>/z*'
		$report | Should -BeLike 'TVerRec 3.5.0*'
	}
	It '画面用の内容ではなく、問い合わせ用の内容を使う' {
		$r = New-DiagnosisResult -Id 'X' -Name 'x' -Status 'Error' -Detail 'screen' -ReportDetail 'safe'
		$report = (Get-DiagnosisReport -Result @($r) -RootDir '/opt/TVerRec' -AppVersion '') -join "`n"
		$report | Should -BeLike '*safe*'
		$report | Should -Not -BeLike '*screen*'
	}
}

Describe 'diagnose.ps1' {
	BeforeAll {
		# 実際の設定やツールに影響しないように、必要なものだけを別のフォルダへコピーして実行する
		# * 計測用の写し(test/run_coverage.ps1 が作る)があれば、その中のスクリプトを実行する
		$script:coverageApp = if ($env:TVERREC_COVERAGE_APP -and (Test-Path -LiteralPath (Join-Path $env:TVERREC_COVERAGE_APP 'src'))) { $env:TVERREC_COVERAGE_APP } else { '' }
		if ($script:coverageApp) {
			$script:sandbox = $script:coverageApp
			foreach ($name in @('bin', 'conf', 'db', 'log', 'dev', 'video', 'work')) { if (Test-Path -LiteralPath (Join-Path $script:sandbox $name)) { Remove-Item -LiteralPath (Join-Path $script:sandbox $name) -Recurse -Force } }
			foreach ($name in @('bin', 'conf', 'db', 'log', 'video', 'work')) { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $name) | Out-Null }
		} else {
			$script:sandbox = Join-Path $TestDrive 'TVerRec'
			New-Item -ItemType Directory -Path $script:sandbox | Out-Null
			foreach ($name in @('src', 'resources', 'VERSION')) { Copy-Item -LiteralPath (Join-Path $script:repoRoot $name) -Destination $script:sandbox -Recurse }
			foreach ($name in @('bin', 'conf', 'db', 'log', 'unix', 'win', 'video', 'work')) { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $name) | Out-Null }
		}
		# 通信を待たないように、制限時間を短くする
		(Get-Content -LiteralPath (Join-Path $script:repoRoot 'conf/system_setting.ps1') -Raw) -replace '\$script:timeoutSec = \d+', '$script:timeoutSec = 2' | Set-Content -LiteralPath (Join-Path $script:sandbox 'conf/system_setting.ps1')
		$script:userSetting = Join-Path $script:sandbox 'conf/user_setting.ps1'
		# テストと同じプロセスで実行する(別のプロセスで実行すると、カバレッジに数えられないため)
		function Invoke-DiagnoseScript {
			Param ([Object[]]$Argument = @('object'))
			$location = Get-Location
			try { & (Join-Path $script:sandbox 'src/diagnose.ps1') @Argument }
			finally { Set-Location -LiteralPath $location.Path }
		}
		$script:runDiagnosis = { Invoke-DiagnoseScript | ConvertTo-Json -Depth 5 | ConvertFrom-Json }
	}
	AfterAll {
		if ($script:coverageApp) { foreach ($name in @('video', 'work')) { Remove-Item -LiteralPath (Join-Path $script:sandbox $name) -Recurse -Force -ErrorAction SilentlyContinue } }
	}
	It '設定ファイルがなくても最後まで確認し、何も作らない' {
		Remove-Item -LiteralPath $script:userSetting -ErrorAction SilentlyContinue
		$before = (Get-ChildItem -LiteralPath $script:sandbox -Recurse -Force).FullName
		$r = & $script:runDiagnosis
		$r.Result.Where({ $_.Id -eq 'UserSetting' }).Status | Should -Be 'Error'
		$r.Result.Where({ $_.Id -eq 'WorkDir' }).Status | Should -Be 'Skipped'
		$r.Result.Id | Should -Contain 'Connection'
		(Get-ChildItem -LiteralPath $script:sandbox -Recurse -Force).FullName | Should -Be $before
	}
	It '設定が正しければ、フォルダをOKにする' {
		Set-Content -LiteralPath $script:userSetting -Value @(('$script:downloadBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'video')), ('$script:downloadWorkDir = ''{0}''' -f (Join-Path $script:sandbox 'work')))
		$r = & $script:runDiagnosis
		foreach ($id in @('UserSetting', 'DownloadDir', 'WorkDir')) { $r.Result.Where({ $_.Id -eq $id }).Status | Should -Be 'OK' }
	}
	It 'Dockerの書き換えをしても、container-dataの設定とキーワードを確認する' {
		$root = Join-Path $TestDrive ('docker{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $root | Out-Null
		foreach ($name in @('src', 'resources', 'VERSION', 'conf')) { Copy-Item -LiteralPath (Join-Path $script:sandbox $name) -Destination $root -Recurse }
		foreach ($name in @('bin', 'db', 'log', 'unix', 'win', 'container-data')) { New-Item -ItemType Directory -Path (Join-Path $root $name) | Out-Null }
		Remove-Item -LiteralPath (Join-Path $root 'conf/user_setting.ps1') -ErrorAction SilentlyContinue
		# Dockerfileのsedと同じ書き換えをする
		$rules = [Regex]::Matches((Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/docker/Dockerfile') -Raw), 'sed -i -e "s\|(.+?)\|(.+?)\|g" (\S+)')
		$rules.Count | Should -BeGreaterThan 5
		foreach ($rule in $rules) {
			$old, $new = $rule.Groups[1, 2].ForEach({ $_.Value.Replace('\$', '$') })
			foreach ($file in Get-ChildItem -Path (Join-Path $root $rule.Groups[3].Value) -File) { [System.IO.File]::WriteAllText($file.FullName, [System.IO.File]::ReadAllText($file.FullName).Replace($old, $new)) }
		}
		Set-Content -LiteralPath (Join-Path $root 'container-data/user_setting.ps1') -Value @(('$script:downloadBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'video')), ('$script:downloadWorkDir = ''{0}''' -f (Join-Path $script:sandbox 'work')))
		Copy-Item -LiteralPath (Join-Path $root 'resources/sample/keyword.sample.conf') -Destination (Join-Path $root 'container-data/keyword.conf')
		$r = (& pwsh -NoProfile -Command ('$r = & "{0}" object ; $r | ConvertTo-Json -Depth 5' -f (Join-Path $root 'src/diagnose.ps1'))) -join "`n" | ConvertFrom-Json
		$r.Result.Where({ $_.Id -eq 'UserSetting' }).Status | Should -Be 'OK'
		$r.Result.Where({ $_.Id -eq 'Keyword' }).Location | Should -BeLike '*container-data*'
		# 残しておきたいファイルが、すべて container-data に置かれること
		$initialize = Get-Content -LiteralPath (Join-Path $root 'src/functions/initialize.ps1') -Raw
		foreach ($name in 'keyword.conf', 'ignore.conf', 'history.csv', 'download_stats.csv', 'watch_history.csv', 'video_index.json.gz', 'video_detail.tsv', 'list.csv') { $initialize | Should -Match ([Regex]::Escape(('$script:containerDir ''{0}''' -f $name))) }
	}
	It '移動先が複数あれば、番号で見分けられる' {
		Set-Content -LiteralPath $script:userSetting -Value @(('$script:downloadBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'video')), ('$script:downloadWorkDir = ''{0}''' -f (Join-Path $script:sandbox 'work')), ('$script:saveBaseDir = ''{0};{1}''' -f (Join-Path $script:sandbox 'log'), (Join-Path $script:sandbox 'missing')))
		$r = & $script:runDiagnosis
		$r.Result.Where({ $_.Id -eq 'SaveDir 1' }).Status | Should -Be 'OK'
		$r.Result.Where({ $_.Id -eq 'SaveDir 2' }).Status | Should -Be 'Warning'
	}
	It '作業用が保存先を含む場合はError' {
		Set-Content -LiteralPath $script:userSetting -Value @(('$script:downloadBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'video')), ('$script:downloadWorkDir = ''{0}''' -f $script:sandbox))
		$item = (& $script:runDiagnosis).Result.Where({ $_.Id -eq 'WorkDir' })
		$item.Status | Should -Be 'Error'
		$item.Fix | Should -BeLike '*$script:downloadWorkDir*'
	}
	It '設定ファイルに誤りがあれば行番号を示し、問い合わせ用の出力に中身を含めない' {
		Set-Content -LiteralPath $script:userSetting -Value @('$script:downloadBaseDir = ''/x''', '$script:myPlatformToken = ''SECRETTOKEN', '')
		$r = & $script:runDiagnosis
		$item = $r.Result.Where({ $_.Id -eq 'UserSetting' })
		$item.Status | Should -Be 'Error'
		$item.ReportDetail | Should -BeLike '*line 2'
		($r.Report -join "`n") | Should -Not -BeLike '*SECRETTOKEN*'
	}
	It 'コマンドで実行すると、結果と直し方を表示し、質問のときに貼る内容を、認証情報を伏せてファイルにも保存すること' {
		Set-Content -LiteralPath $script:userSetting -Value @(('$script:downloadBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'video')), ('$script:downloadWorkDir = ''{0}''' -f (Join-Path $script:sandbox 'work')), '$script:myPlatformToken = ''SECRETTOKEN''', '$script:parallelDownloadFileNum = 3')
		Set-Content -LiteralPath (Join-Path $script:sandbox 'log/exec_20260101.log') -Encoding UTF8 -Value @('古い実行ログの行', 'Error: 実行ログの中のエラー')
		$output = @(Invoke-DiagnoseScript -Argument @() | ForEach-Object { [String]$_ })
		$text = $output -join "`n"
		$text | Should -Match 'yt-dlp'
		$text | Should -Match 'parallelDownloadFileNum = 3'
		$text | Should -Match '実行ログの中のエラー'
		$text | Should -Not -Match 'SECRETTOKEN'
		$saved = Get-Content -LiteralPath (Join-Path $script:sandbox 'log/support_report.txt') -Raw -Encoding UTF8
		$saved | Should -Match 'parallelDownloadFileNum = 3'
		$saved | Should -Not -Match 'SECRETTOKEN'
		$text | Should -Match ([Regex]::Escape((Join-Path $script:sandbox 'log/support_report.txt')))
	}
	It '画面から渡された実行ログがあれば、保存してある実行ログの代わりに使うこと' {
		Set-Content -LiteralPath $script:userSetting -Value @(('$script:downloadBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'video')), ('$script:downloadWorkDir = ''{0}''' -f (Join-Path $script:sandbox 'work')))
		Set-Content -LiteralPath (Join-Path $script:sandbox 'log/exec_20260101.log') -Encoding UTF8 -Value '保存してある実行ログの行'
		$r = Invoke-DiagnoseScript -Argument 'object', @('画面のログの行1', '画面のログの行2')
		($r.Support -join "`n") | Should -Match '画面のログの行2'
		($r.Support -join "`n") | Should -Not -Match '保存してある実行ログの行'
	}
}
