Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$targetFile = Join-Path $script:repoRoot 'src/functions/update_tverrec.ps1'
	Write-Host ('　テスト対象: {0}' -f $targetFile)
	# update_tverrec.ps1は読み込むと更新処理が走るスクリプトのため、dot-sourceせず、関数の定義だけを取り出して使う
	$tokens = $null ; $parseErrors = $null
	$ast = [System.Management.Automation.Language.Parser]::ParseFile($targetFile, [ref]$tokens, [ref]$parseErrors)
	$funcAst = $ast.Find({ param ($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq 'Move-File' }, $true)
	if (-not $funcAst) { throw 'Move-File の定義が見つかりません' }
	. ([ScriptBlock]::Create($funcAst.Extent.Text))
	Write-Host ('　テスト対象の関数を読み込みました')
}

#----------------------------------------------------------------------
# ディレクトリの上書き移動
#----------------------------------------------------------------------
Describe 'Move-File' {
	BeforeEach {
		$script:mvRoot = Join-Path $TestDrive ('mv{0}' -f [Guid]::NewGuid().ToString('N'))
		$script:mvSrc = Join-Path $script:mvRoot 'src'
		$script:mvDst = Join-Path $script:mvRoot 'dst'
		New-Item -ItemType Directory -Path $script:mvSrc, $script:mvDst -Force | Out-Null
		function script:Set-TestText { Param ([String]$Path, [String]$Text) ; New-Item -ItemType Directory -Path (Split-Path $Path -Parent) -Force | Out-Null ; Set-Content -LiteralPath $Path -Value $Text -NoNewline }
		function script:Get-TestText { Param ([String]$Path) ; [IO.File]::ReadAllText($Path) }
	}
	It 'ファイルを、移動先に存在しなければそのまま移動すること' {
		Set-TestText (Join-Path $script:mvSrc 'a.txt') 'new'
		Move-File -source (Join-Path $script:mvSrc 'a.txt') -destination (Join-Path $script:mvDst 'a.txt') | Out-Null
		Test-Path -LiteralPath (Join-Path $script:mvSrc 'a.txt') | Should -BeFalse
		Get-TestText (Join-Path $script:mvDst 'a.txt') | Should -Be 'new'
	}
	It 'ファイルは、移動先に同名ファイルがあれば上書きすること' {
		Set-TestText (Join-Path $script:mvSrc 'a.txt') 'new'
		Set-TestText (Join-Path $script:mvDst 'a.txt') 'old'
		Move-File -source (Join-Path $script:mvSrc 'a.txt') -destination (Join-Path $script:mvDst 'a.txt') | Out-Null
		Get-TestText (Join-Path $script:mvDst 'a.txt') | Should -Be 'new'
	}
	It 'ファイルの移動では「移動元 → 移動先」を出力すること' {
		Set-TestText (Join-Path $script:mvSrc 'a.txt') 'new'
		$out = @(Move-File -source (Join-Path $script:mvSrc 'a.txt') -destination (Join-Path $script:mvDst 'a.txt'))
		$out.Count | Should -Be 1
		$out[0] | Should -BeLike '* → *'
	}
	It 'ディレクトリは、移動先に存在するなら中身を再帰的に上書きして統合し、移動元は削除すること' {
		Set-TestText (Join-Path $script:mvSrc 'a.txt') 'new-a'
		Set-TestText (Join-Path $script:mvSrc 'sub/b.txt') 'new-b'
		Set-TestText (Join-Path $script:mvSrc 'sub/deep/c.txt') 'new-c'
		Set-TestText (Join-Path $script:mvSrc 'only-new/d.txt') 'new-d'
		Set-TestText (Join-Path $script:mvDst 'a.txt') 'old-a'
		Set-TestText (Join-Path $script:mvDst 'keep.txt') 'keep'
		Set-TestText (Join-Path $script:mvDst 'sub/b.txt') 'old-b'
		Set-TestText (Join-Path $script:mvDst 'sub/keep2.txt') 'keep2'
		Move-File -source $script:mvSrc -destination $script:mvDst | Out-Null
		Get-TestText (Join-Path $script:mvDst 'a.txt') | Should -Be 'new-a'
		Get-TestText (Join-Path $script:mvDst 'sub/b.txt') | Should -Be 'new-b'
		Get-TestText (Join-Path $script:mvDst 'sub/deep/c.txt') | Should -Be 'new-c'
		Get-TestText (Join-Path $script:mvDst 'only-new/d.txt') | Should -Be 'new-d'
		Get-TestText (Join-Path $script:mvDst 'keep.txt') | Should -Be 'keep'
		Get-TestText (Join-Path $script:mvDst 'sub/keep2.txt') | Should -Be 'keep2'
		Test-Path -LiteralPath $script:mvSrc | Should -BeFalse
	}
	It 'ディレクトリは、移動先に存在しなければディレクトリごと移動すること' {
		Set-TestText (Join-Path $script:mvSrc 'sub/b.txt') 'new-b'
		$newDst = Join-Path $script:mvRoot 'newdst'
		Move-File -source $script:mvSrc -destination $newDst | Out-Null
		Get-TestText (Join-Path $newDst 'sub/b.txt') | Should -Be 'new-b'
		Test-Path -LiteralPath $script:mvSrc | Should -BeFalse
	}
	It 'アップデータ自身(update_tverrec.*)は移動せず、移動先の既存のアップデータも上書きしないこと' {
		Set-TestText (Join-Path $script:mvSrc 'update_tverrec.ps1') 'new-updater'
		Set-TestText (Join-Path $script:mvSrc 'update_tverrec.sh') 'new-updater-sh'
		Set-TestText (Join-Path $script:mvSrc 'other.txt') 'other'
		Set-TestText (Join-Path $script:mvDst 'update_tverrec.ps1') 'running-updater'
		Move-File -source $script:mvSrc -destination $script:mvDst | Out-Null
		Get-TestText (Join-Path $script:mvDst 'update_tverrec.ps1') | Should -Be 'running-updater'
		Test-Path -LiteralPath (Join-Path $script:mvDst 'update_tverrec.sh') | Should -BeFalse
		Get-TestText (Join-Path $script:mvDst 'other.txt') | Should -Be 'other'
	}
	It '入れ子のディレクトリにあるアップデータ自身も移動しないこと' {
		Set-TestText (Join-Path $script:mvSrc 'sub/update_tverrec.ps1') 'new-updater'
		Set-TestText (Join-Path $script:mvSrc 'sub/x.txt') 'x'
		Set-TestText (Join-Path $script:mvDst 'sub/keep.txt') 'keep'
		Move-File -source $script:mvSrc -destination $script:mvDst | Out-Null
		Test-Path -LiteralPath (Join-Path $script:mvDst 'sub/update_tverrec.ps1') | Should -BeFalse
		Get-TestText (Join-Path $script:mvDst 'sub/x.txt') | Should -Be 'x'
	}
	It '移動元が存在しなければ、-ErrorAction Stopを指定したときに例外になること' {
		{ Move-File -source (Join-Path $script:mvRoot 'missing.txt') -destination (Join-Path $script:mvDst 'missing.txt') -ErrorAction Stop } | Should -Throw
	}
}

#----------------------------------------------------------------------
# 廃止したファイルの削除
#----------------------------------------------------------------------
Describe '廃止したファイルの削除' {
	It '廃止した「<file>」を、リポジトリに残さず、更新したときに利用者の環境からも削除すること' -ForEach @(
		@{ file = 'src/generate_list_child.ps1' }
		@{ file = 'src/functions/initialize_child.ps1' }
		@{ file = 'test/functions/initialize_child.Tests.ps1' }
		@{ file = 'resources/docker/beta/Dockerfile' }
		@{ file = 'resources/docker/dev/Dockerfile' }
		@{ file = 'win/TVerRec_Legacy.cmd' }
		@{ file = 'win/Setting_Legacy.cmd' }
		@{ file = 'src/gui/gui_main.ps1' }
		@{ file = 'src/gui/gui_setting.ps1' }
		@{ file = 'src/gui/gui_label_functions.ps1' }
		@{ file = 'src/gui/gui_wpf_functions.ps1' }
		@{ file = 'resources/b64' }
		@{ file = 'resources/xaml' }
		@{ file = 'README.en.md' }
	) {
		Test-Path -LiteralPath (Join-Path $script:repoRoot $file) | Should -BeFalse
		$text = Get-Content -LiteralPath (Join-Path $script:repoRoot 'src/functions/update_tverrec.ps1') -Raw
		$text | Should -Match ([Regex]::Escape(("Remove-IfExist -Path (Join-Path `$script:scriptRoot '../{0}')" -f $file)))
	}
}

#----------------------------------------------------------------------
# 実行権限の付与
#----------------------------------------------------------------------
Describe '実行権限の付与' -Skip:$IsWindows {
	BeforeAll {
		# 更新処理の中の、実行権限を付与する部分だけを取り出して使う
		$ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:repoRoot 'src/functions/update_tverrec.ps1'), [ref]$null, [ref]$null)
		$ifAst = @($ast.EndBlock.Statements.Where({ ($_ -is [System.Management.Automation.Language.IfStatementAst]) -and ($_.Extent.Text -match 'chmod') }))
		if ($ifAst.Count -ne 1) { throw '実行権限を付与する処理が見つかりません' }
		$script:chmodBlock = [ScriptBlock]::Create($ifAst[0].Extent.Text)
	}
	It 'TVerRecのフォルダのパスが「<name>」でも、すべてのシェルスクリプトに実行権限を付けること' -ForEach @(@{ name = 'TVerRec' }, @{ name = 'TVer Rec' }, @{ name = 'TVer[1] Rec' }) {
		$root = Join-Path $TestDrive $name
		[IO.Directory]::CreateDirectory((Join-Path $root 'src')) | Out-Null
		[IO.Directory]::CreateDirectory((Join-Path $root 'unix/cui')) | Out-Null
		$files = @('unix/a.sh', 'unix/b.sh', 'unix/c.command', 'unix/cui/d.sh').ForEach({ Join-Path $root $_ })
		foreach ($file in $files) { [IO.File]::WriteAllText($file, '') ; [IO.File]::SetUnixFileMode($file, [IO.UnixFileMode]'UserRead, UserWrite') }
		$script:scriptRoot = Join-Path $root 'src'
		& $script:chmodBlock | Out-Null
		foreach ($file in $files) { [IO.File]::GetUnixFileMode($file).HasFlag([IO.UnixFileMode]::UserExecute) | Should -BeTrue -Because $file }
	}
}

#----------------------------------------------------------------------
# スクリプトとして実行したときの動作(ダウンロードから配置、旧バージョンからの移行まで)
#----------------------------------------------------------------------
Describe 'update_tverrec.ps1をスクリプトとして実行したとき' {
	BeforeAll {
		function script:Set-UtText { Param ([String]$Path, [String]$Text) ; [IO.Directory]::CreateDirectory((Split-Path $Path -Parent)) | Out-Null ; [IO.File]::WriteAllText($Path, $Text) }
		function script:Get-UtText { Param ([String]$Path) ; [IO.File]::ReadAllText((Join-Path $script:utRoot $Path)) }
		function script:Test-UtPath { Param ([String]$Path) ; Test-Path -LiteralPath (Join-Path $script:utRoot $Path) }
		# フォルダの中の全ファイルの「相対パス=内容」の一覧(何も変わっていないことの確認用。作業ディレクトリは除く)
		function script:Get-UtSnapshot {
			$root = [IO.Path]::GetFullPath($script:utRoot)
			@([IO.Directory]::GetFiles($root, '*', [IO.SearchOption]::AllDirectories).Where({ $_ -notmatch 'tverrec-update-temp' }) | Sort-Object | ForEach-Object { '{0}={1}' -f $_.Substring($root.Length), [IO.File]::ReadAllText($_) })
		}
		# * 本物のTVerRecのフォルダに触れないよう、一時ディレクトリに旧バージョンのTVerRecを作り、その中のupdate_tverrec.ps1を実行する
		function script:Initialize-UtInstall {
			Param ([String]$Name = 'TVerRec', [String]$Channel = 'release')
			$script:utRoot = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N')) $Name
			# 計測用の写し(test/run_coverage.ps1 が作る)があれば、その場所で実行する(フォルダの名前を変えて確かめるテストは除く)
			$coverageRoot = if ($env:TVERREC_COVERAGE_APP) { '{0}_updater' -f $env:TVERREC_COVERAGE_APP } else { '' }
			if (($Name -eq 'TVerRec') -and $coverageRoot -and (Test-Path -LiteralPath (Join-Path $coverageRoot 'src/functions/update_tverrec.ps1'))) {
				$script:utRoot = $coverageRoot
				foreach ($item in @(Get-ChildItem -LiteralPath $script:utRoot -Force)) { Remove-Item -LiteralPath $item.FullName -Recurse -Force }
			}
			$updater = Join-Path $script:utRoot 'src/functions/update_tverrec.ps1'
			[IO.Directory]::CreateDirectory((Split-Path $updater -Parent)) | Out-Null
			Copy-Item -LiteralPath $targetFile -Destination $updater
			$files = @{
				'VERSION'                     = '3.4.9'
				'src/loop.ps1'                = 'old-loop'
				'src/functions/old.ps1'       = 'old-func'
				'unix/a.sh'                   = 'old-sh'
				'unix/update_tverrec.sh'      = 'old-launcher'
				'win/a.cmd'                   = 'old-cmd'
				'log/my.log'                  = 'my-log'
				'bin/ffmpeg'                  = 'my-ffmpeg'
				'conf/system_setting.ps1'     = "`$script:timeoutSec = 5`n"
				'conf/user_setting.ps1'       = "# 自分の設定`n`$script:updateChannel = '$Channel'`n`$script:downloadBaseDir = '/保存先/a b'`n"
				'conf/keyword.conf'           = "キーワード`n"
				'conf/ignore.conf'            = "除外`n"
			}
			foreach ($file in $files.Keys) { Set-UtText (Join-Path $script:utRoot $file) $files[$file] }
		}
		# * 更新処理は、テストを実行する側の$ErrorActionPreferenceを引き継ぐ(GitHub Actionsのpwshでは、Stopになっている)
		#   利用者が実行するとき(pwsh -NoProfile update_tverrec.ps1)は既定のContinueなので、それに合わせる
		#   (Stopのままだと、Move-Itemの失敗で処理が止まるため、「エラーが出ても先へ進んでしまう」という利用者の環境での動きを確認できない)
		function script:Invoke-UtUpdater { $ErrorActionPreference = 'Continue' ; & (Join-Path $script:utRoot 'src/functions/update_tverrec.ps1') *>&1 | ForEach-Object { [String]$_ } }

		# 配布物のzip(GitHubのzipと同じく、先頭にフォルダが1つある)
		$script:utZip = Join-Path $TestDrive 'ut-release.zip'
		$zipSource = Join-Path $TestDrive 'ut-zip'
		$newFiles = @{
			'VERSION'                          = '4.0.0'
			'.gitignore'                       = 'new'
			'src/loop.ps1'                     = 'new-loop'
			'src/functions/added.ps1'          = 'new-func'
			'src/functions/update_tverrec.ps1' = 'new-updater'
			'src/gui/added/deep.ps1'           = 'new-deep'
			'src/functions/setting_migration_functions.ps1' = [IO.File]::ReadAllText((Join-Path $script:repoRoot 'src/functions/setting_migration_functions.ps1'))
			'test/functions/update_tverrec.Tests.ps1' = 'new-test'
			'unix/a.sh'                        = 'new-sh'
			'unix/b.sh'                        = 'new-sh'
			'unix/TVerRec.command'             = 'new'
			'unix/update_tverrec.sh'           = 'new-launcher'
			'win/a.cmd'                        = 'new-cmd'
			'conf/system_setting.ps1'          = "`$script:timeoutSec = 60`n"
			'resources/sample/list.sample.csv' = 'sample'
		}
		foreach ($file in $newFiles.Keys) { Set-UtText (Join-Path $zipSource 'dongaba-TVerRec-0123abc' $file) $newFiles[$file] }
		[IO.Compression.ZipFile]::CreateFromDirectory($zipSource, $script:utZip)
		# 入力を受け付けられるかの判定は、テストの実行環境に左右されないように、Mockで置き換える(Mockするには、関数があらかじめ必要)
		function script:Test-InputAvailable { $true }
	}
	BeforeEach {
		$script:utAnswer = 'yes'
		Mock Test-InputAvailable { $true }
		Mock Read-Host { $utAnswer }
		Push-Location
		$script:utDownloaded = [System.Collections.Generic.List[String]]::new()
		Mock Invoke-RestMethod { @([PSCustomObject]@{ prerelease = $true ; zipball_url = 'https://example.test/pre.zip' }, [PSCustomObject]@{ prerelease = $false ; zipball_url = 'https://example.test/release.zip' }, [PSCustomObject]@{ prerelease = $false ; zipball_url = 'https://example.test/older.zip' }) }
		# * $script:を付けると、呼び出し元のupdate_tverrec.ps1の変数を指すため、付けない
		Mock Invoke-WebRequest { $utDownloaded.Add([String]$Uri) ; Copy-Item -LiteralPath $utZip -Destination $OutFile }
	}
	AfterEach { Pop-Location }

	It 'フォルダのパスが「<name>」でも、新しいファイルを配置し、作業ディレクトリを残さないこと' -ForEach @(@{ name = 'TVerRec' }, @{ name = 'TVer Rec' }) {
		Initialize-UtInstall -Name $name
		$out = Invoke-UtUpdater
		Get-UtText 'VERSION' | Should -Be '4.0.0'
		Get-UtText '.gitignore' | Should -Be 'new'
		Get-UtText 'src/loop.ps1' | Should -Be 'new-loop'
		Get-UtText 'src/functions/added.ps1' | Should -Be 'new-func'
		Get-UtText 'src/gui/added/deep.ps1' | Should -Be 'new-deep'
		Get-UtText 'win/a.cmd' | Should -Be 'new-cmd'
		(Get-UtText 'conf/system_setting.ps1').Trim() | Should -Be '$script:timeoutSec = 60'
		Test-UtPath 'tverrec-update-temp' | Should -BeFalse
		($out -join "`n") | Should -Match 'アップデートを終了しました'
	}
	It '利用者の設定・キーワード・ログ・ツールは、そのまま残すこと' {
		Initialize-UtInstall
		$paths = 'conf/user_setting.ps1', 'conf/keyword.conf', 'conf/ignore.conf', 'log/my.log', 'bin/ffmpeg'
		$before = $paths.ForEach({ (Get-UtText $_).TrimEnd() })
		Invoke-UtUpdater | Out-Null
		$after = $paths.ForEach({ (Get-UtText $_).TrimEnd() -replace "`r`n", "`n" })
		$after | Should -Be $before
	}
	It '更新の前に、設定と履歴をバックアップし、新しい5個だけを残すこと' {
		Initialize-UtInstall
		Set-UtText (Join-Path $script:utRoot 'db/history.csv') 'my-history'
		# 拡張子やフォルダの深さにかかわらず、confとdbの中身をまるごと保存すること(処理中だけ使うファイルと、隠しファイルを除く)
		Set-UtText (Join-Path $script:utRoot 'db/video_detail.tsv') 'cache'
		Set-UtText (Join-Path $script:utRoot 'conf/番組表.xlsx') 'mine'
		Set-UtText (Join-Path $script:utRoot 'conf/old/keyword.conf.bak') 'mine'
		foreach ($name in 'conf/.smbdeleteAAA', 'db/.gitkeep', 'db/history.lock', 'db/saved_episode.csv.123.tmp') { Set-UtText (Join-Path $script:utRoot $name) 'temp' }
		Set-UtText (Join-Path $script:utRoot 'container-data/remote.json') '{}'
		# コンテナの中のTailscaleのログインの情報は、写さない
		Set-UtText (Join-Path $script:utRoot 'container-data/tailscale/tailscaled.state') 'secret'
		foreach ($i in 1..6) { Set-UtText (Join-Path $script:utRoot ('backup/tverrec-backup_2026010{0}-000000_v3.4.8.zip' -f $i)) 'old' }
		Set-UtText (Join-Path $script:utRoot 'backup/memo.txt') 'mine'
		# ほかの処理が書き込み中のファイルも保存できること
		$stream = [IO.File]::Open((Join-Path $script:utRoot 'db/history.csv'), 'Open', 'ReadWrite', 'ReadWrite')
		try { $out = Invoke-UtUpdater } finally { $stream.Dispose() }
		($out -join "`n") | Should -Match 'tverrec-backup_'
		$zips = @(Get-ChildItem -LiteralPath (Join-Path $script:utRoot 'backup') -Filter '*.zip' | Sort-Object Name)
		$zips.Count | Should -Be 5
		$zips[0].Name | Should -Be 'tverrec-backup_20260103-000000_v3.4.8.zip'
		$zips[-1].Name | Should -Match '^tverrec-backup_\d{8}-\d{6}_v3\.4\.9\.zip$'
		Test-UtPath 'backup/memo.txt' | Should -BeTrue
		if (!$IsWindows) { [String]$zips[-1].UnixMode | Should -Be '-rw-------' }
		$restored = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		[IO.Compression.ZipFile]::ExtractToDirectory($zips[-1].FullName, $restored)
		[IO.Directory]::GetFiles($restored, '*', 'AllDirectories').ForEach({ [IO.Path]::GetRelativePath($restored, $_).Replace('\', '/') }) | Sort-Object | Should -Be (@('conf/ignore.conf', 'conf/keyword.conf', 'conf/old/keyword.conf.bak', 'conf/system_setting.ps1', 'conf/user_setting.ps1', 'conf/番組表.xlsx', 'container-data/remote.json', 'db/history.csv', 'db/video_detail.tsv') | Sort-Object)
		Get-Content -LiteralPath (Join-Path $restored 'db/history.csv') -Raw | Should -Be 'my-history'
		(Get-Content -LiteralPath (Join-Path $restored 'conf/system_setting.ps1') -Raw).Trim() | Should -Be '$script:timeoutSec = 5'
	}
	It 'バックアップに失敗したら、例外にして、何も変えないこと' {
		Initialize-UtInstall
		# backupという名前のファイルがあると、フォルダを作れない
		Set-UtText (Join-Path $script:utRoot 'backup') 'file'
		$before = Get-UtSnapshot
		{ Invoke-UtUpdater } | Should -Throw '*バックアップに失敗したため、更新を中止しました*'
		Get-UtSnapshot | Should -Be $before
		Test-UtPath 'tverrec-update-temp' | Should -BeFalse
	}
	It 'アップデータ自身は置き換えず、次の起動時に更新するための目印のファイルを作ること' {
		Initialize-UtInstall
		$updaterBefore = Get-UtText 'src/functions/update_tverrec.ps1'
		Invoke-UtUpdater | Out-Null
		Get-UtText 'src/functions/update_tverrec.ps1' | Should -Be $updaterBefore
		Get-UtText 'unix/update_tverrec.sh' | Should -Be 'old-launcher'
		Test-UtPath 'log/updater_update.txt' | Should -BeTrue
	}
	It '更新チャンネルが「<channel>」なら、<url> を取得すること' -ForEach @(
		@{ channel = 'release' ; url = 'https://example.test/release.zip' }
		@{ channel = 'prerelease' ; url = 'https://example.test/pre.zip' }
		@{ channel = 'master' ; url = 'https://github.com/dongaba/TVerRec/archive/refs/heads/master.zip' }
		@{ channel = 'beta' ; url = 'https://github.com/dongaba/TVerRec/archive/refs/heads/beta.zip' }
		@{ channel = 'dev' ; url = 'https://github.com/dongaba/TVerRec/archive/refs/heads/dev.zip' }
	) {
		Initialize-UtInstall -Channel $channel
		Invoke-UtUpdater | Out-Null
		@($script:utDownloaded) | Should -Be @($url)
	}
	It 'user_setting.ps1がなくても、安定版に更新し、user_setting.ps1を作らないこと' {
		Initialize-UtInstall
		Remove-Item -LiteralPath (Join-Path $script:utRoot 'conf/user_setting.ps1')
		Invoke-UtUpdater | Out-Null
		@($script:utDownloaded) | Should -Be @('https://example.test/release.zip')
		Get-UtText 'VERSION' | Should -Be '4.0.0'
		Test-UtPath 'conf/user_setting.ps1' | Should -BeFalse
	}
	It 'リリースの情報を取得できなければ、例外にして、何も変えないこと' {
		Initialize-UtInstall
		Mock Invoke-RestMethod { throw 'network down' }
		$before = Get-UtSnapshot
		{ Invoke-UtUpdater } | Should -Throw '*ダウンロードに失敗しました*'
		Get-UtSnapshot | Should -Be $before
	}
	It 'zipのダウンロードに失敗したら、例外にして、何も変えないこと' {
		Initialize-UtInstall
		Mock Invoke-WebRequest { throw 'network down' }
		$before = Get-UtSnapshot
		{ Invoke-UtUpdater } | Should -Throw '*ダウンロードに失敗しました*'
		Get-UtSnapshot | Should -Be $before
	}
	It 'ダウンロードしたzipが壊れていたら、例外にして何も変えず、もう一度実行すれば更新できること' {
		Initialize-UtInstall
		Mock Invoke-WebRequest { Set-Content -LiteralPath $OutFile -Value 'not a zip' -NoNewline }
		$before = Get-UtSnapshot
		{ Invoke-UtUpdater } | Should -Throw '*解凍に失敗しました*'
		Get-UtSnapshot | Should -Be $before
		Mock Invoke-WebRequest { Copy-Item -LiteralPath $utZip -Destination $OutFile }
		Invoke-UtUpdater | Out-Null
		Get-UtText 'VERSION' | Should -Be '4.0.0'
		Test-UtPath 'tverrec-update-temp' | Should -BeFalse
	}
	It '上書きできないファイルがあれば、ほかのファイルは更新したうえで例外にし、VERSIONは古いまま残して、もう一度実行すれば更新が終わること' {
		# * VERSIONだけが新しくなると、古いファイルが混ざったまま、次の起動時の「新しいバージョンがあります」の案内も出なくなる
		if (!$IsWindows -and ((& id -u) -eq '0')) { Set-ItResult -Skipped -Because 'rootは書き込み権限のないフォルダにも書き込めるため' ; return }
		Initialize-UtInstall
		$lockDirs = @('src/functions', 'win').ForEach({ Join-Path $script:utRoot $_ })
		$lockFiles = @()
		if ($IsWindows) {
			# 使用中のファイル(ほかのプロセスが開いているファイル)
			Set-UtText (Join-Path $script:utRoot 'src/functions/added.ps1') 'old-func'
			$lockFiles = @('src/functions/added.ps1', 'win/a.cmd').ForEach({ [IO.File]::Open((Join-Path $script:utRoot $_), 'Open', 'Read', 'None') })
		} else { $lockDirs.ForEach({ [IO.File]::SetUnixFileMode($_, [IO.UnixFileMode]'UserRead, UserExecute') }) }
		$output = [System.Collections.Generic.List[String]]::new()
		try { { Invoke-UtUpdater | ForEach-Object { $output.Add($_) } } | Should -Throw '*配置に失敗しました*もう一度アップデートしてください*' }
		finally {
			$lockFiles.ForEach({ $_.Dispose() })
			if (!$IsWindows) { $lockDirs.ForEach({ [IO.File]::SetUnixFileMode($_, [IO.UnixFileMode]'UserRead, UserWrite, UserExecute') }) }
		}
		# 配置できなかったファイルは、1つずつ別の行に、「..」を含まないパスで表示する(例外のメッセージに入れると、改行が空白に置き換えられて、1行につながって表示される)
		$notPlaced = @($output.Where({ $_ -like '*配置できませんでした: *' }))
		$notPlaced.Count | Should -Be $(if ($IsWindows) { 2 } else { 3 })
		@($notPlaced -like '*added.ps1*').Count | Should -Be 1
		@($notPlaced -like '*a.cmd*').Count | Should -Be 1
		$notPlaced -join "`n" | Should -Not -Match '[\\/]\.\.[\\/]'
		Get-UtText 'src/loop.ps1' | Should -Be 'new-loop'
		Get-UtText 'unix/a.sh' | Should -Be 'new-sh'
		Get-UtText 'win/a.cmd' | Should -Be 'old-cmd'
		Get-UtText 'VERSION' | Should -Be '3.4.9'
		Invoke-UtUpdater | Out-Null
		Get-UtText 'src/functions/added.ps1' | Should -Be 'new-func'
		Get-UtText 'win/a.cmd' | Should -Be 'new-cmd'
		Get-UtText 'VERSION' | Should -Be '4.0.0'
	}
	It 'シェルスクリプトに実行権限を付けること' -Skip:$IsWindows {
		Initialize-UtInstall
		Invoke-UtUpdater | Out-Null
		foreach ($file in 'unix/a.sh', 'unix/b.sh', 'unix/TVerRec.command') { [IO.File]::GetUnixFileMode((Join-Path $script:utRoot $file)).HasFlag([IO.UnixFileMode]::UserExecute) | Should -BeTrue -Because $file }
	}
	It '履歴にsubtitle列がなければ、内容を変えずに列を足し、元の履歴を.bakに残すこと' {
		Initialize-UtInstall
		$history = "`"videoPage`",`"title`"`n`"https://example.test/1`",`"題,`"`"引用`"`"`"`n`"https://example.test/2`",`"題2`"`n"
		Set-UtText (Join-Path $script:utRoot 'db/history.csv') $history
		Invoke-UtUpdater | Out-Null
		$rows = @(Import-Csv -LiteralPath (Join-Path $script:utRoot 'db/history.csv') -Encoding UTF8)
		$rows.videoPage | Should -Be @('https://example.test/1', 'https://example.test/2')
		$rows.title | Should -Be @('題,"引用"', '題2')
		$rows.subtitle | Should -Be @('', '')
		Get-UtText 'db/history.csv.bak' | Should -Be $history
	}
	It '履歴にsubtitle列があれば、履歴を書き換えないこと' {
		Initialize-UtInstall
		$history = "`"videoPage`",`"subtitle`"`n`"https://example.test/1`",`"1`"`n"
		Set-UtText (Join-Path $script:utRoot 'db/history.csv') $history
		Invoke-UtUpdater | Out-Null
		Get-UtText 'db/history.csv' | Should -Be $history
		Test-UtPath 'db/history.csv.bak' | Should -BeFalse
	}
	It '古い版(v2.9.7以前)のリストをdbフォルダに移して足りない列を足し、使わなくなったファイルとフォルダを削除すること' {
		Initialize-UtInstall
		Set-UtText (Join-Path $script:utRoot 'list/list.csv') "seriesName,seriesID,seasonName,seasonID,episodeNo,episodeName,episodeID,media,provider,broadcastDate,endTime,keyword,ignoreWord`n番組,sr1,本編,ss1,1,第1話,ep1,局,系列,1月1日,1月8日,キーワード,`n"
		foreach ($file in 'lib/a.txt', 'img/a.png', 'docker/a', 'db/history.lock', 'src/tverrec_bulk.ps1') { Set-UtText (Join-Path $script:utRoot $file) 'old' }
		Invoke-UtUpdater | Out-Null
		$row = @(Import-Csv -LiteralPath (Join-Path $script:utRoot 'db/list.csv') -Encoding UTF8)
		$row.Count | Should -Be 1
		$row[0].seriesName | Should -Be '番組'
		$row[0].episodeID | Should -Be 'ep1'
		$row[0].PSObject.Properties.Name | Should -Contain 'descriptionText'
		foreach ($path in 'list', 'lib', 'img', 'docker', 'db/history.lock', 'src/tverrec_bulk.ps1') { Test-UtPath $path | Should -BeFalse -Because $path }
	}
	It '設定の変数名の誤り(addBrodcastDate)を直し、ほかの行は変えないこと' {
		Initialize-UtInstall
		Set-UtText (Join-Path $script:utRoot 'conf/user_setting.ps1') "# 自分の設定`n`$script:addBrodcastDate = `$true`n`$script:timeoutSec = 7`n"
		Invoke-UtUpdater | Out-Null
		[IO.File]::ReadAllLines((Join-Path $script:utRoot 'conf/user_setting.ps1')) | Should -Be @('# 自分の設定', '$script:addBroadcastDate = $true', '$script:timeoutSec = 7')
	}
	It '廃止したGUIの設定の行が残っていれば、フォルダを削除したときだけ行を削除し、ほかの行は変えないこと(<hasWeb>)' -ForEach @(@{ hasWeb = $true }, @{ hasWeb = $false }) {
		Initialize-UtInstall
		Set-UtText (Join-Path $script:utRoot 'resources/b64/Icon.b64') 'old'
		if ($hasWeb) { Set-UtText (Join-Path $script:utRoot 'src/gui/gui_web.ps1') 'new' }
		$lines = @('$script:b64Dir = 1', '$script:xamlDir = 2', '$script:iconBase64 = 3', '$script:logoBase64 = 4')
		Set-UtText (Join-Path $script:utRoot 'conf/user_setting.ps1') ((@('$script:timeoutSec = 7') + $lines) -join "`n")
		Invoke-UtUpdater | Out-Null
		[IO.File]::ReadAllLines((Join-Path $script:utRoot 'conf/user_setting.ps1')) | Should -Be (@('$script:timeoutSec = 7') + $(if ($hasWeb) { @() } else { $lines }))
	}
	It '前の版(v<_>)のsystem_setting.ps1を丸ごとコピーした設定から、起動時と同じ行を削除すること' -ForEach @(
		(Get-ChildItem -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'settings') -File -Filter '*.txt').BaseName.Where({ $_ -match '^\d' })
	) {
		. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'src/functions/setting_migration_functions.ps1')
		$text = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) ('settings/{0}.txt' -f $_))).Replace("`r`n", "`n")
		Initialize-UtInstall
		Set-UtText (Join-Path $script:utRoot 'src/gui/gui_web.ps1') 'new'
		Set-UtText (Join-Path $script:utRoot 'conf/user_setting.ps1') $text
		Invoke-UtUpdater | Out-Null
		[IO.File]::ReadAllLines((Join-Path $script:utRoot 'conf/user_setting.ps1')) | Should -Be @((ConvertTo-CurrentUserSetting -Text $text).Replace('addBrodcastDate', 'addBroadcastDate').TrimEnd() -split "`n")
	}
	It 'ループ処理の間隔を、秒から分に書き換え、2回目の更新では変えないこと' {
		$zip = Join-Path $TestDrive ('ut-interval-{0}.zip' -f [Guid]::NewGuid().ToString('N'))
		Copy-Item -LiteralPath $script:utZip -Destination $zip
		$archive = [IO.Compression.ZipFile]::Open($zip, 'Update')
		$name = 'dongaba-TVerRec-0123abc/conf/system_setting.ps1'
		$archive.GetEntry($name).Delete()
		$writer = [IO.StreamWriter]::new($archive.CreateEntry($name).Open())
		$writer.Write("`$script:loopIntervalMin = 60`n") ; $writer.Dispose() ; $archive.Dispose()
		$script:utIntervalZip = $zip
		Mock Invoke-WebRequest { Copy-Item -LiteralPath $utIntervalZip -Destination $OutFile }
		Initialize-UtInstall
		Set-UtText (Join-Path $script:utRoot 'conf/user_setting.ps1') "# 自分の設定`n`$script:loopCycle = 7200 # 間隔`n`$script:timeoutSec = 7`n"
		@(Invoke-UtUpdater) -match '秒.+から分' | Should -Not -BeNullOrEmpty
		$expected = @('# 自分の設定', '$script:loopIntervalMin = 120 # 間隔', '$script:timeoutSec = 7')
		[IO.File]::ReadAllLines((Join-Path $script:utRoot 'conf/user_setting.ps1')) | Should -Be $expected
		Copy-Item -LiteralPath $targetFile -Destination (Join-Path $script:utRoot 'src/functions/update_tverrec.ps1') -Force
		Invoke-UtUpdater | Out-Null
		[IO.File]::ReadAllLines((Join-Path $script:utRoot 'conf/user_setting.ps1')) | Should -Be $expected
	}
	It '分で書く設定がない版を配置したときは、秒の設定を残すこと' {
		Initialize-UtInstall
		Set-UtText (Join-Path $script:utRoot 'conf/user_setting.ps1') "`$script:loopCycle = 7200`n"
		Invoke-UtUpdater | Out-Null
		[IO.File]::ReadAllLines((Join-Path $script:utRoot 'conf/user_setting.ps1')) | Should -Be '$script:loopCycle = 7200'
	}
	It '3.xから4.0.0への更新では、変わることを知らせて確認し、yesのときだけ更新すること' {
		Initialize-UtInstall
		$out = @(Invoke-UtUpdater)
		Should -Invoke Read-Host -Times 1 -Exactly
		$text = $out -join "`n"
		$text | Should -Match '3\.4\.9から4\.0\.0'
		$text | Should -Match 'cuiフォルダ'
		$text | Should -Match 'major update'
		if ($IsWindows) { $text | Should -Match '専用のウィンドウで開くGUI' }
		Get-UtText 'VERSION' | Should -Be '4.0.0'
	}
	It '3.xから4.0.0への更新の確認で「<answer>」と答えたら、何も変えずに終えること' -ForEach @(@{ answer = '' }, @{ answer = 'no' }, @{ answer = 'y' }, @{ answer = 'yes please' }) {
		Initialize-UtInstall
		Set-UtText (Join-Path $script:utRoot 'win/Setting.cmd') 'old'
		$before = Get-UtSnapshot
		$script:utAnswer = $answer
		$out = @(Invoke-UtUpdater)
		Get-UtSnapshot | Should -Be $before
		Test-UtPath 'tverrec-update-temp' | Should -BeFalse
		($out -join "`n") | Should -Match '更新しませんでした'
		($out -join "`n") | Should -Not -Match 'アップデートを終了しました'
	}
	It '確認の入力を受け付けられない実行(タスクスケジューラなど)では、確認で止まらず、3.xのまま何も変えずに終えること' {
		Initialize-UtInstall
		$before = Get-UtSnapshot
		Mock Test-InputAvailable { $false }
		$out = @(Invoke-UtUpdater)
		Should -Invoke Read-Host -Times 0 -Exactly
		Get-UtSnapshot | Should -Be $before
		($out -join "`n") | Should -Match '更新しませんでした'
	}
	It '確認の入力でエラーになったら(pwsh -NonInteractive)、更新しないこと' {
		Initialize-UtInstall
		$before = Get-UtSnapshot
		Mock Read-Host { throw 'NonInteractive' }
		Invoke-UtUpdater | Out-Null
		Get-UtSnapshot | Should -Be $before
	}
	It '入っている版が「<version>」なら、確認の回数は<times>回であること' -ForEach @(@{ version = '2.9.9' ; times = 1 }, @{ version = '3.5.0' ; times = 1 }, @{ version = $null ; times = 1 }, @{ version = '4.0.0' ; times = 0 }, @{ version = 'v4.0.0 beta 1' ; times = 0 }, @{ version = '10.0.0' ; times = 0 }) {
		Initialize-UtInstall
		if ($version) { Set-UtText (Join-Path $script:utRoot 'VERSION') "$version`n" } else { Remove-Item -LiteralPath (Join-Path $script:utRoot 'VERSION') }
		Invoke-UtUpdater | Out-Null
		Should -Invoke Read-Host -Times $times -Exactly
		Get-UtText 'VERSION' | Should -Be '4.0.0'
	}
	It '廃止した専用のウィンドウのGUIのファイルを、ブラウザー版GUIが配置されていれば<result>こと' -ForEach @(@{ hasWeb = $true ; result = '削除する' }, @{ hasWeb = $false ; result = '(配置されていないので)残す' }) {
		Initialize-UtInstall
		$removed = 'win/Setting.cmd', 'win/Setting_Legacy.cmd', 'win/TVerRec_Legacy.cmd', 'src/gui/gui_main.ps1', 'src/gui/gui_setting.ps1', 'src/gui/gui_label_functions.ps1', 'src/gui/gui_wpf_functions.ps1', 'resources/xaml/TVerRecMain.xaml', 'resources/xaml/TVerRecSetting.xaml', 'resources/b64/Icon.b64', 'resources/b64/Logo.b64', 'test/functions/gui_label_functions.Tests.ps1', 'test/functions/gui_main.Tests.ps1', 'test/functions/gui_setting.Tests.ps1'
		foreach ($file in $removed + 'win/mine.cmd') { Set-UtText (Join-Path $script:utRoot $file) 'old' }
		if ($hasWeb) { Set-UtText (Join-Path $script:utRoot 'src/gui/gui_web.ps1') 'new' }
		Invoke-UtUpdater | Out-Null
		foreach ($file in $removed) { Test-UtPath $file | Should -Be (!$hasWeb) -Because $file }
		foreach ($dir in 'resources/xaml', 'resources/b64') { Test-UtPath $dir | Should -Be (!$hasWeb) -Because $dir }
		Test-UtPath 'win/mine.cmd' | Should -BeTrue
	}
	It '3.4.9で使っていて、4.0.0でなくなったファイルを削除し、test/toolsにほかのファイルがなければフォルダも削除すること' {
		Initialize-UtInstall
		$removed = '.github/workflows/push-to-dh-beta.yml', '.github/workflows/push-to-dh-dev.yml', 'test/functions/common_functions.Test.ps1', 'test/functions/initialize.Test.ps1', 'test/functions/tver_functions.Test.ps1', 'test/functions/tverrec_functions.Test.ps1', 'test/tools/check_tags.ps1', 'win/debug_console.cmd', 'unix/debug_console.sh'
		foreach ($file in $removed + 'test/functions/mine.Tests.ps1') { Set-UtText (Join-Path $script:utRoot $file) 'old' }
		Invoke-UtUpdater | Out-Null
		foreach ($file in $removed + 'test/tools') { Test-UtPath $file | Should -BeFalse -Because $file }
		Test-UtPath 'test/functions/mine.Tests.ps1' | Should -BeTrue
	}
	It 'test/toolsにほかのファイルがあれば、フォルダを残すこと' {
		Initialize-UtInstall
		foreach ($file in 'test/tools/check_tags.ps1', 'test/tools/mine.ps1') { Set-UtText (Join-Path $script:utRoot $file) 'old' }
		Invoke-UtUpdater | Out-Null
		Test-UtPath 'test/tools/check_tags.ps1' | Should -BeFalse
		Get-UtText 'test/tools/mine.ps1' | Should -Be 'old'
	}
	It 'cuiフォルダに移した起動ファイルと、名前を変えた起動ファイルは、元のものを削除し、新しいものを最後に案内すること' {
		Initialize-UtInstall
		$names = 'start_tverrec', 'stop_tverrec', 'a.download_bulk', 'b.delete_trash', 'c.validate_video', 'd.move_video', 'x.generate_list', 'y.download_list', 'z.download_single'
		$old = @(foreach ($name in $names) { "win/$name.cmd" ; "unix/$name.sh" })
		foreach ($file in $old + 'win/Setting.cmd', 'win/mine.cmd') { Set-UtText (Join-Path $script:utRoot $file) 'old' }
		# 配布物の代わりに、新しい場所のファイルを先に置いておく
		foreach ($file in $old) { Set-UtText (Join-Path $script:utRoot ($file -replace '/', '/cui/')) 'new' }
		Set-UtText (Join-Path $script:utRoot 'src/gui/gui_web.ps1') 'new'
		$out = @(Invoke-UtUpdater)
		foreach ($file in $old) {
			Test-UtPath $file | Should -BeFalse -Because $file
			Get-UtText ($file -replace '/', '/cui/') | Should -Be 'new'
		}
		Test-UtPath 'win/Setting.cmd' | Should -BeFalse
		Test-UtPath 'win/mine.cmd' | Should -BeTrue
		$current = if ($IsWindows) { 'win/{0}.cmd → win/cui/{0}.cmd' } else { 'unix/{0}.sh → unix/cui/{0}.sh' }
		$expected = @($names.ForEach({ $current -f $_ })) + @(if ($IsWindows) { 'win/Setting.cmd → win/TVerRec.cmd' })
		@($out.Where({ $_ -match '→ (win|unix)/' })).Trim() | Should -Be $expected
		$notice = $out.IndexOf(@($out.Where({ $_ -match '起動ファイルの場所か名前が変わりました' }))[0])
		$notice | Should -BeGreaterThan $out.IndexOf(@($out.Where({ $_ -match '過去のバージョンで使用していたファイル' }))[0])
		# 2回目の更新では、案内しない
		@(Invoke-UtUpdater).Where({ $_ -match '起動ファイルの場所か名前が変わりました' }).Count | Should -Be 0
	}
	It '配置した版にcuiフォルダがなければ、元の場所の起動ファイルを残し、案内もしないこと' {
		Initialize-UtInstall
		foreach ($file in 'win/a.download_bulk.cmd', 'unix/a.download_bulk.sh') { Set-UtText (Join-Path $script:utRoot $file) 'old' }
		$out = @(Invoke-UtUpdater)
		foreach ($file in 'win/a.download_bulk.cmd', 'unix/a.download_bulk.sh') { Test-UtPath $file | Should -BeTrue -Because $file }
		$out.Where({ $_ -match '起動ファイルの場所か名前が変わりました' }).Count | Should -Be 0
	}
	It 'アップデータのテスト(update_tverrec.Tests.ps1)は、ほかのファイルと同じく置き換えること' {
		Initialize-UtInstall
		Set-UtText (Join-Path $script:utRoot 'test/functions/update_tverrec.Tests.ps1') 'old-test'
		Invoke-UtUpdater | Out-Null
		Get-UtText 'test/functions/update_tverrec.Tests.ps1' | Should -Be 'new-test'
	}
}
