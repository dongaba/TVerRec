Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	. (Join-Path $PSScriptRoot 'tverrec_functions.TestSetup.ps1')
}

AfterAll {
	if ($script:cleanupUserSetting) { Remove-Item -LiteralPath $script:userSettingPath -ErrorAction SilentlyContinue }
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
		$script:sepNames = @('clientSettings', 'proxyUrl', 'guiRemoteHost', 'guiStartLoop', 'guiMinimizeWindow', 'ytdlOption', 'ytdlHttpHeader', 'loopIntervalMin', 'videoContainerFormat', 'downloadBaseDir', 'myPlatformUID', 'ffmpegDecodeOption', 'multithreadNum', 'rateLimit', 'windowShowStyle', 'simplifiedValidation', 'preferredYoutubedl')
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
		$script:guiStartLoop = 'secret-pc,secret-pc2'
		$script:ytdlOption = '--username me --password secret-option'
		$script:ytdlHttpHeader = 'Cookie: session=secret-header'
		$script:guiMinimizeWindow = $true
		$script:loopIntervalMin = 3600
		$script:videoContainerFormat = 'mp4'
		$script:downloadBaseDir = '/home/secret-user/TVer'
		$script:myPlatformUID = 'secret-uid'
		$script:ffmpegDecodeOption = '-vaapi_device /dev/dri/secret-device'
		$script:multithreadNum = 10
		$script:rateLimit = 0
		$script:windowShowStyle = 'Minimized'
		$script:simplifiedValidation = $true
		$script:preferredYoutubedl = 'yt-dlp' + ('x' * 200)
		# Get-Settingと同じ形(名前と値の組の並び)にする
		$settings = [Ordered]@{}
		foreach ($n in 'downloadBaseDir', 'ffmpegDecodeOption', 'guiMinimizeWindow', 'guiRemoteHost', 'guiStartLoop', 'loopIntervalMin', 'multithreadNum', 'myPlatformUID', 'preferredYoutubedl', 'proxyUrl', 'rateLimit', 'simplifiedValidation', 'videoContainerFormat', 'windowShowStyle', 'ytdlHttpHeader', 'ytdlOption') { $settings[$n] = (Get-Variable -Name $n -Scope Script).Value }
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
	It '数値の調整項目(ループの間隔、スレッド数、帯域制限)と、ウィンドウの表示方法は、送信する内容に含めないこと' {
		# * Googleアナリティクスに送れる設定値は、1イベントあたり25項目まで。機能の利用状況が分かる項目(オン・オフや選択肢)を優先する
		$eventParams = Get-StatisticsEventParam
		foreach ($name in 'guiMinimizeWindow', 'loopIntervalMin', 'multithreadNum', 'rateLimit', 'windowShowStyle') { $eventParams.Keys | Should -Not -Contain $name }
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
