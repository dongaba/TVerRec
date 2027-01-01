Import-Module Pester -MinimumVersion 6.0

# * 日本のIPアドレスの一覧を作り直すスクリプト(.github/scripts/update_jp_ip_list.ps1)を確認する
#   APNICとip-api.comには接続せず、決めた応答を返す

BeforeAll {
	Write-Host ('テストスクリプト: {0}' -f $PSCommandPath)
	$script:repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
	$target = Join-Path $script:repoRoot '.github/scripts/update_jp_ip_list.ps1'
	Write-Host ('　テスト対象: {0}' -f $target)
	$savedPreference = $ErrorActionPreference
	. $target
	$ErrorActionPreference = $savedPreference

	# 「開始のIPアドレス、個数」の組から、APNICのファイルの行を作る
	function script:New-ApnicLine {
		Param ([Object[]]$Record, [Int]$Total = -1)
		$lines = @($Record.ForEach({ 'apnic|{0}|ipv4|{1}|{2}|20110412|allocated' -f $_[0], $_[1], $_[2] }))
		if ($Total -lt 0) { $Total = $lines.Count }
		return @('2|apnic|20270101|9|19830613|20261231|+1000', "apnic|*|ipv4|*|$Total|summary", 'apnic|JP|asn|173|1|20020801|allocated') + $lines + @('')
	}
}

Describe 'IPアドレスと範囲の計算' {
	It '<address> を数値に変え、元に戻せること' -ForEach @(
		@{ address = '0.0.0.0' ; number = 0 }
		@{ address = '1.0.16.0' ; number = 16781312 }
		@{ address = '223.255.255.255' ; number = 3758096383 }
	) {
		ConvertTo-IPNumber $address | Should -Be $number
		ConvertFrom-IPNumber $number | Should -Be $address
	}

	It '隣り合う範囲と重なる範囲をつなげ、離れた範囲は分けたまま、小さい順に並べること' {
		$merged = @(Merge-IPRange -Range @(@(30, 39), @(10, 19), @(20, 25), @(32, 50), @(60, 69)).ForEach({ [PSCustomObject]@{ Start = [Int64]$_[0] ; End = [Int64]$_[1] } }))
		@($merged.ForEach({ '{0}-{1}' -f $_.Start, $_.End })) | Should -Be @('10-25', '30-50', '60-69')
	}

	It '範囲を /18 の境目で区切り、合わせると元の範囲に戻ること' {
		$range = [PSCustomObject]@{ Start = ConvertTo-IPNumber '1.0.32.0' ; End = ConvertTo-IPNumber '1.0.191.255' }
		$blocks = @(Split-IPRange -Range $range)
		@($blocks.ForEach({ ConvertFrom-IPNumber $_.Start })) | Should -Be @('1.0.32.0', '1.0.64.0', '1.0.128.0')
		$merged = @(Merge-IPRange -Range $blocks)
		$merged.Count | Should -Be 1
		$merged[0].End | Should -Be $range.End
	}
}

Describe 'APNICのデータの読み取り' {
	It '日本のIPv4アドレスのうち、/20 以上の割り当てだけを取り出すこと' {
		$ranges = @(ConvertFrom-ApnicDelegation -Line (New-ApnicLine @(@('JP', '1.0.16.0', 4096), @('CN', '1.0.32.0', 8192), @('JP', '1.0.8.0', 2048), @('JP', '1.0.64.0', 16384))))
		@($ranges.ForEach({ '{0}-{1}' -f (ConvertFrom-IPNumber $_.Start), (ConvertFrom-IPNumber $_.End) })) | Should -Be @('1.0.16.0-1.0.31.255', '1.0.64.0-1.0.127.255')
	}

	It '途中で切れたデータは、エラーにすること' {
		{ ConvertFrom-ApnicDelegation -Line (New-ApnicLine @(, @('JP', '1.0.16.0', 4096)) -Total 2) } | Should -Throw '*件数が合いません*'
	}
}

Describe 'ip-api.comへの問い合わせ' {
	BeforeEach {
		$script:sent = [System.Collections.Generic.List[int]]::new()
		$script:remaining = '5'
		Mock Start-Sleep {}
		Mock Invoke-WebRequest {
			$addresses = @(ConvertFrom-Json -InputObject $Body)
			$script:sent.Add($addresses.Count)
			$content = ConvertTo-Json -InputObject @($addresses.ForEach({ @{ status = 'success' ; countryCode = 'JP' ; query = $_ } })) -Compress
			[PSCustomObject]@{ Content = $content ; Headers = @{ 'X-Rl' = @($script:remaining) ; 'X-Ttl' = @('42') } }
		}
	}

	It '100件ずつに分けて問い合わせること' {
		(Get-IPCountry -Address @((1..250).ForEach({ "1.0.0.$_" }))).Count | Should -Be 250
		$script:sent | Should -Be @(100, 100, 50)
		Should -Invoke Start-Sleep -Times 0 -Exactly
	}

	It '残りの回数が0になったら、応答に書かれた秒数だけ待つこと' {
		$script:remaining = '0'
		Get-IPCountry -Address @('1.0.0.1') | Out-Null
		Should -Invoke Start-Sleep -ParameterFilter { $Seconds -eq 43 } -Times 1 -Exactly
	}

	It '失敗が続いたら、待ってやり直し、4回目でエラーにすること' {
		Mock Invoke-WebRequest { throw '429' }
		{ Get-IPCountry -Address @('1.0.0.1') } | Should -Throw '*国を調べられません*'
		Should -Invoke Invoke-WebRequest -Times 4 -Exactly
		Should -Invoke Start-Sleep -Times 3 -Exactly
	}
}

Describe '一覧の作り直し' {
	BeforeEach {
		$script:listPath = Join-Path $TestDrive 'jp.csv'
		$script:summaryPath = Join-Path $TestDrive 'summary.md'
		[System.IO.File]::WriteAllText($script:listPath, "start,end`n1.0.0.0,1.0.255.255`n")
		# 日本以外と答えるIPアドレス(ほかは日本)と、国がわからないIPアドレス
		$script:foreign = @()
		$script:unknown = @()
		# 64個の区切り(1.0.0.0～1.15.255.255)
		$script:apnic = New-ApnicLine @(, @('JP', '1.0.0.0', 1048576))
		Mock Invoke-WebRequest { [PSCustomObject]@{ Content = ($script:apnic -join "`n") } }
		Mock Get-IPCountry {
			$result = @{}
			foreach ($item in $Address) { $result[$item] = if ($item -cin $script:unknown) { '' } elseif ($item -cin $script:foreign) { 'US' } else { 'JP' } }
			$result
		}
	}

	It '3か所とも日本以外の区切りだけを外し、今と同じ形式で書き出すこと' {
		# 1.0.64.0～は3か所とも、1.0.128.0～は2か所だけが日本以外
		$script:foreign = @('1.0.80.0', '1.0.96.0', '1.0.112.0', '1.0.144.0', '1.0.160.0')
		Update-JpIPList -ListPath $script:listPath -SummaryPath $script:summaryPath
		[System.IO.File]::ReadAllText($script:listPath) | Should -BeExactly "start,end`n1.0.0.0,1.0.63.255`n1.0.128.0,1.15.255.255`n"
		[System.IO.File]::ReadAllText($script:summaryPath) | Should -Match '外した区切り: 1個'
	}

	It '国がわからない区切りは、残すこと' {
		$script:unknown = @('1.0.96.0')
		Update-JpIPList -ListPath $script:listPath
		[System.IO.File]::ReadAllText($script:listPath) | Should -BeExactly "start,end`n1.0.0.0,1.15.255.255`n"
	}

	It '国がわからない区切りが多すぎるときは、一覧を変えずにエラーにすること' {
		$before = [System.IO.File]::ReadAllText($script:listPath)
		$script:unknown = @((0..3).ForEach({ '1.0.{0}.0' -f ($_ * 64 + 32) }))
		{ Update-JpIPList -ListPath $script:listPath } | Should -Throw '*国がわからない区切りが多すぎます*'
		[System.IO.File]::ReadAllText($script:listPath) | Should -BeExactly $before
	}

	It 'アドレスの数が5%より大きく減るときは、変更の内容を書き出し、一覧を変えずにエラーにすること' {
		[System.IO.File]::WriteAllText($script:listPath, "start,end`n1.0.0.0,1.16.255.255`n")
		{ Update-JpIPList -ListPath $script:listPath -SummaryPath $script:summaryPath } | Should -Throw '*より大きく減る*'
		[System.IO.File]::ReadAllText($script:listPath) | Should -BeExactly "start,end`n1.0.0.0,1.16.255.255`n"
		$script:summaryPath | Should -Exist
	}
}
