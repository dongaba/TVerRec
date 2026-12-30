Import-Module Pester -MinimumVersion 6.0

# * unix/common.sh の、足りないソフトウェアをaptで入れる処理を確認する。Windowsでは実行しない(-Skip:$IsWindows)
#   本物のapt・sudo・通信は使わず、同じ名前のシェルの関数に差し替えて、呼び出された内容を記録する

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	Write-Host ('　テスト対象: {0}' -f (Join-Path $script:repoRoot 'unix/common.sh'))

	# common.sh を読み込み、コマンドを差し替えてから、指定した関数を実行する。戻り値は、終了コードと、呼び出されたコマンドの記録
	function script:Invoke-CommonFunction {
		Param (
			[Parameter(Mandatory = $true)][String]$Function,
			[String]$OsRelease = '',
			[String]$Architecture = 'amd64',
			[String]$Answer = 'y',
			[String]$Override = ''
		)
		$dir = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $dir | Out-Null
		[System.IO.File]::WriteAllText((Join-Path $dir 'os-release'), $OsRelease)
		$shell = @(
			'. "$1/unix/common.sh"'
			'testDir="$2"'
			'OS_RELEASE="$testDir/os-release"'
			'log() { echo "$*" >> "$testDir/log" ; }'
			'can_ask() { return 0 ; }'
			'uname() { echo Linux ; }'
			'id() { echo 1000 ; }'
			'sudo() { log "sudo $(echo "$*" | sed "s#/[^ ]*/##g")" ; }'
			'apt-get() { log "NG: sudoなしのapt-get" ; }'
			'apt-cache() { echo "  Candidate: 3.12.3-0ubuntu2" ; }'
			('dpkg() {{ case "$1" in --print-architecture) echo {0} ;; *) return 1 ;; esac ; }}' -f $Architecture)
			'fetch() { log "fetch $1" ; case "$1" in *api.github.com*) printf "{\n  \"tag_name\": \"v7.7.1\",\n  \"name\": \"v7.7.1 Release\"\n}\n" ;; *) echo deb ;; esac ; }'
			$Override
			('echo "{0}" | {{ {1} > /dev/null ; echo $? > "$testDir/status" ; }}' -f $Answer, $Function)
		) -join "`n"
		[System.IO.File]::WriteAllText((Join-Path $dir 'run.sh'), ($shell + "`n"))
		& bash (Join-Path $dir 'run.sh') $script:repoRoot $dir 2>&1 | Out-Null
		$logPath = Join-Path $dir 'log'
		return [PSCustomObject]@{
			Status = [Int32](Get-Content -LiteralPath (Join-Path $dir 'status'))
			Log    = @(if (Test-Path -LiteralPath $logPath) { Get-Content -LiteralPath $logPath })
		}
	}
}

Describe 'offer_apt_pwsh(PowerShellをaptで入れる)' -Skip:$IsWindows {
	It '<name> では、Microsoftの配布元(<repo>)を登録して入れること' -ForEach @(
		@{ name = 'Debian 12'; arch = 'amd64'; repo = 'debian/12'; os = "ID=debian`nVERSION_CODENAME=bookworm`n" }
		@{ name = 'Debian 13(ARM)'; arch = 'arm64'; repo = 'debian/13'; os = "ID=debian`nVERSION_CODENAME=trixie`n" }
		@{ name = 'Ubuntu 24.04'; arch = 'amd64'; repo = 'ubuntu/24.04'; os = "ID=ubuntu`nVERSION_CODENAME=noble`nUBUNTU_CODENAME=noble`n" }
		@{ name = 'Ubuntu 26.04'; arch = 'amd64'; repo = 'ubuntu/26.04'; os = "ID=ubuntu`nVERSION_CODENAME=resolute`nUBUNTU_CODENAME=resolute`n" }
		@{ name = 'Linux Mint 22.3'; arch = 'amd64'; repo = 'ubuntu/24.04'; os = "ID=linuxmint`nVERSION_CODENAME=zena`nUBUNTU_CODENAME=noble`n" }
	) {
		$result = Invoke-CommonFunction -Function 'offer_apt_pwsh' -OsRelease $os -Architecture $arch
		$result.Status | Should -Be 0
		$result.Log | Should -Be @(
			"fetch https://packages.microsoft.com/config/$repo/packages-microsoft-prod.deb"
			'sudo dpkg -i packages-microsoft-prod.deb'
			'sudo apt-get update'
			'sudo apt-get install -y powershell'
		)
	}

	It '<name> では、公式の.debで入れること' -ForEach @(
		@{ name = 'Ubuntu 25.04'; arch = 'amd64'; os = "ID=ubuntu`nVERSION_CODENAME=plucky`nUBUNTU_CODENAME=plucky`n" }
		@{ name = 'Ubuntu 24.04(ARM)'; arch = 'arm64'; os = "ID=ubuntu`nVERSION_CODENAME=noble`nUBUNTU_CODENAME=noble`n" }
	) {
		$result = Invoke-CommonFunction -Function 'offer_apt_pwsh' -OsRelease $os -Architecture $arch
		$result.Status | Should -Be 0
		$deb = 'powershell_7.7.1-1.deb_{0}.deb' -f $arch
		$result.Log | Should -Be @(
			'fetch https://api.github.com/repos/PowerShell/PowerShell/releases/latest'
			"fetch https://github.com/PowerShell/PowerShell/releases/download/v7.7.1/$deb"
			'sudo apt-get update'
			"sudo apt-get install -y $deb"
		)
	}

	It '「<answer>」と答えたときは、何も入れないこと' -ForEach @(@{ answer = 'n' }, @{ answer = '' }) {
		$result = Invoke-CommonFunction -Function 'offer_apt_pwsh' -OsRelease "ID=debian`nVERSION_CODENAME=bookworm`n" -Answer $answer
		$result.Status | Should -Not -Be 0
		$result.Log | Should -BeNullOrEmpty
	}

	It '<name> では、確認せずに、入れ方の表示に任せること' -ForEach @(
		@{ name = '32ビットのRaspberry Pi OS'; arch = 'armhf'; override = ''; os = "ID=debian`nVERSION_CODENAME=bookworm`n" }
		@{ name = '対応していないDebianの派生'; arch = 'amd64'; override = ''; os = "ID=kali`nVERSION_CODENAME=kali-rolling`n" }
		@{ name = '画面から答えられないとき'; arch = 'amd64'; override = 'can_ask() { return 1 ; }'; os = "ID=debian`nVERSION_CODENAME=bookworm`n" }
		@{ name = 'macOS'; arch = 'amd64'; override = 'uname() { echo Darwin ; }'; os = "ID=debian`nVERSION_CODENAME=bookworm`n" }
	) {
		$result = Invoke-CommonFunction -Function 'offer_apt_pwsh' -OsRelease $os -Architecture $arch -Override $override
		$result.Status | Should -Not -Be 0
		$result.Log | Should -BeNullOrEmpty
	}

	It 'ダウンロードに失敗したら、何も入れずに失敗を返すこと' {
		$result = Invoke-CommonFunction -Function 'offer_apt_pwsh' -OsRelease "ID=debian`nVERSION_CODENAME=bookworm`n" -Override 'fetch() { return 1 ; }'
		$result.Status | Should -Not -Be 0
		$result.Log | Should -BeNullOrEmpty
	}
}

Describe 'offer_apt_python(Pythonをaptで入れる)' -Skip:$IsWindows {
	It 'aptで入る版が新しければ、入れること' {
		$result = Invoke-CommonFunction -Function 'offer_apt_python'
		$result.Status | Should -Be 0
		$result.Log | Should -Be @('sudo apt-get install -y python3')
	}
	It '<name> は、確認しないこと' -ForEach @(
		@{ name = 'aptで入る版が古いとき'; override = 'apt-cache() { echo "  Candidate: 3.10.6-1~22.04.1" ; }' }
		@{ name = 'aptで入る版が分からないとき'; override = 'apt-cache() { echo "  Candidate: (none)" ; }' }
		@{ name = 'すでに入っているとき'; override = 'dpkg() { return 0 ; }' }
	) {
		$result = Invoke-CommonFunction -Function 'offer_apt_python' -Override $override
		$result.Status | Should -Not -Be 0
		$result.Log | Should -BeNullOrEmpty
	}
}
