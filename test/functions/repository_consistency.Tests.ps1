###################################################################################
#
#		ファイルどうしの整合のテスト
#
###################################################################################

# 機能を足したときに、合わせて直すのを忘れやすいところを確認する。
#   - テストの一覧(test/test_all.ps1)
#   - 公開した版の設定ファイル(test/settings)
#   - Dockerのイメージで、コンテナの外に残すファイル(resources/docker/Dockerfile)
#   - 日本語と英語のメッセージ(resources/lang/messages.json)
#   - 古いPowerShell 7(7.0〜7.2)では使えない書き方

BeforeAll {
	$script:rootDir = Convert-Path (Join-Path $PSScriptRoot '../..')
	$script:sourceFiles = @(Get-ChildItem -LiteralPath (Join-Path $script:rootDir 'src') -Recurse -File -Filter '*.ps1') + @(Get-Item (Join-Path $script:rootDir 'conf/system_setting.ps1'))
}

Describe 'テストの一覧' {
	It 'test_all.ps1に、すべてのテストのファイルが載っていること' {
		$listed = @([Regex]::Matches((Get-Content -LiteralPath (Join-Path $script:rootDir 'test/test_all.ps1') -Raw), 'test/functions/([\w.-]+\.Tests\.ps1)').ForEach({ $_.Groups[1].Value }))
		$files = @((Get-ChildItem -LiteralPath (Join-Path $script:rootDir 'test/functions') -File -Filter '*.Tests.ps1').Name)
		@($files.Where({ $_ -cnotin $listed })) | Should -BeNullOrEmpty
		@($listed.Where({ $_ -cnotin $files })) | Should -BeNullOrEmpty
	}
}

Describe '公開した版の設定ファイル' {
	It 'v4.0.1以降に公開したすべての版のsystem_setting.ps1が、test/settingsにあること' {
		# 廃止した設定の行が、利用者の設定ファイルに残っていても起動できるかを、setting_migration_functions.Tests.ps1で確かめるために使う
		$current = [Version](Get-Content -LiteralPath (Join-Path $script:rootDir 'VERSION') -TotalCount 1)
		$released = @([Regex]::Matches((Get-Content -LiteralPath (Join-Path $script:rootDir 'CHANGELOG.MD') -Raw), '(?m)^## \[(\d+\.\d+\.\d+)\]').ForEach({ [Version]$_.Groups[1].Value }).Where({ ($_ -ge [Version]'4.0.1') -and ($_ -lt $current) }))
		$released | Should -Not -BeNullOrEmpty
		foreach ($version in $released) {
			Join-Path $script:rootDir ('test/settings/{0}.txt' -f $version) | Should -Exist -Because ('v{0}のconf/system_setting.ps1を、コメントと空行を除いて保存する必要があるため(git show v{0}:conf/system_setting.ps1)' -f $version)
		}
	}
}

Describe 'Dockerのイメージ' {
	It 'dbフォルダに残すファイルを、すべてコンテナの外(container-data)に置き換えていること' {
		$initialize = Get-Content -LiteralPath (Join-Path $script:rootDir 'src/functions/initialize.ps1') -Raw
		$dockerfile = Get-Content -LiteralPath (Join-Path $script:rootDir 'resources/docker/Dockerfile') -Raw
		$names = @([Regex]::Matches($initialize, "(?m)^\`$script:\w+\s*=\s*Join-Path \`$script:dbDir '([^']+)'").ForEach({ $_.Groups[1].Value }))
		$names.Count | Should -BeGreaterThan 10
		@($names.Where({ !$dockerfile.Contains(("\`$script:dbDir '{0}'|\`$script:containerDir '{0}'" -f $_)) })) | Should -BeNullOrEmpty
	}
}

Describe '運営からのお知らせのファイル' {
	BeforeAll {
		. (Join-Path $script:rootDir 'src/functions/tverrec_startup_functions.ps1')
		. (Join-Path $script:rootDir 'src/functions/tverrec_notice_functions.ps1')
		$script:noticeText = Get-Content -LiteralPath (Join-Path $script:rootDir 'resources/notice/notice.json') -Raw
	}

	# * お知らせを書いたときに、書き間違いでTVerRecに表示されないことに、配信の前に気づけるようにする
	It 'resources/notice/notice.jsonが読めて、書いたお知らせが、1つも除かれないこと' {
		$data = ConvertFrom-Json -InputObject $script:noticeText -AsHashtable
		$data.Contains('notices') | Should -BeTrue
		$written = @($data['notices'])
		$read = @(ConvertFrom-TVerRecNoticeJson -Json $script:noticeText)
		$read.Count | Should -Be $written.Count
		@($read.ForEach({ $_.id }) | Sort-Object -Unique).Count | Should -Be $written.Count
	}

	It 'お知らせに、日本語と英語の題名があり、リンク、期間、対象の版とOSが、決めた形であること' {
		$written = @((ConvertFrom-Json -InputObject $script:noticeText -AsHashtable)['notices'])
		$read = @(ConvertFrom-TVerRecNoticeJson -Json $script:noticeText)
		for ($i = 0 ; $i -lt $read.Count ; $i++) {
			$read[$i].title.ja | Should -Not -BeNullOrEmpty
			$read[$i].title.en | Should -Not -BeNullOrEmpty
			if ($written[$i].Contains('level')) { $written[$i]['level'] | Should -BeIn @('critical', 'warning', 'info') }
			if ($written[$i].Contains('url')) { $read[$i].url | Should -Be $written[$i]['url'] }
			foreach ($name in 'from', 'until') { if ($read[$i][$name]) { $read[$i][$name] | Should -Match '\A\d{4}-\d{2}-\d{2}\z' } }
			foreach ($name in 'minVersion', 'maxVersion') { if ($read[$i][$name]) { $read[$i][$name] | Should -Match '\A\d+\.\d+\.\d+\z' } }
			foreach ($os in $read[$i].os) { $os | Should -BeIn @('windows', 'macos', 'linux', 'docker') }
		}
	}

	It '「_見本」のお知らせは、「notices」に写せばすべて読めて、写すまでは利用者に出ないこと' {
		$data = ConvertFrom-Json -InputObject $script:noticeText -AsHashtable
		$samples = @($data['_見本'])
		$samples.Count | Should -BeGreaterThan 0
		$read = @(ConvertFrom-TVerRecNoticeJson -Json (ConvertTo-Json -InputObject @{ notices = $samples } -Depth 6))
		$read.Count | Should -Be $samples.Count
		@(ConvertFrom-TVerRecNoticeJson -Json $script:noticeText).Where({ $_.id -cin $read.id }) | Should -BeNullOrEmpty
	}

	It '書き方の説明が、TVerRecの読む項目と重要度に、過不足なく合っていること' {
		$data = ConvertFrom-Json -InputObject $script:noticeText -AsHashtable
		$item = @(ConvertFrom-TVerRecNoticeJson -Json '{"notices":[{"id":"x","title":{"ja":"x"}}]}')[0]
		@($data['_項目の説明'].Keys | Sort-Object) | Should -Be @($item.Keys | Sort-Object)
		@($data['_levelの選び方'].Keys | Sort-Object) | Should -Be @($script:noticeLevels | Sort-Object)
	}
}

Describe 'メッセージ' {
	BeforeAll {
		$messages = Get-Content -LiteralPath (Join-Path $script:rootDir 'resources/lang/messages.json') -Raw | ConvertFrom-Json -AsHashtable
		# 区切りの見出し(値が「#」だけのもの)は、言語ごとに名前が違う
		$script:ja = $messages['ja-JP']
		$script:en = $messages['en-US']
		$script:jaKeys = @($script:ja.Keys.Where({ $script:ja[$_] -notmatch '^#+$' }))
		$script:enKeys = @($script:en.Keys.Where({ $script:en[$_] -notmatch '^#+$' }))
	}

	It '日本語と英語に、同じ名前のメッセージがあること' {
		@($script:jaKeys.Where({ $_ -cnotin $script:enKeys })) | Should -BeNullOrEmpty
		@($script:enKeys.Where({ $_ -cnotin $script:jaKeys })) | Should -BeNullOrEmpty
	}

	It 'スクリプトで使っているメッセージ($script:msg.名前)が、すべてmessages.jsonにあること' {
		# * 名前を間違えると、その表示をするときに初めてエラーになり、処理が止まる
		$used = @(foreach ($file in $script:sourceFiles) {
				# 説明(コメント)の中の例は除き、実際に使っているところだけを調べる
				$ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [Ref]$null, [Ref]$null)
				@($ast.FindAll({ ($args[0] -is [System.Management.Automation.Language.MemberExpressionAst]) -and ($args[0].Expression.Extent.Text -eq '$script:msg') -and ($args[0].Member -is [System.Management.Automation.Language.StringConstantExpressionAst]) }, $true)).ForEach({ $_.Member.Value })
			}) | Sort-Object -Unique
		$used.Count | Should -BeGreaterThan 100
		@($used.Where({ ($_ -cne 'PSObject') -and ($_ -cnotin $script:jaKeys) })) | Should -BeNullOrEmpty
	}

	It '日本語と英語で、埋め込む値の番号({0}など)が同じであること' {
		$getNumbers = { Param ($Text) (@([Regex]::Matches([String]$Text, '\{(\d+)[^{}]*\}').ForEach({ $_.Groups[1].Value }) | Sort-Object -Unique) -join ',') }
		@($script:jaKeys.Where({ ($_ -cin $script:enKeys) -and ((& $getNumbers $script:ja[$_]) -cne (& $getNumbers $script:en[$_])) })) | Should -BeNullOrEmpty
	}
}

Describe '古いPowerShell 7への対応' {
	It '<Name>を使っていないこと(<Reason>)' -ForEach @(
		@{ Name = '[Convert]::ToHexString' ; Pattern = '::(To|From)HexString\b' ; Reason = 'PowerShell 7.0にない' }
		@{ Name = '[Text.Encoding]::Latin1' ; Pattern = 'Encoding\]::Latin1\b' ; Reason = 'PowerShell 7.0にない' }
		@{ Name = '[Environment]::ProcessPath' ; Pattern = 'Environment\]::Process(Path|Id)\b' ; Reason = 'PowerShell 7.1以前にない' }
		@{ Name = '[RuntimeInformation]::RuntimeIdentifier' ; Pattern = 'RuntimeInformation\]::RuntimeIdentifier\b' ; Reason = 'PowerShell 7.0にない' }
		@{ Name = 'Get-Date -AsUTC' ; Pattern = '(?i)Get-Date\b[^|;\r\n]*\s-AsUTC\b' ; Reason = 'PowerShell 7.0にない' }
		@{ Name = 'ReadAtLeast・ReadExactly' ; Pattern = '\.Read(AtLeast|Exactly)\(' ; Reason = 'PowerShell 7.2以前にない' }
	) {
		$found = foreach ($file in $script:sourceFiles) {
			$number = 0
			foreach ($line in [System.IO.File]::ReadAllLines($file.FullName)) {
				$number++
				# コメントだけの行は、説明なので除く
				if (($line -notmatch '^\s*#') -and ($line -cmatch $Pattern)) { '{0}:{1}' -f $file.Name, $number }
			}
		}
		@($found) | Should -BeNullOrEmpty
	}
}
