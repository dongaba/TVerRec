Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	. (Join-Path $PSScriptRoot 'tverrec_functions.TestSetup.ps1')
}

AfterAll {
	if ($script:cleanupUserSetting) { Remove-Item -LiteralPath $script:userSettingPath -ErrorAction SilentlyContinue }
}

Describe 'ConvertFrom-NamedSaveDirSetting' {
	It '名前とフォルダの組にし、使えない指定は警告して除くこと' {
		$root = if ($IsWindows) { 'C:\' } else { '/' }
		$setting = 'アニメ={0}anime; 家族用＝{0}家族 用=x/ ;;名前 空白={0}a;=b;c=;相対=a/b;アニメ={0}c;ルート={0}' -f $root
		$dirs = @(ConvertFrom-NamedSaveDirSetting -Setting $setting -WarningVariable warnings 3>$null)
		@($dirs.ForEach({ '{0}|{1}' -f $_.Name, $_.Path })) | Should -Be @("アニメ|${root}anime", "家族用|${root}家族 用=x", "ルート|$root")
		@($warnings).Count | Should -Be 5
	}
	It '空なら、何も返さないこと' { @(ConvertFrom-NamedSaveDirSetting -Setting '').Count | Should -Be 0 }
}

Describe 'Get-SaveDirPath' {
	AfterEach { $script:saveBaseDir = '' ; $script:namedSaveDir = '' }
	It 'いつもの移動先と、キーワードごとの保存先を、重複を除いて返すこと' {
		$root = if ($IsWindows) { 'C:\' } else { '/' }
		$script:saveBaseDir = '{0}a;;{0}b/' -f $root
		$script:namedSaveDir = 'x={0}b;y={0}c' -f $root
		Get-SaveDirPath | Should -Be @("${root}a", "${root}b/", "${root}c")
		$script:saveBaseDir = $script:namedSaveDir = ''
		@(Get-SaveDirPath).Count | Should -Be 0
	}
}

Describe 'Get-KeywordSpecificity' {
	It '「<Keyword>」は<Expected>' -ForEach @(@{ Keyword = 'series/sr1' ; Expected = 0 }, @{ Keyword = 'lp/episodes/ep1' ; Expected = 0 }, @{ Keyword = 'talents/t1' ; Expected = 1 }, @{ Keyword = 'tag/anime' ; Expected = 2 }, @{ Keyword = '刑事' ; Expected = 2 }) {
		Get-KeywordSpecificity -Keyword $Keyword | Should -Be $Expected
	}
}

Describe '保存先の記録' {
	BeforeEach {
		Mock Wait-FileLock {}
		Mock Unlock-File {}
		$script:destinationFilePath = Join-Path $TestDrive ('{0}.csv' -f [Guid]::NewGuid().ToString('N'))
		$script:destinationLockFilePath = Join-Path $TestDrive 'dest.lock'
		function Get-TestInfo { Param ($Path, $Name) [PSCustomObject]@{ fileRelPath = $Path ; destination = $Name } }
	}
	AfterAll { $script:destinationFilePath = '' ; $script:destinationLockFilePath = '' }
	It '保存先を選んでいない番組だけなら、ファイルを作らないこと' {
		Save-VideoDestination -VideoInfo (Get-TestInfo '番組/a.mp4' '')
		Save-VideoDestination -VideoInfo ([PSCustomObject]@{ fileRelPath = '番組/a.mp4' })
		Test-Path -LiteralPath $script:destinationFilePath | Should -BeFalse
	}
	It '同じ内容は書き足さず、変わったときと、いつもの場所に戻したときは、後の記録を使うこと' {
		$path = 'がぎ番組/a.mp4'
		foreach ($name in 'アニメ', 'アニメ', '家族用') { Save-VideoDestination -VideoInfo (Get-TestInfo $path $name) }
		@(Import-Csv -LiteralPath $script:destinationFilePath).Count | Should -Be 2
		(Import-VideoDestination)[(ConvertTo-VideoDestinationKey -Path $path.Normalize([Text.NormalizationForm]::FormD))].destination | Should -BeExactly '家族用'
		Save-VideoDestination -VideoInfo (Get-TestInfo $path '')
		(Import-VideoDestination)[(ConvertTo-VideoDestinationKey -Path $path)].destination | Should -BeExactly ''
	}
}

Describe 'Resolve-DownloadedVideoPath' {
	It 'ダウンロード先の外を指す記録は、使わないこと' {
		$script:downloadBaseDir = Join-Path $TestDrive 'down'
		New-Item -ItemType Directory -Path $script:downloadBaseDir | Out-Null
		Set-Content -LiteralPath (Join-Path $TestDrive 'x.mp4') -Value 'x'
		Set-Content -LiteralPath (Join-Path $script:downloadBaseDir 'y.mp4') -Value 'y'
		Resolve-DownloadedVideoPath -RelativePath '../x.mp4' | Should -BeExactly ''
		Resolve-DownloadedVideoPath -RelativePath 'y.mp4' | Should -Be (Join-Path $script:downloadBaseDir 'y.mp4')
	}
}
