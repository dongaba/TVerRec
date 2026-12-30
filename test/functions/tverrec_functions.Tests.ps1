Import-Module Pester -MinimumVersion 6.0

# * 複数の関数ファイルにまたがるテスト。1つの関数ファイルのテストは、tverrec_○○_functions.Tests.ps1 に書く
BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	. (Join-Path $PSScriptRoot 'tverrec_functions.TestSetup.ps1')
}

AfterAll {
	if ($script:cleanupUserSetting) { Remove-Item -LiteralPath $script:userSettingPath -ErrorAction SilentlyContinue }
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
