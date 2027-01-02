Import-Module Pester -MinimumVersion 6.0

# * ブラウザー版GUIのテストは、Windowsでも実行する。Windowsにない道具(chmod、sh、ファイルの権限など)を使うテストだけ、個別に -Skip:$IsWindows を付けている

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$targetFile = Join-Path $script:repoRoot 'src/gui/gui_web_functions.ps1'
	Write-Host ('　テスト対象: {0}' -f $targetFile)
	# gui_web.ps1がinitialize.ps1から受け取る変数の代わり
	$script:realScriptRoot = Convert-Path (Join-Path $script:repoRoot 'src')
	$script:scriptRoot = $script:realScriptRoot
	$script:langFile = Get-Content -Path (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json
	$script:msg = $script:langFile.'ja-JP'
	$script:uiCulture = 'ja-JP'
	$script:preferredLanguage = ''
	$script:appVersion = '0.0.0'
	. (Join-Path $script:repoRoot 'src/functions/setting_migration_functions.ps1')
	. (Join-Path $script:repoRoot 'src/gui/user_setting_functions.ps1')
	. $targetFile
	. (Join-Path $script:repoRoot 'src/gui/gui_web_process_functions.ps1')
	. (Join-Path $script:repoRoot 'src/gui/gui_web_keyword_functions.ps1')
	. (Join-Path $script:repoRoot 'src/gui/gui_web_video_functions.ps1')
	. (Join-Path $script:repoRoot 'src/gui/gui_web_remote_functions.ps1')
	. (Join-Path $script:repoRoot 'src/gui/gui_web_tailscale_functions.ps1')
	. (Join-Path $script:repoRoot 'src/gui/gui_web_assist_functions.ps1')
	. (Join-Path $script:repoRoot 'src/gui/gui_web_library_functions.ps1')
	. (Join-Path $script:repoRoot 'src/gui/gui_web_player_functions.ps1')
	. (Join-Path $script:repoRoot 'src/gui/gui_web_launcher_functions.ps1')
	# ダウンロードリストの保存で使う、ファイルのロックと置き換えの関数(本番では、initialize.ps1が読み込む)
	. (Join-Path $script:repoRoot 'src/functions/common_file_functions.ps1')
	# リストの番組を履歴に移すときに使う関数
	. (Join-Path $script:repoRoot 'src/functions/common_time_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/tverrec_history_functions.ps1')
	# 強制停止で使う、プロセスを終了する関数
	. (Join-Path $script:repoRoot 'src/functions/common_system_functions.ps1')
	# 実行ログの保存、スリープの防止、電源を切る関数
	. (Join-Path $script:repoRoot 'src/functions/common_log_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/common_power_functions.ps1')
	# 運営からのお知らせの関数(版の比較も使う)
	. (Join-Path $script:repoRoot 'src/functions/tverrec_startup_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/tverrec_destination_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/tverrec_notice_functions.ps1')
	# 設定画面が、本編ではない番組の種類(選択肢)を読むために使う
	. (Join-Path $script:repoRoot 'src/functions/tverrec_ignore_functions.ps1')
	Write-Host ('　テスト対象の関数を読み込みました')
	# initialize.ps1が読み込む共通関数の代わり
	function script:Invoke-GarbageCollection { }

	# テストごとの設定フォルダを作り、ブラウザー版GUIの状態を初期化する(待ち受けは、ポート8765で開始したものとして扱う)
	function script:Reset-TestWebGui {
		$script:twRoot = Join-Path $TestDrive ('web{0}' -f [Guid]::NewGuid().ToString('N'))
		foreach ($dir in 'conf', 'dev', 'db', 'sample', 'dl', 'work', 'lock', 'log') { New-Item -ItemType Directory -Path (Join-Path $script:twRoot $dir) -Force | Out-Null }
		Copy-Item -LiteralPath (Join-Path $script:repoRoot 'conf/system_setting.ps1') -Destination (Join-Path $script:twRoot 'conf')
		$script:scriptRoot = $script:realScriptRoot
		$script:confDir = Join-Path $script:twRoot 'conf'
		$script:devDir = Join-Path $script:twRoot 'dev'
		$script:msg = $script:langFile.'ja-JP'
		$script:uiCulture = 'ja-JP'
		$script:preferredLanguage = ''
		$script:guiMaxExecLogLines = 1000
		$script:saveExecLog = $false
		$script:execLogRetentionDays = 30
		$script:preventSleep = $false
		$script:logDir = Join-Path $script:twRoot 'log'
		$script:downloadBaseDir = Join-Path $script:twRoot 'dl'
		$script:downloadWorkDir = Join-Path $script:twRoot 'work'
		$script:saveBaseDir = ''
		$script:keywordFilePath = Join-Path $script:confDir 'keyword.conf'
		$script:keywordFileSamplePath = Join-Path $script:twRoot 'sample/keyword.sample.conf'
		$script:ignoreFilePath = Join-Path $script:confDir 'ignore.conf'
		$script:ignoreFileSamplePath = Join-Path $script:twRoot 'sample/ignore.sample.conf'
		$script:listFilePath = Join-Path $script:twRoot 'db/list.csv'
		$script:listLockFilePath = Join-Path $script:twRoot 'lock/list.lock'
		$script:histFilePath = Join-Path $script:twRoot 'db/history.csv'
		$script:histLockFilePath = Join-Path $script:twRoot 'lock/history.lock'
		[System.IO.File]::WriteAllText($script:listLockFilePath, '')
		[System.IO.File]::WriteAllText($script:histLockFilePath, '')
		# initialize.ps1が用意する、ロックの入れ物
		$script:fileInfo = @{}
		$script:fileStream = @{}
		$script:ytdlPath = '/opt/tverrec/bin/yt-dlp'
		$script:ffmpegPath = '/opt/tverrec/bin/ffmpeg'
		$script:ffprobePath = '/opt/tverrec/bin/ffprobe'
		Initialize-WebGuiState
		Update-WebLanguage
		$script:webAllowedHosts = @('127.0.0.1:8765', 'localhost:8765')
		$script:webAllowedOrigins = @('http://127.0.0.1:8765', 'http://localhost:8765')
		$script:webCookieName = 'tverrec_token_8765'
	}

	# 要求のオブジェクト(ConvertTo-WebRequestが返すものと同じ形)。指定しなければ、この画面からの正しい要求になる
	function script:New-TestWebRequest {
		Param (
			[String]$Method = 'GET', [String]$Path = '/', [Hashtable]$Query = @{}, $Body = $null, [String]$Token = $script:webToken,
			[String]$HostName = '127.0.0.1:8765', [String]$Origin = '', [String]$FetchSite = '', [String]$ClientHeader = '1', [Switch]$BodyTooLarge
		)
		$bodyText = if ($null -eq $Body) { '' } elseif ($Body -is [String]) { $Body } else { ConvertTo-Json -InputObject $Body -Depth 8 -Compress }
		return [PSCustomObject]@{
			Method = $Method ; Path = $Path ; Query = $Query ; Host = $HostName ; Origin = $Origin ; FetchSite = $FetchSite
			ClientHeader = $ClientHeader ; Token = $Token ; Body = $bodyText ; BodyTooLarge = [Boolean]$BodyTooLarge
			Range = '' ; IfRange = '' ; RemoteHost = '' ; Peer = '' ; IsFunnel = $false
		}
	}

	# 応答の本文(JSON)を読み取る
	function script:Get-TestWebJson {
		Param ($Response)
		return ([System.Text.Encoding]::UTF8.GetString($Response.Bytes) | ConvertFrom-Json)
	}

	# 要求を処理して、応答の状態コードと本文(JSON)を返す
	function script:Invoke-TestWebApi {
		Param ([String]$Method = 'GET', [String]$Path, [Hashtable]$Query = @{}, $Body = $null)
		$response = Invoke-WebRequestHandler -Request (New-TestWebRequest -Method $Method -Path $Path -Query $Query -Body $Body)
		return [PSCustomObject]@{ Status = $response.Status ; Data = if ($response.ContentType -like 'application/json*') { Get-TestWebJson $response } else { $null } }
	}

	# user_setting.ps1を別の実行空間で読み込み、設定の値(TVerRecの実行時に有効になる値)を返す
	function script:Get-TestEffectiveSetting {
		Param ([String]$Path, [String[]]$Name)
		$powershell = [PowerShell]::Create()
		try {
			$null = $powershell.AddScript('Param ($path, $names) . $path ; $values = @{} ; foreach ($n in $names) { $values[$n] = Get-Variable -Name $n -ValueOnly } ; $values').AddArgument($Path).AddArgument($Name)
			$values = @($powershell.Invoke())[0]
			if ($powershell.HadErrors) { throw ('user_setting.ps1の読み込みでエラー: {0}' -f ($powershell.Streams.Error -join ' / ')) }
			return $values
		} finally { $powershell.Dispose() }
	}

	# スクリプトから、関数の定義や代入文を取り出すための構文木
	function script:Get-TestScriptAst {
		Param ([String]$RelativePath)
		$tokens = $null ; $parseErrors = $null
		return [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:repoRoot $RelativePath), [ref]$tokens, [ref]$parseErrors)
	}
	# 作業用のフォルダと保存先の重なりの確認は、TVerRecの処理と同じ関数を使う
	$overlapAst = (Get-TestScriptAst 'src/functions/tverrec_startup_functions.ps1').Find({ param ($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq 'Test-WorkDirOverlap' }, $true)
	. ([ScriptBlock]::Create(('function script:Test-WorkDirOverlap {0}' -f $overlapAst.Body.Extent.Text)))

}

#----------------------------------------------------------------------
# 処理ボタンの定義
#----------------------------------------------------------------------
Describe 'Get-WebJobDefinition' {
	It '処理ボタンのそれぞれに、存在するスクリプトと、両言語にあるメッセージ・ラベルが対応していること' {
		Set-StrictMode -Version Latest
		$definition = Get-WebJobDefinition
		$definition.Keys.Count | Should -Be 9
		foreach ($name in $definition.Keys) {
			Join-Path $script:repoRoot 'src' $definition[$name].Script | Should -Exist -Because $name
			foreach ($language in 'ja-JP', 'en-US') {
				$script:langFile.$language.PSObject.Properties.Name | Should -Contain $definition[$name].Message -Because ('{0} {1}' -f $language, $name)
				$script:langFile.$language.PSObject.Properties.Name | Should -Contain $name -Because ('{0} {1}' -f $language, $name)
			}
		}
	}
}

#----------------------------------------------------------------------
# 設定画面の定義
#----------------------------------------------------------------------
Describe 'Get-WebSettingDefinition' {
	BeforeAll {
		$script:sdDefinition = Get-WebSettingDefinition
		$script:sdLayoutItems = @($script:sdDefinition.Layout.Values.ForEach({ $_ }))
	}

	It '項目の一覧(Get-UserSettingAttribute)のすべての項目を、画面のどこか1か所にだけ置いていること' {
		Set-StrictMode -Version Latest
		@($script:sdLayoutItems | Sort-Object) | Should -Be @($script:sdDefinition.Attributes | Sort-Object)
	}

	It '選択肢・入力例・フォルダ・認証情報・見出しの指定が、項目の一覧にある項目へのものであること' {
		Set-StrictMode -Version Latest
		$names = @($script:sdDefinition.TrueFalseItems) + @($script:sdDefinition.CheckItems.Keys) + @($script:sdDefinition.Options.Keys) + @($script:sdDefinition.Presets.Keys) + @($script:sdDefinition.FolderItems) + @($script:sdDefinition.SecretItems) + @($script:sdDefinition.LabelKeys.Keys)
		foreach ($name in $names) { $script:sdDefinition.Attributes | Should -Contain $name }
	}

	It '既定値が$true・$falseの項目は、すべて「する」「しない」から選ぶ項目であること' {
		Set-StrictMode -Version Latest
		$systemSetting = Get-Content -LiteralPath (Join-Path $script:repoRoot 'conf/system_setting.ps1') -Encoding UTF8
		$booleans = @($script:sdDefinition.Attributes.Where({ $systemSetting -match ('^\$script:{0}\s*=\s*\$(true|false)\b' -f $_) }).Where({ $_ -notin $script:sdDefinition.CheckItems.Keys }))
		$booleans.Count | Should -BeGreaterThan 20
		@($script:sdDefinition.TrueFalseItems | Sort-Object) | Should -Be @($booleans | Sort-Object)
		foreach ($name in $script:sdDefinition.Options.Keys) { $script:sdDefinition.TrueFalseItems | Should -Not -Contain $name }
	}
}

#----------------------------------------------------------------------
# 状態と実行ログ
#----------------------------------------------------------------------
Describe '状態と実行ログ' {
	BeforeEach { Reset-TestWebGui }

	It '起動ごとに、推測できない長さの合言葉を作ること' {
		Set-StrictMode -Version Latest
		$first = $script:webToken
		Initialize-WebGuiState
		$script:webToken | Should -Match '^[0-9a-f]{64}$'
		$script:webToken | Should -Not -Be $first
	}

	It '実行ログに、追加した順の通し番号と種類を付けること' {
		Set-StrictMode -Version Latest
		Add-WebLog -Text '1行目'
		Add-WebLog -Text '' -Type 'Warning'
		Add-WebLog
		$script:webLog.Count | Should -Be 3
		@(@($script:webLog).ForEach({ '{0}:{1}:{2}' -f $_.s, $_.t, $_.m })) | Should -Be @('1:Output:1行目', '2:Warning:', '3:Output:')
	}

	It '最大行数(guiMaxExecLogLines)を超えた分は、古いものから捨てること。0なら捨てないこと' {
		Set-StrictMode -Version Latest
		$script:guiMaxExecLogLines = 3
		1..5 | ForEach-Object { Add-WebLog -Text ('line{0}' -f $_) }
		@(@($script:webLog).ForEach({ $_.s })) | Should -Be @(3, 4, 5)
		$script:guiMaxExecLogLines = 0
		6..20 | ForEach-Object { Add-WebLog -Text ('line{0}' -f $_) }
		$script:webLog.Count | Should -Be 18
	}

	It '実行ログを消去すると、空になり、ログの世代が進むこと' {
		Set-StrictMode -Version Latest
		Add-WebLog -Text 'a'
		Clear-WebLog
		$script:webLog.Count | Should -Be 0
		$script:webLogGeneration | Should -Be 1
	}

	It '処理の出力の種類を、オブジェクトの型から判定すること' {
		Set-StrictMode -Version Latest
		$records = @(& { Write-Output 'o' ; Write-Error 'e' ; Write-Warning 'w' ; Write-Verbose 'v' -Verbose ; Write-Debug 'd' -Debug ; Write-Information 'i' } *>&1)
		@($records.ForEach({ Get-WebLogType -Record $_ })) | Should -Be @('Output', 'Error', 'Warning', 'Verbose', 'Debug', 'Information')
		Get-WebLogType -Record $null | Should -Be 'Output'
		Get-WebLogType -Record 123 | Should -Be 'Output'
	}

	It '表示する言語を、設定(preferredLanguage)、OSの言語の順で選び、メッセージに無い言語は英語にすること' {
		Set-StrictMode -Version Latest
		foreach ($case in @(@('', 'ja-JP', 'ja-JP'), @('', 'en-US', 'en-US'), @('', 'fr-FR', 'en-US'), @('en-US', 'ja-JP', 'en-US'), @('ja-JP', 'en-US', 'ja-JP'), @('xx-XX', 'ja-JP', 'en-US'))) {
			$script:preferredLanguage = $case[0]
			$script:uiCulture = $case[1]
			Update-WebLanguage
			$script:webLanguage | Should -Be $case[2] -Because ('設定={0} OS={1}' -f $case[0], $case[1])
			$script:msg.btnExit | Should -Be $script:langFile.($case[2]).btnExit
		}
	}
}

#----------------------------------------------------------------------
# 画面に定期的に返す状態と、新しい実行ログ
#----------------------------------------------------------------------
Describe 'Get-WebStateData' {
	BeforeEach {
		Reset-TestWebGui
		1..5 | ForEach-Object { Add-WebLog -Text ('line{0}' -f $_) }
	}

	It '画面が受け取り済みの行より後の行だけを返すこと' {
		Set-StrictMode -Version Latest
		$state = Get-WebStateData -Since 3 -Generation 0
		@($state.logs.ForEach({ $_.m })) | Should -Be @('line4', 'line5')
		$state.seq | Should -Be 5
		$state.more | Should -BeFalse
		(Get-WebStateData -Since 5 -Generation 0).logs.Count | Should -Be 0
	}

	It 'ログの世代が違う(消去された)場合と、受け取り済みの番号がおかしい場合は、最初から返すこと' {
		Set-StrictMode -Version Latest
		(Get-WebStateData -Since 4 -Generation 7).logs.Count | Should -Be 5
		(Get-WebStateData -Since 99 -Generation 0).logs.Count | Should -Be 5
		(Get-WebStateData -Since -1 -Generation 0).logs.Count | Should -Be 5
	}

	It '古い行が捨てられていても、残っている行を、番号を飛ばさずに返すこと' {
		Set-StrictMode -Version Latest
		$script:guiMaxExecLogLines = 3
		6..8 | ForEach-Object { Add-WebLog -Text ('line{0}' -f $_) }
		@((Get-WebStateData -Since 2 -Generation 0).logs.ForEach({ $_.s })) | Should -Be @(6, 7, 8)
		@((Get-WebStateData -Since 7 -Generation 0).logs.ForEach({ $_.s })) | Should -Be @(8)
	}

	It '1回に返す行数を超える分は、次の要求で続きを返せるよう、返した最後の番号とmoreを返すこと' {
		Set-StrictMode -Version Latest
		$first = Get-WebStateData -Since 0 -Generation 0 -MaxLogs 2
		@($first.logs.ForEach({ $_.s })) | Should -Be @(1, 2)
		$first.seq | Should -Be 2
		$first.more | Should -BeTrue
		$rest = Get-WebStateData -Since $first.seq -Generation 0 -MaxLogs 10
		@($rest.logs.ForEach({ $_.s })) | Should -Be @(3, 4, 5)
		$rest.more | Should -BeFalse
	}

	It '状態の文言を、その時点の言語のメッセージで返すこと' {
		Set-StrictMode -Version Latest
		(Get-WebStateData).status | Should -Be ''
		(Get-WebStateData).statusKind | Should -Be 'idle'
		$script:webStatusKey = 'WebProcessFailed'
		$script:webStatusKind = 'failed'
		(Get-WebStateData).status | Should -Be $script:langFile.'ja-JP'.WebProcessFailed
		$script:preferredLanguage = 'en-US'
		Update-WebLanguage
		(Get-WebStateData).status | Should -Be $script:langFile.'en-US'.WebProcessFailed
		(Get-WebStateData).statusKind | Should -Be 'failed'
	}
}

#----------------------------------------------------------------------
# 処理(スレッドジョブ)の起動・監視・停止
#----------------------------------------------------------------------
Describe '処理の起動・監視・停止' {
	BeforeAll {
		# 処理が終了して片付けられるまで、出力の取り込みを繰り返す
		function script:Wait-TestWebJob {
			Param ([Int]$TimeoutSec = 30)
			$deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSec)
			while ($script:webRunning -and ([DateTime]::UtcNow -lt $deadline)) { Update-WebJobState ; Start-Sleep -Milliseconds 20 }
			$script:webRunning | Should -BeNullOrEmpty -Because '処理が、時間内に終了して片付けられること'
		}
	}
	BeforeEach {
		Reset-TestWebGui
		# 実行するスクリプトは、テスト用のフォルダに置く
		$script:scriptRoot = $script:twRoot
		Set-Content -LiteralPath (Join-Path $script:twRoot 'ok.ps1') -Value @(
			'Write-Output ("mode={0}" -f $args[0])'
			'Write-Output ("bridge={0}" -f ($args[1].Queue -is [System.Collections.Concurrent.ConcurrentQueue[String]]))'
			'Write-Warning "注意"'
			'Write-Output "done"'
		)
		Set-Content -LiteralPath (Join-Path $script:twRoot 'fail.ps1') -Value @('Write-Output "before"', 'throw "テスト用のエラー"')
		Set-Content -LiteralPath (Join-Path $script:twRoot 'slow.ps1') -Value @('Write-Output "started"', 'while ($true) { Start-Sleep -Milliseconds 50 }')
		Set-Content -LiteralPath (Join-Path $script:twRoot 'progress.ps1') -Value @(
			'$guiProgress.Current = @{ Text = "検証中" ; Count = "14/60" ; Rate = 0.25 ; EndAt = [DateTimeOffset]::FromUnixTimeMilliseconds(1798675200000).UtcDateTime ; IsWaiting = $false }'
			'while ($true) { Start-Sleep -Milliseconds 50 }'
		)
		Set-Content -LiteralPath (Join-Path $script:twRoot 'gate.ps1') -Value @('Write-Output "line1"', '$null = $args[1].Gate.Wait(20000)', 'Write-Output "line2"', 'Write-Output "line3"')
		Set-Content -LiteralPath (Join-Path $script:twRoot 'gatefail.ps1') -Value @('Write-Output "before"', '$null = $args[1].Gate.Wait(20000)', 'throw "テスト用のエラー"')
		Set-Content -LiteralPath (Join-Path $script:twRoot 'input.ps1') -Value @(
			'$bridge = $args[1]'
			'$text = ""'
			'$bridge.Pending = $true'
			'while (!$bridge.Queue.TryDequeue([Ref]$text)) { Start-Sleep -Milliseconds 20 }'
			'Write-Output ("got={0}" -f $text)'
		)
		Mock Get-WebJobDefinition {
			return [Ordered]@{
				btnOk    = @{ Script = 'ok.ps1' ; Message = 'ProcessLoop' }
				btnFail  = @{ Script = 'fail.ps1' ; Message = 'ProcessDelete' }
				btnSlow  = @{ Script = 'slow.ps1' ; Message = 'ProcessMove' }
				btnGate  = @{ Script = 'gate.ps1' ; Message = 'ProcessMove' }
				btnGateFail = @{ Script = 'gatefail.ps1' ; Message = 'ProcessMove' }
				btnInput = @{ Script = 'input.ps1' ; Message = 'ProcessBulkDownload' }
				btnProgress = @{ Script = 'progress.ps1' ; Message = 'ProcessValidate' }
			}
		}
		# テストを実行しているプロセスの子プロセスを巻き込まないよう、子プロセスの終了は行わない
		Mock Stop-WebJobChildProcess { }
	}
	AfterEach {
		if ($null -ne $script:webJob) { Remove-Job -Job $script:webJob -Force -ErrorAction SilentlyContinue ; $script:webJob = $null }
		$script:scriptRoot = $script:realScriptRoot
	}

	It '知らない名前の処理は起動しないこと' {
		Set-StrictMode -Version Latest
		Start-WebJob -Name 'btnUnknown' | Should -Be 'unknown'
		Start-WebJob -Name '' | Should -Be 'unknown'
		$script:webJob | Should -BeNullOrEmpty
		$script:webRunning | Should -Be ''
	}

	It '処理を起動すると、実行中の状態になり、スクリプトに、webと、URL入力の受け渡し用の入れ物を渡すこと' {
		Set-StrictMode -Version Latest
		Start-WebJob -Name 'btnOk' | Should -Be 'started'
		$script:webRunning | Should -Be 'btnOk'
		$script:webStatusKey | Should -Be 'ProcessLoop'
		$script:webStatusKind | Should -Be 'running'
		Wait-TestWebJob
		# * 種類の違う出力(通常の出力と警告)の間の順序は、PowerShellのジョブでは保証されないので、種類ごとに確かめる
		@($script:webLog.Where({ $_.t -eq 'Output' }).ForEach({ $_.m })) | Should -Be @('mode=web', 'bridge=True', 'done')
		@($script:webLog.Where({ $_.t -eq 'Warning' }).ForEach({ $_.m })) | Should -Be @('注意')
		$script:webLog.Count | Should -Be 4
	}

	It '処理が記録した進み具合を画面に返し、強制停止を要求したら返さないこと' {
		Set-StrictMode -Version Latest
		(Get-WebStateData).progress | Should -BeNullOrEmpty
		Start-WebJob -Name 'btnProgress' | Should -Be 'started'
		$deadline = [DateTime]::UtcNow.AddSeconds(20)
		while (!(Get-WebStateData).progress -and ([DateTime]::UtcNow -lt $deadline)) { Start-Sleep -Milliseconds 20 }
		$progress = (Get-WebStateData).progress
		$progress.text | Should -BeExactly '検証中'
		$progress.count | Should -BeExactly '14/60'
		$progress.rate | Should -Be 0.25
		$progress.endAt | Should -Be 1798675200000
		$progress.waiting | Should -BeFalse
		Stop-WebJob | Should -BeTrue
		(Get-WebStateData).progress | Should -BeNullOrEmpty
		Wait-TestWebJob
		# 次の処理には、前の処理の進み具合を残さない
		Start-WebJob -Name 'btnSlow' | Should -Be 'started'
		(Get-WebStateData).progress | Should -BeNullOrEmpty
	}

	It '実行ログを保存する設定では、表示した行を時刻つきでファイルに追記し、保存しない設定では作らないこと' {
		Set-StrictMode -Version Latest
		Start-WebJob -Name 'btnOk' | Out-Null
		Wait-TestWebJob
		Test-Path -LiteralPath (Get-ExecLogPath) | Should -BeFalse
		$script:saveExecLog = $true
		Start-WebJob -Name 'btnOk' | Out-Null
		Wait-TestWebJob
		$lines = @(Get-Content -LiteralPath (Get-ExecLogPath) -Encoding UTF8)
		$lines.Count | Should -Be 4
		$lines | Should -Match '^\d\d:\d\d:\d\d '
		$lines[-1] | Should -Match ' (done|注意)$'
	}

	It 'スリープを防ぐ設定では、処理の間だけ防ぐこと' {
		Set-StrictMode -Version Latest
		Mock Start-SleepPrevention {}
		Mock Stop-SleepPrevention {}
		$script:preventSleep = $true
		Start-WebJob -Name 'btnOk' | Out-Null
		Should -Invoke Start-SleepPrevention -Times 1 -Exactly
		Should -Invoke Stop-SleepPrevention -Times 0 -Exactly
		Wait-TestWebJob
		Should -Invoke Stop-SleepPrevention -Times 1 -Exactly
	}

	It 'URLを付けて始めると、URLと、終わりの合図の空の入力を、続けて渡すこと' {
		Set-StrictMode -Version Latest
		Start-WebJob -Name 'btnInput' -Url 'https://tver.jp/episodes/epabcdefgh' | Should -Be 'started'
		Wait-TestWebJob
		$script:webLog.m | Should -Contain 'got=https://tver.jp/episodes/epabcdefgh'
		$rest = 'x'
		$script:webBridge.Queue.TryDequeue([Ref]$rest) | Should -BeTrue
		$rest | Should -BeExactly ''
	}

	It 'URLを付けて始めるときは、個別ダウンロードと、TVerのエピソードのURLだけを受け付けること' {
		Set-StrictMode -Version Latest
		Mock Start-WebJob { 'started' }
		$good = 'https://tver.jp/episodes/epabcdefgh'
		(Invoke-TestWebApi -Method 'POST' -Path '/api/run' -Body @{ name = 'btnSingle' ; urls = @($good) }).Status | Should -Be 200
		Should -Invoke Start-WebJob -Times 1 -Exactly -ParameterFilter { $Url -eq $good }
		foreach ($bad in 'https://example.com/episodes/epabcdefgh', 'https://tver.jp/episodes/ep"; rm', 'https://tver.jp/series/srabcdefgh', "$good`nhttps://example.com/") {
			(Invoke-TestWebApi -Method 'POST' -Path '/api/run' -Body @{ name = 'btnSingle' ; urls = @($good, $bad) }).Status | Should -Be 400
		}
		(Invoke-TestWebApi -Method 'POST' -Path '/api/run' -Body @{ name = 'btnBulk' ; urls = @($good) }).Status | Should -Be 400
		Should -Invoke Start-WebJob -Times 1 -Exactly
	}

	Context '終わったらPCの電源を切る' {
		BeforeEach {
			Mock Test-PowerOffAvailable { $true }
			Mock Request-PowerOffPermission {}
			Mock Invoke-ComputerPowerOff { '' }
		}
		It '実行中の処理がなければ、理由を返して、有効にしないこと' {
			(Invoke-TestWebApi -Method 'POST' -Path '/api/poweroff' -Body @{ on = $true }).Status | Should -Be 409
			$script:webPowerOff | Should -BeFalse
		}
		It '電源を切れない環境では、理由を返して、有効にしないこと' {
			Mock Test-PowerOffAvailable { $false }
			Start-WebJob -Name 'btnSlow' | Out-Null
			Set-WebPowerOff -Enabled $true | Should -Be $script:msg.WebPowerOffUnavailable
			(Get-WebStateData).powerOff.on | Should -BeFalse
		}
		It '処理が終わって待ち時間が過ぎたら、1回だけ電源を切ること' {
			Start-WebJob -Name 'btnGate' | Out-Null
			$script:webBridge['Gate'] = [System.Threading.ManualResetEventSlim]::new($false)
			(Invoke-TestWebApi -Method 'POST' -Path '/api/poweroff' -Body @{ on = $true }).Status | Should -Be 200
			$script:webProgress.StopAfterRound | Should -BeTrue
			(Get-WebStateData).powerOff.sec | Should -BeNullOrEmpty
			$script:webBridge.Gate.Set()
			Wait-TestWebJob
			(Get-WebStateData).powerOff.sec | Should -BeGreaterThan 50
			Invoke-WebPowerOffIfDue
			Should -Invoke Invoke-ComputerPowerOff -Times 0 -Exactly
			$script:webPowerOffAt = [DateTime]::UtcNow.AddSeconds(-1)
			Invoke-WebPowerOffIfDue
			Invoke-WebPowerOffIfDue
			Should -Invoke Invoke-ComputerPowerOff -Times 1 -Exactly
		}
		It '待ち時間の間に取り消したら、電源を切らないこと' {
			$script:webPowerOff = $true
			$script:webPowerOffAt = [DateTime]::UtcNow.AddSeconds(-1)
			(Invoke-TestWebApi -Method 'POST' -Path '/api/poweroff' -Body @{ on = $false }).Status | Should -Be 200
			Invoke-WebPowerOffIfDue
			Should -Invoke Invoke-ComputerPowerOff -Times 0 -Exactly
		}
		It '強制停止したら、電源を切る予定も取り消すこと' {
			Start-WebJob -Name 'btnSlow' | Out-Null
			Set-WebPowerOff -Enabled $true | Should -BeNullOrEmpty
			Stop-WebJob | Out-Null
			Wait-TestWebJob
			$script:webPowerOff | Should -BeFalse
			$script:webPowerOffAt | Should -BeNullOrEmpty
		}
		It '電源を切れなかったら、理由を実行ログに表示すること' {
			Mock Invoke-ComputerPowerOff { 'テスト用の理由' }
			$script:webPowerOff = $true
			$script:webPowerOffAt = [DateTime]::UtcNow.AddSeconds(-1)
			Invoke-WebPowerOffIfDue
			$script:webLog.m[-1] | Should -Match 'テスト用の理由'
		}
	}

	It '処理が終了したら、片付けて、終了の状態にすること' {
		Set-StrictMode -Version Latest
		Start-WebJob -Name 'btnOk' | Out-Null
		$jobId = $script:webJob.Id
		Wait-TestWebJob
		$script:webJob | Should -BeNullOrEmpty
		Get-Job -Id $jobId -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
		$script:webStatusKey | Should -Be 'ProcessCompleted'
		$script:webStatusKind | Should -Be 'completed'
	}

	It '実行中は、ほかの処理を起動しないこと。終了したあとは、起動できること' {
		Set-StrictMode -Version Latest
		Start-WebJob -Name 'btnOk' | Should -Be 'started'
		Start-WebJob -Name 'btnFail' | Should -Be 'busy'
		$script:webRunning | Should -Be 'btnOk'
		Wait-TestWebJob
		Start-WebJob -Name 'btnOk' | Should -Be 'started'
		Wait-TestWebJob
	}

	It '処理の出力を取り込んでいる間に、処理が残りを出力して終了しても、最後の出力まで取り込むこと' {
		Set-StrictMode -Version Latest
		$script:webBridge['Gate'] = [System.Threading.ManualResetEventSlim]::new($false)
		# 1行目を取り込んだところで、処理に続きを出力させ、終了するまで待つ(出力の取り込みと、終了の確認の間に、処理が終了した状況を作る)
		Mock Add-WebLog {
			$script:webLogSeq++
			$script:webLog.Add([PSCustomObject]@{ s = $script:webLogSeq ; t = $Type ; m = $Text })
			if ($Text -eq 'line1') { $script:webBridge.Gate.Set() ; Wait-Job -Job $script:webJob -Timeout 20 | Out-Null }
		}
		Start-WebJob -Name 'btnGate' | Out-Null
		Wait-TestWebJob
		@(@($script:webLog).ForEach({ $_.m })) | Should -Be @('line1', 'line2', 'line3')
		$script:webStatusKind | Should -Be 'completed'
	}

	It '例外で終了した処理は、エラーを実行ログに残して、エラーで終了の状態にすること' {
		Set-StrictMode -Version Latest
		Start-WebJob -Name 'btnFail' | Out-Null
		Wait-TestWebJob
		$script:webStatusKey | Should -Be 'WebProcessFailed'
		$script:webStatusKind | Should -Be 'failed'
		$script:webLog[0].m | Should -Be 'before'
		@($script:webLog.Where({ $_.t -eq 'Error' }).ForEach({ $_.m })) | Should -Be @('テスト用のエラー')
	}

	It '実行中と確かめてから出力を受け取るまでの間に、処理が例外で終了しても、エラーを実行ログに2回入れないこと' {
		Set-StrictMode -Version Latest
		$script:webBridge['Gate'] = [System.Threading.ManualResetEventSlim]::new($false)
		# Receive-Jobは、例外で終了した処理では、呼び出すたびに、終了の理由(同じ例外)をエラーとして返す。
		# 実行中と確かめた直後に処理が終了すると、その回と、終了を確かめた次の回の2回、同じエラーを受け取る。この状況を作る
		$script:realReceiveJob = Get-Command -Name 'Receive-Job' -CommandType Cmdlet
		Mock Receive-Job {
			if (!$script:webBridge.Gate.IsSet) { $script:webBridge.Gate.Set() ; Wait-Job -Job $Job -Timeout 20 | Out-Null }
			& $script:realReceiveJob -Job $Job *>&1
		}
		Start-WebJob -Name 'btnGateFail' | Out-Null
		Update-WebJobState
		$script:webRunning | Should -Be 'btnGateFail' -Because '1回目は、実行中と確かめたあとに終了しているので、まだ片付けない'
		[String]$script:webJob.State | Should -Be 'Failed'
		Wait-TestWebJob
		$script:webStatusKind | Should -Be 'failed'
		@(@($script:webLog).ForEach({ '{0}:{1}' -f $_.t, $_.m })) | Should -Be @('Output:before', 'Error:テスト用のエラー')
	}

	It '強制停止を要求した処理は、停止したら片付けて、強制停止の状態にすること' {
		Set-StrictMode -Version Latest
		Stop-WebJob | Should -BeFalse -Because '実行中の処理がなければ、何もしない'
		Start-WebJob -Name 'btnSlow' | Out-Null
		$deadline = [DateTime]::UtcNow.AddSeconds(20)
		while (($script:webLog.Count -eq 0) -and ([DateTime]::UtcNow -lt $deadline)) { Update-WebJobState ; Start-Sleep -Milliseconds 20 }
		Stop-WebJob | Should -BeTrue
		$script:webStatusKey | Should -Be 'ProcessForceStopped'
		Should -Invoke Stop-WebJobChildProcess -Times 1 -Exactly
		Wait-TestWebJob
		$script:webJob | Should -BeNullOrEmpty
		$script:webStatusKey | Should -Be 'ProcessForceStopped'
		$script:webStatusKind | Should -Be 'stopped'
		$script:webForceStopRequested | Should -BeFalse
	}

	It '個別ダウンロードのURL入力: 入力待ちを画面に知らせ、画面からの入力を処理に渡すこと' {
		Set-StrictMode -Version Latest
		(Invoke-TestWebApi -Method 'POST' -Path '/api/input' -Body @{ text = '早すぎる入力' }).Status | Should -Be 409 -Because '入力待ちでないときの入力は、受け取らない'
		(Invoke-TestWebApi -Method 'POST' -Path '/api/run' -Body @{ name = 'btnInput' }).Status | Should -Be 200
		$deadline = [DateTime]::UtcNow.AddSeconds(20)
		while (!$script:webBridge.Pending -and ([DateTime]::UtcNow -lt $deadline)) { Update-WebJobState ; Start-Sleep -Milliseconds 20 }
		(Get-WebStateData).input | Should -BeTrue
		(Get-WebStateData).inputDone | Should -BeFalse -Because 'ダウンロードを始めていない'
		$script:webBridge.Finished = $true
		(Get-WebStateData).inputDone | Should -BeTrue
		(Invoke-TestWebApi -Method 'POST' -Path '/api/input' -Body @{ text = 'https://tver.jp/episodes/abc' }).Status | Should -Be 200
		(Get-WebStateData).input | Should -BeFalse
		(Get-WebStateData).inputDone | Should -BeFalse -Because '入力欄を出していない間は、案内も出さない'
		Wait-TestWebJob
		# 前の回の結果を、次の回に持ち越さない
		$script:webBridge.Finished = $true
		Start-WebJob -Name 'btnInput' | Should -Be 'started'
		$script:webBridge.Finished | Should -BeFalse
		$script:webBridge.Queue.Enqueue('次の回')
		Wait-TestWebJob
		@(@($script:webLog).ForEach({ $_.m })) | Should -Be @('got=https://tver.jp/episodes/abc', 'got=次の回')
	}

	It '画面からの要求: 知らない処理は400、実行中の起動は409、実行中の終了は409で断ること' {
		Set-StrictMode -Version Latest
		(Invoke-TestWebApi -Method 'POST' -Path '/api/run' -Body @{ name = 'btnUnknown' }).Status | Should -Be 400
		(Invoke-TestWebApi -Method 'POST' -Path '/api/run' -Body @{ name = 'btnSlow' }).Status | Should -Be 200
		(Invoke-TestWebApi -Method 'POST' -Path '/api/run' -Body @{ name = 'btnOk' }).Status | Should -Be 409
		(Invoke-TestWebApi -Method 'POST' -Path '/api/exit').Status | Should -Be 409
		$script:webExitRequested | Should -BeFalse
		(Invoke-TestWebApi -Path '/api/state').Data.running | Should -Be 'btnSlow'
		(Invoke-TestWebApi -Method 'POST' -Path '/api/stop').Status | Should -Be 200
		Wait-TestWebJob
		(Invoke-TestWebApi -Method 'POST' -Path '/api/exit').Status | Should -Be 200
		$script:webExitRequested | Should -BeTrue
	}

	It '番組を移動している途中は、終了も、電源を切ることもせず、スリープの防止も続けること' {
		Set-StrictMode -Version Latest
		Mock Stop-SleepPrevention {}
		Mock Invoke-ComputerPowerOff {}
		Mock Test-WebVideoMoving { $true }
		$answer = Invoke-TestWebApi -Method 'POST' -Path '/api/exit'
		$answer.Status | Should -Be 409
		$answer.Data.error | Should -Be $script:msg.WebMoveExit
		$script:webExitRequested | Should -BeFalse
		Start-WebJob -Name 'btnOk' | Out-Null
		Wait-TestWebJob
		Should -Invoke Stop-SleepPrevention -Times 0 -Exactly
		$script:webPowerOffAt = [DateTime]::UtcNow.AddSeconds(-1)
		Invoke-WebPowerOffIfDue
		Should -Invoke Invoke-ComputerPowerOff -Times 0 -Exactly
		Mock Test-WebVideoMoving { $false }
		Invoke-WebPowerOffIfDue
		Should -Invoke Invoke-ComputerPowerOff -Times 1 -Exactly
	}

	It '終了処理で、実行中の処理を止めて片付けること' {
		Set-StrictMode -Version Latest
		Start-WebJob -Name 'btnSlow' | Out-Null
		$jobId = $script:webJob.Id
		Stop-WebGui -Listener $null
		Should -Invoke Stop-WebJobChildProcess -Times 1 -Exactly
		$script:webJob | Should -BeNullOrEmpty
		$script:webRunning | Should -Be ''
		Get-Job -Id $jobId -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
	}
}

#----------------------------------------------------------------------
# 処理が起動した子プロセスの強制終了
#----------------------------------------------------------------------
Describe 'Stop-WebJobChildProcess' {
	BeforeAll {
		# プロセスの代わりのオブジェクト(終了させられたプロセスのIDと、Killの引数を記録する)
		function script:New-TestProcess {
			Param ([String]$Name, $ParentId, [Int]$Id = 0)
			$parent = if ($null -ne $ParentId) { [PSCustomObject]@{ Id = $ParentId } } else { $null }
			$process = [PSCustomObject]@{ Name = $Name ; Id = $Id ; Parent = $parent }
			$process | Add-Member -MemberType ScriptMethod -Name Kill -Value { Param ($entireProcessTree) $script:wcKilled.Add(('{0}#{1}:{2}' -f $this.Name, $this.Id, $entireProcessTree)) }
			return $process
		}
		# Get-Processの代わりが返すプロセスを選ぶ(本物と同じく、-Name が指定されたら、その名前のプロセスだけを返す)
		function script:Select-TestProcess {
			Param ($Process, $Name)
			if ($Name) { return @(@($Process).Where({ $_.Name -in $Name })) }
			return @($Process)
		}
		# 実際のプロセスを起動する。スクリプト形式のツール(Pythonのスクリプトであるyt-dlpなど)と同じく、
		# プロセスの名前が、ファイルの名前ではなく、インタープリターの名前(shなど)になる
		function script:Start-TestScriptProcess {
			Param ([String]$Path)
			New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force | Out-Null
			[System.IO.File]::WriteAllText($Path, "#!/usr/bin/env sh`nwhile :; do sleep 1; done`n")
			& chmod +x $Path
			$process = Start-Process -FilePath $Path -PassThru -RedirectStandardOutput ($Path + '.out') -RedirectStandardError ($Path + '.err')
			$process.Handle | Out-Null
			$script:wcStarted.Add($process)
			# インタープリターに切り替わる(コマンドラインが「sh <スクリプトのパス>」の形になる)まで待つ
			$limit = [DateTime]::Now.AddSeconds(10)
			while ([DateTime]::Now -lt $limit) {
				$commandLine = [String](Get-WebProcessCommandLine -Id @($process.Id))[$process.Id]
				if ($commandLine -match ('^\S*sh\s+' + [Regex]::Escape($Path))) { break }
				Start-Sleep -Milliseconds 50
			}
			return $process
		}
	}
	BeforeEach {
		Reset-TestWebGui
		$script:wcKilled = [System.Collections.Generic.List[String]]::new()
		$script:wcStarted = [System.Collections.Generic.List[System.Diagnostics.Process]]::new()
	}
	AfterEach {
		# このテストが起動したプロセスだけを片付ける
		foreach ($process in @($script:wcStarted)) {
			try { if (!$process.HasExited) { $process.Kill($true) } } catch { Write-Verbose $_.Exception.Message }
		}
	}

	It 'GUIのプロセスから起動された、youtube-dl・ffmpeg・ffprobe・pwshだけを、プロセスツリーごと終了すること' {
		Set-StrictMode -Version Latest
		# * 親プロセスがすでに終了しているプロセスは、Parentが$nullになる
		Mock Get-Process { Select-TestProcess -Name $Name -Process @((New-TestProcess 'yt-dlp' $PID 101), (New-TestProcess 'ffmpeg' 1 102), (New-TestProcess 'pwsh' $null 103), (New-TestProcess 'pwsh' $PID 104), (New-TestProcess 'ffprobe' $PID 105)) }
		Mock Get-WebProcessCommandLine { @{} }
		Mock Stop-ProcessTree { $script:wcKilled.Add('tree:' + ($Id -join ',')) }
		{ Stop-WebJobChildProcess } | Should -Not -Throw
		# * Windowsでは、プロセスごとに、子プロセスも含めて終了する(.NETのKill)
		$script:wcKilled | Should -Be $(if ($IsWindows) { @('yt-dlp#101:True', 'pwsh#104:True', 'ffprobe#105:True') } else { @('tree:104,105', 'tree:101') })
	}

	It 'プロセスの名前がインタープリターの名前になるツール(macOSのyt-dlpは「Python」)を、コマンドラインのパスで見分けて終了すること' {
		Set-StrictMode -Version Latest
		Mock Get-Process {
			Select-TestProcess -Name $Name -Process @(
				(New-TestProcess 'Python' $PID 201),	# このGUIが起動したyt-dlp
				(New-TestProcess 'python3' $PID 202),	# このGUIの子プロセスだが、ツールではないスクリプト
				(New-TestProcess 'Python' 1 203),	# ほかのプロセスが起動したyt-dlp(このGUIの子プロセスではない)
				(New-TestProcess 'xdg-open' $PID 204),	# 画面から開いたフォルダ(ツールのパスで始まる、別のパス)
				(New-TestProcess 'ffmpeg' $PID 205)
			)
		}
		Mock Get-WebProcessCommandLine {
			@{
				201 = '/Library/Frameworks/Python.framework/Versions/3.13/Resources/Python.app/Contents/MacOS/Python /opt/tverrec/bin/yt-dlp --format (bv*+ba/b)'
				202 = 'python3 /home/user/other.py'
				203 = '/usr/bin/python3 /opt/tverrec/bin/yt-dlp --version'
				204 = 'xdg-open /opt/tverrec/bin/yt-dlp-downloads'
			}
		}
		Mock Stop-ProcessTree { $script:wcKilled.Add('tree:' + ($Id -join ',')) }
		{ Stop-WebJobChildProcess } | Should -Not -Throw
		$script:wcKilled | Should -Be $(if ($IsWindows) { @('Python#201:True', 'ffmpeg#205:True') } else { @('tree:205', 'tree:201') })
		# コマンドラインを調べるのは、このGUIの子プロセスのうち、名前で見分けられなかったものだけ
		Should -Invoke Get-WebProcessCommandLine -Times 1 -Exactly -ParameterFilter { (@($Id) -join ',') -eq '201,202,204' }
	}

	It '親プロセスを調べられないプロセスがあっても、止まらずに、ほかの子プロセスを終了すること' {
		Set-StrictMode -Version Latest
		$unreadable = [PSCustomObject]@{ Name = 'yt-dlp' ; Id = 301 }
		$unreadable | Add-Member -MemberType ScriptProperty -Name Parent -Value { throw 'access denied' }
		$unreadable | Add-Member -MemberType ScriptMethod -Name Kill -Value { Param ($entireProcessTree) $script:wcKilled.Add('unreadable') }
		Mock Get-Process { Select-TestProcess -Name $Name -Process @($unreadable, (New-TestProcess 'yt-dlp' $PID 302)) }
		Mock Get-WebProcessCommandLine { @{} }
		Mock Stop-ProcessTree { $script:wcKilled.Add('tree:' + ($Id -join ',')) }
		{ Stop-WebJobChildProcess } | Should -Not -Throw
		$script:wcKilled | Should -Be $(if ($IsWindows) { @('yt-dlp#302:True') } else { @('tree:302') })
	}

	It '実際のプロセスで、スクリプト形式のyt-dlpを終了し、ツールではないスクリプトは終了しないこと' -Skip:$IsWindows {
		Set-StrictMode -Version Latest
		$script:ytdlPath = Join-Path $script:twRoot 'bin/yt-dlp'
		$tool = Start-TestScriptProcess -Path $script:ytdlPath
		$other = Start-TestScriptProcess -Path ($script:ytdlPath + '-viewer')
		# このテストの前提: プロセスの名前では、ツールと見分けられない(名前で見分けられるなら、このテストは不具合を再現しない)
		$names = @([System.Diagnostics.Process]::GetProcessById($tool.Id).ProcessName, [System.Diagnostics.Process]::GetProcessById($other.Id).ProcessName)
		$names | Should -Not -Contain 'yt-dlp' -Because 'スクリプト形式のツールは、プロセスの名前がインタープリターの名前になるはず'
		# * 終了させる対象を、このテストが起動したプロセスに限る(テストを実行しているpwshの、ほかの子プロセスを巻き込まないため)
		# * Pesterは、モジュール名を付けたGet-Processの呼び出しも差し替えるため、代わりの中では.NETから取得する
		$testProcessIds = @($tool.Id, $other.Id)
		Mock Get-Process { Select-TestProcess -Name $Name -Process @($testProcessIds.ForEach({ [System.Diagnostics.Process]::GetProcessById($_) })) }
		Stop-WebJobChildProcess
		$tool.WaitForExit(5000) | Should -BeTrue -Because 'スクリプト形式のyt-dlpも、強制停止で終了するはず'
		Start-Sleep -Milliseconds 300
		$other.HasExited | Should -BeFalse -Because 'パスがツールのパスで始まるだけの、別のスクリプトは終了させない'
	}
}

#----------------------------------------------------------------------
# プロセスのコマンドラインの取得と、ツールかどうかの判定
#----------------------------------------------------------------------
Describe 'Get-WebProcessCommandLine / Test-WebToolCommandLine' {
	BeforeEach { Reset-TestWebGui }

	It '実際のプロセスのコマンドラインを、プロセスIDごとに返すこと' -Skip:$IsWindows {
		Set-StrictMode -Version Latest
		$scriptPath = Join-Path $script:twRoot 'bin/sleeper'
		New-Item -ItemType Directory -Path (Split-Path -Parent $scriptPath) -Force | Out-Null
		[System.IO.File]::WriteAllText($scriptPath, "#!/usr/bin/env sh`nwhile :; do sleep 1; done`n")
		& chmod +x $scriptPath
		$process = Start-Process -FilePath $scriptPath -ArgumentList 'first second' -PassThru -RedirectStandardOutput ($scriptPath + '.out') -RedirectStandardError ($scriptPath + '.err')
		try {
			$commandLine = ''
			$limit = [DateTime]::Now.AddSeconds(10)
			while ([DateTime]::Now -lt $limit) {
				$commandLines = Get-WebProcessCommandLine -Id @($process.Id, $PID)
				$commandLine = [String]$commandLines[$process.Id]
				if ($commandLine -match '^\S*sh\s') { break }
				Start-Sleep -Milliseconds 50
			}
			$commandLine | Should -Match ('^\S*sh\s+' + [Regex]::Escape($scriptPath) + '\s+first\s+second$')
			[String]$commandLines[$PID] | Should -Match 'pwsh'
			$commandLines.Count | Should -Be 2
		} finally {
			try { $process.Kill($true) } catch { Write-Verbose $_.Exception.Message }
		}
	}

	It 'プロセスIDの指定がないときと、存在しないプロセスのときは、空の結果を返すこと' -Skip:$IsWindows {
		Set-StrictMode -Version Latest
		(Get-WebProcessCommandLine -Id @()).Count | Should -Be 0
		# 終了したプロセスのIDを使う(すでに存在しない)
		$finished = Start-Process -FilePath 'sh' -ArgumentList '-c', 'exit 0' -PassThru -Wait
		{ Get-WebProcessCommandLine -Id @($finished.Id) } | Should -Not -Throw
		(Get-WebProcessCommandLine -Id @($finished.Id)).ContainsKey($finished.Id) | Should -BeFalse
	}

	It 'コマンドラインに、ツールのパスが1つの引数として含まれるときだけ、ツールと判定すること: <Name>' -ForEach @(
		@{ Name = 'インタープリターが実行するスクリプト' ; Line = 'python3 /opt/tverrec/bin/yt-dlp --format best' ; Expected = $true }
		@{ Name = '実行ファイルそのもの' ; Line = '/opt/tverrec/bin/ffmpeg -i in.mp4 out.mp4' ; Expected = $true }
		@{ Name = '行末にあるパス' ; Line = 'nohup /opt/tverrec/bin/ffprobe' ; Expected = $true }
		@{ Name = 'ツールのパスで始まる、別のパス' ; Line = 'xdg-open /opt/tverrec/bin/yt-dlp-downloads' ; Expected = $false }
		@{ Name = 'ツールのパスで終わる、別のパス' ; Line = 'vi /home/user/opt/tverrec/bin/yt-dlp' ; Expected = $false }
		@{ Name = 'ツールを含まないコマンドライン' ; Line = 'python3 /home/user/other.py' ; Expected = $false }
		@{ Name = '空のコマンドライン' ; Line = '' ; Expected = $false }
	) {
		Set-StrictMode -Version Latest
		Test-WebToolCommandLine -CommandLine $Line -ToolPath @($script:ytdlPath, $script:ffmpegPath, $script:ffprobePath) | Should -Be $Expected
	}

	It 'ツールのパスに空白や記号が含まれていても、文字どおりに照合すること' {
		Set-StrictMode -Version Latest
		$toolPath = '/Users/me/My Apps (v3.5)/TVerRec/bin/yt-dlp'
		Test-WebToolCommandLine -CommandLine ('/usr/bin/python3 {0} --version' -f $toolPath) -ToolPath @($toolPath) | Should -BeTrue
		Test-WebToolCommandLine -CommandLine '/usr/bin/python3 /Users/me/My Apps (v3x5)/TVerRec/bin/yt-dlp --version' -ToolPath @($toolPath) | Should -BeFalse -Because '「.」は、任意の1文字ではなく、「.」そのものとして照合する'
		Test-WebToolCommandLine -CommandLine 'python3 /opt/tverrec/bin/yt-dlp' -ToolPath @('', $null) | Should -BeFalse -Because '空のパスは、照合に使わない'
	}
}

#----------------------------------------------------------------------
# 要求の確認(このGUIの画面から来たものだけを受け付ける)
#----------------------------------------------------------------------
Describe '要求の確認' {
	BeforeEach { Reset-TestWebGui }

	It '合言葉付きのURLを開くと、合言葉をCookieに移して、合言葉のないURLへ移動させること' {
		Set-StrictMode -Version Latest
		$response = Invoke-WebRequestHandler -Request (New-TestWebRequest -Path '/' -Query @{ token = $script:webToken } -Token '')
		$response.Status | Should -Be 302
		$response.Headers['Location'] | Should -Be '/'
		$response.Headers['Set-Cookie'] | Should -Be ('tverrec_token_8765={0}; Path=/; HttpOnly; SameSite=Strict' -f $script:webToken)
	}

	It '合言葉が違うURLは、断ること' {
		Set-StrictMode -Version Latest
		$response = Invoke-WebRequestHandler -Request (New-TestWebRequest -Path '/' -Query @{ token = ('0' * 64) } -Token '')
		$response.Status | Should -Be 403
		$response.Headers.ContainsKey('Set-Cookie') | Should -BeFalse
		# 大文字と小文字の違いも、一致とは見なさない
		(Invoke-WebRequestHandler -Request (New-TestWebRequest -Path '/' -Query @{ token = $script:webToken.ToUpperInvariant() } -Token '')).Status | Should -Be 403
	}

	It 'Cookieの合言葉が無い・違う要求は、<Path>でも401で断り、何も行わないこと' -ForEach @(
		@{ Method = 'GET' ; Path = '/' }
		@{ Method = 'GET' ; Path = '/app.js' }
		@{ Method = 'GET' ; Path = '/api/init' }
		@{ Method = 'GET' ; Path = '/api/settings' }
		@{ Method = 'POST' ; Path = '/api/exit' }
		@{ Method = 'POST' ; Path = '/api/log/clear' }
	) {
		Set-StrictMode -Version Latest
		Add-WebLog -Text 'keep'
		# * 大文字と小文字の違いも、一致とは見なさない
		foreach ($token in '', ('f' * 64), $script:webToken.Substring(1), $script:webToken.ToUpperInvariant()) {
			$response = Invoke-WebRequestHandler -Request (New-TestWebRequest -Method $Method -Path $Path -Token $token)
			$response.Status | Should -Be 401
			[System.Text.Encoding]::UTF8.GetString($response.Bytes) | Should -Not -Match $script:webToken
		}
		$script:webExitRequested | Should -BeFalse
		$script:webLog.Count | Should -Be 1
	}

	It 'このGUIのアドレス宛てでない要求(Host)は、合言葉が正しくても断ること' {
		Set-StrictMode -Version Latest
		foreach ($hostName in 'evil.example:8765', '127.0.0.1:9999', '127.0.0.1', '') {
			(Invoke-WebRequestHandler -Request (New-TestWebRequest -Path '/api/init' -HostName $hostName)).Status | Should -Be 403 -Because $hostName
		}
		(Invoke-WebRequestHandler -Request (New-TestWebRequest -Path '/api/init' -HostName 'localhost:8765')).Status | Should -Be 200
	}

	It '別のサイトのページからの要求(Origin)は、合言葉が正しくても断ること' {
		Set-StrictMode -Version Latest
		foreach ($origin in 'https://evil.example', 'http://127.0.0.1:3000', 'null') {
			(Invoke-WebRequestHandler -Request (New-TestWebRequest -Method 'POST' -Path '/api/exit' -Origin $origin)).Status | Should -Be 403 -Because $origin
		}
		$script:webExitRequested | Should -BeFalse
		(Invoke-WebRequestHandler -Request (New-TestWebRequest -Method 'POST' -Path '/api/log/clear' -Origin 'http://127.0.0.1:8765')).Status | Should -Be 200
	}

	It 'ブラウザーが「別のサイトから」と知らせてきた操作の要求(Sec-Fetch-Site)は断ること。画面を開く要求は断らないこと' {
		Set-StrictMode -Version Latest
		foreach ($fetchSite in 'cross-site', 'same-site', 'none') {
			(Invoke-WebRequestHandler -Request (New-TestWebRequest -Path '/api/file' -Query @{ name = 'btnKeywordOpen' } -FetchSite $fetchSite)).Status | Should -Be 403 -Because $fetchSite
		}
		(Invoke-WebRequestHandler -Request (New-TestWebRequest -Path '/api/init' -FetchSite 'same-origin')).Status | Should -Be 200
		(Invoke-WebRequestHandler -Request (New-TestWebRequest -Path '/' -FetchSite 'none')).Status | Should -Be 200
		(Invoke-WebRequestHandler -Request (New-TestWebRequest -Path '/' -Query @{ token = $script:webToken } -Token '' -FetchSite 'cross-site')).Status | Should -Be 302
	}

	It '表示以外の要求で、画面が付けるヘッダー(X-TVerRec)が無いものは断ること' {
		Set-StrictMode -Version Latest
		(Invoke-WebRequestHandler -Request (New-TestWebRequest -Method 'POST' -Path '/api/exit' -ClientHeader '')).Status | Should -Be 403
		(Invoke-WebRequestHandler -Request (New-TestWebRequest -Method 'DELETE' -Path '/api/exit' -ClientHeader '')).Status | Should -Be 403
		$script:webExitRequested | Should -BeFalse
		(Invoke-WebRequestHandler -Request (New-TestWebRequest -Path '/api/init' -ClientHeader '')).Status | Should -Be 200
	}

	It '大きすぎる本文は413、JSONのオブジェクトとして読めない本文は400で断ること' {
		Set-StrictMode -Version Latest
		(Invoke-WebRequestHandler -Request (New-TestWebRequest -Method 'POST' -Path '/api/exit' -BodyTooLarge)).Status | Should -Be 413
		foreach ($body in '{"name":', '[1,2]', '"text"', 'name=btnLoop') {
			(Invoke-WebRequestHandler -Request (New-TestWebRequest -Method 'POST' -Path '/api/exit' -Body $body)).Status | Should -Be 400 -Because $body
		}
		$script:webExitRequested | Should -BeFalse
	}

	It 'TVerのページから移ってくる受け取り用のページだけは、合言葉が無くても返し、秘密の情報を含まないこと' {
		Set-StrictMode -Version Latest
		foreach ($case in @(@('/connect', 'text/html; charset=utf-8'), @('/connect.js', 'text/javascript; charset=utf-8'))) {
			$response = Invoke-WebRequestHandler -Request (New-TestWebRequest -Path $case[0] -Token '' -FetchSite 'cross-site')
			$response.Status | Should -Be 200 -Because $case[0]
			$response.ContentType | Should -Be $case[1]
			$response.Headers.ContainsKey('Set-Cookie') | Should -BeFalse
			[System.Text.Encoding]::UTF8.GetString($response.Bytes) | Should -Not -Match $script:webToken
			# 宛先の確認は、合言葉が要らないページでも行う。表示以外の要求は、これまでどおり断る
			(Invoke-WebRequestHandler -Request (New-TestWebRequest -Path $case[0] -Token '' -HostName 'evil.example:8765')).Status | Should -Be 403
			(Invoke-WebRequestHandler -Request (New-TestWebRequest -Method 'POST' -Path $case[0] -Token '')).Status | Should -Be 401
		}
	}

	It '知らないパスや、フォルダをさかのぼるパスは、404にすること' {
		Set-StrictMode -Version Latest
		foreach ($path in '/api/unknown', '/index.html', '/../conf/user_setting.ps1', '/app.js/../../conf/user_setting.ps1', '/api/init/', '/API/INIT') {
			(Invoke-WebRequestHandler -Request (New-TestWebRequest -Path $path)).Status | Should -Be 404 -Because $path
		}
		(Invoke-WebRequestHandler -Request (New-TestWebRequest -Method 'POST' -Path '/api/init')).Status | Should -Be 404
		(Invoke-WebRequestHandler -Request (New-TestWebRequest -Method 'POST' -Path '/')).Status | Should -Be 404
	}

	It '画面のファイルを、内容の種類を付けて返すこと' {
		Set-StrictMode -Version Latest
		foreach ($case in @(@('/', 'text/html; charset=utf-8'), @('/app.css', 'text/css; charset=utf-8'), @('/app.js', 'text/javascript; charset=utf-8'), @('/logo.png', 'image/png'), @('/logo-dark.png', 'image/png'), @('/icon.png', 'image/png'))) {
			$response = Invoke-WebRequestHandler -Request (New-TestWebRequest -Path $case[0])
			$response.Status | Should -Be 200 -Because $case[0]
			$response.ContentType | Should -Be $case[1]
			$response.Bytes.Length | Should -BeGreaterThan 100
		}
	}
}

#----------------------------------------------------------------------
# 無限一括ダウンロードの自動開始(-StartLoop、-Container)
#----------------------------------------------------------------------
Describe '無限一括ダウンロードの自動開始' {
	BeforeEach {
		Reset-TestWebGui
		# loop.ps1の代わりに、内容を差し替えたスクリプトを動かす
		$script:scriptRoot = Join-Path $script:twRoot 'src'
		New-Item -ItemType Directory -Path $script:scriptRoot -Force | Out-Null
		$script:taLoop = Join-Path $script:scriptRoot 'loop.ps1'
		Set-Content -LiteralPath $script:taLoop -Value 'Start-Sleep -Seconds 60'
	}
	AfterEach { Stop-WebGui }

	It '予定がなければ始めず、予定の時刻を過ぎていれば始めて、予定を消すこと' {
		Set-StrictMode -Version Latest
		Start-WebLoopIfDue
		$script:webRunning | Should -Be ''
		$script:webLoopStartAt = [DateTime]::UtcNow.AddMinutes(1)
		Start-WebLoopIfDue
		$script:webRunning | Should -Be ''
		$script:webLoopStartAt = [DateTime]::UtcNow
		Start-WebLoopIfDue
		$script:webRunning | Should -Be 'btnLoop'
		$script:webLoopStartAt | Should -BeNullOrEmpty
	}

	It '設定(guiStartLoop)が「<value>」のとき、このPCで自動で始めるかどうか: <expected>' -ForEach @(
		@{ value = '' ; expected = $false }
		@{ value = $null ; expected = $false }
		@{ value = $false ; expected = $false }
		@{ value = $true ; expected = $true }
		@{ value = '<PC>' ; expected = $true }
		@{ value = 'other-pc, <PC>' ; expected = $true }
		@{ value = @('other-pc', '<PC>') ; expected = $true }
		@{ value = 'other-pc;another-pc' ; expected = $false }
		@{ value = '<PC>-2' ; expected = $false }
	) {
		Set-StrictMode -Version Latest
		$script:guiStartLoop = if ($value -is [Array]) { @($value.Replace('<PC>', [Environment]::MachineName)) } elseif ($value -is [String]) { $value.Replace('<PC>', [Environment]::MachineName.ToLowerInvariant()) } else { $value }
		try { Test-WebStartLoop | Should -Be $expected } finally { Remove-Variable -Name guiStartLoop -Scope Script }
		Test-WebStartLoop | Should -BeFalse -Because '設定がないとき(古い設定のまま)は、始めない'
	}

	It 'ほかの処理が動いている間は、始めずに待つこと' {
		Set-StrictMode -Version Latest
		$script:webRunning = 'btnSingle'
		$script:webLoopStartAt = [DateTime]::UtcNow
		Start-WebLoopIfDue
		$script:webRunning | Should -Be 'btnSingle'
		$script:webLoopStartAt | Should -Not -BeNullOrEmpty
		$script:webRunning = ''
	}

	It '<name>' -ForEach @(
		@{ name = '自動で始める指定があれば、エラーで止まったときに、1分後の予定を入れること' ; keep = $true ; stop = $false ; body = 'throw "x"' ; expected = $true }
		@{ name = '強制停止したときは、始め直さないこと' ; keep = $true ; stop = $true ; body = 'Start-Sleep -Seconds 60' ; expected = $false }
		@{ name = '自動で始める指定がなければ、始め直さないこと' ; keep = $false ; stop = $false ; body = 'throw "x"' ; expected = $false }
	) {
		Set-StrictMode -Version Latest
		Set-Content -LiteralPath $script:taLoop -Value $body
		$script:webKeepLoop = $keep
		Start-WebJob -Name 'btnLoop' | Should -Be 'started'
		if ($stop) { Stop-WebJob | Should -BeTrue }
		$deadline = [DateTime]::UtcNow.AddSeconds(30)
		while ($script:webRunning -and ([DateTime]::UtcNow -lt $deadline)) { Update-WebJobState ; Start-Sleep -Milliseconds 20 }
		$script:webRunning | Should -Be ''
		($null -ne $script:webLoopStartAt) | Should -Be $expected
		if ($expected) { ($script:webLoopStartAt - [DateTime]::UtcNow).TotalSeconds | Should -BeGreaterThan 30 }
	}
}

#----------------------------------------------------------------------
# コンテナの中で動かすとき(-Container)
#----------------------------------------------------------------------
Describe 'コンテナの中で動かすとき' {
	BeforeEach { Reset-TestWebGui ; $script:webContainer = $true }

	It '宛先 <hostName>、送り元「<origin>」の要求を、許可するかどうか: <expected>' -ForEach @(
		@{ hostName = '127.0.0.1:9000' ; origin = '' ; expected = $true }
		@{ hostName = 'localhost:9000' ; origin = 'http://localhost:9000' ; expected = $true }
		@{ hostName = 'localhost' ; origin = '' ; expected = $true }
		@{ hostName = '127.0.0.1:9000' ; origin = 'http://127.0.0.1:3000' ; expected = $false }
		@{ hostName = '192.168.1.5:8765' ; origin = '' ; expected = $false }
		@{ hostName = 'evil.example:8765' ; origin = 'http://evil.example:8765' ; expected = $false }
		@{ hostName = '127.0.0.1.evil.example' ; origin = '' ; expected = $false }
	) {
		Set-StrictMode -Version Latest
		Test-WebRequestAllowed -Request (New-TestWebRequest -HostName $hostName -Origin $origin) | Should -Be $expected
	}

	It '終了の要求を断り、画面に、終了ボタンを出さないと知らせること' {
		Set-StrictMode -Version Latest
		(Invoke-TestWebApi -Method 'POST' -Path '/api/exit' -Body @{}).Status | Should -Be 403
		$script:webExitRequested | Should -BeFalse
		# Tailscaleが入っているPCでも、同じ結果にする
		Mock Get-WebTailscalePath { '' }
		$init = (Invoke-TestWebApi -Path '/api/init').Data
		$init.canExit | Should -BeFalse
		# 「ほかの端末で開く」は、イメージにTailscaleが入っているときだけ使える(4.0.2までのイメージには入っていない)
		$init.canRemote | Should -BeFalse
		Mock Get-WebTailscalePath { '/usr/local/bin/tailscale' }
		(Invoke-TestWebApi -Path '/api/init').Data.canRemote | Should -BeTrue
		$init.canMcp | Should -BeTrue
		$init.container | Should -BeTrue
		$script:webContainer = $false
		$init = (Invoke-TestWebApi -Path '/api/init').Data
		$init.canExit | Should -BeTrue
		$init.container | Should -BeFalse
	}

	It '設定画面で、コンテナでは使えない項目を変えられなくし、フォルダには説明だけを出すこと。コンテナでなければ、どちらもしないこと' {
		Set-StrictMode -Version Latest
		$definition = Get-WebSettingDefinition
		# 説明を出す項目は、設定画面にある項目で、説明の文章があること。変えられなくする項目には、必ず理由を出すこと
		foreach ($name in $definition.ContainerNotes.Keys) {
			$name | Should -BeIn $definition.Attributes
			$script:msg.($definition.ContainerNotes[$name]) | Should -Not -BeNullOrEmpty
		}
		foreach ($name in $definition.ContainerLocked) { $definition.ContainerNotes.ContainsKey($name) | Should -BeTrue -Because $name }
		$items = (Get-WebSettingSchema).items
		@($items.Where({ $_.locked }).ForEach({ $_.name }) | Sort-Object) | Should -Be @($definition.ContainerLocked | Sort-Object)
		$items.Where({ $_.name -eq 'saveBaseDir' })[0].note | Should -Be $script:msg.WebContainerFolder
		$script:webContainer = $false
		@((Get-WebSettingSchema).items.Where({ $_.locked -or $_.note })).Count | Should -Be 0
	}

	It '起動用のアイコンは、コンテナでは作らず、作れなければ、理由を返すこと' {
		Set-StrictMode -Version Latest
		Mock Test-WebDesktopAvailable { $true }
		Mock New-WebLauncher { 'できない理由' }
		Mock Get-WebLauncherData { [Ordered]@{ path = '/x/TVerRec' ; exists = $true } }
		foreach ($method in 'GET', 'POST') { (Invoke-TestWebApi -Method $method -Path '/api/launcher' -Body @{}).Status | Should -Be 403 }
		Should -Invoke New-WebLauncher -Times 0 -Exactly
		(Invoke-TestWebApi -Path '/api/init').Data.canLauncher | Should -BeFalse
		$script:webContainer = $false
		(Invoke-TestWebApi -Path '/api/init').Data.canLauncher | Should -BeTrue
		(Invoke-TestWebApi -Path '/api/launcher').Data.exists | Should -BeTrue
		$answer = Invoke-TestWebApi -Method 'POST' -Path '/api/launcher' -Body @{}
		$answer.Status | Should -Be 500
		$answer.Data.error | Should -Be 'できない理由'
		Mock New-WebLauncher { '' }
		(Invoke-TestWebApi -Method 'POST' -Path '/api/launcher' -Body @{}).Data.path | Should -Be '/x/TVerRec'
	}

	It '合言葉を保存し、次の起動でも同じ合言葉を使うこと。壊れていれば、作り直すこと' -Skip:$IsWindows {
		Set-StrictMode -Version Latest
		$path = Join-Path $script:twRoot 'gui_token.txt'
		$first = $script:webToken
		Initialize-WebContainerToken -Path $path
		$script:webToken | Should -Be $first
		(Get-Item -LiteralPath $path).UnixMode | Should -Be '-rw-------'
		Initialize-WebGuiState
		$script:webToken | Should -Not -Be $first
		Initialize-WebContainerToken -Path $path
		$script:webToken | Should -Be $first
		Set-Content -LiteralPath $path -Value 'broken'
		Initialize-WebGuiState
		$second = $script:webToken
		Initialize-WebContainerToken -Path $path
		$script:webToken | Should -Be $second
		[System.IO.File]::ReadAllText($path) | Should -Be $second
	}

	It 'すべてのアドレスで待ち受け、Cookieの名前を、コンテナごとに分けること' {
		Set-StrictMode -Version Latest
		$web = Start-WebListener -Port (Get-Random -Minimum 20000 -Maximum 49000)
		try {
			@($web.Listener.Prefixes) | Should -Be @('http://*:{0}/' -f $web.Port)
			$script:webCookieName | Should -Match '^tverrec_token_[0-9a-f]{8}$'
			$script:webToken | Should -Not -BeLike ('*{0}*' -f $script:webCookieName.Substring(14))
		} finally { Stop-WebGui -Listener $web.Listener }
	}

	It '処理の出力を、標準出力にも出すこと。コンテナでなければ、出さないこと' {
		Set-StrictMode -Version Latest
		Mock Write-WebConsoleLog { }
		foreach ($container in $true, $false) {
			$script:webContainer = $container
			$script:webRunning = 'btnBulk'
			$script:webJob = Start-ThreadJob -ScriptBlock { 'line' }
			$script:webJob | Wait-Job -Timeout 30 | Out-Null
			Update-WebJobState
		}
		Should -Invoke Write-WebConsoleLog -Times 1 -Exactly
	}

	It 'docker-compose.yamlのサンプルは、画面を、Dockerを動かしているPCからだけ開けるようにすること' {
		Set-StrictMode -Version Latest
		$compose = Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/docker/docker-compose.yaml') -Raw
		@([Regex]::Matches($compose, '(?m)^\s+- "?([\d.:]+:8765)"?\s*$').ForEach({ $_.Groups[1].Value })) | Should -Be @('127.0.0.1:8765:8765')
	}

	It 'Dockerfileは、コンテナ用のスクリプトで起動すること' {
		Set-StrictMode -Version Latest
		$text = Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/docker/Dockerfile') -Raw
		$text | Should -Match '(?m)^ENTRYPOINT \["/bin/bash", "\.\./resources/docker/start_container\.sh"\]'
		Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/docker/start_container.sh') -Raw | Should -Match 'gui_web\.ps1" -Container'
	}
}

#----------------------------------------------------------------------
# 待ち受け(実際にHttpListenerで待ち受けて、要求を送る)
#----------------------------------------------------------------------
Describe '待ち受け' {
	BeforeAll {
		# 要求を送り、応答が返るまで待ち受け側の処理を繰り返して、応答と、待ち受け側で処理した件数を返す
		function script:Invoke-TestHttp {
			Param ([String]$Method = 'GET', [String]$Path, [Hashtable]$Headers = @{}, [String]$Body)
			$message = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::new($Method), ('http://127.0.0.1:{0}{1}' -f $script:twWeb.Port, $Path))
			foreach ($name in $Headers.Keys) { $message.Headers.TryAddWithoutValidation($name, [String]$Headers[$name]) | Out-Null }
			if ($PSBoundParameters.ContainsKey('Body')) { $message.Content = [System.Net.Http.StringContent]::new($Body, [System.Text.Encoding]::UTF8, 'application/json') }
			$task = $script:twClient.SendAsync($message)
			$deadline = [DateTime]::UtcNow.AddSeconds(20)
			$handled = 0
			while (!$task.IsCompleted -and ([DateTime]::UtcNow -lt $deadline)) { $handled += Invoke-WebPendingRequest -Listener $script:twWeb.Listener -WaitMs 100 }
			$task.IsCompleted | Should -BeTrue -Because '送った要求に、応答が返ること'
			$response = $task.GetAwaiter().GetResult()
			$headers = @{}
			foreach ($header in @($response.Headers) + @($response.Content.Headers)) { $headers[$header.Key] = ($header.Value -join ', ') }
			return [PSCustomObject]@{ Status = [Int]$response.StatusCode ; Headers = $headers ; Content = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() ; Handled = $handled }
		}
	}
	BeforeEach {
		Reset-TestWebGui
		$script:twWeb = Start-WebListener -Port (Get-Random -Minimum 20000 -Maximum 49000)
		$script:twCookie = '{0}={1}' -f $script:webCookieName, $script:webToken
		# * 環境変数のプロキシを使わず、Cookieと移動(リダイレクト)は自分で扱う
		$handler = [System.Net.Http.HttpClientHandler]::new()
		$handler.UseProxy = $false
		$handler.UseCookies = $false
		$handler.AllowAutoRedirect = $false
		$script:twClient = [System.Net.Http.HttpClient]::new($handler)
		$script:twClient.Timeout = [TimeSpan]::FromSeconds(30)
	}
	AfterEach {
		$script:twClient.Dispose()
		Stop-WebGui -Listener $script:twWeb.Listener
	}

	It '待ち受けを開始すると、合言葉付きのURLを返し、そのポート番号だけを宛先・送り元・Cookieの名前に使うこと' {
		Set-StrictMode -Version Latest
		$script:twWeb.Listener.IsListening | Should -BeTrue
		@($script:twWeb.Listener.Prefixes) | Should -Be @('http://127.0.0.1:{0}/' -f $script:twWeb.Port) -Because 'このPCの中からだけ開けるアドレスで待ち受ける'
		$script:twWeb.Url | Should -Be ('http://127.0.0.1:{0}/?token={1}' -f $script:twWeb.Port, $script:webToken)
		$script:webAllowedHosts | Should -Be @(('127.0.0.1:{0}' -f $script:twWeb.Port), ('localhost:{0}' -f $script:twWeb.Port))
		$script:webAllowedOrigins | Should -Be @(('http://127.0.0.1:{0}' -f $script:twWeb.Port), ('http://localhost:{0}' -f $script:twWeb.Port))
		$script:webCookieName | Should -Be ('tverrec_token_{0}' -f $script:twWeb.Port)
	}

	It '指定したポート番号が使用中なら、次の番号で待ち受けること。空きが無ければ、例外にすること' {
		Set-StrictMode -Version Latest
		$usedPort = $script:twWeb.Port
		$second = Start-WebListener -Port $usedPort -MaxTry 3
		try { $second.Port | Should -Be ($usedPort + 1) }
		finally { $second.Listener.Stop() ; $second.Listener.Close() }
		{ Start-WebListener -Port $usedPort -MaxTry 1 } | Should -Throw ('*{0}*' -f $usedPort)
	}

	It '合言葉付きのURLでCookieを受け取り、そのCookieで画面と状態を取得できること' {
		Set-StrictMode -Version Latest
		$first = Invoke-TestHttp -Path ('/?token={0}' -f $script:webToken)
		$first.Status | Should -Be 302
		$first.Headers['Location'] | Should -BeLike '*/'
		$first.Headers['Set-Cookie'] | Should -Be ('{0}; Path=/; HttpOnly; SameSite=Strict' -f $script:twCookie)
		$page = Invoke-TestHttp -Path '/' -Headers @{ Cookie = $script:twCookie }
		$page.Status | Should -Be 200
		$page.Headers['Content-Type'] | Should -Be 'text/html; charset=utf-8'
		$page.Content | Should -BeLike '*<script src="/app.js"></script>*'
		Add-WebLog -Text '日本語の行'
		$state = Invoke-TestHttp -Path '/api/state?since=0&gen=0' -Headers @{ Cookie = $script:twCookie }
		$state.Status | Should -Be 200
		($state.Content | ConvertFrom-Json).logs[0].m | Should -Be '日本語の行'
	}

	It 'すべての応答に、キャッシュさせない指定と、ほかのサイトに埋め込ませない・読み込む先を限る指定を付けること' {
		Set-StrictMode -Version Latest
		foreach ($response in @((Invoke-TestHttp -Path '/api/init'), (Invoke-TestHttp -Path '/api/init' -Headers @{ Cookie = $script:twCookie }))) {
			$response.Headers['Cache-Control'] | Should -Be 'no-store'
			$response.Headers['X-Content-Type-Options'] | Should -Be 'nosniff'
			$response.Headers['X-Frame-Options'] | Should -Be 'DENY'
			$response.Headers['Referrer-Policy'] | Should -Be 'no-referrer'
			$response.Headers['Content-Security-Policy'] | Should -BeLike "default-src 'self';*frame-ancestors 'none'*"
		}
	}

	It 'Cookieが無い要求、宛先が違う要求、ヘッダーの無いPOSTは、実際の待ち受けでも断ること' {
		Set-StrictMode -Version Latest
		(Invoke-TestHttp -Path '/api/init').Status | Should -Be 401
		# 宛先(Host)が違う要求は、待ち受け(HttpListener)が、このGUIの処理に渡す前に断る(OSによって400か404)。渡された場合も、403で断る
		(Invoke-TestHttp -Path '/api/init' -Headers @{ Cookie = $script:twCookie ; Host = 'evil.example' }).Status | Should -BeIn @(400, 403, 404)
		(Invoke-TestHttp -Method 'POST' -Path '/api/exit' -Headers @{ Cookie = $script:twCookie } -Body '{}').Status | Should -Be 403
		(Invoke-TestHttp -Method 'POST' -Path '/api/exit' -Headers @{ Cookie = $script:twCookie ; 'X-TVerRec' = '1' ; Origin = 'https://evil.example' } -Body '{}').Status | Should -Be 403
		$script:webExitRequested | Should -BeFalse
		(Invoke-TestHttp -Method 'POST' -Path '/api/exit' -Headers @{ Cookie = $script:twCookie ; 'X-TVerRec' = '1' ; Origin = ('http://127.0.0.1:{0}' -f $script:twWeb.Port) } -Body '{}').Status | Should -Be 200
		$script:webExitRequested | Should -BeTrue
	}

	It '要求の本文(日本語を含むJSON)を受け取れること。上限を超える本文は、受け取らないこと' {
		Set-StrictMode -Version Latest
		$message = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Post, ('http://127.0.0.1:{0}/api/input?a=1&b=%E3%81%82' -f $script:twWeb.Port))
		$message.Headers.TryAddWithoutValidation('Cookie', $script:twCookie) | Out-Null
		$message.Headers.TryAddWithoutValidation('X-TVerRec', '1') | Out-Null
		$message.Headers.TryAddWithoutValidation('Sec-Fetch-Site', 'same-origin') | Out-Null
		$message.Content = [System.Net.Http.StringContent]::new('{"text":"番組のURL"}', [System.Text.Encoding]::UTF8, 'application/json')
		$task = $script:twClient.SendAsync($message)
		$contextTask = $script:twWeb.Listener.GetContextAsync()
		$contextTask.Wait(20000) | Should -BeTrue
		$request = ConvertTo-WebRequest -Context $contextTask.Result
		$request.Method | Should -Be 'POST'
		$request.Path | Should -Be '/api/input'
		$request.Query['a'] | Should -Be '1'
		$request.Query['b'] | Should -Be 'あ'
		$request.Host | Should -Be ('127.0.0.1:{0}' -f $script:twWeb.Port)
		$request.Token | Should -Be $script:webToken
		$request.ClientHeader | Should -Be '1'
		$request.FetchSite | Should -Be 'same-origin'
		$request.Origin | Should -Be ''
		$request.Body | Should -Be '{"text":"番組のURL"}'
		$request.BodyTooLarge | Should -BeFalse
		Send-WebResponse -Context $contextTask.Result -Response (New-WebTextResponse -Text 'ok')
		$task.GetAwaiter().GetResult().StatusCode | Should -Be 200

		$message = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Post, ('http://127.0.0.1:{0}/api/input' -f $script:twWeb.Port))
		$message.Content = [System.Net.Http.StringContent]::new(('x' * 200), [System.Text.Encoding]::UTF8, 'application/json')
		$task = $script:twClient.SendAsync($message)
		$contextTask = $script:twWeb.Listener.GetContextAsync()
		$contextTask.Wait(20000) | Should -BeTrue
		$request = ConvertTo-WebRequest -Context $contextTask.Result -MaxBodyBytes 100
		$request.BodyTooLarge | Should -BeTrue
		$request.Body | Should -Be ''
		$request.Token | Should -Be ''
		Send-WebResponse -Context $contextTask.Result -Response (New-WebTextResponse -Status 413 -Text 'too large')
		[Int]$task.GetAwaiter().GetResult().StatusCode | Should -Be 413
	}

	It '1件の処理で例外が起きても、その要求にエラーを返して、待ち受けを続けること' {
		Set-StrictMode -Version Latest
		Mock Write-Warning { }
		Mock Get-WebInitData { throw 'テスト用の例外' }
		$failed = Invoke-TestHttp -Path '/api/init' -Headers @{ Cookie = $script:twCookie }
		$failed.Status | Should -Be 500
		($failed.Content | ConvertFrom-Json).error | Should -Be 'テスト用の例外'
		Should -Invoke Write-Warning -Times 1 -Exactly
		(Invoke-TestHttp -Path '/api/state' -Headers @{ Cookie = $script:twCookie }).Status | Should -Be 200
	}

	It '要求が届いていなければ、少し待って、0件として戻ること' {
		Set-StrictMode -Version Latest
		Invoke-WebPendingRequest -Listener $script:twWeb.Listener -WaitMs 10 | Should -Be 0
		Invoke-WebPendingRequest -Listener $script:twWeb.Listener -WaitMs 10 | Should -Be 0
	}
}

#----------------------------------------------------------------------
# 画面の初期表示に必要な情報
#----------------------------------------------------------------------
Describe 'Get-WebInitData' {
	BeforeEach { Reset-TestWebGui }

	It 'バージョン・言語・ラベル・処理ボタンの名前・実行ログの最大行数を返すこと' {
		Set-StrictMode -Version Latest
		$init = (Invoke-TestWebApi -Path '/api/init').Data
		$init.version | Should -Be '0.0.0'
		$init.lang | Should -Be 'ja-JP'
		$init.labels.btnLoop | Should -Be $script:langFile.'ja-JP'.btnLoop
		$init.labels.WebExited | Should -Be $script:langFile.'ja-JP'.WebExited
		$init.jobs | Should -Be @('btnLoop', 'btnSingle', 'btnBulk', 'btnListGen', 'btnList', 'btnDelete', 'btnValidate', 'btnMove', 'btnRepair')
		$init.logLimit | Should -Be 1000
		$init.os | Should -BeIn @('windows', 'macos', 'linux')
		$init.needSetting | Should -BeFalse
	}

	It 'ダウンロード先か作業フォルダが未設定なら、最初の設定が必要と知らせること' {
		Set-StrictMode -Version Latest
		$script:downloadWorkDir = ''
		Test-WebSettingRequired | Should -BeTrue
		$script:downloadWorkDir = '/tmp/work'
		$script:downloadBaseDir = '  '
		Test-WebSettingRequired | Should -BeTrue
		Remove-Variable -Name downloadBaseDir -Scope Script
		Test-WebSettingRequired | Should -BeTrue
		$script:downloadBaseDir = '/tmp/dl'
		Test-WebSettingRequired | Should -BeFalse
	}
}

#----------------------------------------------------------------------
# 設定画面の構成と、現在の設定
#----------------------------------------------------------------------
Describe 'Get-WebSettingSchema' {
	BeforeEach { Reset-TestWebGui }

	It '設定ファイルが無くても、すべての項目を、未設定として返すこと' {
		Set-StrictMode -Version Latest
		Test-Path -LiteralPath $script:webUserSettingFile | Should -BeFalse
		$schema = Get-WebSettingSchema
		@($schema.items.ForEach({ $_.name }) | Sort-Object) | Should -Be @((Get-WebSettingDefinition).Attributes | Sort-Object)
		@($schema.items.Where({ $_.value -ne '' })).Count | Should -Be 0
		($schema.items.Where({ $_.name -eq 'downloadBaseDir' }))[0].placeholder | Should -Be $script:msg.SettingUndefined
		($schema.items.Where({ $_.name -eq 'loopIntervalMin' }))[0].placeholder | Should -Be $script:msg.SettingDefault
		$schema.file | Should -Be $script:webUserSettingFile
		Test-Path -LiteralPath $script:webUserSettingFile | Should -BeFalse -Because '読み取るだけで、ファイルは作らない'
	}

	It '認証情報の3項目だけを、値を伏せて表示する項目として返すこと' {
		Set-StrictMode -Version Latest
		@((Get-WebSettingSchema).items.Where({ $_.secret }).ForEach({ $_.name }) | Sort-Object) | Should -Be @('myMemberSID', 'myPlatformToken', 'myPlatformUID')
	}

	It '<Language>: すべての項目に見出しと説明があり、分類(タブ)に名前があること' -ForEach @(@{ Language = 'ja-JP' }, @{ Language = 'en-US' }) {
		Set-StrictMode -Version Latest
		$script:preferredLanguage = $Language
		Update-WebLanguage
		$schema = Get-WebSettingSchema
		foreach ($item in $schema.items) {
			$item.label | Should -Not -Be $item.name -Because ('{0}の見出し' -f $item.name)
			$item.label | Should -Not -BeNullOrEmpty
			$item.desc | Should -Not -BeNullOrEmpty -Because ('{0}の説明' -f $item.name)
		}
		$schema.tabs.Count | Should -BeGreaterThan 5
		foreach ($tab in $schema.tabs) { $tab.label | Should -Not -Be $tab.name }
		# 分類に入っていない項目(基本的な設定)は、フォルダの3項目
		@($schema.items.Where({ $_.tab -eq '' }).ForEach({ $_.name })) | Should -Be @('downloadBaseDir', 'downloadWorkDir', 'saveBaseDir')
		@($schema.items.Where({ $_.tab -ne '' }).ForEach({ $_.tab }) | Sort-Object -Unique) | Should -Be @($schema.tabs.ForEach({ $_.name }) | Sort-Object)
	}

	It '<Language>: 説明に、文字の置き換えの跡や、行の終わりの空白がないこと' -ForEach @(@{ Language = 'ja-JP' }, @{ Language = 'en-US' }) {
		Set-StrictMode -Version Latest
		$script:preferredLanguage = $Language
		Update-WebLanguage
		foreach ($item in (Get-WebSettingSchema).items) { $item.desc | Should -Not -Match '&(lt|gt|amp|quot);|[ \t](\n|$)' -Because ('{0}の説明' -f $item.name) }
	}

	It 'Wikiのページを決めた項目だけに、そのページのリンクを返すこと' {
		Set-StrictMode -Version Latest
		$pages = (Get-WebSettingDefinition).WikiPages
		$items = (Get-WebSettingSchema).items
		@($items.Where({ $null -ne $_.wiki }).ForEach({ $_.name }) | Sort-Object) | Should -Be @($pages.Keys | Sort-Object)
		$option = $items.Where({ $_.name -eq 'ytdlOption' })[0].wiki
		$option.title | Should -Be '解像度を指定して保存する'
		[Uri]::UnescapeDataString($option.url) | Should -Be 'https://github.com/dongaba/TVerRec/wiki/解像度を指定して保存する'
		$decode = $items.Where({ $_.name -eq 'ffmpegDecodeOption' })[0].wiki
		$decode.title | Should -Be 'youtube-dlとffmpegの設定'
		[Uri]::UnescapeDataString($decode.url) | Should -Be 'https://github.com/dongaba/TVerRec/wiki/youtube-dlとffmpegの設定#ffmpegのデコードオプション'
	}

	It 'いくつでも選べる項目は、設定ファイルの値から、選ばれている選択肢を返すこと: <line>' -ForEach @(
		@{ line = '$script:skipNonMainEpisode = $true' ; checked = 'trailer,pr,promo,digest,audiodesc,sign,mobile' ; custom = $false }
		@{ line = '$script:skipNonMainEpisode = $false' ; checked = '' ; custom = $false }
		@{ line = "`$script:skipNonMainEpisode = 'sign, trailer'" ; checked = 'trailer,sign' ; custom = $false }
		@{ line = '$script:skipNonMainEpisode = $(if ($IsMacOS) { $true } else { $false })' ; checked = '' ; custom = $true }
	) {
		Set-Content -LiteralPath $script:webUserSettingFile -Encoding UTF8 -Value @('##Start Setting Generated from GUI', $line, '##End Setting Generated from GUI')
		$item = (Get-WebSettingSchema).items.Where({ $_.name -eq 'skipNonMainEpisode' })[0]
		(@($item.checks.Where({ $_.checked }).ForEach({ $_.value })) -join ',') | Should -Be $checked
		$item.custom | Should -Be $custom
	}

	It '起動時に自動で始めるPCは、このPCと、設定に書かれているほかのPCから選べること: <line>' -ForEach @(
		@{ line = '' ; loaded = '' ; values = '<PC>' ; checked = '' ; custom = $false }
		@{ line = "`$script:guiStartLoop = 'other-pc,<PC>'" ; loaded = 'other-pc,<PC>' ; values = '<PC>,other-pc' ; checked = '<PC>,other-pc' ; custom = $false }
		@{ line = "`$script:guiStartLoop = 'other-pc'" ; loaded = 'other-pc' ; values = '<PC>,other-pc' ; checked = 'other-pc' ; custom = $false }
		@{ line = '$script:guiStartLoop = $true' ; loaded = $true ; values = '<PC>' ; checked = '<PC>' ; custom = $false }
		@{ line = '$script:guiStartLoop = $IsMacOS' ; loaded = $false ; values = '<PC>' ; checked = '' ; custom = $true }
	) {
		Set-StrictMode -Version Latest
		$thisPC = [Environment]::MachineName
		Set-Content -LiteralPath $script:webUserSettingFile -Encoding UTF8 -Value @('##Start Setting Generated from GUI', $line.Replace('<PC>', $thisPC), '##End Setting Generated from GUI')
		$script:guiStartLoop = if ($loaded -is [String]) { $loaded.Replace('<PC>', $thisPC) } else { $loaded }
		try { $item = (Get-WebSettingSchema).items.Where({ $_.name -eq 'guiStartLoop' })[0] } finally { Remove-Variable -Name guiStartLoop -Scope Script }
		(@($item.checks.ForEach({ $_.value })) -join ',') | Should -Be $values.Replace('<PC>', $thisPC)
		(@($item.checks.Where({ $_.checked }).ForEach({ $_.value })) -join ',') | Should -Be $checked.Replace('<PC>', $thisPC)
		$item.custom | Should -Be $custom
		$item.checks[0].label | Should -Be ($script:msg.WebStartLoopThisPC -f $thisPC)
		$item.checks[0].words | Should -Be ''
	}

	It '項目の種類に応じて、選択肢・入力例・フォルダを選ぶ印を返すこと' {
		Set-StrictMode -Version Latest
		$items = @{} ; (Get-WebSettingSchema).items.ForEach({ $items[$_.name] = $_ })
		$items['loopIntervalMin'].kind | Should -Be 'text'
		@($items['loopIntervalMin'].options).Count | Should -Be 0
		$items['enableMultithread'].kind | Should -Be 'combo'
		$items['enableMultithread'].options | Should -Be @($script:msg.SettingTrue, $script:msg.SettingFalse)
		$items['updateChannel'].options | Should -Be @('release', 'prerelease', 'master', 'beta', 'dev')
		# いくつでも選べる項目(本編ではない番組の種類)は、選択肢ごとに、名前と、判定に使う言葉を返す
		$items['skipNonMainEpisode'].kind | Should -Be 'checks'
		@($items['skipNonMainEpisode'].checks.ForEach({ $_.value })) | Should -Be @('trailer', 'pr', 'promo', 'digest', 'audiodesc', 'sign', 'mobile')
		$items['skipNonMainEpisode'].checks[4].label | Should -Be $script:msg.NonMainKind_audiodesc
		$items['skipNonMainEpisode'].checks[4].words | Should -Match '解説放送版'
		$items['skipNonMainEpisode'].value | Should -Be ''
		$items['downloadBaseDir'].folder | Should -BeTrue
		$items['loopIntervalMin'].folder | Should -BeFalse
		@($items['ytdlOption'].presets.ForEach({ $_.label })) | Should -Contain $script:msg.btnYtdlOption720
		($items['ytdlOption'].presets.Where({ $_.label -eq $script:msg.btnYtdlOption720 }))[0].value | Should -Be '-f "bv[height<=720]+ba/b[height<=720]"'
		@($items['loopIntervalMin'].presets).Count | Should -Be 0
	}

	It 'user_setting.ps1に書かれた値、手で書かれた式、動作停止スケジュールを返すこと' {
		Set-StrictMode -Version Latest
		Set-Content -LiteralPath $script:webUserSettingFile -Encoding UTF8 -Value @(
			'##Start Setting Generated from GUI'
			'$script:downloadBaseDir = ''/Volumes/TVer'''
			'$script:downloadWorkDir = $(if ($IsMacOS) { ''/tmp/mac'' } else { ''/tmp/linux'' })'
			'$script:loopIntervalMin = 120'
			'$script:enableMultithread = $false'
			'$script:preferredLanguage = ''en-US'''
			'$script:stopSchedule = @{'
			'	''Mon'' = @(1, 2)'
			'	''Tue'' = @()'
			'	''Wed'' = @()'
			'	''Thu'' = @()'
			'	''Fri'' = @()'
			'	''Sat'' = @()'
			'	''Sun'' = @(23)'
			'}'
			'##End Setting Generated from GUI'
		)
		$schema = Get-WebSettingSchema
		$items = @{} ; $schema.items.ForEach({ $items[$_.name] = $_ })
		$items['downloadBaseDir'].value | Should -Be '/Volumes/TVer'
		$items['downloadWorkDir'].value | Should -Be '$(if ($IsMacOS) { ''/tmp/mac'' } else { ''/tmp/linux'' })'
		$items['loopIntervalMin'].value | Should -Be '120'
		$items['enableMultithread'].value | Should -Be $script:msg.SettingFalse
		$items['preferredLanguage'].value | Should -Be 'English'
		$items['saveBaseDir'].value | Should -Be ''
		$schema.schedule['Mon'] | Should -Be @(1, 2)
		@($schema.schedule['Tue']).Count | Should -Be 0
		$schema.schedule['Sun'] | Should -Be @(23)
	}

	It '未設定のときに使われる値(system_setting.ps1の既定値)を、画面に表示する形で返すこと。既定値のない項目は、$nullを返すこと' {
		Set-StrictMode -Version Latest
		$items = @{} ; (Get-WebSettingSchema).items.ForEach({ $items[$_.name] = $_ })
		$items['loopIntervalMin'].defaultText | Should -BeExactly '60'
		$items['guiMaxExecLogLines'].defaultText | Should -BeExactly '1000'
		$items['enableMultithread'].defaultText | Should -BeExactly $script:msg.SettingTrue
		$items['disableValidation'].defaultText | Should -BeExactly $script:msg.SettingFalse
		# 選択肢のある項目の既定値は、選択肢のどれか(どれが既定値かは、ここでは決めない。下の「system_setting.ps1を読み込んだときの値と同じ」で確かめる)
		$items['windowShowStyle'].defaultText | Should -BeIn $items['windowShowStyle'].options
		$items['ytdlHttpHeader'].defaultText | Should -BeExactly 'Accept-Language:ja-JP'
		# 前後の空白は除く
		$items['ytdlBaseArgs'].defaultText | Should -Match '^--verbose .*\S$'
		# 既定値が空の項目と、言語(何も指定しなければOSの言語)は、空文字($nullではない)
		foreach ($name in 'ffmpegDecodeOption', 'ytdlOption', 'preferredLanguage') {
			($null -eq $items[$name].defaultText) | Should -BeFalse -Because $name
			$items[$name].defaultText | Should -BeExactly '' -Because $name
		}
		# 既定値のない項目(「未設定」と表示する項目)
		foreach ($name in 'downloadBaseDir', 'downloadWorkDir', 'saveBaseDir', 'myPlatformUID', 'myPlatformToken', 'myMemberSID', 'proxyUrl') {
			($null -eq $items[$name].defaultText) | Should -BeTrue -Because $name
		}
		# 既定値を返しても、未設定の判定と、薄く表示する文言は変わらない
		@($items.Values.Where({ $_.value -ne '' })).Count | Should -Be 0
		$items['loopIntervalMin'].placeholder | Should -Be $script:msg.SettingDefault
		$items['downloadBaseDir'].placeholder | Should -Be $script:msg.SettingUndefined
	}

	It '既定値の表示が、すべての項目で、system_setting.ps1を読み込んだときの値と同じであること' {
		Set-StrictMode -Version Latest
		# 別の実行空間で読み込む(このテストの変数を書き換えないため)。system_setting.ps1は、srcフォルダからの相対パスでファイルを読む
		$ps = [PowerShell]::Create()
		try {
			$null = $ps.AddScript('Param ($srcDir, $settingFile) Set-Location -LiteralPath $srcDir ; . $settingFile ; $values = @{} ; Get-Variable -Scope Script | ForEach-Object { $values[$_.Name] = $_.Value } ; $values')
			$actual = $ps.AddArgument($script:realScriptRoot).AddArgument((Join-Path $script:confDir 'system_setting.ps1')).Invoke()[0]
		} finally { $ps.Dispose() }
		$checked = 0
		foreach ($item in (Get-WebSettingSchema).items) {
			if ($null -eq $item.defaultText) {
				$item.placeholder | Should -Be $script:msg.SettingUndefined -Because ('{0}の既定値を、system_setting.ps1から読み取れるはず' -f $item.name)
				continue
			}
			$actual.ContainsKey($item.name) | Should -BeTrue -Because $item.name
			$value = $actual[$item.name]
			$expected = if ($value -is [Boolean]) { if ($value) { $script:msg.SettingTrue } else { $script:msg.SettingFalse } } else { ([String]$value).Trim() }
			$item.defaultText | Should -BeExactly $expected -Because $item.name
			$checked++
		}
		$checked | Should -BeGreaterThan 50
	}
}

Describe 'Get-WebSettingDefaultText' {
	BeforeEach { Reset-TestWebGui }

	It '<Case>: 「<Expected>」を返すこと' -ForEach @(
		@{ Case = '数値' ; Lines = @('# 説明', '$script:loopIntervalMin = 60') ; Expected = '60' }
		@{ Case = '行末にコメントのある行' ; Lines = @('$script:loopIntervalMin = 60 # 1時間') ; Expected = '60' }
		@{ Case = '引用符で囲んだ文字列(前後の空白は除く)' ; Lines = @('$script:loopIntervalMin = '' --verbose --no-mtime ''') ; Expected = '--verbose --no-mtime' }
		@{ Case = '空の文字列' ; Lines = @('$script:loopIntervalMin = ''''') ; Expected = '' }
	) {
		Set-StrictMode -Version Latest
		$text = Get-WebSettingDefaultText -Attribute '$script:loopIntervalMin' -Content $Lines
		($null -eq $text) | Should -BeFalse
		$text | Should -BeExactly $Expected
	}

	It '$trueと$falseは、「する」「しない」で返すこと' {
		Set-StrictMode -Version Latest
		Get-WebSettingDefaultText -Attribute '$script:embedSubtitle' -Content @('$script:embedSubtitle = $true') | Should -BeExactly $script:msg.SettingTrue
		Get-WebSettingDefaultText -Attribute '$script:embedSubtitle' -Content @('$script:embedSubtitle = $false') | Should -BeExactly $script:msg.SettingFalse
	}

	It '読み取れないときは、$nullを返すこと: <Case>' -ForEach @(
		@{ Case = '項目の行が無い' ; Lines = @('$script:timeoutSec = 60') }
		@{ Case = '名前の前半が同じ、別の項目の行しか無い' ; Lines = @('$script:loopIntervalMinMax = 120') }
		@{ Case = '行の先頭から書かれていない(条件の中など)' ; Lines = @('if ($IsWindows) {', '	$script:loopIntervalMin = 1800', '}') }
		@{ Case = '値が次の行に続く' ; Lines = @('$script:loopIntervalMin = @(', '	60', ')') }
		@{ Case = '項目の行が2つある' ; Lines = @('$script:loopIntervalMin = 60', '$script:loopIntervalMin = 120') }
		@{ Case = '内容が空' ; Lines = @() }
	) {
		Set-StrictMode -Version Latest
		$text = Get-WebSettingDefaultText -Attribute '$script:loopIntervalMin' -Content $Lines
		($null -eq $text) | Should -BeTrue
	}
}

#----------------------------------------------------------------------
# 設定ファイルの後ろの行に書かれている項目
#----------------------------------------------------------------------
Describe '設定ファイルの後ろの行に書かれている項目' {
	BeforeEach {
		Reset-TestWebGui
		$script:ovBase = (New-Item -ItemType Directory -Path (Join-Path $script:twRoot 'video') -Force).FullName
		$script:ovWork = (New-Item -ItemType Directory -Path (Join-Path $script:twRoot 'work') -Force).FullName
		Set-Content -LiteralPath $script:webUserSettingFile -Value @(
			'##Start Setting Generated from GUI', '$script:loopIntervalMin = 3', '##End Setting Generated from GUI'
			'$script:loopIntervalMin = 7', ('$script:downloadBaseDir = ''{0}''' -f $script:ovBase), '$script:myNote = 1', '$script:stopSchedule = @{ ''Mon'' = @(1) }'
		)
	}
	It '画面に、項目の見出しと行番号を返すこと' {
		$overrides = (Get-WebSettingSchema).overrides
		@($overrides.ForEach({ '{0}:{1}' -f $_.name, $_.line })) | Should -Be @('downloadBaseDir:5', 'loopIntervalMin:4', 'stopSchedule:7')
		$overrides.ForEach({ $_.label | Should -Not -BeNullOrEmpty })
	}
	It '後ろの行がなければ、空の一覧を返すこと(JSONでも配列のまま)' {
		Set-Content -LiteralPath $script:webUserSettingFile -Value @('##Start Setting Generated from GUI', '$script:loopIntervalMin = 3', '##End Setting Generated from GUI', '# $script:loopIntervalMin = 7')
		ConvertTo-Json (Get-WebSettingSchema) -Depth 8 -Compress | Should -Match '"overrides":\[\]'
	}
	It '初期設定の画面で、使われない値は保存せずに知らせること。変えていなければ保存できること' {
		$before = Get-Content -LiteralPath $script:webUserSettingFile -Raw
		$result = Set-WebWizardFolder -BaseDir $script:twRoot -WorkDir $script:ovWork
		$result.saved | Should -BeFalse
		$result.error | Should -Match '5行目'
		Get-Content -LiteralPath $script:webUserSettingFile -Raw | Should -Be $before
		$script:downloadBaseDir = $script:ovBase
		Mock Update-WebSetting { }
		(Set-WebWizardFolder -BaseDir $script:ovBase -WorkDir $script:ovWork).saved | Should -BeTrue
	}
}

#----------------------------------------------------------------------
# 設定の保存と、読み込み直し
#----------------------------------------------------------------------
Describe 'Save-WebUserSetting' {
	BeforeAll {
		# 画面が、開いた設定を何も変えずに送ってくる内容
		function script:Get-TestSettingPost {
			$schema = Get-WebSettingSchema
			$values = @{} ; $schema.items.ForEach({ $values[$_.name] = $_.value })
			$schedule = @{} ; foreach ($day in $schema.days) { $schedule[$day] = @($schema.schedule[$day]) }
			return @{ values = $values ; schedule = $schedule }
		}
	}
	BeforeEach {
		Reset-TestWebGui
		# 手で書き換えたuser_setting.ps1(OSで分岐する1行の式、自動生成の区間の外の行)
		$script:svOriginal = @(
			'# 先頭のコメント'
			'$script:myNote = ''区間の外の行'''
			'##Start Setting Generated from GUI'
			'$script:downloadBaseDir = switch ($true) { $IsWindows { ''D:\TVer'' } default { ''/Volumes/TVer'' } }'
			'$script:downloadWorkDir = $(if ($IsMacOS) { ''/tmp/mac'' } else { ''/tmp/linux'' })'
			'$script:saveBaseDir = ''/Volumes/Save1;/Volumes/Save2'''
			'$script:loopIntervalMin = 120'
			'$script:myPlatformUID = ''abcdefgh'''
			'$script:enableMultithread = $false'
			'$script:updateChannel = ''beta'''
			'$script:stopSchedule = @{'
			'	''Mon'' = @(1, 2)'
			'	''Tue'' = @()'
			'	''Wed'' = @()'
			'	''Thu'' = @()'
			'	''Fri'' = @()'
			'	''Sat'' = @()'
			'	''Sun'' = @(23)'
			'}'
			'##End Setting Generated from GUI'
			'$script:afterNote = 1'
		)
		$script:svOriginal.ForEach({ "{0}`n" -f $_ }) | Out-File -LiteralPath $script:webUserSettingFile -Encoding UTF8 -NoNewline
	}

	It '設定画面を開いて、何も変えずに保存しても、TVerRecの実行時に有効になる値が変わらないこと' {
		Set-StrictMode -Version Latest
		$names = @('downloadBaseDir', 'downloadWorkDir', 'saveBaseDir', 'loopIntervalMin', 'myPlatformUID', 'enableMultithread', 'updateChannel', 'stopSchedule', 'myNote', 'afterNote')
		$before = Get-TestEffectiveSetting -Path $script:webUserSettingFile -Name $names
		$post = Get-TestSettingPost
		Save-WebUserSetting -Values $post.values -Schedule $post.schedule | Should -Be ''
		$after = Get-TestEffectiveSetting -Path $script:webUserSettingFile -Name $names
		foreach ($name in $names) { ($after[$name] | ConvertTo-Json -Compress) | Should -Be ($before[$name] | ConvertTo-Json -Compress) -Because $name }
		# 自動生成の区間の外の行も、区間の中の行(手で書いた式を含む)も、そのまま残る
		$saved = @(Get-Content -LiteralPath $script:webUserSettingFile -Encoding UTF8)
		$saved[0..1] | Should -Be $script:svOriginal[0..1]
		$saved[-1] | Should -Be '$script:afterNote = 1'
		@($saved | Sort-Object) | Should -Be @($script:svOriginal | Sort-Object)
		# 2回目の保存では、内容が1バイトも変わらない
		$firstBytes = [System.IO.File]::ReadAllBytes($script:webUserSettingFile)
		$post = Get-TestSettingPost
		Save-WebUserSetting -Values $post.values -Schedule $post.schedule | Should -Be ''
		[Convert]::ToBase64String([System.IO.File]::ReadAllBytes($script:webUserSettingFile)) | Should -Be ([Convert]::ToBase64String($firstBytes))
	}

	It '変えた項目だけが変わり、ほかの行は変わらないこと' {
		Set-StrictMode -Version Latest
		$post = Get-TestSettingPost
		Save-WebUserSetting -Values $post.values -Schedule $post.schedule | Should -Be ''
		$before = @(Get-Content -LiteralPath $script:webUserSettingFile -Encoding UTF8)
		$post = Get-TestSettingPost
		$post.values['loopIntervalMin'] = '60'
		$post.values['enableMultithread'] = $script:msg.SettingTrue
		$post.values['updateChannel'] = ''
		$post.schedule['Tue'] = @(5)
		Save-WebUserSetting -Values $post.values -Schedule $post.schedule | Should -Be ''
		$after = @(Get-Content -LiteralPath $script:webUserSettingFile -Encoding UTF8)
		$changed = @(Compare-Object -ReferenceObject $before -DifferenceObject $after | ForEach-Object { '{0} {1}' -f $_.SideIndicator, $_.InputObject.Trim() } | Sort-Object)
		$changed | Should -Be @(
			'<= ''Tue'' = @()'
			'<= $script:enableMultithread = $false'
			'<= $script:loopIntervalMin = 120'
			'<= $script:updateChannel = ''beta'''
			'=> ''Tue'' = @(5)'
			'=> $script:enableMultithread = $true'
			'=> $script:loopIntervalMin = 60'
		)
	}

	It '秒で書かれた以前のループ処理の間隔を、分で表示し、保存したら分の設定に書き換えること' {
		Set-StrictMode -Version Latest
		$original = @($script:svOriginal.ForEach({ $_ -replace '^\$script:loopIntervalMin = 120$', '$script:loopCycle = 7200' }) + 'if ($false) { $script:loopCycle = 600 }')
		$original.ForEach({ "{0}`n" -f $_ }) | Out-File -LiteralPath $script:webUserSettingFile -Encoding UTF8 -NoNewline
		$post = Get-TestSettingPost
		$post.values['loopIntervalMin'] | Should -Be '120'
		Get-Content -LiteralPath $script:webUserSettingFile -Encoding UTF8 | Should -Be $original -Because '画面を開いただけでは、ファイルを変えない'
		try {
			Update-WebSetting
			$script:loopIntervalMin | Should -Be 120
			$post.values['loopIntervalMin'] = '30'
			Save-WebUserSetting -Values $post.values -Schedule $post.schedule | Should -Be ''
			$saved = @(Get-Content -LiteralPath $script:webUserSettingFile -Encoding UTF8)
			$saved | Should -Contain '$script:loopIntervalMin = 30'
			$saved[-1] | Should -Be 'if ($false) { $script:loopIntervalMin = 10 }'
			@($saved -match 'loopCycle') | Should -BeNullOrEmpty
			Update-WebSetting
			$script:loopIntervalMin | Should -Be 30
		} finally { $script:msg = $script:langFile.'ja-JP' ; $script:uiCulture = 'ja-JP' ; $script:preferredLanguage = '' }
	}

	It '廃止した設定(GUIの更新間隔)の行は、保存したときに、自動生成の区間から消えること' {
		Set-StrictMode -Version Latest
		$original = @($script:svOriginal.ForEach({ if ($_ -eq '$script:updateChannel = ''beta''') { '$script:guiRefreshIntervalMs = 100' } ; $_ }))
		$original.ForEach({ "{0}`n" -f $_ }) | Out-File -LiteralPath $script:webUserSettingFile -Encoding UTF8 -NoNewline
		$post = Get-TestSettingPost
		Save-WebUserSetting -Values $post.values -Schedule $post.schedule | Should -Be ''
		$saved = @(Get-Content -LiteralPath $script:webUserSettingFile -Encoding UTF8)
		@($saved | Sort-Object) | Should -Be @($script:svOriginal | Sort-Object)
	}

	It '設定ファイルが無ければ、新しく作ること(最初の設定)' {
		Set-StrictMode -Version Latest
		Remove-Item -LiteralPath $script:webUserSettingFile
		Save-WebUserSetting -Values @{ downloadBaseDir = '/Volumes/TVer' ; downloadWorkDir = '/tmp/work' ; loopIntervalMin = '' } -Schedule $null | Should -Be ''
		$saved = @(Get-Content -LiteralPath $script:webUserSettingFile -Encoding UTF8)
		$saved[0] | Should -Be '##Start Setting Generated from GUI'
		$saved[-1] | Should -Be '##End Setting Generated from GUI'
		$saved | Should -Contain '$script:downloadBaseDir = ''/Volumes/TVer'''
		@($saved -match 'loopIntervalMin').Count | Should -Be 0 -Because '未設定の項目は書き出さない'
		$effective = Get-TestEffectiveSetting -Path $script:webUserSettingFile -Name @('downloadBaseDir', 'downloadWorkDir', 'stopSchedule')
		$effective['downloadBaseDir'] | Should -Be '/Volumes/TVer'
		$effective['downloadWorkDir'] | Should -Be '/tmp/work'
		$effective['stopSchedule'].Keys.Count | Should -Be 7
	}

	It '知らない項目は書き出さず、動作停止スケジュールは0～23だけを、小さい順に重複なく書き出すこと' {
		Set-StrictMode -Version Latest
		Remove-Item -LiteralPath $script:webUserSettingFile
		Save-WebUserSetting -Values @{ downloadBaseDir = '/a' ; evil = 'Remove-Item /' ; '$script:x = 1 ; $script:y' = '2' } -Schedule @{ Mon = @(5, 1, 5, 24, -1, '3') ; Xxx = @(1) } | Should -Be ''
		$text = Get-Content -LiteralPath $script:webUserSettingFile -Raw -Encoding UTF8
		$text | Should -Not -Match 'evil|Remove-Item|Xxx|script:x'
		(Get-TestEffectiveSetting -Path $script:webUserSettingFile -Name @('stopSchedule'))['stopSchedule']['Mon'] | Should -Be @(1, 3, 5)
	}

	It '改行を含む値と、項目の一覧でない内容は、保存しないこと' {
		Set-StrictMode -Version Latest
		$before = [System.IO.File]::ReadAllBytes($script:webUserSettingFile)
		Save-WebUserSetting -Values @{ downloadBaseDir = "/a`n`$script:x = 1" } -Schedule $null | Should -Be 'downloadBaseDir'
		Save-WebUserSetting -Values 'text' -Schedule $null | Should -Not -BeNullOrEmpty
		Save-WebUserSetting -Values $null -Schedule $null | Should -Not -BeNullOrEmpty
		[Convert]::ToBase64String([System.IO.File]::ReadAllBytes($script:webUserSettingFile)) | Should -Be ([Convert]::ToBase64String($before))
	}

	It '保存する内容がスクリプトとして正しくないとき(区間の外に文法の誤りがあるとき)は、保存せずに、理由と行を返すこと' {
		Set-StrictMode -Version Latest
		Add-Content -LiteralPath $script:webUserSettingFile -Value '$script:broken = @{'
		$before = [System.IO.File]::ReadAllBytes($script:webUserSettingFile)
		$post = Get-TestSettingPost
		$post.values['loopIntervalMin'] = '60'
		$reason = Save-WebUserSetting -Values $post.values -Schedule $post.schedule
		$reason | Should -Match '\(line \d+\)$'
		[Convert]::ToBase64String([System.IO.File]::ReadAllBytes($script:webUserSettingFile)) | Should -Be ([Convert]::ToBase64String($before))
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/settings' -Body $post
		$response.Status | Should -Be 400
		$response.Data.error | Should -BeLike ($script:msg.WebSettingNotSaved -f '*')
	}

	It '画面からの保存の要求で、設定を読み込み直し、言語の切り替えと、既定値に戻した項目を、再起動なしで反映すること' {
		Set-StrictMode -Version Latest
		Update-WebSetting
		$script:loopIntervalMin | Should -Be 120
		$script:webLanguage | Should -Be 'ja-JP'
		$post = Get-TestSettingPost
		$post.values['preferredLanguage'] = 'English'
		$post.values['loopIntervalMin'] = ''
		$post.values['saveBaseDir'] = ''
		(Invoke-TestWebApi -Method 'POST' -Path '/api/settings' -Body $post).Status | Should -Be 200
		$script:webLanguage | Should -Be 'en-US'
		$script:msg.btnExit | Should -Be $script:langFile.'en-US'.btnExit
		$script:loopIntervalMin | Should -Be 60 -Because '画面で空にした項目は、system_setting.ps1の既定値に戻る'
		$script:saveBaseDir | Should -Be ''
		$script:myNote | Should -Be '区間の外の行'
		(Invoke-TestWebApi -Path '/api/init').Data.lang | Should -Be 'en-US'
		Get-Location | Select-Object -ExpandProperty Path | Should -Not -Be $script:twRoot
	}

	It '保存した設定の読み込みで例外になったら、その内容を返すこと' {
		Set-StrictMode -Version Latest
		Add-Content -LiteralPath $script:webUserSettingFile -Value 'throw "読み込みのエラー"'
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/settings' -Body (Get-TestSettingPost)
		$response.Status | Should -Be 500
		$response.Data.error | Should -BeLike '*読み込みのエラー*'
	}
}

#----------------------------------------------------------------------
# キーワード・ダウンロード対象外・ダウンロードリストのファイル
#----------------------------------------------------------------------
Describe 'Get-WebFileContent / Save-WebFileContent' {
	BeforeEach {
		Reset-TestWebGui
		[System.IO.File]::WriteAllText($script:keywordFileSamplePath, "#見本`nseries/sample`n")
	}

	It 'ファイルがまだ無ければ、見本の内容を返し、保存すると、その内容でファイルを作ること(改行はLF、BOMなし)' {
		Set-StrictMode -Version Latest
		$content = Get-WebFileContent -Name 'btnKeywordOpen'
		$content.exists | Should -BeFalse
		$content.editable | Should -BeTrue
		$content.text | Should -Be "#見本`nseries/sample`n"
		$content.stamp | Should -Be ''
		$content.path | Should -Be $script:keywordFilePath
		Save-WebFileContent -Name 'btnKeywordOpen' -Text "series/a`r`nseries/b`n" -Stamp $content.stamp | Should -Be 'saved'
		[Convert]::ToBase64String([System.IO.File]::ReadAllBytes($script:keywordFilePath)) | Should -Be ([Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes("series/a`nseries/b`n")))
		(Get-WebFileContent -Name 'btnKeywordOpen').exists | Should -BeTrue
	}

	It '見本も無ければ、空の内容を返すこと' {
		Set-StrictMode -Version Latest
		$content = Get-WebFileContent -Name 'btnIgnoreOpen'
		$content.exists | Should -BeFalse
		$content.text | Should -Be ''
	}

	It '何も変えずに保存しても、ファイルが1バイトも変わらないこと(<Case>)' -ForEach @(
		@{ Case = 'LF・BOMなし' ; Bytes = [Byte[]](0x23, 0xE3, 0x81, 0x82, 0x0A, 0x61, 0x0A) }
		@{ Case = 'CRLF・BOMなし' ; Bytes = [Byte[]](0x23, 0xE3, 0x81, 0x82, 0x0D, 0x0A, 0x61, 0x0D, 0x0A) }
		@{ Case = 'CRLF・BOMあり' ; Bytes = [Byte[]](0xEF, 0xBB, 0xBF, 0x23, 0xE3, 0x81, 0x82, 0x0D, 0x0A, 0x61, 0x0D, 0x0A) }
		@{ Case = '最後に改行なし' ; Bytes = [Byte[]](0x61, 0x0A, 0x62) }
	) {
		Set-StrictMode -Version Latest
		[System.IO.File]::WriteAllBytes($script:keywordFilePath, $Bytes)
		$content = Get-WebFileContent -Name 'btnKeywordOpen'
		# ブラウザーの入力欄は、改行をLFにして返す
		Save-WebFileContent -Name 'btnKeywordOpen' -Text $content.text.Replace("`r`n", "`n") -Stamp $content.stamp | Should -Be 'saved'
		[Convert]::ToBase64String([System.IO.File]::ReadAllBytes($script:keywordFilePath)) | Should -Be ([Convert]::ToBase64String($Bytes))
	}

	It '画面で開いたあとに、ファイルが書き換えられていたら、保存しないこと' {
		Set-StrictMode -Version Latest
		[System.IO.File]::WriteAllText($script:ignoreFilePath, "a`n")
		$content = Get-WebFileContent -Name 'btnIgnoreOpen'
		[System.IO.File]::WriteAllText($script:ignoreFilePath, "a`n処理が書き足した行`n")
		(Get-Item -LiteralPath $script:ignoreFilePath).LastWriteTimeUtc = [DateTime]::UtcNow.AddSeconds(5)
		Save-WebFileContent -Name 'btnIgnoreOpen' -Text "画面で編集した内容`n" -Stamp $content.stamp | Should -Be 'changed'
		[System.IO.File]::ReadAllText($script:ignoreFilePath) | Should -Be "a`n処理が書き足した行`n"
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/file' -Body @{ name = 'btnIgnoreOpen' ; text = 'x' ; stamp = $content.stamp }
		$response.Status | Should -Be 409
		$response.Data.error | Should -Be $script:msg.WebFileChanged
		# 開いたあとに作られたファイル(開いたときは無かった)にも、上書きしない
		Save-WebFileContent -Name 'btnIgnoreOpen' -Text 'x' -Stamp '' | Should -Be 'changed'
	}

	It '知らない名前のファイルは、読み書きできないこと' {
		Set-StrictMode -Version Latest
		Get-WebFileContent -Name '../user_setting.ps1' | Should -BeNullOrEmpty
		Get-WebFileContent -Name 'BTNKEYWORDOPEN' | Should -BeNullOrEmpty
		Save-WebFileContent -Name $script:webUserSettingFile -Text 'x' | Should -Be 'unknown'
		(Invoke-TestWebApi -Path '/api/file' -Query @{ name = 'user_setting.ps1' }).Status | Should -Be 400
		(Invoke-TestWebApi -Method 'POST' -Path '/api/file' -Body @{ name = 'list.csv' ; text = 'x' ; stamp = '' }).Status | Should -Be 400
	}

	It 'ファイルの種類(文字のファイル・表・設定のスクリプト)を返すこと' {
		Set-StrictMode -Version Latest
		(Get-WebFileContent -Name 'btnKeywordOpen').kind | Should -Be 'text'
		(Get-WebFileContent -Name 'btnIgnoreOpen').kind | Should -Be 'text'
		(Get-WebFileContent -Name 'btnListOpen').kind | Should -Be 'table'
		(Get-WebFileContent -Name 'btnHistoryOpen').kind | Should -Be 'table'
		(Get-WebFileContent -Name 'btnUserSettingOpen').kind | Should -Be 'script'
	}

	It '目印は、更新日時が同じでも、書き足されて大きさが変われば、変わること' {
		Set-StrictMode -Version Latest
		[System.IO.File]::WriteAllText($script:listFilePath, "episodeID`n")
		$time = (Get-Item -LiteralPath $script:listFilePath).LastWriteTimeUtc
		$before = Get-WebFileStamp -Path $script:listFilePath
		$before | Should -Match '^\d+-\d+$'
		[System.IO.File]::AppendAllText($script:listFilePath, "a`n")
		(Get-Item -LiteralPath $script:listFilePath).LastWriteTimeUtc = $time
		Get-WebFileStamp -Path $script:listFilePath | Should -Not -Be $before
	}

	It 'ほかの処理がファイルを開いたままで読めないときは、エラーで止まらず、あとで開き直すよう伝えること' {
		Set-StrictMode -Version Latest
		[System.IO.File]::WriteAllText($script:histFilePath, "videoPage`n")
		$other = [System.IO.File]::Open($script:histFilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
		try { $response = Invoke-TestWebApi -Path '/api/file' -Query @{ name = 'btnHistoryOpen' } }
		finally { $other.Dispose() }
		$response.Status | Should -Be 503
		$response.Data.error | Should -Be $script:msg.WebFileBusy
		(Invoke-TestWebApi -Path '/api/file' -Query @{ name = 'btnHistoryOpen' }).Status | Should -Be 200
	}
}

#----------------------------------------------------------------------
# ダウンロードリスト・ダウンロード履歴(表で開くファイル)
#----------------------------------------------------------------------
Describe 'ダウンロードリストとダウンロード履歴のファイル' {
	BeforeEach {
		Reset-TestWebGui
		$script:tlHeader = 'episodeID,episodePageURL,episodeName'
		$script:tlText = "$($script:tlHeader)`r`n" + '"ep1","https://tver.jp/episodes/ep1","第1話 ""春"""' + "`r`n" + '"#ep2","https://tver.jp/episodes/ep2","2行の' + "`n" + '名前"' + "`n"
		function script:Get-TestFileBase64 { Param ([String]$Path) return [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($Path)) }
		function script:ConvertTo-TestBase64 { Param ([String]$Text, [Switch]$Bom) return [Convert]::ToBase64String(@(if ($Bom) { [Byte[]](0xEF, 0xBB, 0xBF) }) + [System.Text.Encoding]::UTF8.GetBytes($Text)) }
	}

	It 'ダウンロードリストは、ファイルの文字をそのまま(改行の種類も変えずに)返し、編集できること' {
		Set-StrictMode -Version Latest
		[System.IO.File]::WriteAllText($script:listFilePath, $script:tlText, [System.Text.UTF8Encoding]::new($true))
		$content = (Invoke-TestWebApi -Path '/api/file' -Query @{ name = 'btnListOpen' }).Data
		$content.kind | Should -Be 'table'
		$content.exists | Should -BeTrue
		$content.editable | Should -BeTrue
		$content.text | Should -BeExactly $script:tlText
		$content.stamp | Should -Be (Get-WebFileStamp -Path $script:listFilePath)
	}

	It 'ダウンロードリストがまだ無ければ、空で、編集できないものとして返し、保存でファイルを作らないこと' {
		Set-StrictMode -Version Latest
		$content = Get-WebFileContent -Name 'btnListOpen'
		$content.exists | Should -BeFalse
		$content.editable | Should -BeFalse
		$content.text | Should -Be ''
		Save-WebFileContent -Name 'btnListOpen' -Text "$($script:tlHeader)`n" -Stamp '' | Should -Be 'unknown'
		Test-Path -LiteralPath $script:listFilePath | Should -BeFalse
	}

	It 'ダウンロードリストを保存すると、受け取った文字のとおりに(<Case>)書き、前の内容を.bakに残し、ロックを外すこと' -ForEach @(
		@{ Case = 'BOMあり' ; Bom = $true }
		@{ Case = 'BOMなし' ; Bom = $false }
	) {
		Set-StrictMode -Version Latest
		[System.IO.File]::WriteAllText($script:listFilePath, $script:tlText, [System.Text.UTF8Encoding]::new($Bom))
		$content = Get-WebFileContent -Name 'btnListOpen'
		# 1行目のデータを消し、2行目はそのまま
		$newText = "$($script:tlHeader)`r`n" + '"#ep2","https://tver.jp/episodes/ep2","2行の' + "`n" + '名前"' + "`n"
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/file' -Body @{ name = 'btnListOpen' ; text = $newText ; stamp = $content.stamp }
		$response.Status | Should -Be 200
		Get-TestFileBase64 $script:listFilePath | Should -Be (ConvertTo-TestBase64 $newText -Bom:$Bom)
		Get-TestFileBase64 ('{0}.bak' -f $script:listFilePath) | Should -Be (ConvertTo-TestBase64 $script:tlText -Bom:$Bom)
		@(Get-ChildItem -LiteralPath (Split-Path $script:listFilePath -Parent) -Filter '*.tmp').Count | Should -Be 0
		# ロックが外れていれば、ほかの処理がロックを取れる
		$other = [System.IO.File]::Open($script:listLockFilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
		$other.Dispose()
	}

	It '画面で開いたあとに、リストへ書き足されていたら、保存しないこと' {
		Set-StrictMode -Version Latest
		[System.IO.File]::WriteAllText($script:listFilePath, $script:tlText)
		$content = Get-WebFileContent -Name 'btnListOpen'
		[System.IO.File]::AppendAllText($script:listFilePath, '"ep3","https://tver.jp/episodes/ep3","リスト作成が足した行"' + "`n")
		$expected = Get-TestFileBase64 $script:listFilePath
		Save-WebFileContent -Name 'btnListOpen' -Text "$($script:tlHeader)`r`n" -Stamp $content.stamp | Should -Be 'changed'
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/file' -Body @{ name = 'btnListOpen' ; text = "$($script:tlHeader)`r`n" ; stamp = $content.stamp }
		$response.Status | Should -Be 409
		$response.Data.error | Should -Be $script:msg.WebFileChanged
		$response.Data.reason | Should -Be 'changed'
		Get-TestFileBase64 $script:listFilePath | Should -Be $expected
		Test-Path -LiteralPath ('{0}.bak' -f $script:listFilePath) | Should -BeFalse
	}

	It '見出しの行が変わっている内容は、保存しないこと(<Case>)' -ForEach @(
		@{ Case = '見出しが無い' ; Text = '"ep1","https://tver.jp/episodes/ep1","x"' + "`n" }
		@{ Case = '列の名前が違う' ; Text = "episodeID,episodeName`n" }
		@{ Case = '空' ; Text = '' }
	) {
		Set-StrictMode -Version Latest
		[System.IO.File]::WriteAllText($script:listFilePath, $script:tlText)
		$expected = Get-TestFileBase64 $script:listFilePath
		$content = Get-WebFileContent -Name 'btnListOpen'
		Save-WebFileContent -Name 'btnListOpen' -Text $Text -Stamp $content.stamp | Should -Be 'invalid'
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/file' -Body @{ name = 'btnListOpen' ; text = $Text ; stamp = $content.stamp }
		$response.Status | Should -Be 400
		$response.Data.error | Should -Be $script:msg.WebTableInvalid
		Get-TestFileBase64 $script:listFilePath | Should -Be $expected
	}

	It 'リスト作成などがロックを持っている間は、少し待ってから、保存せずに「使用中」と返すこと' {
		Set-StrictMode -Version Latest
		[System.IO.File]::WriteAllText($script:listFilePath, $script:tlText)
		$expected = Get-TestFileBase64 $script:listFilePath
		$content = Get-WebFileContent -Name 'btnListOpen'
		$other = [System.IO.File]::Open($script:listLockFilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
		try { $result = Save-WebFileContent -Name 'btnListOpen' -Text "$($script:tlHeader)`r`n" -Stamp $content.stamp -LockTimeoutSeconds 1 }
		finally { $other.Dispose() }
		$result | Should -Be 'busy'
		Get-TestFileBase64 $script:listFilePath | Should -Be $expected
		# ロックが空けば、保存できる
		Save-WebFileContent -Name 'btnListOpen' -Text "$($script:tlHeader)`r`n" -Stamp $content.stamp -LockTimeoutSeconds 1 | Should -Be 'saved'
	}

	It '「使用中」のときは、画面に、少し待ってからもう一度保存するよう伝えること' {
		Set-StrictMode -Version Latest
		Mock Save-WebFileContent { return 'busy' }
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/file' -Body @{ name = 'btnListOpen' ; text = 'x' ; stamp = '1-1' }
		$response.Status | Should -Be 409
		$response.Data.error | Should -Be $script:msg.WebFileBusy
		$response.Data.reason | Should -Be 'busy'
	}

	It 'ダウンロード履歴は、見るだけで、保存できないこと' {
		Set-StrictMode -Version Latest
		$text = '"videoPage","title"' + "`n" + '"https://tver.jp/episodes/ep1","題名"' + "`n"
		[System.IO.File]::WriteAllText($script:histFilePath, $text)
		$content = Get-WebFileContent -Name 'btnHistoryOpen'
		$content.path | Should -Be $script:histFilePath
		$content.editable | Should -BeFalse
		$content.text | Should -BeExactly $text
		Save-WebFileContent -Name 'btnHistoryOpen' -Text '"videoPage","title"' -Stamp $content.stamp | Should -Be 'unknown'
		(Invoke-TestWebApi -Method 'POST' -Path '/api/file' -Body @{ name = 'btnHistoryOpen' ; text = '"videoPage","title"' ; stamp = $content.stamp }).Status | Should -Be 400
		[System.IO.File]::ReadAllText($script:histFilePath) | Should -BeExactly $text
	}

	It '大きなリストも保存できるよう、受け取る要求の大きさの上限が32MB以上であること' {
		Set-StrictMode -Version Latest
		$parameter = (Get-Command ConvertTo-WebRequest).ScriptBlock.Ast.Body.ParamBlock.Parameters.Where({ $_.Name.VariablePath.UserPath -eq 'MaxBodyBytes' })[0]
		[Int64]$parameter.DefaultValue.SafeGetValue() | Should -BeGreaterOrEqual 32MB
	}
}

#----------------------------------------------------------------------
# ダウンロードリストの番組を、ダウンロード履歴に移す
#----------------------------------------------------------------------
Describe 'ダウンロードリストの番組を履歴に移す' {
	BeforeEach {
		Reset-TestWebGui
		Mock Start-Sleep {}
		$script:tmHeader = '"episodeID","episodePageURL","episodeName"'
		$script:tmRow1 = '"ep1","https://tver.jp/episodes/ep1","第1話 ""春"""'
		$script:tmRow2 = '"#ep2","https://tver.jp/episodes/ep2","2行の' + "`n" + '名前"'
		$script:tmList = (@($script:tmHeader, $script:tmRow1, $script:tmRow2) -join "`n") + "`n"
		$script:tmRest = (@($script:tmHeader, $script:tmRow1) -join "`n") + "`n"
		$script:tmMoved = (@($script:tmHeader, $script:tmRow2) -join "`n") + "`n"
		[System.IO.File]::WriteAllText($script:listFilePath, $script:tmList)
		Copy-Item -LiteralPath (Join-Path $script:repoRoot 'resources/sample/history.sample.csv') -Destination $script:histFilePath
		$script:tmStamp = Get-WebFileStamp -Path $script:listFilePath
		function script:Open-TestLock { Param ([String]$Path) return [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None) }
	}

	It '選んだ番組を履歴に追記してから、リストから消し、両方のロックを外すこと' {
		Set-StrictMode -Version Latest
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/file' -Body @{ name = 'btnListOpen' ; text = $script:tmRest ; stamp = $script:tmStamp ; moved = $script:tmMoved }
		$response.Status | Should -Be 200
		[System.IO.File]::ReadAllText($script:listFilePath) | Should -BeExactly $script:tmRest
		$rows = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8)
		$rows.Count | Should -Be 1
		$rows[0].videoPage | Should -Be 'https://tver.jp/episodes/ep2'
		$rows[0].title | Should -Be "2行の`n名前"
		$rows[0].videoPath | Should -Be '-- IGNORED --'
		(Open-TestLock $script:listLockFilePath).Dispose()
		(Open-TestLock $script:histLockFilePath).Dispose()
	}

	It '履歴に書き込めなければ、リストを変えずに、失敗を伝えること' {
		Set-StrictMode -Version Latest
		Mock Add-CsvRecordWithRetry { throw 'disk full' }
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/file' -Body @{ name = 'btnListOpen' ; text = $script:tmRest ; stamp = $script:tmStamp ; moved = $script:tmMoved }
		$response.Status | Should -Be 500
		$response.Data.error | Should -Be $script:msg.WebTableMoveFailed
		[System.IO.File]::ReadAllText($script:listFilePath) | Should -BeExactly $script:tmList
		(Open-TestLock $script:listLockFilePath).Dispose()
		(Open-TestLock $script:histLockFilePath).Dispose()
	}

	It 'ほかの処理が履歴のロックを持っている間は、リストも履歴も変えずに「使用中」と返し、リストのロックを外すこと' {
		Set-StrictMode -Version Latest
		$before = [System.IO.File]::ReadAllText($script:histFilePath)
		$other = Open-TestLock $script:histLockFilePath
		try { $result = Save-WebFileContent -Name 'btnListOpen' -Text $script:tmRest -Stamp $script:tmStamp -MovedText $script:tmMoved -LockTimeoutSeconds 0 }
		finally { $other.Dispose() }
		$result | Should -Be 'busy'
		[System.IO.File]::ReadAllText($script:listFilePath) | Should -BeExactly $script:tmList
		[System.IO.File]::ReadAllText($script:histFilePath) | Should -BeExactly $before
		(Open-TestLock $script:listLockFilePath).Dispose()
	}

	It '画面で開いたあとにリストが書き換えられていたら、履歴に追記しないこと' {
		Set-StrictMode -Version Latest
		[System.IO.File]::AppendAllText($script:listFilePath, '"ep3","https://tver.jp/episodes/ep3","足した行"' + "`n")
		Save-WebFileContent -Name 'btnListOpen' -Text $script:tmRest -Stamp $script:tmStamp -MovedText $script:tmMoved | Should -Be 'changed'
		@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 0
	}

	It 'エピソードIDを読み取れない行があれば、リストも履歴も変えないこと(<Id>)' -ForEach @(@{ Id = '' } ; @{ Id = '#' } ; @{ Id = 'ep 2' }) {
		Set-StrictMode -Version Latest
		$moved = $script:tmMoved + ('"{0}","","x"' -f $Id) + "`n"
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/file' -Body @{ name = 'btnListOpen' ; text = $script:tmRest ; stamp = $script:tmStamp ; moved = $moved }
		$response.Status | Should -Be 400
		$response.Data.error | Should -Be $script:msg.WebTableMoveInvalid
		[System.IO.File]::ReadAllText($script:listFilePath) | Should -BeExactly $script:tmList
		@(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Count | Should -Be 0
	}

	It '移す番組がない保存では、履歴のロックを待たないこと' {
		Set-StrictMode -Version Latest
		$other = Open-TestLock $script:histLockFilePath
		try { Save-WebFileContent -Name 'btnListOpen' -Text $script:tmRest -Stamp $script:tmStamp -LockTimeoutSeconds 0 | Should -Be 'saved' }
		finally { $other.Dispose() }
	}

	It 'リスト以外のファイルでは、履歴に移せないこと' {
		Set-StrictMode -Version Latest
		[System.IO.File]::WriteAllText($script:ignoreFilePath, "a`n")
		Save-WebFileContent -Name 'btnIgnoreOpen' -Text "b`n" -Stamp (Get-WebFileStamp -Path $script:ignoreFilePath) -MovedText $script:tmMoved | Should -Be 'unknown'
		[System.IO.File]::ReadAllText($script:ignoreFilePath) | Should -BeExactly "a`n"
	}
}

#----------------------------------------------------------------------
# ユーザー設定ファイル(画面で直接編集する)
#----------------------------------------------------------------------
Describe 'ユーザー設定ファイルを画面で編集する' {
	BeforeEach {
		Reset-TestWebGui
		$script:tsText = "# 設定`r`n`$script:parallelDownloadFileNum = 3`r`n"
	}

	It 'ユーザー設定ファイルがまだ無ければ、編集できないものとして返し、保存でファイルを作らないこと' {
		Set-StrictMode -Version Latest
		$content = Get-WebFileContent -Name 'btnUserSettingOpen'
		$content.path | Should -Be $script:webUserSettingFile
		$content.exists | Should -BeFalse
		$content.editable | Should -BeFalse
		Save-WebFileContent -Name 'btnUserSettingOpen' -Text '$script:parallelDownloadFileNum = 3' -Stamp '' | Should -Be 'unknown'
		Test-Path -LiteralPath $script:webUserSettingFile | Should -BeFalse
	}

	It '保存すると、改行とBOMを元のファイルに合わせて書き、設定を読み込み直すこと' {
		Set-StrictMode -Version Latest
		[System.IO.File]::WriteAllText($script:webUserSettingFile, $script:tsText, [System.Text.UTF8Encoding]::new($true))
		$content = (Invoke-TestWebApi -Path '/api/file' -Query @{ name = 'btnUserSettingOpen' }).Data
		$content.kind | Should -Be 'script'
		$content.editable | Should -BeTrue
		# ブラウザーの入力欄は、改行をLFにして返す
		$newText = "# 設定`n`$script:parallelDownloadFileNum = 7`n"
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/file' -Body @{ name = 'btnUserSettingOpen' ; text = $newText ; stamp = $content.stamp }
		$response.Status | Should -Be 200
		$expected = [Byte[]](0xEF, 0xBB, 0xBF) + [System.Text.Encoding]::UTF8.GetBytes($newText.Replace("`n", "`r`n"))
		[Convert]::ToBase64String([System.IO.File]::ReadAllBytes($script:webUserSettingFile)) | Should -Be ([Convert]::ToBase64String($expected))
		$script:parallelDownloadFileNum | Should -Be 7
	}

	It 'PowerShellとして読めない内容は、保存せず、何行目がおかしいかを伝えること' {
		Set-StrictMode -Version Latest
		[System.IO.File]::WriteAllText($script:webUserSettingFile, $script:tsText)
		$content = Get-WebFileContent -Name 'btnUserSettingOpen'
		$broken = "# 設定`n`$script:parallelDownloadFileNum = 3`n`$script:x = 'とじていない`n"
		Get-WebScriptSyntaxError -Text $script:tsText | Should -Be ''
		Get-WebScriptSyntaxError -Text $broken | Should -Match ('^' + [RegEx]::Escape(($script:msg.WebScriptErrorLine -f 3, '')) + '.+')
		Save-WebFileContent -Name 'btnUserSettingOpen' -Text $broken -Stamp $content.stamp | Should -Be 'syntax'
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/file' -Body @{ name = 'btnUserSettingOpen' ; text = $broken ; stamp = $content.stamp }
		$response.Status | Should -Be 400
		$response.Data.error | Should -Be ($script:msg.WebScriptInvalid -f (Get-WebScriptSyntaxError -Text $broken))
		$response.Data.reason | Should -Be 'syntax'
		[System.IO.File]::ReadAllText($script:webUserSettingFile) | Should -BeExactly $script:tsText
	}

	It '画面で開いたあとに、設定画面などで書き換えられていたら、保存しないこと' {
		Set-StrictMode -Version Latest
		[System.IO.File]::WriteAllText($script:webUserSettingFile, $script:tsText)
		$content = Get-WebFileContent -Name 'btnUserSettingOpen'
		[System.IO.File]::AppendAllText($script:webUserSettingFile, "`$script:rateLimit = 5`n")
		Save-WebFileContent -Name 'btnUserSettingOpen' -Text '# x' -Stamp $content.stamp | Should -Be 'changed'
	}
}

#----------------------------------------------------------------------
# キーワードを画面で選ぶ
#----------------------------------------------------------------------
Describe 'キーワードを選ぶ画面の要求' {
	BeforeEach {
		Reset-TestWebGui
		[System.IO.File]::WriteAllText($script:keywordFileSamplePath, "#-----`n#ジャンル`n#-----`n#tag/anime`t#アニメ`n#tag/drama`t#ドラマ`n")
	}

	It '選択肢を1つだけ返すときも配列で返し、変更を保存できること' {
		Set-StrictMode -Version Latest
		$response = Invoke-TestWebApi -Path '/api/keyword'
		$response.Status | Should -Be 200
		, $response.Data.groups | Should -BeOfType [Array]
		, $response.Data.others | Should -BeOfType [Array]
		$response.Data.groups[0].items.keyword | Should -Be @('tag/anime', 'tag/drama')
		$body = @{ stamp = $response.Data.stamp ; changes = @(@{ keyword = 'tag/anime' ; on = $true ; name = 'アニメ' }, @{ keyword = 'series/sr1' ; on = $true ; name = '番組1' }) }
		(Invoke-TestWebApi -Method 'POST' -Path '/api/keyword' -Body $body).Status | Should -Be 200
		[System.IO.File]::ReadAllText($script:keywordFilePath) | Should -BeExactly "#-----`n#ジャンル`n#-----`ntag/anime`t#アニメ`n#tag/drama`t#ドラマ`nseries/sr1`t#番組1`n"
		$data = (Invoke-TestWebApi -Path '/api/keyword').Data
		$data.groups[0].items.on | Should -Be @($true, $false)
		$data.others[0].name | Should -Be '番組1'
	}

	It '保存できないときは、理由を返すこと' {
		Set-StrictMode -Version Latest
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/keyword' -Body @{ stamp = '' ; changes = @(@{ keyword = "a`nb" ; on = $true }) }
		$response.Status | Should -Be 400
		$response.Data.error | Should -Be $script:msg.WebKeywordInvalid
		(Invoke-TestWebApi -Method 'POST' -Path '/api/keyword' -Body @{ stamp = '' ; changes = 'x' }).Status | Should -Be 400
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/keyword' -Body @{ stamp = '1' ; changes = @(@{ keyword = 'tag/anime' ; on = $true }) }
		$response.Status | Should -Be 409
		$response.Data.error | Should -Be $script:msg.WebFileChanged
		Test-Path -LiteralPath $script:keywordFilePath | Should -BeFalse
	}

	It 'URLからの変換の結果を返すこと' {
		Set-StrictMode -Version Latest
		Mock Find-WebKeyword { [Ordered]@{ error = '' ; keyword = 'series/sr1' ; name = '' } } -ParameterFilter { $Url -eq 'https://tver.jp/series/sr1' }
		(Invoke-TestWebApi -Method 'POST' -Path '/api/keyword/find' -Body @{ text = 'https://tver.jp/series/sr1' }).Data.keyword | Should -Be 'series/sr1'
		Mock Find-WebKeyword { [Ordered]@{ error = 'invalid' ; keyword = '' ; name = '' } } -ParameterFilter { $Url -eq 'https://x' }
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/keyword/find' -Body @{ text = 'https://x' }
		$response.Status | Should -Be 400
		$response.Data.error | Should -Be $script:msg.WebKeywordUrlInvalid
		# https:// を省いたアドレスも、番組名の検索にせず、アドレスとして扱う
		(Invoke-TestWebApi -Method 'POST' -Path '/api/keyword/find' -Body @{ text = ' tver.jp/series/sr1 ' }).Data.keyword | Should -Be 'series/sr1'
	}

	It 'アドレスでなければ、番組名として検索した結果を返すこと' {
		Set-StrictMode -Version Latest
		Mock Find-WebKeyword { throw 'アドレスとして扱われた' }
		Mock Search-WebKeyword { [Ordered]@{ error = '' ; items = @([Ordered]@{ keyword = 'series/sr1' ; name = '番組1' ; note = 'テレビ局' }) ; more = $false } } -ParameterFilter { $Text -eq '番組 1' }
		$data = (Invoke-TestWebApi -Method 'POST' -Path '/api/keyword/find' -Body @{ text = ' 番組 1 ' }).Data
		@($data.items).Count | Should -Be 1
		$data.items[0].keyword | Should -Be 'series/sr1'
		Mock Search-WebKeyword { [Ordered]@{ error = 'failed' ; items = @() ; more = $false } } -ParameterFilter { $Text -eq 'x' }
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/keyword/find' -Body @{ text = 'x' }
		$response.Status | Should -Be 502
		$response.Data.error | Should -Be $script:msg.WebKeywordSearchFailed
	}
}

#----------------------------------------------------------------------
# フォルダを開く、フォルダの一覧
#----------------------------------------------------------------------
Describe 'Open-WebFolder / Get-WebFolderList' {
	BeforeEach { Reset-TestWebGui }

	It 'このPCに画面があれば、フォルダを開くこと。保存先は、「;」で区切られたすべてを開くこと' {
		Set-StrictMode -Version Latest
		Mock Test-WebDesktopAvailable { $true }
		Mock Invoke-Item { }
		$script:saveBaseDir = ' /Volumes/Save1 ; /Volumes/Save2;'
		$result = Open-WebFolder -Target 'btnSaveOpen'
		$result.opened | Should -BeTrue
		$result.paths | Should -Be @('/Volumes/Save1', '/Volumes/Save2')
		Should -Invoke Invoke-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq '/Volumes/Save1' }
		Should -Invoke Invoke-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq '/Volumes/Save2' }
		(Open-WebFolder -Target 'btnWorkOpen').paths | Should -Be @($script:downloadWorkDir)
		(Open-WebFolder -Target 'btnDownloadOpen').paths | Should -Be @($script:downloadBaseDir)
	}

	It 'このPCに画面が無いときと、開けなかったときは、開かずに、フォルダの場所を返すこと' {
		Set-StrictMode -Version Latest
		Mock Invoke-Item { throw '開けません' }
		Mock Test-WebDesktopAvailable { $false }
		$result = Open-WebFolder -Target 'btnDownloadOpen'
		$result.opened | Should -BeFalse
		$result.error | Should -Be ''
		$result.paths | Should -Be @($script:downloadBaseDir)
		Should -Invoke Invoke-Item -Times 0 -Exactly
		Mock Test-WebDesktopAvailable { $true }
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/open' -Body @{ target = 'btnDownloadOpen' }
		$response.Status | Should -Be 200
		$response.Data.opened | Should -BeFalse
		$response.Data.error | Should -Be '開けません'
		$response.Data.paths | Should -Be @($script:downloadBaseDir)
	}

	It 'フォルダが設定されていなければ、その旨を返すこと。知らない名前や、パスの指定は、受け付けないこと' {
		Set-StrictMode -Version Latest
		Mock Invoke-Item { }
		Mock Test-WebDesktopAvailable { $true }
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/open' -Body @{ target = 'btnSaveOpen' }
		$response.Status | Should -Be 400
		$response.Data.error | Should -Be $script:msg.SaveDirNotSpecified
		Open-WebFolder -Target '/etc' | Should -BeNullOrEmpty
		(Invoke-TestWebApi -Method 'POST' -Path '/api/open' -Body @{ target = '/etc' }).Status | Should -Be 400
		Should -Invoke Invoke-Item -Times 0 -Exactly
	}

	It '指定したフォルダの中にあるフォルダの一覧を、名前の順に返すこと' {
		Set-StrictMode -Version Latest
		$base = Join-Path $script:twRoot 'browse'
		foreach ($name in 'b', 'a', 'c') { New-Item -ItemType Directory -Path (Join-Path $base $name) -Force | Out-Null }
		Set-Content -LiteralPath (Join-Path $base 'file.txt') -Value 'x'
		$list = Get-WebFolderList -Path $base
		$list.path | Should -Be (Get-Item -LiteralPath $base).FullName
		$list.parent | Should -Be (Get-Item -LiteralPath $script:twRoot).FullName
		$list.dirs | Should -Be @('a', 'b', 'c')
		$list.sep | Should -Be ([String][System.IO.Path]::DirectorySeparatorChar)
		@($list.roots).Count | Should -BeGreaterThan 0
		@((Get-WebFolderList -Path (Join-Path $base 'a')).dirs).Count | Should -Be 0
	}

	It 'フォルダの指定が空のときや、存在しないときは、ホームフォルダの一覧を返すこと' {
		Set-StrictMode -Version Latest
		$homePath = (Get-Item -LiteralPath ([Environment]::GetFolderPath('UserProfile')) -Force).FullName
		(Get-WebFolderList -Path '').path | Should -Be $homePath
		(Get-WebFolderList -Path (Join-Path $script:twRoot 'not-exist')).path | Should -Be $homePath
		(Invoke-TestWebApi -Path '/api/browse').Data.path | Should -Be $homePath
	}
}

#----------------------------------------------------------------------
# 画面のファイル(resources/web)と、メッセージの対応
#----------------------------------------------------------------------
Describe '画面のファイルと、メッセージの対応' {
	BeforeAll {
		$script:pgHtml = Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/web/index.html') -Raw -Encoding UTF8
		$script:pgScript = Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/web/app.js') -Raw -Encoding UTF8
		$script:pgStyle = Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/web/app.css') -Raw -Encoding UTF8
		$script:pgServer = (Get-ChildItem -Path (Join-Path $script:repoRoot 'src/gui/gui_web*.ps1')).ForEach({ Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8 }) -join "`n"
	}

	It '画面が使うメッセージのキーが、すべて、両言語のメッセージにあること' {
		Set-StrictMode -Version Latest
		$keys = @()
		$keys += [RegEx]::Matches($script:pgHtml, 'data-(?:label|job|open|file|table|placeholder|aria-label)="(\w+)"').ForEach({ $_.Groups[1].Value })
		$keys += [RegEx]::Matches($script:pgScript, "label\('(\w+)'").ForEach({ $_.Groups[1].Value })
		$keys += [RegEx]::Matches($script:pgScript, "setLabel\([^\n]*?, '(\w+)'").ForEach({ $_.Groups[1].Value })
		# 曜日は、画面で「scheduleStopText」に曜日の名前を続けてキーにしている
		$script:pgScript | Should -Match 'scheduleStopText\$\{day\}'
		$keys += (Get-WebSettingDefinition).Days.ForEach({ 'scheduleStopText{0}' -f $_ })
		$keys = @($keys | Sort-Object -Unique)
		$keys.Count | Should -BeGreaterThan 40
		foreach ($language in 'ja-JP', 'en-US') {
			$missing = @($keys.Where({ $_ -notin $script:langFile.$language.PSObject.Properties.Name }))
			$missing | Should -BeNullOrEmpty -Because ('{0}のメッセージにキーがあること' -f $language)
		}
	}

	It 'サーバー側が使うメッセージのキーが、すべて、両言語のメッセージにあること' {
		Set-StrictMode -Version Latest
		$keys = @([RegEx]::Matches($script:pgServer, '\$script:msg\.(\w+)').ForEach({ $_.Groups[1].Value }).Where({ $_ -ne 'PSObject' }))
		$keys += [RegEx]::Matches($script:pgServer, "webStatusKey = '(\w+)'").ForEach({ $_.Groups[1].Value })
		$keys = @($keys | Sort-Object -Unique)
		$keys | Should -Contain 'WebProcessFailed'
		$keys | Should -Contain 'LoadWebGuiFuncFailed'
		foreach ($language in 'ja-JP', 'en-US') {
			$missing = @($keys.Where({ $_ -notin $script:langFile.$language.PSObject.Properties.Name }))
			$missing | Should -BeNullOrEmpty -Because ('{0}のメッセージにキーがあること' -f $language)
		}
	}

	It 'ブラウザー版GUIのメッセージ(Web～)は、日本語と英語で、同じキーと、同じ差し込み位置({0})を持つこと' {
		Set-StrictMode -Version Latest
		$japanese = @($script:langFile.'ja-JP'.PSObject.Properties.Where({ $_.Name -like 'Web*' -or $_.Name -eq 'LoadWebGuiFuncFailed' }))
		$japanese.Count | Should -BeGreaterThan 20
		foreach ($property in $japanese) {
			$english = $script:langFile.'en-US'.PSObject.Properties[$property.Name]
			$english | Should -Not -BeNullOrEmpty -Because $property.Name
			$english.Value | Should -Not -BeNullOrEmpty
			([RegEx]::Matches($english.Value, '\{\d\}').Count) | Should -Be ([RegEx]::Matches($property.Value, '\{\d\}').Count) -Because $property.Name
		}
	}

	It '画面のファイルに、応答に付けている読み込みの制限(CSP)で止められる書き方が無いこと' {
		Set-StrictMode -Version Latest
		# スクリプトとスタイルは、このGUIが返すファイルだけを読み込む(ページの中に直接書かない)
		@([RegEx]::Matches($script:pgHtml, '<script\b[^>]*>').ForEach({ $_.Value })) | Should -Be @('<script src="/app.js">')
		$script:pgHtml | Should -Not -Match '<style\b'
		$script:pgHtml | Should -Not -Match '\sstyle='
		$script:pgHtml | Should -Not -Match '\son\w+='
		$external = @([RegEx]::Matches($script:pgHtml, '(?:src|href)="(https?:[^"]+)"').ForEach({ $_.Groups[1].Value }) | Sort-Object -Unique)
		$external | Should -Be @('https://github.com/dongaba/TVerRec/discussions', 'https://github.com/dongaba/TVerRec/issues', 'https://github.com/dongaba/TVerRec/wiki', 'https://github.com/dongaba/TVerRec/wiki/Docker%E3%82%B3%E3%83%B3%E3%83%86%E3%83%8A#docker-%E3%81%A7%E3%81%AE%E5%88%B6%E7%B4%84%E3%81%A8%E4%BB%A3%E3%82%8F%E3%82%8A%E3%81%AE%E6%96%B9%E6%B3%95', 'https://www.amazon.co.jp/hz/privacy-central/data-requests/preview.html', 'https://www.netflix.com/viewingactivity') -Because '外部へのリンクは、Wikiと、質問・不具合の報告先(GitHub)と、NetflixとAmazonの視聴履歴だけ'
		$script:pgScript | Should -Not -Match '\beval\(|innerHTML|document\.write'
		# TVerのページから移ってくる、受け取り用のページ
		$connectHtml = Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/web/connect.html') -Raw -Encoding UTF8
		@([RegEx]::Matches($connectHtml, '<script\b[^>]*>').ForEach({ $_.Value })) | Should -Be @('<script src="/connect.js" defer>')
		$connectHtml | Should -Not -Match '<style\b|\sstyle=|\son\w+=|https?:'
		Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/web/connect.js') -Raw -Encoding UTF8 | Should -Not -Match '\beval\(|innerHTML|document\.write'
	}

	It 'クイックリンクで開くファイルは、どれもサーバーが知っている名前で、表で開くのはリストと履歴であること' {
		Set-StrictMode -Version Latest
		$textFiles = @([RegEx]::Matches($script:pgHtml, '<button\b[^>]*\sdata-file="(\w+)"').ForEach({ $_.Groups[1].Value }))
		$tableFiles = @([RegEx]::Matches($script:pgHtml, '<button\b[^>]*\sdata-table="(\w+)"').ForEach({ $_.Groups[1].Value }))
		$textFiles | Should -Be @('btnIgnoreOpen', 'btnUserSettingOpen')
		$tableFiles | Should -Be @('btnListOpen', 'btnHistoryOpen')
		foreach ($name in $textFiles) { (Get-WebFileDefinition -Name $name).Kind | Should -BeIn @('text', 'script') -Because $name }
		foreach ($name in $tableFiles) { (Get-WebFileDefinition -Name $name).Kind | Should -Be 'table' -Because $name }
		$script:pgHtml | Should -Match '<dialog id="dlgTable"'
		$script:pgScript | Should -Match "querySelectorAll\('\[data-table\]'\)"
	}

	It '文字のまま編集するファイルのすべてに、コメントの見分け方があること' {
		Set-StrictMode -Version Latest
		$block = [RegEx]::Match($script:pgScript, 'const COMMENT_PATTERNS = \{([\s\S]*?)\r?\n\};').Groups[1].Value
		$names = @([RegEx]::Matches($block, '(?m)^\t(\w+): /').ForEach({ $_.Groups[1].Value }))
		$names | Should -Be @('btnKeywordOpen', 'btnIgnoreOpen', 'btnUserSettingOpen')
		foreach ($name in $names) { (Get-WebFileDefinition -Name $name).Kind | Should -BeIn @('text', 'script') -Because $name }
	}

	It 'リストの表に、表示中の番組をまとめて履歴に移すボタンがあり、移す番組を保存の要求に含めること' {
		Set-StrictMode -Version Latest
		$script:pgHtml | Should -Match '<button type="button" class="btn btn-small" data-bulk="move" data-label="WebTableMove"></button>'
		$script:pgScript | Should -Match 'moved: movedText\(\)'
	}

	It '処理のボタンは、起動できる処理のすべてにあり、どれも、アイコンの枠・名前・説明を持つこと' {
		Set-StrictMode -Version Latest
		# app.jsは、処理のボタンの中の .chip にアイコンを、.job-name に名前を入れる(無いと、画面の表示が途中で止まる)
		$buttons = @{}
		foreach ($match in [RegEx]::Matches($script:pgHtml, '<button\b[^>]*\sdata-job="(\w+)"[^>]*>(.*?)</button>')) { $buttons[$match.Groups[1].Value] = $match.Groups[2].Value }
		@($buttons.Keys | Sort-Object) | Should -Be @((Get-WebJobDefinition).Keys | Sort-Object)
		foreach ($name in $buttons.Keys) {
			$buttons[$name] | Should -Match 'class="chip"' -Because $name
			$buttons[$name] | Should -Match 'class="job-name"' -Because $name
			$buttons[$name] | Should -Match 'class="job-desc" data-label="WebJob\w+"' -Because $name
		}
		$script:pgScript | Should -Match "querySelector\('\.chip'\)"
		$script:pgScript | Should -Match "querySelector\('\.job-name'\)"
	}

	It 'ボタンの絵文字は、画面の中に描いたアイコンに置き換え、アイコンの絵がすべてあること' {
		Set-StrictMode -Version Latest
		$emoji = '[\u2190-\u21FF\u2300-\u25B1\u2600-\u27BF\u2B00-\u2BFF]|\uD83C|\uD83D|\uD83E'
		$symbols = @([RegEx]::Matches($script:pgHtml, '<symbol id="i-([\w-]+)" viewBox="0 0 24 24">').ForEach({ $_.Groups[1].Value }))
		$symbols.Count | Should -BeGreaterThan 20
		@($symbols | Sort-Object -Unique).Count | Should -Be $symbols.Count
		$block = [RegEx]::Match($script:pgScript, '(?s)const ICONS = \{(.*?)\n\};').Groups[1].Value
		$icons = @{}
		foreach ($match in [RegEx]::Matches($block, "(\w+): '([\w-]+)'")) { $icons[$match.Groups[1].Value] = $match.Groups[2].Value }
		$used = @($icons.Values) + @([RegEx]::Matches($script:pgScript, "buildIcon\('([\w-]+)'").ForEach({ $_.Groups[1].Value })) + @([RegEx]::Matches($script:pgScript, "icon: '([\w-]+)'").ForEach({ $_.Groups[1].Value }))
		foreach ($name in $used) { $symbols | Should -Contain $name }
		# 使っていない絵を残さない
		foreach ($name in $symbols) { $used | Should -Contain $name }
		# 画面が使うラベルのうち、絵文字で始まるものは、どれもアイコンを決めてあること(処理強制停止は、文字だけのボタン)
		$labels = @([RegEx]::Matches($script:pgHtml, 'data-(?:label|job)="(\w+)"').ForEach({ $_.Groups[1].Value }) | Sort-Object -Unique)
		foreach ($key in $labels) { if (($key -ne 'btnKillAll') -and ($script:msg.$key -match "^(?:$emoji)")) { $icons.Keys | Should -Contain $key } }
		# 絵文字を、画面のファイルに直接書かない(タブの題名の▶と、並べ替えの▲▼は文字の記号)
		$script:pgHtml | Should -Not -Match $emoji
		$script:pgScript | Should -Not -Match $emoji
	}

	It '実行ログに、スクロールを止めるボタン・最新行へ追いつくボタン・コピーするボタンがあること' {
		Set-StrictMode -Version Latest
		foreach ($id in 'logPause', 'logFollow', 'logCopy', 'btnClearLog') { $script:pgHtml | Should -Match ('<button type="button" class="btn btn-small" id="{0}"' -f $id) }
		# 上限を超えた古い行を消すとき、読んでいる位置の補正を、ブラウザーと二重にかけない
		$script:pgStyle | Should -Match '\.log \{[^}]*overflow-anchor: none'
	}

	It '配色は、OSに合わせる・ライト・ダークから選べ、ダークの配色が、ライトの配色と同じ色の変数をすべて持つこと' {
		Set-StrictMode -Version Latest
		@([RegEx]::Matches($script:pgHtml, 'data-theme-choice="(\w+)"').ForEach({ $_.Groups[1].Value })) | Should -Be @('auto', 'light', 'dark')
		# 選ぶボタンの名前は、OSやほかのアプリで一般的な呼び方にする(「明るい」「暗い」とは書かない)
		@('WebThemeAuto', 'WebThemeLight', 'WebThemeDark').ForEach({ $script:langFile.'ja-JP'.$_ }) | Should -Be @('OSに合わせる', 'ライト', 'ダーク')
		@('WebThemeAuto', 'WebThemeLight', 'WebThemeDark').ForEach({ $script:langFile.'en-US'.$_ }) | Should -Be @('Match OS', 'Light', 'Dark')
		# スクリプトは、画面を描く前に配色を決められるよう、headで読み込む(bodyの終わりで読み込むと、違う配色が一瞬見える)
		$script:pgHtml | Should -Match '(?s)<script src="/app\.js"></script>.*</head>'
		$script:pgScript | Should -Match 'dataset\.theme = '
		$light = [RegEx]::Match($script:pgStyle, '(?s):root, :root\[data-theme="light"\] \{(.*?)\n\}').Groups[1].Value
		$dark = [RegEx]::Match($script:pgStyle, '(?s):root\[data-theme="dark"\] \{(.*?)\n\}').Groups[1].Value
		$light | Should -Match 'color-scheme: light;'
		$dark | Should -Match 'color-scheme: dark;'
		$lightNames = @([RegEx]::Matches($light, '(--[\w-]+):').ForEach({ $_.Groups[1].Value }) | Sort-Object)
		$darkNames = @([RegEx]::Matches($dark, '(--[\w-]+):').ForEach({ $_.Groups[1].Value }) | Sort-Object)
		$lightNames.Count | Should -BeGreaterThan 20
		$darkNames | Should -Be $lightNames
		# 色は、変数の定義のほかには直接書かない(書くと、配色を切り替えても色が変わらない)。色で塗ったボタンの文字の白だけは、どちらの配色でも同じ
		$rest = $script:pgStyle.Replace($light, '').Replace($dark, '')
		@([RegEx]::Matches($rest, '#[0-9a-fA-F]{3,8}\b').ForEach({ $_.Value }) | Sort-Object -Unique) | Should -Be @('#fff')
	}

	It '設定の項目は、項目名のすぐ右に入力欄を置き、文字を入れる欄を、画面の幅に合わせて広げること' {
		Set-StrictMode -Version Latest
		# 入力欄を右端に寄せる書き方(項目ごとに、項目名の列を残りの幅すべてにして、入力欄を固定の幅にする)に戻っていないこと
		$script:pgStyle | Should -Not -Match '\.item \{[^}]*grid-template-columns'
		# 項目名の列は、その分類でいちばん長い項目名の幅まで。入力欄の列が、残りの幅を使う
		$script:pgStyle | Should -Match '#settingItems section \{ display: grid; grid-template-columns: fit-content\(\d+%\) minmax\(0, 1fr\); \}'
		$script:pgStyle | Should -Match '\.item \{ display: contents; \}'
		# 文字を入れる欄の幅の上限は、置いた場所の幅に対する割合(画面が広いほど大きくなる)。選択肢と数値の欄だけ、広げない
		$script:pgStyle | Should -Match '--field-long: clamp\([\d.]+rem, \d+%, [\d.]+rem\);'
		$script:pgStyle | Should -Match '\.item \.field \{[^}]*max-width: var\(--field-long\)'
		$script:pgStyle | Should -Match '\.item \.field\.is-short \{ max-width: [\d.]+rem; \}'
		$script:pgScript | Should -Match "const short = item\.kind === 'combo' \|\| "
		$script:pgScript | Should -Match "className: short \? 'field is-short' : 'field'"
		# 項目名を押すと説明が開く。項目名と説明は、読み上げ用に、入力欄に結び付ける
		$script:pgScript | Should -Match "head\.setAttribute\('aria-expanded', 'false'\)"
		$script:pgScript | Should -Match "input\.setAttribute\('aria-labelledby', head\.id\)"
		$script:pgScript | Should -Match "input\.setAttribute\('aria-describedby', help\.id\)"
		# 初期設定の画面と、ファイルを編集する画面も、広い画面では広げる
		$script:pgStyle | Should -Match '\.wizard \{[^}]*width: min\(100%, clamp\(860px, \d+vw, \d+px\)\)'
		$script:pgStyle | Should -Match '\.dialog-wide \{ width: min\(clamp\(760px, \d+vw, \d+px\), calc\(100vw - 40px\)\); \}'
	}
}

#----------------------------------------------------------------------
# 初期設定の案内
#----------------------------------------------------------------------
Describe '初期設定の案内: フォルダ' {
	BeforeEach {
		Reset-TestWebGui
		$script:twSetting = Join-Path $script:confDir 'user_setting.ps1'
		$script:twBase = Join-Path $script:twRoot 'new-dl'
		$script:twWork = Join-Path $script:twRoot 'new-work'
	}

	It '現在の設定と、おすすめの場所を返すこと' {
		Set-StrictMode -Version Latest
		$folder = (Invoke-TestWebApi -Path '/api/wizard/folder').Data
		$folder.downloadBaseDir | Should -Be ''
		$folder.suggestedBaseDir | Should -Be (Join-Path ([Environment]::GetFolderPath('UserProfile')) 'TVer')
		$folder.suggestedWorkDir | Should -Not -Be $folder.suggestedBaseDir
		Set-Content -LiteralPath $script:twSetting -Value ("`$script:downloadBaseDir = '{0}'" -f $script:downloadBaseDir)
		(Invoke-TestWebApi -Path '/api/wizard/folder').Data.downloadBaseDir | Should -Be $script:downloadBaseDir
	}

	It 'まだ無いフォルダは、作らず、保存もせずに知らせること。作ると答えたら、作って保存し、読み込み直すこと' {
		Set-StrictMode -Version Latest
		$body = @{ downloadBaseDir = $script:twBase ; downloadWorkDir = $script:twWork }
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/wizard/folder' -Body $body
		$response.Data.saved | Should -BeFalse
		$response.Data.missing | Should -Be @($script:twBase, $script:twWork)
		Test-Path -LiteralPath $script:twBase | Should -BeFalse
		Test-Path -LiteralPath $script:twSetting | Should -BeFalse
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/wizard/folder' -Body ($body + @{ create = $true })
		$response.Data.saved | Should -BeTrue
		Test-Path -LiteralPath $script:twBase -PathType Container | Should -BeTrue
		Test-Path -LiteralPath $script:twWork -PathType Container | Should -BeTrue
		$script:downloadBaseDir | Should -Be $script:twBase
		(Get-TestEffectiveSetting -Path $script:twSetting -Name 'downloadWorkDir').downloadWorkDir | Should -Be $script:twWork
	}

	It 'ほかの設定、停止時間、手書きの行を変えないこと。フォルダを変えなければ、ファイルを書き換えないこと' {
		Set-StrictMode -Version Latest
		Save-WebUserSetting -Values @{ downloadBaseDir = $script:downloadBaseDir ; downloadWorkDir = $script:downloadWorkDir ; loopIntervalMin = '1234' ; addSeriesName = 'しない' } -Schedule @{ Mon = @(3, 4) } | Should -Be ''
		Add-Content -LiteralPath $script:twSetting -Value '$script:handWritten = 1'
		$before = Get-Content -LiteralPath $script:twSetting -Raw
		(Set-WebWizardFolder -BaseDir $script:downloadBaseDir -WorkDir $script:downloadWorkDir).saved | Should -BeTrue
		Get-Content -LiteralPath $script:twSetting -Raw | Should -BeExactly $before
		(Set-WebWizardFolder -BaseDir $script:twBase -WorkDir $script:downloadWorkDir -Create).saved | Should -BeTrue
		(Get-Content -LiteralPath $script:twSetting -Raw).TrimEnd() | Should -BeExactly $before.Replace("'$(Join-Path $script:twRoot 'dl')'", "'$($script:twBase)'").TrimEnd()
	}

	It '設定に書かれている式を変えていなければ、式の結果のフォルダを確認し、式のまま残すこと' {
		Set-StrictMode -Version Latest
		$expression = '$(if ($true) { ''{0}'' } else { ''/nowhere'' })'.Replace('{0}', $script:downloadBaseDir)
		Set-Content -LiteralPath $script:twSetting -Value @('##Start Setting Generated from GUI', "`$script:downloadBaseDir = $expression", "`$script:downloadWorkDir = '$($script:downloadWorkDir)'", '##End Setting Generated from GUI')
		Update-WebSetting
		$text = (Get-WebWizardFolder).downloadBaseDir
		$text | Should -BeExactly $expression
		(Set-WebWizardFolder -BaseDir $text -WorkDir $script:twWork -Create).error | Should -Be ''
		Get-Content -LiteralPath $script:twSetting -Raw | Should -BeLike ('*{0}*' -f [WildcardPattern]::Escape($expression))
		$script:downloadWorkDir | Should -Be $script:twWork
	}

	It '使えない指定は、理由を返して、フォルダも設定ファイルも作らないこと: <Case>' -ForEach @(
		@{ Case = '空' ; Base = '' ; Work = '{0}/new-work' ; Key = 'WebWizardNotAbsolute' }
		@{ Case = '相対パス' ; Base = '{0}/new-dl' ; Work = 'work' ; Key = 'WebWizardNotAbsolute' }
		@{ Case = '~で始まる' ; Base = '~/TVer' ; Work = '{0}/new-work' ; Key = 'WebWizardNotAbsolute' }
		@{ Case = '同じフォルダ' ; Base = '{0}/new-dl' ; Work = '{0}/new-dl/' ; Key = 'WebWizardOverlap' }
		@{ Case = '作業用が保存先を含む' ; Base = '{0}/new-work/dl' ; Work = '{0}/new-work' ; Key = 'WebWizardOverlap' }
		@{ Case = '1つ上のフォルダが無い(つながっていないディスク)' ; Base = '{0}/disk/TVer' ; Work = '{0}/new-work' ; Key = 'WebWizardParentNotFound' }
	) {
		Set-StrictMode -Version Latest
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/wizard/folder' -Body @{ downloadBaseDir = $Base.Replace('{0}', $script:twRoot) ; downloadWorkDir = $Work.Replace('{0}', $script:twRoot) ; create = $true }
		$response.Status | Should -Be 400
		$response.Data.error | Should -BeLike ('{0}*' -f [WildcardPattern]::Escape(($script:msg.$Key -split '\{0\}')[0]))
		Test-Path -LiteralPath $script:twSetting | Should -BeFalse
		@('new-dl', 'new-work', 'disk').ForEach({ Test-Path -LiteralPath (Join-Path $script:twRoot $_) }) | Should -Not -Contain $true
	}

	It '作業用のフォルダを、これから作る保存先の中に置けること' {
		Set-StrictMode -Version Latest
		(Set-WebWizardFolder -BaseDir $script:twBase -WorkDir (Join-Path $script:twBase 'work') -Create).saved | Should -BeTrue
	}
}

Describe '初期設定の案内: 診断' {
	BeforeEach {
		Reset-TestWebGui
		$script:scriptRoot = $script:twRoot
		$script:twDiagnose = Join-Path $script:twRoot 'diagnose.ps1'
		function script:Wait-TestDiagnosis {
			$limit = (Get-Date).AddSeconds(20)
			do { Start-Sleep -Milliseconds 50 ; $data = (Invoke-TestWebApi -Path '/api/diagnosis').Data } while ($data.running -and (Get-Date) -lt $limit)
			return $data
		}
	}
	AfterEach { Stop-WebGui }

	It '別のスレッドで診断し、結果を返すこと。あとで用意されるものは、問題として数えないこと' {
		Set-StrictMode -Version Latest
		Set-Content -LiteralPath $script:twDiagnose -Encoding UTF8 -Value @"
if (`$args[0] -ne 'object') { throw 'mode' }
Start-Sleep -Milliseconds 500
function New-R { Param (`$Id, `$Status, `$Detail, `$Wiki) ; [PSCustomObject]@{ Id = `$Id ; Name = `$Id ; Status = `$Status ; Detail = `$Detail ; Location = '/x' ; Fix = 'fix' ; WikiPage = `$Wiki ; ReportDetail = '' } }
[PSCustomObject]@{ Result = @((New-R 'A' 'OK' '' ''), (New-R 'yt-dlp' 'Warning' '$($script:msg.DiagToolNotYet)' 'CUI版'), (New-R 'Keyword' 'Warning' '$($script:msg.DiagKeywordEmpty)' ''), (New-R 'Python' 'Warning' 'x' '基本 設定')) ; Report = @('line1', 'line2') }
"@
		(Invoke-TestWebApi -Method 'POST' -Path '/api/diagnosis' -Body @{}).Status | Should -Be 200
		(Invoke-TestWebApi -Path '/api/diagnosis').Data.running | Should -BeTrue
		$data = Wait-TestDiagnosis
		$data.items.status | Should -Be @('OK', 'Later', 'Later', 'Warning')
		$data.items[1].fix | Should -Be $script:msg.WebDiagnosisLater
		$data.items[1].wiki | Should -Be ''
		$data.items[3].wiki | Should -Be ('https://github.com/dongaba/TVerRec/wiki/{0}' -f [Uri]::EscapeDataString('基本 設定'))
		$data.summary | Should -Be ($script:msg.DiagSummaryWarning -f 1)
		$data.report | Should -Be "line1`nline2"
		$data.error | Should -Be ''
		# 結果は、もう一度取りに来ても返す
		(Invoke-TestWebApi -Path '/api/diagnosis').Data.items.Count | Should -Be 4
	}

	It '診断がエラーで終わったら、理由を返すこと' {
		Set-StrictMode -Version Latest
		Set-Content -LiteralPath $script:twDiagnose -Value "throw 'broken'"
		Start-WebDiagnosis
		$data = Wait-TestDiagnosis
		$data.error | Should -BeLike '*broken*'
		@($data.items).Count | Should -Be 0
	}

	It '診断の途中で終了しても、診断のジョブを残さないこと' {
		Set-StrictMode -Version Latest
		Set-Content -LiteralPath $script:twDiagnose -Value 'Start-Sleep -Seconds 60'
		Start-WebDiagnosis
		$id = $script:webDiagnosisJob.Id
		Start-WebDiagnosis
		$script:webDiagnosisJob.Id | Should -Be $id
		Stop-WebGui
		Get-Job -Id $id -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
	}
}

Describe '初期設定の案内: 試しに1本ダウンロード' {
	BeforeEach {
		Reset-TestWebGui
		$script:histFilePath = Join-Path $script:twRoot 'db/history.csv'
		$script:scriptRoot = $script:twRoot
		# 受け取ったURLを、履歴とファイルに書く、個別ダウンロードの代わり
		$script:twSingle = Join-Path $script:twRoot 'download_single.ps1'
		Set-Content -LiteralPath $script:twSingle -Value 'while ($true) { $text = "" ; while (!$args[1].Queue.TryDequeue([ref]$text)) { Start-Sleep -Milliseconds 20 } ; if (!$text) { break } ; "URL:$text" }'
		function script:Wait-TestTrial {
			$limit = (Get-Date).AddSeconds(20)
			while ($script:webRunning -and (Get-Date) -lt $limit) { Update-WebJobState ; Start-Sleep -Milliseconds 50 }
			return (Invoke-TestWebApi -Path '/api/trial').Data
		}
		function script:Add-TestHistory {
			Param ([String]$Date, [String]$VideoPath)
			[PSCustomObject]@{ videoPage = 'x' ; downloadDate = $Date ; videoPath = $VideoPath } | Export-Csv -LiteralPath $script:histFilePath -Append -Encoding UTF8
		}
	}
	AfterEach { Stop-WebGui }

	It '指定した番組を1本だけ渡して終わり、新しく履歴に載ったファイルがあれば、ダウンロードできたと返すこと' {
		Set-StrictMode -Version Latest
		(Invoke-TestWebApi -Path '/api/trial').Data.state | Should -Be 'none'
		Add-TestHistory -Date '2020-01-01 00:00:00' -VideoPath 'old.mp4'
		Set-Content -LiteralPath (Join-Path $script:downloadBaseDir 'old.mp4') -Value 'x'
		(Invoke-TestWebApi -Method 'POST' -Path '/api/trial' -Body @{ url = ' https://tver.jp/episodes/epabc?p=0 ' }).Status | Should -Be 200
		(Invoke-TestWebApi -Path '/api/trial').Data.state | Should -Be 'running'
		Add-TestHistory -Date (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') -VideoPath 'new[1].mp4'
		Set-Content -LiteralPath (Join-Path $script:downloadBaseDir 'new[1].mp4') -Value 'x'
		$result = Wait-TestTrial
		$result.state | Should -Be 'done'
		$result.file | Should -Be (Join-Path $script:downloadBaseDir 'new[1].mp4')
		@($script:webLog.Where({ $_.m -like 'URL:*' })).m | Should -Be 'URL:https://tver.jp/episodes/epabc?p=0'
	}

	It '履歴に載ってもファイルが無いときと、以前の履歴しか無いときは、確認できないと返すこと' {
		Set-StrictMode -Version Latest
		Add-TestHistory -Date '2020-01-01 00:00:00' -VideoPath 'old.mp4'
		Set-Content -LiteralPath (Join-Path $script:downloadBaseDir 'old.mp4') -Value 'x'
		Start-WebTrial -Url 'https://tver.jp/episodes/epabc' | Should -Be 'started'
		Add-TestHistory -Date (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') -VideoPath 'failed.mp4'
		(Wait-TestTrial).state | Should -Be 'notfound'
	}

	It '処理がエラーで終わったときと、強制停止したときは、そのとおりに返すこと' {
		Set-StrictMode -Version Latest
		Set-Content -LiteralPath $script:twSingle -Value "throw 'broken'"
		Start-WebTrial -Url 'https://tver.jp/episodes/epabc' | Should -Be 'started'
		(Wait-TestTrial).state | Should -Be 'failed'
		Set-Content -LiteralPath $script:twSingle -Value 'Start-Sleep -Seconds 60'
		Start-WebTrial -Url 'https://tver.jp/episodes/epabc' | Should -Be 'started'
		Stop-WebJob | Out-Null
		(Wait-TestTrial).state | Should -Be 'stopped'
	}

	It '番組のURLでなければ始めないこと: <Url>' -ForEach @(
		@{ Url = '' } ; @{ Url = 'https://tver.jp/series/srabc' } ; @{ Url = 'https://example.com/episodes/ep1' }
		@{ Url = 'https://tver.jp/episodes/ep1 https://tver.jp/episodes/ep2' }
	) {
		Set-StrictMode -Version Latest
		(Invoke-TestWebApi -Method 'POST' -Path '/api/trial' -Body @{ url = $Url }).Status | Should -Be 400
		$script:webRunning | Should -Be ''
	}

	It 'ほかの処理の実行中は、始めずに知らせること' {
		Set-StrictMode -Version Latest
		$script:webRunning = 'btnLoop'
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/trial' -Body @{ url = 'https://tver.jp/episodes/ep1' }
		$response.Status | Should -Be 409
		$response.Data.error | Should -Be $script:msg.WebTrialBusy
		$script:webBridge.Queue.Count | Should -Be 0
		$script:webRunning = ''
	}
}

#----------------------------------------------------------------------
# 個別ダウンロード(download_single.ps1)の、ブラウザー版GUIでのURL入力
#----------------------------------------------------------------------
Describe 'Read-WebGuiUrlInput' {
	BeforeAll {
		# download_single.ps1は読み込むと処理を開始するスクリプトのため、dot-sourceせず、関数の定義だけを取り出して使う
		$funcAst = (Get-TestScriptAst 'src/download_single.ps1').Find({ param ($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq 'Read-WebGuiUrlInput' }, $true)
		if (-not $funcAst) { throw 'Read-WebGuiUrlInput の定義が見つかりません' }
		. ([ScriptBlock]::Create($funcAst.Extent.Text))
		$funcAst = (Get-TestScriptAst 'src/download_single.ps1').Find({ param ($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq 'Show-SingleDownloadResult' }, $true)
		. ([ScriptBlock]::Create($funcAst.Extent.Text))
		function Complete-StartedDownload { $script:resultCounts += @($script:startedDownloads.Count) ; if ($script:startedDownloads.Count) { 'RESULT' } }
	}
	BeforeEach {
		Reset-TestWebGui
		$script:isDownloadStarted = $false
		$script:startedDownloads = [Ordered]@{}
		$script:resultCounts = @()
	}

	It '入力された文字列を、空白と改行で区切ったURLの配列にして返すこと' {
		Set-StrictMode -Version Latest
		$script:webBridge.Queue.Enqueue("  https://tver.jp/episodes/a`nhttps://tver.jp/episodes/b`r`n`thttps://example.com/c  ")
		$urls = Read-WebGuiUrlInput -Bridge $script:webBridge
		# 受け取ったあとは、入力待ちではない(ダウンロード中に、URLの入力欄を出さない)
		$script:webBridge.Pending | Should -BeFalse
		$urls | Should -Be @('https://tver.jp/episodes/a', 'https://tver.jp/episodes/b', 'https://example.com/c')
	}

	It '何も入力されずに終了が選ばれたら、空の配列を返すこと' {
		Set-StrictMode -Version Latest
		$script:webBridge.Queue.Enqueue('')
		@(Read-WebGuiUrlInput -Bridge $script:webBridge).Count | Should -Be 0
		$script:webBridge.Queue.Enqueue("  `n ")
		@(Read-WebGuiUrlInput -Bridge $script:webBridge).Count | Should -Be 0
	}

	It '入力されるまで待つこと' {
		Set-StrictMode -Version Latest
		# 入力待ちになったことを確かめてから、別のスレッドで入力する
		$job = Start-ThreadJob -ArgumentList $script:webBridge -ScriptBlock {
			while (!$args[0].Pending) { Start-Sleep -Milliseconds 20 }
			Start-Sleep -Milliseconds 500
			$args[0].Queue.Enqueue('https://tver.jp/episodes/late')
		}
		try {
			$watch = [System.Diagnostics.Stopwatch]::StartNew()
			Read-WebGuiUrlInput -Bridge $script:webBridge | Should -Be @('https://tver.jp/episodes/late')
			$watch.ElapsedMilliseconds | Should -BeGreaterThan 400
		} finally { Remove-Job -Job $job -Force }
	}

	It '画面からURLを付けて始めたときは、入力欄を出さずに、そのURLを使うこと' {
		Set-StrictMode -Version Latest
		Mock Start-Sleep { throw '入力を待ちました' }
		$script:webBridge.Queue.Enqueue('https://tver.jp/episodes/a')
		$script:webBridge.Queue.Enqueue('')
		Read-WebGuiUrlInput -Bridge $script:webBridge | Should -Be @('https://tver.jp/episodes/a')
		$script:webBridge.Pending | Should -BeFalse
		@(Read-WebGuiUrlInput -Bridge $script:webBridge).Count | Should -Be 0
	}

	It '待っている間に、始めたダウンロードがすべて終わったら、1回だけ通知すること' {
		Set-StrictMode -Version Latest
		$funcAst = (Get-TestScriptAst 'src/download_single.ps1').Find({ param ($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq 'Show-SingleDownloadToast' }, $true)
		. ([ScriptBlock]::Create($funcAst.Extent.Text))
		function Show-GeneralToast { Param ($Text1, $Text2) ; $script:toastTexts += @('{0}/{1}' -f $Text1, $Text2) }
		function Get-YtdlProcessCount { return $(if ($script:sleepCount -lt 60) { 1 } else { 0 }) }
		$script:toastTexts = @()
		$script:sleepCount = 0
		$script:isDownloadStarted = $true
		# 待つ代わりに回数を数え、200回目で入力する
		Mock Start-Sleep { $script:sleepCount++ ; if ($script:toastTexts.Count -and !$script:toastAt) { $script:toastAt = $script:sleepCount } ; if ($script:sleepCount -eq 200) { $script:webBridge.Queue.Enqueue('') } }
		$script:toastAt = 0
		Read-WebGuiUrlInput -Bridge $script:webBridge | Out-Null
		$script:toastTexts.Count | Should -Be 1
		$script:toastAt | Should -BeGreaterThan 60
		$script:isDownloadStarted | Should -BeFalse
	}

	It '始めたダウンロードがすべて終わったことを、続いている間は知らせず、終わってから画面に知らせること' {
		Set-StrictMode -Version Latest
		function Show-SingleDownloadToast { $script:isDownloadStarted = $false }
		function Get-YtdlProcessCount { return $(if ($script:sleepCount -lt 60) { 1 } else { 0 }) }
		$script:sleepCount = 0
		$script:finishedAt = 0
		$script:isDownloadStarted = $true
		# 前に終わった分の案内が残っていても、新しく始めたダウンロードが続いている間は消す
		$script:webBridge.Finished = $true
		Mock Start-Sleep { $script:sleepCount++ ; if ($script:webBridge.Finished -and !$script:finishedAt) { $script:finishedAt = $script:sleepCount } ; if ($script:sleepCount -eq 200) { $script:webBridge.Queue.Enqueue('not-url') } }
		Read-WebGuiUrlInput -Bridge $script:webBridge | Out-Null
		$script:finishedAt | Should -BeGreaterThan 60
		# URLではない文字を入れただけなら、ダウンロードは始まっていないので、案内を残す
		$script:sleepCount = 199
		Read-WebGuiUrlInput -Bridge $script:webBridge | Out-Null
		$script:webBridge.Finished | Should -BeTrue
	}

	It '待っている間に、始めたダウンロードがすべて終わったら、結果を1回だけ表示し、入力されたURLには混ぜず、次の分は数え直すこと' {
		Set-StrictMode -Version Latest
		function Show-SingleDownloadToast { $script:isDownloadStarted = $false }
		function Get-YtdlProcessCount { return 0 }
		Mock Write-Host {}
		$script:sleepCount = 0
		$script:isDownloadStarted = $true
		$script:startedDownloads['a'] = 1
		Mock Start-Sleep { $script:sleepCount++ ; if ($script:sleepCount -eq 100) { $script:webBridge.Queue.Enqueue('https://tver.jp/episodes/b') } }
		Read-WebGuiUrlInput -Bridge $script:webBridge | Should -Be @('https://tver.jp/episodes/b')
		$script:resultCounts | Should -Be @(1)
		Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter { $Object -eq 'RESULT' }
		$script:startedDownloads.Count | Should -Be 0
	}

	It 'ダウンロードを始めていなければ、終わったことを知らせないこと' {
		Set-StrictMode -Version Latest
		function Get-YtdlProcessCount { return 0 }
		$script:sleepCount = 0
		$script:isDownloadStarted = $false
		Mock Start-Sleep { $script:sleepCount++ ; if ($script:sleepCount -eq 60) { $script:webBridge.Queue.Enqueue('') } }
		Read-WebGuiUrlInput -Bridge $script:webBridge | Out-Null
		$script:webBridge.Finished | Should -BeFalse
	}
}

Describe 'GUIを起動したウィンドウの最小化' {
	BeforeEach {
		Reset-TestWebGui
		$script:guiMinimizeWindow = $true
	}
	AfterAll { Remove-Variable -Name guiMinimizeWindow -Scope Script -ErrorAction SilentlyContinue }

	It '設定が有効で、対応するOSの、出力を切り替えていないウィンドウだけを、最小化すること' {
		Set-StrictMode -Version Latest
		Test-WebWindowMinimizable -IsSupportedOS $true -IsRedirected $false | Should -BeTrue
		Test-WebWindowMinimizable -IsSupportedOS $false -IsRedirected $false | Should -BeFalse
		Test-WebWindowMinimizable -IsSupportedOS $true -IsRedirected $true | Should -BeFalse
		$script:guiMinimizeWindow = $false
		Test-WebWindowMinimizable -IsSupportedOS $true -IsRedirected $false | Should -BeFalse
		Remove-Variable -Name guiMinimizeWindow -Scope Script
		Test-WebWindowMinimizable -IsSupportedOS $true -IsRedirected $false | Should -BeFalse
	}

	It '最小化する・元に戻すための文字列を返すこと' {
		Set-StrictMode -Version Latest
		Get-WebWindowSequence | Should -BeExactly "`e[2t"
		Get-WebWindowSequence -Restore | Should -BeExactly "`e[1t"
	}

	It 'このPCの画面が動き始めたら、表示されたと判断すること。合言葉が違う要求や、ページを読んだだけでは、判断しないこと' {
		Set-StrictMode -Version Latest
		$script:webPageShown | Should -BeFalse
		(Invoke-WebRequestHandler -Request (New-TestWebRequest -Path '/')).Status | Should -Be 200
		(Invoke-WebRequestHandler -Request (New-TestWebRequest -Path '/api/state' -Token 'wrong')).Status | Should -Be 401
		$script:webPageShown | Should -BeFalse
		(Invoke-WebRequestHandler -Request (New-TestWebRequest -Path '/api/state')).Status | Should -Be 200
		$script:webPageShown | Should -BeTrue
	}
}

Describe 'Windowsの起動用のファイル' {
	BeforeAll {
		# 改行の種類も確かめるので、行に分けずに読む
		function script:Get-LauncherText {
			param ([Parameter(Mandatory = $true)][String]$RelativePath)
			return [System.IO.File]::ReadAllText((Join-Path $script:repoRoot $RelativePath))
		}
	}

	It 'win/TVerRec.cmd がブラウザー版GUIを起動すること' {
		Set-StrictMode -Version Latest
		$text = Get-LauncherText -RelativePath 'win/TVerRec.cmd'
		# cmd.exeが正しく読めるように、改行はすべてCRLF
		[Regex]::Matches($text, "(?<!`r)`n").Count | Should -Be 0
		@(($text -split "`r`n") -match 'gui_\w+\.ps1') | Should -Be @('pwsh -NoProfile -ExecutionPolicy Unrestricted -File "..\src\gui\gui_web.ps1" %*')
	}

	It 'ブラウザー版GUIのウィンドウの名前が、start_tverrec.cmd が探す名前(TVerRec)と同じでないこと' {
		Set-StrictMode -Version Latest
		# start_tverrec.cmd は、名前が「TVerRec」のウィンドウを探して、stop_tverrec.cmd が止める相手として記録する。
		# ブラウザー版GUIのウィンドウは、開いている間ずっと表示されるので、同じ名前にすると、GUIのほうを止めてしまう
		Get-LauncherText -RelativePath 'win/cui/start_tverrec.cmd' | Should -Match 'WINDOWTITLE eq TVerRec"'
		$titles = @(((Get-LauncherText -RelativePath 'win/TVerRec.cmd') -split "`r`n") -match '^title ')
		$titles | Should -Be @('title TVerRec GUI')
	}

	It '<name> の、文字コードをUTF8にした後の、実行される範囲のコメントに、日本語を書かないこと' -ForEach @(@{ name = 'win/TVerRec.cmd' }, @{ name = 'win/cui/stop_tverrec.cmd' }, @{ name = 'win/cui/a.download_bulk.cmd' }, @{ name = 'win/diagnose.cmd' }) {
		Set-StrictMode -Version Latest
		# cmd.exeは、UTF8の日本語の行のあとで読む位置を間違えて、コメントの途中からコマンドとして実行することがある(Windowsの実機で発生)。
		# 日本語の説明は、最後の exit より後ろ(実行されない範囲)に書く
		$lines = @((Get-LauncherText -RelativePath $name) -split "`r`n")
		$first = [Array]::IndexOf($lines, 'chcp 65001 > nul')
		$first | Should -BeGreaterThan 0
		$last = [Array]::FindLastIndex([String[]]$lines, [Predicate[String]] { param ($line) $line.Trim() -eq 'exit' })
		$last | Should -BeGreaterThan $first
		@($lines[$first..$last] -match '^\s*rem .*[^\x00-\x7F]') | Should -BeNullOrEmpty
		# 後ろに書いた説明は、すべてコメントであること
		@($lines[($last + 1)..($lines.Count - 1)] -notmatch '^(rem .*)?$') | Should -BeNullOrEmpty
	}

	It 'win/common.cmd の案内を、日本語の行の次に英語でも表示すること' {
		Set-StrictMode -Version Latest
		$lines = @((Get-LauncherText -RelativePath 'win/common.cmd') -split "`r`n").Trim()
		$japanese = @(0..($lines.Count - 1)).Where({ $lines[$_] -match '^echo .*[^\x00-\x7F]' })
		$japanese.Count | Should -Be 4
		# 「!」は遅延環境変数の展開で消え、「&」や「|」などは記号として解釈されるので、使わない
		foreach ($index in $japanese) { $lines[$index + 1] | Should -MatchExactly '^echo [A-Z][A-Za-z ,.]+\.$' -Because $lines[$index] }
	}

	It 'v3.4.x以前のTVerRec.cmdで開いたGUIを、更新後に閉じても、ブラウザー版GUIを起動せずに終了すること' {
		Set-StrictMode -Version Latest
		# cmd.exeは、バッチファイルを1行実行するたびに開き直して、覚えておいたバイト位置から続きを読む。
		# v3.4.x以前のTVerRec.cmdは、GUIを起動する行が602バイト目で終わるので、
		# GUIを開いたままTVerRecを更新して閉じると、新しいTVerRec.cmdの602バイトの後から実行される。そこを「終了」にしておく
		$utf8 = [System.Text.UTF8Encoding]::new($false)
		$web = [System.IO.File]::ReadAllBytes((Join-Path $script:repoRoot 'win/TVerRec.cmd'))
		$before = $utf8.GetString($web, 0, 602)
		$after = $utf8.GetString($web, 602, $web.Length - 602)
		$before.EndsWith("`r`n") | Should -BeTrue -Because '602バイトの後が、行の先頭であること'
		($after -split "`r`n")[0] | Should -Be 'if not defined tverrecWebGui exit'
		# 新しく起動したときは、目印の変数があるので、そのまま先へ進んでブラウザー版GUIを起動する
		@(($before -split "`r`n") -eq 'set tverrecWebGui=1').Count | Should -Be 1
		$before | Should -Not -Match 'gui_web\.ps1'
		$after | Should -Match 'gui_web\.ps1'
	}
}

Describe '運営からのお知らせ' {
	BeforeEach {
		$script:noticeFilePath = Join-Path $TestDrive ('notice-{0}.json' -f [Guid]::NewGuid().ToString('N'))
		$script:disableCheckNotice = $false
		$script:preferredLanguage = 'ja-JP'
		$json = '{"notices":[{"id":"n1","level":"critical","title":{"ja":"TVerの変更で動きません"},"body":{"ja":"更新してください"},"url":"https://github.com/dongaba/TVerRec/releases"},{"id":"n2","level":"info","title":{"ja":"別のお知らせ"}}]}'
		Update-TVerRecNoticeCache -Path $script:noticeFilePath -Fetch { $json }.GetNewClosure() | Out-Null
		Mock Start-ThreadJob { }
	}
	AfterEach { $script:preferredLanguage = '' ; $script:noticeFilePath = '' }

	It '画面の状態に、お知らせを入れて返すこと' {
		$notices = @((Invoke-TestWebApi -Path '/api/state').Data.notices)
		$notices.id | Should -Be @('n1', 'n2')
		$notices[0].level | Should -Be 'critical'
		$notices[0].title | Should -Be 'TVerの変更で動きません'
		$notices[0].url | Should -Be 'https://github.com/dongaba/TVerRec/releases'
		Should -Invoke Start-ThreadJob -Times 0 -Exactly
	}

	It '画面で閉じたお知らせは、返さなくなること' {
		(Invoke-TestWebApi -Method 'POST' -Path '/api/notice' -Body @{ id = 'n1' }).Status | Should -Be 200
		@((Invoke-TestWebApi -Path '/api/state').Data.notices).id | Should -Be @('n2')
		(Invoke-TestWebApi -Method 'POST' -Path '/api/notice' -Body @{ id = @('x') }).Status | Should -Be 400
	}

	It '前に取得してから時間が過ぎていれば、画面を止めずに、裏で取得し直すこと' {
		$cache = Read-TVerRecNoticeCache -Path $script:noticeFilePath
		$cache.nextCheckAt = [DateTime]::Now.AddMinutes(-1)
		Write-TVerRecNoticeCache -Path $script:noticeFilePath -Cache $cache
		$script:webNotice.At = [DateTime]::MinValue
		@(Get-WebNotice).Count | Should -Be 2
		Should -Invoke Start-ThreadJob -Times 1 -Exactly
	}

	It 'お知らせの確認を無効にしているときは、何も返さず、取得もしないこと' {
		$script:disableCheckNotice = $true
		$cache = Read-TVerRecNoticeCache -Path $script:noticeFilePath
		$cache.nextCheckAt = [DateTime]::MinValue
		Write-TVerRecNoticeCache -Path $script:noticeFilePath -Cache $cache
		@((Invoke-TestWebApi -Path '/api/state').Data.notices).Count | Should -Be 0
		Should -Invoke Start-ThreadJob -Times 0 -Exactly
	}
}

Describe 'ダウンロードの失敗が続いたときの案内' {
	BeforeEach {
		Reset-TestWebGui
		$script:noticeFilePath = ''
		$script:disableCheckNotice = $true
		$script:downloadFailureFilePath = Join-Path $TestDrive ('failure-{0}.json' -f [Guid]::NewGuid().ToString('N'))
		$script:preferredYoutubedl = 'yt-dlp'
		$script:disableUpdateYoutubedl = $false
		$script:webNotice.At = [DateTime]::MinValue
		Mock Start-WebJob { 'started' }
		Mock Set-WebProposedSetting { '' }
		Mock Get-WebSettingSchema { [Ordered]@{ items = @([Ordered]@{ name = 'preferredYoutubedl' ; label = '取得元' ; value = [String]$script:preferredYoutubedl }) ; overrides = @() ; schedule = @{} } }
	}
	AfterEach { $script:downloadFailureFilePath = '' ; $script:webNotice.At = [DateTime]::MinValue ; $script:webRunning = '' }

	It '4本までは何も出さず、5本続いたら案内を出すこと(お知らせの確認が無効でも)' {
		Save-DownloadFailureCount -Count 4
		@((Invoke-TestWebApi -Path '/api/state').Data.notices).Count | Should -Be 0
		Save-DownloadFailureCount -Count 5
		$script:webNotice.At = [DateTime]::MinValue
		$notice = @((Invoke-TestWebApi -Path '/api/state').Data.notices)
		$notice.Count | Should -Be 1
		$notice[0].id | Should -Be 'download-failure'
		$notice[0].title | Should -Match '5'
	}
	It '自動アップデートが<auto>、取得元が<kind>なら、ボタンは「<names>」にすること' -ForEach @(
		@{ auto = '有効' ; disabled = $false ; kind = 'yt-dlp' ; names = 'nightly' }
		@{ auto = '有効' ; disabled = $false ; kind = 'yt-dlp-nightly' ; names = '' }
		@{ auto = '無効' ; disabled = $true ; kind = 'yt-dlp' ; names = 'update nightly' }
		@{ auto = '無効' ; disabled = $true ; kind = 'yt-dlp-nightly' ; names = 'update' }
	) {
		$script:disableUpdateYoutubedl = $disabled
		$script:preferredYoutubedl = $kind
		Save-DownloadFailureCount -Count 5
		$notice = @((Invoke-TestWebApi -Path '/api/state').Data.notices)[0]
		(@($notice.actions).ForEach({ $_.name }) -join ' ') | Should -Be $names
		$notice.body | Should -Not -BeNullOrEmpty
	}
	It '閉じると0本に戻り、また5本続くまで出さないこと' {
		Save-DownloadFailureCount -Count 6
		(Invoke-TestWebApi -Method 'POST' -Path '/api/notice' -Body @{ id = 'download-failure' }).Status | Should -Be 200
		Read-DownloadFailureCount | Should -Be 0
		@((Invoke-TestWebApi -Path '/api/state').Data.notices).Count | Should -Be 0
	}
	It '開発版に切り替えると、取得元の設定だけを変え、自動アップデートが有効なら、処理は始めないこと' {
		Save-DownloadFailureCount -Count 5
		$script:webRunning = 'btnLoop'
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/ytdl' -Body @{ name = 'nightly' }
		$response.Status | Should -Be 200
		$response.Data.message | Should -Not -BeNullOrEmpty
		Should -Invoke Set-WebProposedSetting -Times 1 -Exactly -ParameterFilter { ($Change.Count -eq 1) -and ($Change[0].name -eq 'preferredYoutubedl') -and ($Change[0].from -eq 'yt-dlp') -and ($Change[0].to -eq 'yt-dlp-nightly') }
		Should -Invoke Start-WebJob -Times 0 -Exactly
		Read-DownloadFailureCount | Should -Be 0
	}
	It '自動アップデートが無効なら、yt-dlpの更新を始めること(<name>)' -ForEach @(@{ name = 'update' ; change = 0 }, @{ name = 'nightly' ; change = 1 }) {
		$script:disableUpdateYoutubedl = $true
		(Invoke-TestWebApi -Method 'POST' -Path '/api/ytdl' -Body @{ name = $name }).Status | Should -Be 200
		Should -Invoke Start-WebJob -Times 1 -Exactly -ParameterFilter { $Name -eq 'ytdlUpdate' }
		Should -Invoke Set-WebProposedSetting -Times $change -Exactly
	}
	It 'yt-dlpの更新を始めただけでは、案内を消さないこと(<name>)' -ForEach @(@{ name = 'update' }, @{ name = 'nightly' }) {
		$script:disableUpdateYoutubedl = $true
		Save-DownloadFailureCount -Count 5
		(Invoke-TestWebApi -Method 'POST' -Path '/api/ytdl' -Body @{ name = $name }).Status | Should -Be 200
		Read-DownloadFailureCount | Should -Be 5
	}
	It '<name>が<result>で終わったら、続けて失敗した本数は<expected>本になること' -ForEach @(
		@{ name = 'ytdlUpdate' ; result = '成功' ; fail = $false ; force = $false ; expected = 0 }
		@{ name = 'ytdlUpdate' ; result = '失敗' ; fail = $true ; force = $false ; expected = 5 }
		@{ name = 'ytdlUpdate' ; result = '強制停止' ; fail = $false ; force = $true ; expected = 5 }
		@{ name = 'btnValidate' ; result = '成功' ; fail = $false ; force = $false ; expected = 5 }
	) {
		Mock Stop-SleepPrevention {}
		Save-DownloadFailureCount -Count 5
		$script:webRunning = $name
		$script:webForceStopRequested = $force
		$script:webJob = Start-ThreadJob -ArgumentList $fail -ScriptBlock { if ($args[0]) { throw 'x' } }
		Wait-Job -Job $script:webJob | Out-Null
		Update-WebJobState
		$script:webRunning | Should -Be ''
		Read-DownloadFailureCount | Should -Be $expected
	}
	It '自動アップデートが無効で、ほかの処理の実行中なら、設定も変えずに断ること' {
		$script:disableUpdateYoutubedl = $true
		$script:webRunning = 'btnBulk'
		Save-DownloadFailureCount -Count 5
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/ytdl' -Body @{ name = 'nightly' }
		$response.Status | Should -Be 409
		$response.Data.error | Should -Be $script:msg.WebYtdlBusy
		Should -Invoke Set-WebProposedSetting -Times 0 -Exactly
		Read-DownloadFailureCount | Should -Be 5
	}
	It '設定を保存できなければ、理由を返し、案内を残すこと' {
		Mock Set-WebProposedSetting { '保存できません' }
		Save-DownloadFailureCount -Count 5
		$response = Invoke-TestWebApi -Method 'POST' -Path '/api/ytdl' -Body @{ name = 'nightly' }
		$response.Status | Should -Be 409
		$response.Data.error | Should -Be '保存できません'
		Read-DownloadFailureCount | Should -Be 5
	}
	It '知らない操作は、断ること' {
		(Invoke-TestWebApi -Method 'POST' -Path '/api/ytdl' -Body @{ name = 'x' }).Status | Should -Be 400
	}
	It '控えが<name>なら、0本とすること' -ForEach @(@{ name = '壊れている' ; text = 'broken' }, @{ name = '数でない' ; text = '{"count":"x"}' }, @{ name = '負の数' ; text = '{"count":-3}' }) {
		Set-Content -LiteralPath $script:downloadFailureFilePath -Value $text
		Read-DownloadFailureCount | Should -Be 0
	}
}

Describe '新しい版のお知らせ' {
	BeforeEach {
		$script:unSaved = $script:appVersion
		$script:appVersion = '4.0.0'
		$script:preferredLanguage = 'ja-JP'
		$script:disableCheckNotice = $false
		$script:disableCheckTVerRecUpdate = $false
		$name = [Guid]::NewGuid().ToString('N')
		$script:noticeFilePath = Join-Path $TestDrive ('notice-{0}.json' -f $name)
		$script:updateCheckFilePath = Join-Path $TestDrive ('update-{0}.json' -f $name)
		Update-TVerRecNoticeCache -Path $script:noticeFilePath -Fetch { '{"notices":[{"id":"n1","level":"info","title":{"ja":"お知らせ"}}]}' } | Out-Null
		Save-TVerRecUpdateCheck -Path $script:updateCheckFilePath -Tag 'v4.0.1'
		$script:webNotice.At = [DateTime]::MinValue
		Mock Start-ThreadJob { }
	}
	AfterEach { $script:appVersion = $script:unSaved ; $script:preferredLanguage = '' ; $script:noticeFilePath = '' ; $script:updateCheckFilePath = '' }

	It '新しい版が公開されていれば、運営からのお知らせの後に、版と更新の方法とリンクを返すこと' {
		Mock Get-TVerRecNoticePlatform { 'windows' }
		$notices = @((Invoke-TestWebApi -Path '/api/state').Data.notices)
		$notices.id | Should -Be @('n1', 'tverrec-update-v4.0.1')
		$notices[1].level | Should -Be 'update'
		$notices[1].title | Should -Match '4\.0\.1.*4\.0\.0'
		$notices[1].body | Should -Match 'win/update_tverrec\.cmd'
		$notices[1].url | Should -Be 'https://github.com/dongaba/TVerRec/releases/tag/v4.0.1'
	}

	It 'OSに合った更新の方法を返すこと(<Platform>)' -ForEach @(@{ Platform = 'macos' ; Expected = 'unix/update_tverrec\.sh' } ; @{ Platform = 'docker' ; Expected = 'コンテナ' }) {
		Mock Get-TVerRecNoticePlatform { $Platform }
		(Get-TVerRecUpdateNotice).body | Should -Match $Expected
	}

	It '同じ版、古い版、読めない控えのときは、返さないこと(<Tag>)' -ForEach @(@{ Tag = 'v4.0.0' } ; @{ Tag = 'v3.4.9' } ; @{ Tag = '"><script>' } ; @{ Tag = '' }) {
		Save-TVerRecUpdateCheck -Path $script:updateCheckFilePath -Tag $Tag
		Get-TVerRecUpdateNotice | Should -BeNullOrEmpty
		Set-Content -LiteralPath $script:updateCheckFilePath -Value 'broken'
		Get-TVerRecUpdateNotice | Should -BeNullOrEmpty
	}

	It '閉じた版は返さず、さらに新しい版が公開されたら、また返すこと' {
		(Invoke-TestWebApi -Method 'POST' -Path '/api/notice' -Body @{ id = 'tverrec-update-v4.0.1' }).Status | Should -Be 200
		@((Invoke-TestWebApi -Path '/api/state').Data.notices).id | Should -Be @('n1')
		# 同じ版をもう一度確認しても、閉じたことを忘れない
		Save-TVerRecUpdateCheck -Path $script:updateCheckFilePath -Tag 'v4.0.1'
		Get-TVerRecUpdateNotice | Should -BeNullOrEmpty
		Save-TVerRecUpdateCheck -Path $script:updateCheckFilePath -Tag 'v4.0.2'
		(Get-TVerRecUpdateNotice).id | Should -Be 'tverrec-update-v4.0.2'
	}

	It '運営からのお知らせだけを無効にしても、新しい版は知らせ、閉じられること' {
		$script:disableCheckNotice = $true
		@((Invoke-TestWebApi -Path '/api/state').Data.notices).id | Should -Be @('tverrec-update-v4.0.1')
		Hide-WebNotice -Id 'tverrec-update-v4.0.1'
		@(Get-WebNotice).Count | Should -Be 0
		Should -Invoke Start-ThreadJob -Times 0 -Exactly
	}

	It '新しい版の確認を無効にしているときは、新しい版だけを返さないこと' {
		$script:disableCheckTVerRecUpdate = $true
		@((Invoke-TestWebApi -Path '/api/state').Data.notices).id | Should -Be @('n1')
	}
}
