Import-Module Pester -MinimumVersion 6.0

#----------------------------------------------------------------------
# src のスクリプト(move_video.ps1、delete_trash.ps1、download_single.ps1など)を、最初から最後まで実行するテスト
# * 通信・ツールの確認は、dev_functions.ps1で差し替える
#----------------------------------------------------------------------
BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	# 計測用の写し(test/coverage_app.ps1 が作る)があれば、その中のスクリプトを実行する
	$script:coverageApp = if ($env:TVERREC_COVERAGE_APP -and (Test-Path -LiteralPath (Join-Path $env:TVERREC_COVERAGE_APP 'src'))) { $env:TVERREC_COVERAGE_APP } else { '' }

	# TVerRecの写しを作ってスクリプトを実行し、画面の出力を返す
	function Invoke-ScriptInSandbox {
		Param ([String]$Name, [String[]]$Setting = @(), [String[]]$IgnoreTitle = @(), [Hashtable]$DbFile = @{}, [Object[]]$Argument = @('web'), [String[]]$DevFunction = @(), [String[]]$Keyword = @(), [Switch]$NewProcess)
		$appDir = $script:appDir = if ($script:coverageApp) { $script:coverageApp } else { Join-Path $script:sandbox 'app' }
		if ($script:coverageApp) {
			# 計測用の写しは、スクリプトを残して、設定とデータだけを作り直す
			foreach ($dir in 'conf', 'bin', 'db', 'log', 'dev') { if (Test-Path -LiteralPath (Join-Path $appDir $dir)) { Remove-Item -LiteralPath (Join-Path $appDir $dir) -Recurse -Force } }
			Copy-Item -LiteralPath (Join-Path $script:repoRoot 'conf') -Destination (Join-Path $appDir 'conf') -Recurse
		} else {
			if (Test-Path -LiteralPath $appDir) { Remove-Item -LiteralPath $appDir -Recurse -Force }
			New-Item -ItemType Directory -Path $appDir | Out-Null
			foreach ($dir in 'src', 'conf', 'resources', 'win', 'unix') { Copy-Item -LiteralPath (Join-Path $script:repoRoot $dir) -Destination (Join-Path $appDir $dir) -Recurse }
			Copy-Item -LiteralPath (Join-Path $script:repoRoot 'VERSION') -Destination $appDir
		}
		foreach ($dir in 'bin', 'db', 'log', 'dev') { New-Item -ItemType Directory -Path (Join-Path $appDir $dir) | Out-Null }
		Set-Content -LiteralPath (Join-Path $appDir 'dev/dev_functions.ps1') -Encoding UTF8 -Value (@(
			'function Get-JpIP { ''127.0.0.1'' }'
			'function Invoke-TVerRecUpdateCheck {}'
			'function Invoke-StatisticsCheck {}'
			'function Invoke-TverrecPathCheck {}'
		) + $DevFunction)
		Set-Content -LiteralPath (Join-Path $appDir 'conf/user_setting.ps1') -Encoding UTF8 -Value (@(
				('$script:downloadBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'down'))
				('$script:downloadWorkDir = ''{0}''' -f (Join-Path $script:sandbox 'work'))
				'$script:disableUpdateYoutubedl = $true'
				'$script:disableUpdateFfmpeg = $true'
				'$script:disableToastNotification = $true'
				'$script:disableCheckNotice = $true'
			) + $Setting)
		# 通常は起動時の確認(Invoke-TverrecPathCheck)が作る、除外リストと履歴を用意する
		Copy-Item -LiteralPath (Join-Path $appDir 'resources/sample/ignore.sample.conf') -Destination (Join-Path $appDir 'conf/ignore.conf')
		Add-Content -LiteralPath (Join-Path $appDir 'conf/ignore.conf') -Encoding UTF8 -Value $IgnoreTitle
		Copy-Item -LiteralPath (Join-Path $appDir 'resources/sample/history.sample.csv') -Destination (Join-Path $appDir 'db/history.csv')
		if ($Keyword) { Set-Content -LiteralPath (Join-Path $appDir 'conf/keyword.conf') -Encoding UTF8 -Value $Keyword }
		foreach ($fileName in $DbFile.Keys) { Set-Content -LiteralPath (Join-Path $appDir ('db/{0}' -f $fileName)) -Encoding UTF8 -Value $DbFile[$fileName] }
		# テストと同じプロセスで実行する(別のプロセスで実行すると、カバレッジに数えられないため)
		$pesterEnv = $env:PESTER
		$env:PESTER = '1'
		$location = Get-Location
		try {
			# 画面への表示を確かめるときだけ、別のPowerShellで実行する
			if ($NewProcess) { return @(& (Get-Process -Id $PID).Path -NoProfile -File (Join-Path $appDir ('src/{0}.ps1' -f $Name)) @Argument 2>&1 | ForEach-Object { [String]$_ }) }
			return @(& { try { & (Join-Path $appDir ('src/{0}.ps1' -f $Name)) @Argument } catch { Write-Output ('ERROR {0}' -f $_) } } *>&1 | ForEach-Object { [String]$_ })
		} finally { Set-Location -LiteralPath $location.Path ; $env:PESTER = $pesterEnv }
	}
	function New-TestVideo {
		[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'テスト用のファイルを作るだけのため')]
		Param ([String]$Path)
		$fullPath = Join-Path $script:sandbox $Path
		New-Item -ItemType Directory -Path (Split-Path $fullPath) -Force | Out-Null
		Set-Content -LiteralPath $fullPath -Value 'video'
	}
}

Describe 'move_video.ps1' {
	BeforeEach {
		$script:sandbox = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($dir in 'app', 'down', 'work', 'save') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) -Force | Out-Null }
	}
	It '並列処理が無効で、移動する番組がなく、空のフォルダがあっても、エラーを出さずにフォルダを削除すること' {
		foreach ($dir in 'down/empty1', 'down/empty2') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) | Out-Null }
		$output = Invoke-ScriptInSandbox -Name 'move_video' -Setting '$script:enableMultithread = $false', ('$script:saveBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'save'))
		($output -join "`n") | Should -Not -Match 'toastUpdateParams|cannot be retrieved'
		@(Get-ChildItem -LiteralPath (Join-Path $script:sandbox 'down')).Count | Should -Be 0
	}
	It '移動先が設定されていなければ、移動を飛ばすことだけを知らせ、番組を動かさないこと' {
		New-TestVideo 'down/番組/a.mp4'
		$output = Invoke-ScriptInSandbox -Name 'move_video' -Setting '$script:preferredLanguage = ''ja-JP''', '$script:saveBaseDir = '''''
		$output | Should -Contain '移動先が設定されていないため、番組の移動をスキップします'
		($output -join "`n") | Should -Not -Match '作成しています|抽出しています|移動しています|ERROR'
		Test-Path -LiteralPath (Join-Path $script:sandbox 'down/番組/a.mp4') | Should -BeTrue
	}
	It '<name>で、空ディレクトリの削除が無効なら、削除せず、飛ばすことを知らせること' -ForEach @(@{ name = 'move_video' }, @{ name = 'delete_trash' }) {
		New-Item -ItemType Directory -Path (Join-Path $script:sandbox 'down/empty') | Out-Null
		$output = Invoke-ScriptInSandbox -Name $name -Setting '$script:preferredLanguage = ''ja-JP''', '$script:emptyDownloadBaseDir = $false'
		$output | Should -Contain '設定で無効にしているため、空ディレクトリの削除をスキップします'
		$output | Should -Not -Contain '空ディレクトリを削除します'
		Test-Path -LiteralPath (Join-Path $script:sandbox 'down/empty') | Should -BeTrue
	}
	It '「$」や空白を含む移動先や、濁点の形式が違う名前のフォルダへも移動し、ダウンロード先の中の移動先にある番組の名前は変えないこと' {
		$nfd = 'がぎ番組'.Normalize([Text.NormalizationForm]::FormD)
		$nfc = 'がぎ番組'.Normalize([Text.NormalizationForm]::FormC)
		New-TestVideo ('down/{0}/a.mp4' -f $nfd)
		New-TestVideo 'down/normal/b.mp4'
		New-TestVideo 'down/saved/same/c.mp4'
		foreach ($dir in ('save/{0}' -f $nfc), 'save $HOME x/normal') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) -Force | Out-Null }
		$saveDirs = @('save', 'save $HOME x', 'down/saved').ForEach({ Join-Path $script:sandbox $_ }) -join ';'
		Invoke-ScriptInSandbox -Name 'move_video' -Setting '$script:moveConflictAction = ''Rename''', ('$script:saveBaseDir = ''{0}''' -f $saveDirs) | Out-Null
		Test-Path -LiteralPath (Join-Path $script:sandbox ('save/{0}/a.mp4' -f $nfc)) | Should -BeTrue
		Test-Path -LiteralPath (Join-Path $script:sandbox 'save $HOME x/normal/b.mp4') | Should -BeTrue
		@(Get-ChildItem -LiteralPath (Join-Path $script:sandbox 'down/saved/same')).Name | Should -Be @('c.mp4')
	}
	It '角かっこや「#」で始まる名前のフォルダの番組も移動すること' {
		foreach ($name in '頭文字[イニシャル]D', '#居酒屋新幹線') {
			New-TestVideo ('down/{0}/a.mp4' -f $name)
			New-Item -ItemType Directory -Path (Join-Path $script:sandbox ('save/{0}' -f $name)) -Force | Out-Null
		}
		$output = Invoke-ScriptInSandbox -Name 'move_video' -Setting ('$script:saveBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'save'))
		$output.Where({ $_ -cmatch '^ERROR ' }) | Should -BeNullOrEmpty
		foreach ($name in '頭文字[イニシャル]D', '#居酒屋新幹線') { Test-Path -LiteralPath (Join-Path $script:sandbox ('save/{0}/a.mp4' -f $name)) | Should -BeTrue -Because $name }
	}
	It '移動先がダウンロード先と同じでも、番組を消したり、名前を変えたりしないこと(<_>)' -ForEach @('Overwrite', 'Rename', 'Skip') {
		foreach ($path in '番組/a.mp4', '番組 [x]/b.mp4') { New-TestVideo ('down/{0}' -f $path) }
		Invoke-ScriptInSandbox -Name 'move_video' -Setting ('$script:moveConflictAction = ''{0}''' -f $_), ('$script:saveBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'down')) | Out-Null
		@(Get-ChildItem -LiteralPath (Join-Path $script:sandbox 'down') -Recurse -File).Name | Sort-Object | Should -Be @('a.mp4', 'b.mp4')
		foreach ($path in '番組/a.mp4', '番組 [x]/b.mp4') { Test-Path -LiteralPath (Join-Path $script:sandbox ('down/{0}' -f $path)) | Should -BeTrue -Because $path }
	}
	It 'フォルダ名が、見た目の似た別の文字(ⅡとII)で違っていても、止まらずに、ほかの番組を移動すること' {
		New-TestVideo 'down/番組Ⅱ/a.mp4'
		New-TestVideo 'down/別の番組/z.mp4'
		foreach ($dir in 'save/番組II', 'save/別の番組') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) -Force | Out-Null }
		$output = Invoke-ScriptInSandbox -Name 'move_video' -Setting ('$script:saveBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'save'))
		$output.Where({ $_ -cmatch '^ERROR ' }) | Should -BeNullOrEmpty
		Test-Path -LiteralPath (Join-Path $script:sandbox 'save/別の番組/z.mp4') | Should -BeTrue
		@(Get-ChildItem -LiteralPath $script:sandbox -Recurse -File -Filter 'a.mp4').Count | Should -Be 1
	}
	It '番組移動先の「;」が余っていても、空の移動先を探さずに、番組を移動すること' {
		# * 空の移動先を探すと、Windowsでは、実行中のフォルダの中が移動先になる
		New-TestVideo 'down/番組/a.mp4'
		New-Item -ItemType Directory -Path (Join-Path $script:sandbox 'save/番組') -Force | Out-Null
		$output = Invoke-ScriptInSandbox -Name 'move_video' -Setting ('$script:saveBaseDir = '';{0}; ;''' -f (Join-Path $script:sandbox 'save'))
		$output.Where({ $_ -cmatch '^ERROR |find:' }) | Should -BeNullOrEmpty
		Test-Path -LiteralPath (Join-Path $script:sandbox 'save/番組/a.mp4') | Should -BeTrue
	}
	It '移動先に同じ名前のフォルダが複数あるとき、番組のジャンルで移し分け、ジャンルが分からない番組は残すこと(設定: <setting>)' -ForEach @(@{ setting = 'アニメ=■Anime;ドラマ=★Drama' }, @{ setting = 'アニメ=■Anime' }, @{ setting = '' }) {
		foreach ($name in 'アニメ版.mp4', 'アニメ版.srt', 'アニメ版.ja.srt', 'ドラマ版.mp4', '不明.mp4') { New-TestVideo ('down/同名の番組/{0}' -f $name) }
		foreach ($dir in 'save/★Drama/2023/同名の番組', 'save/■Anime/同名の番組') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) -Force | Out-Null }
		$output = Invoke-ScriptInSandbox -Name 'move_video' -Setting '$script:preferredLanguage = ''ja-JP''', ('$script:moveDirByGenre = ''{0}''' -f $setting), ('$script:saveBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'save')) -DbFile @{
			'history.csv'      = @('"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated","subtitle"') +
			@(@('ep1', 'sr1', 'アニメ版'), @('ep2', 'sr2', 'ドラマ版')).ForEach({ '"https://tver.jp/episodes/{0}","https://tver.jp/series/{1}","","","","","","","2026-12-31 00:00:00","","{2}.mp4","同名の番組/{2}.mp4","1","1"' -f $_ })
			'series_genre.csv' = @('"seriesID","genre"', '"sr1","anime／アニメ／ヒーロー"', '"sr2","drama／ドラマ"')
		}
		$getNames = { Param ($Dir) @(Get-ChildItem -LiteralPath (Join-Path $script:sandbox $Dir) -File -ErrorAction SilentlyContinue).Name | Sort-Object }
		if ($setting) {
			& $getNames 'save/■Anime/同名の番組' | Should -Be @('アニメ版.ja.srt', 'アニメ版.mp4', 'アニメ版.srt')
			& $getNames 'save/★Drama/2023/同名の番組' | Should -Be @('ドラマ版.mp4')
			& $getNames 'down/同名の番組' | Should -Be @('不明.mp4')
		} else { @(& $getNames 'down/同名の番組').Count | Should -Be 5 }
		@($output -match '同名のフォルダが複数').Count | Should -Be 1
	}
	It '番組IDの付いたフォルダの番組は、同じ番組IDの付いた移動先にだけ移動すること' {
		foreach ($name in '番組 (sraaaa1111)', '番組 (srbbbb2222)', '番組 (srcccc3333)') { New-TestVideo ('down/{0}/a.mp4' -f $name) }
		foreach ($dir in 'save/Drama/番組 (sraaaa1111)', 'save/Anime/番組 (srbbbb2222)', 'save/番組') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) -Force | Out-Null }
		Invoke-ScriptInSandbox -Name 'move_video' -Setting ('$script:saveBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'save')) | Out-Null
		foreach ($path in 'save/Drama/番組 (sraaaa1111)/a.mp4', 'save/Anime/番組 (srbbbb2222)/a.mp4', 'down/番組 (srcccc3333)/a.mp4') { Test-Path -LiteralPath (Join-Path $script:sandbox $path) | Should -BeTrue }
		@(Get-ChildItem -LiteralPath (Join-Path $script:sandbox 'save/番組')).Count | Should -Be 0
	}
	Context 'キーワードごとの保存先' {
		BeforeAll {
			$script:destHeader = '"videoPath","destination","recordDate"'
			$script:destHistory = {
				Param ([Hashtable]$Validated)
				@('"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated","subtitle"') +
				@($Validated.Keys.ForEach({ '"https://tver.jp/episodes/{0}","","","","","","","","2026-12-31 00:00:00","","","{0}","{1}",""' -f $_, $Validated[$_] }))
			}
			$script:destRow = { Param ($Path, $Name, $Date = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) '"{0}","{1}","{2}"' -f $Path, $Name, $Date }
		}
		It 'いつもの移動先がなくても、選んだ保存先に番組のフォルダを作って、字幕と一緒に移し、記録を消すこと' {
			foreach ($path in 'down/局/番組 $x/a.mp4', 'down/局/番組 $x/a.ja.srt', 'down/ほか/b.mp4', 'down/消した/c.mp4') { New-TestVideo $path }
			$output = Invoke-ScriptInSandbox -Name 'move_video' -Setting '$script:preferredLanguage = ''ja-JP''', '$script:saveBaseDir = ''''', ('$script:namedSaveDir = ''アニメ={0}''' -f (Join-Path $script:sandbox 'save')) -DbFile @{
				'history.csv' = & $script:destHistory @{ '局/番組 $x/a.mp4' = '1' }
				'save_destination.csv' = @($script:destHeader, (& $script:destRow '局/番組 $x/a.mp4' 'アニメ'), (& $script:destRow '消した/c.mp4' '消した名前'), (& $script:destRow '失敗/d.mp4' 'アニメ' '2020-01-01 00:00:00'), (& $script:destRow '途中/e.mp4' 'アニメ'))
			}
			$output.Where({ $_ -cmatch '^ERROR |スキップします' }) | Should -BeNullOrEmpty
			foreach ($path in 'save/局/番組 $x/a.mp4', 'save/局/番組 $x/a.ja.srt', 'down/ほか/b.mp4', 'down/消した/c.mp4') { Test-Path -LiteralPath (Join-Path $script:sandbox $path) | Should -BeTrue -Because $path }
			@($output -match '「消した名前」が登録されていない').Count | Should -Be 1
			(Import-Csv -LiteralPath (Join-Path $script:appDir 'db/save_destination.csv')).videoPath | Sort-Object | Should -Be @('消した/c.mp4', '途中/e.mp4' | Sort-Object)
			Test-Path -LiteralPath (Join-Path $script:sandbox 'down/局/番組 $x') | Should -BeFalse
		}
		It '<Case>の番組は、いつもの移動先にも移さずに残すこと' -ForEach @(@{ Case = '検証前' ; Validated = '0' ; Folder = 'anime' }, @{ Case = '保存先に接続できない' ; Validated = '1' ; Folder = 'none' }, @{ Case = '作業フォルダと重なる保存先' ; Validated = '1' ; Folder = 'work' }) {
			New-TestVideo 'down/番組/a.mp4'
			New-TestVideo 'down/番組/b.mp4'
			foreach ($dir in 'save/番組', 'anime') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) | Out-Null }
			Invoke-ScriptInSandbox -Name 'move_video' -Setting ('$script:saveBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'save')), ('$script:namedSaveDir = ''アニメ={0}''' -f (Join-Path $script:sandbox $Folder)) -DbFile @{
				'history.csv' = & $script:destHistory @{ '番組/a.mp4' = $Validated }
				'save_destination.csv' = @($script:destHeader, (& $script:destRow '番組/a.mp4' 'アニメ'))
			} | Out-Null
			Test-Path -LiteralPath (Join-Path $script:sandbox 'down/番組/a.mp4') | Should -BeTrue
			Test-Path -LiteralPath (Join-Path $script:sandbox 'save/番組/b.mp4') | Should -BeTrue
			@(Import-Csv -LiteralPath (Join-Path $script:appDir 'db/save_destination.csv')).Count | Should -Be 1
		}
		It '保存先がダウンロード先の中にあるとき、移した番組を、次の実行でいつもの移動先に移さず、空の保存先も消さないこと' {
			New-TestVideo 'down/アニメ/番組/a.mp4'
			foreach ($dir in 'save/番組', 'down/空') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) | Out-Null }
			Invoke-ScriptInSandbox -Name 'move_video' -Setting ('$script:saveBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'save')), ('$script:namedSaveDir = ''アニメ={0};空={1}''' -f (Join-Path $script:sandbox 'down/アニメ'), (Join-Path $script:sandbox 'down/空')) | Out-Null
			foreach ($path in 'down/アニメ/番組/a.mp4', 'down/空') { Test-Path -LiteralPath (Join-Path $script:sandbox $path) | Should -BeTrue -Because $path }
		}
	}
	It '退避した番組を移動せず、移動先の退避用のフォルダへも移動しないこと' {
		New-TestVideo 'down/番組/a.mp4'
		New-TestVideo 'down/.tverrec_trash/20990101_000000/別の番組/b.mp4'
		New-TestVideo 'save/.tverrec_trash/20990101_000000/番組/c.mp4'
		foreach ($dir in 'save/番組', 'save/別の番組') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) -Force | Out-Null }
		Invoke-ScriptInSandbox -Name 'move_video' -Setting ('$script:saveBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'save')) | Out-Null
		Test-Path -LiteralPath (Join-Path $script:sandbox 'save/番組/a.mp4') | Should -BeTrue
		Test-Path -LiteralPath (Join-Path $script:sandbox 'down/.tverrec_trash/20990101_000000/別の番組/b.mp4') | Should -BeTrue
	}
	It '番組の字幕ファイルを、番組と一緒に移動すること' {
		foreach ($path in 'down/番組/a.mp4', 'down/番組/a.ja.srt') { New-TestVideo $path }
		New-Item -ItemType Directory -Path (Join-Path $script:sandbox 'save/番組') | Out-Null
		$output = Invoke-ScriptInSandbox -Name 'move_video' -Setting '$script:disableCheckPowerShellUpdate = $true', ('$script:saveBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'save'))
		(Get-ChildItem -LiteralPath (Join-Path $script:sandbox 'save/番組')).Name | Sort-Object | Should -Be @('a.ja.srt', 'a.mp4')
		($output -join "`n") | Should -Not -Match '⚠️'
	}
	It '移動先がシンボリックリンクでも移動すること(macOS・Linux)' -Skip:$IsWindows {
		New-TestVideo 'down/normal/b.mp4'
		New-Item -ItemType Directory -Path (Join-Path $script:sandbox 'save/normal') | Out-Null
		New-Item -ItemType SymbolicLink -Path (Join-Path $script:sandbox 'link') -Target (Join-Path $script:sandbox 'save') | Out-Null
		Invoke-ScriptInSandbox -Name 'move_video' -Setting ('$script:saveBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'link')) | Out-Null
		Test-Path -LiteralPath (Join-Path $script:sandbox 'save/normal/b.mp4') | Should -BeTrue
	}
}

Describe 'repair_subtitle.ps1' {
	BeforeEach {
		$script:sandbox = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($dir in 'app', 'down', 'work', 'save') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) -Force | Out-Null }
	}
	It 'ダウンロード先と移動先の番組の字幕を直し、ダウンロードの途中のファイルは調べないこと' {
		$zero = "1`n00:00:01,000 --> 00:00:01,000`n一行目`n`n2`n00:00:01,000 --> 00:00:03,000`n二行目`n"
		New-TestVideo 'down/.tverrec_trash/20990101_000000/番組/c.mp4'
		foreach ($path in 'down/番組/a', 'save/番組/b', 'down/番組/epabcdefgh') {
			New-TestVideo ('{0}.mp4' -f $path)
			Set-Content -LiteralPath (Join-Path $script:sandbox ('{0}.ja.srt' -f $path)) -Value $zero -Encoding UTF8
		}
		$output = Invoke-ScriptInSandbox -Name 'repair_subtitle' -Setting ('$script:saveBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'save'))
		($output -join "`n") | Should -Match '2本を調べて、2本を直しました|Checked 2, fixed 2'
		foreach ($path in 'down/番組/a', 'save/番組/b') { Get-Content -LiteralPath (Join-Path $script:sandbox ('{0}.ja.srt' -f $path)) -Raw | Should -Not -Match '00:00:01,000 --> 00:00:01,000' }
		Get-Content -LiteralPath (Join-Path $script:sandbox 'down/番組/epabcdefgh.ja.srt') -Raw | Should -Match '00:00:01,000 --> 00:00:01,000'
	}
	It 'フォルダを指定すると、そのフォルダだけを調べ、直した番組の更新日時を変えないこと' {
		$zero = "1`n00:00:01,000 --> 00:00:01,000`n一行目`n`n2`n00:00:01,000 --> 00:00:03,000`n二行目`n"
		foreach ($path in 'down/番組/a', 'other/番組/b') {
			New-TestVideo ('{0}.mp4' -f $path)
			Set-Content -LiteralPath (Join-Path $script:sandbox ('{0}.ja.srt' -f $path)) -Value $zero -Encoding UTF8
		}
		foreach ($file in Get-ChildItem -LiteralPath (Join-Path $script:sandbox 'other/番組')) { $file.LastWriteTime = [DateTime]'2026-01-02 03:04:05' }
		$output = Invoke-ScriptInSandbox -Name 'repair_subtitle' -Argument (Join-Path $script:sandbox 'other'), (Join-Path $script:sandbox 'none')
		($output -join "`n") | Should -Match '1本を調べて、1本を直しました|Checked 1, fixed 1'
		Get-Content -LiteralPath (Join-Path $script:sandbox 'other/番組/b.ja.srt') -Raw | Should -Not -Match '00:00:01,000 --> 00:00:01,000'
		Get-Content -LiteralPath (Join-Path $script:sandbox 'down/番組/a.ja.srt') -Raw | Should -Match '00:00:01,000 --> 00:00:01,000'
		foreach ($file in Get-ChildItem -LiteralPath (Join-Path $script:sandbox 'other/番組')) { $file.LastWriteTime | Should -Be ([DateTime]'2026-01-02 03:04:05') }
	}
}

Describe 'delete_trash.ps1' {
	BeforeEach {
		$script:sandbox = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($dir in 'app', 'down', 'work') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) -Force | Out-Null }
	}
	It '途中のファイルと空のフォルダを削除し、番組は残すこと(並列処理: <multithread>)' -ForEach @(@{ multithread = '$true' }, @{ multithread = '$false' }) {
		New-TestVideo 'down/番組/a.mp4'
		New-TestVideo 'work/epabcdefgh.mp4.part'
		foreach ($dir in 'down/empty1', 'down/empty2') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) | Out-Null }
		$output = Invoke-ScriptInSandbox -Name 'delete_trash' -Setting ('$script:enableMultithread = {0}' -f $multithread)
		($output -join "`n") | Should -Not -Match 'cannot be retrieved'
		@(Get-ChildItem -LiteralPath (Join-Path $script:sandbox 'down')).Name | Should -Be @('番組')
		@(Get-ChildItem -LiteralPath (Join-Path $script:sandbox 'work')).Count | Should -Be 0
	}
	It '番組と一緒に保存した字幕ファイルは残し、番組のない字幕ファイルは削除すること' {
		foreach ($name in 'a.mp4', 'a.ja.srt', 'b.ja.srt') { New-TestVideo ('down/番組/{0}' -f $name) }
		Invoke-ScriptInSandbox -Name 'delete_trash' -Setting '$script:cleanupDownloadBaseDir = $true' | Out-Null
		(Get-ChildItem -LiteralPath (Join-Path $script:sandbox 'down/番組')).Name | Sort-Object | Should -Be @('a.ja.srt', 'a.mp4')
	}
	It 'ダウンロード先、作業フォルダ、移動先の名前に角かっこがあり、移動先の「;」が余っていても、途中のファイルと空のフォルダを削除すること' {
		$setting = @('$script:cleanupDownloadBaseDir = $true', '$script:cleanupSaveBaseDir = $true')
		foreach ($item in @(@('downloadBaseDir', '[TV] 録画', ''), @('downloadWorkDir', '[TV] 作業', ''), @('saveBaseDir', '[TV] 保存', ';'))) {
			New-TestVideo ('{0}/番組/a.mp4' -f $item[1])
			New-TestVideo ('{0}/番組/epabcdefgh.mp4.part' -f $item[1])
			$setting += '$script:{0} = ''{1}{2}''' -f $item[0], (Join-Path $script:sandbox $item[1]), $item[2]
		}
		[IO.Directory]::CreateDirectory((Join-Path $script:sandbox '[TV] 録画/empty')) | Out-Null
		$output = Invoke-ScriptInSandbox -Name 'delete_trash' -Setting $setting
		$output.Where({ $_ -cmatch '^ERROR ' }) | Should -BeNullOrEmpty
		foreach ($dir in '[TV] 録画', '[TV] 作業', '[TV] 保存') { (Get-ChildItem -LiteralPath (Join-Path $script:sandbox ('{0}/番組' -f $dir))).Name | Should -Be @('a.mp4') -Because $dir }
		Test-Path -LiteralPath (Join-Path $script:sandbox '[TV] 録画/empty') | Should -BeFalse
	}
	It '残す日数を過ぎた実行ログだけを削除すること。0日なら削除しないこと(残す日数: <days>)' -ForEach @(@{ days = 7 ; expected = @('exec_pc_20260108.log', 'other.log') }, @{ days = 0 ; expected = @('exec_pc_20260101.log', 'exec_pc_20260108.log', 'other.log') }) {
		# ログのフォルダは、スクリプトの準備で作られるため、起動後に読み込まれるdev_functions.ps1の中で、古いファイルを置く
		$devFunction = @(
			'foreach ($item in @(@(''exec_pc_20260101.log'', 8), @(''exec_pc_20260108.log'', 6), @(''other.log'', 8))) {'
			'	$path = Join-Path $script:logDir $item[0]'
			'	Set-Content -LiteralPath $path -Value ''log'''
			'	(Get-Item -LiteralPath $path).LastWriteTime = [DateTime]::Now.AddDays(-$item[1])'
			'}'
		)
		Invoke-ScriptInSandbox -Name 'delete_trash' -DevFunction $devFunction -Setting ('$script:execLogRetentionDays = {0}' -f $days) | Out-Null
		$logDir = if ($script:coverageApp) { Join-Path $script:coverageApp 'log' } else { Join-Path $script:sandbox 'app/log' }
		@(Get-ChildItem -LiteralPath $logDir -Filter '*.log' -File).Name | Sort-Object | Should -Be $expected
	}
	It 'ダウンロード対象外の番組のフォルダを削除し、ほかの番組は残すこと(並列処理: <multithread>)' -ForEach @(@{ multithread = '$true' }, @{ multithread = '$false' }) {
		New-TestVideo 'down/対象外の番組/a.mp4'
		New-TestVideo 'down/番組/b.mp4'
		Invoke-ScriptInSandbox -Name 'delete_trash' -IgnoreTitle '対象外の番組' -Setting ('$script:enableMultithread = {0}' -f $multithread) | Out-Null
		@(Get-ChildItem -LiteralPath (Join-Path $script:sandbox 'down')).Name | Should -Be @('番組')
	}
	It '残す日数を設定すると、対象外の番組と、画像を、同じ場所の退避用のフォルダに移し、日数を過ぎたものを消すこと(並列処理: <multithread>)' -ForEach @(@{ multithread = '$true' }, @{ multithread = '$false' }) {
		New-TestVideo 'down/対象外の番組/a.mp4'
		New-TestVideo 'down/番組/b.mp4'
		New-TestVideo 'down/番組/c.jpg'
		New-TestVideo 'work/epabcdefgh.mp4.part'
		New-TestVideo 'down/.tverrec_trash/20200101_000000/対象外の番組/old.mp4'
		New-TestVideo 'down/.tverrec_trash/20990101_000000/対象外の番組/new.jpg'
		$output = Invoke-ScriptInSandbox -Name 'delete_trash' -IgnoreTitle '対象外の番組', 'trash' -Setting ('$script:enableMultithread = {0}' -f $multithread), '$script:trashRetentionDays = 7', '$script:cleanupDownloadBaseDir = $true'
		($output -join "`n") | Should -Match 'tverrec_trash'
		$trashDir = Join-Path $script:sandbox 'down/.tverrec_trash'
		(Get-ChildItem -LiteralPath $trashDir -Recurse -File -Force).Name | Sort-Object | Should -Be @('a.mp4', 'c.jpg', 'new.jpg')
		@(Get-ChildItem -LiteralPath (Join-Path $script:sandbox 'down')).Where({ $_.Name -ne '.tverrec_trash' }).Name | Should -Be @('番組')
		@(Get-ChildItem -LiteralPath (Join-Path $script:sandbox 'work') -Force).Count | Should -Be 0
	}
}

Describe 'download_single.ps1' {
	BeforeAll {
		# 通信とダウンロードの代わりに、呼び出されたことを表示する
		$script:singleFunction = @(
			'function Get-Token {}'
			'function Wait-YtdlProcess {}'
			'function Wait-DownloadCompletion {}'
			'function Invoke-SaveRequest {}'
			'function Read-Host { throw ''入力を待ちました'' }'
			'function Invoke-VideoDownload { Param ($Keyword, $EpisodeID, $Force) ; Write-Output (''DOWNLOAD {0}'' -f $EpisodeID) }'
			'function Invoke-NonTverYtdl { Param ($Url) ; Write-Output (''OTHER {0}'' -f $Url) }'
			'function Show-GeneralToast { Param ($Text1, $Text2) ; Write-Output (''TOAST {0}'' -f $Text1) }'
		)
	}
	BeforeEach {
		$script:sandbox = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($dir in 'app', 'down', 'work') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) -Force | Out-Null }
	}
	It 'URLを付けて実行すると、入力を待たずに、すべてをダウンロードして、終わったことを1回だけ通知すること' {
		$output = Invoke-ScriptInSandbox -Name 'download_single' -DevFunction $script:singleFunction -Argument 'https://tver.jp/episodes/epone?p=0', 'https://tver.jp/episodes/eptwo', 'https://example.com/a', 'memo'
		@($output.Where({ $_ -cmatch '^(DOWNLOAD|OTHER|TOAST) ' }) -replace '^TOAST .*', 'TOAST') | Should -Be @('DOWNLOAD epone', 'DOWNLOAD eptwo', 'OTHER https://example.com/a', 'TOAST')
		($output -join "`n") | Should -Match 'memo'
		($output -join "`n") | Should -Not -Match '入力を待ちました'
	}
	It '複数のURLは、1本ごとに、同時にダウンロードする数まで空きを待ってから、入力の順に始めること' {
		$output = Invoke-ScriptInSandbox -Name 'download_single' -Setting '$script:parallelDownloadFileNum = 2' -DevFunction ($script:singleFunction + 'function Wait-YtdlProcess { Param ($ParallelDownloadFileNum) ; Write-Output (''WAIT {0}'' -f $ParallelDownloadFileNum) }') -Argument 'https://tver.jp/episodes/epone', 'https://example.com/a', 'https://tver.jp/episodes/eptwo'
		$lines = @($output.Where({ $_ -cmatch '^(WAIT|DOWNLOAD|OTHER|ERROR) ' }))
		$starts = @($lines.Where({ $_ -cnotmatch '^WAIT ' }))
		$starts | Should -Be @('DOWNLOAD epone', 'OTHER https://example.com/a', 'DOWNLOAD eptwo')
		foreach ($start in $starts) { $lines[$lines.IndexOf($start) - 1] | Should -Be 'WAIT 2' -Because $start }
	}
	It '保存できなかった番組があれば、番組名と本数を表示し、履歴から外すこと' {
		$history = @(
			'"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated","subtitle"'
			'"https://tver.jp/episodes/epone","","","番組","","1話","局","1/1","{0}","番組","a.mp4","番組/a.mp4","0",""'
			'"https://tver.jp/episodes/eptwo","","","番組","","2話","局","1/2","{0}","番組","b.mp4","番組/b.mp4","0",""'
		).ForEach({ $_ -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') })
		New-TestVideo 'down/番組/a.mp4'
		$output = Invoke-ScriptInSandbox -Name 'download_single' -DbFile @{ 'history.csv' = $history } -Argument 'https://tver.jp/episodes/epone', 'https://tver.jp/episodes/eptwo' -DevFunction ($script:singleFunction + @(
				'function Invoke-VideoDownload { Param ($Keyword, $EpisodeID, $Force) ; $page = ''https://tver.jp/episodes/{0}'' -f $EpisodeID ; $hist = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8).Where({ $_.videoPage -eq $page })[0] ; $script:startedDownloads[$page] = [PSCustomObject]@{ Hist = $hist ; FilePath = (Join-Path $script:downloadBaseDir $hist.videoPath) ; Saved = $false } }'
			))
		$messages = (Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json)
		$text = $output -join "`n"
		@($messages.'ja-JP', $messages.'en-US').Where({ $text.Contains(($_.DownloadResult -f 2, 1, 1)) -and $text.Contains($_.DownloadFailedRemoved) }).Count | Should -Be 1
		$text | Should -Match '番組/b\.mp4'
		@(Import-Csv -LiteralPath (Join-Path $script:appDir 'db/history.csv') -Encoding UTF8).videoPage | Should -Be @('https://tver.jp/episodes/epone')
	}
	It 'ダウンロードを始めなければ、通知しないこと' {
		$output = Invoke-ScriptInSandbox -Name 'download_single' -DevFunction $script:singleFunction -Argument 'memo'
		$output.Where({ $_ -cmatch '^(DOWNLOAD|OTHER|TOAST) ' }).Count | Should -Be 0
	}
	It '<mode>で実行すると、ダイアログを出さず、入力がなくなるまで、入力された番組をダウンロードすること' -ForEach @(@{ mode = '引数なし' ; argument = @() }, @{ mode = '旧版のGUIの引数(gui)' ; argument = @('gui') }) {
		$global:tvTestReadCount = 0
		try {
			$output = Invoke-ScriptInSandbox -Name 'download_single' -Argument $argument -DevFunction ($script:singleFunction + @(
					'function Read-Host { $global:tvTestReadCount++ ; if ($global:tvTestReadCount -eq 1) { '' https://tver.jp/episodes/epone  ftp://example.com/b memo '' } else { '''' } }'
				))
		} finally { Remove-Variable -Name tvTestReadCount -Scope Global -ErrorAction SilentlyContinue }
		@($output.Where({ $_ -cmatch '^(DOWNLOAD|OTHER|TOAST|ERROR) ' }) -replace '^TOAST .*', 'TOAST') | Should -Be @('DOWNLOAD epone', 'OTHER ftp://example.com/b', 'TOAST')
		Get-Content -LiteralPath (Join-Path $script:repoRoot 'src/download_single.ps1') -Raw | Should -Not -Match 'Windows\.Forms'
	}
	It 'ブラウザー版GUIからは、URLを付けて始められたらそのURLを使い、そのあとは画面の入力を待って、待つ間にダウンロードが終われば通知すること' {
		$bridge = [PSCustomObject]@{ Pending = $false ; Finished = $false ; Queue = [Collections.Concurrent.ConcurrentQueue[String]]::new() ; PendingSeen = $false ; ToastCount = 0 }
		$bridge.Queue.Enqueue("https://tver.jp/episodes/epone`nhttps://tver.jp/episodes/eptwo")
		$global:tvTestBridge = $bridge
		$global:tvTestSleepCount = 0
		try {
			# 待つ代わりに、25回目(5秒相当)のあとで、画面から「終了」(空の入力)が届いたことにする
			$output = Invoke-ScriptInSandbox -Name 'download_single' -Argument 'web', $bridge -DevFunction ($script:singleFunction + @(
					'function Get-YtdlProcessCount { 0 }'
					'function Show-GeneralToast { $global:tvTestBridge.ToastCount++ }'
					'function Start-Sleep { $global:tvTestSleepCount++ ; if ($global:tvTestBridge.Pending) { $global:tvTestBridge.PendingSeen = $true } ; if ($global:tvTestSleepCount -ge 26) { $global:tvTestBridge.Queue.Enqueue('''') } }'
				))
		} finally { Remove-Variable -Name tvTestBridge, tvTestSleepCount -Scope Global -ErrorAction SilentlyContinue }
		@($output.Where({ $_ -cmatch '^(DOWNLOAD|OTHER|TOAST|ERROR) ' }) -replace '^TOAST .*', 'TOAST') | Should -Be @('DOWNLOAD epone', 'DOWNLOAD eptwo')
		$bridge.ToastCount | Should -Be 1
		$bridge.PendingSeen | Should -BeTrue
		$bridge.Finished | Should -BeTrue
		$bridge.Pending | Should -BeFalse
	}
	It 'TVerのURLから番組が分からないときは警告し、ダウンロード先がなければ、理由を表示して終わること' {
		$output = Invoke-ScriptInSandbox -Name 'download_single' -DevFunction $script:singleFunction -Argument 'https://tver.jp/'
		($output -join "`n") | Should -Match ([Regex]::Escape('https://tver.jp/'))
		$output.Where({ $_ -cmatch '^(DOWNLOAD|OTHER|TOAST) ' }).Count | Should -Be 0
		Remove-Item -LiteralPath (Join-Path $script:sandbox 'down') -Recurse -Force
		$output = Invoke-ScriptInSandbox -Name 'download_single' -DevFunction $script:singleFunction -Argument 'https://tver.jp/episodes/epone'
		$output.Where({ $_ -cmatch '^DOWNLOAD ' }).Count | Should -Be 0
		$output.Where({ $_ -cmatch '^ERROR ' }).Count | Should -Be 1
	}
	It '実行ログを保存する設定なら、コマンドで実行したときの表示を、logフォルダに保存すること' {
		Invoke-ScriptInSandbox -Name 'download_single' -DevFunction $script:singleFunction -Argument 'https://tver.jp/episodes/epone' -Setting '$script:saveExecLog = $true' -NewProcess | Out-Null
		$logFiles = @(Get-ChildItem -LiteralPath (Join-Path $script:appDir 'log') -Filter 'exec_*.log')
		$logFiles.Count | Should -Be 1
		Get-Content -LiteralPath $logFiles[0].FullName -Raw -Encoding UTF8 | Should -Match 'DOWNLOAD epone'
	}
}

Describe 'download_bulk.ps1' {
	BeforeEach {
		$script:sandbox = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($dir in 'app', 'down', 'work') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) -Force | Out-Null }
	}
	It 'キーワードのジャンルに合う番組だけを、本編だけにする設定と、再配信を飛ばす設定(<value>)を付けて、ダウンロードすること' -ForEach @(@{ value = '$true' ; kinds = 'trailer,pr,promo,digest,audiodesc,sign,mobile' }, @{ value = '$false' ; kinds = '' }, @{ value = "'sign, trailer'" ; kinds = 'trailer,sign' }) {
		$output = Invoke-ScriptInSandbox -Name 'download_bulk' -Keyword '刑事 genre:ドラマ' -Setting ('$script:skipNonMainEpisode = {0}' -f $value), ('$script:skipRebroadcastEpisode = {0}' -f $value) -DevFunction @(
			'function Get-Token {}'
			'function Get-VideoLinksFromKeyword { Param ($Keyword) ; if ($Keyword -eq ''刑事'') { ''epdrama01'', ''epnews001'' } }'
			'function Request-VideoInfoBatch { Param ($EpisodeIDs) ; $script:videoInfoPrefetch = @{} ; foreach ($id in $EpisodeIDs) { $genre = if ($id -eq ''epdrama01'') { [PSCustomObject]@{ id = ''drama'' ; name = ''ドラマ'' } } else { [PSCustomObject]@{ id = ''news_documentary'' ; name = ''報道／ドキュメンタリー'' } } ; $script:videoInfoPrefetch[$id] = [PSCustomObject]@{ series = [PSCustomObject]@{ id = (''sr'' + $id) } ; episode = [PSCustomObject]@{ genres = @($genre) } } } }'
			'function Get-EpisodeIDSortedByEndAt { Param ($EpisodeIDs, $EndAtMap, [Switch]$FetchUnknown) ; $EpisodeIDs }'
			'function Invoke-EpisodeDownload { Param ($EpisodeID, $KeywordMap, $DestinationMap, $StartTime, $ToastGroup, [Switch]$MainEpisodeOnly, [String[]]$NonMainKind, [Switch]$SkipRebroadcast) ; Write-Output (''DOWNLOAD {0} {1} {2} [{3}]'' -f ($EpisodeID -join '',''), $MainEpisodeOnly, $SkipRebroadcast, ($NonMainKind -join '','')) }'
		)
		$output.Where({ $_ -cmatch '^DOWNLOAD ' }) | Should -Be ('DOWNLOAD epdrama01 {0} {1} [{2}]' -f ($kinds -ne ''), ($value -ne '$false'), $kinds)
	}
}

Describe 'validate_video.ps1' {
	BeforeAll {
		# 検証と字幕の修復の代わりに、呼び出されたことを表示する
		$script:validateFunction = @(
			'function Start-Sleep {}'
			'function Repair-SubtitleTiming { Param ($VideoPath) ; Write-Host (''TIMING {0}'' -f (Split-Path $VideoPath -Leaf)) ; $true }'
			'function Repair-SubtitleFile { Param ($VideoPath) ; Write-Host (''SRT {0}'' -f (Split-Path $VideoPath -Leaf)) }'
			'function Invoke-IntegrityCheck { Param ($VideoHist, $DecodeOption) ; Write-Output (''CHECK {0} [{1}]'' -f $VideoHist.videoPath, $DecodeOption) }'
		)
		$script:validateHistory = @(
			'"videoPage","videoSeriesPage","genre","series","season","title","media","broadcastDate","downloadDate","videoDir","videoName","videoPath","videoValidated","subtitle"'
			'"https://tver.jp/episodes/epone","https://tver.jp/series/srone","","番組","","1話","局","1/1","{0}","番組","a.mp4","番組/a.mp4","0",""'
			'"https://tver.jp/episodes/eptwo","https://tver.jp/series/srone","","番組","","2話","局","1/2","{0}","番組","b.mp4","番組/b.mp4","1",""'
		).ForEach({ $_ -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') })
	}
	BeforeEach {
		$script:sandbox = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($dir in 'app', 'down', 'work') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) -Force | Out-Null }
		foreach ($name in 'a.mp4', 'b.mp4') { New-TestVideo ('down/番組/{0}' -f $name) }
	}
	It 'まだ調べていない番組だけを、設定したデコードの方法で調べ、字幕を直す設定なら、調べる前に字幕を直すこと' {
		$output = Invoke-ScriptInSandbox -Name 'validate_video' -DevFunction $script:validateFunction -DbFile @{ 'history.csv' = $script:validateHistory } -Setting '$script:ffmpegDecodeOption = ''-hwaccel test''', '$script:embedSubtitle = $true', '$script:saveSubtitleFile = $true'
		$output.Where({ $_ -cmatch '^(CHECK|TIMING|SRT|ERROR) ' }) | Should -Be @('TIMING a.mp4', 'SRT a.mp4', 'CHECK 番組/a.mp4 [-hwaccel test]')
		($output -join "`n") | Should -Match ([Regex]::Escape('1/1 - 番組/a.mp4'))
	}
	It 'ソフトウェアでデコードする設定なら、デコードの方法を付けずに調べること' {
		$output = Invoke-ScriptInSandbox -Name 'validate_video' -DevFunction $script:validateFunction -DbFile @{ 'history.csv' = $script:validateHistory } -Setting '$script:ffmpegDecodeOption = ''-hwaccel test''', '$script:forceSoftwareDecodeFlag = $true', '$script:embedSubtitle = $false'
		$output.Where({ $_ -cmatch '^(CHECK|TIMING|SRT|ERROR) ' }) | Should -Be @('CHECK 番組/a.mp4 []')
	}
	It '調べない設定なら、履歴の整理だけをして、番組を調べないこと' {
		$output = Invoke-ScriptInSandbox -Name 'validate_video' -DevFunction $script:validateFunction -DbFile @{ 'history.csv' = $script:validateHistory } -Setting '$script:disableValidation = $true'
		$output.Where({ $_ -cmatch '^(CHECK|TIMING|SRT|ERROR) ' }).Count | Should -Be 0
		@(Import-Csv -LiteralPath (Join-Path $script:appDir 'db/history.csv') -Encoding UTF8).Count | Should -Be 2
	}
	It '履歴が見出しだけでも、エラーにならずに終わり、見出しを残すこと' {
		$output = Invoke-ScriptInSandbox -Name 'validate_video' -DevFunction $script:validateFunction -DbFile @{ 'history.csv' = $script:validateHistory[0] }
		$output.Where({ $_ -cmatch '^(CHECK|ERROR) ' }) | Should -BeNullOrEmpty
		@(Get-Content -LiteralPath (Join-Path $script:appDir 'db/history.csv') -Encoding UTF8) | Should -Be @($script:validateHistory[0])
	}
	It '調べる道具(ffmpeg)が使えないときは、警告して、残りの番組を調べずに終わること' {
		$history = $script:validateHistory + ('"https://tver.jp/episodes/epthree","https://tver.jp/series/srone","","番組","","3話","局","1/3","{0}","番組","c.mp4","番組/c.mp4","0",""' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))
		New-TestVideo 'down/番組/c.mp4'
		$output = Invoke-ScriptInSandbox -Name 'validate_video' -DbFile @{ 'history.csv' = $history } -DevFunction ($script:validateFunction + @(
				'function Invoke-IntegrityCheck { Param ($VideoHist, $DecodeOption) ; Write-Host (''CHECK {0}'' -f $VideoHist.videoPath) ; Write-Error -Message ''道具がありません'' -ErrorId ''TVerRecValidationToolUnavailable'' -Category ResourceUnavailable -ErrorAction Stop }'
			))
		@($output.Where({ $_ -cmatch '^(CHECK|ERROR) ' })).Count | Should -Be 1
		($output -join "`n") | Should -Match '道具がありません'
	}
	It 'ダウンロード先がなくなっていたら、理由を表示して終わること' {
		Remove-Item -LiteralPath (Join-Path $script:sandbox 'down') -Recurse -Force
		$output = Invoke-ScriptInSandbox -Name 'validate_video' -DevFunction ($script:validateFunction + 'function Update-MissingVideoHistory { Param ($VideoHists) ; $VideoHists }') -DbFile @{ 'history.csv' = $script:validateHistory }
		$output.Where({ $_ -cmatch '^CHECK ' }).Count | Should -Be 0
		$output.Where({ $_ -cmatch '^ERROR ' }).Count | Should -Be 1
	}
}

Describe 'download_list.ps1' {
	BeforeAll {
		$script:listFunction = @(
			'function Get-Token {}'
			'function Get-EpisodeIDSortedByEndAt { Param ($EpisodeIDs, $EndAtMap, [Switch]$FetchUnknown) ; $EpisodeIDs }'
			'function Invoke-EpisodeDownload { Param ($EpisodeID, $Keyword, $DestinationMap, $StartTime, $ToastTitle, $ToastGroup) ; Write-Output (''DOWNLOAD [{0}]'' -f ($EpisodeID -join '','')) ; foreach ($id in $DestinationMap.Keys) { Write-Output (''TO {0} {1}'' -f $id, $DestinationMap[$id]) } }'
		)
		$script:listHeader = 'episodeID,episodePageURL,episodeNo,episodeName,seriesID,seriesPageURL,seriesName,seasonID,seasonName,media,provider,broadcastDate,endTime,keyword,ignoreWord,descriptionText'
	}
	BeforeEach {
		$script:sandbox = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($dir in 'app', 'down', 'work') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) -Force | Out-Null }
	}
	It 'リストに書かれた保存先を、ダウンロードに渡すこと' {
		$output = Invoke-ScriptInSandbox -Name 'download_list' -Setting ('$script:namedSaveDir = ''アニメ={0}''' -f (Join-Path $script:sandbox 'anime')) -DevFunction $script:listFunction -DbFile @{ 'list.csv' = @('episodeID,destination', 'epone,アニメ', 'eptwo,') }
		$output.Where({ $_ -cmatch '^TO ' }) | Should -Be @('TO epone アニメ')
	}
	It 'リストの番組のうち、「#」を付けていない番組だけをダウンロードすること' {
		$output = Invoke-ScriptInSandbox -Name 'download_list' -DevFunction $script:listFunction -DbFile @{ 'list.csv' = @($script:listHeader, 'epone,https://tver.jp/episodes/epone,,,,,,,,,,,,,,', '#eptwo,https://tver.jp/episodes/eptwo,,,,,,,,,,,,,,', 'epthree,https://tver.jp/episodes/epthree,,,,,,,,,,,,,,') }
		$output.Where({ $_ -cmatch '^(DOWNLOAD|ERROR) ' }) | Should -Be @('DOWNLOAD [epone,epthree]')
		$output.Where({ $_ -cmatch 'ダウンロードする番組がありません|no programs to download' }) | Should -BeNullOrEmpty
	}
	It 'リストの番組が1件だけでも、その番組をダウンロードすること' {
		$output = Invoke-ScriptInSandbox -Name 'download_list' -DevFunction $script:listFunction -DbFile @{ 'list.csv' = @($script:listHeader, 'epone,https://tver.jp/episodes/epone,,,,,,,,,,,,,,') }
		$output.Where({ $_ -cmatch '^(DOWNLOAD|ERROR) ' }) | Should -Be @('DOWNLOAD [epone]')
	}
	It 'リストにダウンロードする番組がなければ(<name>)、警告を表示し、何もダウンロードせずに終わること' -ForEach @(@{ name = '見出しだけ' ; rows = @() }, @{ name = 'すべて「#」付き' ; rows = @('#epone,https://tver.jp/episodes/epone,,,,,,,,,,,,,,') }) {
		$output = Invoke-ScriptInSandbox -Name 'download_list' -Setting '$script:preferredLanguage = ''ja-JP''' -DevFunction $script:listFunction -DbFile @{ 'list.csv' = @($script:listHeader) + $rows }
		$output.Where({ $_ -cmatch '^(DOWNLOAD|ERROR) ' }) | Should -Be @('DOWNLOAD []')
		$output.Where({ $_ -cmatch 'ダウンロードする番組がありません' }).Count | Should -Be 1
		$output | Should -Contain 'リストダウンロード処理を終了しました'
	}
	It 'ダウンロードで失敗したら、理由を表示して終わること' {
		$output = Invoke-ScriptInSandbox -Name 'download_list' -DbFile @{ 'list.csv' = @($script:listHeader, 'epone,https://tver.jp/episodes/epone,,,,,,,,,,,,,,') } -DevFunction ($script:listFunction + 'function Invoke-EpisodeDownload { throw ''失敗しました'' }')
		$output.Where({ $_ -cmatch '^ERROR ' }) | Should -Be @('ERROR 失敗しました')
	}
}

Describe 'generate_list.ps1' {
	BeforeAll {
		$script:generateFunction = @(
			'function Get-Token {}'
			'function Add-EpisodeFromKeyword { Param ($Keyword, $EpisodeID, $KeywordMap, $MatchFunction, $ToastGroup) ; foreach ($id in ''epone'', ''eptwo'', ''epthree'') { [Void]$EpisodeID.Add($id) ; $KeywordMap[$id] = $Keyword[0] } ; Write-Output (''MATCH {0}'' -f $MatchFunction) }'
			'function Request-VideoInfoBatch { Param ($EpisodeIDs) ; Write-Output (''BATCH {0}'' -f ($EpisodeIDs -join '','')) }'
			'function Update-VideoList { Param ($Keyword, $EpisodeID, $Destination) ; Write-Output (''LIST {0} {1}'' -f $EpisodeID, $Keyword) }'
		)
	}
	BeforeEach {
		$script:sandbox = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($dir in 'app', 'down', 'work') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) -Force | Out-Null }
	}
	It 'キーワードに合う番組を、同時にダウンロードする数ずつ先に調べて、リストに足すこと(履歴を確かめる設定: <check>)' -ForEach @(@{ check = '$true' ; match = 'Invoke-HistoryAndListMatchCheck' }, @{ check = '$false' ; match = 'Invoke-ListMatchCheck' }) {
		$output = Invoke-ScriptInSandbox -Name 'generate_list' -Keyword 'ドラマ' -DevFunction $script:generateFunction -Setting ('$script:listGenHistoryCheck = {0}' -f $check), '$script:parallelDownloadFileNum = 2', '$script:enableMultithread = $true'
		$output.Where({ $_ -cmatch '^(MATCH|BATCH|LIST|ERROR) ' }) | Should -Be @(('MATCH {0}' -f $match), 'BATCH epone,eptwo', 'LIST epone ドラマ', 'LIST eptwo ドラマ', 'BATCH epthree', 'LIST epthree ドラマ')
	}
	It '並列処理が無効なら、先に調べずに、リストに足すこと' {
		$output = Invoke-ScriptInSandbox -Name 'generate_list' -Keyword 'ドラマ' -DevFunction $script:generateFunction -Setting '$script:enableMultithread = $false'
		$output.Where({ $_ -cmatch '^(BATCH|LIST|ERROR) ' }) | Should -Be @('LIST epone ドラマ', 'LIST eptwo ドラマ', 'LIST epthree ドラマ')
	}
	It 'キーワードが1つもなければ、直し方を表示して終わること' {
		$output = Invoke-ScriptInSandbox -Name 'generate_list' -Keyword '# コメントだけ' -DevFunction $script:generateFunction
		$output.Where({ $_ -cmatch '^(MATCH|LIST) ' }).Count | Should -Be 0
		$output.Where({ $_ -cmatch '^ERROR ' }).Count | Should -Be 1
	}
}

Describe 'loop.ps1' {
	BeforeAll {
		# 4つの処理の中身は、それぞれのテストで確かめる。ここでは、順番と待ち方を確かめる
		$script:loopFunction = @(
			'function Get-Token {}'
			'function Start-Sleep {}'
			'function Get-VideoLinksFromKeyword { Param ($Keyword) ; Write-Host ''STEP bulk'' }'
			'function Remove-UnMovedTempFile { Write-Host ''STEP trash'' }'
			'function Optimize-HistoryFile { Write-Host ''STEP validate'' }'
			'function Test-WorkStopRequested { [Bool](Get-Variable -Name tvTestStop -Scope Global -ValueOnly -ErrorAction SilentlyContinue) }'
			'function Wait-SaveRequest { Param ($Seconds) ; Write-Host (''WAIT {0}'' -f $Seconds) ; $global:tvTestWait++ ; if ($global:tvTestWait -ge $global:tvTestWaitMax) { $global:tvTestStop = $true } }'
			'function Set-WorkProgress { Param ($Text, $WaitSec) ; if ($WaitSec) { Write-Host (''PROGRESS {0}'' -f $WaitSec) } }'
		)
	}
	BeforeEach {
		$script:sandbox = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($dir in 'app', 'down', 'work', 'save') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) -Force | Out-Null }
	}
	AfterEach { Remove-Variable -Name tvTestStop, tvTestWait, tvTestWaitMax -Scope Global -ErrorAction SilentlyContinue }
	It 'ダウンロード、不要なファイルの削除、検証、移動の順に実行し、設定した時間を1分ずつに分けて待ち、残り時間を5分ごとに表示すること(<Setting>)' -ForEach @(
		@{ Setting = '$script:loopIntervalMin = 3' ; Progress = 180 ; FirstWait = 60 ; WaitMax = 3 ; Texts = @('3分') }
		@{ Setting = '$script:loopIntervalMin = 10' ; Progress = 600 ; FirstWait = 60 ; WaitMax = 10 ; Texts = '10分', '5分' }
		@{ Setting = '$script:loopIntervalMin = 11.5' ; Progress = 690 ; FirstWait = 30 ; WaitMax = 12 ; Texts = '12分', '10分', '5分' }
		@{ Setting = '$script:loopCycle = 3720 # 以前の設定(秒)' ; Progress = 3720 ; FirstWait = 60 ; WaitMax = 12 ; Texts = '1時間2分', '1時間0分', '55分', '50分' }
	) {
		$global:tvTestWait = 0
		$global:tvTestWaitMax = $WaitMax
		$output = Invoke-ScriptInSandbox -Name 'loop' -Keyword 'ドラマ' -DevFunction $script:loopFunction -Setting '$script:preferredLanguage = ''ja-JP''', $Setting, ('$script:saveBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'save'))
		$output.Where({ $_ -cmatch '^(STEP|WAIT|PROGRESS|ERROR) ' }) | Should -Be (@('STEP bulk', 'STEP trash', 'STEP validate', ('PROGRESS {0}' -f $Progress), ('WAIT {0}' -f $FirstWait)) + @('WAIT 60') * ($WaitMax - 1))
		$waitLines = @($output -match '(待機します|残り.+に開始)')
		$waitLines.Count | Should -Be $Texts.Count -Because '始めに1行と、残りが5分の倍数になるたびに1行。残りが0になったときは表示しない'
		$waitLines[0] | Should -Match ('^{0}待機します\(次の開始は(\d+/\d+ )?\d+:\d\dごろ\)$' -f $Texts[0])
		for ($i = 1 ; $i -lt $Texts.Count ; $i++) {
			$waitLines[$i] | Should -Match ('^█*▁* 残り{0}\((\d+/\d+ )?\d+:\d\dごろに開始\)$' -f $Texts[$i])
		}
	}
	It '番組を調べない設定でも、最後の移動まで実行すること' {
		New-TestVideo 'down/番組/a.mp4'
		New-Item -ItemType Directory -Path (Join-Path $script:sandbox 'save/番組') -Force | Out-Null
		$global:tvTestStop = $true
		$output = Invoke-ScriptInSandbox -Name 'loop' -Keyword 'ドラマ' -DevFunction $script:loopFunction -Setting '$script:disableValidation = $true', ('$script:saveBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'save'))
		$output.Where({ $_ -cmatch '^ERROR ' }) | Should -BeNullOrEmpty
		Test-Path -LiteralPath (Join-Path $script:sandbox 'save/番組/a.mp4') | Should -BeTrue
	}
	It '終わったら止める指示があれば、1周で終わり、待たないこと' {
		$global:tvTestStop = $true
		$output = Invoke-ScriptInSandbox -Name 'loop' -Keyword 'ドラマ' -DevFunction $script:loopFunction -Setting ('$script:saveBaseDir = ''{0}''' -f (Join-Path $script:sandbox 'save'))
		$output.Where({ $_ -cmatch '^(STEP|WAIT|PROGRESS|ERROR) ' }) | Should -Be @('STEP bulk', 'STEP trash', 'STEP validate')
	}
}

Describe 'debug_console.ps1、gui_find_expiring.ps1、gui_count_keyword.ps1' {
	BeforeEach {
		$script:sandbox = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($dir in 'app', 'down', 'work') { New-Item -ItemType Directory -Path (Join-Path $script:sandbox $dir) -Force | Out-Null }
	}
	It 'デバッグ用のコンソールは、設定と使えるコマンドを表示して、関数を使える状態にすること' {
		$output = Invoke-ScriptInSandbox -Name 'debug_console' -Argument @() -DevFunction 'function Get-Token { Write-Output ''TOKEN'' }', 'function Start-Sleep {}'
		$output.Where({ $_ -cmatch '^ERROR ' }).Count | Should -Be 0
		$output | Should -Contain 'TOKEN'
		($output -join "`n") | Should -Match 'Invoke-VideoDownload -episodeID'
	}
	It '配信終了が近い番組を探すスクリプトは、14日以内に終わる番組を探すこと' {
		$output = Invoke-ScriptInSandbox -Name 'gui/gui_find_expiring' -Argument @() -DevFunction 'function Get-Token {}', 'function Find-ExpiringEpisode { Param ($Days) ; Write-Output (''EXPIRING {0}'' -f $Days) }'
		$output.Where({ $_ -cmatch '^(EXPIRING|ERROR) ' }) | Should -Be @('EXPIRING 14')
	}
	It '番組の数を調べるスクリプトは、順に調べて、失敗が続いたらやめること' {
		$global:tvCountShared = [Hashtable]::Synchronized(@{ Queue = @('a', 'x1', 'b', 'x2', 'x3', 'x4', 'c') ; AskedAt = [DateTime]::UtcNow ; Found = [Hashtable]::Synchronized(@{}) ; IsBlocked = $false })
		try {
			Invoke-ScriptInSandbox -Name 'gui/gui_count_keyword' -Argument $global:tvCountShared -DevFunction 'function Get-Token {}', 'function Start-Sleep {}', 'function Measure-KeywordEpisode { Param ($Keyword) ; if ($Keyword -like ''x*'') { throw ''x'' } ; return 3 }' | Out-Null
			$global:tvCountShared.Found.Keys | Sort-Object | Should -Be @('a', 'b', 'x1', 'x2', 'x3', 'x4')
			$global:tvCountShared.Found['b'].Count | Should -Be 3
			$global:tvCountShared.Found['x1'].Count | Should -Be -1
			$global:tvCountShared.IsBlocked | Should -BeTrue
		} finally { Remove-Variable -Name tvCountShared -Scope Global }
	}
}
