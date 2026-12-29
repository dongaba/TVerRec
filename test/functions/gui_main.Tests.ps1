Import-Module Pester -MinimumVersion 6.0

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$targetFile = Join-Path $script:repoRoot 'src/gui/gui_main.ps1'
	Write-Host ('　テスト対象: {0}' -f $targetFile)
	# gui_main.ps1は読み込むとGUI(WPF)を起動するスクリプトのため、dot-sourceせず、関数の定義だけを取り出して使う
	$tokens = $null ; $parseErrors = $null
	$ast = [System.Management.Automation.Language.Parser]::ParseFile($targetFile, [ref]$tokens, [ref]$parseErrors)
	$funcAst = $ast.Find({ param ($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq 'Stop-JobChildProcess' }, $true)
	if (-not $funcAst) { throw 'Stop-JobChildProcess の定義が見つかりません' }
	. ([ScriptBlock]::Create($funcAst.Extent.Text))
	Write-Host ('　テスト対象の関数を読み込みました')
}

#----------------------------------------------------------------------
# ジョブが起動した子プロセスの強制終了
#----------------------------------------------------------------------
Describe 'Stop-JobChildProcess' {
	BeforeAll {
		$script:jcSaved = @{}
		foreach ($n in 'ytdlPath', 'ffmpegPath', 'ffprobePath') {
			$script:jcSaved[$n] = if (Test-Path "Variable:Script:$n") { (Get-Variable -Name $n -Scope Script).Value } else { '__unset__' }
		}
		# プロセスの代わりのオブジェクト(終了させられたプロセスの名前と、Killの引数を記録する)
		function script:New-TestProcess {
			Param ([String]$Name, $ParentId)
			$parent = if ($null -ne $ParentId) { [PSCustomObject]@{ Id = $ParentId } } else { $null }
			$process = [PSCustomObject]@{ Name = $Name ; Parent = $parent }
			$process | Add-Member -MemberType ScriptMethod -Name Kill -Value { Param ($entireProcessTree) $script:jcKilled.Add(('{0}:{1}' -f $this.Name, $entireProcessTree)) }
			return $process
		}
	}
	AfterAll {
		foreach ($n in $script:jcSaved.Keys) {
			if ($script:jcSaved[$n] -eq '__unset__') { Remove-Variable -Name $n -Scope Script -ErrorAction SilentlyContinue }
			else { Set-Variable -Name $n -Scope Script -Value $script:jcSaved[$n] }
		}
	}
	BeforeEach {
		$script:ytdlPath = Join-Path $TestDrive 'bin/yt-dlp.exe'
		$script:ffmpegPath = Join-Path $TestDrive 'bin/ffmpeg.exe'
		$script:ffprobePath = Join-Path $TestDrive 'bin/ffprobe.exe'
		$script:jcKilled = [System.Collections.Generic.List[String]]::new()
	}
	It 'GUIのプロセスから起動されたプロセスだけを、プロセスツリーごと終了すること' {
		Set-StrictMode -Version Latest
		Mock Get-Process { @((New-TestProcess 'yt-dlp' $PID), (New-TestProcess 'ffmpeg' ($PID + 1)), (New-TestProcess 'pwsh' $PID)) }
		Stop-JobChildProcess
		$script:jcKilled | Should -Be @('yt-dlp:True', 'pwsh:True')
	}
	It '親プロセスを取得できないプロセスがあっても、例外にならず、GUIのプロセスから起動されたプロセスを終了すること' {
		# * gui_main.ps1と同じStrictModeで確認する(親プロセスがすでに終了しているプロセスは、Parentが$nullになる)
		Set-StrictMode -Version Latest
		Mock Get-Process { @((New-TestProcess 'pwsh' $null), (New-TestProcess 'yt-dlp' $PID)) }
		{ Stop-JobChildProcess } | Should -Not -Throw
		$script:jcKilled | Should -Be @('yt-dlp:True')
	}
	It 'youtube-dl・ffmpeg・ffprobe・pwshだけを対象にすること' {
		Set-StrictMode -Version Latest
		Mock Get-Process { @() }
		Stop-JobChildProcess
		Should -Invoke Get-Process -Times 1 -Exactly -ParameterFilter { ($Name -join ',') -eq 'yt-dlp,ffmpeg,ffprobe,pwsh' }
	}
}
