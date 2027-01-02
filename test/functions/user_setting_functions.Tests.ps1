Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$targetFile = Join-Path $script:repoRoot 'src/gui/user_setting_functions.ps1'
	Write-Host ('　テスト対象: {0}' -f $targetFile)
	$script:msg = (Get-Content -Path (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json).'ja-JP'
	. $targetFile
	Write-Host ('　テスト対象の読み込みを行いました')
}

#----------------------------------------------------------------------
# 設定画面で扱う項目の一覧
#----------------------------------------------------------------------
Describe 'Get-UserSettingAttribute' {
	It '重複がないこと' {
		$attributes = @(Get-UserSettingAttribute)
		$attributes.Count | Should -BeGreaterThan 50
		@($attributes | Select-Object -Unique).Count | Should -Be $attributes.Count
	}
}

#----------------------------------------------------------------------
# 設定項目の表示用文字列への変換
#----------------------------------------------------------------------
Describe 'ConvertTo-SettingDisplayText' {
	It '文字列の値は、前後の空白と単一引用符を除いて返すこと' {
		ConvertTo-SettingDisplayText -Attribute '$script:downloadBaseDir' -Content @('$script:downloadBaseDir = ''D:\Videos''  ') | Should -Be 'D:\Videos'
	}
	It '数値は、そのまま返すこと' {
		ConvertTo-SettingDisplayText -Attribute '$script:loopIntervalMin' -Content @('$script:loopIntervalMin = 60') | Should -Be '60'
	}
	It '$trueと$falseは、「する」「しない」の表示にすること' {
		ConvertTo-SettingDisplayText -Attribute '$script:detailedProgress' -Content @('$script:detailedProgress = $true') | Should -Be $script:msg.SettingTrue
		ConvertTo-SettingDisplayText -Attribute '$script:detailedProgress' -Content @('$script:detailedProgress = $false') | Should -Be $script:msg.SettingFalse
	}
	It '項目の行がなければ、「デフォルト値」を返すこと' {
		ConvertTo-SettingDisplayText -Attribute '$script:loopIntervalMin' -Content @('$script:other = 1') | Should -Be $script:msg.SettingDefault
	}
	It '既定値を持たない項目は、行がなければ「未設定」を返すこと' {
		foreach ($name in 'downloadBaseDir', 'downloadWorkDir', 'saveBaseDir', 'myPlatformUID', 'myPlatformToken', 'myMemberSID', 'proxyUrl') {
			ConvertTo-SettingDisplayText -Attribute ('$script:{0}' -f $name) -Content @('$script:other = 1') | Should -Be $script:msg.SettingUndefined
		}
	}
	It '内容が空($null・空の配列)でも、例外にならず「デフォルト値」を返すこと' {
		ConvertTo-SettingDisplayText -Attribute '$script:loopIntervalMin' -Content $null | Should -Be $script:msg.SettingDefault
		ConvertTo-SettingDisplayText -Attribute '$script:loopIntervalMin' -Content @() | Should -Be $script:msg.SettingDefault
	}
	It 'コメントアウトされた行は、無視すること' {
		ConvertTo-SettingDisplayText -Attribute '$script:loopIntervalMin' -Content @('#$script:loopIntervalMin = 5') | Should -Be $script:msg.SettingDefault
	}
	It '言語は、ja-JPを「日本語」、en-USを「English」、それ以外を「デフォルト値」の表示にすること' {
		ConvertTo-SettingDisplayText -Attribute '$script:preferredLanguage' -Content @('$script:preferredLanguage = ''ja-JP''') | Should -Be '日本語'
		ConvertTo-SettingDisplayText -Attribute '$script:preferredLanguage' -Content @('$script:preferredLanguage = ''en-US''') | Should -Be 'English'
		ConvertTo-SettingDisplayText -Attribute '$script:preferredLanguage' -Content @('$script:preferredLanguage = ''fr-FR''') | Should -Be $script:msg.SettingDefault
	}
	It '等号のない行は、値の指定がないものとして扱うこと' {
		ConvertTo-SettingDisplayText -Attribute '$script:loopIntervalMin' -Content @('$script:loopIntervalMin') | Should -Be $script:msg.SettingDefault
	}
	It '値に等号が含まれていても、最初の等号で分けること' {
		ConvertTo-SettingDisplayText -Attribute '$script:ytdlOption' -Content @('$script:ytdlOption = ''--a=b''') | Should -Be '--a=b'
	}
	It '行末のコメントは、値に含めないこと' {
		# * 値に含めて表示すると、保存のときにコメントごと文字列として書き出され、値が変わる
		ConvertTo-SettingDisplayText -Attribute '$script:loopIntervalMin' -Content @('$script:loopIntervalMin = 60 # 1時間') | Should -Be '60'
		ConvertTo-SettingDisplayText -Attribute '$script:downloadBaseDir' -Content @('$script:downloadBaseDir = ''D:\TVer''	# 保存先') | Should -Be 'D:\TVer'
		ConvertTo-SettingDisplayText -Attribute '$script:detailedProgress' -Content @('$script:detailedProgress = $true # 詳細に表示') | Should -Be $script:msg.SettingTrue
		ConvertTo-SettingDisplayText -Attribute '$script:downloadWorkDir' -Content @('$script:downloadWorkDir = $env:TEMP # 作業用') | Should -Be '$env:TEMP'
		ConvertTo-SettingDisplayText -Attribute '$script:preferredLanguage' -Content @('$script:preferredLanguage = ''en-US'' # English') | Should -Be 'English'
	}
	It '値の中の#は、コメントとして扱わないこと' {
		ConvertTo-SettingDisplayText -Attribute '$script:ytdlOption' -Content @('$script:ytdlOption = ''--a #b''') | Should -Be '--a #b'
		ConvertTo-SettingDisplayText -Attribute '$script:proxyUrl' -Content @('$script:proxyUrl = ''http://user:pa#ss@10.0.0.1:8080''') | Should -Be 'http://user:pa#ss@10.0.0.1:8080'
	}
	It '二重引用符で囲まれた文字列(変数を展開しないもの)も、引用符を除いて返すこと' {
		# * 引用符ごと表示すると、保存のときに引用符も値の一部として書き出され、値が変わる
		ConvertTo-SettingDisplayText -Attribute '$script:downloadBaseDir' -Content @('$script:downloadBaseDir = "D:\TVer"') | Should -Be 'D:\TVer'
		ConvertTo-SettingDisplayText -Attribute '$script:ytdlOption' -Content @('$script:ytdlOption = "it''s"') | Should -Be "it's"
		ConvertTo-SettingDisplayText -Attribute '$script:preferredYoutubedl' -Content @('$script:preferredYoutubedl = "yt-dlp"  # 既定') | Should -Be 'yt-dlp'
	}
	It 'サポートをやめたytdl-patchedは、代わりに使うyt-dlpを返すこと(ほかの項目では、そのまま返すこと)' {
		ConvertTo-SettingDisplayText -Attribute '$script:preferredYoutubedl' -Content @('$script:preferredYoutubedl = ''ytdl-patched''') | Should -Be 'yt-dlp'
		ConvertTo-SettingDisplayText -Attribute '$script:ytdlOption' -Content @('$script:ytdlOption = ''ytdl-patched''') | Should -Be 'ytdl-patched'
	}
	It '変数を展開する二重引用符の文字列は、式として、引用符ごと返すこと' {
		ConvertTo-SettingDisplayText -Attribute '$script:downloadBaseDir' -Content @('$script:downloadBaseDir = "$HOME/TVer"') | Should -Be '"$HOME/TVer"'
	}
	It '引用符を除くと変数や式として保存されてしまう文字列は、引用符ごと返すこと' {
		# * 引用符を除いて表示すると、保存のときに変数や式として書き出され、値が変わる
		ConvertTo-SettingDisplayText -Attribute '$script:myPlatformToken' -Content @('$script:myPlatformToken = ''$abc''') | Should -Be '''$abc'''
		ConvertTo-SettingDisplayText -Attribute '$script:ytdlNonTVerFileName' -Content @('$script:ytdlNonTVerFileName = ''{a}''') | Should -Be '''{a}'''
		ConvertTo-SettingDisplayText -Attribute '$script:downloadWorkDir' -Content @('$script:downloadWorkDir = "{a}"') | Should -Be '"{a}"'
	}
	It '式として保存されない文字列は、$・{・}を含んでいても、引用符を除いて返すこと' {
		ConvertTo-SettingDisplayText -Attribute '$script:downloadBaseDir' -Content @('$script:downloadBaseDir = ''\\nas\video$\TVer''') | Should -Be '\\nas\video$\TVer'
		ConvertTo-SettingDisplayText -Attribute '$script:ytdlOption' -Content @('$script:ytdlOption = "--exec ''touch {}''"') | Should -Be "--exec 'touch {}'"
	}
	It 'PowerShellとして解釈できない行(以前の設定画面が引用符なしで書き出した行)は、等号より後ろをそのまま返すこと' {
		# * 設定画面で保存し直せば、文字列として書き出し直せるように、値を欠かさずに表示する
		ConvertTo-SettingDisplayText -Attribute '$script:ytdlOption' -Content @('$script:ytdlOption = --exec "touch {}"') | Should -Be '--exec "touch {}"'
		ConvertTo-SettingDisplayText -Attribute '$script:saveBaseDir' -Content @('$script:saveBaseDir = D:\TVer$;E:\TVer$') | Should -Be 'D:\TVer$;E:\TVer$'
		ConvertTo-SettingDisplayText -Attribute '$script:downloadBaseDir' -Content @('$script:downloadBaseDir = \\nas\video$\TVer') | Should -Be '\\nas\video$\TVer'
		ConvertTo-SettingDisplayText -Attribute '$script:myMemberSID' -Content @('$script:myMemberSID = 0123456789') | Should -Be '0123456789'
	}
	It '式やコマンドの呼び出しとして解釈できない値は、#より後ろもコメントとして扱わず、等号より後ろをそのまま返すこと' {
		# * 以前の設定画面が引用符なしで書き出した値。#より後ろを落とすと、保存し直したときに、入力した値の一部が失われる
		ConvertTo-SettingDisplayText -Attribute '$script:ytdlNonTVerFileName' -Content @('$script:ytdlNonTVerFileName = %(title)s {x} #1.%(ext)s') | Should -Be '%(title)s {x} #1.%(ext)s'
		ConvertTo-SettingDisplayText -Attribute '$script:downloadBaseDir' -Content @('$script:downloadBaseDir = \\nas\video$\TVer #1') | Should -Be '\\nas\video$\TVer #1'
	}
}

#----------------------------------------------------------------------
# 画面の入力からuser_setting.ps1の行への変換
#----------------------------------------------------------------------
Describe 'ConvertTo-UserSettingLine' {
	It '空・「デフォルト値」・「未設定」は、行を作らないこと' {
		ConvertTo-UserSettingLine -Attribute '$script:loopIntervalMin' -Text '' | Should -BeNullOrEmpty
		ConvertTo-UserSettingLine -Attribute '$script:loopIntervalMin' -Text $script:msg.SettingDefault | Should -BeNullOrEmpty
		ConvertTo-UserSettingLine -Attribute '$script:loopIntervalMin' -Text $script:msg.SettingUndefined | Should -BeNullOrEmpty
		ConvertTo-UserSettingLine -Attribute '$script:loopIntervalMin' -Text $null | Should -BeNullOrEmpty
	}
	It '「する」「しない」は、$true・$falseにすること' {
		ConvertTo-UserSettingLine -Attribute '$script:detailedProgress' -Text $script:msg.SettingTrue | Should -Be '$script:detailedProgress = $true'
		ConvertTo-UserSettingLine -Attribute '$script:detailedProgress' -Text $script:msg.SettingFalse | Should -Be '$script:detailedProgress = $false'
	}
	It '数値は、引用符なしで書き出すこと' {
		ConvertTo-UserSettingLine -Attribute '$script:loopIntervalMin' -Text '60' | Should -Be '$script:loopIntervalMin = 60'
	}
	It '$・{・}を含む値(変数や式)は、引用符なしで書き出すこと' {
		ConvertTo-UserSettingLine -Attribute '$script:downloadWorkDir' -Text '$env:TEMP' | Should -Be '$script:downloadWorkDir = $env:TEMP'
		ConvertTo-UserSettingLine -Attribute '$script:ytdlOption' -Text '{a}' | Should -Be '$script:ytdlOption = {a}'
	}
	It '式として書いた値($・{・}を含み、PowerShellの式やコマンドレットの呼び出しとして解釈できる値)は、引用符なしで書き出すこと' {
		$cases = @(
			@{ Attribute = '$script:downloadBaseDir' ; Text = '"$HOME/TVerRec"' ; Expected = '$script:downloadBaseDir = "$HOME/TVerRec"' }
			@{ Attribute = '$script:downloadBaseDir' ; Text = '(Join-Path $HOME ''TVerRec'')' ; Expected = '$script:downloadBaseDir = (Join-Path $HOME ''TVerRec'')' }
			@{ Attribute = '$script:downloadBaseDir' ; Text = 'Join-Path $HOME ''TVerRec''' ; Expected = '$script:downloadBaseDir = Join-Path $HOME ''TVerRec''' }
			@{ Attribute = '$script:downloadBaseDir' ; Text = 'if ($IsWindows) { ''D:\TVer'' } else { ''/mnt/tver'' }' ; Expected = '$script:downloadBaseDir = if ($IsWindows) { ''D:\TVer'' } else { ''/mnt/tver'' }' }
			@{ Attribute = '$script:saveBaseDir' ; Text = '$script:downloadBaseDir' ; Expected = '$script:saveBaseDir = $script:downloadBaseDir' }
		)
		foreach ($case in $cases) {
			ConvertTo-UserSettingLine -Attribute $case.Attribute -Text $case.Text | Should -Be $case.Expected -Because $case.Text
		}
	}
	It '$・{・}を含んでいても、式として解釈できない値(パス、URL、オプションなど)は、単一引用符で囲んで書き出すこと' {
		# * 引用符なしで書き出すと、user_setting.ps1の読み込みがエラーになり、TVerRecも設定画面も起動できなくなる
		$cases = @(
			@{ Attribute = '$script:downloadBaseDir' ; Text = '\\nas\video$\TVer' ; Expected = '$script:downloadBaseDir = ''\\nas\video$\TVer''' }
			@{ Attribute = '$script:downloadBaseDir' ; Text = 'D:\$RECYCLE.BIN\TVer' ; Expected = '$script:downloadBaseDir = ''D:\$RECYCLE.BIN\TVer''' }
			@{ Attribute = '$script:downloadBaseDir' ; Text = '$env:USERPROFILE\Videos' ; Expected = '$script:downloadBaseDir = ''$env:USERPROFILE\Videos''' }
			@{ Attribute = '$script:saveBaseDir' ; Text = '/Volumes/disk/{TVer}' ; Expected = '$script:saveBaseDir = ''/Volumes/disk/{TVer}''' }
			@{ Attribute = '$script:saveBaseDir' ; Text = 'D:\TVer$;E:\TVer$' ; Expected = '$script:saveBaseDir = ''D:\TVer$;E:\TVer$''' }
			@{ Attribute = '$script:saveBaseDir' ; Text = '{TVer1};{TVer2}' ; Expected = '$script:saveBaseDir = ''{TVer1};{TVer2}''' }
			@{ Attribute = '$script:proxyUrl' ; Text = 'http://user:pa$$word@10.0.0.1:8080' ; Expected = '$script:proxyUrl = ''http://user:pa$$word@10.0.0.1:8080''' }
			@{ Attribute = '$script:myPlatformToken' ; Text = 's:abc$def.ghi' ; Expected = '$script:myPlatformToken = ''s:abc$def.ghi''' }
			@{ Attribute = '$script:ytdlOption' ; Text = '--exec "touch {}"' ; Expected = '$script:ytdlOption = ''--exec "touch {}"''' }
			@{ Attribute = '$script:ytdlOption' ; Text = '--cookies $HOME/cookies.txt' ; Expected = '$script:ytdlOption = ''--cookies $HOME/cookies.txt''' }
			@{ Attribute = '$script:ytdlNonTVerFileName' ; Text = '%(title)s {x}.%(ext)s' ; Expected = '$script:ytdlNonTVerFileName = ''%(title)s {x}.%(ext)s''' }
			@{ Attribute = '$script:ytdlNonTVerFileName' ; Text = 'yt-dlp {x}' ; Expected = '$script:ytdlNonTVerFileName = ''yt-dlp {x}''' }
		)
		foreach ($case in $cases) {
			$line = ConvertTo-UserSettingLine -Attribute $case.Attribute -Text $case.Text
			$line | Should -Be $case.Expected -Because $case.Text
			# 書き出した行は、PowerShellとして読み込むと、入力したとおりの文字列になる
			& ([ScriptBlock]::Create($line.Split('=', 2)[1])) | Should -BeExactly $case.Text -Because $case.Text
		}
	}
	It 'それ以外の文字列は、単一引用符で囲んで書き出すこと' {
		ConvertTo-UserSettingLine -Attribute '$script:downloadBaseDir' -Text 'D:\Videos' | Should -Be '$script:downloadBaseDir = ''D:\Videos'''
	}
	It '数値の項目は、先頭に0がある値も、数値として引用符なしで書き出すこと' {
		ConvertTo-UserSettingLine -Attribute '$script:multithreadNum' -Text '05' | Should -Be '$script:multithreadNum = 05'
	}
	It 'system_setting.ps1で初期値が数値の設定項目は、すべて、数値として引用符なしで書き出すこと(数値の設定項目を追加したときの、対応もれの検出)' {
		$tokens = $null
		$parseErrors = $null
		$ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:repoRoot 'conf/system_setting.ps1'), [Ref]$tokens, [Ref]$parseErrors)
		$assignments = $ast.FindAll({ Param ($node) $node -is [System.Management.Automation.Language.AssignmentStatementAst] }, $false)
		$numericAttributes = @(foreach ($assignment in $assignments) {
				$right = $assignment.Right
				if (($right -is [System.Management.Automation.Language.CommandExpressionAst]) -and ($right.Expression -is [System.Management.Automation.Language.ConstantExpressionAst]) -and ($right.Expression.StaticType -in [Int32], [Int64], [Double], [Decimal])) { $assignment.Left.Extent.Text }
			})
		# 読み取りに失敗して0件のまま成功しないよう、代表の項目が含まれることを確かめる
		$numericAttributes | Should -Contain '$script:loopIntervalMin'
		foreach ($attribute in $numericAttributes) {
			ConvertTo-UserSettingLine -Attribute $attribute -Text '5' | Should -Be ('{0} = 5' -f $attribute) -Because $attribute
		}
	}
	It 'ディレクトリと、TVerのID・トークンの項目は、数字だけの値でも、文字列として単一引用符で囲んで書き出すこと' {
		# * 数値として書き出すと、先頭の0が失われる。ディレクトリは数値になると、起動時の確認(TrimEndなど)でエラーになる
		$cases = @(
			@{ Attribute = '$script:downloadBaseDir' ; Text = '007' ; Expected = '$script:downloadBaseDir = ''007''' }
			@{ Attribute = '$script:downloadWorkDir' ; Text = '2026' ; Expected = '$script:downloadWorkDir = ''2026''' }
			@{ Attribute = '$script:saveBaseDir' ; Text = '2026' ; Expected = '$script:saveBaseDir = ''2026''' }
			@{ Attribute = '$script:myPlatformUID' ; Text = '0123456789' ; Expected = '$script:myPlatformUID = ''0123456789''' }
			@{ Attribute = '$script:myPlatformToken' ; Text = '0123456789' ; Expected = '$script:myPlatformToken = ''0123456789''' }
			@{ Attribute = '$script:myMemberSID' ; Text = '0123456789' ; Expected = '$script:myMemberSID = ''0123456789''' }
		)
		foreach ($case in $cases) {
			ConvertTo-UserSettingLine -Attribute $case.Attribute -Text $case.Text | Should -Be $case.Expected -Because $case.Attribute
		}
	}
	It '言語は、「日本語」「English」からja-JP・en-USにし、それ以外は行を作らないこと' {
		ConvertTo-UserSettingLine -Attribute '$script:preferredLanguage' -Text '日本語' | Should -Be '$script:preferredLanguage = ''ja-JP'''
		ConvertTo-UserSettingLine -Attribute '$script:preferredLanguage' -Text 'English' | Should -Be '$script:preferredLanguage = ''en-US'''
		ConvertTo-UserSettingLine -Attribute '$script:preferredLanguage' -Text $script:msg.SettingDefault | Should -BeNullOrEmpty
	}
	It '値に含まれる単一引用符は、二重にエスケープして書き出し、PowerShellとして正しく解釈できること' {
		$line = ConvertTo-UserSettingLine -Attribute '$script:ytdlOption' -Text "it's"
		$line | Should -Be '$script:ytdlOption = ''it''''s'''
		$errors = $null
		[System.Management.Automation.Language.Parser]::ParseInput($line, [Ref]$null, [Ref]$errors) | Out-Null
		@($errors).Count | Should -Be 0
	}
	It '単一引用符を含む値は、書き出して読み込むと、元の値に戻ること(往復)' {
		foreach ($value in "it's", "'quoted'", "ends with '", "''", "a''b") {
			$line = ConvertTo-UserSettingLine -Attribute '$script:ytdlOption' -Text $value
			ConvertTo-SettingDisplayText -Attribute '$script:ytdlOption' -Content @($line) | Should -Be $value
		}
	}
	It '単一引用符として扱われるほかの文字(U+2018・U+2019・U+201A・U+201B)を含む値も、エスケープして書き出し、読み込むと元の値に戻ること' {
		# * PowerShellは、これらの文字も単一引用符として扱う。エスケープしないと、user_setting.ps1が読み込めなくなる
		foreach ($value in "John`u{2019}s Videos", "a`u{2018}b", "a`u{201A}b", "a`u{201B}b", "it's `u{2018}quoted`u{2019}") {
			$line = ConvertTo-UserSettingLine -Attribute '$script:downloadBaseDir' -Text $value
			$errors = $null
			[System.Management.Automation.Language.Parser]::ParseInput($line, [Ref]$null, [Ref]$errors) | Out-Null
			@($errors).Count | Should -Be 0 -Because $line
			& ([ScriptBlock]::Create($line.Split('=', 2)[1])) | Should -BeExactly $value
			ConvertTo-SettingDisplayText -Attribute '$script:downloadBaseDir' -Content @($line) | Should -BeExactly $value
		}
	}
	It '読み込んだ表示文字列をそのまま書き出すと、元の行に戻ること(往復)' {
		$lines = @(
			'$script:downloadBaseDir = ''D:\Videos''',
			'$script:loopIntervalMin = 60',
			'$script:detailedProgress = $true',
			'$script:disableValidation = $false',
			'$script:preferredLanguage = ''ja-JP'''
		)
		foreach ($line in $lines) {
			$attribute = $line.Split(' ')[0]
			$display = ConvertTo-SettingDisplayText -Attribute $attribute -Content $lines
			ConvertTo-UserSettingLine -Attribute $attribute -Text $display | Should -Be $line
		}
	}
	It '$・{・}を含む文字列や、数字だけの文字列の行も、読み込んでそのまま書き出すと、元の行に戻ること(設定画面で保存しても、手書きの行が壊れないこと)' {
		$lines = @(
			'$script:downloadBaseDir = ''\\nas\video$\TVer''',
			'$script:saveBaseDir = ''/Volumes/disk/{TVer}''',
			'$script:proxyUrl = ''http://user:pa$$word@10.0.0.1:8080''',
			'$script:ytdlOption = ''--exec "touch {}"''',
			'$script:myMemberSID = ''0123456789''',
			'$script:downloadWorkDir = $env:TEMP'
		)
		foreach ($line in $lines) {
			$attribute = $line.Split(' ')[0]
			$display = ConvertTo-SettingDisplayText -Attribute $attribute -Content $lines
			ConvertTo-UserSettingLine -Attribute $attribute -Text $display | Should -Be $line
		}
	}
	It '手書きの行(二重引用符、行末のコメント、変数や式に見える文字列)を、読み込んでそのまま書き出しても、同じ値になること' {
		# * 設定画面を開いて、何も変えずに保存したときに、手書きの設定の値が変わらないこと
		$lines = @(
			'$script:downloadBaseDir = "D:\TVer"',
			'$script:downloadWorkDir = "D:\Work Dir"	# 作業用',
			'$script:saveBaseDir = ''D:\Save'' # 保存先',
			'$script:loopIntervalMin = 60 # 1時間',
			'$script:myPlatformToken = ''$abc''',
			'$script:myPlatformUID = "0123456789"',
			'$script:ytdlNonTVerFileName = ''{a}''',
			'$script:ytdlOption = "--exec `"touch`" ''x''"',
			'$script:ytdlHttpHeader = ''''''quoted''''''',
			'$script:proxyUrl = "http://user:pa`$`$word@10.0.0.1:8080"'
		)
		foreach ($line in $lines) {
			$attribute = $line.Split(' ')[0]
			$display = ConvertTo-SettingDisplayText -Attribute $attribute -Content @($line)
			$saved = ConvertTo-UserSettingLine -Attribute $attribute -Text $display
			$expected = & ([ScriptBlock]::Create($line.Split('=', 2)[1]))
			$actual = & ([ScriptBlock]::Create($saved.Split('=', 2)[1]))
			$actual | Should -BeExactly $expected -Because $line
			$actual | Should -BeOfType $expected.GetType() -Because $line
		}
	}
	It 'Discussionsで案内した設定の行を、読み込んでそのまま書き出しても、同じ値になること' {
		$testDir = Split-Path -Parent $PSScriptRoot
		$system = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $testDir) 'conf/system_setting.ps1'))
		# 廃止した設定は、設定画面にないため除く
		$lines = @([IO.File]::ReadAllLines((Join-Path $testDir 'settings/discussions.txt')).Where({ $_.StartsWith('$script:') -and $system.Contains("`n{0} =" -f $_.Split(' ')[0]) }))
		$lines.Count | Should -BeGreaterThan 20
		foreach ($line in $lines) {
			$attribute = $line.Split(' ')[0]
			$display = ConvertTo-SettingDisplayText -Attribute $attribute -Content @($line)
			$saved = ConvertTo-UserSettingLine -Attribute $attribute -Text $display -ExistingContent @($line)
			$saved | Should -BeExactly $line.Split("`t")[0]
		}
	}
	It '既存の行の値が、$・{・}を含まない式のときは、画面の文字列が読み込んだときのままなら、既存の代入文をそのまま書き出すこと' {
		# * 文字列として書き出すと、式が実行されなくなり、値が変わる
		$lines = @(
			'$script:downloadBaseDir = [Environment]::GetFolderPath(''MyVideos'')',
			'$script:downloadWorkDir = Join-Path ([System.IO.Path]::GetTempPath()) ''TVerRec''',
			'$script:saveBaseDir = @(''D:\Save1'', ''E:\Save2'') -join '';''',
			'$script:rateLimit = 5 * 1024',
			'$script:rateLimit = 0.5',
			'$script:minDownloadWorkDirCapacity = 10GB / 1MB   # 10GB'
		)
		foreach ($line in $lines) {
			$attribute = $line.Split(' ')[0]
			$display = ConvertTo-SettingDisplayText -Attribute $attribute -Content @($line)
			$saved = ConvertTo-UserSettingLine -Attribute $attribute -Text $display -ExistingContent @($line)
			$saved | Should -Be ($line.Split('#')[0].TrimEnd()) -Because $line
		}
	}
	It '既存の行を指定しても、画面の文字列を変更していれば、入力した内容で書き出すこと' {
		$existing = @('$script:downloadBaseDir = [Environment]::GetFolderPath(''MyVideos'')', '$script:rateLimit = 5 * 1024')
		ConvertTo-UserSettingLine -Attribute '$script:downloadBaseDir' -Text 'D:\TVer' -ExistingContent $existing | Should -Be '$script:downloadBaseDir = ''D:\TVer'''
		ConvertTo-UserSettingLine -Attribute '$script:rateLimit' -Text '100' -ExistingContent $existing | Should -Be '$script:rateLimit = 100'
		# 既存の行がない項目
		ConvertTo-UserSettingLine -Attribute '$script:saveBaseDir' -Text 'E:\Save' -ExistingContent $existing | Should -Be '$script:saveBaseDir = ''E:\Save'''
		ConvertTo-UserSettingLine -Attribute '$script:saveBaseDir' -Text 'E:\Save' -ExistingContent $null | Should -Be '$script:saveBaseDir = ''E:\Save'''
	}
	It '既存の行を指定しても、文字列・数値・「する」「しない」の値は、指定しないときと同じ行を書き出すこと' {
		$cases = @(
			@{ Line = '$script:downloadBaseDir = "D:\TVer"' ; Expected = '$script:downloadBaseDir = ''D:\TVer''' }
			@{ Line = '$script:saveBaseDir = ''D:\Save'' # 保存先' ; Expected = '$script:saveBaseDir = ''D:\Save''' }
			@{ Line = '$script:loopIntervalMin = 60 # 1時間' ; Expected = '$script:loopIntervalMin = 60' }
			@{ Line = '$script:detailedProgress = $true # 詳細に表示' ; Expected = '$script:detailedProgress = $true' }
			@{ Line = '$script:downloadWorkDir = $env:TEMP # 作業用' ; Expected = '$script:downloadWorkDir = $env:TEMP' }
			@{ Line = '$script:preferredLanguage = ''en-US'' # English' ; Expected = '$script:preferredLanguage = ''en-US''' }
		)
		foreach ($case in $cases) {
			$attribute = $case.Line.Split(' ')[0]
			$display = ConvertTo-SettingDisplayText -Attribute $attribute -Content @($case.Line)
			ConvertTo-UserSettingLine -Attribute $attribute -Text $display -ExistingContent @($case.Line) | Should -Be $case.Expected -Because $case.Line
			ConvertTo-UserSettingLine -Attribute $attribute -Text $display | Should -Be $case.Expected -Because $case.Line
		}
	}
	It '既存の行の文字列を、引用符ごと入力し直したときは、入力した内容(引用符を含む文字列)で書き出すこと' {
		# * 画面には、引用符を除いた中身(--foo)が表示されている。引用符ごと入力した文字列は、画面で入力した内容として扱う
		$existing = @('$script:ytdlOption = ''--foo''')
		ConvertTo-UserSettingLine -Attribute '$script:ytdlOption' -Text "'--foo'" -ExistingContent $existing | Should -Be "`$script:ytdlOption = '''--foo'''"
	}
	It '既存の行を指定しても、以前の設定画面が引用符なしで書き出した行は、文字列に直して書き出すこと' {
		# * 設定画面で保存し直せば直る、という動作を保つ(既存の行をそのまま書き出すと、壊れた行が残り続ける)
		$cases = @(
			@{ Line = '$script:myMemberSID = 0123456789' ; Expected = '$script:myMemberSID = ''0123456789''' }
			@{ Line = '$script:downloadBaseDir = 2026' ; Expected = '$script:downloadBaseDir = ''2026''' }
			@{ Line = '$script:downloadBaseDir = \\nas\video$\TVer' ; Expected = '$script:downloadBaseDir = ''\\nas\video$\TVer''' }
			@{ Line = '$script:proxyUrl = http://user:pa$$word@10.0.0.1:8080' ; Expected = '$script:proxyUrl = ''http://user:pa$$word@10.0.0.1:8080''' }
			@{ Line = '$script:ytdlOption = --exec "touch {}"' ; Expected = '$script:ytdlOption = ''--exec "touch {}"''' }
			@{ Line = '$script:saveBaseDir = D:\TVer$;E:\TVer$' ; Expected = '$script:saveBaseDir = ''D:\TVer$;E:\TVer$''' }
			@{ Line = '$script:ytdlNonTVerFileName = %(title)s {x} #1.%(ext)s' ; Expected = '$script:ytdlNonTVerFileName = ''%(title)s {x} #1.%(ext)s''' }
			@{ Line = '$script:preferredYoutubedl = yt-dlp' ; Expected = '$script:preferredYoutubedl = ''yt-dlp''' }
		)
		foreach ($case in $cases) {
			$attribute = $case.Line.Split(' ')[0]
			$display = ConvertTo-SettingDisplayText -Attribute $attribute -Content @($case.Line)
			ConvertTo-UserSettingLine -Attribute $attribute -Text $display -ExistingContent @($case.Line) | Should -Be $case.Expected -Because $case.Line
		}
	}
}

#----------------------------------------------------------------------
# 自動生成の区間の差し替え
#----------------------------------------------------------------------
Describe 'Get-UserSettingOverride' {
	It '自動生成の区間より後ろの代入だけを、最後の行番号で返すこと' {
		$result = Get-UserSettingOverride -Content @(
			'$script:timeoutSec = 1'
			'##Start Setting Generated from GUI', '$script:loopIntervalMin = 3', '##End Setting Generated from GUI'
			'$script:loopIntervalMin = 7', '# $script:rateLimit = 5', 'if ($IsMacOS) {', '	$script:downloadBaseDir = ''/a''', '}', '[Int]$multithreadNum = 2', '$script:loopIntervalMin = 8'
		)
		($result.GetEnumerator() | Sort-Object Key | ForEach-Object { '{0}:{1}' -f $_.Key, $_.Value }) -join ',' | Should -Be 'downloadBaseDir:8,loopIntervalMin:11,multithreadNum:10'
	}
	It '終了マーカーがなければ、既存の行は保存しても後ろに残るので、すべてを対象にすること' {
		(Get-UserSettingOverride -Content @('$script:loopIntervalMin = 7'))['loopIntervalMin'] | Should -Be 1
	}
	It '空のファイルでは、何も返さないこと' {
		(Get-UserSettingOverride -Content $null).Count | Should -Be 0
		(Get-UserSettingOverride -Content @()).Count | Should -Be 0
	}
}

Describe 'Merge-UserSettingContent' {
	BeforeAll {
		$script:mscStart = '##Start Setting Generated from GUI'
		$script:mscEnd = '##End Setting Generated from GUI'
	}
	It '既存の内容がなければ、開始マーカー・新しい行・終了マーカーだけにすること' {
		@(Merge-UserSettingContent -ExistingContent @() -GeneratedLines @('a = 1', 'b = 2')) | Should -Be @($script:mscStart, 'a = 1', 'b = 2', $script:mscEnd)
		@(Merge-UserSettingContent -ExistingContent $null -GeneratedLines @('a = 1')) | Should -Be @($script:mscStart, 'a = 1', $script:mscEnd)
	}
	It '自動生成の区間だけを差し替え、前後のユーザーの行は残すこと' {
		$existing = @('# 手書きの設定', '$script:x = 1', $script:mscStart, 'old = 1', 'old = 2', $script:mscEnd, '# 後ろの手書き', '$script:y = 2')
		$result = @(Merge-UserSettingContent -ExistingContent $existing -GeneratedLines @('new = 1'))
		$result | Should -Be @('# 手書きの設定', '$script:x = 1', $script:mscStart, 'new = 1', $script:mscEnd, '# 後ろの手書き', '$script:y = 2')
	}
	It '自動生成の区間が先頭にあれば、前の行はなく、後ろの行だけを残すこと' {
		$existing = @($script:mscStart, 'old = 1', $script:mscEnd, '$script:y = 2')
		@(Merge-UserSettingContent -ExistingContent $existing -GeneratedLines @('new = 1')) | Should -Be @($script:mscStart, 'new = 1', $script:mscEnd, '$script:y = 2')
	}
	It '自動生成の区間が末尾にあれば、後ろの行はないこと' {
		$existing = @('$script:x = 1', $script:mscStart, 'old = 1', $script:mscEnd)
		@(Merge-UserSettingContent -ExistingContent $existing -GeneratedLines @('new = 1')) | Should -Be @('$script:x = 1', $script:mscStart, 'new = 1', $script:mscEnd)
	}
	It '同じ内容で差し替えを繰り返しても、結果が変わらないこと(冪等)' {
		$existing = @('$script:x = 1', $script:mscStart, 'old = 1', $script:mscEnd, '$script:y = 2')
		$once = @(Merge-UserSettingContent -ExistingContent $existing -GeneratedLines @('new = 1'))
		$twice = @(Merge-UserSettingContent -ExistingContent $once -GeneratedLines @('new = 1'))
		$twice | Should -Be $once
	}
	It 'マーカーのない既存の内容は、生成した区間の後ろに、全行を残すこと' {
		$existing = @('$script:x = 1', '$script:y = 2')
		@(Merge-UserSettingContent -ExistingContent $existing -GeneratedLines @('new = 1')) | Should -Be @($script:mscStart, 'new = 1', $script:mscEnd, '$script:x = 1', '$script:y = 2')
	}
	It '生成する行がなければ、マーカーだけの区間にすること' {
		@(Merge-UserSettingContent -ExistingContent @('$script:x = 1') -GeneratedLines @()) | Should -Be @($script:mscStart, $script:mscEnd, '$script:x = 1')
	}
}

#----------------------------------------------------------------------
# 動作停止スケジュールの書き出しと読み取り
#----------------------------------------------------------------------
Describe '動作停止スケジュール' {
	BeforeAll {
		$script:ssDays = @('Mon', 'Tue', 'Wed')
	}
	It 'ConvertTo-StopScheduleLine: 曜日の順に、時間を「, 」区切りで書き出すこと' {
		$lines = @(ConvertTo-StopScheduleLine -StopHours @{ Mon = @(1, 2, 23) ; Wed = @(5) } -Days $script:ssDays)
		$lines | Should -Be @('$script:stopSchedule = @{', "`t'Mon' = @(1, 2, 23)", "`t'Tue' = @()", "`t'Wed' = @(5)", '}')
	}
	It 'Get-StopScheduleFromSetting: 曜日ごとの時間を整数の配列として読み取ること' {
		$content = @('$script:x = 1', '$script:stopSchedule = @{', "`t'Mon' = @(1, 2, 23)", "`t'Tue' = @()", "`t'Wed' = @(5)", '}', '$script:y = 2')
		$result = Get-StopScheduleFromSetting -Content $content -Days $script:ssDays
		@($result['Mon']) | Should -Be @(1, 2, 23)
		$result.ContainsKey('Tue') | Should -BeFalse
		@($result['Wed']) | Should -Be @(5)
		$result['Mon'][0] | Should -BeOfType [Int]
	}
	It 'Get-StopScheduleFromSetting: 設定がなければ、空のハッシュテーブルを返すこと' {
		(Get-StopScheduleFromSetting -Content @('$script:x = 1') -Days $script:ssDays).Count | Should -Be 0
		(Get-StopScheduleFromSetting -Content $null -Days $script:ssDays).Count | Should -Be 0
	}
	It 'Get-StopScheduleFromSetting: 解釈できない値があっても、例外にならず、そこまでの分を返すこと' {
		$content = @('$script:stopSchedule = @{', "`t'Mon' = @(1, 2)", "`t'Tue' = @(x)", "`t'Wed' = @(5)", '}')
		{ Get-StopScheduleFromSetting -Content $content -Days $script:ssDays } | Should -Not -Throw
		@((Get-StopScheduleFromSetting -Content $content -Days $script:ssDays)['Mon']) | Should -Be @(1, 2)
	}
	It '書き出した行を読み取ると、元の時間に戻ること(往復)' {
		$hours = @{ Mon = @(0, 1, 2) ; Tue = @(23) }
		$lines = @(ConvertTo-StopScheduleLine -StopHours $hours -Days $script:ssDays)
		$back = Get-StopScheduleFromSetting -Content $lines -Days $script:ssDays
		@($back['Mon']) | Should -Be @(0, 1, 2)
		@($back['Tue']) | Should -Be @(23)
		$back.ContainsKey('Wed') | Should -BeFalse
	}
}
