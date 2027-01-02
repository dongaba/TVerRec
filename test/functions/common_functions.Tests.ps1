Import-Module Pester -MinimumVersion 6.0

# region BeforeAll

#----------------------------------------------------------------------
# テスト対象ファイルの読み込み
#----------------------------------------------------------------------
BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	# * パスに「test」「src」「tver」を含むディレクトリ配下でも正しく解決できるよう、リポジトリルートから組み立てる
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$targetFile = Join-Path $script:repoRoot ('src/functions/{0}' -f (Split-Path $PSCommandPath -Leaf).Replace('.Tests.ps1', '.ps1'))
	Write-Host ('　テスト対象: {0}' -f $targetFile)
	$script:libDir = Join-Path $script:repoRoot 'resources/lib'
	$script:disableToastNotification = $false
	# メッセージテーブル(Remove-File、Expand-Zipなどの警告・例外メッセージに必要)
	$script:msg = (Get-Content -Path (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json).'ja-JP'
	. $targetFile
	Write-Host ('　テスト対象の読み込みを行いました')
}

# endregion BeforeAll

# region ガーベッジコレクション

#----------------------------------------------------------------------
# ガーベッジコレクション
#----------------------------------------------------------------------
Describe 'ガーベッジコレクション' {
	It 'OutputType 属性が System.Void として定義されているべき' {
		$function = Get-Command Invoke-GarbageCollection
		$expectedOutputType = 'Void'
		$attributes = $function.OutputType
		$attributes.Type.Name | Should -BeExactly $expectedOutputType
	}
	It '例外にならず、ガベージコレクションの各段階をVerboseで出力すること' {
		$out = Invoke-GarbageCollection -Verbose 4>&1 | ForEach-Object { $_.Message }
		$out | Should -Contain 'Starting garbage collection ...'
		$out | Should -Contain 'Waiting for pending finalizers ...'
		$out | Should -Contain 'Performing a final pass of garbage collection ...'
		$out | Should -Contain 'Garbage collection completed.'
	}
	# It 'メモリ使用量が削減すること(しないことも多いのでFailすることも多々ある)' {
	# 	$before = (Get-Process -Id $PID).ws
	# 	Invoke-GarbageCollection
	# 	$after = (Get-Process -Id $PID).ws
	# 	#Write-Host $before
	# 	#Write-Host $after
	# 	$before - $after | Should -BeGreaterOrEqual 0
	# }
}

# endregion ガーベッジコレクション

# region タイムスタンプ

#----------------------------------------------------------------------
# タイムスタンプ更新
#----------------------------------------------------------------------
Describe 'タイムスタンプ更新' {
	It 'タイムスタンプを取得できること' {
		Mock Get-Date { return [DateTime]'2023-04-01 12:34:56' }
		$expectedTimeStamp = '2023-04-01 12:34:56'
		Get-TimeStamp | Should -BeExactly $expectedTimeStamp
	}
	It 'タイムスタンプが "yyyy-MM-dd HH:mm:ss" 形式であること' {
		Mock Get-Date { return [DateTime]'2021-01-01 12:34:56' }
		Get-TimeStamp | Should -BeExactly '2021-01-01 12:34:56'
	}
	It 'String型で返ってくること' {
		Get-TimeStamp | Should -BeOfType String
	}
}

#----------------------------------------------------------------------
# UNIX時間をDateTime型に変換
#----------------------------------------------------------------------
Describe 'UNIX時間をDateTime型に変換' {
	It 'Converts a given Unix time to the correct local datetime object' {
		Mock Get-Date { return [DateTime]'1970-01-01T00:00:00Z' }
		$unixTime = 0
		$expectedDateTime = (Get-Date -Year 1970 -Month 1 -Day 1 -Hour 0 -Minute 0 -Second 0)
		ConvertFrom-UnixTime -UnixTime $unixTime | Should -BeExactly $expectedDateTime
	}
	It 'UNIX時間を、このPCの時刻に直すこと' {
		ConvertFrom-UnixTime -UnixTime 1712050000 | Should -Be ([DateTimeOffset]::FromUnixTimeSeconds(1712050000).LocalDateTime)
		(ConvertFrom-UnixTime -UnixTime 1712050000).Kind | Should -Be 'Local'
	}
	It '整数以外の値が渡された場合、エラーをスローすること' {
		{ ConvertFrom-UnixTime -UnixTime 'NotAnInteger' } | Should -Throw
	}
	It 'DateTime型で返ってくること' {
		ConvertFrom-UnixTime 1712174580 | Should -BeOfType DateTime
	}
}

#----------------------------------------------------------------------
# DateTime型をUNIX時間に変換
#----------------------------------------------------------------------
Describe 'DateTime型をUNIX時間に変換' {
	It 'UNIX時間の0の定義が正しいこと' {
		$inputDate = [DateTime]'1970-01-01T00:00:00Z'
		$expectedUnixTime = 0
		ConvertTo-UnixTime -InputDate $inputDate | Should -BeExactly $expectedUnixTime
	}
	It '既知の日付を正しいUnixタイムスタンプに変換すること' {
		Mock Get-Date { return [DateTime]'2021-01-01T00:00:00Z' }
		$expectedUnixTime = 1609459200 # Unix time for 2021-01-01T00:00:00Z
		$actualUnixTime = ConvertTo-UnixTime -InputDate (Get-Date).ToUniversalTime()
		$actualUnixTime | Should -BeExactly $expectedUnixTime
	}
	It 'うるう年の正しいUnixタイムスタンプを返すこと' {
		Mock Get-Date { return [DateTime]'2020-02-29T00:00:00Z' }
		$expectedUnixTime = 1582934400 # Unix time for 2020-02-29T00:00:00Z
		$actualUnixTime = ConvertTo-UnixTime -InputDate (Get-Date).ToUniversalTime()
		$actualUnixTime | Should -BeExactly $expectedUnixTime
	}
	It 'int64型で返ってくること' {
		ConvertTo-UnixTime (Get-Date) | Should -BeOfType Long
	}
}

#----------------------------------------------------------------------
# 残り時間の推計
#----------------------------------------------------------------------
Describe 'Get-RemainingTimeText' {
	BeforeEach { Mock Get-Date { return [DateTime]'2026-01-01T00:10:00' } }
	It '<current>/<total>件が10分で終わったとき、残り<expected>分と返すこと' -ForEach @(
		@{ current = 1; total = 4; expected = 30 }
		@{ current = 3; total = 4; expected = 4 }
		@{ current = 4; total = 4; expected = 0 }
	) {
		Get-RemainingTimeText -StartTime ([DateTime]'2026-01-01T00:00:00') -Current $current -Total $total | Should -BeExactly ($script:msg.MinRemaining -f $expected)
	}
	It '1件も終わっていないときは、空文字列を返すこと' {
		Get-RemainingTimeText -StartTime ([DateTime]'2026-01-01T00:00:00') -Current 0 -Total 4 | Should -BeExactly ''
	}
}

# endregion タイムスタンプ

# region 進み具合の記録
#----------------------------------------------------------------------
# ダウンロードを始めた番組の名前の記録
#----------------------------------------------------------------------
Describe 'Add-WorkTitle' {
	AfterEach { Remove-Variable -Name guiProgress -Scope Global -ErrorAction SilentlyContinue }

	It '入れ物がないとき(コンソールで実行したとき)は、何もしないこと' {
		Set-StrictMode -Version Latest
		{ Add-WorkTitle -EpisodeId 'ep1' -Title '番組' } | Should -Not -Throw
	}
	It 'エピソードIDごとに、番組の名前を記録し、空のものは記録しないこと' {
		Set-StrictMode -Version Latest
		$holder = @{ Titles = [System.Collections.Concurrent.ConcurrentDictionary[String, String]]::new() }
		Set-Variable -Name guiProgress -Value $holder -Scope Global
		Add-WorkTitle -EpisodeId 'ep1' -Title '番組1'
		Add-WorkTitle -EpisodeId '' -Title '番組2'
		Add-WorkTitle -EpisodeId 'ep3' -Title ''
		$holder.Titles.Count | Should -Be 1
		$holder.Titles['ep1'] | Should -Be '番組1'
	}
}

#----------------------------------------------------------------------
# 進み具合の記録
#----------------------------------------------------------------------
Describe 'Set-WorkProgress / Update-WorkProgress' {
	BeforeEach {
		$script:holder = [Hashtable]::Synchronized(@{ Current = $null })
		Set-Variable -Name guiProgress -Value $script:holder -Scope Global
		$script:disableToastNotification = $true
	}
	AfterEach {
		Remove-Variable -Name guiProgress -Scope Global -ErrorAction SilentlyContinue
		$script:disableToastNotification = $false
	}

	It '入れ物がないとき(コンソールで実行したとき)は、何もしないこと' {
		Set-StrictMode -Version Latest
		Remove-Variable -Name guiProgress -Scope Global
		{ Set-WorkProgress -Text '検証中' ; Update-WorkProgress -Rate 0.5 -Count '1/2' } | Should -Not -Throw
	}
	It '始めた直後は、件数だけを記録し、終了の見込みを出さないこと' {
		Set-StrictMode -Version Latest
		Set-WorkProgress -Text '　検証中'
		Update-WorkProgress -Rate 0 -Count '1/4'
		Update-WorkProgress -Rate 0.25 -Count '2/4'
		$script:holder.Current.Text | Should -BeExactly '検証中'
		$script:holder.Current.Count | Should -BeExactly '2/4'
		$script:holder.Current.Rate | Should -Be 0.25
		$script:holder.Current.EndAt | Should -BeNullOrEmpty
	}
	It 'これまでの速さから、終了の見込みを計算すること' {
		Set-StrictMode -Version Latest
		Set-WorkProgress -Text '検証中'
		Update-WorkProgress -Rate 0 -Count '1/4'
		# 1/4が10分で終わったので、残りの3/4は30分
		$script:holder.Current.StartAt = [DateTime]::UtcNow.AddMinutes(-10)
		Update-WorkProgress -Rate 0.25 -Count '2/4'
		($script:holder.Current.EndAt - [DateTime]::UtcNow).TotalMinutes | Should -BeGreaterThan 29.9
		($script:holder.Current.EndAt - [DateTime]::UtcNow).TotalMinutes | Should -BeLessThan 30.1
	}
	It '<name>は、計算をやり直すこと' -ForEach @(
		@{ name = '全体の件数が変わったとき'; rate = 0.6; count = '6/10' }
		@{ name = '進捗率が戻ったとき'; rate = 0; count = '1/4' }
	) {
		Set-StrictMode -Version Latest
		Set-WorkProgress -Text '検証中'
		Update-WorkProgress -Rate 0 -Count '1/4'
		$script:holder.Current.StartAt = [DateTime]::UtcNow.AddMinutes(-10)
		Update-WorkProgress -Rate 0.5 -Count '3/4'
		$script:holder.Current.EndAt | Should -Not -BeNullOrEmpty
		Update-WorkProgress -Rate $rate -Count $count
		$script:holder.Current.EndAt | Should -BeNullOrEmpty
		$script:holder.Current.Count | Should -BeExactly $count
	}
	It '通知を使わない設定でも、進捗の通知の関数から記録し、件数のない更新では、件数を消すこと' {
		Set-StrictMode -Version Latest
		Show-ProgressToast -Text1 '移動中' -Tag 't' -Group 'Move'
		Update-ProgressToast -Rate ([Float](1 / 3)) -LeftText '2/3' -RightText '' -Tag 't' -Group 'Move'
		$script:holder.Current.Text | Should -BeExactly '移動中'
		$script:holder.Current.Count | Should -BeExactly '2/3'
		Update-ProgressToast -Rate 1 -LeftText '' -RightText '完了' -Tag 't' -Group 'Move'
		$script:holder.Current.Count | Should -BeExactly ''
		$script:holder.Current.EndAt | Should -BeNullOrEmpty
	}
	It '待ち時間は、次に始まる時刻を記録し、空文字列で消すこと' {
		Set-StrictMode -Version Latest
		Set-WorkProgress -Text '待機中' -WaitSec 3600
		$script:holder.Current.IsWaiting | Should -BeTrue
		($script:holder.Current.EndAt - [DateTime]::UtcNow).TotalMinutes | Should -BeGreaterThan 59
		Set-WorkProgress -Text ''
		$script:holder.Current | Should -BeNullOrEmpty
		{ Update-WorkProgress -Rate 0.5 -Count '1/2' } | Should -Not -Throw
	}
}

# endregion 進み具合の記録

# region 文字列操作
#----------------------------------------------------------------------
# ファイル名・ディレクトリ名に禁止文字の削除
#----------------------------------------------------------------------
Describe 'ファイル名・ディレクトリ名に禁止文字の削除' {
	It 'String型で返ってくること' {
		Get-FileNameWoInvalidChar 'Test\Path/File\Name' | Should -BeOfType String
	}
	It 'ファイル名から無効な文字を取り除くこと' {
		$fileNameWithInvalidChars = 'test<file>|name?.txt'
		$expectedResult = 'test-file-name-.txt'
		Get-FileNameWoInvalidChar -Name $fileNameWithInvalidChars | Should -BeExactly $expectedResult
	}
	It '無効な文字がなければ同じ名前を返すこと' {
		$validName = 'valid-file_name.txt'
		Get-FileNameWoInvalidChar -Name $validName | Should -BeExactly $validName
	}
	It '「-」が続く名前は1つにまとめ、2回通しても結果が変わらないこと(<Name>)' -ForEach @(@{ Name = 'A---B--C' ; Expected = 'A-B-C' }, @{ Name = 'A-／-B' ; Expected = 'A-／-B' }) {
		# * 処理によって通す回数が違うと、フォルダ名がそろわず、番組を移動できない
		$once = Get-FileNameWoInvalidChar -Name $Name
		$once | Should -BeExactly $Expected
		Get-FileNameWoInvalidChar -Name $once | Should -BeExactly $once
	}
	It '無効なファイル名文字をすべて削除すること' {
		$nameWithInvalidChars = 'Invalid:Name*/?<>|'
		$result = Get-FileNameWoInvalidChar -Name $nameWithInvalidChars
		$invalidChars = [IO.Path]::GetInvalidFileNameChars()
		# Assert that none of the invalid characters are present in the result
		foreach ($char in $invalidChars) {
			$charString = [String]$char
			if ($charString.Trim()) { # Exclude empty or whitespace characters
				$result | Should -Not -Contain $charString
			}
		}
	}
	It '特定の無効なファイル名文字をハイフンに置き換えること' {
		$nameWithSpecificChars = 'NameWith*Question?Mark<Greater>Than|Pipe'
		Get-FileNameWoInvalidChar -Name $nameWithSpecificChars | Should -BeExactly 'NameWith-Question-Mark-Greater-Than-Pipe'
	}
	It '名前から印字不可能な文字を取り除くこと' {
		$nameWithNonPrintables = 'NameWith[]'
		Get-FileNameWoInvalidChar -Name $nameWithNonPrintables | Should -BeExactly 'NameWith[]'
	}
	It 'ファイル名の*と?を-に置き換えること' {
		$fileNameWithStarAndQuestion = 'file*name?.txt'
		$expectedResult = 'file-name-.txt'
		Get-FileNameWoInvalidChar -Name $fileNameWithStarAndQuestion | Should -BeExactly $expectedResult
	}
	It '名前から印字不可能な文字を取り除くこと' {
		$fileNameWithNonPrintableChars = "test`u{0016}file`u{0019}name.txt"
		$expectedResult = 'testfilename.txt'
		Get-FileNameWoInvalidChar -Name $fileNameWithNonPrintableChars | Should -BeExactly $expectedResult
	}
	It '空文字列入力を処理すること' {
		$emptyName = ''
		Get-FileNameWoInvalidChar -Name $emptyName  | Should -BeExactly $emptyName
	}
}

#----------------------------------------------------------------------
# 英数のみ全角→半角(カタカナは全角)
#----------------------------------------------------------------------
Describe '英数のみ全角→半角(カタカナは全角)' {
	It 'String型で返ってくること' {
		Get-NarrowChar 'ﾃｽﾄ' | Should -BeOfType String
	}
	It '全角英数が半角となること' -TestCases @(
		@{Target = '０１２３４５６７８９' ; Expected = '0123456789' }
		@{Target = 'ａｂｃｄｅｆｇｈｉｊｋｌｍｎｏｐｑｒｓｔｕｖｗｘｙｚ' ; Expected = 'abcdefghijklmnopqrstuvwxyz' }
		@{Target = 'ＡＢＣＤＥＦＧＨＩＪＫＬＭＮＯＰＱＲＳＴＵＶＷＸＹＺ' ; Expected = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' }
	) {
		Param ($Target, $Expected)
		Get-NarrowChar $Target | Should -Be $Expected
	}
	It '半角英数はそのまま返却されること' -TestCases @(
		@{Target = '0123456789' ; Expected = '0123456789' }
		@{Target = 'abcdefghijklmnopqrstuvwxyz' ; Expected = 'abcdefghijklmnopqrstuvwxyz' }
		@{Target = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' ; Expected = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' }
	) {
		Param ($Target, $Expected)
		Get-NarrowChar $Target | Should -Be $Expected
	}
	It '全角記号が半角記号になること' -TestCases @(
		@{
			Target   = '＠＃＄％＾＆＊－＋＿／［］｛｝（）＜＞　￥＼；：．，'
			Expected = '@#$%^&*-+_/[]{}()<> \\;:.,'
		}
	) {
		Param ($Target, $Expected)
		Get-NarrowChar $Target | Should -Be $Expected
	}
	It '半角記号はそのまま返却されること' -TestCases @(
		@{Target = '@#$%^&*-+_/[]{}()<> \\";:.,' ; Expected = '@#$%^&*-+_/[]{}()<> \\";:.,' }
	) {
		Param ($Target, $Expected)
		Get-NarrowChar $Target | Should -Be $Expected
	}

	It '全角カタカナはそのまま返却されること' -TestCases @(
		@{
			Target   = 'アイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワヰヱヲ'
			Expected = 'アイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワヰヱヲ'
		}
		@{
			Target   = 'ァィゥェォャュョッーヴガギグゲゴザジズゼゾダヂヅデドバビブベボパピプペポ'
			Expected = 'ァィゥェォャュョッーヴガギグゲゴザジズゼゾダヂヅデドバビブベボパピプペポ'
		}
	) {
		Param ($Target, $Expected)
		Get-NarrowChar $Target | Should -Be $Expected
	}
	It '半角カタカナは全角となること' -TestCases @(
		@{
			Target   = 'ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜｦ'
			Expected = 'アイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワヲ'
		}
		@{
			Target   = 'ｧｨｩｪｫｬｭｮｯｰｳﾞｶﾞｷﾞｸﾞｹﾞｺﾞｻﾞｼﾞｽﾞｾﾞｿﾞﾀﾞﾁﾞﾂﾞﾃﾞﾄﾞﾊﾞﾋﾞﾌﾞﾍﾞﾎﾞﾊﾟﾋﾟﾌﾟﾍﾟﾎﾟ'
			Expected = 'ァィゥェォャュョッーヴガギグゲゴザジズゼゾダヂヅデドバビブベボパピプペポ'
		}
	) {
		Param ($Target, $Expected)
		Get-NarrowChar $Target | Should -Be $Expected
	}
	It '濁点・半濁点付きの半角カタカナ「<Target>」は、1文字ずつではなくまとめて「<Expected>」に置換されること' -TestCases @(
		@{ Target = 'ｳﾞ' ; Expected = 'ヴ' }
		@{ Target = 'ｶﾞ' ; Expected = 'ガ' } ; @{ Target = 'ｷﾞ' ; Expected = 'ギ' } ; @{ Target = 'ｸﾞ' ; Expected = 'グ' } ; @{ Target = 'ｹﾞ' ; Expected = 'ゲ' } ; @{ Target = 'ｺﾞ' ; Expected = 'ゴ' }
		@{ Target = 'ｻﾞ' ; Expected = 'ザ' } ; @{ Target = 'ｼﾞ' ; Expected = 'ジ' } ; @{ Target = 'ｽﾞ' ; Expected = 'ズ' } ; @{ Target = 'ｾﾞ' ; Expected = 'ゼ' } ; @{ Target = 'ｿﾞ' ; Expected = 'ゾ' }
		@{ Target = 'ﾀﾞ' ; Expected = 'ダ' } ; @{ Target = 'ﾁﾞ' ; Expected = 'ヂ' } ; @{ Target = 'ﾂﾞ' ; Expected = 'ヅ' } ; @{ Target = 'ﾃﾞ' ; Expected = 'デ' } ; @{ Target = 'ﾄﾞ' ; Expected = 'ド' }
		@{ Target = 'ﾊﾞ' ; Expected = 'バ' } ; @{ Target = 'ﾋﾞ' ; Expected = 'ビ' } ; @{ Target = 'ﾌﾞ' ; Expected = 'ブ' } ; @{ Target = 'ﾍﾞ' ; Expected = 'ベ' } ; @{ Target = 'ﾎﾞ' ; Expected = 'ボ' }
		@{ Target = 'ﾊﾟ' ; Expected = 'パ' } ; @{ Target = 'ﾋﾟ' ; Expected = 'ピ' } ; @{ Target = 'ﾌﾟ' ; Expected = 'プ' } ; @{ Target = 'ﾍﾟ' ; Expected = 'ペ' } ; @{ Target = 'ﾎﾟ' ; Expected = 'ポ' }
		@{ Target = 'ｶﾞｶｶﾞ' ; Expected = 'ガカガ' }
		@{ Target = 'ﾊﾊﾞﾊﾟ' ; Expected = 'ハバパ' }
	) {
		Param ($Target, $Expected)
		Get-NarrowChar $Target | Should -BeExactly $Expected
	}
	It '濁点・半濁点付きの半角カタカナは、何度実行しても同じ結果になること' {
		# * ハッシュテーブルの列挙順に左右されないことを確かめるため、繰り返し実行する
		foreach ($i in 1..20) { Get-NarrowChar 'ｶﾞｷﾞｸﾞｹﾞｺﾞｳﾞﾊﾟﾋﾟﾌﾟﾍﾟﾎﾟ' | Should -BeExactly 'ガギグゲゴヴパピプペポ' }
	}
}

#----------------------------------------------------------------------
# いくつかの特殊文字を置換
#----------------------------------------------------------------------
Describe 'いくつかの特殊文字を置換' {
	It 'String型で返ってくること' {
		Remove-SpecialCharacter 'テスト' | Should -BeOfType String
	}
	It '特殊文字を置換または削除すること' -TestCases @(
		@{Target = '&amp;' ; Expected = '&' }
		@{Target = '*'     ; Expected = '＊' }
		@{Target = '|'     ; Expected = '｜' }
		@{Target = ':'     ; Expected = '：' }
		@{Target = ';'     ; Expected = '；' }
		@{Target = '"'     ; Expected = '' }
		@{Target = '“'     ; Expected = '' }
		@{Target = '”'     ; Expected = '' }
		@{Target = ','     ; Expected = ',' }
		@{Target = '?'     ; Expected = '？' }
		@{Target = '!'     ; Expected = '！' }
		@{Target = '/'     ; Expected = '／' }
		@{Target = '\'     ; Expected = '＼' }
		@{Target = "`u{2018}" ; Expected = "'" }
		@{Target = "`u{2019}" ; Expected = "'" }
		@{Target = "`u{201A}" ; Expected = "'" }
		@{Target = "`u{201B}" ; Expected = "'" }
		@{Target = '<'     ; Expected = '＜' }
		@{Target = '>'     ; Expected = '＞' }
		@{Target = '$'     ; Expected = '＄' }
		@{Target = '`'     ; Expected = '｀' }
	) {
		Param ($Target, $Expected)
		Remove-SpecialCharacter $Target | Should -Be $Expected
	}
	It '文字列から指定された文字を取り除くこと' {
		$text = 'This is a "test" string, right?'
		$expectedResult = 'This is a test string, right？'
		Remove-SpecialCharacter -text $text | Should -BeExactly $expectedResult
	}
	It '$とバッククォートを含む番組名は、全角にして、シェルで展開されない名前にすること' {
		# * yt-dlpの--execで実行するリネームがシェル経由のとき、$HOMEやバッククォートが展開されてリネームに失敗していた
		Remove-SpecialCharacter -text '100$HOMEの`date`ショー' | Should -BeExactly '100＄HOMEの｀date｀ショー'
	}
	It '空の文字列を扱えること' {
		$text = ''
		$expectedResult = ''
		Remove-SpecialCharacter -text $text | Should -BeExactly $expectedResult
	}
	It '入力がNULLの場合、NULLを返すこと' {
		$text = $null
		Remove-SpecialCharacter -text $text | Should -Be ''
	}
}

#----------------------------------------------------------------------
# タブとスペースを詰めて半角スペース1文字に
#----------------------------------------------------------------------
Describe 'タブとスペースを詰めて半角スペース1文字に' {
	It 'String型で返ってくること' {
		Remove-TabSpace 'テスト' | Should -BeOfType String
	}
	It 'タブとスペースを詰めて半角スペース1文字に置換すること' -TestCases @(
		@{Target = "`t"       ; Expected = ' ' }
		@{Target = "`t`t"     ; Expected = ' ' }
		@{Target = "`t "      ; Expected = ' ' }
		@{Target = " `t"      ; Expected = ' ' }
		@{Target = '	'     ; Expected = ' ' }
		@{Target = ' 	'     ; Expected = ' ' }
		@{Target = '	 '    ; Expected = ' ' }
		@{Target = '		' ; Expected = ' ' }
		@{Target = '  '       ; Expected = ' ' }
	) {
		Param ($Target, $Expected)
		Remove-TabSpace $Target | Should -Be $Expected
	}
}

#----------------------------------------------------------------------
# 設定ファイルの行末コメントを削除
#----------------------------------------------------------------------
Describe '設定ファイルの行末コメントを削除' {
	It 'String型で返ってくること' {
		Get-ContentWoComment 'テスト' | Should -BeOfType String
	}
	It '設定ファイルの行末コメントを削除すること' -TestCases @(
		@{Target = 'series/srz38rt0a3		#情熱大陸' ; Expected = 'series/srz38rt0a3' }
		@{Target = 'series/srz38rt0a3	#情熱大陸' ; Expected = 'series/srz38rt0a3' }
		@{Target = 'series/srz38rt0a3  #情熱大陸' ; Expected = 'series/srz38rt0a3' }
		@{Target = 'series/srz38rt0a3 #情熱大陸' ; Expected = 'series/srz38rt0a3' }
		@{Target = 'series/sr9nwp97r5 #相棒#22' ; Expected = 'series/sr9nwp97r5' }
		@{Target = 'toppage		#トップページに表示される動画' ; Expected = 'toppage' }
		@{Target = 'toppage	#トップページに表示される動画' ; Expected = 'toppage' }
		@{Target = 'toppage  #トップページに表示される動画' ; Expected = 'toppage' }
		@{Target = 'toppage #トップページに表示される動画' ; Expected = 'toppage' }
	) {
		Param ($Target, $Expected)
		Get-ContentWoComment $Target | Should -Be $Expected
	}
}

# endregion 文字列操作

# region ファイル操作

#----------------------------------------------------------------------
# 指定したPath配下の指定した条件でファイルを削除
#----------------------------------------------------------------------
Describe 'Remove-File Tests' {
	Context 'シングルスレッド' {
		BeforeAll {
			# * FileInfoに相対パスを渡すと.NETのカレントディレクトリ基準で解決されるため、絶対パスのTestDriveを使う
			$testFolderPath = Join-Path $TestDrive 'TestFolder'
			Remove-Item -Path $testFolderPath -Recurse -Force -ErrorAction SilentlyContinue | Out-Null
			New-Item -ItemType Directory -Path $testFolderPath | Out-Null
			$script:enableMultithread = $false

			1..2 | ForEach-Object {
				$filePath = Join-Path $testFolderPath "$_.txt"
				New-Item -ItemType File -Path $filePath | Out-Null
				(Get-Item $filePath).LastWriteTime = (Get-Date).AddDays(-2)
			}
			3..4 | ForEach-Object {
				$filePath = Join-Path $testFolderPath "$_.txt"
				New-Item -ItemType File -Path $filePath | Out-Null
				(Get-Item $filePath).LastWriteTime = (Get-Date).AddDays(0)
			}
			5..6 | ForEach-Object {
				$filePath = Join-Path $testFolderPath "$_.csv"
				New-Item -ItemType File -Path $filePath | Out-Null
				(Get-Item $filePath).LastWriteTime = (Get-Date).AddDays(-2)
			}
		}

		It '指定された期間より古いファイルを削除すること' {
			$basePath = [System.IO.FileInfo]::new($testFolderPath)
			$conditions = '*.txt'
			$delPeriod = 1

			{ Remove-File -basePath $basePath -conditions $conditions -delPeriod $delPeriod } | Should -Not -Throw

			$existingFiles = Get-ChildItem -Path $testFolderPath -File
			$existingFiles.Count | Should -Be 4
		}

		AfterAll {
			Remove-Variable -Name enableMultithread, condition, delPeriod -ErrorAction SilentlyContinue
		}
	}

	Context 'パイプライン入力' {
		BeforeAll {
			$pipelineFolderPath = Join-Path $TestDrive 'PipelineFolder'
			Remove-Item -Path $pipelineFolderPath -Recurse -Force -ErrorAction SilentlyContinue | Out-Null
			New-Item -ItemType Directory -Path $pipelineFolderPath | Out-Null
			$script:enableMultithread = $false

			$script:pipelineOldFiles = 1..2 | ForEach-Object {
				$filePath = Join-Path $pipelineFolderPath ('{0}-pipe.txt' -f $_)
				New-Item -ItemType File -Path $filePath | Out-Null
				(Get-Item $filePath).LastWriteTime = (Get-Date).AddDays(-2)
				$filePath
			}
			$script:pipelineNewFile = Join-Path $pipelineFolderPath '3-pipe.txt'
			New-Item -ItemType File -Path $script:pipelineNewFile | Out-Null
		}

		It 'パイプライン入力で古いファイルだけを削除すること' {
			Get-ChildItem -Path $pipelineFolderPath -File | Remove-File -delPeriod 1

			foreach ($filePath in $script:pipelineOldFiles) { Test-Path $filePath | Should -BeFalse }
			Test-Path $script:pipelineNewFile | Should -BeTrue
		}

		AfterAll {
			Remove-Variable -Name enableMultithread, pipelineOldFiles, pipelineNewFile -Scope Script -ErrorAction SilentlyContinue
		}
	}

	Context 'マルチスレッド' -Tag 'Multithread' {
		BeforeAll {
			# * FileInfoに相対パスを渡すと.NETのカレントディレクトリ基準で解決されるため、絶対パスのTestDriveを使う
			$testFolderPath = Join-Path $TestDrive 'TestFolder'
			Remove-Item -Path $testFolderPath -Recurse -Force -ErrorAction SilentlyContinue | Out-Null
			New-Item -ItemType Directory -Path $testFolderPath | Out-Null
			$script:enableMultithread = $true
			$script:multithreadNum = 10

			1..19 | ForEach-Object {
				$filePath = Join-Path $testFolderPath "$_.txt"
				New-Item -ItemType File -Path $filePath | Out-Null
				(Get-Item $filePath).LastWriteTime = (Get-Date).AddDays(-2)
			}
			20..39 | ForEach-Object {
				$filePath = Join-Path $testFolderPath "$_.txt"
				New-Item -ItemType File -Path $filePath | Out-Null
				(Get-Item $filePath).LastWriteTime = (Get-Date).AddDays(0)
			}
			40..59 | ForEach-Object {
				$filePath = Join-Path $testFolderPath "$_.csv"
				New-Item -ItemType File -Path $filePath | Out-Null
				(Get-Item $filePath).LastWriteTime = (Get-Date).AddDays(-2)
			}
		}

		It '指定された期間より古いファイルを削除すること' {
			$basePath = [System.IO.FileInfo]::new($testFolderPath)
			$conditions = '*.txt'
			$delPeriod = 1

			{ Remove-File -basePath $basePath -conditions $conditions -delPeriod $delPeriod } | Should -Not -Throw

			$existingFiles = Get-ChildItem -LiteralPath $testFolderPath -File
			$existingFiles.Count | Should -Be 40
		}

		AfterAll {
		}
	}
}


#----------------------------------------------------------------------
# Zipファイルを解凍
#----------------------------------------------------------------------
Describe 'Expand-Zip Tests' {
	BeforeAll {
		Function Get-TestDrive {}
		Mock Get-TestDrive { return 'TestPath' }

		$testPath = Join-Path (Get-TestDrive) 'sample.zip'
		$destinationPath = Join-Path (Get-TestDrive) 'Extracted'
		Remove-Item -Path $destinationPath -Recurse -Force -ErrorAction SilentlyContinue | Out-Null
		New-Item -ItemType Directory -Path (Get-TestDrive) -Force | Out-Null

		# Create a dummy zip file using ZipArchive class
		$zipFileStream = [System.IO.FileStream]::new($testPath, [System.IO.FileMode]::Create)
		$zipArchive = [System.IO.Compression.ZipArchive]::new($zipFileStream, [System.IO.Compression.ZipArchiveMode]::Create)
		$zipEntry = $zipArchive.CreateEntry('dummy.txt')
		$streamWriter = [System.IO.StreamWriter]::new($zipEntry.Open())
		$streamWriter.WriteLine('Dummy content')
		$streamWriter.Dispose()
		$zipArchive.Dispose()
		$zipFileStream.Dispose()
	}

	It 'パスが指定された場所にファイルを解凍すること' {
		Expand-Zip -Path $testPath -Destination $destinationPath
		Test-Path -Path "$destinationPath\dummy.txt" | Should -BeTrue
	}
	It '解凍したファイルの中身が正しいこと' {
		Expand-Zip -Path $testPath -Destination $destinationPath
		Get-Content "$destinationPath\dummy.txt" | Should -Be 'Dummy content'
	}
	It 'すでにファイルが存在するときに上書きすること' {
		$zipFileStream = [System.IO.FileStream]::new($testPath, [System.IO.FileMode]::Create)
		$zipArchive = [System.IO.Compression.ZipArchive]::new($zipFileStream, [System.IO.Compression.ZipArchiveMode]::Create)
		$zipEntry = $zipArchive.CreateEntry('dummy.txt')
		$streamWriter = [System.IO.StreamWriter]::new($zipEntry.Open())
		$streamWriter.WriteLine('Overwrite content')
		$streamWriter.Dispose()
		$zipArchive.Dispose()
		$zipFileStream.Dispose()
		Expand-Zip -Path $testPath -Destination $destinationPath
		Get-Content "$destinationPath\dummy.txt" | Should -Be 'Overwrite content'
	}
	It 'zipファイルが存在しない場合はエラーを投げること' {
		$nonExistingPath = 'NonExisting\sample.zip'
		{ Expand-Zip -Path $nonExistingPath -Destination $destinationPath } | Should -throw ('❌️ {0}が見つかりません' -f $nonExistingPath)
	}

	AfterAll {
		Remove-Item -Path (Get-TestDrive) -Recurse -Force -ErrorAction SilentlyContinue | Out-Null
	}
}

# endregion ファイル操作

# region ファイルロック

#----------------------------------------------------------------------
# ファイルのロック関連
#----------------------------------------------------------------------
Describe 'ファイルのロック' {
	BeforeAll {
		$script:fileInfo = @{}
		$script:fileStream = @{}
		$testPath = 'test.lock'
		New-Item -Path $testPath -ItemType File -Force | Out-Null
	}

	AfterEach {
		if (Test-Path $testPath) {
			Remove-Item -Path $testPath -Force -ErrorAction SilentlyContinue | Out-Null
		}
	}

	It 'ロックを取得すること' {
		$result = Lock-File -Path $testPath
		$result | Should -BeOfType [PSCustomObject]
		$result.result | Should -BeTrue
		$result.path | Should -Be $testPath
		$script:fileStream[$testPath] | Should -Not -BeNullOrEmpty
	}
	It '既に自プロセスでロック取得済みの場合はロックを取得できないこと' {
		# * .NET 6以降はLinuxでもFileShare.Noneによる排他が同一プロセス内で有効
		Lock-File -Path $testPath | Out-Null
		$result = Lock-File -Path $testPath
		$result | Should -BeOfType [PSCustomObject]
		$result.result | Should -BeFalse
	}
	It '存在しないファイルのロック取得はできないこと' {
		$nonExistentPath = 'NonExistentFile.txt'
		$result = Lock-File -path $nonExistentPath
		$result.result | Should -BeFalse
		$result.path | Should -Be $nonExistentPath
	}
	It '他プロセスでロック取得している場合はロック取得できないこと' {
		$lockFilePath = Join-Path $TestDrive 'multiple.lock'
		New-Item -Path $lockFilePath -ItemType File -Force | Out-Null
		$job = Start-Job -ArgumentList $lockFilePath -ScriptBlock {
			Param ($path)
			$fileStream = [System.IO.File]::Open($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
			Start-Sleep -Seconds 30
			$fileStream.Close()
		}
		try {
			# 別プロセスがロックを取得するまで待機(最大20秒)
			$locked = $false
			for ($i = 0 ; $i -lt 40 ; $i++) {
				try { [System.IO.File]::Open($lockFilePath, 'Open', 'ReadWrite', 'None').Close() ; Start-Sleep -Milliseconds 500 }
				catch { $locked = $true ; break }
			}
			$locked | Should -BeTrue -Because '別プロセスでロックが取得されている前提'
			$result = Lock-File -path $lockFilePath
			$result.result | Should -BeFalse
			$result.path | Should -Be $lockFilePath
		} finally {
			Stop-Job -Job $job -ErrorAction SilentlyContinue
			Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
		}
	}

	AfterAll {
		Remove-Item -Path $testPath -Force -ErrorAction SilentlyContinue | Out-Null
	}
}

#----------------------------------------------------------------------
# ファイルロックの取得待ち(タイムアウト付き)
#----------------------------------------------------------------------
Describe 'ファイルロックの取得待ち' {
	BeforeEach {
		$script:fileInfo = @{}
		$script:fileStream = @{}
		$waitLockPath = Join-Path $TestDrive 'wait.lock'
		New-Item -Path $waitLockPath -ItemType File -Force | Out-Null
	}

	AfterEach {
		Unlock-File $waitLockPath | Out-Null
		Remove-Item -Path $waitLockPath -Force -ErrorAction SilentlyContinue | Out-Null
	}

	It 'ロックが空いていれば即座に取得できること' {
		{ Wait-FileLock -Path $waitLockPath -TimeoutSeconds 5 } | Should -Not -Throw
		$script:fileStream[$waitLockPath] | Should -Not -BeNullOrEmpty
	}
	It '別のハンドルが解放されるまで待ってから取得できること' {
		$holder = [System.IO.File]::Open($waitLockPath, 'Open', 'ReadWrite', 'None')
		$releaser = Start-ThreadJob -ArgumentList $holder -ScriptBlock { Param ($h) ; Start-Sleep -Milliseconds 1500 ; $h.Dispose() }
		try {
			{ Wait-FileLock -Path $waitLockPath -TimeoutSeconds 10 -InformationAction SilentlyContinue } | Should -Not -Throw
			$script:fileStream[$waitLockPath] | Should -Not -BeNullOrEmpty
		} finally {
			Wait-Job $releaser | Out-Null
			Remove-Job $releaser -Force -ErrorAction SilentlyContinue
			$holder.Dispose()
		}
	}
	It '上限時間を超えたら例外をスローすること' {
		$holder = [System.IO.File]::Open($waitLockPath, 'Open', 'ReadWrite', 'None')
		try {
			$sw = [System.Diagnostics.Stopwatch]::StartNew()
			{ Wait-FileLock -Path $waitLockPath -TimeoutSeconds 2 -InformationAction SilentlyContinue -WarningAction SilentlyContinue } | Should -Throw
			$sw.Elapsed.TotalSeconds | Should -BeGreaterOrEqual 2
			$sw.Elapsed.TotalSeconds | Should -BeLessThan 5
		} finally { $holder.Dispose() }
	}
}

#----------------------------------------------------------------------
# ファイルのアンロック
#----------------------------------------------------------------------
Describe 'CSVへの追記(再試行付き)' {
	BeforeEach {
		$script:csvPath = Join-Path ([System.IO.Path]::GetTempPath()) ('csvretry_{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:capturedWarnings = [System.Collections.Generic.List[String]]::new()
		Mock Write-Warning { $script:capturedWarnings.Add([String]$Message) }
		Mock Start-Sleep {}
	}
	AfterEach { [System.IO.File]::Delete($script:csvPath) }
	It '1回で書き込めたときは再試行も警告もしないこと' {
		[PSCustomObject]@{ a = '1' ; b = 'x' } | Add-CsvRecordWithRetry -Path $script:csvPath
		@(Import-Csv -LiteralPath $script:csvPath).Count | Should -Be 1
		$script:capturedWarnings.Count | Should -Be 0
		Should -Invoke Start-Sleep -Times 0 -Exactly
	}
	It '複数レコードを追記し、既存のファイルへ追記すること' {
		[PSCustomObject]@{ a = '1' ; b = 'x' } | Add-CsvRecordWithRetry -Path $script:csvPath
		@([PSCustomObject]@{ a = '2' ; b = 'y' }, [PSCustomObject]@{ a = '3' ; b = 'z' }) | Add-CsvRecordWithRetry -Path $script:csvPath
		@(Import-Csv -LiteralPath $script:csvPath).a | Should -Be @('1', '2', '3')
	}
	It '他のプロセスが使用中でも、解放されれば再試行で書き込めること(行は二重にならない)' {
		# 追記先を排他で開いておき、待機(Start-Sleep)のタイミングで解放する
		[System.IO.File]::WriteAllText($script:csvPath, ('"a","b"' + "`n" + '"0","w"' + "`n"))
		$script:lockStream = [System.IO.File]::Open($script:csvPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
		Mock Start-Sleep { if ($null -ne $script:lockStream) { $script:lockStream.Dispose() ; $script:lockStream = $null } }
		try {
			[PSCustomObject]@{ a = '1' ; b = 'x' } | Add-CsvRecordWithRetry -Path $script:csvPath
		} finally { if ($null -ne $script:lockStream) { $script:lockStream.Dispose() } }
		@(Import-Csv -LiteralPath $script:csvPath).a | Should -Be @('0', '1')
		$script:capturedWarnings.Count | Should -Be 1
		Should -Invoke Start-Sleep -Times 1 -Exactly
	}
	It '上限まで失敗したときは最後の例外をスローすること' {
		[System.IO.File]::WriteAllText($script:csvPath, ('"a"' + "`n" + '"0"' + "`n"))
		$lockStream = [System.IO.File]::Open($script:csvPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
		try {
			{ [PSCustomObject]@{ a = '1' } | Add-CsvRecordWithRetry -Path $script:csvPath -MaxAttempts 3 } | Should -Throw '*another process*'
		} finally { $lockStream.Dispose() }
		Should -Invoke Start-Sleep -Times 2 -Exactly
		$script:capturedWarnings.Count | Should -Be 2
		@(Import-Csv -LiteralPath $script:csvPath).Count | Should -Be 1
	}
}

Describe 'ファイルのアンロック' {
	BeforeAll {
		$script:fileInfo = @{}
		$script:fileStream = @{}
	}

	BeforeEach {
		$testPath = 'test.lock'
		if (!(Test-Path $testPath)) {
			New-Item -Path $testPath -ItemType File -Force | Out-Null
		}
	}

	AfterEach {
		if (Test-Path $testPath) {
			Remove-Item -Path $testPath -Force -ErrorAction SilentlyContinue | Out-Null
		}
	}

	It '自プロセスが取得したロックを解除できること' {
		Lock-File -Path $testPath
		$result = Unlock-File -Path $testPath
		$result.result | Should -BeTrue
		$result.path | Should -Be $testPath
		$script:fileStream[$testPath] | Should -BeNullOrEmpty
	}
	It 'ロックファイルがない場合はエラーとすること' {
		$result = Unlock-File -Path 'nonexistent.lock'
		$result.result | Should -BeFalse
	}
	It '他プロセスが取得したロックには影響しないこと' {
		$lockFilePath = Join-Path $TestDrive 'multiple.lock'
		New-Item -Path $lockFilePath -ItemType File -Force | Out-Null
		$job = Start-Job -ArgumentList $lockFilePath -ScriptBlock {
			Param ($path)
			$fileStream = [System.IO.File]::Open($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
			Start-Sleep -Seconds 30
			$fileStream.Close()
		}
		try {
			# 別プロセスがロックを取得するまで待機(最大20秒)
			$locked = $false
			for ($i = 0 ; $i -lt 40 ; $i++) {
				try { [System.IO.File]::Open($lockFilePath, 'Open', 'ReadWrite', 'None').Close() ; Start-Sleep -Milliseconds 500 }
				catch { $locked = $true ; break }
			}
			$locked | Should -BeTrue -Because '別プロセスでロックが取得されている前提'
			# * Unlock-Fileは自プロセスが取得したロックだけを解放し、他プロセスのロックには影響しない
			$result = Unlock-File -path $lockFilePath
			$result.path | Should -Be $lockFilePath
			{ [System.IO.File]::Open($lockFilePath, 'Open', 'ReadWrite', 'None').Close() } | Should -Throw
		} finally {
			Stop-Job -Job $job -ErrorAction SilentlyContinue
			Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
		}
	}

	AfterAll {
	}
}

# endregion ファイルロック


# region トースト通知

#----------------------------------------------------------------------
# トースト表示
#----------------------------------------------------------------------

#----------------------------------------------------------------------
# 進捗バー付きトースト表示
#----------------------------------------------------------------------

#----------------------------------------------------------------------
# 進捗バー付きトースト更新
#----------------------------------------------------------------------

#----------------------------------------------------------------------
# 進捗表示(2行進捗バー)
#----------------------------------------------------------------------

#----------------------------------------------------------------------
# 進捗更新(2行進捗バー)
#----------------------------------------------------------------------

# endregion トースト通知

# region ffmpegの配置先

#----------------------------------------------------------------------
# ffmpegの配置先ディレクトリ
# * macOSとLinuxは同じ名前の実行ファイルを使うため、共有ディレクトリで取り合わないよう、OS・アーキテクチャごとに分ける
#----------------------------------------------------------------------
Describe 'Get-FfmpegBinDir' {
	It 'Windowsでは、binの下のwindows-プロセスのアーキテクチャ名のディレクトリを返すこと' -Skip:(-not $IsWindows) {
		$arch = ([String][System.Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture).ToLowerInvariant()
		Get-FfmpegBinDir -BaseDir 'C:\TVerRec\bin' | Should -Be (Join-Path 'C:\TVerRec\bin' ('windows-{0}' -f $arch))
	}
	It 'macOS・Linuxでは、binの下のOS名-プロセスのアーキテクチャ名のディレクトリを返すこと' -Skip:$IsWindows {
		$os = if ($IsMacOS) { 'macos' } else { 'linux' }
		$arch = ([String][System.Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture).ToLowerInvariant()
		Get-FfmpegBinDir -BaseDir '/tverrec/bin' | Should -Be (Join-Path '/tverrec/bin' ('{0}-{1}' -f $os, $arch))
	}
	It 'どのOSでも、binディレクトリそのものではなく、その下のディレクトリを返すこと' {
		$base = Join-Path $TestDrive 'bin'
		Split-Path -Parent (Get-FfmpegBinDir -BaseDir $base) | Should -Be $base
	}
	It '省略時は$script:binDirを基準にすること' {
		$saved = if (Test-Path 'Variable:Script:binDir') { $script:binDir } else { $null }
		try {
			$script:binDir = Join-Path $TestDrive 'bin'
			Get-FfmpegBinDir | Should -Be (Get-FfmpegBinDir -BaseDir (Join-Path $TestDrive 'bin'))
		} finally { if ($null -eq $saved) { Remove-Variable -Name binDir -Scope Script -ErrorAction SilentlyContinue } else { $script:binDir = $saved } }
	}
}

Describe 'Initialize-FfmpegBinDir' -Skip:$IsWindows {
	BeforeAll {
		# 偽物のffmpeg: バージョンを表示するだけのシェルスクリプト
		function script:New-FakeFfmpeg {
			Param ([String]$Path, [String]$Text)
			New-Item -ItemType Directory -Path (Split-Path $Path -Parent) -Force | Out-Null
			Set-Content -LiteralPath $Path -Value ("#!/bin/sh`necho `"{0}`"" -f $Text) -NoNewline
			& chmod a+x $Path
		}
	}
	BeforeEach {
		$script:ifBin = Join-Path $TestDrive ('bin{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:ifBin -Force | Out-Null
		$script:ifDir = Get-FfmpegBinDir -BaseDir $script:ifBin
		Mock Write-Warning {}
	}
	It '配置先のディレクトリがなければ作成すること' {
		Initialize-FfmpegBinDir -BaseDir $script:ifBin | Out-Null
		Test-Path -LiteralPath $script:ifDir -PathType Container | Should -BeTrue
	}
	It '旧配置(bin直下)のffmpegがこの環境で起動できれば、ffmpeg・ffprobe・ffplayを配置先に引き継ぎ、旧配置を削除すること' {
		foreach ($n in 'ffmpeg', 'ffprobe', 'ffplay') { New-FakeFfmpeg -Path (Join-Path $script:ifBin $n) -Text "$n version 7.1" }
		$out = @(Initialize-FfmpegBinDir -BaseDir $script:ifBin)
		$out | Should -Contain ($script:msg.FfmpegLegacyMigrated -f $script:ifDir)
		$out | Should -Contain ($script:msg.FfmpegLegacyRemoved -f $script:ifBin)
		foreach ($n in 'ffmpeg', 'ffprobe', 'ffplay') {
			(& (Join-Path $script:ifDir $n)) | Should -Be "$n version 7.1"
			Test-Path -LiteralPath (Join-Path $script:ifBin $n) | Should -BeFalse
		}
		@(Get-ChildItem -LiteralPath $script:ifDir -Filter '*.tmp').Count | Should -Be 0
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '引き継ぎ済み(配置先にffmpeg・ffprobe・ffplayがある)で旧配置が残っていれば、旧配置を削除し、配置先のものは変えないこと' {
		foreach ($n in 'ffmpeg', 'ffprobe', 'ffplay') {
			New-FakeFfmpeg -Path (Join-Path $script:ifBin $n) -Text "$n version old"
			New-FakeFfmpeg -Path (Join-Path $script:ifDir $n) -Text "$n version new"
		}
		$out = @(Initialize-FfmpegBinDir -BaseDir $script:ifBin)
		$out | Should -Not -Contain ($script:msg.FfmpegLegacyMigrated -f $script:ifDir)
		$out | Should -Contain ($script:msg.FfmpegLegacyRemoved -f $script:ifBin)
		foreach ($n in 'ffmpeg', 'ffprobe', 'ffplay') {
			Test-Path -LiteralPath (Join-Path $script:ifBin $n) | Should -BeFalse
			(& (Join-Path $script:ifDir $n)) | Should -Be "$n version new"
		}
	}
	It '旧配置を削除しても、bin直下のyt-dlpは残すこと' {
		foreach ($n in 'ffmpeg', 'ffprobe', 'ffplay') { New-FakeFfmpeg -Path (Join-Path $script:ifBin $n) -Text "$n version 7.1" }
		New-FakeFfmpeg -Path (Join-Path $script:ifBin 'yt-dlp') -Text '2025.02.03'
		Initialize-FfmpegBinDir -BaseDir $script:ifBin | Out-Null
		@(Get-ChildItem -LiteralPath $script:ifBin -File).Name | Should -Be @('yt-dlp')
		(& (Join-Path $script:ifBin 'yt-dlp')) | Should -Be '2025.02.03'
	}
	It '旧配置にffplayがなくても、警告せずにffmpeg・ffprobeを引き継いで、旧配置を削除すること' {
		foreach ($n in 'ffmpeg', 'ffprobe') { New-FakeFfmpeg -Path (Join-Path $script:ifBin $n) -Text "$n version 7.1" }
		$out = @(Initialize-FfmpegBinDir -BaseDir $script:ifBin)
		$out | Should -Contain ($script:msg.FfmpegLegacyRemoved -f $script:ifBin)
		@(Get-ChildItem -LiteralPath $script:ifBin -File).Count | Should -Be 0
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '旧配置のファイルを削除できなければ、警告せず、削除したとも表示しないこと' {
		foreach ($n in 'ffmpeg', 'ffprobe') { New-FakeFfmpeg -Path (Join-Path $script:ifBin $n) -Text "$n version 7.1" }
		# * 対象外の削除(入れ替えに使った一時ファイルなど)は、本来のRemove-Itemで行う
		# * Pester 5では、モジュール名付きの呼び出し(Microsoft.PowerShell.Management\Remove-Item)もMockに戻ってきて無限に呼び出すため、コマンドレットそのものを取得して呼ぶ
		$realRemoveItem = Get-Command -Name Remove-Item -CommandType Cmdlet
		Mock Remove-Item { & $realRemoveItem @PesterBoundParameters }
		Mock Remove-Item { throw 'in use' } -ParameterFilter { $LiteralPath -eq (Join-Path $script:ifBin 'ffprobe') }
		$out = @(Initialize-FfmpegBinDir -BaseDir $script:ifBin)
		$out | Should -Not -Contain ($script:msg.FfmpegLegacyRemoved -f $script:ifBin)
		Should -Invoke Write-Warning -Times 0 -Exactly
		Test-Path -LiteralPath (Join-Path $script:ifBin 'ffmpeg') | Should -BeFalse
		Test-Path -LiteralPath (Join-Path $script:ifBin 'ffprobe') | Should -BeTrue
	}
	It '配置先のffmpegが起動できなければ、旧配置を削除しないこと' {
		foreach ($n in 'ffmpeg', 'ffprobe', 'ffplay') { New-FakeFfmpeg -Path (Join-Path $script:ifBin $n) -Text "$n version old" }
		New-Item -ItemType Directory -Path $script:ifDir -Force | Out-Null
		Set-Content -LiteralPath (Join-Path $script:ifDir 'ffmpeg') -Value "#!/nonexistent/interpreter`n" -NoNewline
		& chmod a+x (Join-Path $script:ifDir 'ffmpeg')
		$out = @(Initialize-FfmpegBinDir -BaseDir $script:ifBin)
		$out | Should -Not -Contain ($script:msg.FfmpegLegacyRemoved -f $script:ifBin)
		foreach ($n in 'ffmpeg', 'ffprobe', 'ffplay') { Test-Path -LiteralPath (Join-Path $script:ifBin $n) | Should -BeTrue }
	}
	It '旧配置のffmpegが起動できなければ(別OS・別アーキテクチャ用など)、コピーしないこと' {
		New-Item -ItemType Directory -Path $script:ifBin -Force | Out-Null
		Set-Content -LiteralPath (Join-Path $script:ifBin 'ffmpeg') -Value "#!/nonexistent/interpreter`n" -NoNewline
		& chmod a+x (Join-Path $script:ifBin 'ffmpeg')
		New-FakeFfmpeg -Path (Join-Path $script:ifBin 'ffprobe') -Text 'ffprobe version 7.1'
		Initialize-FfmpegBinDir -BaseDir $script:ifBin | Out-Null
		Test-Path -LiteralPath (Join-Path $script:ifDir 'ffmpeg') | Should -BeFalse
		Test-Path -LiteralPath (Join-Path $script:ifDir 'ffprobe') | Should -BeFalse
		Test-Path -LiteralPath (Join-Path $script:ifBin 'ffmpeg') | Should -BeTrue
		Test-Path -LiteralPath (Join-Path $script:ifBin 'ffprobe') | Should -BeTrue
	}
	It '配置先にすでにffmpegがあれば、旧配置のもので上書きしないこと' {
		New-FakeFfmpeg -Path (Join-Path $script:ifBin 'ffmpeg') -Text 'ffmpeg version old'
		New-FakeFfmpeg -Path (Join-Path $script:ifDir 'ffmpeg') -Text 'ffmpeg version new'
		Initialize-FfmpegBinDir -BaseDir $script:ifBin | Out-Null
		(& (Join-Path $script:ifDir 'ffmpeg')) | Should -Be 'ffmpeg version new'
	}
	It '旧配置にffmpegがなければ、何もコピーしないこと' {
		Initialize-FfmpegBinDir -BaseDir $script:ifBin | Out-Null
		@(Get-ChildItem -LiteralPath $script:ifDir).Count | Should -Be 0
	}
}

Describe 'Get-YtdlBinDir / Get-YtdlPluginDir' {
	It 'yt-dlpの配置先は、ffmpegと同じbinの下のOS名-アーキテクチャ名のディレクトリであること' {
		$base = Join-Path $TestDrive 'bin'
		Get-YtdlBinDir -BaseDir $base | Should -Be (Get-FfmpegBinDir -BaseDir $base)
		Split-Path -Parent (Get-YtdlBinDir -BaseDir $base) | Should -Be $base
	}
	It '省略時は$script:binDirを基準にすること' {
		$saved = if (Test-Path 'Variable:Script:binDir') { $script:binDir } else { $null }
		try {
			$script:binDir = Join-Path $TestDrive 'bin'
			Get-YtdlBinDir | Should -Be (Get-YtdlBinDir -BaseDir (Join-Path $TestDrive 'bin'))
			Get-YtdlPluginDir | Should -Be (Join-Path (Join-Path $TestDrive 'bin') 'yt-dlp-plugins')
		} finally { if ($null -eq $saved) { Remove-Variable -Name binDir -Scope Script -ErrorAction SilentlyContinue } else { $script:binDir = $saved } }
	}
	It 'プラグインのディレクトリは、配置先ではなくbin直下のyt-dlp-pluginsであること' {
		$base = Join-Path $TestDrive 'bin'
		Get-YtdlPluginDir -BaseDir $base | Should -Be (Join-Path $base 'yt-dlp-plugins')
	}
}

Describe 'Get-YtdlPluginArgument' {
	BeforeAll {
		$script:gpSaved = @{}
		foreach ($n in 'binDir', 'preferredYoutubedl') { $script:gpSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' } }
		$script:binDir = Join-Path $TestDrive 'bin'
		$script:gpPluginDir = Join-Path $script:binDir 'yt-dlp-plugins'
	}
	AfterAll {
		foreach ($n in $script:gpSaved.Keys) {
			if ($script:gpSaved[$n] -is [String] -and $script:gpSaved[$n] -eq '__unset__') { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:gpSaved[$n] }
		}
	}
	It '<Kind>では、既定の探索先を外し、bin直下のyt-dlp-pluginsだけを渡す引数を返すこと' -ForEach @(@{ Kind = 'yt-dlp' }, @{ Kind = 'yt-dlp-nightly' }) {
		$script:preferredYoutubedl = $Kind
		@(Get-YtdlPluginArgument) | Should -Be @('--no-plugin-dirs', '--plugin-dirs', $script:gpPluginDir)
		@(Get-YtdlPluginArgument -AsCommandLine) | Should -Be @('--no-plugin-dirs', ('--plugin-dirs "{0}"' -f $script:gpPluginDir))
	}
	It '<Kind>では、何も返さないこと' -ForEach @(@{ Kind = 'ytdl-patched' }, @{ Kind = '' }) {
		$script:preferredYoutubedl = $Kind
		@(Get-YtdlPluginArgument).Count | Should -Be 0
		@(Get-YtdlPluginArgument -AsCommandLine).Count | Should -Be 0
	}
}

Describe 'Remove-ObsoleteYtdlPlugin' {
	BeforeEach {
		$script:opBin = Join-Path $TestDrive ('bin{0}' -f [Guid]::NewGuid().ToString('N'))
		$script:opPath = Join-Path $script:opBin 'yt-dlp-plugins/tver/yt_dlp_plugins/extractor/tver.py'
		New-Item -ItemType Directory -Path (Split-Path $script:opPath -Parent) -Force | Out-Null
		$script:opText = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '../settings/tver.py.3.3.9.txt')).Replace("`r`n", "`n")
	}
	It 'v3.3.9に同梱していたtver.pyは、改行コードが<Name>でも削除して知らせ、ほかのプラグインは残すこと' -ForEach @(@{ Name = 'LF' ; Newline = "`n" }, @{ Name = 'CRLF' ; Newline = "`r`n" }) {
		[IO.File]::WriteAllText($script:opPath, $script:opText.Replace("`n", $Newline))
		$other = Join-Path (Split-Path $script:opPath -Parent) 'other.py'
		Set-Content -LiteralPath $other -Value 'x'
		Remove-ObsoleteYtdlPlugin -BaseDir $script:opBin | Should -Be ($script:msg.YtdlPluginRemoved -f (Join-Path (Get-YtdlPluginDir -BaseDir $script:opBin) 'tver/yt_dlp_plugins/extractor/tver.py'))
		$script:opPath | Should -Not -Exist
		$other | Should -Exist
		Remove-ObsoleteYtdlPlugin -BaseDir $script:opBin | Should -BeNullOrEmpty
	}
	It '利用者が書き換えたtver.pyは、削除しないこと' {
		[IO.File]::WriteAllText($script:opPath, $script:opText + "# my change`n")
		Remove-ObsoleteYtdlPlugin -BaseDir $script:opBin | Should -BeNullOrEmpty
		$script:opPath | Should -Exist
	}
	It '起動時に呼び出すこと' {
		(Get-Content -LiteralPath (Join-Path $PSScriptRoot '../../src/functions/initialize.ps1')) | Should -Contain 'Remove-ObsoleteYtdlPlugin'
	}
}

Describe 'Initialize-YtdlBinDir' -Skip:$IsWindows {
	BeforeAll {
		# 偽物のyt-dlp: バージョンを表示するだけのシェルスクリプト
		function script:New-FakeYtdlBin {
			Param ([String]$Path, [String]$Version)
			New-Item -ItemType Directory -Path (Split-Path $Path -Parent) -Force | Out-Null
			Set-Content -LiteralPath $Path -Value ("#!/bin/sh`necho `"{0}`"" -f $Version) -NoNewline
			& chmod a+x $Path
		}
		# 実行権限はあるが起動できないファイル(存在しないインタプリタを指すshebang)
		function script:New-BrokenYtdlBin {
			Param ([String]$Path)
			New-Item -ItemType Directory -Path (Split-Path $Path -Parent) -Force | Out-Null
			Set-Content -LiteralPath $Path -Value "#!/nonexistent/interpreter`n" -NoNewline
			& chmod a+x $Path
		}
	}
	BeforeEach {
		$script:iyBin = Join-Path $TestDrive ('bin{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:iyBin -Force | Out-Null
		$script:iyDir = Get-YtdlBinDir -BaseDir $script:iyBin
		$script:iyLegacy = Join-Path $script:iyBin 'yt-dlp'
		$script:iyNew = Join-Path $script:iyDir 'yt-dlp'
		Mock Write-Warning {}
	}
	It '配置先のディレクトリがなければ作成すること' {
		Initialize-YtdlBinDir -BaseDir $script:iyBin | Out-Null
		Test-Path -LiteralPath $script:iyDir -PathType Container | Should -BeTrue
	}
	It '旧配置(bin直下)のyt-dlpがこの環境で起動できれば、配置先に引き継ぎ、旧配置を削除すること' {
		New-FakeYtdlBin -Path $script:iyLegacy -Version '2025.01.01'
		$out = @(Initialize-YtdlBinDir -BaseDir $script:iyBin)
		$out | Should -Contain ($script:msg.YtdlLegacyMigrated -f $script:iyDir)
		$out | Should -Contain ($script:msg.YtdlLegacyRemoved -f $script:iyBin)
		(& $script:iyNew --version) | Should -Be '2025.01.01'
		Test-Path -LiteralPath $script:iyLegacy | Should -BeFalse
		@(Get-ChildItem -LiteralPath $script:iyDir -Filter '*.tmp').Count | Should -Be 0
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '引き継ぎ済みで旧配置が残っていれば、旧配置を削除し、配置先のものは変えないこと' {
		New-FakeYtdlBin -Path $script:iyLegacy -Version 'old'
		New-FakeYtdlBin -Path $script:iyNew -Version 'new'
		$out = @(Initialize-YtdlBinDir -BaseDir $script:iyBin)
		$out | Should -Not -Contain ($script:msg.YtdlLegacyMigrated -f $script:iyDir)
		$out | Should -Contain ($script:msg.YtdlLegacyRemoved -f $script:iyBin)
		Test-Path -LiteralPath $script:iyLegacy | Should -BeFalse
		(& $script:iyNew --version) | Should -Be 'new'
	}
	It '旧配置を削除しても、bin直下のプラグインのディレクトリは残すこと' {
		New-FakeYtdlBin -Path $script:iyLegacy -Version '2025.01.01'
		$plugin = Join-Path (Get-YtdlPluginDir -BaseDir $script:iyBin) 'tver/yt_dlp_plugins/extractor/tver.py'
		New-Item -ItemType Directory -Path (Split-Path $plugin -Parent) -Force | Out-Null
		Set-Content -LiteralPath $plugin -Value '# plugin' -NoNewline
		Initialize-YtdlBinDir -BaseDir $script:iyBin | Out-Null
		Test-Path -LiteralPath $plugin -PathType Leaf | Should -BeTrue
	}
	It '旧配置のyt-dlpが起動できなければ(別OS・別アーキテクチャ用など)、引き継がず、旧配置も残すこと' {
		New-BrokenYtdlBin -Path $script:iyLegacy
		$out = @(Initialize-YtdlBinDir -BaseDir $script:iyBin)
		$out.Count | Should -Be 0
		Test-Path -LiteralPath $script:iyNew | Should -BeFalse
		Test-Path -LiteralPath $script:iyLegacy | Should -BeTrue
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '配置先のyt-dlpが起動できなければ、旧配置を削除しないこと' {
		New-FakeYtdlBin -Path $script:iyLegacy -Version 'old'
		New-BrokenYtdlBin -Path $script:iyNew
		$out = @(Initialize-YtdlBinDir -BaseDir $script:iyBin)
		$out | Should -Not -Contain ($script:msg.YtdlLegacyRemoved -f $script:iyBin)
		Test-Path -LiteralPath $script:iyLegacy | Should -BeTrue
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '旧配置を削除できなくても、警告せず、削除したとも表示しないこと' {
		New-FakeYtdlBin -Path $script:iyLegacy -Version '2025.01.01'
		# * 対象外の削除(入れ替えに使った一時ファイルなど)は、本来のRemove-Itemで行う
		# * Pester 5では、モジュール名付きの呼び出し(Microsoft.PowerShell.Management\Remove-Item)もMockに戻ってきて無限に呼び出すため、コマンドレットそのものを取得して呼ぶ
		$realRemoveItem = Get-Command -Name Remove-Item -CommandType Cmdlet
		Mock Remove-Item { & $realRemoveItem @PesterBoundParameters }
		Mock Remove-Item { throw 'in use' } -ParameterFilter { $LiteralPath -eq $script:iyLegacy }
		$out = @(Initialize-YtdlBinDir -BaseDir $script:iyBin)
		$out | Should -Not -Contain ($script:msg.YtdlLegacyRemoved -f $script:iyBin)
		Should -Invoke Write-Warning -Times 0 -Exactly
		Test-Path -LiteralPath $script:iyLegacy | Should -BeTrue
	}
	It '旧配置にyt-dlpがなければ、何もしないこと' {
		@(Initialize-YtdlBinDir -BaseDir $script:iyBin).Count | Should -Be 0
		@(Get-ChildItem -LiteralPath $script:iyDir).Count | Should -Be 0
	}
}

# endregion ffmpegの配置先

# region ディスク空き容量

#----------------------------------------------------------------------
# ディレクトリの空き容量確認(MB)
# * Windowsの分岐(Get-CimInstance / dir)は実環境が必要なため、Linux/macOS(df)の分岐のみ検証する
#----------------------------------------------------------------------
Describe 'Get-RemainingCapacity' -Skip:$IsWindows {
	BeforeEach {
		Mock Write-Information {}
		$script:dfHeader = 'Filesystem 1024-blocks Used Available Capacity Mounted on'
	}
	It 'dfの空き容量(KB)をMBに換算して返すこと' {
		Mock df { $script:dfHeader ; '/dev/disk1 1000000 488000 512000 49% /' }
		Get-RemainingCapacity -targetDir '/tmp' | Should -Be 500
		Should -Invoke df -Times 1 -Exactly
		Should -Invoke Write-Information -Times 0 -Exactly
	}
	It '戻り値はInt64であること' {
		Mock df { $script:dfHeader ; '/dev/disk1 1000000 488000 1536000 49% /' }
		$result = Get-RemainingCapacity -targetDir '/tmp'
		$result | Should -BeOfType [Int64]
		$result | Should -Be 1500
	}
	It 'パイプラインでディレクトリを渡せること' {
		Mock df { $script:dfHeader ; '/dev/disk1 1000000 488000 512000 49% /' }
		'/tmp' | Get-RemainingCapacity | Should -Be 500
	}
	It '実在するディレクトリでは、正の値が返ること' {
		Get-RemainingCapacity -targetDir $TestDrive | Should -BeGreaterThan 0
	}
	It 'macOSでも1024バイト単位になるように、dfに-kを付けること。「$」や空白を含むディレクトリも、そのまま調べられること' {
		Mock df { $script:dfHeader ; '/dev/disk1 1000000 488000 512000 49% /' }
		Get-RemainingCapacity -targetDir '/tmp/$HOME x' | Should -Be 500
		Should -Invoke df -Times 1 -Exactly -ParameterFilter { ($args[0] -ceq '-Pk') -and ($args[1] -ceq '/tmp/$HOME x') }
	}
	It '取得に失敗したときは、容量不明のメッセージを表示し、十分に大きい値(約9.5GB)を返すこと' {
		Mock df { throw 'df failed' }
		Get-RemainingCapacity -targetDir '/tmp' | Should -BeGreaterThan 9000
		Should -Invoke Write-Information -Times 1 -Exactly
	}
}

Describe 'Get-RemainingCapacity(Windows)' -Skip:(-not $IsWindows) {
	BeforeEach {
		Mock Write-Information {}
	}
	It 'ドライブレターのパスでは、そのドライブの空き容量(バイト)をMBに換算して返すこと' {
		Mock Get-CimInstance { [PSCustomObject]@{ FreeSpace = 5368709120 } }	# 5GB
		Get-RemainingCapacity -targetDir 'C:\Users\test' | Should -Be 5120
		Should -Invoke Get-CimInstance -Times 1 -Exactly -ParameterFilter { ($ClassName -eq 'Win32_LogicalDisk' -or $args -contains 'Win32_LogicalDisk') -and ($Filter -eq "DeviceID='C:'") }
		Should -Invoke Write-Information -Times 0 -Exactly
	}
	It 'ドライブレターは大文字小文字を問わず、ネットワークドライブ(Z:)でも先頭2文字で判定すること' {
		Mock Get-CimInstance { [PSCustomObject]@{ FreeSpace = 1073741824 } }	# 1GB
		Get-RemainingCapacity -targetDir 'z:\video' | Should -Be 1024
		Should -Invoke Get-CimInstance -Times 1 -Exactly -ParameterFilter { $Filter -eq "DeviceID='z:'" }
	}
	It '戻り値はInt64であること' {
		Mock Get-CimInstance { [PSCustomObject]@{ FreeSpace = 3221225472 } }
		Get-RemainingCapacity -targetDir 'C:\' | Should -BeOfType [Int64]
	}
	It 'UNCパスでは、\\サーバー\共有 の部分だけをdirに渡し、最終行の空きバイト数をMBに換算して返すこと' {
		Mock cmd { '' ; '               5 個のファイル        1,234 バイト' ; '               2 個のディレクトリ  1,073,741,824 バイトの空き領域' }
		Get-RemainingCapacity -targetDir '\\server\share\sub\dir' | Should -Be 1024
		Should -Invoke cmd -Times 1 -Exactly -ParameterFilter { $args -contains '\\server\share' }
	}
	It 'ドライブレターでもUNCでもないパスでは、容量不明のメッセージを表示し、十分に大きい値を返すこと' {
		Get-RemainingCapacity -targetDir 'relative\path' | Should -BeGreaterThan 9000
		Should -Invoke Write-Information -Times 1 -Exactly
	}
	It '取得に失敗したときは、容量不明のメッセージを表示し、十分に大きい値を返すこと' {
		Mock Get-CimInstance { throw 'CIM failed' }
		Get-RemainingCapacity -targetDir 'C:\' | Should -BeGreaterThan 9000
		Should -Invoke Write-Information -Times 1 -Exactly
	}
}

# endregion ディスク空き容量

# region トースト通知

Describe 'トースト通知' {
	BeforeAll {
		$script:tstNames = 'disableToastNotification', 'appName', 'toastAppLogo', 'appID'
		$script:tst = @{}
		foreach ($n in $script:tstNames) { $script:tst[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' } }
		$script:tstPath = $env:PATH
		$script:tstLog = $env:TOAST_LOG
		$script:tstSep = [IO.Path]::PathSeparator
		# * 通知を出す外部コマンド(notify-send/osascript)の代わりに、受け取った内容をログに書き出すだけの偽物を使う
		function script:New-FakeToastCommand {
			Param ([String]$Dir, [String]$Name, [String]$Body)
			New-Item -ItemType Directory -Path $Dir -Force | Out-Null
			$path = Join-Path $Dir $Name
			Set-Content -LiteralPath $path -Value ("#!/bin/sh`n{0}`n" -f $Body) -NoNewline
			& chmod a+x $path
		}
	}
	AfterAll {
		$env:PATH = $script:tstPath
		$env:TOAST_LOG = $script:tstLog
		foreach ($n in $script:tstNames) {
			if ($script:tst[$n] -is [String] -and $script:tst[$n] -eq '__unset__') { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:tst[$n] }
		}
	}
	BeforeEach {
		$script:disableToastNotification = $false
		$script:appName = 'TVerRecTest'
		$script:toastAppLogo = 'C:\logo.png'
		$script:appID = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
		$script:tstDir = Join-Path $TestDrive ('toast{0}' -f [Guid]::NewGuid().ToString('N'))
		$env:TOAST_LOG = Join-Path $TestDrive ('toast{0}.log' -f [Guid]::NewGuid().ToString('N'))
	}
	AfterEach { $env:PATH = $script:tstPath }

	Context 'Linux' -Skip:(-not $IsLinux) {
		BeforeEach {
			New-FakeToastCommand -Dir $script:tstDir -Name 'notify-send' -Body 'printf "%s\n" "$@" >> "$TOAST_LOG"'
			$env:PATH = '{0}{1}{2}' -f $script:tstDir, $script:tstSep, $script:tstPath
		}
		It 'Show-GeneralToastは、アプリ名・表示時間・ロゴ・本文2つをnotify-sendに渡すこと' {
			Show-GeneralToast -text1 'タイトル' -text2 '本文'
			@(Get-Content -LiteralPath $env:TOAST_LOG) | Should -Be @('-a', 'TVerRecTest', '-t', '5000', '-i', 'C:\logo.png', 'タイトル', '本文')
		}
		It 'Show-ProgressToastとShow-ProgressToast2Rowも、本文をnotify-sendに渡すこと' {
			Show-ProgressToast -text1 '処理中' -text2 '詳細' -workDetail '作業' -tag 't1' -group 'g1'
			Show-ProgressToast2Row -text1 '処理中2' -text2 '詳細2' -detail1 'a' -detail2 'b' -tag 't2' -group 'g2'
			$lines = @(Get-Content -LiteralPath $env:TOAST_LOG)
			$lines | Should -Contain '処理中'
			$lines | Should -Contain '詳細'
			$lines | Should -Contain '処理中2'
			$lines | Should -Contain '詳細2'
		}
		It '進捗の更新(Update-ProgressToast/2Row)では、notify-sendを呼ばないこと' {
			Update-ProgressToast -title 'x' -rate '0.5' -leftText 'l' -rightText 'r' -tag 't1' -group 'g1'
			Update-ProgressToast2Row -title1 'x' -rate1 '0.5' -leftText1 'l' -rightText1 '90' -title2 'y' -rate2 '1' -leftText2 'l' -rightText2 '0' -tag 't2' -group 'g2'
			Test-Path -LiteralPath $env:TOAST_LOG | Should -BeFalse
		}
		It 'トースト通知が無効なら、どの関数でもnotify-sendを呼ばないこと' {
			$script:disableToastNotification = $true
			Show-GeneralToast -text1 'a'
			Show-ProgressToast -text1 'a' -tag 't' -group 'g'
			Show-ProgressToast2Row -text1 'a' -tag 't' -group 'g'
			Update-ProgressToast -rate '0.1' -tag 't' -group 'g'
			Update-ProgressToast2Row -rate1 '0.1' -rate2 '0.2' -tag 't' -group 'g'
			Test-Path -LiteralPath $env:TOAST_LOG | Should -BeFalse
		}
		It 'Update-ProgressToastは、-WhatIfでは何もしないこと' {
			{ Update-ProgressToast -rate '0.1' -tag 't' -group 'g' -WhatIf } | Should -Not -Throw
			{ Update-ProgressToast2Row -rate1 '0.1' -rate2 '0.2' -tag 't' -group 'g' -WhatIf } | Should -Not -Throw
		}
		It 'notify-sendがない環境でも、例外にならないこと' {
			New-Item -ItemType Directory -Path (Join-Path $script:tstDir 'empty') -Force | Out-Null
			$env:PATH = Join-Path $script:tstDir 'empty'
			{ Show-GeneralToast -text1 'a' } | Should -Not -Throw
			{ Show-ProgressToast -text1 'a' -tag 't' -group 'g' } | Should -Not -Throw
			{ Show-ProgressToast2Row -text1 'a' -tag 't' -group 'g' } | Should -Not -Throw
			Test-Path -LiteralPath $env:TOAST_LOG | Should -BeFalse
		}
	}

	Context 'macOS' -Skip:(-not $IsMacOS) {
		BeforeEach {
			New-FakeToastCommand -Dir $script:tstDir -Name 'osascript' -Body 'cat >> "$TOAST_LOG"'
			$env:PATH = '{0}{1}{2}' -f $script:tstDir, $script:tstSep, $script:tstPath
		}
		It 'Show-GeneralToastは、通知用のAppleScriptを標準入力でosascriptに渡すこと' {
			Show-GeneralToast -text1 'タイトル' -text2 '本文'
			(Get-Content -LiteralPath $env:TOAST_LOG -Raw).Trim() | Should -Be 'display notification "本文" with title "TVerRecTest" subtitle "タイトル" sound name "Blow"'
		}
		It 'Show-ProgressToastとShow-ProgressToast2Rowも、同じ形式で通知すること' {
			Show-ProgressToast -text1 '処理中' -text2 '詳細' -tag 't1' -group 'g1'
			Show-ProgressToast2Row -text1 '処理中2' -text2 '詳細2' -tag 't2' -group 'g2'
			$log = Get-Content -LiteralPath $env:TOAST_LOG -Raw
			$log | Should -Match 'display notification "詳細" with title "TVerRecTest" subtitle "処理中"'
			$log | Should -Match 'display notification "詳細2" with title "TVerRecTest" subtitle "処理中2"'
		}
		It '進捗の更新では、osascriptを呼ばないこと' {
			Update-ProgressToast -rate '0.5' -tag 't1' -group 'g1'
			Update-ProgressToast2Row -rate1 '0.5' -rightText1 '90' -rate2 '1' -rightText2 '0' -tag 't2' -group 'g2'
			Test-Path -LiteralPath $env:TOAST_LOG | Should -BeFalse
		}
		It 'トースト通知が無効なら、osascriptを呼ばないこと' {
			$script:disableToastNotification = $true
			Show-GeneralToast -text1 'a'
			Show-ProgressToast -text1 'a' -tag 't' -group 'g'
			Show-ProgressToast2Row -text1 'a' -tag 't' -group 'g'
			Test-Path -LiteralPath $env:TOAST_LOG | Should -BeFalse
		}
		It 'osascriptがない環境でも、例外にならないこと' {
			New-Item -ItemType Directory -Path (Join-Path $script:tstDir 'empty') -Force | Out-Null
			$env:PATH = Join-Path $script:tstDir 'empty'
			{ Show-GeneralToast -text1 'a' } | Should -Not -Throw
			{ Show-ProgressToast -text1 'a' -tag 't' -group 'g' } | Should -Not -Throw
			{ Show-ProgressToast2Row -text1 'a' -tag 't' -group 'g' } | Should -Not -Throw
		}
	}

	Context 'Windows' -Skip:(-not $IsWindows) {
		BeforeAll {
			# * CIのような非対話の環境では通知を出せない場合があるため、実際に出せるかを先に確認し、出せなければこのContextのテストはスキップする
			$script:toastUsable = $false
			try {
				$xml = [Windows.Data.Xml.Dom.XmlDocument]::new()
				$xml.LoadXml('<toast><visual><binding template="ToastGeneric"><text>probe</text></binding></visual></toast>')
				[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe').Show([Windows.UI.Notifications.ToastNotification]::new($xml))
				$script:toastUsable = $true
			} catch { Write-Host ('　Windowsのトースト通知を出せない環境のため、スキップします: {0}' -f $_.Exception.Message) }
		}
		It 'Show-GeneralToastは、例外にならないこと(音あり・音なし)' {
			if (!$script:toastUsable) { Set-ItResult -Skipped -Because 'トースト通知を出せない環境' ; return }
			{ Show-GeneralToast -text1 'タイトル' -text2 '本文' } | Should -Not -Throw
			{ Show-GeneralToast -text1 'タイトル' -text2 '本文' -duration 'Long' -silent $true } | Should -Not -Throw
		}
		It 'Show-ProgressToastとUpdate-ProgressToastは、例外にならないこと' {
			if (!$script:toastUsable) { Set-ItResult -Skipped -Because 'トースト通知を出せない環境' ; return }
			{ Show-ProgressToast -text1 '処理中' -text2 '詳細' -workDetail '作業' -tag 'tstp1' -group 'tstg' -silent $true } | Should -Not -Throw
			{ Update-ProgressToast -title '作業' -rate '0.5' -leftText '左' -rightText '右' -tag 'tstp1' -group 'tstg' } | Should -Not -Throw
		}
		It 'Show-ProgressToast2RowとUpdate-ProgressToast2Rowは、例外にならないこと(残り時間・完了の表示を含む)' {
			if (!$script:toastUsable) { Set-ItResult -Skipped -Because 'トースト通知を出せない環境' ; return }
			{ Show-ProgressToast2Row -text1 '処理中' -text2 '詳細' -detail1 '1行目' -detail2 '2行目' -tag 'tstp2' -group 'tstg' -silent $true } | Should -Not -Throw
			{ Update-ProgressToast2Row -title1 '1' -rate1 '0.5' -leftText1 '左' -rightText1 '90' -title2 '2' -rate2 '1' -leftText2 '左' -rightText2 '0' -tag 'tstp2' -group 'tstg' } | Should -Not -Throw
			{ Update-ProgressToast2Row -rate1 '0.5' -rightText1 '' -rate2 '1' -rightText2 '' -tag 'tstp2' -group 'tstg' } | Should -Not -Throw
		}
		It 'トースト通知が無効なら、例外にならず何もしないこと' {
			$script:disableToastNotification = $true
			{ Show-GeneralToast -text1 'a' } | Should -Not -Throw
			{ Show-ProgressToast -text1 'a' -tag 't' -group 'g' } | Should -Not -Throw
			{ Update-ProgressToast -rate '0.1' -tag 't' -group 'g' } | Should -Not -Throw
			{ Show-ProgressToast2Row -text1 'a' -tag 't' -group 'g' } | Should -Not -Throw
			{ Update-ProgressToast2Row -rate1 '0.1' -rate2 '0.2' -tag 't' -group 'g' } | Should -Not -Throw
		}
	}
}

Describe 'Update-ProgressToast2Row(残り時間と完了の表示の組み合わせ)' -Skip:$IsWindows {
	BeforeAll { $script:t2Saved = if (Test-Path Variable:Script:disableToastNotification) { $script:disableToastNotification } else { '__unset__' } }
	AfterAll {
		if ($script:t2Saved -is [String] -and $script:t2Saved -eq '__unset__') { Remove-Variable -Name disableToastNotification -Scope Script -ErrorAction SilentlyContinue }
		else { $script:disableToastNotification = $script:t2Saved }
	}
	It '上段が完了(0)、下段が残り時間でも、逆でも、例外にならないこと' {
		$script:disableToastNotification = $false
		{ Update-ProgressToast2Row -rate1 '1' -rightText1 '0' -rate2 '0.5' -rightText2 '90' -tag 't' -group 'g' } | Should -Not -Throw
		{ Update-ProgressToast2Row -rate1 '0.5' -rightText1 '90' -rate2 '1' -rightText2 '0' -tag 't' -group 'g' } | Should -Not -Throw
		{ Update-ProgressToast2Row -rate1 '0.5' -rightText1 '' -rate2 '0.5' -rightText2 '' -tag 't' -group 'g' } | Should -Not -Throw
	}
}

# endregion トースト通知

#----------------------------------------------------------------------
# 直し方つきのエラー
#----------------------------------------------------------------------
Describe '直し方つきのエラー' {
	It '場所・直し方・Wikiのリンクを順に付け、複数行の直し方は字下げすること' {
		$err = New-GuidedError -Message '見出し' -Location '/a/b' -Fix "1行目`n2行目" -WikiPage '基本的な設定'
		$lines = $err.Exception.Message -split "`n"
		$lines[0] | Should -Be '見出し'
		$lines[1] | Should -Be ('　　{0}: /a/b' -f $script:msg.GuideLocation)
		$lines[2] | Should -Be ('　　{0}: 1行目' -f $script:msg.GuideFix)
		$lines[3] | Should -Be '　　　2行目'
		$lines[4] | Should -Be ('　　{0}: https://github.com/dongaba/TVerRec/wiki/{1}' -f $script:msg.GuideWiki, [Uri]::EscapeDataString('基本的な設定'))
	}
	It '場所とWikiのページを省略すると、その行を出さないこと' {
		$err = New-GuidedError -Message '見出し' -Fix '直し方'
		@($err.Exception.Message -split "`n").Count | Should -Be 2
	}
	It 'throwして再スローしても直し方つきのエラーと判定し、通常の例外とは区別すること' {
		try { try { throw (New-GuidedError -Message '見出し' -Fix '直し方') } catch { throw } } catch { $guided = $_ }
		try { throw '通常' } catch { $normal = $_ }
		Test-GuidedError $guided | Should -BeTrue
		Test-GuidedError $normal | Should -BeFalse
	}
	It 'pwshで終了したとき、ソースコードの位置を付けずメッセージだけを1回表示すること' {
		$file = Join-Path $TestDrive 'guided.ps1'
		Set-Content -LiteralPath $file -Value @(
			(". '{0}'" -f (Convert-Path (Join-Path $PSScriptRoot '../../src/functions/common_error_functions.ps1')))
			"`$script:msg = [PSCustomObject]@{ GuideLocation = 'L' ; GuideFix = 'F' ; GuideWiki = 'W' }"
			"try { throw (New-GuidedError -Message 'HEADLINE' -Fix 'FIX') } catch { throw }"
		)
		$out = (& ([Environment]::ProcessPath) -NoProfile -File $file 2>&1 | Out-String)
		$LASTEXITCODE | Should -Be 1
		[Regex]::Matches($out, 'HEADLINE').Count | Should -Be 1
		$out | Should -Not -Match 'guided\.ps1|Line \|'
	}
	It 'メッセージが全言語にそろっていること' {
		$langs = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../../resources/lang/messages.json') -Raw | ConvertFrom-Json
		foreach ($key in 'GuideLocation', 'GuideFix', 'GuideWiki', 'FixUserSettingWindows', 'FixUserSettingUnix', 'FixDirNotSpecified', 'FixDirNotExist', 'FixToolNotExist', 'FixTokenRetrieval', 'KeywordListEmpty', 'FixKeywordListEmpty') {
			foreach ($lang in $langs.PSObject.Properties) { $lang.Value.$key | Should -Not -BeNullOrEmpty -Because ('{0} {1}' -f $lang.Name, $key) }
		}
	}
	It 'キーワードがないときの直し方に、画面のボタンと同じ名前が書かれていること' {
		$langs = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../../resources/lang/messages.json') -Raw | ConvertFrom-Json
		foreach ($lang in $langs.PSObject.Properties) {
			$label = $lang.Value.btnKeywordOpen -replace '^\S+\s+', ''
			$lang.Value.FixKeywordListEmpty | Should -Match ([Regex]::Escape($label)) -Because $lang.Name
			# 自動で始めたループ実行は、終わらずにやり直すので、終わるとは書かない
			$lang.Value.KeywordListEmpty | Should -Not -Match '終了|Stopping' -Because $lang.Name
		}
	}
}

Describe 'Move-TempFileOver' {
	BeforeEach {
		$script:mvDir = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:mvDir -Force | Out-Null
		$script:mvPath = Join-Path $script:mvDir 'data.csv'
		$script:mvTemp = Join-Path $script:mvDir 'data.csv.x.tmp'
		$script:mvBak = Join-Path $script:mvDir 'data.csv.bak'
		[IO.File]::WriteAllText($script:mvPath, 'old')
		[IO.File]::WriteAllText($script:mvTemp, 'new')
		Mock Start-Sleep {}
	}
	It '置き換えて、元の内容を退避し、一時ファイルを残さないこと' {
		Move-TempFileOver -TempPath $script:mvTemp -Path $script:mvPath -BackupPath $script:mvBak
		[IO.File]::ReadAllText($script:mvPath) | Should -BeExactly 'new'
		[IO.File]::ReadAllText($script:mvBak) | Should -BeExactly 'old'
		Test-Path -LiteralPath $script:mvTemp | Should -BeFalse
	}
	It '退避先を省略すると、退避したファイルを残さないこと' {
		Move-TempFileOver -TempPath $script:mvTemp -Path $script:mvPath
		[IO.File]::ReadAllText($script:mvPath) | Should -BeExactly 'new'
		@(Get-ChildItem -LiteralPath $script:mvDir -Force).Name | Should -Be @('data.csv')
	}
	It '一時的な失敗なら、再試行で置き換えること(コピーでは上書きしない)' {
		$script:mvCount = 0
		Mock Invoke-FileReplace { $script:mvCount++ ; if ($script:mvCount -lt 3) { throw 'busy' } ; [IO.File]::Replace($TempPath, $Path, $BackupPath) }
		Mock Copy-FileContent {}
		Move-TempFileOver -TempPath $script:mvTemp -Path $script:mvPath -BackupPath $script:mvBak
		[IO.File]::ReadAllText($script:mvPath) | Should -BeExactly 'new'
		Should -Invoke Copy-FileContent -Times 0 -Exactly
	}
	Context '置き換えに対応しない環境' {
		BeforeEach { Mock Invoke-FileReplace { throw 'not supported' } }
		It 'コピーで上書きし、元の内容を退避すること' {
			Move-TempFileOver -TempPath $script:mvTemp -Path $script:mvPath -BackupPath $script:mvBak
			[IO.File]::ReadAllText($script:mvPath) | Should -BeExactly 'new'
			[IO.File]::ReadAllText($script:mvBak) | Should -BeExactly 'old'
			Test-Path -LiteralPath $script:mvTemp | Should -BeFalse
		}
		It '退避先を省略すると、退避したファイルを残さないこと' {
			Move-TempFileOver -TempPath $script:mvTemp -Path $script:mvPath
			[IO.File]::ReadAllText($script:mvPath) | Should -BeExactly 'new'
			@(Get-ChildItem -LiteralPath $script:mvDir -Force).Name | Should -Be @('data.csv')
		}
		It 'コピーが途中で失敗したら、元の内容に戻して例外にすること' {
			Mock Copy-FileContent {
				if ($SourcePath -like '*.tmp') { [IO.File]::WriteAllText($Path, 'broken') ; throw 'disk full' }
				[IO.File]::Copy($SourcePath, $Path, $true)
			}
			{ Move-TempFileOver -TempPath $script:mvTemp -Path $script:mvPath -BackupPath $script:mvBak } | Should -Throw 'disk full'
			[IO.File]::ReadAllText($script:mvPath) | Should -BeExactly 'old'
		}
	}
	It '置き換えの途中で元のファイルが退避先に移されたままになっても、新しい内容で作り直すこと' {
		Mock Invoke-FileReplace { if ([IO.File]::Exists($Path)) { [IO.File]::Move($Path, $BackupPath) } ; throw 'partial' }
		Move-TempFileOver -TempPath $script:mvTemp -Path $script:mvPath -BackupPath $script:mvBak
		[IO.File]::ReadAllText($script:mvPath) | Should -BeExactly 'new'
		[IO.File]::ReadAllText($script:mvBak) | Should -BeExactly 'old'
	}
}

Describe '各処理の開始・終了日時の表示' {
	It '<_>が、開始日時と終了日時を表示すること' -ForEach @('delete_trash', 'download_bulk', 'download_list', 'download_single', 'generate_list', 'move_video', 'validate_video') {
		$source = Get-Content -LiteralPath (Join-Path $PSScriptRoot ('../../src/{0}.ps1' -f $_)) -Raw
		$source | Should -Match 'ProcessStartedAt -f \(Get-TimeStamp\)'
		$source | Should -Match 'ProcessEndedAt -f \(Get-TimeStamp\)'
	}
}

#----------------------------------------------------------------------
# プロセスを、子孫ごと、後片付けさせてから終了
#----------------------------------------------------------------------
Describe 'Stop-ProcessTree' -Skip:$IsWindows {
	BeforeAll {
		function script:Start-TestTree {
			Param ([String]$Script)
			$root = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
			New-Item -ItemType Directory -Path $root | Out-Null
			[System.IO.File]::WriteAllText("$root/run.sh", $Script)
			$process = Start-Process -FilePath '/bin/bash' -ArgumentList "$root/run.sh", $root -PassThru -RedirectStandardOutput "$root/out" -RedirectStandardError "$root/err"
			$limit = [DateTime]::Now.AddSeconds(10)
			while (([DateTime]::Now -lt $limit) -and !(Test-Path -LiteralPath "$root/ready")) { Start-Sleep -Milliseconds 50 }
			return [PSCustomObject]@{ Root = $root ; Process = $process ; ChildId = [Int](Get-Content -LiteralPath "$root/ready") }
		}
		function script:Test-TestAlive { Param ([Int]$Id) $state = (@(& ps -o stat= -p $Id 2>$null) -join '').Trim() ; return ($state -ne '') -and !$state.StartsWith('Z') }
	}
	It '後片付けをさせてから、子も含めて終了すること' {
		$tree = Start-TestTree "touch `"`$1/extracted`"`ntrap 'rm -f `"`$1/extracted`" ; exit' TERM`nsleep 60 &`necho `$! > `"`$1/tmp`" ; mv `"`$1/tmp`" `"`$1/ready`"`nwait`n"
		Stop-ProcessTree -Id $tree.Process.Id
		$tree.Process.WaitForExit(3000) | Should -BeTrue
		"$($tree.Root)/extracted" | Should -Not -Exist
		Test-TestAlive $tree.ChildId | Should -BeFalse
	}
	It '終了の合図を無視するプロセスは、待った後に強制終了すること' {
		$tree = Start-TestTree "trap '' TERM`nsleep 60 &`necho `$! > `"`$1/tmp`" ; mv `"`$1/tmp`" `"`$1/ready`"`nwhile true ; do sleep 1 ; done`n"
		Stop-ProcessTree -Id $tree.Process.Id -TimeoutSec 1
		$tree.Process.WaitForExit(3000) | Should -BeTrue
		Start-Sleep -Milliseconds 300
		Test-TestAlive $tree.ChildId | Should -BeFalse
	}
	It 'すでに終了しているプロセスを指定しても、エラーにならないこと' {
		$process = Start-Process -FilePath 'true' -PassThru -Wait
		{ Stop-ProcessTree -Id $process.Id } | Should -Not -Throw
	}
}

#----------------------------------------------------------------------
# アクティブにしないで、最小化したウィンドウでプロセスを起動(Windows)
#----------------------------------------------------------------------
Describe 'Start-MinimizedProcess' -Skip:(-not $IsWindows) {
	BeforeAll {
		$script:smCmd = Join-Path $env:SystemRoot 'System32\cmd.exe'
		$script:smPwsh = (Get-Process -Id $PID).Path
	}
	It '最小化し、アクティブにしない表示方法(SW_SHOWMINNOACTIVE)を、起動するプロセスに渡すこと' {
		# * 起動したプロセス自身に、受け取った起動情報(STARTUPINFO)を書き出させる
		$outFile = Join-Path $TestDrive 'startupinfo.txt'
		$script = @'
$type = Add-Type -PassThru -Name 'StartupInfoReader' -Namespace 'TVerRecTest' -MemberDefinition '[DllImport("kernel32.dll")] public static extern void GetStartupInfoW(System.IntPtr info);'
$info = [Runtime.InteropServices.Marshal]::AllocHGlobal(104)
$type::GetStartupInfoW($info)
[IO.File]::WriteAllText('{0}', ('{{0}},{{1}}' -f ([Runtime.InteropServices.Marshal]::ReadInt32($info, 60) -band 1), [Runtime.InteropServices.Marshal]::ReadInt16($info, 64)))
'@ -f $outFile
		$encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($script))
		$process = Start-MinimizedProcess -FilePath $script:smPwsh -ArgumentList "-NoProfile -NonInteractive -EncodedCommand $encoded"
		$process.WaitForExit(60000) | Should -BeTrue
		Get-Content -LiteralPath $outFile | Should -Be '1,7'
	}
	It '起動したプロセスのID・開始時刻・終了コードを取得できること(すぐに終了したときも)' {
		$process = Start-MinimizedProcess -FilePath $script:smCmd -ArgumentList '/c exit 3'
		$process.WaitForExit(10000) | Should -BeTrue
		$process.Id | Should -BeGreaterThan 0
		([DateTime]::Now - $process.StartTime).TotalMinutes | Should -BeLessThan 5
		$process.ExitCode | Should -Be 3
	}
	It '引用符を含む引数と、空白・日本語を含むパスを、そのまま渡すこと' {
		$dir = Join-Path $TestDrive '番組 フォルダ'
		New-Item -ItemType Directory -Path $dir | Out-Null
		$exe = Join-Path $dir 'my cmd.exe'
		Copy-Item -LiteralPath $script:smCmd -Destination $exe
		$outFile = Join-Path $dir '結果 1.txt'
		$process = Start-MinimizedProcess -FilePath $exe -ArgumentList ('/d /s /c "echo ok> "{0}""' -f $outFile)
		$process.WaitForExit(10000) | Should -BeTrue
		(Get-Content -LiteralPath $outFile).Trim() | Should -Be 'ok'
	}
	It 'PowerShellの現在の場所で起動すること' {
		$dir = Join-Path $TestDrive 'cwd'
		New-Item -ItemType Directory -Path $dir | Out-Null
		Push-Location -LiteralPath $dir
		try { $process = Start-MinimizedProcess -FilePath $script:smCmd -ArgumentList '/d /c echo ok> here.txt' } finally { Pop-Location }
		$process.WaitForExit(10000) | Should -BeTrue
		Test-Path -LiteralPath (Join-Path $dir 'here.txt') | Should -BeTrue
	}
	It '標準エラーだけを、指定したファイルに上書きで書き出すこと' {
		$logFile = Join-Path $TestDrive 'エラー 1.log'
		Set-Content -LiteralPath $logFile -Value ('old' * 100)
		$process = Start-MinimizedProcess -FilePath $script:smCmd -ArgumentList '/d /c echo to-err 1>&2& exit 4' -RedirectStandardError $logFile
		$process.WaitForExit(10000) | Should -BeTrue
		$process.ExitCode | Should -Be 4
		(Get-Content -LiteralPath $logFile -Raw).Trim() | Should -Be 'to-err'
		# ログファイルを開いたままにしないこと
		{ Remove-Item -LiteralPath $logFile -ErrorAction Stop } | Should -Not -Throw
	}
	It '起動できないときは、例外にすること' {
		$errorRecord = { Start-MinimizedProcess -FilePath (Join-Path $TestDrive 'none.exe') -ArgumentList '-a' } | Should -Throw -PassThru
		$errorRecord.Exception.GetBaseException() | Should -BeOfType ([System.ComponentModel.Win32Exception])
		$errorRecord.Exception.GetBaseException().NativeErrorCode | Should -Be 2
	}
	It '起動用の部品を用意できない環境では、これまでと同じStart-Processで、最小化して起動すること' {
		Mock Initialize-MinimizedLauncher { return $false }
		Mock Start-Process { return 'fallback' }
		Start-MinimizedProcess -FilePath 'x.exe' -ArgumentList '-a' -RedirectStandardError 'e.log' | Should -Be 'fallback'
		Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { ($FilePath -eq 'x.exe') -and ($ArgumentList -eq '-a') -and ($WindowStyle -eq 'Minimized') -and ($RedirectStandardError -eq 'e.log') -and $PassThru }
	}
}

Describe 'Initialize-MinimizedLauncher' -Skip:(-not $IsWindows) {
	It '用意できれば$trueを返し、2回目からは作り直さないこと' {
		Initialize-MinimizedLauncher | Should -BeTrue
		Mock Add-Type { throw 'called' }
		Initialize-MinimizedLauncher | Should -BeTrue
		Should -Invoke Add-Type -Times 0 -Exactly
	}
}

Describe 'Get-LowPriorityCommand・Set-LowPriority' {
	BeforeEach { $script:lowerToolPriority = $true }
	It '設定で「しない」を選ぶと、優先度を下げないこと' {
		$script:lowerToolPriority = $false
		$tool = (Get-Process -Id $PID).Path
		$command = Get-LowPriorityCommand -FilePath $tool -ArgumentList '-i a'
		$command.FilePath | Should -BeExactly $tool
		$command.ArgumentList | Should -BeExactly '-i a'
		$process = [PSCustomObject]@{ PriorityClass = 'Normal' }
		Set-LowPriority -Process $process
		$process.PriorityClass | Should -BeExactly 'Normal'
	}
	It '優先度を下げて起動し、そこから起動したプロセスにも引き継がれ、引数と終了コードは変わらないこと' -Skip:$IsWindows {
		$dir = Join-Path $TestDrive '番組 "a" $b'
		New-Item -ItemType Directory -Path $dir | Out-Null
		$file = Join-Path $dir 'tool.sh'
		[IO.File]::WriteAllText($file, "#!/bin/sh`necho `"`$1`"`nsh -c 'echo `$(ps -o nice= -p `$`$)'`nexit 7`n")
		& chmod +x $file
		$command = Get-LowPriorityCommand -FilePath $file -ArgumentList '"x y"'
		$out = Join-Path $TestDrive 'out.txt'
		$process = Start-Process -FilePath $command.FilePath -ArgumentList $command.ArgumentList -RedirectStandardOutput $out -Wait -PassThru
		$process.Handle | Out-Null
		$process.ExitCode | Should -Be 7
		# * Macの「nice」は、引数なしでは今の値を返さないので、psで調べる
		$base = [Int]([String](& ps -o nice= -p $PID)).Trim()
		Get-Content -LiteralPath $out | Should -Be @('x y', [String][Math]::Min($base + 10, 19))
	}
	It 'プログラムがないときは、指定したまま返すこと' {
		$command = Get-LowPriorityCommand -FilePath 'no-such-tool' -ArgumentList '-i a'
		$command.FilePath | Should -BeExactly 'no-such-tool'
		$command.ArgumentList | Should -BeExactly '-i a'
	}
	It 'Windowsでは、起動したあとに、優先度を下げること' -Skip:(-not $IsWindows) {
		$process = Start-Process -FilePath 'ping.exe' -ArgumentList '-n 30 127.0.0.1' -PassThru -WindowStyle Hidden
		try { Set-LowPriority -Process $process ; $process.Refresh() ; $process.PriorityClass | Should -Be 'BelowNormal' }
		finally { $process.Kill() }
	}
	It 'プロセスがなくても、例外にならないこと' { { Set-LowPriority -Process $null } | Should -Not -Throw }
}
