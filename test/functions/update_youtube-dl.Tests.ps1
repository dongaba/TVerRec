Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$targetFile = Join-Path $script:repoRoot ('src/functions/{0}' -f (Split-Path $PSCommandPath -Leaf).Replace('.Tests.ps1', '.ps1'))
	Write-Host ('　テスト対象: {0}' -f $targetFile)
	$script:msgAll = Get-Content -Path (Join-Path $script:repoRoot 'resources/lang/messages.json') -Raw | ConvertFrom-Json
	$script:msg = $script:msgAll.'ja-JP'
	# * ドット読み込みでは関数の定義だけを行い、更新処理は実行されない
	# * yt-dlpの配置先を決める関数(Get-YtdlBinDirなど)は、テスト対象がcommon_system_functions.ps1から読み込む
	. $targetFile
	Write-Host ('　テスト対象の読み込みを行いました')
	# 変数の退避
	$script:ytBackupNames = 'binDir', 'timeoutSec', 'preferredYoutubedl'
	$script:ytBackup = @{}
	foreach ($n in $script:ytBackupNames) { $script:ytBackup[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' } }
	# ダウンロード先は、OSの一時ディレクトリの下の作業ディレクトリ(tverrec-ytdl-<ランダムな文字列>)であること
	function script:Get-YtdlWorkFilePattern {
		Param ([String]$Name)
		return ('^{0}tverrec-ytdl-[0-9a-f]{{32}}[\\/]{1}$' -f [regex]::Escape([IO.Path]::GetTempPath()), [regex]::Escape($Name))
	}
	# 配置先に、yt-dlp以外(入れ替えの途中の.tmpなど)が残っていないこと
	function script:Assert-YtdlDirClean {
		@(Get-ChildItem -LiteralPath $script:ytDir -Force).Name | Should -Be @((Split-Path -Leaf $script:ytLocal))
	}
	# Linux/macOSでは、バージョンを返すだけの実行ファイルを偽物として使う
	function script:New-FakeYtdl {
		Param ([String]$Path, [String]$Version)
		Set-Content -LiteralPath $Path -Value ("#!/bin/sh`necho {0}" -f $Version) -NoNewline
		if (!$IsWindows) { & chmod a+x $Path }
	}
}

AfterAll {
	foreach ($n in $script:ytBackupNames) {
		if ($script:ytBackup[$n] -is [String] -and $script:ytBackup[$n] -eq '__unset__') { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
		else { Set-Variable -Name $n -Scope Script -Value $script:ytBackup[$n] }
	}
}

#----------------------------------------------------------------------
# youtube-dlの更新
#----------------------------------------------------------------------
Describe 'Update-Ytdl' {
	BeforeEach {
		$script:binDir = Join-Path $TestDrive ('bin{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:binDir -Force | Out-Null
		$script:timeoutSec = 5
		$script:preferredYoutubedl = 'yt-dlp'
		# * yt-dlpは、OS・アーキテクチャごとの配置先(bin/<OS>-<アーキテクチャ>)に置かれる
		$script:ytDir = Get-YtdlBinDir -BaseDir $script:binDir
		New-Item -ItemType Directory -Path $script:ytDir -Force | Out-Null
		$script:ytLocal = Join-Path $script:ytDir $(if ($IsWindows) { 'yt-dlp.exe' } else { 'yt-dlp' })
		$script:ytLatest = '2025.02.03'
		# * Pythonを内蔵したyt-dlpを使わない場合の動作を、既定とする
		Mock Get-YtdlStandaloneName { '' }
		Mock Write-Warning {}
		Mock Invoke-RestMethod { @([PSCustomObject]@{ Tag_Name = $script:ytLatest }, [PSCustomObject]@{ Tag_Name = '2020.01.01' }) }
		# ダウンロードの代わりに、最新バージョンを返す偽物の実行ファイルを配置する
		Mock Invoke-WebRequest {
			$script:ytDownloadUri = $Uri
			$script:ytDownloadOut = $OutFile
			New-FakeYtdl -Path $OutFile -Version $script:ytLatest
		}
	}

	Context '共通' {
		It '対応していない種類が指定されたら、警告して終了し、GitHubに問い合わせないこと' {
			$script:preferredYoutubedl = 'unknown-ytdl'
			Update-Ytdl | Out-Null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ToolInvalidSource -f 'unknown-ytdl') }
			Should -Invoke Invoke-RestMethod -Times 0 -Exactly
			Should -Invoke Invoke-WebRequest -Times 0 -Exactly
		}
		It '最新バージョンを取得できなければ、警告して終了し、ダウンロードしないこと' {
			Mock Invoke-RestMethod { throw 'network down' }
			Update-Ytdl | Out-Null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ToolLatestNotIdentified -f 'yt-dlp') }
			Should -Invoke Invoke-WebRequest -Times 0 -Exactly
		}
		It '応答にタグ名がなければ、ローカルになくても「最新です」とせず、警告して終了し、ダウンロードしないこと' -ForEach @(
			@{ Case = 'タグ名なし' ; Response = { @([PSCustomObject]@{ Name = 'x' }) } }
			@{ Case = 'タグ名が空' ; Response = { @([PSCustomObject]@{ Tag_Name = '' }) } }
			@{ Case = 'リリースなし' ; Response = { @() } }
		) {
			# * 未導入だと現在のバージョンも空になり、空どうしの比較で「最新です」と誤表示して、導入されなかった
			$script:ytResponse = $Response
			Mock Invoke-RestMethod { & $script:ytResponse }
			$out = (Update-Ytdl) -join "`n"
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ToolLatestNotIdentified -f 'yt-dlp') }
			$out | Should -Not -Match ([regex]::Escape(($script:msg.ToolUpToDate -f 'yt-dlp')))
			Should -Invoke Invoke-WebRequest -Times 0 -Exactly
		}
		It 'ダウンロードに失敗したら、警告して終了すること' {
			Mock Invoke-WebRequest { throw 'download failed' }
			Update-Ytdl | Out-Null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ToolDownloadFailed -f 'yt-dlp') }
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq 'download failed' }
		}
		It '最新リリースの一覧は、種類ごとのGitHubリポジトリに問い合わせること' -ForEach @(
			@{ Kind = 'yt-dlp' ; Repo = 'yt-dlp/yt-dlp' }
			@{ Kind = 'ytdl-patched' ; Repo = 'yt-dlp/yt-dlp' }	# サポートをやめたので、yt-dlpを使う
			@{ Kind = 'yt-dlp-nightly' ; Repo = 'yt-dlp/yt-dlp-nightly-builds' }
		) {
			$script:preferredYoutubedl = $Kind
			Update-Ytdl | Out-Null
			Should -Invoke Invoke-RestMethod -ParameterFilter { $Uri -eq ('https://api.github.com/repos/{0}/releases' -f $Repo) -and $TimeoutSec -eq 5 }
		}
		It '終了後に、処理中の変数を残さないこと' {
			Update-Ytdl | Out-Null
			Test-Path Variable:\ytdlPath | Should -BeFalse
		}
	}

	Context 'Linux/macOS' -Skip:$IsWindows {
		It '最新バージョンと同じなら、「最新です」と表示し、ダウンロードしないこと' {
			New-FakeYtdl -Path $script:ytLocal -Version $script:ytLatest
			$out = (Update-Ytdl) -join "`n"
			$out | Should -Match ([regex]::Escape(($script:msg.ToolUpToDate -f 'yt-dlp')))
			$out | Should -Match ([regex]::Escape(($script:msg.ToolLocalVersion -f $script:ytLatest)))
			Should -Invoke Invoke-WebRequest -Times 0 -Exactly
			Should -Invoke Write-Warning -Times 0 -Exactly
		}
		It '古ければ、警告して最新版をダウンロードし、実行権限を付けて、更新後のバージョンを表示すること' {
			New-FakeYtdl -Path $script:ytLocal -Version '2024.01.01'
			$out = (Update-Ytdl) -join "`n"
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ToolOutdated -f 'yt-dlp') }
			Should -Invoke Invoke-WebRequest -Times 1 -Exactly
			$script:ytDownloadUri | Should -Be ('https://github.com/yt-dlp/yt-dlp/releases/download/{0}/yt-dlp' -f $script:ytLatest)
			$script:ytDownloadOut | Should -Match (Get-YtdlWorkFilePattern -Name 'yt-dlp')
			& test -x $script:ytLocal
			$LASTEXITCODE | Should -Be 0
			$out | Should -Match ([regex]::Escape(($script:msg.ToolLocalVersion -f '2024.01.01')))
			$out | Should -Match ([regex]::Escape(($script:msg.ToolRemoteVersion -f $script:ytLatest)))
			$out | Should -Match ([regex]::Escape(($script:msg.ToolUpdated -f 'yt-dlp', $script:ytLatest)))
		}
		It 'ローカルになければ、バージョン空として最新版をダウンロードすること' {
			(Update-Ytdl) -join "`n" | Should -Match ([regex]::Escape(($script:msg.ToolUpdated -f 'yt-dlp', $script:ytLatest)))
			Should -Invoke Invoke-WebRequest -Times 1 -Exactly
		}
		It 'ローカルの実行ファイルを起動できなくても、例外にならずバージョン空として更新すること' {
			# * 実行権限はあるが起動できないファイル(存在しないインタプリタを指すshebang)
			# * 実行権限のないファイルを&で起動すると、PowerShellがxdg-open/openに渡して関連付けられたアプリが開いてしまうため使わない
			Set-Content -LiteralPath $script:ytLocal -Value "#!/nonexistent/interpreter`n" -NoNewline
			& chmod a+x $script:ytLocal
			{ Update-Ytdl | Out-Null } | Should -Not -Throw
			Should -Invoke Invoke-WebRequest -Times 1 -Exactly
			((& $script:ytLocal --version) -join '') | Should -Be $script:ytLatest
		}
		It '<Kind>は、Pythonを内蔵したファイルをダウンロードし、yt-dlpという名前で配置すること' -ForEach @(
			@{ Kind = 'yt-dlp' ; Repo = 'yt-dlp/yt-dlp' }
			@{ Kind = 'yt-dlp-nightly' ; Repo = 'yt-dlp/yt-dlp-nightly-builds' }
		) {
			$script:preferredYoutubedl = $Kind
			Mock Get-YtdlStandaloneName { 'yt-dlp_test' }
			Update-Ytdl | Out-Null
			$script:ytDownloadUri | Should -Be ('https://github.com/{0}/releases/download/{1}/yt-dlp_test' -f $Repo, $script:ytLatest)
			$script:ytDownloadOut | Should -Match (Get-YtdlWorkFilePattern -Name 'yt-dlp')
			(& $script:ytLocal --version) | Should -Be $script:ytLatest
		}
		It 'Pythonのスクリプトのyt-dlpが入っていれば、最新バージョンでも、Pythonを内蔵したものに入れ替えること' {
			New-FakeYtdl -Path $script:ytLocal -Version $script:ytLatest
			Mock Get-YtdlStandaloneName { 'yt-dlp_test' }
			(Update-Ytdl) -join "`n" | Should -Match ([regex]::Escape($script:msg.YtdlStandalone))
			Should -Invoke Invoke-WebRequest -Times 1 -Exactly
			Should -Invoke Write-Warning -Times 0 -Exactly
		}
		It 'Pythonを内蔵したyt-dlpが最新バージョンなら、ダウンロードしないこと' {
			New-FakeYtdl -Path $script:ytLocal -Version $script:ytLatest
			Mock Get-YtdlStandaloneName { 'yt-dlp_test' }
			Mock Test-YtdlStandalone { $true }
			(Update-Ytdl) -join "`n" | Should -Match ([regex]::Escape(($script:msg.ToolUpToDate -f 'yt-dlp')))
			Should -Invoke Invoke-WebRequest -Times 0 -Exactly
		}
		It 'yt-dlp-nightlyは、nightlyのリポジトリからyt-dlpのファイルをダウンロードすること' {
			$script:preferredYoutubedl = 'yt-dlp-nightly'
			Update-Ytdl | Out-Null
			$script:ytDownloadUri | Should -Be ('https://github.com/yt-dlp/yt-dlp-nightly-builds/releases/download/{0}/yt-dlp' -f $script:ytLatest)
			$script:ytDownloadOut | Should -Match (Get-YtdlWorkFilePattern -Name 'yt-dlp')
		}
		It 'ダウンロードに失敗したときは、元の実行ファイルを変更しないこと' {
			New-FakeYtdl -Path $script:ytLocal -Version '2024.01.01'
			Mock Invoke-WebRequest { throw 'download failed' }
			Update-Ytdl | Out-Null
			(& $script:ytLocal --version) | Should -Be '2024.01.01'
		}
		It 'bin直下の旧配置のyt-dlpがこの環境で動けば、配置先に引き継いで旧配置を削除し、引き継いだもののバージョンで更新の要否を判定すること' {
			Remove-Item -LiteralPath $script:ytDir -Recurse -Force
			New-FakeYtdl -Path (Join-Path $script:binDir 'yt-dlp') -Version $script:ytLatest
			$out = (Update-Ytdl) -join "`n"
			$out | Should -Match ([regex]::Escape(($script:msg.ToolUpToDate -f 'yt-dlp')))
			Should -Invoke Invoke-WebRequest -Times 0 -Exactly
			Test-Path -LiteralPath (Join-Path $script:binDir 'yt-dlp') | Should -BeFalse
			(& $script:ytLocal --version) | Should -Be $script:ytLatest
		}
		It 'ダウンロードが途中で失敗したときは、元の実行ファイルを変更せず、作業ディレクトリも一時ファイルも残さないこと' {
			New-FakeYtdl -Path $script:ytLocal -Version '2024.01.01'
			# * 作業ディレクトリのファイルに書き込んだ後で失敗する
			Mock Invoke-WebRequest { $script:ytDownloadOut = $OutFile ; Set-Content -LiteralPath $OutFile -Value 'partial' -NoNewline ; throw 'connection reset' }
			Update-Ytdl | Out-Null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ToolDownloadFailed -f 'yt-dlp') }
			(& $script:ytLocal --version) | Should -Be '2024.01.01'
			Assert-YtdlDirClean
			Test-Path -LiteralPath (Split-Path -Parent $script:ytDownloadOut) | Should -BeFalse
		}
		It '空のファイルがダウンロードされたときは、元の実行ファイルを変更せず、作業ディレクトリも一時ファイルも残さないこと' {
			New-FakeYtdl -Path $script:ytLocal -Version '2024.01.01'
			Mock Invoke-WebRequest { $script:ytDownloadOut = $OutFile ; Set-Content -LiteralPath $OutFile -Value '' -NoNewline }
			Update-Ytdl | Out-Null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ToolDownloadFailed -f 'yt-dlp') }
			(& $script:ytLocal --version) | Should -Be '2024.01.01'
			Assert-YtdlDirClean
			Test-Path -LiteralPath (Split-Path -Parent $script:ytDownloadOut) | Should -BeFalse
		}
		It 'ダウンロードしたyt-dlpを起動できなければ、バージョン確認の失敗を警告し、元の実行ファイルを変更しないこと' {
			New-FakeYtdl -Path $script:ytLocal -Version '2024.01.01'
			Mock Invoke-WebRequest {
				$script:ytDownloadOut = $OutFile
				Set-Content -LiteralPath $OutFile -Value "#!/nonexistent/interpreter`n" -NoNewline
			}
			Update-Ytdl | Out-Null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.ToolVersionCheckFailed }
			(& $script:ytLocal --version) | Should -Be '2024.01.01'
			Assert-YtdlDirClean
			Test-Path -LiteralPath (Split-Path -Parent $script:ytDownloadOut) | Should -BeFalse
		}
		It 'ダウンロードしたyt-dlpが、終了コード0でも何も出力しなければ、バージョン確認の失敗として扱うこと' {
			New-FakeYtdl -Path $script:ytLocal -Version '2024.01.01'
			Mock Invoke-WebRequest { $script:ytDownloadOut = $OutFile ; Set-Content -LiteralPath $OutFile -Value "#!/bin/sh`nexit 0`n" -NoNewline }
			Update-Ytdl | Out-Null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.ToolVersionCheckFailed }
			(& $script:ytLocal --version) | Should -Be '2024.01.01'
		}
		It '配置先との入れ替えに失敗したら、配置の失敗を警告し、元の実行ファイルを変更せず、一時ファイルを残さないこと' {
			New-FakeYtdl -Path $script:ytLocal -Version '2024.01.01'
			Mock Move-Item { throw 'in use' }
			Update-Ytdl | Out-Null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq ($script:msg.ToolDeployFailed -f 'yt-dlp') }
			(& $script:ytLocal --version) | Should -Be '2024.01.01'
			Assert-YtdlDirClean
			Test-Path -LiteralPath (Split-Path -Parent $script:ytDownloadOut) | Should -BeFalse
		}
		It 'ダウンロードに成功したときは、元の実行ファイルを置き換え、作業ディレクトリも一時ファイルも残さないこと' {
			New-FakeYtdl -Path $script:ytLocal -Version '2024.01.01'
			Update-Ytdl | Out-Null
			(& $script:ytLocal --version) | Should -Be $script:ytLatest
			Assert-YtdlDirClean
			Test-Path -LiteralPath (Split-Path -Parent $script:ytDownloadOut) | Should -BeFalse
			& test -x $script:ytLocal
			$LASTEXITCODE | Should -Be 0
		}
		It '配置先に残った入れ替えの途中ファイルは、1日以上前のものだけを削除すること' {
			New-FakeYtdl -Path $script:ytLocal -Version $script:ytLatest
			$stale = Join-Path $script:ytDir 'yt-dlp.0123456789abcdef0123456789abcdef.tmp'
			$fresh = Join-Path $script:ytDir 'yt-dlp.fedcba9876543210fedcba9876543210.tmp'
			$ffTmp = Join-Path $script:ytDir 'ffmpeg.00000000000000000000000000000000.tmp'
			foreach ($f in $stale, $fresh, $ffTmp) { Set-Content -LiteralPath $f -Value 'x' -NoNewline }
			(Get-Item -LiteralPath $stale).LastWriteTime = (Get-Date).AddDays(-2)
			(Get-Item -LiteralPath $ffTmp).LastWriteTime = (Get-Date).AddDays(-2)
			Update-Ytdl | Out-Null
			Test-Path -LiteralPath $stale | Should -BeFalse
			Test-Path -LiteralPath $fresh | Should -BeTrue
			# * ffmpegの途中ファイルは、ffmpegの更新処理が片付ける
			Test-Path -LiteralPath $ffTmp | Should -BeTrue
		}
	}

	Context 'Windows' -Skip:(-not $IsWindows) {
		It 'ダウンロードするファイルと配置するファイルは、.exeを付けた名前になること' {
			Update-Ytdl | Out-Null
			$script:ytDownloadUri | Should -Be ('https://github.com/yt-dlp/yt-dlp/releases/download/{0}/yt-dlp.exe' -f $script:ytLatest)
			$script:ytDownloadOut | Should -Match (Get-YtdlWorkFilePattern -Name 'yt-dlp.exe')
		}
		It '配置した実行ファイルを起動できなければ、バージョン確認の失敗を警告すること' {
			# * 偽物のexeは実行できないため、更新後のバージョン確認に失敗する
			Mock Invoke-WebRequest { Set-Content -LiteralPath $OutFile -Value 'not an exe' -NoNewline }
			Update-Ytdl | Out-Null
			Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -eq $script:msg.ToolVersionCheckFailed }
		}
	}
}

#----------------------------------------------------------------------
# Pythonを内蔵したyt-dlpの選択
#----------------------------------------------------------------------
Describe 'Get-YtdlKind' {
	It '「<Kind>」は「<Expected>」' -ForEach @(
		@{ Kind = 'ytdl-patched' ; Expected = 'yt-dlp' }
		@{ Kind = 'yt-dlp' ; Expected = 'yt-dlp' }
		@{ Kind = 'yt-dlp-nightly' ; Expected = 'yt-dlp-nightly' }
		@{ Kind = '' ; Expected = '' }
	) { Get-YtdlKind -Kind $Kind | Should -Be $Expected }
}

Describe 'Get-RuntimeIdentifierName' {
	It 'いまの環境の、OSとCPUの種類を表す名前を返すこと' {
		$expectedOs = if ($IsWindows) { 'win' } elseif ($IsMacOS) { 'osx' } else { 'linux|alpine|ubuntu|debian' }
		$arch = ([String][System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture).ToLowerInvariant()
		Get-RuntimeIdentifierName | Should -Match ('^({0}).*-{1}$' -f $expectedOs, $arch)
	}

	It 'PowerShell 7.0(.NETに名前を返す機能がない)でも、同じ形の名前を返すこと' {
		$expectedOs = if ($IsWindows) { 'win' } elseif ($IsMacOS) { 'osx' } else { 'linux' }
		$arch = ([String][System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture).ToLowerInvariant()
		Get-RuntimeIdentifierName -Legacy | Should -Match ('^{0}(-musl)?-{1}$' -f $expectedOs, $arch)
	}
}

Describe 'Get-YtdlStandaloneName' {
	It '<Kind> / <Rid> は「<Expected>」' -ForEach @(
		@{ Kind = 'yt-dlp' ; Rid = 'osx-arm64' ; Expected = 'yt-dlp_macos' }
		@{ Kind = 'yt-dlp-nightly' ; Rid = 'osx-x64' ; Expected = 'yt-dlp_macos' }
		@{ Kind = 'yt-dlp' ; Rid = 'linux-x64' ; Expected = 'yt-dlp_linux' }
		@{ Kind = 'yt-dlp' ; Rid = 'linux-arm64' ; Expected = 'yt-dlp_linux_aarch64' }
		@{ Kind = 'yt-dlp' ; Rid = 'linux-musl-x64' ; Expected = 'yt-dlp_musllinux' }
		@{ Kind = 'yt-dlp' ; Rid = 'linux-musl-arm64' ; Expected = 'yt-dlp_musllinux_aarch64' }
		@{ Kind = 'yt-dlp' ; Rid = 'linux-arm' ; Expected = '' }
		@{ Kind = 'ytdl-patched' ; Rid = 'linux-x64' ; Expected = '' }
		@{ Kind = '' ; Rid = 'linux-x64' ; Expected = '' }
	) { Get-YtdlStandaloneName -Kind $Kind -RuntimeIdentifier $Rid | Should -Be $Expected }
}

Describe 'Test-YtdlStandalone' {
	It '<Case> は <Expected>' -ForEach @(
		@{ Case = 'Pythonのスクリプト' ; Bytes = [Byte[]](0x23, 0x21, 0x2f, 0x75) ; Expected = $false }
		@{ Case = '実行ファイル' ; Bytes = [Byte[]](0x7f, 0x45, 0x4c, 0x46) ; Expected = $true }
	) {
		$path = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		[IO.File]::WriteAllBytes($path, $Bytes)
		Test-YtdlStandalone -Path $path | Should -Be $Expected
	}
	It 'ファイルがなければ $false' { Test-YtdlStandalone -Path (Join-Path $TestDrive 'nothing') | Should -BeFalse }
}

#----------------------------------------------------------------------
# スクリプトとして実行したときの動作(環境設定と更新処理の呼び出し)
#----------------------------------------------------------------------
Describe 'update_youtube-dl.ps1をスクリプトとして実行したとき' {
	BeforeEach {
		# * 本物のbin・confに触れないよう、スクリプト・メッセージ・設定を一時ディレクトリにまとめて実行する
		$script:sbRoot = Join-Path $TestDrive ('sb{0}' -f [Guid]::NewGuid().ToString('N'))
		# 計測用の写し(test/run_coverage.ps1 が作る)があれば、その中のスクリプトを実行する
		if ($env:TVERREC_COVERAGE_APP -and (Test-Path -LiteralPath (Join-Path $env:TVERREC_COVERAGE_APP 'src'))) {
			$script:sbRoot = $env:TVERREC_COVERAGE_APP
			foreach ($dir in 'conf', 'bin') { if (Test-Path -LiteralPath (Join-Path $script:sbRoot $dir)) { Remove-Item -LiteralPath (Join-Path $script:sbRoot $dir) -Recurse -Force } }
		}
		New-Item -ItemType Directory -Path (Join-Path $script:sbRoot 'src/functions'), (Join-Path $script:sbRoot 'resources/lang'), (Join-Path $script:sbRoot 'conf'), (Join-Path $script:sbRoot 'bin') -Force | Out-Null
		Copy-Item -LiteralPath $targetFile -Destination (Join-Path $script:sbRoot 'src/functions/update_youtube-dl.ps1')
		# * 単体で実行したときは、yt-dlpの配置先を決める関数をcommon_system_functions.ps1から読み込む
		Copy-Item -LiteralPath (Join-Path $script:repoRoot 'src/functions/common_system_functions.ps1') -Destination (Join-Path $script:sbRoot 'src/functions/common_system_functions.ps1')
		# * 環境設定は、update_ffmpeg.ps1とupdate_youtube-dl.ps1で共通
		Copy-Item -LiteralPath (Join-Path $script:repoRoot 'src/functions/tool_update_setup.ps1') -Destination (Join-Path $script:sbRoot 'src/functions/tool_update_setup.ps1')
		Copy-Item -LiteralPath (Join-Path $script:repoRoot 'resources/lang/messages.json') -Destination (Join-Path $script:sbRoot 'resources/lang/messages.json')
		Set-Content -LiteralPath (Join-Path $script:sbRoot 'conf/system_setting.ps1') -Value "`$script:preferredLanguage = ''`n" -NoNewline
		$script:sbBin = (Join-Path $script:sbRoot 'bin').Replace("'", "''")
		Set-Content -LiteralPath (Join-Path $script:sbRoot 'conf/user_setting.ps1') -Value ("`$script:binDir = '{0}'`n`$script:timeoutSec = 5`n`$script:preferredYoutubedl = 'sandbox-unknown'`n" -f $script:sbBin)
		$script:sbScript = Join-Path $script:sbRoot 'src/functions/update_youtube-dl.ps1'
		Push-Location
		Mock Write-Warning {}
	}
	AfterEach { Pop-Location }
	It '設定ファイルを読み込んで、更新処理を実行すること' {
		& $script:sbScript | Out-Null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*sandbox-unknown*' }
	}
	It '空白を含むディレクトリに置かれていても、更新処理を実行すること' {
		$spaced = Join-Path $TestDrive ('with space{0}' -f [Guid]::NewGuid().ToString('N'))
		Copy-Item -LiteralPath $script:sbRoot -Destination $spaced -Recurse
		& (Join-Path $spaced 'src/functions/update_youtube-dl.ps1') | Out-Null
		Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*sandbox-unknown*' }
	}
	It 'ブラウザー版のGUIから始めたときは、更新できなければ、例外にすること(画面で、失敗と分かるように)' {
		$err = try { & $script:sbScript 'web' $null | Out-Null ; '' } catch { $_.Exception.Message }
		@($script:msgAll.'ja-JP'.WebYtdlFailed, $script:msgAll.'en-US'.WebYtdlFailed) | Should -Contain $err
	}
	It 'ブラウザー版のGUIから始めたときに、更新できていれば、例外にしないこと' -Skip:$IsWindows {
		Set-Content -LiteralPath (Join-Path $script:sbRoot 'conf/user_setting.ps1') -Value ("`$script:binDir = '{0}'`n`$script:timeoutSec = 5`n`$script:preferredYoutubedl = 'yt-dlp'`n" -f $script:sbBin)
		Mock Invoke-RestMethod { @([PSCustomObject]@{ Tag_Name = '2025.02.03' }) }
		Mock Invoke-WebRequest { New-FakeYtdl -Path $OutFile -Version '2025.02.03' }
		{ & $script:sbScript 'web' $null | Out-Null } | Should -Not -Throw
		Should -Invoke Invoke-WebRequest -Times 1 -Exactly
	}
	It 'system_setting.ps1がなければ、例外にすること' {
		Remove-Item -LiteralPath (Join-Path $script:sbRoot 'conf/system_setting.ps1') -Force
		# * スクリプトは実行環境の言語でメッセージを出すため、日本語・英語のどちらでもよい
		$err = try { & $script:sbScript ; '' } catch { $_.Exception.Message }
		@($script:msgAll.'ja-JP'.SystemSettingNotFound, $script:msgAll.'en-US'.SystemSettingNotFound) | Should -Contain $err
	}
	It 'user_setting.ps1がなければ(Windows以外)、設定が完了していないとして例外にすること' -Skip:$IsWindows {
		Remove-Item -LiteralPath (Join-Path $script:sbRoot 'conf/user_setting.ps1') -Force
		$err = try { & $script:sbScript ; '' } catch { $_.Exception.Message }
		@($script:msgAll.'ja-JP'.UserSettingNotCompleted, $script:msgAll.'en-US'.UserSettingNotCompleted) | Should -Contain $err
	}
	It '実際のスクリプトを-WhatIfで実行しても、設定ファイルを読み込んで更新処理まで到達し、何も変更しないこと' {
		# * 一時ディレクトリ内のコピーではカバレッジが取れないため、実物を直接実行する。-WhatIfで更新処理の中身は実行しない
		$userSetting = Join-Path $script:repoRoot 'conf/user_setting.ps1'
		$created = -not (Test-Path $userSetting)
		if ($created) { Set-Content -LiteralPath $userSetting -Value ('$script:binDir = ''{0}''' -f $script:sbBin) }
		Mock Invoke-RestMethod {}
		Mock Invoke-WebRequest {}
		try {
			$WhatIfPreference = $true
			{ & $targetFile *> $null } | Should -Not -Throw
		} finally {
			$WhatIfPreference = $false
			if ($created) { Remove-Item -LiteralPath $userSetting -Force -ErrorAction SilentlyContinue }
		}
		Should -Invoke Invoke-RestMethod -Times 0 -Exactly
		Should -Invoke Invoke-WebRequest -Times 0 -Exactly
	}
	It 'ドット読み込みでは、更新処理を実行しないこと' {
		. $script:sbScript
		Should -Invoke Write-Warning -Times 0 -Exactly
	}
}
