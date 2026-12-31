###################################################################################
#
#		運営からのお知らせのテスト
#
###################################################################################
Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$script:msg = (Get-Content -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json).'ja-JP'
	. (Join-Path $script:repoRoot 'src/functions/tverrec_startup_functions.ps1')
	. (Join-Path $script:repoRoot 'src/functions/tverrec_notice_functions.ps1')
	Write-Host ('　テスト対象の関数を読み込みました')

	# お知らせのファイルの中身を作る
	function script:New-TestNoticeJson {
		Param ([Object[]]$Notice)
		return (ConvertTo-Json -InputObject @{ notices = @($Notice) } -Depth 5)
	}
	$script:tnBase = @{ id = 'n1' ; level = 'warning' ; title = @{ ja = '題名' ; en = 'Title' } ; body = @{ ja = '本文' ; en = 'Body' } }
}

Describe 'ConvertFrom-TVerRecNoticeJson' {
	It 'お知らせを読み取り、文字とリンクだけを取り出すこと' {
		$json = New-TestNoticeJson -Notice @($script:tnBase + @{ url = 'https://github.com/dongaba/TVerRec/issues/1' ; from = '2027-01-05' ; until = '2027-01-31' ; minVersion = '4.0.0' ; maxVersion = '4.0.2' ; os = @('Windows', 'macos') ; command = 'rm -rf /' })
		$notices = @(ConvertFrom-TVerRecNoticeJson -Json $json)
		$notices.Count | Should -Be 1
		$notices[0].id | Should -Be 'n1'
		$notices[0].level | Should -Be 'warning'
		$notices[0].title.ja | Should -Be '題名'
		$notices[0].body.en | Should -Be 'Body'
		$notices[0].url | Should -Be 'https://github.com/dongaba/TVerRec/issues/1'
		$notices[0].os | Should -Be @('windows', 'macos')
		# 決めた項目のほかは、残さない
		@($notices[0].Keys | Sort-Object) | Should -Be @('body', 'from', 'id', 'level', 'maxVersion', 'minVersion', 'os', 'title', 'until', 'url')
	}

	It '壊れたファイルや、形の違うファイルは、お知らせなしとして扱うこと' -ForEach @(
		@{ Json = '' } ; @{ Json = 'not json' } ; @{ Json = '[]' } ; @{ Json = '{"notices":"x"}' } ; @{ Json = '{"notices":[1,"a",null]}' }
	) { @(ConvertFrom-TVerRecNoticeJson -Json $Json).Count | Should -Be 0 }

	It '番号や題名のないもの、番号に使えない文字のあるものは、除くこと' {
		$json = New-TestNoticeJson -Notice @(
			@{ level = 'info' ; title = @{ ja = '番号なし' } }
			@{ id = 'a b<script>' ; title = @{ ja = '番号が変' } }
			@{ id = 'no-title' ; body = @{ ja = '本文だけ' } }
			@{ id = 'ok.1_2-3' ; title = @{ en = 'English only' } }
		)
		@(ConvertFrom-TVerRecNoticeJson -Json $json).id | Should -Be 'ok.1_2-3'
	}

	It '知らない重要度は「warning」にし、httpsでないリンクは捨てること' {
		$json = New-TestNoticeJson -Notice @(
			($script:tnBase + @{ url = 'javascript:alert(1)' }) ; (@{ id = 'n2' ; level = 'CRITICAL' ; title = @{ ja = 'x' } ; url = 'http://example.com/' }) ; (@{ id = 'n3' ; level = 'run' ; title = @{ ja = 'x' } ; url = 'file:///etc/passwd' })
		)
		$notices = @(ConvertFrom-TVerRecNoticeJson -Json $json)
		$notices.level | Should -Be @('warning', 'critical', 'warning')
		$notices.url | Should -Be @('', '', '')
	}

	It '画面の制御に使う文字を除き、長すぎる文は切ること' {
		$escape = [Char]27
		$json = New-TestNoticeJson -Notice @(@{ id = 'n1' ; title = @{ ja = "題名$escape[31m`r`nつづき" + ('あ' * 300) } ; body = @{ ja = "1行目`n2行目$([Char]7)" + ('い' * 3000) } })
		$notice = @(ConvertFrom-TVerRecNoticeJson -Json $json)[0]
		$notice.title.ja | Should -Not -Match '[\x00-\x1f\x7f]'
		$notice.title.ja.Length | Should -Be 120
		$notice.title.ja | Should -BeLike '題名`[31m つづき*'
		# 本文は、改行だけを残す
		$notice.body.ja | Should -Not -Match '[\x00-\x09\x0b-\x1f\x7f]'
		$notice.body.ja | Should -BeLike "1行目`n2行目い*"
		$notice.body.ja.Length | Should -Be 1000
	}

	It '多すぎるお知らせは、先頭の20件だけを読むこと' {
		$json = New-TestNoticeJson -Notice @(1..30 | ForEach-Object { @{ id = "n$_" ; title = @{ ja = 'x' } } })
		@(ConvertFrom-TVerRecNoticeJson -Json $json).Count | Should -Be 20
	}
}

Describe 'Select-TVerRecNotice' {
	BeforeAll {
		$script:tnSelect = @{ Version = '4.0.1' ; Platform = 'macos' ; Now = [DateTime]'2027-01-10T12:00:00' ; Language = 'ja' ; Dismissed = @() }
		function script:Select-TestNotice {
			Param ([Hashtable]$Extra, [Hashtable]$With = @{})
			$notices = @(ConvertFrom-TVerRecNoticeJson -Json (New-TestNoticeJson -Notice @($script:tnBase + $Extra)))
			$arguments = $script:tnSelect.Clone()
			foreach ($key in $With.Keys) { $arguments[$key] = $With[$key] }
			return @(Select-TVerRecNotice -Notice $notices @arguments)
		}
	}

	It '条件のないお知らせは、どの環境にも出し、表示する言語の文を返すこと' {
		$result = @(Select-TestNotice -Extra @{})
		$result.Count | Should -Be 1
		$result[0].title | Should -Be '題名'
		$result[0].body | Should -Be '本文'
		(Select-TestNotice -Extra @{} -With @{ Language = 'en' }).title | Should -Be 'Title'
	}

	It 'その言語の文がなければ、もう一方の言語の文を返すこと' {
		$notices = @(ConvertFrom-TVerRecNoticeJson -Json (New-TestNoticeJson -Notice @(@{ id = 'n1' ; title = @{ ja = '日本語だけ' } })))
		$arguments = $script:tnSelect.Clone()
		$arguments.Language = 'en'
		(Select-TVerRecNotice -Notice $notices @arguments).title | Should -Be '日本語だけ'
	}

	It '<Case>は、<Expected>件' -ForEach @(
		@{ Case = '始まる前' ; Extra = @{ from = '2027-01-11' } ; Expected = 0 }
		@{ Case = '始まった日' ; Extra = @{ from = '2027-01-10' } ; Expected = 1 }
		@{ Case = '期限の日' ; Extra = @{ until = '2027-01-10' } ; Expected = 1 }
		@{ Case = '期限を過ぎた' ; Extra = @{ until = '2027-01-09' } ; Expected = 0 }
		@{ Case = '読めない日付' ; Extra = @{ until = 'someday' } ; Expected = 1 }
		@{ Case = '対象より古い版' ; Extra = @{ minVersion = '4.0.2' } ; Expected = 0 }
		@{ Case = '対象の版(下限)' ; Extra = @{ minVersion = '4.0.1' } ; Expected = 1 }
		@{ Case = '対象の版(上限)' ; Extra = @{ maxVersion = '4.0.1' } ; Expected = 1 }
		@{ Case = '対象より新しい版' ; Extra = @{ maxVersion = '4.0.0' } ; Expected = 0 }
		@{ Case = '対象のOS' ; Extra = @{ os = @('windows', 'macos') } ; Expected = 1 }
		@{ Case = '対象でないOS' ; Extra = @{ os = @('windows') } ; Expected = 0 }
	) { @(Select-TestNotice -Extra $Extra).Count | Should -Be $Expected }

	It 'Dockerは、「docker」と「linux」のどちらを指定したお知らせも受け取ること' {
		@(Select-TestNotice -Extra @{ os = @('docker') } -With @{ Platform = 'docker' }).Count | Should -Be 1
		@(Select-TestNotice -Extra @{ os = @('linux') } -With @{ Platform = 'docker' }).Count | Should -Be 1
		@(Select-TestNotice -Extra @{ os = @('docker') } -With @{ Platform = 'linux' }).Count | Should -Be 0
	}

	It '閉じたお知らせは返さず、重要なものから順に、5件までを返すこと' {
		$levels = @('info', 'warning', 'critical', 'info', 'critical', 'warning', 'info')
		$notices = @(ConvertFrom-TVerRecNoticeJson -Json (New-TestNoticeJson -Notice @(0..6 | ForEach-Object { @{ id = "n$_" ; level = $levels[$_] ; title = @{ ja = "t$_" } } })))
		$arguments = $script:tnSelect.Clone()
		$arguments.Dismissed = @('n2')
		$result = @(Select-TVerRecNotice -Notice $notices @arguments)
		$result.id | Should -Be @('n4', 'n1', 'n5', 'n0', 'n3')
	}
}

Describe 'お知らせの控え' {
	BeforeEach {
		$script:tnPath = Join-Path $TestDrive ('{0}.json' -f [Guid]::NewGuid().ToString('N'))
		$script:tnJson = New-TestNoticeJson -Notice @($script:tnBase)
		$script:tnFetched = 0
		$script:tnFetch = { $script:tnFetched++ ; $script:tnJson }
		$script:tnNow = [DateTime]'2027-01-10T12:00:00'
	}

	It '取得したお知らせを控えに残し、3時間は取得し直さないこと' {
		Update-TVerRecNoticeCache -Path $script:tnPath -Fetch $script:tnFetch -Now $script:tnNow | Should -BeTrue
		$script:tnFetched | Should -Be 1
		(Read-TVerRecNoticeCache -Path $script:tnPath).notices[0].id | Should -Be 'n1'
		Update-TVerRecNoticeCache -Path $script:tnPath -Fetch $script:tnFetch -Now $script:tnNow.AddHours(2.9) | Should -BeFalse
		$script:tnFetched | Should -Be 1
		Update-TVerRecNoticeCache -Path $script:tnPath -Fetch $script:tnFetch -Now $script:tnNow.AddHours(3.1) | Should -BeTrue
		$script:tnFetched | Should -Be 2
	}

	It '取得に失敗しても例外を出さず、前のお知らせを残して、30分後にもう一度取得すること' {
		Update-TVerRecNoticeCache -Path $script:tnPath -Fetch $script:tnFetch -Now $script:tnNow | Out-Null
		$failing = { $script:tnFetched++ ; throw 'offline' }
		{ Update-TVerRecNoticeCache -Path $script:tnPath -Fetch $failing -Now $script:tnNow.AddHours(4) } | Should -Not -Throw
		(Read-TVerRecNoticeCache -Path $script:tnPath).notices[0].id | Should -Be 'n1'
		Update-TVerRecNoticeCache -Path $script:tnPath -Fetch $failing -Now $script:tnNow.AddHours(4.2) | Should -BeFalse
		$script:tnFetched | Should -Be 2
		Update-TVerRecNoticeCache -Path $script:tnPath -Fetch $script:tnFetch -Now $script:tnNow.AddHours(4.6) | Should -BeTrue
	}

	It '壊れた控えは、空の控えとして読むこと' {
		[System.IO.File]::WriteAllText($script:tnPath, '{broken')
		$cache = Read-TVerRecNoticeCache -Path $script:tnPath
		@($cache.notices).Count | Should -Be 0
		@($cache.dismissed).Count | Should -Be 0
	}

	It '閉じたお知らせと、表示した時刻を残し、取得し直しても消さないこと' {
		Update-TVerRecNoticeCache -Path $script:tnPath -Fetch $script:tnFetch -Now $script:tnNow | Out-Null
		Set-TVerRecNoticeDismissed -Path $script:tnPath -Id 'n1'
		Set-TVerRecNoticeDismissed -Path $script:tnPath -Id 'bad id!'
		Set-TVerRecNoticeShown -Path $script:tnPath -Id @('n1') -Now $script:tnNow
		Update-TVerRecNoticeCache -Path $script:tnPath -Fetch $script:tnFetch -Now $script:tnNow.AddHours(5) | Out-Null
		$cache = Read-TVerRecNoticeCache -Path $script:tnPath
		@($cache.dismissed) | Should -Be @('n1')
		$cache.shown['n1'] | Should -Not -BeNullOrEmpty
	}

	It '配信をやめたお知らせの、閉じた記録と表示した時刻は、片付けること' {
		Update-TVerRecNoticeCache -Path $script:tnPath -Fetch $script:tnFetch -Now $script:tnNow | Out-Null
		Set-TVerRecNoticeDismissed -Path $script:tnPath -Id 'n1'
		Set-TVerRecNoticeShown -Path $script:tnPath -Id @('n1') -Now $script:tnNow
		$script:tnJson = New-TestNoticeJson -Notice @()
		Update-TVerRecNoticeCache -Path $script:tnPath -Fetch $script:tnFetch -Now $script:tnNow.AddHours(5) | Out-Null
		$cache = Read-TVerRecNoticeCache -Path $script:tnPath
		@($cache.dismissed).Count | Should -Be 0
		$cache.shown.Count | Should -Be 0
	}
}

Describe 'Show-TVerRecNotice' {
	BeforeEach {
		$script:tnPath = Join-Path $TestDrive ('{0}.json' -f [Guid]::NewGuid().ToString('N'))
		$script:noticeFilePath = $script:tnPath
		$script:appVersion = '4.0.1'
		$script:disableCheckNotice = $false
		$script:preferredLanguage = 'ja-JP'
		$script:tnNow = [DateTime]'2027-01-10T12:00:00'
		$json = New-TestNoticeJson -Notice @($script:tnBase + @{ url = 'https://github.com/dongaba/TVerRec/issues/1' })
		Update-TVerRecNoticeCache -Path $script:tnPath -Fetch { $json }.GetNewClosure() -Now $script:tnNow | Out-Null
		Mock Update-TVerRecNoticeCache { $false }
	}

	It 'お知らせの題名、本文、リンクを表示し、3時間は同じお知らせをくり返さないこと' {
		$output = @(Show-TVerRecNotice -Now $script:tnNow 3>&1 6>&1) -join "`n"
		$output | Should -Match '題名'
		$output | Should -Match '本文'
		$output | Should -Match 'https://github\.com/dongaba/TVerRec/issues/1'
		@(Show-TVerRecNotice -Now $script:tnNow.AddHours(1) 3>&1 6>&1).Count | Should -Be 0
		(@(Show-TVerRecNotice -Now $script:tnNow.AddHours(3.5) 3>&1 6>&1) -join "`n") | Should -Match '題名'
	}

	It '画面で閉じたお知らせは、表示しないこと' {
		Set-TVerRecNoticeDismissed -Path $script:tnPath -Id 'n1'
		@(Show-TVerRecNotice -Now $script:tnNow 3>&1 6>&1).Count | Should -Be 0
	}

	It 'お知らせの確認を無効にしているときは、取得も表示もしないこと' {
		$script:disableCheckNotice = $true
		@(Show-TVerRecNotice -Now $script:tnNow 3>&1 6>&1).Count | Should -Be 0
		Should -Invoke Update-TVerRecNoticeCache -Times 0 -Exactly
	}
}
