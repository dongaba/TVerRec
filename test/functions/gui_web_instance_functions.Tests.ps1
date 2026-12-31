Import-Module Pester -MinimumVersion 6.0

# * ブラウザー版GUIは、Windowsの実機では、まだ動作を確認していない(gui_web_functions.Tests.ps1と同じ)。
#   このため、このファイルのテストも、Windowsでは実行しない(各Describeの -Skip:$IsWindows)。実機で確認できたら外す

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$script:targetFile = Join-Path $script:repoRoot 'src/gui/gui_web_instance_functions.ps1'
	Write-Host ('　テスト対象: {0}' -f $script:targetFile)
	# テスト対象のファイルは、initialize.ps1より前に読み込まれる。使える変数は、gui_web.ps1が最初に決めるフォルダ($script:scriptRoot)だけ
	$script:realScriptRoot = Convert-Path (Join-Path $script:repoRoot 'src')
	$script:scriptRoot = $script:realScriptRoot
	. $script:targetFile
	Write-Host ('　テスト対象の関数を読み込みました')
	$script:tiLangFile = Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json
	# 合言葉と同じ形(16進数の小文字で、64文字)
	$script:tiToken = 'ab' * 32

	# テスト対象のファイルだけを読み込んだ、別の実行環境(initialize.ps1を読み込む前と同じ状態)で、関数を呼び出す
	# 確認の関数は、応答が返るまで戻らないので、待ち受けがあるときは、そのあいだ、待ち受け側の処理を繰り返す
	function script:Invoke-TestInstanceCommand {
		Param ([String]$Command, [Hashtable]$Arguments = @{}, $Listener = $null)
		$job = Start-ThreadJob -ScriptBlock {
			Param ($functionFile, $scriptRoot, $command, $arguments)
			Set-StrictMode -Version Latest
			$script:scriptRoot = $scriptRoot
			. $functionFile
			& $command @arguments
		} -ArgumentList $script:targetFile, $script:scriptRoot, $Command, $Arguments
		try {
			$deadline = [DateTime]::UtcNow.AddSeconds(30)
			while (($job.State -in @('NotStarted', 'Running')) -and ([DateTime]::UtcNow -lt $deadline)) {
				if ($null -ne $Listener) { Invoke-WebPendingRequest -Listener $Listener -WaitMs 50 | Out-Null } else { Start-Sleep -Milliseconds 50 }
			}
			$job.State | Should -Be 'Completed' -Because '別の実行環境での呼び出しが、エラーにならずに終わること'
			return (Receive-Job -Job $job)
		} finally { Remove-Job -Job $job -Force }
	}
}

#----------------------------------------------------------------------
# 起動中のGUIの情報の保存と読み込み
#----------------------------------------------------------------------
Describe '起動中のGUIの情報' -Skip:$IsWindows {
	BeforeEach {
		$script:scriptRoot = $script:realScriptRoot
		# テストでは、実際のユーザーのフォルダの代わりに、テスト用のフォルダを置き場所にする
		$script:tiBase = Join-Path $TestDrive ('local{0}' -f [Guid]::NewGuid().ToString('N'))
		$script:tiPath = Get-WebInstanceFilePath -BaseDir $script:tiBase
	}

	It '置き場所は、TVerRecのフォルダごとに決まった名前になること' {
		Set-StrictMode -Version Latest
		$script:tiPath | Should -Match ('^{0}[\\/]gui-[0-9a-f]{{16}}\.json$' -f [RegEx]::Escape((Join-Path $script:tiBase 'TVerRec')))
		Get-WebInstanceFilePath -BaseDir $script:tiBase | Should -Be $script:tiPath -Because '同じフォルダのTVerRecは、同じ情報を見る'
		$script:scriptRoot = '{0}/' -f $script:realScriptRoot.TrimEnd('/')
		Get-WebInstanceFilePath -BaseDir $script:tiBase | Should -Be $script:tiPath -Because '末尾の区切り文字の有無で、変わらない'
		$script:scriptRoot = Join-Path $TestDrive 'another/src'
		Get-WebInstanceFilePath -BaseDir $script:tiBase | Should -Not -Be $script:tiPath -Because '別のフォルダのTVerRecとは、取り違えない'
	}

	It '既定の置き場所は、このPCのユーザーのフォルダの下で、TVerRecのフォルダ(共有していることがある)の中ではないこと' {
		Set-StrictMode -Version Latest
		$localData = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData, [Environment+SpecialFolderOption]::DoNotVerify)
		$default = Get-WebInstanceFilePath
		$default | Should -BeLike (Join-Path $localData 'TVerRec' 'gui-*.json')
		$default.StartsWith($script:repoRoot) | Should -BeFalse
		Get-WebInstanceFilePath -BaseDir '' | Should -Be '' -Because '置き場所が決まらない環境では、情報を残さない'
	}

	It '置き場所を決められないとき(TVerRecのフォルダが分からない)は、例外にせず、情報が無いものとして扱うこと(起動を止めない)' {
		Set-StrictMode -Version Latest
		Remove-Variable -Name scriptRoot -Scope Script
		try {
			Get-WebInstanceFilePath -BaseDir $script:tiBase | Should -Be ''
			Find-WebRunningInstance | Should -BeNullOrEmpty
			Save-WebInstanceInfo -Port 8765 -Token $script:tiToken | Should -BeFalse
			{ Remove-WebInstanceInfo -Token $script:tiToken } | Should -Not -Throw
		} finally { $script:scriptRoot = $script:realScriptRoot }
	}

	It '保存した情報を読むと、ポート番号・合言葉・言語と、合言葉付きのURLが返ること' {
		Set-StrictMode -Version Latest
		Save-WebInstanceInfo -Port 8765 -Token $script:tiToken -Language 'ja-JP' -Path $script:tiPath | Should -BeTrue
		$info = Get-WebInstanceInfo -Path $script:tiPath
		$info.Port | Should -Be 8765
		$info.Token | Should -BeExactly $script:tiToken
		$info.Language | Should -BeExactly 'ja-JP'
		$info.Url | Should -BeExactly ('http://127.0.0.1:8765/?token={0}' -f $script:tiToken)
	}

	It '保存した情報(合言葉を含む)は、ほかのユーザーが読めないこと' {
		Set-StrictMode -Version Latest
		Save-WebInstanceInfo -Port 8765 -Token $script:tiToken -Path $script:tiPath | Should -BeTrue
		(Get-Item -LiteralPath $script:tiPath).UnixMode | Should -Be '-rw-------'
		(Get-Item -LiteralPath (Split-Path -Parent -Path $script:tiPath)).UnixMode | Should -Be 'drwx------'
	}

	It '保存し直すと、新しい情報に置き換わること(後から起動したものを開く)' {
		Set-StrictMode -Version Latest
		Save-WebInstanceInfo -Port 8765 -Token ('1' * 64) -Path $script:tiPath | Should -BeTrue
		Save-WebInstanceInfo -Port 8766 -Token ('2' * 64) -Path $script:tiPath | Should -BeTrue
		$info = Get-WebInstanceInfo -Path $script:tiPath
		$info.Port | Should -Be 8766
		$info.Token | Should -BeExactly ('2' * 64)
		(Get-Item -LiteralPath $script:tiPath).UnixMode | Should -Be '-rw-------'
	}

	It '置き場所が決まらないときや、書き込めないときは、例外にせず、$falseを返すこと(起動は続ける)' {
		Set-StrictMode -Version Latest
		Save-WebInstanceInfo -Port 8765 -Token $script:tiToken -Path '' | Should -BeFalse
		# フォルダを作る場所に、同じ名前のファイルがある
		$blocker = Join-Path $TestDrive ('blocker{0}' -f [Guid]::NewGuid().ToString('N'))
		Set-Content -LiteralPath $blocker -Value 'x'
		Save-WebInstanceInfo -Port 8765 -Token $script:tiToken -Path (Join-Path $blocker 'TVerRec/gui-0000000000000000.json') | Should -BeFalse
	}

	It '情報が無い・壊れている・値が想定外のときは、$nullを返すこと: <name>' -ForEach @(
		@{ name = 'ファイルが無い' ; content = $null }
		@{ name = '空のファイル' ; content = '' }
		@{ name = 'JSONでない' ; content = 'http://127.0.0.1:8765/?token=x' }
		@{ name = '項目が足りない' ; content = '{"port":8765}' }
		@{ name = 'ポート番号が範囲外' ; content = '{{"port":70000,"token":"{0}"}}' -f ('a' * 64) }
		@{ name = 'ポート番号が0' ; content = '{{"port":0,"token":"{0}"}}' -f ('a' * 64) }
		@{ name = 'ポート番号が数でない' ; content = '{{"port":"8765@example.com","token":"{0}"}}' -f ('a' * 64) }
		@{ name = 'ポート番号の後ろに改行がある' ; content = '{{"port":"8765\n","token":"{0}"}}' -f ('a' * 64) }
		@{ name = '合言葉の長さが違う' ; content = '{"port":8765,"token":"abc"}' }
		@{ name = '合言葉に、URLの区切りになる文字がある' ; content = '{{"port":8765,"token":"{0}&x=1"}}' -f ('a' * 60) }
		@{ name = '合言葉が大文字' ; content = '{{"port":8765,"token":"{0}"}}' -f ('A' * 64) }
		@{ name = '合言葉の後ろに改行がある' ; content = '{{"port":8765,"token":"{0}\n"}}' -f ('a' * 64) }
	) {
		Set-StrictMode -Version Latest
		if ($null -ne $content) {
			New-Item -ItemType Directory -Path (Split-Path -Parent -Path $script:tiPath) -Force | Out-Null
			[System.IO.File]::WriteAllText($script:tiPath, $content)
		}
		Get-WebInstanceInfo -Path $script:tiPath | Should -BeNullOrEmpty
	}

	It '言語が無い・想定外の形のときは、言語を空として、情報を返すこと: <name>' -ForEach @(
		@{ name = '言語の項目が無い' ; language = $null }
		@{ name = 'フォルダの区切りを含む' ; language = '../../x' }
		@{ name = '長すぎる' ; language = ('a' * 40) }
	) {
		Set-StrictMode -Version Latest
		$data = [Ordered]@{ port = 8765 ; token = $script:tiToken }
		if ($null -ne $language) { $data['language'] = $language }
		New-Item -ItemType Directory -Path (Split-Path -Parent -Path $script:tiPath) -Force | Out-Null
		[System.IO.File]::WriteAllText($script:tiPath, ($data | ConvertTo-Json -Compress))
		$info = Get-WebInstanceInfo -Path $script:tiPath
		$info.Port | Should -Be 8765
		$info.Language | Should -BeExactly ''
	}

	It '置き場所が決まらないときは、情報が無いものとして扱うこと' {
		Set-StrictMode -Version Latest
		Get-WebInstanceInfo -Path '' | Should -BeNullOrEmpty
		{ Remove-WebInstanceInfo -Token $script:tiToken -Path '' } | Should -Not -Throw
	}

	It '終了時は、自分の情報だけを消すこと(後から起動した別のものの情報は、残す)' {
		Set-StrictMode -Version Latest
		Save-WebInstanceInfo -Port 8765 -Token $script:tiToken -Path $script:tiPath | Should -BeTrue
		Remove-WebInstanceInfo -Token ('0' * 64) -Path $script:tiPath
		Test-Path -LiteralPath $script:tiPath | Should -BeTrue -Because '合言葉が違えば、ほかの起動のものなので消さない'
		Remove-WebInstanceInfo -Token $script:tiToken -Path $script:tiPath
		Test-Path -LiteralPath $script:tiPath | Should -BeFalse
		{ Remove-WebInstanceInfo -Token $script:tiToken -Path $script:tiPath } | Should -Not -Throw -Because '情報が無くても、終了処理を止めない'
	}
}

#----------------------------------------------------------------------
# 開き直すときに表示するメッセージ
#----------------------------------------------------------------------
Describe 'Get-WebInstanceMessage' -Skip:$IsWindows {
	BeforeEach { $script:scriptRoot = $script:realScriptRoot }

	It '起動中のGUIと同じ言語のメッセージを返すこと: <_>' -ForEach @('ja-JP', 'en-US') {
		Set-StrictMode -Version Latest
		$messages = Get-WebInstanceMessage -Language $_
		$messages.WebGuiAlreadyRunning | Should -BeExactly $script:tiLangFile.$_.WebGuiAlreadyRunning
		$messages.WebGuiOpenManually | Should -BeExactly $script:tiLangFile.$_.WebGuiOpenManually
		$messages.WebGuiAlreadyRunning | Should -Not -BeNullOrEmpty
	}

	It '開き直すときのメッセージに、起動し直す方法(画面の終了ボタンの名前)が入っていること: <_>' -ForEach @('ja-JP', 'en-US') {
		Set-StrictMode -Version Latest
		$exitButton = [String]$script:tiLangFile.$_.btnExit
		$exitButton | Should -Not -BeNullOrEmpty
		(Get-WebInstanceMessage -Language $_).WebGuiAlreadyRunning | Should -CMatch ([Regex]::Escape($exitButton)) -Because '更新の後などに、起動中のGUIを終了してから起動し直す方法が分かるように'
	}

	It '言語が分からないときは、OSの言語のメッセージを返すこと。メッセージに無い言語なら、英語にすること: <_>' -ForEach @('', 'xx-XX') {
		Set-StrictMode -Version Latest
		$osLanguage = [System.Globalization.CultureInfo]::CurrentUICulture.Name
		$expected = if ($osLanguage -in $script:tiLangFile.PSObject.Properties.Name) { $osLanguage } else { 'en-US' }
		(Get-WebInstanceMessage -Language $_).WebGuiAlreadyRunning | Should -BeExactly $script:tiLangFile.$expected.WebGuiAlreadyRunning
	}
}

#----------------------------------------------------------------------
# 保存してある情報のGUIが、今も起動しているかどうかの確認
#----------------------------------------------------------------------
Describe '起動中かどうかの確認' -Skip:$IsWindows {
	BeforeAll {
		# 待ち受けには、本物(gui_web_functions.ps1)を使う。そのために要る変数だけを用意する
		$script:msg = $script:tiLangFile.'ja-JP'
		$script:ytdlPath = '/opt/tverrec/bin/yt-dlp'
		$script:ffmpegPath = '/opt/tverrec/bin/ffmpeg'
		$script:ffprobePath = '/opt/tverrec/bin/ffprobe'
		. (Join-Path $script:repoRoot 'src/gui/gui_web_functions.ps1')
		. (Join-Path $script:repoRoot 'src/gui/gui_web_video_functions.ps1')
		. (Join-Path $script:repoRoot 'src/gui/gui_web_remote_functions.ps1')
		. (Join-Path $script:repoRoot 'src/gui/gui_web_tailscale_functions.ps1')
		. (Join-Path $script:repoRoot 'src/gui/gui_web_assist_functions.ps1')
		. (Join-Path $script:repoRoot 'src/gui/gui_web_library_functions.ps1')
		. (Join-Path $script:repoRoot 'src/gui/gui_web_player_functions.ps1')
	}
	BeforeEach {
		$script:scriptRoot = $script:realScriptRoot
		$script:confDir = Join-Path $TestDrive ('conf{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:confDir | Out-Null
		$script:tiBase = Join-Path $TestDrive ('local{0}' -f [Guid]::NewGuid().ToString('N'))
		$script:tiPath = Get-WebInstanceFilePath -BaseDir $script:tiBase
		Initialize-WebGuiState
		$script:tiWeb = Start-WebListener -Port (Get-Random -Minimum 20000 -Maximum 50000)
	}
	AfterEach { Stop-WebGui -Listener $script:tiWeb.Listener }

	It '起動中で、合言葉が合っていれば、$trueを返すこと' {
		Set-StrictMode -Version Latest
		Invoke-TestInstanceCommand -Command 'Test-WebInstanceAlive' -Arguments @{ Port = $script:tiWeb.Port ; Token = $script:webToken } -Listener $script:tiWeb.Listener | Should -BeTrue
	}

	It '合言葉が違えば(同じポート番号で、別のTVerRecが起動している)、$falseを返すこと' {
		Set-StrictMode -Version Latest
		Invoke-TestInstanceCommand -Command 'Test-WebInstanceAlive' -Arguments @{ Port = $script:tiWeb.Port ; Token = ('0' * 64) } -Listener $script:tiWeb.Listener | Should -BeFalse
	}

	It '待ち受けが無ければ(前回、情報を消さずに終了した)、$falseを返すこと' {
		Set-StrictMode -Version Latest
		$port = $script:tiWeb.Port
		Stop-WebGui -Listener $script:tiWeb.Listener
		Test-WebInstanceAlive -Port $port -Token $script:webToken | Should -BeFalse
	}

	It '応答が返らなければ(固まっている)、待ち時間が過ぎたところで、$falseを返すこと' {
		Set-StrictMode -Version Latest
		$watch = [System.Diagnostics.Stopwatch]::StartNew()
		# 待ち受け側の処理をしないので、接続はできるが、応答は返らない
		Test-WebInstanceAlive -Port $script:tiWeb.Port -Token $script:webToken -TimeoutMs 300 | Should -BeFalse
		$watch.Elapsed.TotalSeconds | Should -BeLessThan 10
	}

	It '起動中のものがあれば、その情報を返すこと。開くURLは、起動時に表示したものと同じであること' {
		Set-StrictMode -Version Latest
		Save-WebInstanceInfo -Port $script:tiWeb.Port -Token $script:webToken -Language 'en-US' -Path $script:tiPath | Should -BeTrue
		$found = Invoke-TestInstanceCommand -Command 'Find-WebRunningInstance' -Arguments @{ Path = $script:tiPath } -Listener $script:tiWeb.Listener
		$found.Port | Should -Be $script:tiWeb.Port
		$found.Language | Should -BeExactly 'en-US'
		$found.Url | Should -BeExactly $script:tiWeb.Url
	}

	It '情報が残っていても、終了していれば、$nullを返すこと(普通に起動する)' {
		Set-StrictMode -Version Latest
		Save-WebInstanceInfo -Port $script:tiWeb.Port -Token $script:webToken -Path $script:tiPath | Should -BeTrue
		Stop-WebGui -Listener $script:tiWeb.Listener
		Find-WebRunningInstance -Path $script:tiPath | Should -BeNullOrEmpty
	}

	It '情報が無ければ、通信で確かめずに、$nullを返すこと' {
		Set-StrictMode -Version Latest
		Mock Test-WebInstanceAlive { $true }
		Find-WebRunningInstance -Path $script:tiPath | Should -BeNullOrEmpty
		Should -Invoke Test-WebInstanceAlive -Times 0 -Exactly
	}
}

#----------------------------------------------------------------------
# initialize.ps1より前に使えること、起動スクリプトでの使い方
#----------------------------------------------------------------------
Describe '起動スクリプト(gui_web.ps1)での使い方' -Skip:$IsWindows {
	BeforeAll {
		$script:tiMain = Get-Content -LiteralPath (Join-Path $script:repoRoot 'src/gui/gui_web.ps1') -Raw -Encoding UTF8
		$script:tiSource = Get-Content -LiteralPath $script:targetFile -Raw -Encoding UTF8
	}
	BeforeEach { $script:scriptRoot = $script:realScriptRoot }

	It 'このファイルの関数は、initialize.ps1が用意する変数(メッセージや設定)を使わないこと' {
		Set-StrictMode -Version Latest
		$variables = @([RegEx]::Matches($script:tiSource, '\$script:(\w+)').ForEach({ $_.Groups[1].Value }) | Sort-Object -Unique)
		$variables | Should -Be @('scriptRoot') -Because '初期化(更新の確認など)より前に、起動中かどうかを確かめるため'
	}

	It 'このファイルだけを読み込んだ状態で、置き場所とメッセージを取得でき、情報が無ければ「起動していない」と分かること' {
		Set-StrictMode -Version Latest
		Invoke-TestInstanceCommand -Command 'Get-WebInstanceFilePath' | Should -Be (Get-WebInstanceFilePath)
		(Invoke-TestInstanceCommand -Command 'Get-WebInstanceMessage' -Arguments @{ Language = 'ja-JP' }).WebGuiAlreadyRunning | Should -BeExactly $script:tiLangFile.'ja-JP'.WebGuiAlreadyRunning
		$missing = Join-Path $TestDrive ('none{0}/TVerRec/gui-0000000000000000.json' -f [Guid]::NewGuid().ToString('N'))
		Invoke-TestInstanceCommand -Command 'Find-WebRunningInstance' -Arguments @{ Path = $missing } | Should -BeNullOrEmpty
	}

	It '起動中のものがあるかを、初期化(initialize.ps1)と待ち受けの開始より前に確かめること' {
		Set-StrictMode -Version Latest
		$load = $script:tiMain.IndexOf("'../src/gui/gui_web_instance_functions.ps1'")
		$find = $script:tiMain.IndexOf('Find-WebRunningInstance')
		$initialize = $script:tiMain.IndexOf("'../src/functions/initialize.ps1'")
		$listen = $script:tiMain.IndexOf('Start-WebListener -Port')
		$load | Should -BeGreaterThan 0
		$find | Should -BeGreaterThan $load
		$initialize | Should -BeGreaterThan $find -Because '開き直すだけのときは、更新の確認などをしない'
		$listen | Should -BeGreaterThan $initialize
	}

	It '待ち受けを始めたら、情報を保存すること。終了処理(finally)で、自分の情報を消すこと' {
		Set-StrictMode -Version Latest
		$listen = $script:tiMain.IndexOf('Start-WebListener -Port')
		$script:tiMain.IndexOf('Save-WebInstanceInfo -Port $webGui.Port -Token $script:webToken -Language $script:webLanguage') | Should -BeGreaterThan $listen
		$script:tiMain | Should -Match '(?s)\}\s*finally\s*\{.*Remove-WebInstanceInfo -Token \$script:webToken.*Stop-WebGui'
	}
}
