Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	. (Join-Path $PSScriptRoot 'tverrec_functions.TestSetup.ps1')
}

AfterAll {
	if ($script:cleanupUserSetting) { Remove-Item -LiteralPath $script:userSettingPath -ErrorAction SilentlyContinue }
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
		It '放送日を「*」にした行は、Wildcardでは、どの放送日の番組にも一致し、Literalでは一致しない' {
			$target = '番組A 2023年03月01日(水)放送 Ep01 [字]第1話.mp4'
			Test-IgnoreMatch -Pattern '番組A 2023年*放送' -Target $target -Mode Wildcard | Should -BeTrue
			Test-IgnoreMatch -Pattern '番組A 2022年*放送' -Target $target -Mode Wildcard | Should -BeFalse
			Test-IgnoreMatch -Pattern '番組A 2023年*放送' -Target $target -Mode Literal | Should -BeFalse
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

Describe 'Get-NonMainEpisodeTag' {
	It '本編ではないかっこ書きを見つけること: <_>' -ForEach @(
		'【予告】第3話', '【本予告】新ドラマ', '【1話予告】', '【#5予告】続き', '第1話 （30秒メイン予告）', '(30秒予告A)', '【次回予告】', '＜60秒PR＞',
		'【ダイジェスト】第2話', '【解説放送版】第1話', '【手話通訳付き】ニュース', '【スマホ用】本編', '［番宣］今夜', '【スポット】'
	) {
		Get-NonMainEpisodeTag -Name 'シリーズ名', $_ | Should -Not -BeNullOrEmpty
	}
	It '本編を、対象外にしないこと: <_>' -ForEach @(
		'第3話 殺人予告', '予告犯', 'ダイジェスト', '【過去大会ダイジェスト】決勝', '【専門家解説】株価', '【解説】きょうのニュース', '【決算予告】企業',
		'【字幕】第1話', '（前編）', '手話のある暮らし', '【PRIDE】', '', $null
	) {
		Get-NonMainEpisodeTag -Name 'シリーズ名', $_ | Should -BeExactly ''
	}
	It 'シリーズ名のかっこ書きも見ること' {
		Get-NonMainEpisodeTag -Name '第1話', 'ドラマ【解説放送版】' | Should -BeExactly '【解説放送版】'
	}
	It '種類を指定したときは、その種類だけを見つけること' {
		Get-NonMainEpisodeTag -Name '【予告】第1話' -Kind 'trailer' | Should -BeExactly '【予告】'
		Get-NonMainEpisodeTag -Name '【予告】第1話' -Kind 'audiodesc', 'sign' | Should -BeExactly ''
		Get-NonMainEpisodeTag -Name '【解説放送版】第1話' -Kind 'audiodesc', 'sign' | Should -BeExactly '【解説放送版】'
		Get-NonMainEpisodeTag -Name '【予告】【手話付き】第1話' -Kind 'sign' | Should -BeExactly '【手話付き】'
	}
	It '種類を1つも指定しないときは、何も見つけないこと' {
		Get-NonMainEpisodeTag -Name '【予告】第1話' -Kind @() | Should -BeExactly ''
	}
}

Describe 'Get-NonMainEpisodeKindDefinition' {
	It '7種類を、決まった順に返すこと' {
		@((Get-NonMainEpisodeKindDefinition).Keys) | Should -Be @('trailer', 'pr', 'promo', 'digest', 'audiodesc', 'sign', 'mobile')
	}
	It '説明に載せる言葉は、その種類だけで見つかること: <_>' -ForEach @('trailer', 'pr', 'promo', 'digest', 'audiodesc', 'sign', 'mobile') {
		$kind = $_
		$definition = Get-NonMainEpisodeKindDefinition
		$words = @($definition[$kind].Words)
		$words.Count | Should -BeGreaterThan 0
		foreach ($word in $words) {
			Get-NonMainEpisodeTag -Name ('【{0}】第1話' -f $word) -Kind $kind | Should -BeExactly ('【{0}】' -f $word)
			Get-NonMainEpisodeTag -Name ('【{0}】第1話' -f $word) -Kind @($definition.Keys.Where({ $_ -ne $kind })) | Should -BeExactly '' -Because $word
		}
	}
	It '説明に載せる言葉は、設定ファイルの説明と、メッセージ(日本語・英語)にも、同じものが書かれていること' {
		$root = Convert-Path (Join-Path $PSScriptRoot '../..')
		$setting = Get-Content -LiteralPath (Join-Path $root 'conf/system_setting.ps1') -Raw -Encoding UTF8
		$messages = Get-Content -LiteralPath (Join-Path $root 'resources/lang/messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json
		$definition = Get-NonMainEpisodeKindDefinition
		foreach ($kind in $definition.Keys) {
			$words = @($definition[$kind].Words) -join '、'
			$setting | Should -Match ('(?m)^#.*\b{0}\b.*{1}' -f $kind, [Regex]::Escape($words))
			foreach ($lang in 'ja-JP', 'en-US') {
				[String]$messages.$lang.('NonMainKind_{0}' -f $kind) | Should -Not -BeNullOrEmpty
				[String]$messages.$lang.skipNonMainEpisodeText | Should -Match ([Regex]::Escape($words))
			}
		}
	}
}

Describe 'Get-NonMainEpisodeKind' {
	AfterEach { Remove-Variable -Name skipNonMainEpisode -Scope Script -ErrorAction Ignore }
	It '$trueなら、すべての種類を返すこと(以前の書き方)' {
		$script:skipNonMainEpisode = $true
		@(Get-NonMainEpisodeKind).Count | Should -Be 7
	}
	It '$false、空、設定なしなら、何も返さないこと' {
		foreach ($value in $false, '', $null) { $script:skipNonMainEpisode = $value ; @(Get-NonMainEpisodeKind).Count | Should -Be 0 }
		Remove-Variable -Name skipNonMainEpisode -Scope Script
		@(Get-NonMainEpisodeKind).Count | Should -Be 0
	}
	It '種類の名前を、カンマや空白で区切った文字や、配列から読み取ること' {
		$script:skipNonMainEpisode = 'trailer, PR promo'
		@(Get-NonMainEpisodeKind) | Should -Be @('trailer', 'pr', 'promo')
		$script:skipNonMainEpisode = @('sign', 'trailer', 'sign')
		@(Get-NonMainEpisodeKind) | Should -Be @('trailer', 'sign')
	}
	It '知らない名前は無視すること' {
		$script:skipNonMainEpisode = 'yes,audiodesc'
		@(Get-NonMainEpisodeKind) | Should -Be @('audiodesc')
	}
}
