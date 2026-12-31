Import-Module Pester -MinimumVersion 6.0

#----------------------------------------------------------------------
# src のスクリプト(move_video.ps1、delete_trash.ps1、download_single.ps1など)を、別のPowerShellで最初から最後まで実行するテスト
# * 通信・ツールの確認は、dev_functions.ps1で差し替える
#----------------------------------------------------------------------
BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$script:pwshPath = (Get-Process -Id $PID).Path

	# TVerRecの写しを作ってスクリプトを実行し、画面の出力を返す
	function Invoke-ScriptInSandbox {
		Param ([String]$Name, [String[]]$Setting = @(), [String[]]$IgnoreTitle = @(), [Hashtable]$DbFile = @{}, [String[]]$Argument = @('web'), [String[]]$DevFunction = @(), [String[]]$Keyword = @())
		$appDir = Join-Path $script:sandbox 'app'
		foreach ($dir in 'src', 'conf', 'resources', 'win', 'unix') { Copy-Item -LiteralPath (Join-Path $script:repoRoot $dir) -Destination (Join-Path $appDir $dir) -Recurse }
		Copy-Item -LiteralPath (Join-Path $script:repoRoot 'VERSION') -Destination $appDir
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
			) + $Setting)
		# 通常は起動時の確認(Invoke-TverrecPathCheck)が作る、除外リストと履歴を用意する
		Copy-Item -LiteralPath (Join-Path $appDir 'resources/sample/ignore.sample.conf') -Destination (Join-Path $appDir 'conf/ignore.conf')
		Add-Content -LiteralPath (Join-Path $appDir 'conf/ignore.conf') -Encoding UTF8 -Value $IgnoreTitle
		Copy-Item -LiteralPath (Join-Path $appDir 'resources/sample/history.sample.csv') -Destination (Join-Path $appDir 'db/history.csv')
		if ($Keyword) { Set-Content -LiteralPath (Join-Path $appDir 'conf/keyword.conf') -Encoding UTF8 -Value $Keyword }
		foreach ($fileName in $DbFile.Keys) { Set-Content -LiteralPath (Join-Path $appDir ('db/{0}' -f $fileName)) -Encoding UTF8 -Value $DbFile[$fileName] }
		$pesterEnv = $env:PESTER
		$env:PESTER = '1'
		try { return @(& $script:pwshPath -NoProfile -File (Join-Path $appDir ('src/{0}.ps1' -f $Name)) @Argument 2>&1 | ForEach-Object { [String]$_ }) }
		finally { $env:PESTER = $pesterEnv }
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
	It 'ダウンロードを始めなければ、通知しないこと' {
		$output = Invoke-ScriptInSandbox -Name 'download_single' -DevFunction $script:singleFunction -Argument 'memo'
		$output.Where({ $_ -cmatch '^(DOWNLOAD|OTHER|TOAST) ' }).Count | Should -Be 0
	}
	It '実行ログを保存する設定なら、コマンドで実行したときの表示を、logフォルダに保存すること' {
		Invoke-ScriptInSandbox -Name 'download_single' -DevFunction $script:singleFunction -Argument 'https://tver.jp/episodes/epone' -Setting '$script:saveExecLog = $true' | Out-Null
		$logFiles = @(Get-ChildItem -LiteralPath (Join-Path $script:sandbox 'app/log') -Filter 'exec_*.log')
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
			'function Invoke-EpisodeDownload { Param ($EpisodeID, $KeywordMap, $StartTime, $ToastGroup, [Switch]$MainEpisodeOnly, [String[]]$NonMainKind, [Switch]$SkipRebroadcast) ; Write-Output (''DOWNLOAD {0} {1} {2} [{3}]'' -f ($EpisodeID -join '',''), $MainEpisodeOnly, $SkipRebroadcast, ($NonMainKind -join '','')) }'
		)
		$output.Where({ $_ -cmatch '^DOWNLOAD ' }) | Should -Be ('DOWNLOAD epdrama01 {0} {1} [{2}]' -f ($kinds -ne ''), ($value -ne '$false'), $kinds)
	}
}
