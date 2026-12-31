Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	. (Join-Path $PSScriptRoot 'tverrec_functions.TestSetup.ps1')
}

AfterAll {
	if ($script:cleanupUserSetting) { Remove-Item -LiteralPath $script:userSettingPath -ErrorAction SilentlyContinue }
}

Describe 'Move-VideoFileToDestination' {
	BeforeEach {
		$script:srcDir = Join-Path $TestDrive 'src'
		$script:dstDir = Join-Path $TestDrive 'dst'
		Remove-Item -LiteralPath $script:srcDir, $script:dstDir -Recurse -Force -ErrorAction SilentlyContinue
		New-Item -ItemType Directory -Path $script:srcDir, $script:dstDir -Force | Out-Null
		$script:srcFile = Join-Path $script:srcDir '番組 第1話.mp4'
		$script:dstFile = Join-Path $script:dstDir '番組 第1話.mp4'
		Set-Content -LiteralPath $script:srcFile -Value 'new' -NoNewline
		# ffprobeが存在しない場合は字幕の有無を確認できず(null)、従来どおりの動作になる
		$script:ffprobePath = Join-Path $TestDrive 'ffprobe-not-exist'
	}

	It '移動先に、分解形式(NFD)の同名ファイルがあるときも、同名として扱うこと(Skip)' {
		$nfdName = '番組 ガイド.mp4'.Normalize([System.Text.NormalizationForm]::FormD)
		$nfcName = '番組 ガイド.mp4'.Normalize([System.Text.NormalizationForm]::FormC)
		Set-Content -LiteralPath (Join-Path $script:dstDir $nfdName) -Value 'old' -NoNewline
		$src = Join-Path $script:srcDir $nfcName
		Set-Content -LiteralPath $src -Value 'new' -NoNewline
		$result = Move-VideoFileToDestination -Path $src -DestinationDir $script:dstDir -ConflictAction 'Skip'
		$result.Result | Should -BeExactly 'Skipped'
		Test-Path -LiteralPath $src | Should -BeTrue
	}
	It '移動先のフォルダがNFDで存在するときは、そのフォルダに移動すること' {
		$nfdDir = Join-Path $TestDrive ('保存先ガ'.Normalize([System.Text.NormalizationForm]::FormD))
		New-Item -ItemType Directory -Path $nfdDir | Out-Null
		$nfcDir = Join-Path $TestDrive '保存先ガ'.Normalize([System.Text.NormalizationForm]::FormC)
		$result = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $nfcDir
		$result.Result | Should -BeExactly 'Moved'
		@(Get-ChildItem -LiteralPath $nfdDir -File).Count | Should -Be 1
	}
	It '同名ファイルがなければ、どの設定でも移動する' {
		foreach ($action in @('Overwrite', 'Skip', 'Rename')) {
			Set-Content -LiteralPath $script:srcFile -Value 'new' -NoNewline
			Remove-Item -LiteralPath $script:dstFile -Force -ErrorAction SilentlyContinue
			$r = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction $action
			$r.Result | Should -Be 'Moved'
			$r.Destination | Should -Be $script:dstFile
			Test-Path -LiteralPath $script:srcFile | Should -BeFalse
			Get-Content -LiteralPath $script:dstFile -Raw | Should -Be 'new'
		}
	}
	It 'Overwrite: 同名ファイルを上書きする' {
		Set-Content -LiteralPath $script:dstFile -Value 'old' -NoNewline
		$r = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite'
		$r.Result | Should -Be 'Overwritten'
		Get-Content -LiteralPath $script:dstFile -Raw | Should -Be 'new'
		Test-Path -LiteralPath $script:srcFile | Should -BeFalse
	}
	It '既定値と未知の値はOverwriteとして扱う' {
		Set-Content -LiteralPath $script:dstFile -Value 'old' -NoNewline
		(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir).Result | Should -Be 'Overwritten'
		Set-Content -LiteralPath $script:srcFile -Value 'new' -NoNewline
		Set-Content -LiteralPath $script:dstFile -Value 'old' -NoNewline
		(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Unknown').Result | Should -Be 'Overwritten'
	}
	It 'Skip: 移動せず、移動先も移動元も変更しない' {
		Set-Content -LiteralPath $script:dstFile -Value 'old' -NoNewline
		$r = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Skip'
		$r.Result | Should -Be 'Skipped'
		$r.Destination | Should -BeNullOrEmpty
		Get-Content -LiteralPath $script:dstFile -Raw | Should -Be 'old'
		Get-Content -LiteralPath $script:srcFile -Raw | Should -Be 'new'
	}
	It 'Rename: 既存ファイルを残し、連番を付けて移動する' {
		Set-Content -LiteralPath $script:dstFile -Value 'old' -NoNewline
		$r = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Rename'
		$r.Result | Should -Be 'Renamed'
		$r.Destination | Should -Be (Join-Path $script:dstDir '番組 第1話 (1).mp4')
		Get-Content -LiteralPath $script:dstFile -Raw | Should -Be 'old'
		Get-Content -LiteralPath $r.Destination -Raw | Should -Be 'new'
		Test-Path -LiteralPath $script:srcFile | Should -BeFalse
	}
	It 'Rename: 連番も重複している場合は次の番号を使う' {
		Set-Content -LiteralPath $script:dstFile -Value 'old' -NoNewline
		Set-Content -LiteralPath (Join-Path $script:dstDir '番組 第1話 (1).mp4') -Value 'old1' -NoNewline
		$r = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Rename'
		$r.Destination | Should -Be (Join-Path $script:dstDir '番組 第1話 (2).mp4')
		Get-Content -LiteralPath (Join-Path $script:dstDir '番組 第1話 (1).mp4') -Raw | Should -Be 'old1'
	}
	Context '字幕の有無による上書き防止' {
		BeforeEach {
			Set-Content -LiteralPath $script:dstFile -Value 'old' -NoNewline
			Mock Test-VideoFileHasSubtitle { $script:subtitleMap[$VideoPath] }
		}
		It 'Overwrite: 移動先に字幕があり、移動元に字幕がなければ上書きしない' {
			$script:subtitleMap = @{ $script:dstFile = $true ; $script:srcFile = $false }
			$r = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite'
			$r.Result | Should -Be 'SubtitleKept'
			$r.Destination | Should -BeNullOrEmpty
			Get-Content -LiteralPath $script:dstFile -Raw | Should -Be 'old'
			Get-Content -LiteralPath $script:srcFile -Raw | Should -Be 'new'
		}
		It 'Overwrite + DeleteSubtitleLess: 移動先に字幕があり移動元になければ移動元を削除する' {
			$script:subtitleMap = @{ $script:dstFile = $true ; $script:srcFile = $false }
			$r = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite' -DeleteSubtitleLess
			$r.Result | Should -Be 'SubtitleDiscarded'
			$r.Destination | Should -BeNullOrEmpty
			Get-Content -LiteralPath $script:dstFile -Raw | Should -Be 'old'
			Test-Path -LiteralPath $script:srcFile | Should -BeFalse
		}
		It 'Overwrite + DeleteSubtitleLess: 移動元に字幕があれば削除せず上書きする' {
			$script:subtitleMap = @{ $script:dstFile = $false ; $script:srcFile = $true }
			$r = Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite' -DeleteSubtitleLess
			$r.Result | Should -Be 'Overwritten'
			Get-Content -LiteralPath $script:dstFile -Raw | Should -Be 'new'
		}
		It 'Overwrite: 移動先と移動元の両方に字幕があれば上書きする' {
			$script:subtitleMap = @{ $script:dstFile = $true ; $script:srcFile = $true }
			(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite').Result | Should -Be 'Overwritten'
			Get-Content -LiteralPath $script:dstFile -Raw | Should -Be 'new'
		}
		It 'Overwrite: 移動先に字幕がなく、移動元に字幕があれば上書きする' {
			$script:subtitleMap = @{ $script:dstFile = $false ; $script:srcFile = $true }
			(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite').Result | Should -Be 'Overwritten'
		}
		It 'Overwrite: 両方とも字幕がなければ上書きする' {
			$script:subtitleMap = @{ $script:dstFile = $false ; $script:srcFile = $false }
			(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite').Result | Should -Be 'Overwritten'
		}
		It 'Overwrite: 字幕の有無を確認できない(ffprobeが使えないなど)場合は従来どおり上書きする' {
			$script:subtitleMap = @{ $script:dstFile = $null ; $script:srcFile = $null }
			(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite').Result | Should -Be 'Overwritten'
			Set-Content -LiteralPath $script:srcFile -Value 'new' -NoNewline
			Set-Content -LiteralPath $script:dstFile -Value 'old' -NoNewline
			$script:subtitleMap = @{ $script:dstFile = $true ; $script:srcFile = $null }
			(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite').Result | Should -Be 'Overwritten'
		}
		It 'Rename: 既存ファイルは上書きされないため、字幕の確認をせず別名で移動する' {
			$script:subtitleMap = @{ $script:dstFile = $true ; $script:srcFile = $false }
			(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Rename').Result | Should -Be 'Renamed'
			Should -Invoke Test-VideoFileHasSubtitle -Times 0 -Exactly
		}
		It '同名ファイルがなければ字幕の確認をせず移動する' {
			Remove-Item -LiteralPath $script:dstFile -Force
			$script:subtitleMap = @{}
			(Move-VideoFileToDestination -Path $script:srcFile -DestinationDir $script:dstDir -ConflictAction 'Overwrite').Result | Should -Be 'Moved'
			Should -Invoke Test-VideoFileHasSubtitle -Times 0 -Exactly
		}
	}
	It 'ファイル名に[ ]などを含んでも移動できる' {
		$src = Join-Path $script:srcDir '大奥[有功] 第1話.mp4'
		Set-Content -LiteralPath $src -Value 'x' -NoNewline
		$r = Move-VideoFileToDestination -Path $src -DestinationDir $script:dstDir -ConflictAction 'Skip'
		$r.Result | Should -Be 'Moved'
		Test-Path -LiteralPath (Join-Path $script:dstDir '大奥[有功] 第1話.mp4') | Should -BeTrue
	}
	It '移動元がなければ例外にする(呼び出し側で警告)' {
		{ Move-VideoFileToDestination -Path (Join-Path $script:srcDir 'none.mp4') -DestinationDir $script:dstDir } | Should -Throw
	}
}

Describe 'Group-DirectoryPathByLeaf' {
	It '名前の濁点などの形式(NFC・NFD)が違っても、同じ合成形式(NFC)のキーにし、パスは元の形式のまま返すこと' {
		$nfd = '/lib/がぎ番組'.Normalize([Text.NormalizationForm]::FormD)
		$r = Group-DirectoryPathByLeaf -Path @($nfd)
		$r.ContainsKey('がぎ番組'.Normalize([Text.NormalizationForm]::FormC)) | Should -BeTrue
		[String]::Equals(@($r.Values)[0][0], $nfd, [StringComparison]::Ordinal) | Should -BeTrue
	}
	It '同じフォルダ名のパスをすべて保持する' {
		$r = Group-DirectoryPathByLeaf -Path @('/lib/ドラマ/地獄先生', '/lib/アニメ/地獄先生', '/lib/ドラマ/別番組')
		@($r['地獄先生']).Count | Should -Be 2
		$r['地獄先生'] | Should -Contain '/lib/ドラマ/地獄先生'
		$r['地獄先生'] | Should -Contain '/lib/アニメ/地獄先生'
		@($r['別番組']).Count | Should -Be 1
	}
	It '同じパスの重複や末尾の区切り文字の違いは1つにまとめる' {
		$r = Group-DirectoryPathByLeaf -Path @('/lib/番組', '/lib/番組/', '/LIB/番組')
		@($r['番組']).Count | Should -Be 1
	}
	It 'キーの大文字小文字は区別しない' {
		$r = Group-DirectoryPathByLeaf -Path @('/lib/Show')
		$r.ContainsKey('show') | Should -BeTrue
	}
	It '空文字・$null・空配列でも例外にならず空を返す' {
		(Group-DirectoryPathByLeaf -Path @()).Count | Should -Be 0
		(Group-DirectoryPathByLeaf -Path @('', $null)).Count | Should -Be 0
		(Group-DirectoryPathByLeaf -Path $null).Count | Should -Be 0
	}
}

Describe 'ConvertFrom-GenreMoveSetting' {
	It '「ジャンル=フォルダ」を組にし、空の設定では何も返さないこと' {
		$rules = @(ConvertFrom-GenreMoveSetting -Setting ' アニメ = ■Anime ;ドラマ＝Save/★ドラマ=年別;; ')
		$rules.Genre | Should -Be @('アニメ', 'ドラマ')
		$rules.Folder | Should -Be @('■Anime', 'Save/★ドラマ=年別')
		foreach ($empty in '', $null) { @(ConvertFrom-GenreMoveSetting -Setting $empty).Count | Should -Be 0 }
	}
	It '形が違う指定は、警告を表示して除くこと' {
		$rules = @(ConvertFrom-GenreMoveSetting -Setting 'アニメ;=Anime;ドラマ=;報道=/;スポーツ=Sports' -WarningVariable warnings -WarningAction SilentlyContinue)
		$rules.Genre | Should -Be @('スポーツ')
		$warnings.Count | Should -Be 4
	}
}

Describe 'Select-DestinationByGenre' {
	It '<Name>' -ForEach @(
		@{ Name = 'ジャンルに合うフォルダの候補を選ぶこと' ; Setting = 'アニメ=■Anime;ドラマ=■Drama' ; Genre = 'anime／アニメ／ヒーロー' ; Expected = '/Video/■Anime/番組' }
		@{ Name = 'IDでも指定できること' ; Setting = 'ANIME=■Anime' ; Genre = 'anime／アニメ／ヒーロー' ; Expected = '/Video/■Anime/番組' }
		@{ Name = 'TVerの名前のままでも指定できること' ; Setting = 'アニメ／ヒーロー=■Anime' ; Genre = 'anime／アニメ／ヒーロー' ; Expected = '/Video/■Anime/番組' }
		@{ Name = 'ジャンルの指定がなければ、ほかのジャンルのフォルダを除いて選ぶこと' ; Setting = 'アニメ=■Anime' ; Genre = 'drama／ドラマ' ; Expected = '/Save/★ドラマ/2023/番組' }
		@{ Name = '続けて指定したフォルダで選ぶこと' ; Setting = 'ドラマ=/save/★ドラマ/' ; Genre = 'drama／ドラマ' ; Expected = '/Save/★ドラマ/2023/番組' }
		@{ Name = 'フォルダの名前の一部だけが同じものには、合わせないこと' ; Setting = 'アニメ=Anime' ; Genre = 'anime／アニメ／ヒーロー' ; Expected = '' }
		@{ Name = 'ジャンルが分からなければ、選ばないこと' ; Setting = 'アニメ=■Anime' ; Genre = '' ; Expected = '' }
		@{ Name = '設定がなければ、選ばないこと' ; Setting = '' ; Genre = 'drama／ドラマ' ; Expected = '' }
	) {
		Select-DestinationByGenre -Path '/Save/★ドラマ/2023/番組', '/Video/■Anime/番組' -Genre $Genre -Rule @(ConvertFrom-GenreMoveSetting -Setting $Setting) | Should -BeExactly $Expected
	}
	It 'ジャンルに合う候補が2つ以上あれば、選ばないこと' {
		Select-DestinationByGenre -Path '/a/Drama/番組', '/b/Drama/番組', '/b/Anime/番組' -Genre 'drama／ドラマ' -Rule @(ConvertFrom-GenreMoveSetting -Setting 'ドラマ=Drama') | Should -BeExactly ''
	}
	It 'Windowsの区切り文字と、濁点の形式の違いがあっても選ぶこと' {
		$nfd = 'バラエティ'.Normalize([Text.NormalizationForm]::FormD)
		Select-DestinationByGenre -Path 'V:\Anime\番組', ('X:\{0}\番組' -f $nfd) -Genre 'variety／バラエティ' -Rule @(ConvertFrom-GenreMoveSetting -Setting 'アニメ=V:\Anime;バラエティ=バラエティ') | Should -BeExactly ('X:\{0}\番組' -f $nfd)
	}
}

Describe 'Save-SeriesGenre・Import-SeriesGenre' {
	BeforeEach {
		$script:genreFilePath = Join-Path $TestDrive ('{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:genreLockFilePath = Join-Path $TestDrive 'genre.lock'
		$script:fileInfo = @{} ; $script:fileStream = @{}
		$script:seriesGenreSaved = $null
	}
	AfterAll { $script:genreFilePath = '' ; $script:genreLockFilePath = '' ; $script:seriesGenreSaved = $null }
	It 'シリーズごとに1回だけ記録し、ジャンルが変わったら追記して、後のものを使うこと' {
		foreach ($genre in 'drama／ドラマ', 'drama／ドラマ', 'anime／アニメ／ヒーロー') { Save-SeriesGenre -VideoInfo ([PSCustomObject]@{ seriesID = 'sr1' ; genre = $genre }) }
		$script:seriesGenreSaved = $null
		Save-SeriesGenre -VideoInfo ([PSCustomObject]@{ seriesID = 'sr1' ; genre = 'anime／アニメ／ヒーロー' })
		@(Import-Csv -LiteralPath $script:genreFilePath -Encoding UTF8).Count | Should -Be 2
		(Import-SeriesGenre)['sr1'] | Should -Be 'anime／アニメ／ヒーロー'
	}
	It 'ジャンルがない番組は記録しないこと' {
		Save-SeriesGenre -VideoInfo ([PSCustomObject]@{ seriesID = 'sr1' ; genre = '' })
		Save-SeriesGenre -VideoInfo ([PSCustomObject]@{ seriesID = 'sr1' })
		Test-Path -LiteralPath $script:genreFilePath | Should -BeFalse
		(Import-SeriesGenre).Count | Should -Be 0
	}
	It '記録できなくても、例外にせず警告を表示すること' {
		Mock Add-CsvRecordWithRetry { throw 'disk full' }
		Save-SeriesGenre -VideoInfo ([PSCustomObject]@{ seriesID = 'sr1' ; genre = 'drama／ドラマ' }) -WarningVariable warnings 3>$null
		Should -Invoke Add-CsvRecordWithRetry -Times 1 -Exactly
	}
}

Describe 'Get-VideoFileGenre' {
	BeforeAll {
		# 番組情報の関数は、このテストでは読み込んでいないため、差し替え用に定義する
		if (!(Get-Command -Name 'Get-VideoInfo' -ErrorAction SilentlyContinue)) { function script:Get-VideoInfo { [CmdletBinding()] Param ([String]$EpisodeID) $EpisodeID } }
	}
	BeforeEach {
		$script:vgSaved = @{} ; foreach ($name in 'downloadBaseDir', 'histFilePath') { $script:vgSaved[$name] = Get-Variable -Name $name -Scope Script -ValueOnly -ErrorAction SilentlyContinue }
		$script:downloadBaseDir = Join-Path $TestDrive 'down'
		New-Item -ItemType Directory -Path $script:downloadBaseDir -Force | Out-Null
		$script:histFilePath = Join-Path $TestDrive ('{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:genreFilePath = Join-Path $TestDrive ('{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:moveHistoryIndex = $null ; $script:moveSeriesGenre = $null
		@(
			[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep1' ; videoSeriesPage = 'https://tver.jp/series/sr1' ; videoPath = '番組/ガ 第1話.mp4' }
			[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep2' ; videoSeriesPage = 'https://tver.jp/series/sr2' ; videoPath = '番組/第2話.mp4' }
			[PSCustomObject]@{ videoPage = 'https://tver.jp/episodes/ep3' ; videoSeriesPage = 'https://tver.jp/series/sr2' ; videoPath = '番組/第3話.mp4' }
		) | Export-Csv -LiteralPath $script:histFilePath -Encoding UTF8
		[PSCustomObject]@{ seriesID = 'sr1' ; genre = 'anime／アニメ／ヒーロー' } | Export-Csv -LiteralPath $script:genreFilePath -Encoding UTF8
	}
	AfterEach {
		foreach ($name in $script:vgSaved.Keys) { Set-Variable -Name $name -Scope Script -Value $script:vgSaved[$name] }
		$script:genreFilePath = '' ; $script:moveHistoryIndex = $null ; $script:moveSeriesGenre = $null
	}
	It '記録したジャンルを、濁点の形式が違う名前や、字幕のファイルでも返すこと' {
		Mock Get-VideoInfo { throw '呼ばれないはず' }
		$nfd = 'ガ 第1話'.Normalize([Text.NormalizationForm]::FormD)
		Get-VideoFileGenre -Path (Join-Path $script:downloadBaseDir ('番組/{0}.mp4' -f $nfd)) | Should -Be 'anime／アニメ／ヒーロー'
		Get-VideoFileGenre -Path (Join-Path $script:downloadBaseDir '番組/ガ 第1話.srt') | Should -Be 'anime／アニメ／ヒーロー'
	}
	It '記録がなければTVerから取得し、同じシリーズでは1回だけ問い合わせること' {
		Mock Get-VideoInfo { [PSCustomObject]@{ genre = 'drama／ドラマ' } }
		foreach ($name in '第2話', '第3話') { Get-VideoFileGenre -Path (Join-Path $script:downloadBaseDir ('番組/{0}.mp4' -f $name)) | Should -Be 'drama／ドラマ' }
		Should -Invoke Get-VideoInfo -Times 1 -Exactly
	}
	It '取得できない番組と、履歴にない番組は、空文字を返すこと' {
		Mock Get-VideoInfo { throw 'not found' }
		foreach ($name in '第2話', '第3話', '履歴にない') { Get-VideoFileGenre -Path (Join-Path $script:downloadBaseDir ('番組/{0}.mp4' -f $name)) | Should -BeExactly '' }
		Should -Invoke Get-VideoInfo -Times 1 -Exactly
	}
}

Describe '番組の隣に保存した字幕ファイル(.srt)' {
	BeforeEach {
		$script:subDir = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		$script:subDest = Join-Path $script:subDir 'dest'
		New-Item -ItemType Directory -Path $script:subDest -Force | Out-Null
		$script:ffprobePath = Join-Path $TestDrive 'ffprobe-not-exist'
		foreach ($name in '番組[1].mp4', '番組[1].ja.srt', '番組[1].srt', '番組[1] 続き.mp4', '番組[1] 続き.ja.srt', '残り.ja.srt') {
			Set-Content -LiteralPath (Join-Path $script:subDir $name) -Value $name -NoNewline
		}
		$script:subVideo = Join-Path $script:subDir '番組[1].mp4'
	}
	It 'その番組の字幕ファイルだけを取得すること' {
		@(Get-VideoSubtitleFile -VideoPath $script:subVideo).Suffix | Sort-Object | Should -Be @('.ja.srt', '.srt')
	}
	It '番組のファイルがある字幕ファイルと、ない字幕ファイルを見分けること' {
		Test-SubtitleFileHasVideo -Path (Join-Path $script:subDir '番組[1].ja.srt') | Should -BeTrue
		Test-SubtitleFileHasVideo -Path (Join-Path $script:subDir '番組[1].srt') | Should -BeTrue
		Test-SubtitleFileHasVideo -Path (Join-Path $script:subDir '残り.ja.srt') | Should -BeFalse
		Test-SubtitleFileHasVideo -Path $script:subVideo | Should -BeFalse
	}
	It '番組と一緒に移動すること' {
		Move-VideoFileToDestination -Path $script:subVideo -DestinationDir $script:subDest | Out-Null
		(Get-ChildItem -LiteralPath $script:subDest).Name | Sort-Object | Should -Be @('番組[1].ja.srt', '番組[1].mp4', '番組[1].srt')
		Test-Path -LiteralPath (Join-Path $script:subDir '番組[1] 続き.ja.srt') | Should -BeTrue
	}
	It '別名で移動したときは、字幕ファイルの名前もそろえること' {
		Set-Content -LiteralPath (Join-Path $script:subDest '番組[1].mp4') -Value 'old'
		(Move-VideoFileToDestination -Path $script:subVideo -DestinationDir $script:subDest -ConflictAction 'Rename').Result | Should -BeExactly 'Renamed'
		Get-Content -LiteralPath (Join-Path $script:subDest '番組[1] (1).ja.srt') | Should -BeExactly '番組[1].ja.srt'
	}
	It '番組を移動しなかったときは、字幕ファイルも残すこと' {
		Set-Content -LiteralPath (Join-Path $script:subDest '番組[1].mp4') -Value 'old'
		Move-VideoFileToDestination -Path $script:subVideo -DestinationDir $script:subDest -ConflictAction 'Skip' | Out-Null
		Test-Path -LiteralPath (Join-Path $script:subDir '番組[1].ja.srt') | Should -BeTrue
	}
	It '番組を削除したときは、字幕ファイルも削除すること' {
		Remove-VideoFileSafely -Path $script:subVideo | Should -BeTrue
		(Get-ChildItem -LiteralPath $script:subDir -File).Name | Sort-Object | Should -Be @('残り.ja.srt', '番組[1] 続き.ja.srt', '番組[1] 続き.mp4')
	}
	It '0秒字幕があるときだけ直し、更新日時を変えないこと' {
		$srt = Join-Path $script:subDir '番組[1].ja.srt'
		Repair-SubtitleFile -VideoPath $script:subVideo | Should -BeFalse
		Set-Content -LiteralPath $srt -Encoding UTF8 -Value "1`n00:00:01,000 --> 00:00:01,000`n一行目`n`n2`n00:00:01,000 --> 00:00:03,000`n二行目`n"
		$date = [DateTime]'2026-01-02 03:04:05'
		[IO.File]::SetLastWriteTime($srt, $date)
		Repair-SubtitleFile -VideoPath $script:subVideo | Should -BeTrue
		$text = Get-Content -LiteralPath $srt -Raw -Encoding UTF8
		$text | Should -Not -Match '00:00:01,000 --> 00:00:01,000'
		$text | Should -Match '一行目'
		(Get-Item -LiteralPath $srt).LastWriteTime | Should -Be $date
	}
}
