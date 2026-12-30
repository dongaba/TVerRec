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
