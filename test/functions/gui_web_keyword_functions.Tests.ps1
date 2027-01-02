Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	. (Join-Path $script:repoRoot 'src/gui/gui_web_functions.ps1')
	. (Join-Path $script:repoRoot 'src/gui/gui_web_keyword_functions.ps1')
	. (Join-Path $script:repoRoot 'src/gui/gui_web_setting_functions.ps1')
	. (Join-Path $script:repoRoot 'src/gui/user_setting_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/tverrec_startup_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/tverrec_ignore_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/tverrec_destination_functions.ps1')
	$script:msg = (Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json).'ja-JP'
	# GUI本体(gui_web.ps1)が起動時に設定する値
	$script:webContainer = $false
	Write-Host ('　テスト対象の関数を読み込みました')

	function script:Set-TestKeywordFile {
		Param ([String]$Text)
		[System.IO.File]::WriteAllText($script:keywordFilePath, $Text)
	}
	function script:Get-TestKeywordFile { return [System.IO.File]::ReadAllText($script:keywordFilePath) }
	function script:Set-TestKeyword {
		Param ([Object[]]$Changes)
		return (Set-WebKeyword -Changes $Changes -Stamp (Get-WebKeyword).stamp)
	}
}

Describe 'ブラウザー版GUIのキーワード' {
	BeforeEach {
		$root = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $root | Out-Null
		$script:keywordFilePath = Join-Path $root 'keyword.conf'
		$script:keywordFileSamplePath = Join-Path $script:repoRoot 'resources/sample/keyword.sample.conf'
		$script:namedSaveDir = ''
	}

	Context 'ConvertFrom-WebKeywordLine' {
		It '「<Line>」を読み取れること' -ForEach @(
			@{ Line = 'tag/anime' ; Keyword = 'tag/anime' ; Name = '' ; Enabled = $true }
			@{ Line = "tag/anime`t`t#アニメ" ; Keyword = 'tag/anime' ; Name = 'アニメ' ; Enabled = $true }
			@{ Line = "#tag/vtr`t`t`t#VTR・ロケ番組" ; Keyword = 'tag/vtr' ; Name = 'VTR・ロケ番組' ; Enabled = $false }
			@{ Line = '# series/srabc #番組 #1' ; Keyword = 'series/srabc' ; Name = '番組 #1' ; Enabled = $false }
			@{ Line = 'https://tver.jp/series/srabc?p=0 #番組' ; Keyword = 'series/srabc' ; Name = '番組' ; Enabled = $true }
			@{ Line = 'https://tver.jp/lp/series/srabc' ; Keyword = 'series/srabc' ; Name = '' ; Enabled = $true }
			@{ Line = 'スペシャル' ; Keyword = 'スペシャル' ; Name = '' ; Enabled = $true }
			@{ Line = '刑事 genre:ドラマ -genre:報道 #刑事もの' ; Keyword = '刑事' ; Name = 'genre:ドラマ -genre:報道 刑事もの' ; Enabled = $true }
			@{ Line = "#tag/detective`tgenre:ドラマ" ; Keyword = 'tag/detective' ; Name = 'genre:ドラマ' ; Enabled = $false }
		) {
			$entry = ConvertFrom-WebKeywordLine -Line $Line
			$entry.Keyword | Should -BeExactly $Keyword
			$entry.Name | Should -BeExactly $Name
			$entry.Enabled | Should -Be $Enabled
			$entry.Destination | Should -BeExactly ''
		}

		It '保存先は、名前とは別に返すこと(<Line>)' -ForEach @(
			@{ Line = "tag/anime to:アニメ`t#好き to:x" ; Keyword = 'tag/anime' ; Name = '好き to:x' ; Destination = 'アニメ' }
			@{ Line = '#series/sr1 TO：家族用 genre:ドラマ #番組' ; Keyword = 'series/sr1' ; Name = 'genre:ドラマ 番組' ; Destination = '家族用' }
			@{ Line = '刑事 警部 to:ドラマ' ; Keyword = '刑事' ; Name = '' ; Destination = 'ドラマ' }
		) {
			$entry = ConvertFrom-WebKeywordLine -Line $Line
			$entry.Keyword | Should -BeExactly $Keyword
			$entry.Name | Should -BeExactly $Name
			$entry.Destination | Should -BeExactly $Destination
		}

		It '「<Line>」は、キーワードとして扱わないこと' -ForEach @(
			@{ Line = '' } ; @{ Line = '　 ' } ; @{ Line = '#' } ; @{ Line = '#スペシャル' } ; @{ Line = '#----------' }
			@{ Line = '#  TVerで番組ページを検索し、「series/srxxxxxxxx」を指定' } ; @{ Line = '#and/or の説明' }
		) { ConvertFrom-WebKeywordLine -Line $Line | Should -BeNullOrEmpty }
	}

	Context 'Get-WebMissingKeyword' {
		AfterEach { $script:keywordMissingFilePath = '' }
		It '有効なキーワードだけを、見つからない期間の長い順に返すこと' {
			$script:keywordMissingFilePath = Join-Path $TestDrive 'missing.csv'
			Set-Content -LiteralPath $script:keywordMissingFilePath -Encoding UTF8 -Value '"keyword","since"', '"series/a?p=0","2026-03-01"', '"series/b","2026-02-01"', '"series/off","2026-01-01"', '"series/unknown","2026-01-01"', '"series/c","broken"'
			Set-TestKeywordFile "https://tver.jp/series/a?p=0 #番組A`nseries/b`n#series/off`nseries/c`n"
			$missing = @((Get-WebKeyword).missing)
			$missing.keyword | Should -Be @('series/b', 'series/a')
			$missing[1].name | Should -BeExactly '番組A'
			$missing[1].since | Should -BeExactly '2026-03-01'
		}
		It '記録がなければ、空の一覧を返すこと' {
			Set-TestKeywordFile "series/b`n"
			@((Get-WebKeyword).missing).Count | Should -Be 0
		}
	}

	Context 'Get-WebKeyword' {
		It '見本から、ジャンルや放送局の選択肢を作ること。番組・タレントの例やマイページは選択肢にしないこと' {
			$groups = @(Get-WebKeywordChoice)
			$groups[0].title | Should -Be 'ジャンル'
			$groups.title | Should -Contain '放送局'
			$groups.title | Should -Contain 'ランキング'
			$groups.title | Should -Not -Contain '番組ID'
			$groups.title | Should -Not -Contain 'マイページ'
			$groups.title | Should -Not -Contain 'サイトマップ'
			$groups[0].items[1].keyword | Should -Be 'tag/anime'
			$groups[0].items[1].name | Should -Be 'アニメ'
			# 見本の行を、すべて拾えていること
			$expected = @([System.IO.File]::ReadAllLines($script:keywordFileSamplePath) -match '^#(?:tag|new|end|ranking)/').Count
			@($groups.items | ForEach-Object { $_ }).Count | Should -Be $expected
			@($groups.items | ForEach-Object { $_ }).name | Should -Not -Contain ''
		}

		It 'ファイルがまだ無ければ、すべて無効で、番組は空であること' {
			$data = Get-WebKeyword
			$data.stamp | Should -Be ''
			@($data.groups.items | ForEach-Object { $_ }).on | Should -Not -Contain $true
			$data.others.Count | Should -Be 0
		}

		It '見本をコピーしただけのファイルでも、番組の例を、登録した番組として出さないこと' {
			Copy-Item -LiteralPath $script:keywordFileSamplePath -Destination $script:keywordFilePath
			(Get-WebKeyword).others.Count | Should -Be 0
		}

		It '有効なジャンル、番組、フリーワードを返すこと。無効にした番組も返すこと' {
			Set-TestKeywordFile "tag/anime`n#tag/drama`nseries/sr1`t#番組1`n#series/sr2`t#番組2`nスペシャル`nmypage/fav`n#mypage/later`n"
			$data = Get-WebKeyword
			@($data.groups.items | ForEach-Object { $_ }).Where({ $_.on }).keyword | Should -Be 'tag/anime'
			$data.others.keyword | Should -Be @('series/sr1', 'series/sr2', 'スペシャル', 'mypage/fav')
			$data.others.on | Should -Be @($true, $false, $true, $true)
			$data.others[0].name | Should -Be '番組1'
		}

		It '選択肢の有効・無効が、ダウンロードするときの読み取り(Read-KeywordList)と一致すること' {
			. (Join-Path $script:repoRoot 'src/functions/tverrec_match_functions.ps1')
			Copy-Item -LiteralPath $script:keywordFileSamplePath -Destination $script:keywordFilePath
			Set-TestKeyword @(@{ keyword = 'tag/anime' ; on = $true }, @{ keyword = 'tag/tbs' ; on = $true }, @{ keyword = 'series/sr1' ; on = $true ; name = '番組1' }) | Should -Be 'saved'
			(Read-KeywordList) | Should -Be @("tag/anime`t`t#アニメ", "tag/tbs`t`t`t#TBS", "series/sr1`t#番組1")
		}
	}

	Context 'Set-WebKeyword' {
		It '変えた行だけを書き換え、ほかの行は、並び順もコメントも変えないこと' {
			Set-TestKeywordFile "# 自分のメモ`n#tag/anime`t#アニメ`n`ntag/drama #好き`n  tag/news`n#tag/anime`nスペシャル`n"
			Set-TestKeyword @(@{ keyword = 'tag/anime' ; on = $true }, @{ keyword = 'tag/drama' ; on = $false }, @{ keyword = 'tag/news' ; on = $false }) | Should -Be 'saved'
			Get-TestKeywordFile | Should -BeExactly "# 自分のメモ`ntag/anime`t#アニメ`n`n#tag/drama #好き`n#tag/news`n#tag/anime`nスペシャル`n"
		}

		It '先頭に空白がある「#」の行も、無効の行として扱い、有効に戻せること' {
			Set-TestKeywordFile " #tag/anime`t#アニメ`n # メモ`n"
			(Get-WebKeyword).others.Count | Should -Be 0
			Set-TestKeyword @(@{ keyword = 'tag/anime' ; on = $true }) | Should -Be 'saved'
			Get-TestKeywordFile | Should -BeExactly "tag/anime`t#アニメ`n # メモ`n"
		}

		It 'ファイルに無いキーワードは、最後に足すこと(最後に改行が無いときも、前の行とつながらないこと)' {
			Set-TestKeywordFile "tag/anime`nスペシャル"
			Set-TestKeyword @(@{ keyword = 'series/sr1' ; on = $true ; name = "番組`n1" }, @{ keyword = 'series/sr2' ; on = $true }) | Should -Be 'saved'
			Get-TestKeywordFile | Should -BeExactly "tag/anime`nスペシャル`nseries/sr1`t#番組 1`nseries/sr2"
		}

		It 'URLで書かれた行や、同じキーワードの行が複数あるときも、まとめて無効にできること' {
			Set-TestKeywordFile "https://tver.jp/series/sr1?p=0`nseries/sr1 #番組1`n"
			Set-TestKeyword @(@{ keyword = 'series/sr1' ; on = $false }) | Should -Be 'saved'
			Get-TestKeywordFile | Should -BeExactly "#https://tver.jp/series/sr1?p=0`n#series/sr1 #番組1`n"
		}

		It 'すでに同じ状態なら、内容を変えないこと。CRLFのファイルは、CRLFのまま保存すること' {
			Set-TestKeywordFile "tag/anime`r`n#tag/drama`r`n"
			Set-TestKeyword @(@{ keyword = 'tag/anime' ; on = $true }, @{ keyword = 'tag/drama' ; on = $false }) | Should -Be 'saved'
			Get-TestKeywordFile | Should -BeExactly "tag/anime`r`n#tag/drama`r`n"
		}

		It 'ファイルがまだ無ければ、見本をもとに作り、選んだものだけを有効にすること' {
			Set-TestKeyword @(@{ keyword = 'tag/anime' ; on = $true }) | Should -Be 'saved'
			Get-TestKeywordFile | Should -BeExactly ([System.IO.File]::ReadAllText($script:keywordFileSamplePath).Replace("#tag/anime`t", "tag/anime`t"))
		}

		It '別の行を書き込めてしまうものや、説明文になるものは、断ること(<Keyword>)' -ForEach @(
			@{ Keyword = '' } ; @{ Keyword = "series/sr1`ntag/drama" } ; @{ Keyword = 'series/sr1 #x' } ; @{ Keyword = '#tag/anime' } ; @{ Keyword = 'https://tver.jp/series/sr1' }
		) {
			Set-TestKeywordFile "tag/anime`n"
			Set-TestKeyword @(@{ keyword = $Keyword ; on = $true }) | Should -Be 'invalid'
			Get-TestKeywordFile | Should -BeExactly "tag/anime`n"
		}

		It '画面で開いたあとに、ファイルが書き換えられていたら、保存しないこと' {
			Set-TestKeywordFile "tag/anime`n"
			$stamp = (Get-WebKeyword).stamp
			(Get-Item -LiteralPath $script:keywordFilePath).LastWriteTimeUtc = [DateTime]::UtcNow.AddSeconds(5)
			Set-WebKeyword -Changes @(@{ keyword = 'tag/anime' ; on = $false }) -Stamp $stamp | Should -Be 'changed'
			Get-TestKeywordFile | Should -BeExactly "tag/anime`n"
		}
	}

	Context '保存先' {
		It '登録した保存先と、キーワードごとに選んだ保存先を返すこと' {
			$root = if ($IsWindows) { 'C:/' } else { '/' }
			$script:namedSaveDir = 'アニメ={0}save/anime;家族用={0}save/家族 用;壊れた行' -f $root
			Set-TestKeywordFile "tag/anime to:アニメ`t#アニメ`n#series/sr1 to:家族用`t#番組1`nmypage/favorite to:家族用`n"
			$data = Get-WebKeyword
			@($data.saveDirs.ForEach({ '{0}={1}' -f $_.name, $_.path })) | Should -Be @("アニメ=${root}save/anime", "家族用=${root}save/家族 用")
			@($data.groups.items | ForEach-Object { $_ }).Where({ $_.keyword -eq 'tag/anime' }).to | Should -BeExactly 'アニメ'
			$data.others[0].to | Should -BeExactly '家族用'
			$data.favorite.to | Should -BeExactly '家族用'
		}

		It '保存先だけを書き換え、ジャンルの条件、コメント、無効の印は残すこと' {
			Set-TestKeywordFile "tag/anime`t`t#アニメ`n刑事 genre:ドラマ to:古い #好き`n#series/sr1 to:古い`t#番組1`ntag/news to:古い`n"
			Set-TestKeyword @(
				@{ keyword = 'tag/anime' ; on = $true ; to = 'アニメ' }, @{ keyword = '刑事' ; on = $true ; to = '新しい' }
				@{ keyword = 'series/sr1' ; on = $false ; to = '新しい' }, @{ keyword = 'tag/news' ; on = $true ; to = '' }
				@{ keyword = 'series/sr2' ; on = $true ; to = 'アニメ' ; name = '番組2' }
			) | Should -Be 'saved'
			Get-TestKeywordFile | Should -BeExactly "tag/anime to:アニメ`t`t#アニメ`n刑事 genre:ドラマ to:新しい #好き`n#series/sr1 to:新しい`t#番組1`ntag/news`nseries/sr2 to:アニメ`t#番組2`n"
		}

		It '保存先を送らなければ、書かれている保存先を変えないこと' {
			Set-TestKeywordFile "#tag/anime to:アニメ`t#アニメ`n"
			Set-TestKeyword @(@{ keyword = 'tag/anime' ; on = $true }) | Should -Be 'saved'
			Get-TestKeywordFile | Should -BeExactly "tag/anime to:アニメ`t#アニメ`n"
		}

		It '別の行や条件を書き込めてしまう保存先の名前は、断ること(<Name>)' -ForEach @(@{ Name = "a`nb" }, @{ Name = 'a b' }, @{ Name = 'a#b' }, @{ Name = 'a;b' }, @{ Name = 'a=b' }) {
			Set-TestKeywordFile "tag/anime`n"
			Set-TestKeyword @(@{ keyword = 'tag/anime' ; on = $true ; to = $Name }) | Should -Be 'invalid'
			Get-TestKeywordFile | Should -BeExactly "tag/anime`n"
		}
	}

	Context '保存先の登録' {
		BeforeEach {
			$script:confDir = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
			foreach ($folder in '', 'down', 'down/中', 'work', 'save $x', "it's") { New-Item -ItemType Directory -Path (Join-Path $script:confDir $folder) -Force | Out-Null }
			$script:webUserSettingFile = Join-Path $script:confDir 'user_setting.ps1'
			$script:downloadBaseDir = Join-Path $script:confDir 'down'
			$script:downloadWorkDir = Join-Path $script:confDir 'work'
			Set-Content -LiteralPath $script:webUserSettingFile -Value ('$script:downloadBaseDir = ''{0}''' -f $script:downloadBaseDir), '# メモ'
			Mock Update-WebSetting { . $script:webUserSettingFile }
			Mock Test-WebNamedSaveDirEditable { $true }
			Set-TestKeywordFile "tag/anime`n"
			$script:testBody = { Param ($SaveDirs, $Changes = @()) @{ stamp = (Get-WebKeyword).stamp ; changes = @($Changes) ; saveDirs = @($SaveDirs) } }
		}
		It '「$」や「''」を含むフォルダも、そのままの値で保存し、キーワードと一緒に書き込むこと' {
			$dirs = @(@{ name = ' アニメ ' ; path = Join-Path $script:confDir 'save $x' }, @{ name = '家族用' ; path = Join-Path $script:confDir "it's" }, @{ name = '中' ; path = Join-Path $script:confDir 'down/中' })
			$result = Save-WebKeyword -Body (& $script:testBody $dirs @(@{ keyword = 'tag/anime' ; on = $true ; to = 'アニメ' }))
			$result.error | Should -BeExactly ''
			@((Get-NamedSaveDir).ForEach({ '{0}={1}' -f $_.Name, $_.Path })) | Should -Be @("アニメ=$($dirs[0].path)", "家族用=$($dirs[1].path)", "中=$($dirs[2].path)")
			Get-Content -LiteralPath $script:webUserSettingFile | Should -Contain '# メモ'
			Get-TestKeywordFile | Should -BeExactly "tag/anime to:アニメ`n"
			# すべて消すと、設定の行もなくなること
			(Save-WebKeyword -Body (& $script:testBody @())).error | Should -BeExactly ''
			(Get-Content -LiteralPath $script:webUserSettingFile -Raw) | Should -Not -Match 'namedSaveDir'
		}
		It '使えない保存先(<Case>)があれば、キーワードも保存先も保存しないこと' -ForEach @(
			@{ Case = '名前なし' ; Name = '' ; Path = 'down/中' } ; @{ Case = '名前に空白' ; Name = 'a b' ; Path = 'down/中' } ; @{ Case = 'ダウンロード先' ; Name = 'a' ; Path = 'down' }
			@{ Case = '作業フォルダの中' ; Name = 'a' ; Path = 'work/x' } ; @{ Case = 'ないフォルダ' ; Name = 'a' ; Path = 'none' } ; @{ Case = '相対パス' ; Name = 'a' ; Path = '' } ; @{ Case = '区切り文字' ; Name = 'a' ; Path = 'x;y' }
		) {
			$before = Get-Content -LiteralPath $script:webUserSettingFile -Raw
			$result = Save-WebKeyword -Body (& $script:testBody @(@{ name = $Name ; path = if ($Path) { Join-Path $script:confDir $Path } else { 'x' } }) @(@{ keyword = 'tag/anime' ; on = $false }))
			$result.status | Should -Be 400
			$result.error | Should -Not -BeNullOrEmpty
			Get-Content -LiteralPath $script:webUserSettingFile -Raw | Should -BeExactly $before
			Get-TestKeywordFile | Should -BeExactly "tag/anime`n"
		}
		It '同じ名前が2つあれば、保存しないこと。接続していない登録済みのフォルダは、そのまま保存できること' {
			$path = Join-Path $script:confDir 'down/中'
			(Save-WebKeyword -Body (& $script:testBody @(@{ name = 'a' ; path = $path }, @{ name = 'A' ; path = $path }))).status | Should -Be 400
			$script:namedSaveDir = 'a={0}/なくなった' -f $script:confDir
			(Save-WebKeyword -Body (& $script:testBody @(@{ name = 'b' ; path = ('{0}/なくなった' -f $script:confDir) }))).error | Should -BeExactly ''
			(Get-NamedSaveDir).Name | Should -Be 'b'
		}
		It '画面から変えられないときは、保存しないこと' {
			Mock Test-WebNamedSaveDirEditable { $false }
			(Save-WebKeyword -Body (& $script:testBody @())).status | Should -Be 409
		}
	}

	Context '保存先を画面で変えられるか' {
		It '設定の書き方が<Case>なら、<Expected>' -ForEach @(
			@{ Case = '文字列' ; Value = 'a=/x' ; Line = 'a=/x' ; Override = $false ; Expected = $true } ; @{ Case = '未設定' ; Value = '' ; Line = '' ; Override = $false ; Expected = $true }
			@{ Case = '「$」を含む文字列' ; Value = 'a=/$x' ; Line = 'a=/$x' ; Override = $false ; Expected = $true } ; @{ Case = '式' ; Value = 'a=/x' ; Line = 'if ($IsWindows) { ''b=/y'' } else { ''a=/x'' }' ; Override = $false ; Expected = $false }
			@{ Case = '後ろの行にもある' ; Value = 'a=/x' ; Line = 'a=/x' ; Override = $true ; Expected = $false }
		) {
			$script:namedSaveDir = $Value
			$schema = @{ items = @(@{ name = 'namedSaveDir' ; value = $Line }) ; overrides = @(if ($Override) { @{ name = 'namedSaveDir' } }) }
			Test-WebNamedSaveDirEditable -Schema $schema | Should -Be $Expected
		}
	}

	Context 'Get-WebKeywordCount' {
		BeforeEach {
			$script:webKeywordCount = @{ Job = $null ; Rule = @{} ; Shared = [Hashtable]::Synchronized(@{ Queue = @() ; AskedAt = [DateTime]::MinValue ; Found = [Hashtable]::Synchronized(@{}) ; IsBlocked = $false }) }
			$script:scriptRoot = $TestDrive
			$script:downloadBaseDir = 'a' ; $script:downloadWorkDir = 'b'
			Mock Start-ThreadJob { [PSCustomObject]@{ State = 'Running' } }
			Mock Remove-Job {} -RemoveParameterType 'Job'
		}
		AfterEach { Remove-Variable -Name 'downloadBaseDir', 'downloadWorkDir' -Scope Script }

		It '分かっている数だけを返し、残りを、渡した順に調べること' {
			$script:webKeywordCount.Shared.Found['tag/a'] = @{ Count = 0 ; At = [DateTime]::UtcNow }
			$result = Get-WebKeywordCount -Keyword 'series/b', 'tag/a', 'series/c' -Start
			$result.counts.Count | Should -Be 1
			$result.counts['tag/a'] | Should -Be 0
			$result.stopped | Should -BeFalse
			$script:webKeywordCount.Shared.Queue | Should -Be @('series/b', 'series/c')
			Get-WebKeywordCount -Keyword 'series/c' | Out-Null
			Should -Invoke Start-ThreadJob -Times 1 -Exactly
		}

		It '空白の後の語とジャンルの条件は、ファイルの行から補って調べること' {
			Set-TestKeywordFile "https://tver.jp/series/a?p=0`tgenre:ドラマ -genre:報道`t#genre:アニメ`n#series/a #無効`nKing & Prince #歌`n"
			Get-WebKeywordCount -Keyword 'series/a', 'King' -Start | Out-Null
			$script:webKeywordCount.Shared.Queue | Should -Be @('series/a genre:ドラマ -genre:報道', 'King & Prince')
			$script:webKeywordCount.Shared.Found['King & Prince'] = @{ Count = 7 ; At = [DateTime]::UtcNow }
			(Get-WebKeywordCount -Keyword 'King').counts['King'] | Should -Be 7
		}

		It '画面を開いたときだけ、失敗したものと、古くなったものを調べ直すこと' {
			$script:webKeywordCount.Shared.Found['tag/a'] = @{ Count = -1 ; At = [DateTime]::UtcNow }
			$script:webKeywordCount.Shared.Found['tag/b'] = @{ Count = 5 ; At = [DateTime]::UtcNow.AddMinutes(-31) }
			$script:webKeywordCount.Shared.IsBlocked = $true
			$result = Get-WebKeywordCount -Keyword 'tag/a', 'tag/b', 'tag/c'
			$result.stopped | Should -BeTrue
			$result.counts['tag/a'] | Should -Be -1
			Should -Invoke Start-ThreadJob -Times 0 -Exactly
			$result = Get-WebKeywordCount -Keyword 'tag/a', 'tag/b', 'tag/c' -Start
			$result.stopped | Should -BeFalse
			$result.counts.Count | Should -Be 0
			Should -Invoke Start-ThreadJob -Times 1 -Exactly
		}

		It '調べる処理がエラーで終わったら、画面を開き直すまで、くり返さないこと' {
			$script:webKeywordCount.Job = [PSCustomObject]@{ State = 'Failed' }
			(Get-WebKeywordCount -Keyword 'tag/a').stopped | Should -BeTrue
			Should -Invoke Start-ThreadJob -Times 0 -Exactly
			(Get-WebKeywordCount -Keyword 'tag/a' -Start).stopped | Should -BeFalse
			Should -Invoke Start-ThreadJob -Times 1 -Exactly
		}

		It '問い合わせがしばらくなくて終わっていたら、もう一度始めること' {
			$script:webKeywordCount.Job = [PSCustomObject]@{ State = 'Completed' }
			(Get-WebKeywordCount -Keyword 'tag/a').stopped | Should -BeFalse
			Should -Invoke Start-ThreadJob -Times 1 -Exactly
		}

		It '最初の設定がまだなら、調べないこと' {
			$script:downloadBaseDir = ''
			(Get-WebKeywordCount -Keyword 'tag/a' -Start).stopped | Should -BeTrue
			Should -Invoke Start-ThreadJob -Times 0 -Exactly
		}
	}

	Context 'Find-WebKeyword' {
		BeforeAll {
			. (Join-Path $script:repoRoot 'src/functions/tver_format_functions.ps1')
			$script:commonHttpHeader = @{}
		}

		It '番組・タレントのURLは、キーワードと名前にすること(<Url>)' -ForEach @(
			@{ Url = 'https://tver.jp/series/sr1' ; Keyword = 'series/sr1' ; Name = '番組1' }
			@{ Url = ' https://tver.jp/lp/series/sr1?p=0 ' ; Keyword = 'series/sr1' ; Name = '番組1' }
			@{ Url = 'https://tver.jp/talents/t0128fe#x' ; Keyword = 'talents/t0128fe' ; Name = 'タレント1' }
		) {
			Mock Invoke-RestMethod { [PSCustomObject]@{ title = '番組1' } } -ParameterFilter { $Uri -eq 'https://statics.tver.jp/content/series/sr1.json' }
			Mock Invoke-RestMethod { [PSCustomObject]@{ name = 'タレント1' } } -ParameterFilter { $Uri -eq 'https://statics.tver.jp/content/talent/t0128fe.json' }
			$result = Find-WebKeyword -Url $Url
			$result.error | Should -Be ''
			$result.keyword | Should -BeExactly $Keyword
			$result.name | Should -BeExactly $Name
		}

		It '番組・タレントの名前を取得できなくても、キーワードは返すこと' {
			Mock Invoke-RestMethod { throw '404' }
			$result = Find-WebKeyword -Url 'https://tver.jp/series/sr1'
			$result.error | Should -Be ''
			$result.keyword | Should -BeExactly 'series/sr1'
			$result.name | Should -Be ''
		}

		It 'エピソードのURLは、その番組のキーワードと名前にすること' {
			Mock Invoke-RestMethod { [PSCustomObject]@{ episode = [PSCustomObject]@{ id = 'ep1' } ; series = [PSCustomObject]@{ id = 'sr9' ; title = "番組`n9" } } } -ParameterFilter { $Uri -eq 'https://contents-api.tver.jp/contents/api/v2/episodes/ep1' }
			$result = Find-WebKeyword -Url 'https://tver.jp/episodes/ep1?play=feature'
			$result.error | Should -Be ''
			$result.keyword | Should -BeExactly 'series/sr9'
			$result.name | Should -BeExactly '番組 9'
		}

		It '問い合わせに失敗したとき(通信エラー、番組の情報が無い)は、キーワードを返さないこと' {
			Mock Invoke-RestMethod { throw '404' }
			(Find-WebKeyword -Url 'https://tver.jp/episodes/ep1').error | Should -Be 'failed'
			Mock Invoke-RestMethod { [PSCustomObject]@{ episode = $null } }
			$result = Find-WebKeyword -Url 'https://tver.jp/episodes/ep1'
			$result.error | Should -Be 'failed'
			$result.keyword | Should -Be ''
		}

		It '対応していないURLは断ること(<Url>)' -ForEach @(
			@{ Url = '' } ; @{ Url = 'series/sr1' } ; @{ Url = 'https://tver.jp/' } ; @{ Url = 'https://example.com/series/sr1' } ; @{ Url = 'https://tver.jp/series/sr1 https://tver.jp/series/sr2' } ; @{ Url = "https://tver.jp/series/sr1`ntag/drama" }
		) { (Find-WebKeyword -Url $Url).error | Should -Be 'invalid' }
	}

	Context 'お気に入り' {
		It 'お気に入りは、番組の一覧ではなく、専用の項目で返すこと' {
			(Get-WebKeyword).favorite.on | Should -BeFalse
			Set-TestKeywordFile "mypage/favorite`t#お気に入り`nseries/sr1`t#番組1`n"
			$data = Get-WebKeyword
			$data.favorite.keyword | Should -Be 'mypage/favorite'
			$data.favorite.on | Should -BeTrue
			$data.others.keyword | Should -Be @('series/sr1')
			Set-TestKeyword @(@{ keyword = 'mypage/favorite' ; on = $false }) | Should -Be 'saved'
			(Get-WebKeyword).favorite.on | Should -BeFalse
		}

		It '認証情報があるときだけ、連携済みとすること(<Sid>/<Uid>/<Token>)' -ForEach @(
			@{ Sid = '' ; Uid = '' ; Token = '' ; Expected = $false }
			@{ Sid = 'a' ; Uid = '' ; Token = '' ; Expected = $true }
			@{ Sid = '' ; Uid = 'b' ; Token = '' ; Expected = $false }
			@{ Sid = '' ; Uid = 'b' ; Token = 'c' ; Expected = $true }
		) {
			$script:myMemberSID = $Sid ; $script:myPlatformUID = $Uid ; $script:myPlatformToken = $Token
			try { (Get-WebKeyword).connected | Should -Be $Expected }
			finally { Remove-Variable -Name 'myMemberSID', 'myPlatformUID', 'myPlatformToken' -Scope Script }
		}
	}

	Context 'Search-WebKeyword' {
		BeforeAll {
			. (Join-Path $script:repoRoot 'src/functions/tver_format_functions.ps1')
			function script:Get-Token { throw 'モックされていない' }
			function script:New-TestEpisode {
				Param ([String]$Id, [String]$Title, [Boolean]$Default = $false)
				return [PSCustomObject]@{ type = 'episode' ; content = [PSCustomObject]@{ id = 'ep' ; seriesID = $Id ; seriesTitle = $Title ; broadcasterName = 'テレビ局' ; isChannelDefaultSeries = $Default } }
			}
			$script:commonHttpHeader = @{}
		}
		BeforeEach {
			$script:platformUID = '' ; $script:platformToken = ''
			Mock Get-Token { $script:platformUID = 'uid' ; $script:platformToken = 'token' }
		}

		It 'エピソードを番組ごとにまとめ、名前に語を含む番組を先に並べること' {
			$script:episodes = @((New-TestEpisode 'sr1' '別の番組'), (New-TestEpisode 'sr2' '水曜日の　ＡＢＣ'), (New-TestEpisode 'sr2' '水曜日の　ＡＢＣ'), (New-TestEpisode 'sr3' ''), (New-TestEpisode 'sr4' '局の水曜日のabc' $true))
			Mock Invoke-RestMethod { [PSCustomObject]@{ result = [PSCustomObject]@{ contents = $script:episodes } } }
			$result = Search-WebKeyword -Text ' 水曜日のabc '
			$result.error | Should -Be ''
			$result.items.keyword | Should -Be @('series/sr2', 'series/sr1')
			$result.items[0].name | Should -BeExactly '水曜日の ＡＢＣ'
			$result.items[0].note | Should -Be 'テレビ局'
			$result.more | Should -BeFalse
			Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri.AbsoluteUri -like ('*callKeywordSearch*platform_uid=uid&platform_token=token&keyword={0}' -f [Uri]::EscapeDataString('水曜日のabc')) }
		}

		It '見つからなければ、エラーにせず、空の一覧を返すこと' {
			Mock Invoke-RestMethod { [PSCustomObject]@{ result = [PSCustomObject]@{ contents = @() } } }
			$result = Search-WebKeyword -Text 'x'
			$result.error | Should -Be ''
			@($result.items).Count | Should -Be 0
		}

		It '候補が多いときは、上限までにして、続きがあると伝えること' {
			$script:episodes = @(1..31 | ForEach-Object { New-TestEpisode ('sr{0}' -f $_) ('番組{0}' -f $_) })
			Mock Invoke-RestMethod { [PSCustomObject]@{ result = [PSCustomObject]@{ contents = $script:episodes } } }
			$result = Search-WebKeyword -Text '番組'
			@($result.items).Count | Should -Be 30
			$result.more | Should -BeTrue
		}

		It 'トークンは使い回し、失敗したら1回だけ取り直すこと' {
			$script:platformUID = 'old' ; $script:platformToken = 'old'
			Mock Invoke-RestMethod { throw '401' } -ParameterFilter { $Uri -like '*platform_token=old*' }
			Mock Invoke-RestMethod { [PSCustomObject]@{ result = [PSCustomObject]@{ contents = @() } } } -ParameterFilter { $Uri -like '*platform_token=token*' }
			(Search-WebKeyword -Text 'x').error | Should -Be ''
			(Search-WebKeyword -Text 'x').error | Should -Be ''
			Should -Invoke Get-Token -Times 1 -Exactly
			Mock Invoke-RestMethod { throw '500' } -ParameterFilter { $Uri -like '*callKeywordSearch*' }
			(Search-WebKeyword -Text 'x').error | Should -Be 'failed'
		}
	}
}
