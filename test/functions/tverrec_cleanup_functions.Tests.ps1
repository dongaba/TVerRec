Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	. (Join-Path $PSScriptRoot 'tverrec_functions.TestSetup.ps1')
}

AfterAll {
	if ($script:cleanupUserSetting) { Remove-Item -LiteralPath $script:userSettingPath -ErrorAction SilentlyContinue }
}

#----------------------------------------------------------------------
# リネームに失敗したファイルの削除(#297)
# * ファイルの検索にcmd(Windows)またはfind(それ以外)を使うため、Linux/macOSでのみ検証する
#----------------------------------------------------------------------
Describe 'Remove-UnRenamedTempFile(#297)' {
	BeforeAll {
		$script:unrenSaved = @{}
		foreach ($n in 'deleteUnrenamedFile', 'downloadBaseDir') {
			$script:unrenSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
	}
	AfterAll {
		foreach ($n in $script:unrenSaved.Keys) {
			if ('__unset__' -eq $script:unrenSaved[$n]) { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:unrenSaved[$n] }
		}
	}
	BeforeEach {
		$script:unrenDir = Join-Path $TestDrive ('unren{0}' -f [Guid]::NewGuid().ToString('N'))
		# * Windowsでは、dirの出力が文字コードに依存するため、サブフォルダ名は英数字にする
		$script:unrenSub = Join-Path $script:unrenDir $(if ($IsWindows) { 'drama' } else { 'ドラマ' })
		New-Item -ItemType Directory -Path $script:unrenSub -Force | Out-Null
		$script:downloadBaseDir = $script:unrenDir
		$script:unrenTargets = @((Join-Path $script:unrenSub 'epa1b2c3d4.mp4'), (Join-Path $script:unrenDir 'epz9y8x7w6.ts'), (Join-Path $script:unrenSub 'epa1b2c3d4e.mp4'))	# IDは10文字と11文字がある
		$script:unrenKeeps = @((Join-Path $script:unrenSub '番組 第1話.mp4'), (Join-Path $script:unrenDir 'episode.mp4'), (Join-Path $script:unrenSub 'epshort.mp4'), (Join-Path $script:unrenSub 'epa1b2c3d4e5.mp4'), (Join-Path $script:unrenSub 'episode001.mp4'), (Join-Path $script:unrenSub 'episode0001.mp4'))
		foreach ($f in ($script:unrenTargets + $script:unrenKeeps)) { Set-Content -LiteralPath $f -Value 'x' -NoNewline }
	}

	It '削除する設定(既定)では、エピソードIDのままのファイルを削除し、通常のファイルは残す' {
		$script:deleteUnrenamedFile = $true
		$out = @(Remove-UnRenamedTempFile 3>&1)
		foreach ($f in $script:unrenTargets) { Test-Path -LiteralPath $f | Should -BeFalse }
		foreach ($f in $script:unrenKeeps) { Test-Path -LiteralPath $f | Should -BeTrue }
		$out | Should -Contain $script:msg.DeleteFilesFailedToRename
	}
	It '削除しない設定では、ファイルを削除せず、残したファイルごとに警告を出す' {
		$script:deleteUnrenamedFile = $false
		$out = @(Remove-UnRenamedTempFile 3>&1)
		foreach ($f in ($script:unrenTargets + $script:unrenKeeps)) { Test-Path -LiteralPath $f | Should -BeTrue }
		$warnings = @($out.Where({ $_ -is [Management.Automation.WarningRecord] }))
		$warnings.Count | Should -Be 3
		foreach ($f in $script:unrenTargets) { ($warnings.Message -join "`n") | Should -Match ([regex]::Escape((Split-Path -Leaf $f))) }
	}
	It '削除しない設定では、「削除しています」というメッセージを出さない' {
		$script:deleteUnrenamedFile = $false
		$out = @(Remove-UnRenamedTempFile 3>&1)
		$out | Should -Not -Contain $script:msg.DeleteFilesFailedToRename
	}
	It '削除しない設定で対象のファイルがなければ、何も警告しない' {
		$script:deleteUnrenamedFile = $false
		foreach ($f in $script:unrenTargets) { Remove-Item -LiteralPath $f -Force }
		@(Remove-UnRenamedTempFile 3>&1).Where({ $_ -is [Management.Automation.WarningRecord] }).Count | Should -Be 0
	}
	It '-WhatIfでは、削除する設定でも削除しない' {
		$script:deleteUnrenamedFile = $true
		Remove-UnRenamedTempFile -WhatIf | Out-Null
		foreach ($f in $script:unrenTargets) { Test-Path -LiteralPath $f | Should -BeTrue }
	}
}

#----------------------------------------------------------------------
# 移動に失敗したファイルの削除(作業フォルダ)
#----------------------------------------------------------------------
Describe 'Remove-UnMovedTempFile' {
	BeforeAll {
		$script:unmSaved = if (Test-Path Variable:Script:downloadWorkDir) { $script:downloadWorkDir } else { '__unset__' }
	}
	AfterAll {
		if ('__unset__' -eq $script:unmSaved) { Remove-Variable -Name downloadWorkDir -Scope Script -ErrorAction SilentlyContinue }
		else { $script:downloadWorkDir = $script:unmSaved }
	}
	BeforeEach {
		Mock Write-Information {}
		$script:downloadWorkDir = Join-Path $TestDrive ('unm{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path (Join-Path $script:downloadWorkDir 'sub') -Force | Out-Null
		$script:unmTargets = @('epa1b2c3d4.mp4', 'epa1b2c3d4.ts', 'epa1b2c3d4.f137.mp4', 'epz9y8x7w6.temp.ts', 'epa1b2c3d4e.mp4', 'epa1b2c3d4e.f137.mp4')	# IDは10文字と11文字がある
		$script:unmKeeps = @('番組 第1話.mp4', 'episode.mp4', 'epshort.mp4', 'epa1b2c3d4.mp4.part', 'epa1b2c3d4.jpg', 'epa1b2c3d4.mkv', 'epa1b2c3d4e5.mp4', 'episode001.mp4', 'episode0001.mp4')
		foreach ($f in ($script:unmTargets + $script:unmKeeps)) { Set-Content -LiteralPath (Join-Path $script:downloadWorkDir $f) -Value 'x' -NoNewline }
		Set-Content -LiteralPath (Join-Path $script:downloadWorkDir 'sub/epa1b2c3d4.mp4') -Value 'x' -NoNewline	# サブフォルダは対象外
	}
	It 'エピソードIDのままの.mp4/.tsだけを削除し、それ以外のファイルは残すこと' {
		Remove-UnMovedTempFile
		foreach ($f in $script:unmTargets) { Test-Path -LiteralPath (Join-Path $script:downloadWorkDir $f) | Should -BeFalse -Because $f }
		foreach ($f in $script:unmKeeps) { Test-Path -LiteralPath (Join-Path $script:downloadWorkDir $f) | Should -BeTrue -Because $f }
		Should -Invoke Write-Information -Times 6 -Exactly
	}
	It 'サブフォルダの中のファイルは削除しないこと' {
		Remove-UnMovedTempFile
		Test-Path -LiteralPath (Join-Path $script:downloadWorkDir 'sub/epa1b2c3d4.mp4') | Should -BeTrue
	}
	It '-WhatIfでは削除しないこと' {
		Remove-UnMovedTempFile -WhatIf
		foreach ($f in $script:unmTargets) { Test-Path -LiteralPath (Join-Path $script:downloadWorkDir $f) | Should -BeTrue -Because $f }
	}
	It '対象のファイルがなければ、例外にならず何もしないこと' {
		foreach ($f in $script:unmTargets) { Remove-Item -LiteralPath (Join-Path $script:downloadWorkDir $f) }
		{ Remove-UnMovedTempFile } | Should -Not -Throw
		Should -Invoke Write-Information -Times 0 -Exactly
	}
	It '作業フォルダが空でも、例外にならないこと' {
		Get-ChildItem -LiteralPath $script:downloadWorkDir -Recurse -File | Remove-Item
		{ Remove-UnMovedTempFile } | Should -Not -Throw
	}
}

Describe 'Remove-UnMovedTempFile(削除失敗)' {
	BeforeAll {
		$script:unfSaved = if (Test-Path Variable:Script:downloadWorkDir) { $script:downloadWorkDir } else { '__unset__' }
	}
	AfterAll {
		if ('__unset__' -eq $script:unfSaved) { Remove-Variable -Name downloadWorkDir -Scope Script -ErrorAction SilentlyContinue }
		else { $script:downloadWorkDir = $script:unfSaved }
	}
	It '削除に失敗しても例外にせず、ファイルごとに警告を出すこと' {
		$script:downloadWorkDir = Join-Path $TestDrive ('unf{0}' -f [Guid]::NewGuid().ToString('N'))
		New-Item -ItemType Directory -Path $script:downloadWorkDir -Force | Out-Null
		foreach ($f in @('epa1b2c3d4.mp4', 'epz9y8x7w6.ts')) { Set-Content -LiteralPath (Join-Path $script:downloadWorkDir $f) -Value 'x' -NoNewline }
		Mock Write-Information {}
		Mock Write-Warning {}
		# * -ErrorAction Stopがないと非終了エラーはcatchに届かず、警告が出ない
		Mock Remove-Item { Write-Error 'locked' }
		{ Remove-UnMovedTempFile } | Should -Not -Throw
		Should -Invoke Write-Warning -Times 2 -Exactly -ParameterFilter { $Message -like ('*' + $script:msg.FileCannotBeDeleted) }
	}
}

#----------------------------------------------------------------------
# フォルダをまとめて削除
#----------------------------------------------------------------------
Describe 'Remove-DirectoryWithProgress / Remove-EmptyDownloadDirectory' {
	BeforeEach {
		$script:savedDownloadBaseDir = $script:downloadBaseDir
		$script:savedEnableMultithread = $script:enableMultithread
		$script:savedMultithreadNum = $script:multithreadNum
		$script:multithreadNum = 2
		$script:downloadBaseDir = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N'))
		foreach ($dir in 'empty1', 'empty2', 'hidden', 'video') { New-Item -ItemType Directory -Path (Join-Path $script:downloadBaseDir $dir) -Force | Out-Null }
		Set-Content -LiteralPath (Join-Path $script:downloadBaseDir 'video/a.mp4') -Value 'video'
		Set-Content -LiteralPath (Join-Path $script:downloadBaseDir 'hidden/.DS_Store') -Value 'hidden'
		if ($IsWindows) { (Get-Item -LiteralPath (Join-Path $script:downloadBaseDir 'hidden/.DS_Store')).Attributes = 'Hidden' }
		Mock Update-ProgressToast {}
	}
	AfterEach {
		$script:downloadBaseDir = $script:savedDownloadBaseDir
		$script:enableMultithread = $script:savedEnableMultithread
		$script:multithreadNum = $script:savedMultithreadNum
	}
	It '空のフォルダと、隠しファイルしかないフォルダだけを削除すること(並列処理: <_>)' -ForEach @($true, $false) {
		$script:enableMultithread = $_
		$output = @(Remove-EmptyDownloadDirectory -ToastGroup 'Move')
		@(Get-ChildItem -LiteralPath $script:downloadBaseDir -Force).Name | Should -Be @('video')
		$output.Count | Should -Be 3
		$output | Should -Contain ('　1/3 - {0}' -f (Join-Path $script:downloadBaseDir 'empty1'))
	}
	It '順番に削除するときは、指定したグループのトースト通知を更新し、1件目は残り時間を表示しないこと' {
		$script:enableMultithread = $false
		Remove-EmptyDownloadDirectory -ToastGroup 'Move' | Out-Null
		Should -Invoke Update-ProgressToast -Times 3 -Exactly -ParameterFilter { $Group -eq 'Move' }
		Should -Invoke Update-ProgressToast -Times 1 -Exactly -ParameterFilter { ($LeftText -eq '1/3') -and ($RightText -eq '') -and ($Rate -eq 0) }
		Should -Invoke Update-ProgressToast -Times 1 -Exactly -ParameterFilter { ($LeftText -eq '3/3') -and ($RightText -ne '') -and ($Rate -eq 1) }
	}
	It '削除できないフォルダは警告を出し、残りの削除を続けること(並列処理: <_>)' -ForEach @($true, $false) {
		$script:enableMultithread = $_
		$missing = [System.IO.DirectoryInfo]::new((Join-Path $script:downloadBaseDir 'missing'))
		$output = @(Remove-DirectoryWithProgress -Directory $missing, (Get-Item -LiteralPath (Join-Path $script:downloadBaseDir 'video')) -FailureMessage 'NG {0}' -ToastGroup 'Delete' -NameOnly 3>&1)
		@($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }).Message | Should -Be @('NG {0}' -f $missing.FullName)
		$output | Should -Contain '　2/2 - video'
		Test-Path -LiteralPath (Join-Path $script:downloadBaseDir 'video') | Should -BeFalse
	}
	It '削除するフォルダがないときは、何も表示しないこと' {
		$script:downloadBaseDir = Join-Path $script:downloadBaseDir 'video'
		Remove-EmptyDownloadDirectory -ToastGroup 'Delete' | Should -BeNullOrEmpty
		Should -Not -Invoke Update-ProgressToast
	}
}
