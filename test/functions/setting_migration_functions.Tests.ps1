# setting_migration_functions.ps1 の関数のテスト(古い設定項目の引き継ぎ)

BeforeAll {
	Set-StrictMode -Version Latest
	. (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'src/functions/setting_migration_functions.ps1')
}

Describe 'ConvertTo-LoopIntervalSetting' {
	It '<Case>: 分に書き換えること' -ForEach @(
		@{ Case = '数字' ; Text = '$script:loopCycle = 3600' ; Expected = '$script:loopIntervalMin = 60' }
		@{ Case = '1分未満の端数は切り上げる' ; Text = '$script:loopCycle = 250' ; Expected = '$script:loopIntervalMin = 5' }
		@{ Case = '待たない設定' ; Text = '$script:loopCycle = 0' ; Expected = '$script:loopIntervalMin = 0' }
		@{ Case = '引用符で囲んだ数字' ; Text = '$script:loopCycle = ''7200''' ; Expected = '$script:loopIntervalMin = 120' }
		@{ Case = 'コメントとほかの行は変えない' ; Text = "# `$script:loopCycle = 5`r`n`$script:loopCycle = 7200 # メモ`r`n`$script:timeoutSec = 7`r`n" ; Expected = "# `$script:loopCycle = 5`r`n`$script:loopIntervalMin = 120 # メモ`r`n`$script:timeoutSec = 7`r`n" }
		@{ Case = '条件の中の行と、複数の行' ; Text = "`$script:loopCycle = 3600`nif (`$IsMacOS) { `$script:loopCycle = 1800 }" ; Expected = "`$script:loopIntervalMin = 60`nif (`$IsMacOS) { `$script:loopIntervalMin = 30 }" }
	) { ConvertTo-LoopIntervalSetting -Text $Text | Should -BeExactly $Expected }

	It '式(<Value>)は、分になる式に書き換えること' -ForEach @(
		@{ Value = '60 * 60 * 2' ; Expected = 120 }
		@{ Value = '(30 * 60)' ; Expected = 30 }
		@{ Value = '$(if ($true) { 1800 } else { 3600 })' ; Expected = 30 }
		@{ Value = 'if ($true) { 90 } else { 3600 }' ; Expected = 2 }
		@{ Value = '(1 + 1) * (60)' ; Expected = 2 }
	) {
		$result = ConvertTo-LoopIntervalSetting -Text ('$script:loopCycle = {0}' -f $Value)
		$result | Should -Not -Match 'loopCycle'
		& ([ScriptBlock]::Create(('{0} ; $script:loopIntervalMin' -f $result))) | Should -Be $Expected
	}

	It '<Case>: 書き換えないこと' -ForEach @(
		@{ Case = '空' ; Text = '' }
		@{ Case = 'コメントだけ' ; Text = '# $script:loopCycle = 7200' }
		@{ Case = '分の設定がすでにある' ; Text = "`$script:loopIntervalMin = 30`n`$script:loopCycle = 7200" }
		@{ Case = 'ほかの行でも使っている' ; Text = "`$script:loopCycle = 7200`n`$script:loopCycle += 60" }
		@{ Case = '文法の誤りがある' ; Text = "`$script:loopCycle = 7200`nif (" }
	) { ConvertTo-LoopIntervalSetting -Text $Text | Should -BeExactly $Text }
}

Describe 'Update-LoopInterval' {
	BeforeEach {
		$script:loopIntervalMin = 60
		$script:smFile = Join-Path $TestDrive 'user_setting.ps1'
	}
	AfterEach { Remove-Variable -Name loopCycle, loopIntervalMin -Scope Script -ErrorAction SilentlyContinue }
	It '<Case>: <Expected>分になること' -ForEach @(
		@{ Case = '秒の設定だけがある' ; Lines = @('$script:loopCycle = 7200') ; Expected = 120 }
		@{ Case = 'コメントにだけ、分の設定がある' ; Lines = @('# $script:loopIntervalMin = 10', '$script:loopCycle = 7200') ; Expected = 120 }
		@{ Case = '両方あれば、分の設定を使う' ; Lines = @('$script:loopIntervalMin = 60', '$script:loopCycle = 7200') ; Expected = 60 }
		@{ Case = 'どちらもない' ; Lines = @('$script:timeoutSec = 7') ; Expected = 60 }
	) {
		Set-Content -LiteralPath $script:smFile -Value $Lines -Encoding UTF8
		. $script:smFile
		Update-LoopInterval -SettingFile $script:smFile, (Join-Path $TestDrive 'missing.ps1')
		$script:loopIntervalMin | Should -Be $Expected
	}
}

#----------------------------------------------------------------------
# 廃止した設定の行を削除する
#----------------------------------------------------------------------
Describe 'ConvertTo-CurrentUserSetting' {
	It '廃止したGUIの設定の4行だけを削除し、改行コードと、もう一度実行したときの内容を変えないこと' {
		$text = "`$script:imgDir = 1`r`n`$script:b64Dir = 2`r`n`t`$script:xamlDir = 3`r`n`$script:iconBase64 = 4`r`n`$script:logoBase64 = 5`r`n`$script:timeoutSec = 6`r`n"
		$expected = "`$script:imgDir = 1`r`n`$script:timeoutSec = 6`r`n"
		ConvertTo-CurrentUserSetting -Text $text | Should -BeExactly $expected
		ConvertTo-CurrentUserSetting -Text $expected | Should -BeExactly $expected
	}
	It 'lib・img・listのフォルダの設定は、移す前の場所が書かれた行だけを削除し、今の場所や、自分で決めた場所の行は残すこと' {
		$old = "`$script:libDir = Convert-Path (Join-Path `$scriptRoot '../lib')`n`$script:imgDir = Convert-Path (Join-Path `$scriptRoot '../img')`n`$script:listDir = Convert-Path (Join-Path `$scriptRoot '../list')`n`$script:wpfDir = Convert-Path (Join-Path `$scriptRoot '../resources')`n"
		$keep = "`$script:libDir = Convert-Path (Join-Path `$scriptRoot '../resources/lib')`n`$script:imgDir = '/my/img'`n`$script:listDir = Convert-Path (Join-Path `$scriptRoot '../list2')`n"
		ConvertTo-CurrentUserSetting -Text ($old + $keep) | Should -BeExactly $keep
	}
}

#----------------------------------------------------------------------
# 前の版のsystem_setting.ps1を、丸ごとコピーして作った設定ファイル
# * test/settings/<版>.txt は、公開した版のsystem_setting.ps1。設定の行やフォルダを廃止したときに、古い行が残った利用者が起動できなくなることに気付くために使う
#----------------------------------------------------------------------
Describe '前の版のsystem_setting.ps1を丸ごとコピーしたuser_setting.ps1' {
	BeforeAll {
		$script:osRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
		# いまの版にあるフォルダだけを持つ場所で、initialize.ps1を別のプロセスで動かし、設定を読み終えたところの結果を返す
		function script:Invoke-OsInitialize {
			Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$UserSetting)
			$root = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
			$system = [IO.File]::ReadAllText((Join-Path $script:osRoot 'conf/system_setting.ps1'))
			$folders = @([Regex]::Matches($system, '(?m)^\$script:\w+Dir\s*=.*''\.\./([\w/-]+)''').ForEach({ $_.Groups[1].Value }))
			foreach ($folder in @('conf', 'src/functions', 'resources/lang') + $folders) { New-Item -ItemType Directory -Path (Join-Path $root $folder) -Force | Out-Null }
			foreach ($file in 'VERSION', 'conf/system_setting.ps1', 'resources/lang/messages.json', 'src/functions/initialize.ps1', 'src/functions/common_error_functions.ps1', 'src/functions/setting_migration_functions.ps1') {
				Copy-Item -LiteralPath (Join-Path $script:osRoot $file) -Destination (Join-Path $root $file)
			}
			Copy-Item -Path (Join-Path $script:osRoot 'resources/img/TVerRec-*.png') -Destination (Join-Path $root 'resources/img')
			[IO.File]::WriteAllText((Join-Path $root 'conf/user_setting.ps1'), $UserSetting)
			# 設定の次に読み込むファイルを、結果を書き出して終わるものに替える
			[IO.File]::WriteAllText((Join-Path $root 'src/functions/common_functions.ps1'), @'
$settings = @{}
Get-Variable -Scope Script | Where-Object { ($_.Value -is [String]) -or ($_.Value -is [ValueType]) } | ForEach-Object { $settings[$_.Name] = [String]$_.Value }
@{ errors = @($Error.ForEach({ [String]$_ })) ; settings = $settings } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $script:confDir 'result.json') -Encoding UTF8
exit 0
'@)
			[IO.File]::WriteAllText((Join-Path $root 'start.ps1'), @'
$script:scriptRoot = Join-Path $PSScriptRoot 'src'
Set-Location $script:scriptRoot
$Error.Clear()
. (Join-Path $script:scriptRoot 'functions/initialize.ps1') 'webgui'
'@)
			$output = & ([System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) -NoProfile -NonInteractive -File (Join-Path $root 'start.ps1') 2>&1
			$resultPath = Join-Path $root 'conf/result.json'
			if (!(Test-Path -LiteralPath $resultPath)) { throw ("設定を読み込めず、起動できない`n{0}" -f ($output -join "`n")) }
			$result = Get-Content -LiteralPath $resultPath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
			# フォルダとファイルの場所だけを、置いた場所からの相対パスにして比べる(フォルダの名前は、テストのたびに変わる)
			$base = (Split-Path -Leaf $root)
			$paths = @{}
			foreach ($name in $result.settings.Keys) {
				$value = $result.settings[$name].Replace('\', '/')
				$index = $value.IndexOf($base, [StringComparison]::Ordinal)
				if (($index -ge 0) -and ($value -cmatch '\A(/|[A-Za-z]:/)')) { $paths[$name] = $value.Substring($index + $base.Length) }
			}
			return @{ Errors = @($result.errors) ; Paths = $paths ; Settings = $result.settings }
		}
		$script:osCurrent = Invoke-OsInitialize -UserSetting ''
	}

	It 'v<Version>: エラーなしで読み込み、フォルダとファイルの場所が、いまの版と同じになること' -ForEach @(
		(Get-ChildItem -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'settings') -File -Filter '*.txt').Where({ $_.BaseName -match '^\d' }).ForEach({ @{ Version = $_.BaseName ; File = $_.FullName } })
	) {
		$old = Invoke-OsInitialize -UserSetting ([IO.File]::ReadAllText($File))
		$hint = '廃止した設定の行は、起動時のConvertTo-CurrentUserSettingと、更新時のupdate_tverrec.ps1の両方で削除する'
		$old.Errors | Should -BeNullOrEmpty -Because $hint
		$script:osCurrent.Paths.Count | Should -BeGreaterThan 10
		foreach ($name in $script:osCurrent.Paths.Keys) { $old.Paths[$name] | Should -BeExactly $script:osCurrent.Paths[$name] -Because ('{0}が、古い場所のままになるため。{1}' -f $name, $hint) }
	}

	It 'Discussionsで案内した設定を、エラーなしで読み込み、書いた値のまま使うこと' {
		$text = [IO.File]::ReadAllText((Join-Path $script:osRoot 'test/settings/discussions.txt'))
		$result = Invoke-OsInitialize -UserSetting $text
		$result.Errors | Should -BeNullOrEmpty
		# 名前を変えたり廃止したりすると、案内した設定を書いた利用者では効かなくなる(廃止したものは、discussions.txtに「廃止した設定」と書く)
		$system = [IO.File]::ReadAllText((Join-Path $script:osRoot 'conf/system_setting.ps1'))
		foreach ($line in ($text -split '\r?\n').Where({ $_.StartsWith('$script:') -and !$_.Contains('廃止した設定') })) {
			$system.Contains(("`n{0} =" -f $line.Split(' ')[0])) | Should -BeTrue -Because ('{0}が、system_setting.ps1にないため' -f $line.Split(' ')[0])
		}
		$lines = [Regex]::Matches($text, "(?m)^\`$script:(\w+) = '?(.*?)'?\t#")
		$lines.Count | Should -BeGreaterThan 20
		foreach ($line in $lines) { $result.Settings[$line.Groups[1].Value] | Should -Be $line.Groups[2].Value.TrimStart('$') -Because $line.Value }
	}
}
