Import-Module Pester -MinimumVersion 6.0

#----------------------------------------------------------------------
# tver_functions.ps1 のテスト
#
#   Invoke-Pester ./test/functions/tver_functions.Tests.ps1 -Output Detailed               # すべて
#   Invoke-Pester ./test/functions/tver_functions.Tests.ps1 -Output Detailed -ExcludeTag 'TVer'   # モックのみ(オフライン)
#   Invoke-Pester ./test/functions/tver_functions.Tests.ps1 -Output Detailed -Tag 'TVer'   # TVerへの実接続のみ
#
#   ※ TVerタグのテストは日本国内(またはVPN/Proxy経由)からの実行を前提とします
#----------------------------------------------------------------------

# region BeforeAll
BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	# * パスに「test」「src」「tver」を含むディレクトリ配下でも正しく解決できるよう、リポジトリルートから組み立てる
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$targetFile = Join-Path $script:repoRoot ('src/functions/{0}' -f (Split-Path $PSCommandPath -Leaf).Replace('.Tests.ps1', '.ps1'))
	Write-Host ('　テスト対象: {0}' -f $targetFile)
	$script:scriptRoot = Convert-Path (Join-Path $script:repoRoot 'src')
	Set-Location $script:scriptRoot
	$script:broadcasterDir = Convert-Path (Join-Path $script:scriptRoot '../resources/broadcaster')
	# common_functions.ps1は読み込み時(Windowsのトースト通知の初期化)にこれらを参照するため、読み込む前に定義する
	$script:libDir = Join-Path $script:repoRoot 'resources/lib'
	$script:disableToastNotification = $false
	# メッセージテーブル(警告メッセージの書式に必要)
	$script:msg = (Get-Content -Path (Join-Path $script:scriptRoot '../resources/lang/messages.json') -Raw | ConvertFrom-Json).'ja-JP'
	. (Join-Path $script:repoRoot 'src/functions/common_functions.ps1')
	function Invoke-StatisticsCheck {}
	. $targetFile
	Write-Host ('　テスト対象の読み込みを行いました')

	# 関数が参照するスクリプト変数(StrictMode下で未定義参照にならないように初期化)
	$script:timeoutSec = 30
	$script:jpIP = '133.242.0.10'
	$script:proxyUrl = $null
	$script:myMemberSID = $null
	$script:myPlatformUID = $null
	$script:myPlatformToken = $null
	$script:platformUID = 'test-uid'
	$script:platformToken = 'test-token'
	$script:sitemapParseEpisodeOnly = $true
	$script:removeSpecialNote = $false
	$script:commonHttpHeader = @{
		'x-tver-platform-type' = 'web'
		'Origin'               = 'https://tver.jp'
		'Referer'              = 'https://tver.jp/'
		'X-Forwarded-For'      = $script:jpIP
	}

	# テスト用のリンクコレクションを生成
	function New-TestLinkCollection {
		[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'テスト用のオブジェクトを生成するだけで、システムの状態は変更しない')]
		Param ()
		[PSCustomObject]@{
			episodeLinks     = @{}
			seriesLinks      = New-Object System.Collections.Generic.List[String]
			seasonLinks      = New-Object System.Collections.Generic.List[String]
			talentLinks      = New-Object System.Collections.Generic.List[String]
			specialMainLinks = New-Object System.Collections.Generic.List[String]
			specialLinks     = New-Object System.Collections.Generic.List[String]
			categoryLinks    = New-Object System.Collections.Generic.List[String]
		}
	}
	# APIレスポンスのコンテンツ要素を生成
	function New-Item {
		[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'テスト用のオブジェクトを生成するだけで、システムの状態は変更しない')]
		Param ([String]$type, [String]$id, [Int64]$endAt = 0)
		[PSCustomObject]@{ type = $type ; content = [PSCustomObject]@{ id = $id ; endAt = $endAt } }
	}
}
# endregion BeforeAll

#----------------------------------------------------------------------
# TVerのAPI Tokenを取得
#----------------------------------------------------------------------
Describe 'Get-Token' {
	Context 'モックチェック' {
		BeforeEach {
			Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ platform_uid = 'mocked-uid' ; platform_token = 'mocked-token' } } }
		}
		AfterAll {
			$script:platformUID = 'test-uid'
			$script:platformToken = 'test-token'
		}

		It 'トークンが変数にセットされること' {
			Get-Token
			$script:platformUID | Should -BeExactly 'mocked-uid'
			$script:platformToken | Should -BeExactly 'mocked-token'
		}
		It '呼び出しの引数が正しいこと' {
			Get-Token
			Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
				$Uri -eq 'https://platform-api.tver.jp/v2/api/platform_users/browser/create' -and
				$Method -eq 'POST' -and
				$Body -eq 'device_type=pc'
			}
		}
		It 'HTTPエラーの際に例外を投げること' {
			Mock Invoke-RestMethod { throw 'error' }
			{ Get-Token } | Should -Throw -ExpectedMessage ($script:msg.TokenRetrievalFailed + '*tver.jp*error*')
		}
	}
}

#----------------------------------------------------------------------
# URLからエピソードIDを抽出 (#301 のリグレッション)
#----------------------------------------------------------------------
Describe 'Get-EpisodeIDFromURL' {
	It '<url> から <expected> を抽出すること' -ForEach @(
		@{ url = 'https://tver.jp/episodes/epuaqm8ooq' ; expected = 'epuaqm8ooq' }
		@{ url = 'https://tver.jp/episodes/epuaqm8ooq?p=0' ; expected = 'epuaqm8ooq' }
		@{ url = 'https://tver.jp/episodes/epuaqm8ooq?play=feature&p=0' ; expected = 'epuaqm8ooq' }
		@{ url = 'https://tver.jp/episodes/epuaqm8ooq/' ; expected = 'epuaqm8ooq' }
		@{ url = 'https://tver.jp/episodes/epuaqm8ooq#top' ; expected = 'epuaqm8ooq' }
		@{ url = 'https://tver.jp/lp/episodes/epuaqm8ooq' ; expected = 'epuaqm8ooq' }
		@{ url = 'https://tver.jp/lp/episodes/epuaqm8ooq?p=0' ; expected = 'epuaqm8ooq' }
		@{ url = 'https://www.tver.jp/episodes/epuaqm8ooq' ; expected = 'epuaqm8ooq' }
	) {
		Get-EpisodeIDFromURL -url $url | Should -BeExactly $expected
	}
	It 'エピソード以外のURLでは空文字を返すこと: <url>' -ForEach @(
		@{ url = 'https://tver.jp/series/sre2549ef6' }
		@{ url = 'https://tver.jp/lp/f0033031' }
		@{ url = 'https://tver.jp/episodes/' }
		@{ url = 'https://example.com/episodes/epuaqm8ooq' }
		@{ url = '' }
	) {
		Get-EpisodeIDFromURL -url $url | Should -BeExactly ''
	}
}

#----------------------------------------------------------------------
# キーワードから番組のリンクへの変換
#----------------------------------------------------------------------
Describe 'Get-VideoLinksFromKeyword' {
	It '空の行や、IDのない「<keyword>」は、検索せずに飛ばすこと(エラーで処理全体を止めない)' -ForEach @(@{ keyword = '' }, @{ keyword = 'series/' }, @{ keyword = 'episodes/' }) {
		Mock Invoke-RestMethod {}
		Mock Write-Warning {}
		@(Get-VideoLinksFromKeyword $keyword).Count | Should -Be 0
		Should -Invoke Invoke-RestMethod -Times 0 -Exactly
	}
	Context 'モックチェック' {
		BeforeEach {
			Mock Get-LinkFromKeyword {}
			Mock Get-LinkFromTopPage {}
			Mock Get-LinkFromSiteMap {}
			Mock Get-LinkFromMyPage {}
		}

		It 'episodes指定でエピソードIDをそのまま返すこと' {
			Get-VideoLinksFromKeyword -keyword 'episodes/epuaqm8ooq' | Should -BeExactly 'epuaqm8ooq'
		}
		It 'episodes指定でクエリ文字列やコメントを除去すること' {
			Get-VideoLinksFromKeyword -keyword "episodes/epuaqm8ooq?p=0`t#コメント" | Should -BeExactly 'epuaqm8ooq'
		}
		It 'lp/episodes指定でもエピソードIDを返すこと' {
			Get-VideoLinksFromKeyword -keyword 'lp/episodes/epuaqm8ooq?p=0' | Should -BeExactly 'epuaqm8ooq'
			Should -Invoke Get-LinkFromKeyword -Times 0 -Exactly
		}
		It 'lp/series指定でもseriesLinksとして処理されること' {
			Get-VideoLinksFromKeyword -keyword 'lp/series/sre2549ef6' | Out-Null
			Should -Invoke Get-LinkFromKeyword -Times 1 -Exactly -ParameterFilter { $id -eq 'sre2549ef6' -and $linkType -eq 'seriesLinks' }
		}
		It 'series指定でseriesLinksとしてAPI呼び出しされること' {
			Get-VideoLinksFromKeyword -keyword 'series/sre2549ef6?p=0' | Out-Null
			Should -Invoke Get-LinkFromKeyword -Times 1 -Exactly -ParameterFilter { $id -eq 'sre2549ef6' -and $linkType -eq 'seriesLinks' }
		}
		It '<keyword> が <linkType> として処理されること' -ForEach @(
			@{ keyword = 'tag/golf' ; id = 'golf' ; linkType = 'tag' }
			@{ keyword = 'new/all' ; id = 'all' ; linkType = 'new' }
			@{ keyword = 'end/drama' ; id = 'drama' ; linkType = 'end' }
			@{ keyword = 'ranking/all' ; id = 'all' ; linkType = 'ranking' }
		) {
			$expectedId = $id ; $expectedLinkType = $linkType
			Get-VideoLinksFromKeyword -keyword $keyword | Out-Null
			Should -Invoke Get-LinkFromKeyword -Times 1 -Exactly -ParameterFilter { $id -eq $expectedId -and $linkType -eq $expectedLinkType }
		}
		It '「#」が2つあるコメントや、コピーしたURLの「?」以降とメモを除いて、IDを取り出すこと(<keyword>)' -ForEach @(
			@{ keyword = 'series/sr9nwp97r5 #相棒#22' ; id = 'sr9nwp97r5' ; linkType = 'seriesLinks' }
			@{ keyword = 'series/sr9nwp97r5?a=b メモ' ; id = 'sr9nwp97r5' ; linkType = 'seriesLinks' }
		) {
			$expectedId = $id ; $expectedLinkType = $linkType
			Get-VideoLinksFromKeyword -keyword $keyword | Out-Null
			Should -Invoke Get-LinkFromKeyword -Times 1 -Exactly -ParameterFilter { $id -eq $expectedId -and $linkType -eq $expectedLinkType }
		}
		It 'フリーワードはkeywordとして処理されること' {
			Get-VideoLinksFromKeyword -keyword 'カンブリア' | Out-Null
			Should -Invoke Get-LinkFromKeyword -Times 1 -Exactly -ParameterFilter { $id -eq 'カンブリア' -and $linkType -eq 'keyword' }
		}
		It 'toppage/sitemapがそれぞれの関数に振り分けられること' {
			Get-VideoLinksFromKeyword -keyword 'toppage' | Out-Null
			Get-VideoLinksFromKeyword -keyword 'sitemap' | Out-Null
			Should -Invoke Get-LinkFromTopPage -Times 1 -Exactly
			Should -Invoke Get-LinkFromSiteMap -Times 1 -Exactly
		}
		It '結果が0件の場合は何も返さないこと' {
			Get-VideoLinksFromKeyword -keyword 'tag/golf' | Should -BeNullOrEmpty
		}
	}
}

#----------------------------------------------------------------------
# IDまたはキーワードによる番組検索
#----------------------------------------------------------------------
Describe 'Get-LinkFromKeyword' {
	Context 'モックチェック' {
		BeforeEach { Mock Get-SearchResult {} }

		It '<linkType> で正しいURLとTypeが渡されること' -ForEach @(
			@{ linkType = 'seriesLinks' ; id = 'sr1' ; url = 'https://platform-api.tver.jp/service/api/v1/callSeriesEpisodes/sr1' ; type = 'series' }
			@{ linkType = 'seasonLinks' ; id = 's1' ; url = 'https://platform-api.tver.jp/service/api/v1/callSeasonEpisodes/s1' ; type = '' }
			@{ linkType = 'talentLinks' ; id = 't1' ; url = 'https://platform-api.tver.jp/service/api/v1/callTalentEpisode/t1' ; type = '' }
			@{ linkType = 'specialMainLinks' ; id = 'sm1' ; url = 'https://platform-api.tver.jp/service/api/v1/callSpecialContents/sm1' ; type = 'specialmain' }
			@{ linkType = 'specialLinks' ; id = 'sp1' ; url = 'https://platform-api.tver.jp/service/api/v1/callSpecialContentsDetail/sp1' ; type = 'specialdetail' }
			@{ linkType = 'tag' ; id = 'golf' ; url = 'https://platform-api.tver.jp/service/api/v1/callTagSearch/golf' ; type = '' }
			@{ linkType = 'new' ; id = 'all' ; url = 'https://platform-api.tver.jp/service/api/v1/callNewerDetail/all' ; type = 'new' }
			@{ linkType = 'end' ; id = 'all' ; url = 'https://platform-api.tver.jp/service/api/v1/callEnderDetail/all' ; type = 'end' }
			@{ linkType = 'ranking' ; id = 'all' ; url = 'https://platform-api.tver.jp/service/api/v1/callEpisodeRanking' ; type = 'ranking' }
			@{ linkType = 'ranking' ; id = 'drama' ; url = 'https://platform-api.tver.jp/service/api/v1/callEpisodeRankingDetail/drama' ; type = 'ranking' }
			@{ linkType = 'category' ; id = 'drama' ; url = 'https://platform-api.tver.jp/service/api/v1/callCategoryHome/drama' ; type = 'category' }
			@{ linkType = 'keyword' ; id = 'カンブリア' ; url = 'https://platform-api.tver.jp/service/api/v2/callKeywordSearch' ; type = 'keyword' }
		) {
			$lc = New-TestLinkCollection
			$expectedUrl = $url ; $expectedType = $type
			Get-LinkFromKeyword -id $id -linkType $linkType -LinkCollection ([Ref]$lc)
			Should -Invoke Get-SearchResult -Times 1 -Exactly -ParameterFilter { $baseURL -eq $expectedUrl -and "$Type" -eq $expectedType }
		}
	}
}

#----------------------------------------------------------------------
# 検索結果の解析
#----------------------------------------------------------------------
Describe 'Get-SearchResult' {
	Context 'モックチェック' {
		BeforeEach { Mock Get-LinkFromKeyword {} ; Mock Write-Warning {} }

		It '番組のシリーズを覚えること' {
			Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ Contents = @([PSCustomObject]@{ Type = 'episode' ; Content = [PSCustomObject]@{ Id = 'ep1' ; EndAt = 100 ; SeriesID = 'sr1' } }, (New-Item 'episode' 'ep2' 100)) } } }
			$script:episodeSeriesMap = $null
			Get-SearchResult -baseURL 'https://example/api' -LinkCollection ([Ref](New-TestLinkCollection))
			$script:episodeSeriesMap['ep1'] | Should -Be 'sr1'
			$script:episodeSeriesMap.ContainsKey('ep2') | Should -Be $false
		}
		It '通常の検索結果を種類別に振り分けること(live/bannerは除外)' {
			Mock Invoke-RestMethod {
				[PSCustomObject]@{ Result = [PSCustomObject]@{ Contents = @(
							(New-Item 'episode' 'ep1' 100), (New-Item 'live' 'le1'), (New-Item 'banner' 'b1'),
							(New-Item 'series' 'sr1'), (New-Item 'season' 's1'), (New-Item 'talent' 't1'), (New-Item 'specialMain' 'sm1')
						)
					}
				}
			}
			$lc = New-TestLinkCollection
			Get-SearchResult -baseURL 'https://example/api' -LinkCollection ([Ref]$lc)
			$lc.episodeLinks['ep1'] | Should -Be 100
			$lc.seriesLinks | Should -Be @('sr1')
			$lc.seasonLinks | Should -Be @('s1')
			$lc.talentLinks | Should -Be @('t1')
			$lc.specialMainLinks | Should -Be @('sm1')
			Should -Invoke Write-Warning -Times 0 -Exactly
		}
		It '番組のIDがない項目があっても、例外にならず、ほかの番組を取得すること' {
			Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ Contents = @([PSCustomObject]@{ Type = 'episode' }, [PSCustomObject]@{ Type = 'series' ; Content = $null }, (New-Item 'episode' 'ep1' 100)) } } }
			$lc = New-TestLinkCollection
			{ Get-SearchResult -baseURL 'https://example/api' -LinkCollection ([Ref]$lc) } | Should -Not -Throw
			$lc.episodeLinks.Keys | Should -Be @('ep1')
			$lc.seriesLinks.Count | Should -Be 0
		}
		It '匿名アクセス時にplatform_uid/platform_tokenとキーワードが付与されること' {
			Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ Contents = @() } } }
			$lc = New-TestLinkCollection
			Get-SearchResult -baseURL 'https://example/api' -Type 'keyword' -Keyword 'abc' -LinkCollection ([Ref]$lc)
			Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -eq 'https://example/api?platform_uid=test-uid&platform_token=test-token&keyword=abc' }
		}
		It 'キーワードの「&」「#」「空白」がURLエンコードされること' {
			Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ Contents = @() } } }
			$lc = New-TestLinkCollection
			Get-SearchResult -baseURL 'https://example/api' -Type 'keyword' -Keyword 'King & Prince #1' -LinkCollection ([Ref]$lc)
			Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -eq 'https://example/api?platform_uid=test-uid&platform_token=test-token&keyword=King%20%26%20Prince%20%231' }
		}
		It 'ログイン時はmember_sidが付与されること' {
			Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ Contents = @() } } }
			$script:myMemberSID = 'sid123'
			try {
				$lc = New-TestLinkCollection
				Get-SearchResult -baseURL 'https://example/api' -Type 'mypage' -RequireData 'later' -LoginRequired $true -LinkCollection ([Ref]$lc)
				Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -eq 'https://example/api?member_sid=sid123&require_data=later' }
			} finally { $script:myMemberSID = $null }
		}
		It 'new/end/rankingは入れ子のContentsを参照すること' {
			Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ Contents = [PSCustomObject]@{ Contents = @((New-Item 'episode' 'ep2' 200)) } } } }
			$lc = New-TestLinkCollection
			Get-SearchResult -baseURL 'https://example/api' -Type 'new' -LinkCollection ([Ref]$lc)
			$lc.episodeLinks.Keys | Should -Be @('ep2')
		}
		It 'specialmainのspecialはspecialLinksに追加されること' {
			Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ specialContents = @((New-Item 'special' 'sp1')) } } }
			$lc = New-TestLinkCollection
			Get-SearchResult -baseURL 'https://example/api' -Type 'specialmain' -LinkCollection ([Ref]$lc)
			$lc.specialLinks | Should -Be @('sp1')
		}
		It 'specialdetailはContent.Contentsを参照すること' {
			Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ Contents = [PSCustomObject]@{ Content = [PSCustomObject]@{ Contents = @((New-Item 'series' 'sr9')) } } } } }
			$lc = New-TestLinkCollection
			Get-SearchResult -baseURL 'https://example/api' -Type 'specialdetail' -LinkCollection ([Ref]$lc)
			$lc.seriesLinks | Should -Be @('sr9')
		}
		It 'categoryはcomponents配下のcontentsを参照すること' {
			Mock Invoke-RestMethod {
				[PSCustomObject]@{ Result = [PSCustomObject]@{ components = @(
							[PSCustomObject]@{ type = 'billboard' ; contents = @((New-Item 'specialMain' 'sm7')) },
							[PSCustomObject]@{ type = 'richHorizontal' ; contents = @((New-Item 'episode' 'ep7' 700), (New-Item 'series' 'sr7')) }
						)
					}
				}
			}
			$lc = New-TestLinkCollection
			Get-SearchResult -baseURL 'https://example/api' -Type 'category' -LinkCollection ([Ref]$lc)
			$lc.episodeLinks['ep7'] | Should -Be 700
			$lc.seriesLinks | Should -Be @('sr7')
			$lc.specialMainLinks | Should -Be @('sm7')
		}
		It 'HTTPエラー時は警告を出して例外を投げないこと' {
			Mock Invoke-RestMethod { throw 'Response status code does not indicate success: 400 (Bad Request).' }
			$lc = New-TestLinkCollection
			{ Get-SearchResult -baseURL 'https://example/api' -LinkCollection ([Ref]$lc) } | Should -Not -Throw
			Should -Invoke Write-Warning -Times 1 -Exactly
		}
	}

	# 一括ダウンロード中は、シリーズ・シーズン・タレントのAPI結果を実行中だけ使い回す($script:searchCacheがあるときだけ)
	Context 'API結果のキャッシュ(一括ダウンロード用)' {
		BeforeEach {
			Mock Get-LinkFromKeyword {}
			Mock Write-Warning {}
			Remove-Variable -Name searchCache -Scope Script -ErrorAction SilentlyContinue
			$script:seriesResponse = [PSCustomObject]@{ Result = [PSCustomObject]@{ Contents = @((New-Item 'episode' 'ep1' 100)) } }
		}
		AfterEach { Remove-Variable -Name searchCache -Scope Script -ErrorAction SilentlyContinue }

		It 'シリーズのAPIは、同じURLの2回目以降はキャッシュを使い、結果も同じになること' {
			$script:searchCache = @{}
			Mock Invoke-RestMethod { $script:seriesResponse }
			$lc1 = New-TestLinkCollection
			$lc2 = New-TestLinkCollection
			Get-SearchResult -baseURL 'https://example/callSeriesSeasons/sr1' -LinkCollection ([Ref]$lc1)
			Get-SearchResult -baseURL 'https://example/callSeriesSeasons/sr1' -LinkCollection ([Ref]$lc2)
			Should -Invoke Invoke-RestMethod -Times 1 -Exactly
			$lc1.episodeLinks['ep1'] | Should -Be 100
			$lc2.episodeLinks['ep1'] | Should -Be 100
		}
		It 'シリーズの番組・シーズン・タレントのAPIもキャッシュされること' {
			$script:searchCache = @{}
			Mock Invoke-RestMethod { $script:seriesResponse }
			foreach ($url in 'https://example/callSeriesEpisodes/sr1', 'https://example/callSeasonEpisodes/s1', 'https://example/callTalentEpisode/t1') {
				$lc = New-TestLinkCollection
				Get-SearchResult -baseURL $url -LinkCollection ([Ref]$lc)
				$lc = New-TestLinkCollection
				Get-SearchResult -baseURL $url -LinkCollection ([Ref]$lc)
			}
			Should -Invoke Invoke-RestMethod -Times 3 -Exactly
		}
		It 'IDが違えば別のAPIとして呼ばれること' {
			$script:searchCache = @{}
			Mock Invoke-RestMethod { $script:seriesResponse }
			$lc = New-TestLinkCollection
			Get-SearchResult -baseURL 'https://example/callSeriesSeasons/sr1' -LinkCollection ([Ref]$lc)
			Get-SearchResult -baseURL 'https://example/callSeriesSeasons/sr2' -LinkCollection ([Ref]$lc)
			Should -Invoke Invoke-RestMethod -Times 2 -Exactly
		}
		It '新着・キーワード検索など、対象外のAPIはキャッシュしないこと' {
			$script:searchCache = @{}
			# 新着(new)は入れ子のContents、キーワード検索は直下のContentsを返す
			Mock Invoke-RestMethod {
				if ($Uri -like '*callNewerDetail*') { [PSCustomObject]@{ Result = [PSCustomObject]@{ Contents = [PSCustomObject]@{ Contents = @((New-Item 'episode' 'ep2' 200)) } } } }
				else { $script:seriesResponse }
			}
			$lc = New-TestLinkCollection
			Get-SearchResult -baseURL 'https://example/callNewerDetail/x' -Type 'new' -LinkCollection ([Ref]$lc)
			Get-SearchResult -baseURL 'https://example/callNewerDetail/x' -Type 'new' -LinkCollection ([Ref]$lc)
			Get-SearchResult -baseURL 'https://example/callKeywordSearch' -Type 'keyword' -Keyword 'abc' -LinkCollection ([Ref]$lc)
			Get-SearchResult -baseURL 'https://example/callKeywordSearch' -Type 'keyword' -Keyword 'abc' -LinkCollection ([Ref]$lc)
			Should -Invoke Invoke-RestMethod -Times 4 -Exactly
			$script:searchCache.Count | Should -Be 0
		}
		It '失敗した結果はキャッシュせず、次回は再度APIを呼ぶこと' {
			$script:searchCache = @{}
			$script:restCalls = 0
			Mock Invoke-RestMethod {
				$script:restCalls++
				if ($script:restCalls -eq 1) { throw 'Response status code does not indicate success: 500 (Server Error).' }
				$script:seriesResponse
			}
			$lc = New-TestLinkCollection
			Get-SearchResult -baseURL 'https://example/callSeriesSeasons/sr1' -LinkCollection ([Ref]$lc)
			$lc.episodeLinks.Count | Should -Be 0
			Get-SearchResult -baseURL 'https://example/callSeriesSeasons/sr1' -LinkCollection ([Ref]$lc)
			Should -Invoke Invoke-RestMethod -Times 2 -Exactly
			$lc.episodeLinks['ep1'] | Should -Be 100
		}
		It 'キャッシュ用の変数がなければ、従来どおり毎回APIを呼ぶこと' {
			Mock Invoke-RestMethod { $script:seriesResponse }
			$lc = New-TestLinkCollection
			Get-SearchResult -baseURL 'https://example/callSeriesSeasons/sr1' -LinkCollection ([Ref]$lc)
			Get-SearchResult -baseURL 'https://example/callSeriesSeasons/sr1' -LinkCollection ([Ref]$lc)
			Should -Invoke Invoke-RestMethod -Times 2 -Exactly
			Test-Path Variable:Script:searchCache | Should -BeFalse
		}
	}
}

#----------------------------------------------------------------------
# シリーズの番組をまとめて取得
#----------------------------------------------------------------------
Describe 'シリーズの番組の取得' {
	BeforeEach {
		Mock Write-Warning {}
		Mock Invoke-StatisticsCheck {}
		# 応答の代わり。URLに含まれる文字ごとに、返すものを決める(ないものは、通信の失敗にする)
		$script:srURLs = [System.Collections.Generic.List[String]]::new()
		$script:srResponses = @{}
		Mock Invoke-RestMethod {
			$path = ([String]$Uri -split 'v1/|\?')[1]
			$script:srURLs.Add($path)
			if (!$script:srResponses.ContainsKey($path)) { throw 'Response status code does not indicate success: 500 (Server Error).' }
			ConvertTo-Json -InputObject $script:srResponses[$path] -Depth 9 | ConvertFrom-Json
		}
		# 20件を超えるシーズン(s2)は、最初の2件だけが返る
		$script:srResponses['callSeriesEpisodes/sr1'] = @{ result = @{
				contents = @(
					@{ seasonTitle = '本編' ; hasNext = $false ; contents = @(@{ type = 'episode' ; content = @{ id = 'ep1' ; endAt = 300 ; seriesID = 'sr1' } }, @{ type = 'live' ; content = @{ id = 'live1' } }) }
					@{ seasonTitle = '予告' ; hasNext = $true ; contents = @(@{ type = 'episode' ; content = @{ id = 'ep2' ; endAt = 100 ; seriesID = 'sr1' } }) }
				)
				seasons  = @(@{ type = 'season' ; content = @{ id = 's1' ; title = '本編' } }, @{ type = 'season' ; content = @{ id = 's2' ; title = '予告' } })
			}
		}
		$script:srResponses['callSeasonEpisodes/s1'] = @{ result = @{ contents = @(@{ type = 'episode' ; content = @{ id = 'ep1' ; endAt = 300 } }) } }
		$script:srResponses['callSeasonEpisodes/s2'] = @{ result = @{ contents = @(@{ type = 'episode' ; content = @{ id = 'ep2' ; endAt = 100 } }, @{ type = 'episode' ; content = @{ id = 'ep3' ; endAt = 200 } }) } }
		$script:srResponses['callSeriesSeasons/sr1'] = @{ result = @{ contents = $script:srResponses['callSeriesEpisodes/sr1'].result.seasons } }
	}

	It 'まとめて取得し、続きがあるシーズンだけを取得し直して、すべての番組を返すこと' {
		Get-VideoLinksFromKeyword 'series/sr1' | Should -Be @('ep2', 'ep3', 'ep1')
		$script:srURLs | Should -Be @('callSeriesEpisodes/sr1', 'callSeasonEpisodes/s2')
		$script:videoEndAtMap['ep1'] | Should -Be 300
		$script:episodeSeriesMap['ep1'] | Should -Be 'sr1'
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '続きの取得に失敗しても、まとめて取得できた番組は返すこと' {
		$script:srResponses.Remove('callSeasonEpisodes/s2')
		Get-VideoLinksFromKeyword 'series/sr1' | Should -Be @('ep2', 'ep1')
		Should -Invoke Write-Warning -Times 1 -Exactly
	}
	It '配信中の番組がないシリーズでは、ほかのAPIを呼ばずに終わること' {
		$script:srResponses['callSeriesEpisodes/sr1'] = @{ result = @{ contents = @() ; seasons = @() } }
		Get-VideoLinksFromKeyword 'series/sr1' | Should -BeNullOrEmpty
		$script:srURLs | Should -Be @('callSeriesEpisodes/sr1')
	}
	It '<case>ときは、シーズンごとの取得に切り替えて、すべての番組を返すこと' -ForEach @(
		@{ case = '通信に失敗した' ; change = { $script:srResponses.Remove('callSeriesEpisodes/sr1') } }
		@{ case = '結果がない' ; change = { $script:srResponses['callSeriesEpisodes/sr1'] = @{ code = 70002 } } }
		@{ case = 'シーズンの数が合わない' ; change = { $script:srResponses['callSeriesEpisodes/sr1'].result.seasons = @($script:srResponses['callSeriesEpisodes/sr1'].result.seasons[1]) } }
		@{ case = 'シーズンの並びが違う' ; change = { $script:srResponses['callSeriesEpisodes/sr1'].result.contents[0].seasonTitle = '別のシーズン' } }
	) {
		& $change
		Get-VideoLinksFromKeyword 'series/sr1' | Should -Be @('ep2', 'ep3', 'ep1')
		$script:srURLs | Should -Be @('callSeriesEpisodes/sr1', 'callSeriesSeasons/sr1', 'callSeasonEpisodes/s1', 'callSeasonEpisodes/s2')
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
}

#----------------------------------------------------------------------
# タグの番組が、1回で返る上限に達したときの取得
#----------------------------------------------------------------------
Describe 'タグの番組の取得' {
	BeforeEach {
		Mock Write-Warning {}
		Mock Invoke-StatisticsCheck {}
		$script:tgNum = 999	# 上限は1,000件だが、それより少し少なく返ることがある
		$script:tgList = [PSCustomObject]@{ TotalCount = 1001 ; IsComplete = $true ; EpisodeLinks = @{ ep1 = 0 ; epNew1 = 50 ; epNew2 = 0 } }
		Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ Contents = @(1..$script:tgNum | ForEach-Object { New-Item 'episode' "ep$_" (1000 + $_) }) } } }
		Mock Get-TagEpisodeList { $script:tgList }
	}

	It '上限に達したときは、一覧にしかない番組を足すこと(終了日時は、分かっているものを残す)' {
		$result = @(Get-VideoLinksFromKeyword 'tag/drama')
		$result.Count | Should -Be 1001
		$result | Should -Contain 'epNew2'
		$script:videoEndAtMap['ep1'] | Should -Be 1001
		$script:videoEndAtMap['epNew1'] | Should -Be 50
		Should -Invoke Get-TagEpisodeList -Times 1 -Exactly -ParameterFilter { ($Tag -eq 'drama') -and ($KnownCount -eq 999) }
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '上限に達していないときは、一覧を取得しないこと' {
		$script:tgNum = 800
		@(Get-VideoLinksFromKeyword 'tag/sports').Count | Should -Be 800
		Should -Invoke Get-TagEpisodeList -Times 0 -Exactly
	}
	It '一覧を取得している間に番組が少し減っただけなら、警告を出さないこと' {
		$script:tgList.IsComplete = $false
		$script:tgList.TotalCount = 1002
		@(Get-VideoLinksFromKeyword 'tag/drama').Count | Should -Be 1001
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '一覧を最後まで取得できず、件数が<total>のときは、警告を出し、取得できた番組だけを足すこと' -ForEach @(@{ total = 4000 } ; @{ total = 0 }) {
		$script:tgList.IsComplete = $false
		$script:tgList.TotalCount = $total
		@(Get-VideoLinksFromKeyword 'tag/drama').Count | Should -Be 1001
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.EpisodeListIncomplete -f 'tag/drama') }
	}
}

#----------------------------------------------------------------------
# トップページから番組ページのLinkを取得
#----------------------------------------------------------------------
Describe 'Get-LinkFromTopPage' {
	Context 'モックチェック' {
		BeforeEach { Mock Write-Warning {} }

		It 'v2のcallHomeを呼び出すこと' {
			Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ components = @([PSCustomObject]@{ type = 'newer' ; contents = @((New-Item 'episode' 'ep1')) }) } } }
			$lc = New-TestLinkCollection
			Get-LinkFromTopPage ([Ref]$lc)
			Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -like 'https://platform-api.tver.jp/service/api/v2/callHome?platform_uid=*' }
		}
		It 'liveの後ろにあるコンテンツも取りこぼさないこと' {
			Mock Invoke-RestMethod {
				[PSCustomObject]@{ Result = [PSCustomObject]@{ components = @(
							[PSCustomObject]@{ type = 'richHorizontal' ; contents = @((New-Item 'episode' 'ep1'), (New-Item 'live' 'le1'), (New-Item 'episode' 'ep2'), (New-Item 'series' 'sr1')) }
						)
					}
				}
			}
			$lc = New-TestLinkCollection
			Get-LinkFromTopPage ([Ref]$lc)
			@($lc.episodeLinks.Keys | Sort-Object) | Should -Be @('ep1', 'ep2')
			$lc.seriesLinks | Should -Be @('sr1')
		}
		It 'channelコンポーネントは警告なしで読み飛ばし、他のコンテンツは処理すること' {
			Mock Invoke-RestMethod {
				[PSCustomObject]@{ Result = [PSCustomObject]@{ components = @(
						[PSCustomObject]@{ type = 'channel' ; contents = @([PSCustomObject]@{ type = 'channel' ; content = [PSCustomObject]@{ id = 'tbs' } }) },
						[PSCustomObject]@{ type = 'newer' ; contents = @((New-Item 'episode' 'ep1')) }
					)
					}
				}
			}
			$lc = New-TestLinkCollection
			Get-LinkFromTopPage ([Ref]$lc)
			$lc.episodeLinks.Keys | Should -Be @('ep1')
			Should -Invoke Write-Warning -Times 0 -Exactly
		}
		It '種類別に振り分けられ、topicsは入れ子を参照すること' {
			Mock Invoke-RestMethod {
				[PSCustomObject]@{ Result = [PSCustomObject]@{ components = @(
							[PSCustomObject]@{ type = 'billboard' ; contents = @((New-Item 'specialMain' 'sm1')) },
							[PSCustomObject]@{ type = 'special' ; contents = @((New-Item 'special' 'sp1')) },
							[PSCustomObject]@{ type = 'talent' ; contents = @((New-Item 'talent' 't1')) },
							[PSCustomObject]@{ type = 'seasonEpisode' ; contents = @((New-Item 'season' 's1')) },
							[PSCustomObject]@{ type = 'topics' ; contents = [PSCustomObject]@{ Content = [PSCustomObject]@{ Content = @((New-Item 'episode' 'ep9')) } } }
						)
					}
				}
			}
			$lc = New-TestLinkCollection
			Get-LinkFromTopPage ([Ref]$lc)
			$lc.specialMainLinks | Should -Be @('sm1')
			$lc.specialLinks | Should -Be @('sp1')
			$lc.talentLinks | Should -Be @('t1')
			$lc.seasonLinks | Should -Be @('s1')
			$lc.episodeLinks.Keys | Should -Be @('ep9')
		}
		It '対象外のコンポーネントでは警告を出さないこと' {
			Mock Invoke-RestMethod {
				$types = @('banner', 'resume', 'favorite', 'onAirLiveEpisode', 'watchingSeries', 'similarSeries', 'watchlistReminder', 'welcome')
				[PSCustomObject]@{ Result = [PSCustomObject]@{ components = @($types.ForEach({ [PSCustomObject]@{ type = $_ ; contents = @() } })) } }
			}
			$lc = New-TestLinkCollection
			Get-LinkFromTopPage ([Ref]$lc)
			Should -Invoke Write-Warning -Times 0 -Exactly
		}
		It '未知のコンポーネントでは警告を出すこと' {
			Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ components = @([PSCustomObject]@{ type = 'somethingNew' ; contents = @() }) } } }
			$lc = New-TestLinkCollection
			Get-LinkFromTopPage ([Ref]$lc)
			Should -Invoke Write-Warning -Times 1 -Exactly
		}
		It 'コンポーネントのcontentsが<State>でも、ほかのコンポーネントの番組を取得すること' -ForEach @(@{ State = 'ない状態' ; Component = [PSCustomObject]@{ type = 'newer' } }, @{ State = 'null' ; Component = [PSCustomObject]@{ type = 'newer' ; contents = $null } }) {
			$script:lackComponent = $Component
			Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ components = @($script:lackComponent, [PSCustomObject]@{ type = 'newer' ; contents = @((New-Item 'episode' 'ep2')) }) } } }
			$lc = New-TestLinkCollection
			{ Get-LinkFromTopPage ([Ref]$lc) } | Should -Not -Throw
			$lc.episodeLinks.Keys | Should -Be @('ep2')
		}
		It '番組の項目が欠けていても(<State>)、例外にならず、ほかの番組を取得すること' -ForEach @(
			@{ State = 'endAtがない' ; Item = [PSCustomObject]@{ type = 'episode' ; content = [PSCustomObject]@{ id = 'ep1' } } ; Expected = @('ep1', 'ep2') }
			@{ State = 'contentがない' ; Item = [PSCustomObject]@{ type = 'episode' } ; Expected = @('ep2') }
			@{ State = 'contentがnull' ; Item = [PSCustomObject]@{ type = 'episode' ; content = $null } ; Expected = @('ep2') }
			@{ State = 'idがない' ; Item = [PSCustomObject]@{ type = 'series' ; content = [PSCustomObject]@{ title = 'x' } } ; Expected = @('ep2') }
			@{ State = 'typeがない' ; Item = [PSCustomObject]@{ content = [PSCustomObject]@{ id = 'ep1' } } ; Expected = @('ep2') }
		) {
			$script:lackItem = $Item
			Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ components = @([PSCustomObject]@{ type = 'newer' ; contents = @($script:lackItem, (New-Item 'episode' 'ep2')) }) } } }
			$lc = New-TestLinkCollection
			{ Get-LinkFromTopPage ([Ref]$lc) } | Should -Not -Throw
			@($lc.episodeLinks.Keys | Sort-Object) | Should -Be $Expected
		}
		It 'resultが空(v1廃止時の挙動)でも例外にならず警告を出すこと' {
			Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{} } }
			$lc = New-TestLinkCollection
			{ Get-LinkFromTopPage ([Ref]$lc) } | Should -Not -Throw
			Should -Invoke Write-Warning -Times 1 -Exactly
		}
	}
}

#----------------------------------------------------------------------
# サイトマップから番組ページのLinkを取得
#----------------------------------------------------------------------
Describe 'Get-LinkFromSiteMap' {
	Context 'モックチェック' {
		BeforeAll {
			$script:sitemapXml = [xml]@'
<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
  <url><loc>https://tver.jp/</loc></url>
  <url><loc>https://tver.jp/episodes/ep1</loc></url>
  <url><loc>https://tver.jp/episodes/ep1</loc></url>
  <url><loc>https://tver.jp/episodes/ep2</loc></url>
  <url><loc>https://tver.jp/series/sr1</loc></url>
  <url><loc>https://tver.jp/specials/keibalive/all26_0403</loc></url>
  <url><loc>https://tver.jp/specials/keibalive/all26_0404</loc></url>
  <url><loc>https://tver.jp/categories/drama</loc></url>
  <url><loc>https://tver.jp/live/ntv</loc></url>
  <url><loc>https://tver.jp/tags/golf</loc></url>
</urlset>
'@
		}
		BeforeEach {
			Mock Invoke-RestMethod { $script:sitemapXml }
			Mock Get-LinkFromKeyword {}
			Mock Write-Warning {}
		}
		AfterAll { $script:sitemapParseEpisodeOnly = $true }
		It 'サイトマップの形が変わっていても(<State>)、例外にならず、警告すること' -ForEach @(@{ State = '画面のHTML' ; Body = '<!DOCTYPE html><html></html>' }, @{ State = '空' ; Body = '' }, @{ State = '番組が0件' ; Body = [Xml]'<urlset/>' }, @{ State = '分割された一覧' ; Body = [Xml]'<sitemapindex><sitemap><loc>https://tver.jp/a.xml</loc></sitemap></sitemapindex>' }) {
			$script:lackBody = $Body
			Mock Invoke-RestMethod { $script:lackBody }
			$lc = New-TestLinkCollection
			{ Get-LinkFromSiteMap ([Ref]$lc) } | Should -Not -Throw
			Should -Invoke Write-Warning -Times 1 -Exactly
		}

		It 'エピソードのみ処理する設定ではエピソードだけを抽出すること' {
			$script:sitemapParseEpisodeOnly = $true
			$lc = New-TestLinkCollection
			Get-LinkFromSiteMap ([Ref]$lc)
			@($lc.episodeLinks.Keys | Sort-Object) | Should -Be @('ep1', 'ep2')
			$lc.seriesLinks.Count | Should -Be 0
			$lc.specialMainLinks.Count | Should -Be 0
			Should -Invoke Get-LinkFromKeyword -Times 0 -Exactly
		}
		It 'エピソード以外も処理する設定で例外にならないこと(categoryLinks未定義のリグレッション)' {
			$script:sitemapParseEpisodeOnly = $false
			$lc = New-TestLinkCollection
			{ Get-LinkFromSiteMap ([Ref]$lc) } | Should -Not -Throw
			Should -Invoke Write-Warning -Times 0 -Exactly
		}
		It 'キーワード処理経由(実際のリンクコレクション)でも例外にならずエピソードを返すこと' {
			$script:sitemapParseEpisodeOnly = $false
			{ $script:sitemapResult = @(Get-VideoLinksFromKeyword -keyword 'sitemap') } | Should -Not -Throw
			@($script:sitemapResult | Sort-Object) | Should -Be @('ep1', 'ep2')
			Should -Invoke Get-LinkFromKeyword -Times 1 -Exactly -ParameterFilter { $id -eq 'keibalive' -and $linkType -eq 'specialMainLinks' }
			Should -Invoke Get-LinkFromKeyword -Times 0 -Exactly -ParameterFilter { $linkType -eq 'specialLinks' }
		}
		It 'specialsはspecialMainLinksとして重複なく登録されること' {
			$script:sitemapParseEpisodeOnly = $false
			$lc = New-TestLinkCollection
			Get-LinkFromSiteMap ([Ref]$lc)
			$lc.seriesLinks | Should -Be @('sr1')
			$lc.specialMainLinks | Should -Be @('keibalive')
			$lc.specialLinks.Count | Should -Be 0
		}
		It 'categoriesはcategoryとして検索されること' {
			$script:sitemapParseEpisodeOnly = $false
			$lc = New-TestLinkCollection
			Get-LinkFromSiteMap ([Ref]$lc)
			Should -Invoke Get-LinkFromKeyword -Times 1 -Exactly -ParameterFilter { $id -eq 'drama' -and $linkType -eq 'category' }
			$lc.categoryLinks.Count | Should -Be 0
		}
	}
}

#----------------------------------------------------------------------
# マイページから番組ページのLinkを取得
#----------------------------------------------------------------------
Describe 'Get-LinkFromMyPage' {
	Context 'モックチェック' {
		BeforeEach { Mock Write-Warning {} ; Mock Get-SearchResult {} }

		It '未知のページ名では警告のみで例外を投げず、APIを呼ばないこと' {
			$lc = New-TestLinkCollection
			{ Get-LinkFromMyPage -Page 'unknown' -LinkCollection ([Ref]$lc) } | Should -Not -Throw
			Should -Invoke Write-Warning -Times 1 -Exactly
			Should -Invoke Get-SearchResult -Times 0 -Exactly
		}
		It '既知のページ名ではGet-SearchResultを呼ぶこと' {
			$lc = New-TestLinkCollection
			Get-LinkFromMyPage -Page 'later' -LinkCollection ([Ref]$lc)
			Should -Invoke Get-SearchResult -Times 1 -Exactly
		}
	}
}

#----------------------------------------------------------------------
# TVerのAPIを叩いて番組情報取得
#----------------------------------------------------------------------
Describe 'Get-VideoInfo' {
	Context 'モックチェック' {
		It '配信終了日時が実行環境のタイムゾーンに関係なくJSTで返ること' {
			# 1800622799 = 2027-01-22 12:59:59 UTC = 2027-01-22 21:59:59 JST
			Mock Invoke-RestMethod {
				if ($Uri -like '*callEpisode*') {
					[PSCustomObject]@{ Result = [PSCustomObject]@{
							Episode = [PSCustomObject]@{ Content = [PSCustomObject]@{ Id = 'ep1' ; SeriesTitle = 'S' ; Title = 'T' ; BroadcasterName = 'B' ; ProductionProviderName = 'P' ; BroadcastDateLabel = '' ; EndAt = 1800622799 ; version = 3 } }
							Series = [PSCustomObject]@{ Content = [PSCustomObject]@{ Id = 'sr1' } }
							Season = [PSCustomObject]@{ Content = [PSCustomObject]@{ Id = 's1' ; Title = '' } }
						}
					}
				} else { [PSCustomObject]@{ Description = 'd' ; No = '1' } }
			}
			$info = Get-VideoInfo -episodeID 'ep1'
			$info.endTime.ToString('yyyy-MM-dd HH:mm:ss') | Should -Be '2027-01-22 21:59:59'
		}
	}
}

#----------------------------------------------------------------------
# 放送局IDから放送局名を取得
#----------------------------------------------------------------------
Describe 'Get-BroadcasterName' {
	Context 'モックチェック' {
		It '対応表にある放送局IDから旧APIのBroadcasterNameと同じ名称が取得できること' {
			Get-BroadcasterName -broadcasterID 'tx' | Should -BeExactly 'テレ東'
			Get-BroadcasterName -broadcasterID 'cx' | Should -BeExactly 'フジテレビ'
		}
		It '整形前の名称(全角文字など)がそのまま返ること' {
			Get-BroadcasterName -broadcasterID 'bs4' | Should -BeExactly 'ＢＳ日本'
		}
		It '対応表にない放送局IDは$nullが返ること' {
			Get-BroadcasterName -broadcasterID 'unknown-station' | Should -BeNullOrEmpty
		}
		It '空の放送局IDは$nullが返ること' {
			Get-BroadcasterName -broadcasterID '' | Should -BeNullOrEmpty
		}
	}
}

#----------------------------------------------------------------------
# 番組情報の整形
#----------------------------------------------------------------------
Describe 'Format-VideoInfoText' {
	Context 'モックチェック' {
		BeforeEach { $script:removeSpecialNote = $false }
		It 'エピソード番号が1桁のときは頭0埋めして2桁になること' {
			(Format-VideoInfoText -seriesName 'S' -seasonName '' -episodeName 'T' -episodeNum '2' -broadcastDate '').episodeNum | Should -BeExactly '02'
		}
		It 'シーズン名が本編のときはシーズン名がクリアされること' {
			(Format-VideoInfoText -seriesName 'S' -seasonName '本編' -episodeName 'T' -episodeNum '1' -broadcastDate '').seasonName | Should -BeExactly ''
		}
		It 'シリーズ名がシーズン名を含むときはシーズン名がクリアされること' {
			(Format-VideoInfoText -seriesName 'ドラマ season2' -seasonName 'season2' -episodeName 'T' -episodeNum '3' -broadcastDate '').seasonName | Should -BeExactly ''
		}
		It 'シリーズ名とシーズン名が同じなら、シーズン名がクリアされること(<_>)' -ForEach @('勇者ヨシヒコと悪霊の鍵', 'a[b', 'C++(仮)') {
			# * 名前に正規表現の記号があっても、例外にならないこと
			(Format-VideoInfoText -seriesName $_ -seasonName $_ -episodeName 'T' -episodeNum '3' -broadcastDate '').seasonName | Should -BeExactly ''
		}
		It 'シーズン名がシリーズ名より詳しいときは、シーズン名を残すこと' {
			(Format-VideoInfoText -seriesName '相棒' -seasonName '相棒 season22' -episodeName 'T' -episodeNum '3' -broadcastDate '').seasonName | Should -BeExactly '相棒 season22'
		}
		It 'TVerの話数が1か10の倍数のときは、エピソード名の話数に直すこと(<Num>、<Name> → <Expected>)' -ForEach @(
			# * TVerは、話数を1や10の倍数で返すことがある(第1話が10、第2話が20など)
			@{ Num = '10' ; Name = '第1話 最悪の出会い' ; Expected = '01' }
			@{ Num = '20' ; Name = '第2話' ; Expected = '02' }
			@{ Num = '1' ; Name = '第12話' ; Expected = '12' }
			@{ Num = '0' ; Name = '第3話' ; Expected = '03' }
			@{ Num = '1' ; Name = '#7 誘拐された少女!' ; Expected = '07' }
			@{ Num = '1' ; Name = 'episode2' ; Expected = '02' }
			@{ Num = '1' ; Name = 'シーズン1 第18話(字)密輸' ; Expected = '18' }
		) {
			(Format-VideoInfoText -seriesName 'S' -seasonName '' -episodeName $Name -episodeNum $Num -broadcastDate '').episodeNum | Should -BeExactly $Expected
		}
		It '話数を直す必要がないときや、エピソード名に話数がないときは、TVerの話数のままにすること(<Num>、<Name> → <Expected>)' -ForEach @(
			@{ Num = '10' ; Name = '第10話' ; Expected = '10' }
			@{ Num = '10' ; Name = '最終回' ; Expected = '10' }
			@{ Num = '11' ; Name = '第1話の振り返り' ; Expected = '11' }
			@{ Num = '100' ; Name = '第100回 20年の歩み' ; Expected = '100' }
			@{ Num = '1' ; Name = '第十話' ; Expected = '01' }
			@{ Num = '1' ; Name = '100人に聞く' ; Expected = '01' }
		) {
			(Format-VideoInfoText -seriesName 'S' -seasonName '' -episodeName $Name -episodeNum $Num -broadcastDate '').episodeNum | Should -BeExactly $Expected
		}
		It 'TVerの話数が大きな数でも、例外にならないこと' {
			(Format-VideoInfoText -seriesName 'S' -seasonName '' -episodeName 'T' -episodeNum '20250117001' -broadcastDate '').episodeNum | Should -BeExactly '20250117001'
		}
		It '《》で挟まれた長い注記が設定有効時に除去されること' {
			$script:removeSpecialNote = $true
			(Format-VideoInfoText -seriesName 'S' -seasonName '' -episodeName 'T《これは十一文字以上の特別な注記です》' -episodeNum '3' -broadcastDate '').episodeName | Should -BeExactly 'T'
		}
		It '放送日に年が補完されること' {
			$result = Format-VideoInfoText -seriesName 'S' -seasonName '' -episodeName 'T' -episodeNum '3' -broadcastDate ((Get-Date).AddDays(-1).ToString('M月d日') + '(月)放送')
			$result.broadcastDate | Should -Match '^[0-9]{4}年[0-9]{2}月[0-9]{2}日'
		}
	}
}

#----------------------------------------------------------------------
# 放送局IDと放送局名の対応を対応表に追記
#----------------------------------------------------------------------
Describe 'Add-BroadcasterMapping' {
	BeforeEach {
		$script:origBroadcasterDir = $script:broadcasterDir
		$script:origBroadcasterMap = $script:broadcasterMap
		$script:broadcasterDir = Join-Path ([System.IO.Path]::GetTempPath()) ('bc_{0}' -f [Guid]::NewGuid().ToString('N'))
		[System.IO.Directory]::CreateDirectory($script:broadcasterDir) | Out-Null
		$script:confPath = Join-Path $script:broadcasterDir 'broadcaster.conf'
		[System.IO.File]::WriteAllText($script:confPath, "# コメント`n`naab`t秋田朝日放送`nftv`t福島テレビ`nytv`t読売テレビ`n", [System.Text.UTF8Encoding]::new($false))
		$script:broadcasterMap = $null
	}
	AfterEach {
		[System.IO.Directory]::Delete($script:broadcasterDir, $true)
		$script:broadcasterDir = $script:origBroadcasterDir
		$script:broadcasterMap = $script:origBroadcasterMap
	}
	It 'IDの昇順になる位置に追記し、読み込み済みの対応表にも反映すること' {
		Get-BroadcasterName -broadcasterID 'aab' | Out-Null
		Add-BroadcasterMapping -broadcasterID 'ftb' -broadcasterName '福井テレビ' 6>$null | Should -BeTrue
		(Get-Content -LiteralPath $script:confPath -Encoding UTF8) -join '|' | Should -BeExactly '# コメント||aab	秋田朝日放送|ftb	福井テレビ|ftv	福島テレビ|ytv	読売テレビ'
		Get-BroadcasterName -broadcasterID 'ftb' | Should -BeExactly '福井テレビ'
	}
	It '最大のIDは末尾に追記し、BOMや改行コードを壊さないこと' {
		Add-BroadcasterMapping -broadcasterID 'zzz' -broadcasterName 'テスト局' 6>$null | Should -BeTrue
		$bytes = [System.IO.File]::ReadAllBytes($script:confPath)
		($bytes[0..2] -join ',') | Should -Not -Be '239,187,191'
		[System.IO.File]::ReadAllText($script:confPath) | Should -BeExactly "# コメント`n`naab`t秋田朝日放送`nftv`t福島テレビ`nytv`t読売テレビ`nzzz`tテスト局`n"
	}
	It 'すでに登録済みのIDは追記しないこと' {
		Add-BroadcasterMapping -broadcasterID 'ftv' -broadcasterName '別名' 6>$null | Should -BeFalse
		[System.IO.File]::ReadAllText($script:confPath) | Should -Not -Match '別名'
	}
	It '不正なID・空の名前・IDと同じ名前は追記しないこと' {
		Add-BroadcasterMapping -broadcasterID '' -broadcasterName 'A' | Should -BeFalse
		Add-BroadcasterMapping -broadcasterID 'a b' -broadcasterName 'A' | Should -BeFalse
		Add-BroadcasterMapping -broadcasterID "x`ty" -broadcasterName 'A' | Should -BeFalse
		Add-BroadcasterMapping -broadcasterID 'abc' -broadcasterName '  ' | Should -BeFalse
		Add-BroadcasterMapping -broadcasterID 'abc' -broadcasterName 'abc' | Should -BeFalse
		[System.IO.File]::ReadAllText($script:confPath) | Should -Not -Match 'abc'
	}
	It '放送局名の改行・タブは空白に置き換えること' {
		Add-BroadcasterMapping -broadcasterID 'new1' -broadcasterName "A`tB`r`nC" 6>$null | Should -BeTrue
		(Get-Content -LiteralPath $script:confPath -Encoding UTF8) | Should -Contain "new1`tA B C"
	}
	It '対応表を読み込めなくても例外にならず$falseを返すこと' {
		Remove-Item -LiteralPath $script:confPath -Force
		{ Add-BroadcasterMapping -broadcasterID 'new1' -broadcasterName 'A' } | Should -Not -Throw
		Add-BroadcasterMapping -broadcasterID 'new1' -broadcasterName 'A' | Should -BeFalse
	}
}

#----------------------------------------------------------------------
# 番組情報取得(新世代API)
#----------------------------------------------------------------------
Describe 'Get-VideoInfo(新世代API)' {
	Context 'モックチェック' {
		BeforeAll {
			# 新世代API(contents-api v2/episodes)のレスポンスを生成
			function New-ContentsApiResponse {
				[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'テスト用のオブジェクトを生成するだけで状態を変更しない')]
				Param ([String]$broadcasterID = 'tx')
				[PSCustomObject]@{
					episode = [PSCustomObject]@{
						id                    = 'ep1'
						title                 = 'T'
						broadcast_provider_id = $broadcasterID
						production_provider   = [PSCustomObject]@{ display_name = '制作局' }
						broadcast_date_label  = ''
						description           = 'D &amp; E'
						index_no              = 2
						is_subtitle           = $true
						end_at                = '2027-01-22T12:59:59Z'
						view_status           = [PSCustomObject]@{ end_at = 1800622799 }
						duration              = 1384
						genres                = @([PSCustomObject]@{ id = 'anime' ; name = 'アニメ／ヒーロー' }, [PSCustomObject]@{ id = 'drama' ; name = 'ドラマ' })
					}
					season  = [PSCustomObject]@{ id = 's1' ; title = '本編' }
					series  = [PSCustomObject]@{ id = 'sr1' ; title = 'S' }
				}
			}
			# 旧API(callEpisode + statics)のレスポンスを生成
			function New-LegacyApiResponse {
				[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'テスト用のオブジェクトを生成するだけで状態を変更しない')]
				Param ([String]$uri)
				if ($uri -like '*callEpisode*') {
					[PSCustomObject]@{ Result = [PSCustomObject]@{
							Episode = [PSCustomObject]@{ Content = [PSCustomObject]@{ Id = 'ep1' ; SeriesTitle = 'S' ; Title = 'T' ; BroadcasterName = '旧API放送局名' ; ProductionProviderName = 'P' ; BroadcastDateLabel = '' ; EndAt = 1800622799 ; version = 3 } }
							Series = [PSCustomObject]@{ Content = [PSCustomObject]@{ Id = 'sr1' } }
							Season = [PSCustomObject]@{ Content = [PSCustomObject]@{ Id = 's1' ; Title = '' } }
						}
					}
				} else { [PSCustomObject]@{ Description = 'd' ; No = '1' } }
			}
		}
		BeforeEach { $script:unknownBroadcasterID = @{} ; Mock Add-BroadcasterMapping { $true } }
		It '新世代APIの1回の呼び出しで番組情報が取得でき、旧APIは呼ばれないこと' {
			Mock Invoke-RestMethod { New-ContentsApiResponse }
			$info = Get-VideoInfo -episodeID 'ep1'
			$info.seriesName | Should -BeExactly 'S'
			$info.seriesID | Should -BeExactly 'sr1'
			$info.seasonName | Should -BeExactly ''
			$info.seasonID | Should -BeExactly 's1'
			$info.episodeID | Should -BeExactly 'ep1'
			$info.episodeNum | Should -BeExactly '02'
			$info.mediaName | Should -BeExactly 'テレ東'
			$info.providerName | Should -BeExactly '制作局'
			$info.descriptionText | Should -BeExactly 'D & E'
			$info.isSubtitle | Should -BeTrue
			$info.genre | Should -BeExactly 'anime／アニメ／ヒーロー／drama／ドラマ'
			$info.duration | Should -Be 1384
			$info.versionNum | Should -BeNullOrEmpty
			$info.endTime.ToString('yyyy-MM-dd HH:mm:ss') | Should -Be '2027-01-22 21:59:59'
			Should -Invoke Invoke-RestMethod -Times 1 -Exactly
			Should -Invoke Invoke-RestMethod -Times 0 -Exactly -ParameterFilter { $Uri -like '*platform-api*' }
		}
		It '放送局名は制作局(production_provider)ではなく対応表の放送局名になること' {
			Mock Invoke-RestMethod { New-ContentsApiResponse -broadcasterID 'bs9' }
			(Get-VideoInfo -episodeID 'ep1').mediaName | Should -BeExactly 'WOWOW'
		}
		It '対応表にない放送局IDは旧APIの放送局名になり、警告が1回だけ表示されること' {
			Mock Invoke-RestMethod { if ($Uri -like '*contents-api*') { New-ContentsApiResponse -broadcasterID 'newstation' } else { New-LegacyApiResponse -uri $Uri } }
			Mock Write-Warning {}
			$info1 = Get-VideoInfo -episodeID 'ep1'
			$info2 = Get-VideoInfo -episodeID 'ep1'
			$info1.mediaName | Should -BeExactly '旧API放送局名'
			$info2.mediaName | Should -BeExactly '旧API放送局名'
			Should -Invoke Write-Warning -Times 1 -Exactly
		}
		It '旧APIで放送局名が取得できたときは、対応表への追記を試みること' {
			Mock Invoke-RestMethod { if ($Uri -like '*contents-api*') { New-ContentsApiResponse -broadcasterID 'newstation' } else { New-LegacyApiResponse -uri $Uri } }
			Mock Write-Warning {}
			Get-VideoInfo -episodeID 'ep1' | Out-Null
			Should -Invoke Add-BroadcasterMapping -Times 1 -Exactly -ParameterFilter { $broadcasterID -eq 'newstation' -and $broadcasterName -eq '旧API放送局名' }
		}
		It '旧APIでも取得できないときは、対応表への追記をしないこと' {
			Mock Invoke-RestMethod { if ($Uri -like '*contents-api*') { New-ContentsApiResponse -broadcasterID 'newstation' } else { throw 'legacy API failed' } }
			Get-VideoInfo -episodeID 'ep1' 3>$null | Out-Null
			Should -Invoke Add-BroadcasterMapping -Times 0 -Exactly
		}
		It '対応表になく旧APIでも取得できないときは放送局IDがそのまま使われること' {
			Mock Invoke-RestMethod { if ($Uri -like '*contents-api*') { New-ContentsApiResponse -broadcasterID 'newstation' } else { throw 'legacy API failed' } }
			(Get-VideoInfo -episodeID 'ep1' 3>$null).mediaName | Should -BeExactly 'newstation'
		}
		It '新世代APIの呼び出しに失敗したときは旧APIにフォールバックすること' {
			Mock Invoke-RestMethod { if ($Uri -like '*contents-api*') { throw 'contents API failed' } else { New-LegacyApiResponse -uri $Uri } }
			$info = Get-VideoInfo -episodeID 'ep1'
			$info.mediaName | Should -BeExactly '旧API放送局名'
			$info.episodeID | Should -BeExactly 'ep1'
		}
		It '新世代APIのレスポンスにepisodeがないときは旧APIにフォールバックすること' {
			Mock Invoke-RestMethod { if ($Uri -like '*contents-api*') { [PSCustomObject]@{ code = 4002 } } else { New-LegacyApiResponse -uri $Uri } }
			(Get-VideoInfo -episodeID 'ep1').mediaName | Should -BeExactly '旧API放送局名'
		}
		It '新世代APIに番組名とエピソード名の両方がないときは、旧APIにフォールバックすること(ファイル名が「.mp4」にならないように)' {
			Mock Invoke-RestMethod { if ($Uri -like '*contents-api*') { $response = New-ContentsApiResponse ; $response.episode.title = $null ; $response.series.title = $null ; $response } else { New-LegacyApiResponse -uri $Uri } }
			(Get-VideoInfo -episodeID 'ep1').seriesName | Should -BeExactly 'S'
		}
		It '新世代APIの項目が<State>でも、番組名があれば、例外にならず、ほかは空の値と話数00で返し、旧APIを呼ばないこと' -ForEach @(@{ State = 'null' }, @{ State = 'ない状態' }) {
			$script:lackState = $State
			Mock Invoke-RestMethod {
				$response = New-ContentsApiResponse
				foreach ($name in 'title', 'production_provider', 'broadcast_date_label', 'description', 'index_no', 'genres') {
					if ($script:lackState -eq 'null') { $response.episode.$name = $null } else { $response.episode.PSObject.Properties.Remove($name) }
				}
				if ($script:lackState -eq 'null') { $response.season = $null } else { $response.PSObject.Properties.Remove('season') }
				return $response
			}
			$info = Get-VideoInfo -episodeID 'ep1'
			$info.episodeID | Should -BeExactly 'ep1'
			$info.episodeNum | Should -BeExactly '00'
			$info.seriesName | Should -BeExactly (New-ContentsApiResponse).series.title
			foreach ($name in 'seasonName', 'episodeName', 'broadcastDate') { $info.$name | Should -BeExactly '' -Because $name }
			Should -Invoke Invoke-RestMethod -Times 0 -Exactly -ParameterFilter { $Uri -like '*platform-api*' }
		}
		It '配信終了日時のview_statusがなければ、end_atを使うこと' {
			Mock Invoke-RestMethod { $response = New-ContentsApiResponse ; $response.episode.PSObject.Properties.Remove('view_status') ; $response }
			(Get-VideoInfo -episodeID 'ep1').endTime.ToString('yyyy-MM-dd HH:mm:ss') | Should -Be '2027-01-22 21:59:59'
		}
	}
}

#----------------------------------------------------------------------
# 新着・まもなく配信終了の番組の一覧
#----------------------------------------------------------------------
Describe '新着とまもなく配信終了の番組の取得' {
	BeforeEach {
		Mock Write-Warning {}
		Mock Invoke-StatisticsCheck {}
		$script:toNum = 100
		$script:toList = [PSCustomObject]@{ IsComplete = $true ; EpisodeLinks = @{ ep1 = 0 ; epNew1 = 50 } }
		Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ Contents = [PSCustomObject]@{ Contents = @(1..$script:toNum | ForEach-Object { New-Item 'episode' "ep$_" (1000 + $_) }) } } } }
		Mock Get-TopicEpisodeList { $script:toList }
	}

	It '<topic>が上限に達したときは、一覧にしかない番組を足すこと(終了日時は、分かっているものを残す)' -ForEach @(@{ topic = 'new' } ; @{ topic = 'end' }) {
		$result = @(Get-VideoLinksFromKeyword "$topic/drama")
		$result.Count | Should -Be 101
		$script:videoEndAtMap['ep1'] | Should -Be 1001
		$script:videoEndAtMap['epNew1'] | Should -Be 50
		Should -Invoke Get-TopicEpisodeList -Times 1 -Exactly -ParameterFilter { ($Topic -eq $topic) -and ($Genre -eq 'drama') }
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '上限に達していないときは、一覧を取得しないこと' {
		$script:toNum = 30
		@(Get-VideoLinksFromKeyword 'new/sports').Count | Should -Be 30
		Should -Invoke Get-TopicEpisodeList -Times 0 -Exactly
	}
	It '一覧を最後まで取得できないときは、警告を出し、取得できた番組だけを足すこと' {
		$script:toList.IsComplete = $false
		@(Get-VideoLinksFromKeyword 'end/all').Count | Should -Be 101
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.EpisodeListIncomplete -f 'end/all') }
	}
}

Describe 'Get-TopicEpisodeList' {
	BeforeEach {
		$script:tpURLs = [System.Collections.Generic.List[String]]::new()
		$script:tpBroken = ''
		Mock Invoke-RestMethod {
			$script:tpURLs.Add([String]$Uri)
			$isFirst = $Uri -notmatch 'cursor='
			if (!$isFirst -and ($script:tpBroken -eq 'error')) { throw 'network' }
			if (!$isFirst -and ($script:tpBroken -eq 'shape')) { return [PSCustomObject]@{ other = 1 } }
			$items = @([PSCustomObject]@{ item_type = 'episode' ; id = $(if ($isFirst) { 'ep1' } else { 'ep2' }) ; sub_caption = '終了まで1週間以上' } ; [PSCustomObject]@{ item_type = 'series' ; id = 'sr1' })
			[PSCustomObject]@{ floor = [PSCustomObject]@{ sections = @([PSCustomObject]@{ items = $items }) ; cursor = $(if ($isFirst) { '1:ep1' } else { $null }) } }
		}
	}

	It '<topic>/<genre>の番組を、最後のページまで返すこと' -ForEach @(
		@{ topic = 'new' ; genre = 'all' ; first = 'newer' ; second = 'newer?cursor=1%3Aep1' }
		@{ topic = 'end' ; genre = 'drama' ; first = 'ending_soon?filter=drama' ; second = 'ending_soon?filter=drama&cursor=1%3Aep1' }
	) {
		$result = Get-TopicEpisodeList -Topic $topic -Genre $genre
		$result.IsComplete | Should -BeTrue
		@($result.EpisodeLinks.Keys | Sort-Object) | Should -Be @('ep1', 'ep2')
		@($script:tpURLs) | Should -Be @("https://contents-api.tver.jp/contents/api/v1/page/$first", "https://contents-api.tver.jp/contents/api/v1/page/$second")
	}
	It '続きを取得できないとき(<broken>)は、そこまでの番組を、最後まで取得できていないものとして返すこと' -ForEach @(@{ broken = 'error' } ; @{ broken = 'shape' }) {
		$script:tpBroken = $broken
		$result = Get-TopicEpisodeList -Topic 'new' -Genre 'all'
		$result.IsComplete | Should -BeFalse
		@($result.EpisodeLinks.Keys) | Should -Be @('ep1')
	}
}

#----------------------------------------------------------------------
# タグの番組の一覧
#----------------------------------------------------------------------
Describe 'Get-TagEpisodeList' {
	BeforeEach {
		$script:tlURLs = [System.Collections.Generic.List[String]]::new()
		$script:tlPages = @{ '' = @{ ids = @('ep1', 'ep2') ; next = 'a+b=' } ; 'a+b=' = @{ ids = @('ep3') ; next = $null } }
		Mock Invoke-RestMethod {
			$script:tlURLs.Add([String]$Uri)
			if ($Uri -notmatch '/list\?') { return [PSCustomObject]@{ floor = [PSCustomObject]@{ sections = @([PSCustomObject]@{ section_id = 'tag-episode-summary-section' ; total_count = 3 }) } } }
			$page = $script:tlPages[$(if ($Uri -match 'cursor=([^&]+)') { [Uri]::UnescapeDataString($Matches[1]) } else { '' })]
			if (!$page) { throw 'network' }
			$items = @($page.ids | ForEach-Object { [PSCustomObject]@{ item_type = 'episode' ; id = $_ ; sub_caption = $(if ($_ -eq 'ep1') { '1/2(土)23:59 終了' } else { '終了まで1週間以上' }) } })
			[PSCustomObject]@{ floor = [PSCustomObject]@{ sections = @([PSCustomObject]@{ items = $items }) ; cursor = $page.next } }
		}
	}

	It '指定したタグの番組と終了日時を、最後のページまで返すこと' {
		$result = Get-TagEpisodeList -Tag 'drama'
		$result.IsComplete | Should -BeTrue
		$result.TotalCount | Should -Be 3
		@($result.EpisodeLinks.Keys | Sort-Object) | Should -Be @('ep1', 'ep2', 'ep3')
		$result.EpisodeLinks['ep1'] | Should -BeGreaterThan 0
		$result.EpisodeLinks['ep2'] | Should -Be 0
		$script:tlURLs[0] | Should -BeExactly 'https://contents-api.tver.jp/contents/api/v2/page/tags/drama?type=episode&sort=newest'
	}
	It '件数が、すでに分かっている番組の数を超えていなければ、一覧を取得しないこと' {
		$result = Get-TagEpisodeList -Tag 'drama' -KnownCount 3
		$result.IsComplete | Should -BeTrue
		$result.EpisodeLinks.Count | Should -Be 0
		$script:tlURLs.Count | Should -Be 1
	}
	It '途中で失敗したら、そこまでの番組を、最後まで取得できていないものとして返すこと' {
		$script:tlPages.Remove('a+b=')
		$result = Get-TagEpisodeList -Tag 'drama'
		$result.IsComplete | Should -BeFalse
		@($result.EpisodeLinks.Keys | Sort-Object) | Should -Be @('ep1', 'ep2')
	}
}

Describe 'ConvertFrom-TagEndLabel' {
	It '「<label>」(今は<now>)は、<expected>になること' -ForEach @(
		@{ label = '1/8(金)8:59 終了' ; now = '2027-01-01T03:00:00Z' ; expected = '2027-01-07T23:59:00Z' }
		@{ label = '1/2(土)0:59 終了' ; now = '2026-12-30T03:00:00Z' ; expected = '2027-01-01T15:59:00Z' }
		@{ label = '1/1(金)9:00 終了' ; now = '2027-01-01T03:00:00Z' ; expected = '2027-01-01T00:00:00Z' }
		@{ label = '12/31(木)23:59 終了' ; now = '2026-12-31T15:00:30Z' ; expected = '2026-12-31T14:59:00Z' }
	) {
		ConvertFrom-TagEndLabel -Label $label -Now ([DateTimeOffset]$now) | Should -Be ([DateTimeOffset]$expected).ToUnixTimeSeconds()
	}
	It '「<label>」のように、日時が分からないものは0になること' -ForEach @(@{ label = '終了まで1週間以上' } ; @{ label = '' } ; @{ label = '2/30(火)1:00 終了' } ; @{ label = '13/1(金)1:00 終了' }) {
		ConvertFrom-TagEndLabel -Label $label | Should -Be 0
	}
}

#----------------------------------------------------------------------
# 字幕がある番組の一覧
#----------------------------------------------------------------------
Describe 'Get-SubtitledEpisodeIDSet' {
	BeforeEach {
		# 応答の代わり。続きの位置(cursor)ごとに、番組と次の位置を決める
		$script:stTotal = 3
		$script:stPages = @{ '' = @{ ids = @('ep1', 'ep2') ; next = 'a+b=' } ; 'a+b=' = @{ ids = @('ep2', 'EP3') ; next = $null } }
		$script:stURLs = [System.Collections.Generic.List[String]]::new()
		Mock Invoke-RestMethod {
			$script:stURLs.Add([String]$Uri)
			if ($Uri -notmatch '/list\?') {
				return [PSCustomObject]@{ floor = [PSCustomObject]@{ sections = @(
							[PSCustomObject]@{ section_id = 'tag-series-summary-section' ; total_count = 999 }
							[PSCustomObject]@{ section_id = 'tag-episode-summary-section' ; total_count = $script:stTotal }) }
				}
			}
			$cursor = if ($Uri -match 'cursor=([^&]+)') { [Uri]::UnescapeDataString($Matches[1]) } else { '' }
			$page = $script:stPages[$cursor]
			if (!$page) { throw 'network' }
			$items = @($page.ids | ForEach-Object { [PSCustomObject]@{ item_type = 'episode' ; id = $_ } }) + [PSCustomObject]@{ item_type = 'banner' ; id = 'bn1' }
			$floor = [PSCustomObject]@{ sections = @([PSCustomObject]@{ items = $items }) }
			if ($page.next) { $floor | Add-Member -NotePropertyName 'cursor' -NotePropertyValue $page.next }
			[PSCustomObject]@{ floor = $floor }
		}
	}
	It '続きの位置をたどって、最後のページまでのエピソードIDを重複なく返すこと' {
		$result = Get-SubtitledEpisodeIDSet
		@($result | Sort-Object) | Should -Be @('ep1', 'ep2', 'EP3')
		$result.Contains('ep3') | Should -BeTrue
		$script:stURLs.Count | Should -Be 3
		$script:stURLs[2] | Should -BeExactly 'https://contents-api.tver.jp/contents/api/v2/page/tags/texttrackon/list?type=episode&sort=newest&cursor=a%2Bb%3D'
	}
	It '取得できた件数が、TVerの示す件数より少なければ、$nullを返すこと' {
		$script:stTotal = 4
		Get-SubtitledEpisodeIDSet | Should -BeNullOrEmpty
	}
	It '全体の件数が分からなければ、一覧を取得せずに$nullを返すこと' {
		$script:stTotal = 0
		Get-SubtitledEpisodeIDSet | Should -BeNullOrEmpty
		$script:stURLs.Count | Should -Be 1
	}
	It '途中のページの取得に失敗したら、例外にせず$nullを返すこと' {
		$script:stPages.Remove('a+b=')
		{ $script:stResult = Get-SubtitledEpisodeIDSet } | Should -Not -Throw
		$script:stResult | Should -BeNullOrEmpty
	}
	It '続きの位置が終わらない応答でも、止まらずに$nullを返すこと' {
		$script:stPages['a+b='].next = 'a+b='
		Get-SubtitledEpisodeIDSet | Should -BeNullOrEmpty
		$script:stURLs.Count | Should -Be 201
	}
}

#----------------------------------------------------------------------
# 新世代APIの番組情報の並列先読み(リスト作成用)
#----------------------------------------------------------------------
Describe 'Get-EpisodeIDSortedByEndAt' {
	AfterEach { Remove-Variable -Name videoInfoPrefetch -Scope Script -ErrorAction SilentlyContinue }
	It '終了日時が近い順に並べ、不明(0・未登録)は末尾に収集順で並べること' {
		$map = @{ epA = 300 ; epB = 0 ; epC = 100 ; epE = 200 }
		(Get-EpisodeIDSortedByEndAt -EpisodeIDs @('epA', 'epB', 'epC', 'epD', 'epE') -EndAtMap $map) -join ',' | Should -BeExactly 'epC,epE,epA,epB,epD'
	}
	It '終了日時が同じものは元の順序を保つこと' {
		$map = @{ epA = 100 ; epB = 100 ; epC = 50 }
		(Get-EpisodeIDSortedByEndAt -EpisodeIDs @('epA', 'epB', 'epC') -EndAtMap $map) -join ',' | Should -BeExactly 'epC,epA,epB'
	}
	It '空・1件でも例外にならず、そのまま返すこと' {
		@(Get-EpisodeIDSortedByEndAt -EpisodeIDs @()).Count | Should -Be 0
		@(Get-EpisodeIDSortedByEndAt -EpisodeIDs @('epA')) | Should -BeExactly 'epA'
	}
	It 'FetchUnknownなしでは先読みを呼ばないこと' {
		Mock Request-VideoInfoBatch {}
		Get-EpisodeIDSortedByEndAt -EpisodeIDs @('epA', 'epB') | Out-Null
		Should -Invoke Request-VideoInfoBatch -Times 0 -Exactly
	}
	It 'FetchUnknown指定では先読みした応答のend_at(view_status優先、無ければend_at)で並べること' {
		Mock Request-VideoInfoBatch {
			$script:videoInfoPrefetch = @{
				epA = ('{"episode":{"view_status":{"end_at":300}}}' | ConvertFrom-Json)
				epB = ('{"episode":{"end_at":"2030-01-01T00:00:00+09:00"}}' | ConvertFrom-Json)
				epC = ('{"episode":{"view_status":{"end_at":100}}}' | ConvertFrom-Json)
			}
		}
		# epBのend_atは2030年(= 約1.89e9秒)なのでepA,epCより後ろになる。epD(取得失敗)は末尾
		(Get-EpisodeIDSortedByEndAt -EpisodeIDs @('epA', 'epB', 'epC', 'epD') -FetchUnknown) -join ',' | Should -BeExactly 'epC,epA,epB,epD'
	}
	It '先読みが例外になっても並べ替えを続けること' {
		Mock Request-VideoInfoBatch { throw 'network' }
		(Get-EpisodeIDSortedByEndAt -EpisodeIDs @('epA', 'epB') -FetchUnknown) -join ',' | Should -BeExactly 'epA,epB'
	}
	It '20件を超える場合は分割して先読みすること' {
		Mock Request-VideoInfoBatch {}
		$ids = 1..45 | ForEach-Object { 'ep{0}' -f $_ }
		Get-EpisodeIDSortedByEndAt -EpisodeIDs $ids -FetchUnknown | Out-Null
		Should -Invoke Request-VideoInfoBatch -Times 3 -Exactly
	}
}

Describe 'Get-VideoInfoPrefetchSubtitle' {
	AfterEach { Remove-Variable -Name videoInfoPrefetch -Scope Script -ErrorAction SilentlyContinue }

	It '先読みした番組情報から、字幕の有無を返し、番組情報は消さないこと' {
		$script:videoInfoPrefetch = @{
			epYES = ('{"episode":{"id":"epYES","is_subtitle":true}}' | ConvertFrom-Json)
			epNO  = ('{"episode":{"id":"epNO","is_subtitle":false}}' | ConvertFrom-Json)
			epUNK = ('{"episode":{"id":"epUNK"}}' | ConvertFrom-Json)
		}
		Get-VideoInfoPrefetchSubtitle -EpisodeID 'epYES' | Should -BeTrue
		Get-VideoInfoPrefetchSubtitle -EpisodeID 'epNO' | Should -BeFalse
		Get-VideoInfoPrefetchSubtitle -EpisodeID 'epNO' | Should -Not -BeNullOrEmpty
		Get-VideoInfoPrefetchSubtitle -EpisodeID 'epUNK' | Should -BeNullOrEmpty
		Get-VideoInfoPrefetchSubtitle -EpisodeID 'epNONE' | Should -BeNullOrEmpty
		$script:videoInfoPrefetch.Count | Should -Be 3
	}

	It '先読みしていないときは、分からない($null)と返すこと' {
		Remove-Variable -Name videoInfoPrefetch -Scope Script -ErrorAction SilentlyContinue
		Get-VideoInfoPrefetchSubtitle -EpisodeID 'ep1' | Should -BeNullOrEmpty
	}
}

Describe 'Request-VideoInfoBatch / Clear-VideoInfoPrefetch' {
	BeforeAll {
		# * HttpClientはMockできないため、通信せずに応答を返すHttpMessageHandlerを差し込む
		if (-not ('TVerRecTest.FakeEpisodeHandler' -as [Type])) {
			Add-Type -TypeDefinition @'
using System.Collections.Generic;
using System.Net;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;
namespace TVerRecTest {
	public class FakeEpisodeHandler : HttpMessageHandler {
		public Dictionary<string, string> Bodies = new Dictionary<string, string>();
		public List<HttpRequestMessage> Requests = new List<HttpRequestMessage>();
		public bool Disposed;
		protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) {
			lock (Requests) { Requests.Add(request); }
			string[] segments = request.RequestUri.Segments;
			string id = segments[segments.Length - 1];
			if (id == "epTHROW") { return Task.FromException<HttpResponseMessage>(new HttpRequestException("network error")); }
			string body;
			if (Bodies.TryGetValue(id, out body)) { return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent(body) }); }
			return Task.FromResult(new HttpResponseMessage(HttpStatusCode.NotFound));
		}
		protected override void Dispose(bool disposing) { Disposed = true; base.Dispose(disposing); }
	}
}
'@
		}
		function script:Get-TestEpisodeJson {
			Param ([String]$Id)
			[PSCustomObject]@{
				episode = [PSCustomObject]@{
					id = $Id ; title = 'T' ; broadcast_provider_id = 'tx' ; production_provider = [PSCustomObject]@{ display_name = '制作局' }
					broadcast_date_label = '' ; description = 'D' ; index_no = 2 ; is_subtitle = $true ; view_status = [PSCustomObject]@{ end_at = 1800622799 }
				}
				season  = [PSCustomObject]@{ id = 's1' ; title = '本編' }
				series  = [PSCustomObject]@{ id = 'sr1' ; title = 'S' }
			} | ConvertTo-Json -Depth 5 -Compress
		}
	}
	BeforeEach {
		Clear-VideoInfoPrefetch
		$script:unknownBroadcasterID = @{}
		$script:fakeHandler = [TVerRecTest.FakeEpisodeHandler]::new()
		$script:fakeHandler.Bodies['epOK1'] = Get-TestEpisodeJson 'epOK1'
		$script:fakeHandler.Bodies['epOK2'] = Get-TestEpisodeJson 'epOK2'
		$script:videoInfoHttpClient = [System.Net.Http.HttpClient]::new($script:fakeHandler)
	}
	AfterAll { Clear-VideoInfoPrefetch }

	It '成功した応答だけを格納し、HTTPエラーや通信エラーの番組は格納しないこと' {
		{ Request-VideoInfoBatch -episodeIDs @('epOK1', 'ep404', 'epTHROW', 'epOK2') } | Should -Not -Throw
		@($script:videoInfoPrefetch.Keys | Sort-Object) | Should -Be @('epOK1', 'epOK2')
		$script:videoInfoPrefetch['epOK1'].episode.id | Should -BeExactly 'epOK1'
		$script:fakeHandler.Requests.Count | Should -Be 4
	}
	It '新世代APIのURLに、共通のHTTPヘッダーを付けて送信すること' {
		Request-VideoInfoBatch -episodeIDs @('epOK1')
		$request = $script:fakeHandler.Requests[0]
		$request.RequestUri.AbsoluteUri | Should -BeExactly 'https://contents-api.tver.jp/contents/api/v2/episodes/epOK1'
		@($request.Headers.GetValues('x-tver-platform-type')) | Should -Be @('web')
		@($request.Headers.GetValues('X-Forwarded-For')) | Should -Be @($script:jpIP)
	}
	It '重複したIDは1回だけ送ること' {
		Request-VideoInfoBatch -episodeIDs @('epOK1', 'epOK1')
		$script:fakeHandler.Requests.Count | Should -Be 1
	}
	It '空の配列でも例外にならないこと' {
		{ Request-VideoInfoBatch -episodeIDs @() } | Should -Not -Throw
		$script:fakeHandler.Requests.Count | Should -Be 0
	}
	It '続けて呼ぶと、先読み結果に追加し、HttpClientを使い回すこと' {
		$client = $script:videoInfoHttpClient
		Request-VideoInfoBatch -episodeIDs @('epOK1')
		Request-VideoInfoBatch -episodeIDs @('epOK2')
		[Object]::ReferenceEquals($client, $script:videoInfoHttpClient) | Should -BeTrue
		$script:videoInfoPrefetch.Count | Should -Be 2
	}
	It 'Get-VideoInfoは先読み済みの応答を使って通信せず、使った応答は破棄すること' {
		Mock Invoke-RestMethod { throw 'should not be called' }
		Request-VideoInfoBatch -episodeIDs @('epOK1')
		$info = Get-VideoInfo -episodeID 'epOK1'
		$info.episodeID | Should -BeExactly 'epOK1'
		$info.seriesName | Should -BeExactly 'S'
		$info.mediaName | Should -BeExactly 'テレ東'
		$script:videoInfoPrefetch.ContainsKey('epOK1') | Should -BeFalse
		Should -Invoke Invoke-RestMethod -Times 0 -Exactly
	}
	It 'Get-VideoInfoは先読みできなかった番組を従来どおり個別に取得すること' {
		Mock Invoke-RestMethod { Get-TestEpisodeJson 'ep404' | ConvertFrom-Json }
		Request-VideoInfoBatch -episodeIDs @('ep404')
		(Get-VideoInfo -episodeID 'ep404').episodeID | Should -BeExactly 'ep404'
		Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -like '*contents-api*ep404' }
	}
	It 'Clear-VideoInfoPrefetchで、HttpClientを破棄し、先読み結果を削除すること' {
		Request-VideoInfoBatch -episodeIDs @('epOK1')
		Clear-VideoInfoPrefetch
		$script:fakeHandler.Disposed | Should -BeTrue
		Test-Path Variable:Script:videoInfoPrefetch | Should -BeFalse
		Test-Path Variable:Script:videoInfoHttpClient | Should -BeFalse
		{ Clear-VideoInfoPrefetch } | Should -Not -Throw
	}
}

#----------------------------------------------------------------------
# JSONの入れ子のプロパティを安全に取得
#----------------------------------------------------------------------
Describe 'Get-JsonProperty' {
	BeforeAll {
		$script:jsonObj = [PSCustomObject]@{
			a      = [PSCustomObject]@{ b = [PSCustomObject]@{ c = 5 } }
			flag   = $false
			zero   = 0
			empty  = ''
			nothing = $null
			text   = 'abc'
			list   = @(1, 2, 3)
		}
	}
	It '入れ子のプロパティをたどって値を返すこと' {
		Get-JsonProperty $script:jsonObj @('a', 'b', 'c') | Should -Be 5
	}
	It 'プロパティ名が1つでも取得できること' {
		Get-JsonProperty $script:jsonObj @('text') | Should -Be 'abc'
	}
	It '途中のオブジェクトを返せること' {
		(Get-JsonProperty $script:jsonObj @('a', 'b')).c | Should -Be 5
	}
	It '存在しないプロパティは$nullを返すこと' {
		Get-JsonProperty $script:jsonObj @('x') | Should -BeNullOrEmpty
		Get-JsonProperty $script:jsonObj @('a', 'x', 'c') | Should -BeNullOrEmpty
	}
	It 'Set-StrictModeが有効でも、存在しないプロパティで例外にならないこと' {
		Set-StrictMode -Version Latest
		try {
			{ Get-JsonProperty $script:jsonObj @('a', 'x', 'c') } | Should -Not -Throw
			{ Get-JsonProperty $script:jsonObj @('x', 'y', 'z') } | Should -Not -Throw
		} finally { Set-StrictMode -Off }
	}
	It '値が$false・0・空文字でも、$nullではなくそのまま返すこと' {
		$flag = Get-JsonProperty $script:jsonObj @('flag')
		$flag | Should -BeFalse
		($null -eq $flag) | Should -BeFalse
		$zero = Get-JsonProperty $script:jsonObj @('zero')
		$zero | Should -Be 0
		($null -eq $zero) | Should -BeFalse
		$empty = Get-JsonProperty $script:jsonObj @('empty')
		$empty | Should -BeExactly ''
		($null -eq $empty) | Should -BeFalse
	}
	It '値が$nullのプロパティの先をたどっても$nullを返すこと' {
		Get-JsonProperty $script:jsonObj @('nothing') | Should -BeNullOrEmpty
		Get-JsonProperty $script:jsonObj @('nothing', 'x') | Should -BeNullOrEmpty
	}
	It '取得元が$nullでも$nullを返すこと' {
		Get-JsonProperty $null @('a') | Should -BeNullOrEmpty
	}
	It '文字列など、プロパティを持たない値の先をたどっても$nullを返すこと' {
		Get-JsonProperty $script:jsonObj @('text', 'x') | Should -BeNullOrEmpty
	}
	It '配列のプロパティは配列のまま返すこと' {
		@(Get-JsonProperty $script:jsonObj @('list')) | Should -Be @(1, 2, 3)
	}
}

#----------------------------------------------------------------------
# エピソード以外のリンクをためたバッファを順次API呼び出し
#----------------------------------------------------------------------
Describe 'Get-LinkFromBuffer' {
	BeforeEach {
		Mock Get-LinkFromKeyword { $script:calledIds += $id ; $script:calledTypes += $linkType }
		$script:calledIds = @()
		$script:calledTypes = @()
	}
	It '重複を除き、IDの昇順に1回ずつGet-LinkFromKeywordを呼ぶこと' {
		$lc = New-TestLinkCollection
		Get-LinkFromBuffer -TverIDs @('sr2', 'sr1', 'sr2') -TverIDType 'seriesLinks' -LinkCollection ([Ref]$lc) 6>$null
		Should -Invoke Get-LinkFromKeyword -Times 2 -Exactly
		$script:calledIds | Should -Be @('sr1', 'sr2')
	}
	It 'バッファの種類がそのままlinkTypeとして渡されること' {
		$lc = New-TestLinkCollection
		Get-LinkFromBuffer -TverIDs @('s1') -TverIDType 'seasonLinks' -LinkCollection ([Ref]$lc) 6>$null
		$script:calledTypes | Should -Be @('seasonLinks')
	}
	It '取得後に、リンクコレクション内の重複を除いてIDの昇順に整えること' {
		$lc = New-TestLinkCollection
		foreach ($id in 'sr2', 'sr1', 'sr2') { $lc.seriesLinks.Add($id) }
		foreach ($id in 't2', 't1', 't2') { $lc.talentLinks.Add($id) }
		foreach ($id in 's2', 's1', 's1') { $lc.seasonLinks.Add($id) }
		foreach ($id in 'sp2', 'sp1', 'sp2') { $lc.specialLinks.Add($id) }
		Get-LinkFromBuffer -TverIDs @('x') -TverIDType 'seasonLinks' -LinkCollection ([Ref]$lc) 6>$null
		$lc.seriesLinks | Should -Be @('sr1', 'sr2')
		$lc.talentLinks | Should -Be @('t1', 't2')
		$lc.seasonLinks | Should -Be @('s1', 's2')
		$lc.specialLinks | Should -Be @('sp1', 'sp2')
		($lc.seriesLinks -is [System.Collections.Generic.List[String]]) | Should -BeTrue
	}
	It 'リンクが空のコレクションでも例外にならないこと' {
		$lc = New-TestLinkCollection
		{ Get-LinkFromBuffer -TverIDs @('x') -TverIDType 'seriesLinks' -LinkCollection ([Ref]$lc) 6>$null } | Should -Not -Throw
		$lc.seriesLinks.Count | Should -Be 0
	}
	It 'IDが$nullや空配列ならGet-LinkFromKeywordを呼ばないこと' {
		$lc = New-TestLinkCollection
		Get-LinkFromBuffer -TverIDs $null -TverIDType 'seriesLinks' -LinkCollection ([Ref]$lc) 6>$null
		Get-LinkFromBuffer -TverIDs @() -TverIDType 'seriesLinks' -LinkCollection ([Ref]$lc) 6>$null
		Should -Invoke Get-LinkFromKeyword -Times 0 -Exactly
	}
	It '許可されていないバッファの種類は受け付けないこと' {
		$lc = New-TestLinkCollection
		{ Get-LinkFromBuffer -TverIDs @('x') -TverIDType 'categoryLinks' -LinkCollection ([Ref]$lc) 6>$null } | Should -Throw
	}
}

#----------------------------------------------------------------------
# 旧APIを叩いて番組情報取得
#----------------------------------------------------------------------
Describe 'Get-VideoInfoLegacy' {
	BeforeAll {
		# 旧API(callEpisode)のレスポンスを生成
		function New-LegacyEpisodeResponse {
			[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'テスト用のオブジェクトを生成するだけで状態を変更しない')]
			Param ()
			[PSCustomObject]@{ Result = [PSCustomObject]@{
					Episode = [PSCustomObject]@{ Content = [PSCustomObject]@{ Id = 'ep1' ; SeriesTitle = 'S' ; Title = 'T' ; BroadcasterName = 'テレ東' ; ProductionProviderName = '制作' ; BroadcastDateLabel = '' ; EndAt = 1800622799 ; version = 3 } }
					Series  = [PSCustomObject]@{ Content = [PSCustomObject]@{ Id = 'sr1' } }
					Season  = [PSCustomObject]@{ Content = [PSCustomObject]@{ Id = 's1' ; Title = '本編' } }
				}
			}
		}
		# 旧API(statics)のレスポンスを生成。isSubtitleは指定したときだけ項目を持つ
		function New-LegacyStaticsResponse {
			[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'テスト用のオブジェクトを生成するだけで状態を変更しない')]
			Param ([Object]$isSubtitle = $null)
			$r = [PSCustomObject]@{ Description = 'D &amp; E' ; No = '2' }
			if ($null -ne $isSubtitle) { $r | Add-Member -MemberType NoteProperty -Name 'isSubtitle' -Value $isSubtitle }
			return $r
		}
	}
	BeforeEach {
		Mock Write-Warning {}
		Mock Invoke-RestMethod {
			if ($Uri -like '*callEpisode*') { New-LegacyEpisodeResponse }
			else { New-LegacyStaticsResponse }
		}
	}
	It '旧APIの2回の呼び出し(callEpisodeとstatics)で番組情報が取得できること' {
		$info = Get-VideoInfoLegacy -episodeID 'ep1'
		$info.seriesName | Should -BeExactly 'S'
		$info.seriesID | Should -BeExactly 'sr1'
		$info.seriesPageURL | Should -BeExactly 'https://tver.jp/series/sr1'
		$info.seasonName | Should -BeExactly ''
		$info.seasonID | Should -BeExactly 's1'
		$info.episodeID | Should -BeExactly 'ep1'
		$info.episodePageURL | Should -BeExactly 'https://tver.jp/episodes/ep1'
		$info.episodeName | Should -BeExactly 'T'
		$info.episodeNum | Should -BeExactly '02'
		$info.mediaName | Should -BeExactly 'テレ東'
		$info.providerName | Should -BeExactly '制作'
		$info.versionNum | Should -Be 3
		$info.descriptionText | Should -BeExactly 'D & E'
		$info.videoInfoURL | Should -BeExactly 'https://statics.tver.jp/content/episode/ep1.json?v=3'
		Should -Invoke Invoke-RestMethod -Times 2 -Exactly
		Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -eq 'https://platform-api.tver.jp/service/api/v1/callEpisode/ep1?platform_uid=test-uid&platform_token=test-token' }
		Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -eq 'https://statics.tver.jp/content/episode/ep1.json?v=3' }
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
	It '応答に番組の情報が入っていないときは、警告して何も返さないこと' {
		Mock Invoke-RestMethod { '{"code":0,"result":null}' | ConvertFrom-Json }
		Get-VideoInfoLegacy -episodeID 'ep1' | Should -BeNullOrEmpty
		Should -Invoke Write-Warning -Times 1 -Exactly
	}
	It 'シーズンの情報がない番組でも、番組情報を取得できること' {
		Mock Invoke-RestMethod {
			if ($Uri -like '*callEpisode*') { $r = New-LegacyEpisodeResponse ; $r.Result.PSObject.Properties.Remove('Season') ; $r }
			else { New-LegacyStaticsResponse }
		}
		$info = Get-VideoInfoLegacy -episodeID 'ep1'
		$info.episodeName | Should -BeExactly 'T'
		$info.seasonName | Should -BeExactly ''
	}
	It '配信終了日時が実行環境のタイムゾーンに関係なくJSTで返ること' {
		# 1800622799 = 2027-01-22 12:59:59 UTC = 2027-01-22 21:59:59 JST
		(Get-VideoInfoLegacy -episodeID 'ep1').endTime.ToString('yyyy-MM-dd HH:mm:ss') | Should -Be '2027-01-22 21:59:59'
	}
	It 'statics側のisSubtitleが<value>なら、Booleanの<expected>を返すこと' -ForEach @(
		@{ value = $true ; expected = $true }
		@{ value = $false ; expected = $false }
	) {
		Mock Invoke-RestMethod {
			if ($Uri -like '*callEpisode*') { New-LegacyEpisodeResponse }
			else { $r = New-LegacyStaticsResponse ; $r | Add-Member -MemberType NoteProperty -Name 'isSubtitle' -Value $value ; $r }
		}
		$isSubtitle = (Get-VideoInfoLegacy -episodeID 'ep1').isSubtitle
		$isSubtitle | Should -BeOfType [Boolean]
		$isSubtitle | Should -Be $expected
	}
	It 'statics側にisSubtitleの項目がなければ$nullを返すこと(呼び出し側でyt-dlpでの確認にフォールバックさせる)' {
		$info = Get-VideoInfoLegacy -episodeID 'ep1'
		($null -eq $info.isSubtitle) | Should -BeTrue
	}
	It 'プロキシ設定があるときは、staticsの取得だけにプロキシを渡すこと' {
		$script:proxyUrl = 'http://proxy.example:8080'
		try {
			Get-VideoInfoLegacy -episodeID 'ep1' | Out-Null
			Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -like '*statics.tver.jp*' -and $Proxy -eq 'http://proxy.example:8080' }
			Should -Invoke Invoke-RestMethod -Times 0 -Exactly -ParameterFilter { $Uri -like '*callEpisode*' -and $Proxy }
		} finally { $script:proxyUrl = $null }
	}
	It 'callEpisodeの取得に失敗したときは警告して何も返さず、staticsは取得しないこと' {
		Mock Invoke-RestMethod { throw 'Response status code does not indicate success: 500 (Server Error).' }
		$info = Get-VideoInfoLegacy -episodeID 'ep1'
		$info | Should -BeNullOrEmpty
		Should -Invoke Write-Warning -Times 1 -Exactly
		Should -Invoke Invoke-RestMethod -Times 1 -Exactly
	}
	It 'staticsの取得に失敗したときは警告して何も返さないこと' {
		Mock Invoke-RestMethod {
			if ($Uri -like '*callEpisode*') { New-LegacyEpisodeResponse }
			else { throw 'Response status code does not indicate success: 404 (Not Found).' }
		}
		$info = Get-VideoInfoLegacy -episodeID 'ep1'
		$info | Should -BeNullOrEmpty
		Should -Invoke Write-Warning -Times 1 -Exactly
	}
}

#----------------------------------------------------------------------
# 日本のIPアドレス取得 (#277 のリグレッション)
#----------------------------------------------------------------------
Describe 'Get-JpIP' {
	Context 'モックチェック' {
		BeforeEach {
			$script:jpIPList = 'dummy.csv'
			Mock Import-Csv { @([PSCustomObject]@{ start = '133.242.0.0' ; end = '133.242.255.255' }) }
			Mock Start-Sleep {}
		}

		It '日本と判定されたIPアドレスを返すこと' {
			Mock Invoke-RestMethod { [PSCustomObject]@{ CountryCode = 'JP' } }
			$ip = Get-JpIP
			$ip | Should -Match '^133\.242\.\d{1,3}\.\d{1,3}$'
			Should -Invoke Invoke-RestMethod -Times 1 -Exactly
		}
		It 'ip-api.comに接続できない場合も無限ループせずIPアドレスを返すこと' {
			Mock Invoke-RestMethod { throw 'blocked' }
			$ip = Get-JpIP
			$ip | Should -Match '^133\.242\.\d{1,3}\.\d{1,3}$'
			Should -Invoke Invoke-RestMethod -Times 2 -Exactly
		}
		It 'ip-api.comの応答を待つのは、timeoutSecの設定が長くても、1回5秒までにすること' {
			$savedTimeoutSec = $script:timeoutSec
			try {
				$script:timeoutSec = 60
				Mock Invoke-RestMethod { throw 'timeout' }
				Get-JpIP | Out-Null
				Should -Invoke Invoke-RestMethod -ParameterFilter { $TimeoutSec -eq 5 } -Times 2 -Exactly
				Should -Invoke Start-Sleep -ParameterFilter { $Seconds -le 2 } -Times 1 -Exactly
			} finally { $script:timeoutSec = $savedTimeoutSec }
		}
		It '日本以外と判定されている間は、上限の20回まで選び直すこと' {
			Mock Invoke-RestMethod { [PSCustomObject]@{ CountryCode = 'US' } }
			Get-JpIP | Should -Match '^133\.242\.\d{1,3}\.\d{1,3}$'
			Should -Invoke Invoke-RestMethod -Times 20 -Exactly
		}
		It '範囲が非常に狭いCIDRでも例外にならないこと' {
			Mock Import-Csv { @([PSCustomObject]@{ start = '133.242.0.0' ; end = '133.242.0.1' }) }
			Mock Invoke-RestMethod { [PSCustomObject]@{ CountryCode = 'JP' } }
			{ Get-JpIP } | Should -Not -Throw
		}
	}

	Context '付属の一覧(resources/geoip/jp.csv)' {
		It 'すべての行が正しい範囲で、重ならずに小さい順に並んでいること' {
			$rows = @(Import-Csv -LiteralPath (Join-Path $PSScriptRoot '../../resources/geoip/jp.csv'))
			$rows.Count | Should -BeGreaterThan 1000
			$toNumber = { param($ip) $bytes = [System.Net.IPAddress]::Parse($ip).GetAddressBytes() ; [Array]::Reverse($bytes) ; [BitConverter]::ToUInt32($bytes, 0) }
			$last = [Int64]-1
			$wrong = foreach ($row in $rows) {
				$start = [Int64](& $toNumber $row.start)
				$end = [Int64](& $toNumber $row.end)
				if (($start -le $last) -or ($end -lt $start)) { '{0}-{1}' -f $row.start, $row.end }
				$last = $end
			}
			$wrong | Should -BeNullOrEmpty
		}
	}
}

#----------------------------------------------------------------------
# TVerとの実接続確認
#----------------------------------------------------------------------
Describe 'TVerとの接続確認' -Tag 'TVer' {
	BeforeAll {
		Get-Token
		$script:liveEpisodeID = @(Get-VideoLinksFromKeyword -keyword 'new/all')[0]
	}
	AfterAll {
		$script:platformUID = 'test-uid'
		$script:platformToken = 'test-token'
	}

	It 'トークンが想定どおりの形式であること' {
		$script:platformUID | Should -Match '^[0-9a-z]{30,}$'
		$script:platformToken | Should -Match '^[0-9a-z]{40}$'
	}
	It '<keyword> でエピソードが1件以上返却されること' -ForEach @(
		@{ keyword = 'new/all' }
		@{ keyword = 'end/all' }
		@{ keyword = 'ranking/all' }
		@{ keyword = 'tag/texttrackon' }
		@{ keyword = 'カンブリア' }
	) {
		$result = @(Get-VideoLinksFromKeyword -keyword $keyword)
		$result.Count | Should -BeGreaterOrEqual 1
		$result[0] | Should -Match '^ep[0-9a-z]+$'
	}
	It 'トップページ(v2/callHome)からリンクが取得できること' {
		$lc = New-TestLinkCollection
		Get-LinkFromTopPage ([Ref]$lc) 3>$null
		($lc.episodeLinks.Count + $lc.seriesLinks.Count) | Should -BeGreaterOrEqual 1
	}
	It 'カテゴリページからリンクが取得できること' {
		$lc = New-TestLinkCollection
		Get-LinkFromKeyword -id 'drama' -linkType 'category' -LinkCollection ([Ref]$lc)
		($lc.episodeLinks.Count + $lc.seriesLinks.Count + $lc.specialMainLinks.Count) | Should -BeGreaterOrEqual 1
	}
	It 'シリーズの番組を、シーズンごとの取得に切り替えずに取得できること' {
		# 切り替わったときは、シーズンのリンクだけになり、番組はまだ取得されない
		$lc = New-TestLinkCollection
		Get-LinkFromKeyword -id 'sre2549ef6' -linkType 'seriesLinks' -LinkCollection ([Ref]$lc)
		$lc.episodeLinks.Count | Should -BeGreaterOrEqual 1
	}
	It 'タグの一覧を、2ページ目以降も取得できること' {
		(Get-TagEpisodeList -Tag 'texttrackon').EpisodeLinks.Count | Should -BeGreaterThan 100
	}
	It '新着の一覧を、最後まで取得できること' {
		$list = Get-TopicEpisodeList -Topic 'new' -Genre 'all'
		$list.IsComplete | Should -BeTrue
		$list.EpisodeLinks.Count | Should -BeGreaterThan 100
	}
	It '番組情報が取得できること' {
		$info = Get-VideoInfo -episodeID $script:liveEpisodeID
		$info | Should -Not -BeNullOrEmpty
		$info.episodeID | Should -BeExactly $script:liveEpisodeID
		$info.seriesName | Should -Not -BeNullOrEmpty
	}
}

#----------------------------------------------------------------------
# 追加テスト: 分岐の取りこぼし(エラー系・未対応パターン)
#----------------------------------------------------------------------
Describe 'Get-VideoLinksFromKeyword(talents/mypage)' {
	BeforeEach {
		Mock Get-LinkFromBuffer {}
		Mock Get-LinkFromMyPage {}
	}
	It 'talents指定では、タレントIDをバッファ処理に渡すこと' {
		Get-VideoLinksFromKeyword -keyword 'talents/tl1' | Out-Null
		Should -Invoke Get-LinkFromBuffer -Times 1 -Exactly -ParameterFilter { $TverIDType -eq 'talentLinks' -and @($TverIDs) -contains 'tl1' }
	}
	It 'mypage指定では、ページ名を渡してマイページの取得を呼ぶこと' {
		Get-VideoLinksFromKeyword -keyword 'mypage/fav' | Out-Null
		Should -Invoke Get-LinkFromMyPage -Times 1 -Exactly -ParameterFilter { $Page -eq 'fav' }
	}
}

Describe 'Get-SearchResult(エラー系・未対応の種類)' {
	BeforeEach { Mock Write-Warning {} }
	It 'HTTPのタイムアウトでは、タイムアウトの警告を出して中断すること' {
		Mock Invoke-RestMethod { throw [System.Exception]::new('The request was canceled due to the configured HttpClient.Timeout of 30 seconds elapsing.') }
		$lc = New-TestLinkCollection
		{ Get-SearchResult -baseURL 'https://example/api' -LinkCollection ([Ref]$lc) } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.HttpTimeout }
	}
	It 'その他のHTTPエラーでは、トークンを伏せたURL付きの警告を出して中断すること' {
		Mock Invoke-RestMethod { throw [System.Exception]::new('connection refused') }
		$lc = New-TestLinkCollection
		Get-SearchResult -baseURL 'https://example/api' -LinkCollection ([Ref]$lc)
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*connection refused*' -and $Message -like '*platform_token=***' -and $Message -notlike '*test-token*' }
	}
	It '番組が0件や、想定と違う形の応答でも、エラーで止まらずに0件として扱うこと(種類「<type>」)' -ForEach @('', 'new', 'end', 'ranking', 'keyword', 'category', 'specialmain', 'specialdetail').ForEach({ @{ type = $_ } }) {
		foreach ($json in '{"result":{"contents":[]}}', '{"result":{"contents":{"contents":[]}}}', '{"result":{"specialContents":[],"components":[]}}', '{"result":null}', '{}') {
			Mock Invoke-RestMethod { $json | ConvertFrom-Json }
			$lc = New-TestLinkCollection
			{ Get-SearchResult -baseURL 'https://example/api' -Type $type -Keyword 'x' -LinkCollection ([Ref]$lc) } | Should -Not -Throw
			$lc.episodeLinks.Count | Should -Be 0
		}
	}
	It 'IDや終了日時がないコンテンツでも、他のコンテンツは処理すること' {
		Mock Invoke-RestMethod { '{"result":{"contents":[{"type":"unknownType"},{"noType":1},{"type":"episode","content":{"id":"ep1"}}]}}' | ConvertFrom-Json }
		$lc = New-TestLinkCollection
		Get-SearchResult -baseURL 'https://example/api' -LinkCollection ([Ref]$lc)
		@($lc.episodeLinks.Keys) | Should -Be @('ep1')
	}
	It '未対応のコンテンツの種類は、警告して読み飛ばし、他のコンテンツは処理すること' {
		Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ Contents = @((New-Item 'unknownType' 'x1'), (New-Item 'episode' 'ep1' 5)) } } }
		$lc = New-TestLinkCollection
		Get-SearchResult -baseURL 'https://example/api' -LinkCollection ([Ref]$lc)
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.UnknownContentsType -f 'unknownType', 'x1') }
		$lc.episodeLinks['ep1'] | Should -Be 5
	}
}

Describe 'Get-LinkFromTopPage / Get-LinkFromSiteMap(エラー系・未対応の種類)' {
	BeforeEach { Mock Write-Warning {} }
	It 'トップページの取得に失敗したら、警告して中断すること' {
		Mock Invoke-RestMethod { throw 'network down' }
		$lc = New-TestLinkCollection
		{ Get-LinkFromTopPage ([Ref]$lc) } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.TopPageRetrievalFailed }
	}
	It 'トップページの未対応のコンテンツの種類は、警告して読み飛ばし、他は処理すること' {
		Mock Invoke-RestMethod { [PSCustomObject]@{ Result = [PSCustomObject]@{ components = @([PSCustomObject]@{ type = 'newer' ; contents = @((New-Item 'unknownType' 'x1'), (New-Item 'episode' 'ep1')) }) } } }
		$lc = New-TestLinkCollection
		Get-LinkFromTopPage ([Ref]$lc)
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.UnknownContentsType -f 'unknownType', 'x1') }
		$lc.episodeLinks.ContainsKey('ep1') | Should -BeTrue
	}
	It 'サイトマップの取得に失敗したら、警告して中断すること' {
		Mock Invoke-RestMethod { throw 'network down' }
		$lc = New-TestLinkCollection
		{ Get-LinkFromSiteMap ([Ref]$lc) } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.SiteMapRetrievalFailed }
	}
}

Describe 'Get-LinkFromMyPage(ページ別のAPI)' {
	BeforeEach { Mock Get-SearchResult {} ; $script:myMemberSID = $null }
	AfterEach { $script:myMemberSID = $null }
	It '<Page>では、<Pattern>のAPIと<Require>をrequire_dataに指定して呼ぶこと(匿名)' -ForEach @(
		@{ Page = 'fav' ; Pattern = '^https://platform-api\.tver\.jp/service/api/v2/callMylistDetail/\d+$' ; Require = 'mylist' }
		@{ Page = 'later' ; Pattern = '^https://platform-api\.tver\.jp/service/api/v2/callMyLater$' ; Require = 'later' }
		@{ Page = 'resume' ; Pattern = '^https://platform-api\.tver\.jp/service/api/v2/callMyResume$' ; Require = 'resume' }
		@{ Page = 'favorite' ; Pattern = '^https://platform-api\.tver\.jp/service/api/v2/callMyFavorite$' ; Require = 'mylist' }
	) {
		$lc = New-TestLinkCollection
		$expectedPattern = $Pattern ; $expectedRequire = $Require
		Get-LinkFromMyPage -Page $Page -LinkCollection ([Ref]$lc)
		Should -Invoke Get-SearchResult -Times 1 -Exactly -ParameterFilter { $baseURL -match $expectedPattern -and $RequireData -eq $expectedRequire -and $LoginRequired -eq $false -and $Type -eq 'mypage' }
	}
	It 'TVer IDにログインしている場合は、member-apiを使い、ログイン必須として呼ぶこと' {
		$script:myMemberSID = 'sid123'
		$lc = New-TestLinkCollection
		Get-LinkFromMyPage -Page 'resume' -LinkCollection ([Ref]$lc)
		Should -Invoke Get-SearchResult -Times 1 -Exactly -ParameterFilter { $baseURL -eq 'https://member-api.tver.jp/service/api/v2/callMyResume' -and $LoginRequired -eq $true }
	}
}

Describe 'Get-BroadcasterName(対応表の読み込み失敗)' {
	BeforeAll {
		$script:gbnMap = if (Test-Path Variable:Script:broadcasterMap) { $script:broadcasterMap } else { $null }
		$script:gbnDir = $script:broadcasterDir
	}
	AfterAll {
		$script:broadcasterMap = $script:gbnMap
		$script:broadcasterDir = $script:gbnDir
	}
	It '対応表を読み込めなければ、警告を出し、$nullを返して、例外にならないこと' {
		Mock Write-Warning {}
		$script:broadcasterMap = $null
		$script:broadcasterDir = Join-Path $TestDrive 'no-such-dir'
		{ Get-BroadcasterName -broadcasterID 'tx' } | Should -Not -Throw
		Get-BroadcasterName -broadcasterID 'tx' | Should -BeNullOrEmpty
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like ($script:msg.BroadcasterListLoadFailed -f '*') }
	}
}

Describe 'Format-VideoInfoText(放送日の年の補完)' {
	BeforeAll { function Remove-SpecialNote { Param ([String]$text) return $text } }
	BeforeEach { $script:removeSpecialNote = $false }
	It '放送日が実日付の翌日より未来なら、前年の番組として年を補完すること(年末の番組を年初にダウンロード)' {
		Mock Get-Date { [DateTime]::new(2026, 1, 10, 12, 0, 0) }
		(Format-VideoInfoText -seriesName 'S' -seasonName '' -episodeName 'T' -episodeNum '3' -broadcastDate '12月28日(日)放送').broadcastDate | Should -BeExactly '2025年12月28日放送'
	}
	It '放送日が過去または翌日以内なら、当年として年を補完すること' {
		Mock Get-Date { [DateTime]::new(2026, 1, 10, 12, 0, 0) }
		(Format-VideoInfoText -seriesName 'S' -seasonName '' -episodeName 'T' -episodeNum '3' -broadcastDate '1月5日(月)放送').broadcastDate | Should -BeExactly '2026年01月05日放送'
		(Format-VideoInfoText -seriesName 'S' -seasonName '' -episodeName 'T' -episodeNum '3' -broadcastDate '1月11日(日)放送').broadcastDate | Should -BeExactly '2026年01月11日放送'
	}
	It '存在しない日付なら、年を補完せず、月日だけに整形すること' {
		(Format-VideoInfoText -seriesName 'S' -seasonName '' -episodeName 'T' -episodeNum '3' -broadcastDate '2月30日(月)放送').broadcastDate | Should -BeExactly '02月30日放送'
	}
	It '「月日放送」の形式でなければ、放送日をそのまま返すこと' {
		(Format-VideoInfoText -seriesName 'S' -seasonName '' -episodeName 'T' -episodeNum '3' -broadcastDate '2025/3/17週放送').broadcastDate | Should -BeExactly '2025/3/17週放送'
	}
}

Describe 'Get-LinkFromKeywordの種類の指定なし / Get-LinkFromSiteMapの処理失敗' {
	BeforeEach {
		Mock Write-Warning {}
		Mock Get-SearchResult {}
	}
	It 'リンクの種類を指定しなければ、種類の指定が不正という警告を出すこと' {
		$lc = New-TestLinkCollection
		{ Get-LinkFromKeyword -id 'x' -linkCollection ([Ref]$lc) } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.InvalidTypeSpecified }
		Should -Invoke Get-SearchResult -Times 0 -Exactly
	}
	It 'サイトマップの1件の処理で例外になっても、警告を出して残りの処理を続けること' {
		$script:sitemapParseEpisodeOnly = $false
		try {
			Mock Invoke-RestMethod { [xml]'<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"><url><loc>https://tver.jp/series/sr1</loc></url><url><loc>https://tver.jp/episodes/ep1</loc></url></urlset>' }
			$lc = New-TestLinkCollection
			$lc.PSObject.Properties.Remove('seriesLinks')	# * seriesの処理で、存在しないプロパティの参照による例外を起こす
			{ Get-LinkFromSiteMap ([Ref]$lc) } | Should -Not -Throw
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.UnknownContentsType -f 'series', 'sr1') }
			$lc.episodeLinks.ContainsKey('ep1') | Should -BeTrue
		} finally { $script:sitemapParseEpisodeOnly = $true }
	}
}

Describe 'Remove-SpecialNote' {
	It '《》の間が10文字を超えるなら、《》とその間を削除すること' {
		Remove-SpecialNote -text '番組名《これは十一文字以上の特別な注記です》' | Should -BeExactly '番組名'
	}
	It '【】の間が10文字を超えるなら、【】とその間を削除すること' {
		Remove-SpecialNote -text '番組名【これは十一文字以上の特別な注記です】' | Should -BeExactly '番組名'
	}
	It '10文字以下なら削除しないこと(閾値の境界)' {
		# * 《》の位置の差が10以下(間が9文字)なら残し、11以上(間が10文字)なら削除する
		Remove-SpecialNote -text '番組名《123456789》' | Should -BeExactly '番組名《123456789》'
		Remove-SpecialNote -text '番組名《1234567890》' | Should -BeExactly '番組名'
	}
	It '特殊文字がなければ、そのまま返すこと' {
		Remove-SpecialNote -text '番組名 サブタイトル' | Should -BeExactly '番組名 サブタイトル'
	}
	It '削除したあと、連続する空白を1つにまとめ、前後の空白を取り除くこと' {
		Remove-SpecialNote -text '  番組名  《これは十一文字以上の特別な注記です》  サブタイトル ' | Should -BeExactly '番組名 サブタイトル'
	}
	It '《》と【】の両方があれば、どちらも削除すること' {
		Remove-SpecialNote -text '番組名《これは十一文字以上の特別な注記です》【これも十一文字以上の特別な注記です】' | Should -BeExactly '番組名'
	}
	It '引数なし・空文字でも例外にならず、空文字を返すこと' {
		Remove-SpecialNote | Should -BeExactly ''
		Remove-SpecialNote -text '' | Should -BeExactly ''
	}
	It '-WhatIfでは、削除対象でも変更しないこと' {
		$text = '番組名《これは十一文字以上の特別な注記です》'
		Remove-SpecialNote -text $text -WhatIf | Should -BeExactly $text
	}
	It '短い注釈だけなら、何も削除せず、空白もそのままにすること' {
		Remove-SpecialNote -text ' 【再】番組名  《字》 ' | Should -BeExactly ' 【再】番組名  《字》 '
	}
	It '長い《》と短い【】があれば、長い《》だけを削除し、短い【】は残すこと' {
		Remove-SpecialNote -text '【再】第1話 《この回だけの長い特別サブタイトル付き》' | Should -BeExactly '【再】第1話'
	}
	It '長い【】と短い《》があれば、長い【】だけを削除し、短い《》は残すこと' {
		Remove-SpecialNote -text '番組名《字》【これは十一文字以上の特別な注記です】 第1話' | Should -BeExactly '番組名《字》 第1話'
	}
	It '長い注釈が複数あれば、すべて削除すること' {
		Remove-SpecialNote -text '《これは十一文字以上の特別な注記です》番組名《これも十一文字以上の特別な注記です》【再】' | Should -BeExactly '番組名【再】'
	}
	It '閉じ括弧だけ・開き括弧だけなら、短い注釈を削除せず、そのまま返すこと' {
		# * 以前は「》」だけがあると位置の差が大きくなり、短い【再】まで削除していた
		Remove-SpecialNote -text 'これは長いタイトルです》【再】' | Should -BeExactly 'これは長いタイトルです》【再】'
		Remove-SpecialNote -text '【再】《これは長いタイトルです' | Should -BeExactly '【再】《これは長いタイトルです'
	}
}

Describe 'Show-VideoInfo / Show-VideoDebugInfo' {
	BeforeEach {
		$script:videoContainerFormat = 'mp4'
		$script:svi = [PSCustomObject]@{
			fileName        = 'Episode.mp4'
			broadcastDate   = '2025-04-18'
			mediaName       = 'Media'
			endTime         = '2025/05/01 23:59'
			descriptionText = '説明文'
			episodePageURL  = 'https://tver.jp/episodes/epSV000001'
		}
	}
	It 'Show-VideoInfo: 番組名(拡張子なし)・放送日・テレビ局・配信終了・番組説明を、この順に出力すること' {
		$out = @(Show-VideoInfo -videoInfo $script:svi)
		$out | Should -Be @(
			($script:msg.EpisodeName -f 'Episode')
			($script:msg.BroadcastDate -f '2025-04-18')
			($script:msg.MediaName -f 'Media')
			($script:msg.EndDate -f '2025/05/01 23:59')
			($script:msg.EpisodeDetail -f '説明文')
		)
	}
	It 'Show-VideoInfo: 番組名の中の「mp4」「ts」は消さず、末尾の拡張子だけを取り除くこと' -ForEach @(
		@{ Format = 'mp4' ; FileName = 'mp4スペシャル.mp4' ; Expected = 'mp4スペシャル' }
		@{ Format = 'mp4' ; FileName = 'ABCmp4.mp4' ; Expected = 'ABCmp4' }
		@{ Format = 'ts' ; FileName = 'ts.ts' ; Expected = 'ts' }
		@{ Format = 'ts' ; FileName = 'ドラマts特集.ts' ; Expected = 'ドラマts特集' }
		@{ Format = 'mp4' ; FileName = '拡張子なし' ; Expected = '拡張子なし' }
	) {
		$script:videoContainerFormat = $Format
		$script:svi.fileName = $FileName
		@(Show-VideoInfo -videoInfo $script:svi)[0] | Should -BeExactly ($script:msg.EpisodeName -f $Expected)
	}
	It 'Show-VideoDebugInfo: エピソードページのURLをデバッグ出力すること' {
		Mock Write-Debug {}
		Show-VideoDebugInfo -videoInfo $script:svi
		Should -Invoke Write-Debug -Times 1 -Exactly -ParameterFilter { $Message -eq 'https://tver.jp/episodes/epSV000001' }
	}
	It 'Show-VideoDebugInfo: 標準出力には何も出さないこと' {
		Mock Write-Debug {}
		@(Show-VideoDebugInfo -videoInfo $script:svi).Count | Should -Be 0
	}
}
