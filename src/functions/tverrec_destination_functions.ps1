###################################################################################
#
#		TVerRec固有関数スクリプト(キーワードごとの保存先)
#
###################################################################################
<#
	.SYNOPSIS
		キーワードごとの保存先の関数を定義します。

	.DESCRIPTION
		保存先は、設定($script:namedSaveDir)で名前を付けて登録し、キーワードの行の最後に「to:名前」と書いて選びます。
		番組は、これまでと同じようにダウンロード先に保存し、番組の移動で、選んだ保存先に移します。
		ダウンロードしたあとにキーワードを変えても移し先が変わらないように、選んだ保存先は、ダウンロードするときに記録します。

	.NOTES
		このファイルはtverrec_functions.ps1から読み込まれます。
		単体で読み込まず、tverrec_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#region キーワードごとの保存先
#----------------------------------------------------------------------
# 保存先の設定を読み取り
#----------------------------------------------------------------------
function ConvertFrom-NamedSaveDirSetting {
	<#
		.SYNOPSIS
			保存先の設定($script:namedSaveDir)を、名前とフォルダの組にします。

		.DESCRIPTION
			名前は、キーワードの行に「to:名前」と書くので、空白と「#」は使えません。
			フォルダは、実行する場所で意味が変わらないように、ドライブやルートから書いたものだけを使います。

		.PARAMETER Setting
			「アニメ=X:\アニメ;家族用=V:\家族用」の形の文字列を指定します。

		.OUTPUTS
			[PSCustomObject[]]
			Name(名前)とPath(フォルダ)を持つオブジェクト。使えない指定は、警告を表示して除きます。

		.EXAMPLE
			ConvertFrom-NamedSaveDirSetting -Setting $script:namedSaveDir
	#>
	[CmdletBinding()]
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$Setting)
	$names = [System.Collections.Generic.HashSet[String]]::new([StringComparer]::OrdinalIgnoreCase)
	foreach ($entry in $Setting.Split(';').Trim().Where({ $_ })) {
		$name, $path = ($entry -split '[=＝]', 2).ForEach({ $_.Trim() })
		$name = ([String]$name).Normalize([Text.NormalizationForm]::FormC)
		if (!$name -or ($name -match '[\s#]') -or !$path -or ![IO.Path]::IsPathFullyQualified($path) -or !$names.Add($name)) { Write-Warning ($script:msg.NamedSaveDirInvalid -f $entry) ; continue }
		# * 「X:\」や「/」の最後の区切り文字は、消すと別の場所になるため残す
		[PSCustomObject]@{ Name = $name ; Path = [IO.Path]::TrimEndingDirectorySeparator($path) }
	}
}

#----------------------------------------------------------------------
# 登録した保存先の取得
#----------------------------------------------------------------------
function Get-NamedSaveDir {
	<#
		.SYNOPSIS
			名前を付けて登録した保存先を返します。使えない指定は、何も表示せずに除きます。

		.OUTPUTS
			[PSCustomObject[]]
			Name(名前)とPath(フォルダ)を持つオブジェクト。登録がなければ空。
	#>
	[OutputType([PSCustomObject])]
	Param ()
	return @(ConvertFrom-NamedSaveDirSetting -Setting ([String](Get-Variable -Name namedSaveDir -Scope Script -ValueOnly -ErrorAction Ignore)) -WarningAction SilentlyContinue)
}

#----------------------------------------------------------------------
# 番組を移すことのあるフォルダの一覧
#----------------------------------------------------------------------
function Get-SaveDirPath {
	<#
		.SYNOPSIS
			番組移動先(saveBaseDir)と、キーワードごとの保存先(namedSaveDir)のフォルダを、重複を除いて返します。

		.OUTPUTS
			[String[]]
			フォルダのパス。設定がなければ空。
	#>
	[OutputType([String[]])]
	Param ()
	$paths = [System.Collections.Generic.List[String]]::new()
	# * 変数がないときの[String]への変換は、空文字ではなく$nullになるため、-fで文字列にする
	$saveDirs = ('{0}' -f (Get-Variable -Name saveBaseDir -Scope Script -ValueOnly -ErrorAction Ignore)).Split(';').Trim()
	foreach ($path in @($saveDirs) + @(@(Get-NamedSaveDir).ForEach({ $_.Path }))) {
		if ($path -and ($path.TrimEnd('\', '/') -inotin @($paths).ForEach({ $_.TrimEnd('\', '/') }))) { $paths.Add($path) }
	}
	return @($paths)
}

#----------------------------------------------------------------------
# 登録した保存先の確認
#----------------------------------------------------------------------
function Test-NamedSaveDirUsable {
	<#
		.SYNOPSIS
			登録した保存先のフォルダに、番組を移してよいかどうかを返します。

		.DESCRIPTION
			ダウンロード先そのものと、作業フォルダと重なるフォルダは使えません(移した番組を、移動や掃除の対象と間違えるため)。
			フォルダがあるかどうかは調べません。

		.PARAMETER Path
			保存先のフォルダを指定します。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	$comparison = if ($IsLinux) { [StringComparison]::Ordinal } else { [StringComparison]::OrdinalIgnoreCase }
	if ($script:downloadBaseDir -and [String]::Equals([IO.Path]::GetFullPath($Path).TrimEnd('\', '/'), [IO.Path]::GetFullPath($script:downloadBaseDir).TrimEnd('\', '/'), $comparison)) { return $false }
	if ($script:downloadWorkDir -and (Test-WorkDirOverlap -BaseDir $Path -WorkDir $script:downloadWorkDir)) { return $false }
	return $true
}

#----------------------------------------------------------------------
# フォルダの中にあるパスかどうか
#----------------------------------------------------------------------
function Test-PathInDirectory {
	<#
		.SYNOPSIS
			ファイルのパスが、指定したフォルダのどれかの中にあるかどうかを返します。

		.PARAMETER Path
			調べるファイルのパスを指定します。

		.PARAMETER Directory
			フォルダのパスを指定します。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][String[]]$Directory
	)
	$comparison = if ($IsLinux) { [StringComparison]::Ordinal } else { [StringComparison]::OrdinalIgnoreCase }
	# * macOSの共有フォルダでは、濁点などが分解形式(NFD)の名前になることがあるため、合成形式(NFC)にそろえて比べる
	$toKey = { Param ($Text) ([String]$Text).Replace('\', '/').TrimEnd('/').Normalize([Text.NormalizationForm]::FormC) + '/' }
	$target = & $toKey $Path
	foreach ($dir in $Directory) { if ($target.StartsWith((& $toKey $dir), $comparison)) { return $true } }
	return $false
}

#----------------------------------------------------------------------
# キーワードの細かさ
#----------------------------------------------------------------------
function Get-KeywordSpecificity {
	<#
		.SYNOPSIS
			キーワードの細かさを、数で返します。小さいほど細かい指定です。

		.DESCRIPTION
			同じ番組が2つ以上のキーワードに合うときに、どの保存先を使うかを決めるために使います。
			番組やエピソードを選んだ行を、ジャンルや放送局を選んだ行より優先します。

		.PARAMETER Keyword
			キーワード(「series/xxxx」など)を指定します。

		.OUTPUTS
			[Int]
			番組・エピソードは0、タレントは1、それ以外は2。
	#>
	[OutputType([Int])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Keyword)
	switch -Regex ($Keyword) {
		'^(?:lp/)?(?:series|episodes)/' { return 0 }
		'^talents/' { return 1 }
	}
	return 2
}

#----------------------------------------------------------------------
# 番組の保存先を記録
#----------------------------------------------------------------------
function Save-VideoDestination {
	<#
		.SYNOPSIS
			ダウンロードする番組の保存先の名前を、ファイル(db/save_destination.csv)に記録します。

		.DESCRIPTION
			番組を移動するときに使います。保存先を選んでいない番組は、前の記録が残っているときだけ、「いつもの場所」として記録し直します。
			記録できなくても、ダウンロードは続けます(その番組は、いつもの場所に保存されます)。

		.PARAMETER VideoInfo
			ダウンロードする番組の情報を指定します。destinationが、保存先の名前です。

		.OUTPUTS
			[Void]
			この関数は値を返しません。
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$VideoInfo)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (!(Get-Variable -Name destinationFilePath -Scope Script -ValueOnly -ErrorAction Ignore)) { return }
	$name = if ($VideoInfo.PSObject.Properties['destination']) { [String]$VideoInfo.destination } else { '' }
	if (!$name -and !(Test-Path -LiteralPath $script:destinationFilePath -PathType Leaf)) { return }
	try {
		$key = ConvertTo-VideoDestinationKey -Path $VideoInfo.fileRelPath
		$current = (Import-VideoDestination)[$key]
		if ($name -eq $(if ($current) { $current.destination } else { '' })) { return }
		Invoke-VideoDestinationLock -Action {
			[PSCustomObject]@{ videoPath = [String]$VideoInfo.fileRelPath ; destination = $name ; recordDate = Get-TimeStamp } | Add-CsvRecordWithRetry -Path $script:destinationFilePath
		}
	} catch { Write-Warning ($script:msg.NamedSaveDirRecordFailed) ; Write-Warning ('　{0}' -f $_.Exception.Message) }
}

#----------------------------------------------------------------------
# 保存先の記録の目印
#----------------------------------------------------------------------
function ConvertTo-VideoDestinationKey {
	<#
		.SYNOPSIS
			ダウンロード先からの相対パスを、保存先の記録を探すための形にそろえます。

		.PARAMETER Path
			ダウンロード先からの相対パスを指定します。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Path)
	return $Path.Replace('\', '/').TrimStart('/').Normalize([Text.NormalizationForm]::FormC).ToLowerInvariant()
}

#----------------------------------------------------------------------
# 保存先の記録のロック
#----------------------------------------------------------------------
function Invoke-VideoDestinationLock {
	<#
		.SYNOPSIS
			保存先の記録を、ほかの処理と同時に書き換えないようにして、処理を実行します。

		.PARAMETER Action
			実行する処理を指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][ScriptBlock]$Action)
	# * ロックファイルがないと、ロックできずに待ち続けてしまう
	if (!(Test-Path -LiteralPath $script:destinationLockFilePath -PathType Leaf)) { New-Item -ItemType File -Path $script:destinationLockFilePath -ErrorAction SilentlyContinue | Out-Null }
	Wait-FileLock $script:destinationLockFilePath
	try { & $Action | Out-Null }
	finally { Unlock-File $script:destinationLockFilePath | Out-Null }
}

#----------------------------------------------------------------------
# 保存先の記録を読み込み
#----------------------------------------------------------------------
function Import-VideoDestination {
	<#
		.SYNOPSIS
			記録した番組の保存先を読み込みます。

		.OUTPUTS
			[Hashtable]
			キーがConvertTo-VideoDestinationKeyの値、値が記録(videoPath、destination、recordDate)。同じ番組の記録が複数あれば、後のものを使います。
	#>
	[OutputType([Hashtable])]
	Param ()
	$records = @{}
	if (Test-Path -LiteralPath $script:destinationFilePath -PathType Leaf) {
		foreach ($record in (Import-Csv -LiteralPath $script:destinationFilePath -Encoding UTF8 -ErrorAction Stop)) {
			if ($record.videoPath) { $records[(ConvertTo-VideoDestinationKey -Path $record.videoPath)] = $record }
		}
	}
	return $records
}

#----------------------------------------------------------------------
# 終わった番組の記録を削除
#----------------------------------------------------------------------
function Remove-VideoDestination {
	<#
		.SYNOPSIS
			移し終わった番組と、ダウンロードできずに残った古い番組の、保存先の記録を消します。

		.PARAMETER Moved
			移し終わった番組の記録(Import-VideoDestinationの値)を指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '番組の移動の処理からのみ呼び出す')]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][Object[]]$Moved)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (!(Test-Path -LiteralPath $script:destinationFilePath -PathType Leaf)) { return }
	try {
		$expired = (Get-Date).AddDays(-7)
		Invoke-VideoDestinationLock -Action {
			$records = Import-VideoDestination
			$count = $records.Count
			foreach ($record in $Moved) {
				$key = ConvertTo-VideoDestinationKey -Path $record.videoPath
				# 移している間に、同じ番組のダウンロードがもう一度始まっていたら、新しい記録を残す
				if ($records.ContainsKey($key) -and ($records[$key].recordDate -eq $record.recordDate)) { $records.Remove($key) }
			}
			foreach ($key in @($records.Keys)) {
				# ダウンロードの途中の番組の記録を消さないように、ファイルがなくても、しばらくは残す
				$recordDate = [DateTime]::MinValue
				[DateTime]::TryParse([String]$records[$key].recordDate, [Ref]$recordDate) | Out-Null
				if (($recordDate -lt $expired) -and !(Test-Path -LiteralPath (Resolve-ExistingPath -Path (Join-Path $script:downloadBaseDir $records[$key].videoPath)))) { $records.Remove($key) }
			}
			if ($records.Count -eq $count) { return }
			if ($records.Count -eq 0) { Remove-Item -LiteralPath $script:destinationFilePath -Force -ErrorAction Stop ; return }
			$tempPath = '{0}.{1}.tmp' -f $script:destinationFilePath, [Guid]::NewGuid().ToString('N')
			try {
				$records.Values | Sort-Object -Property recordDate, videoPath | Export-Csv -LiteralPath $tempPath -Encoding UTF8 -ErrorAction Stop
				Move-Item -LiteralPath $tempPath -Destination $script:destinationFilePath -Force -ErrorAction Stop
			} finally { if (Test-Path -LiteralPath $tempPath) { Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue } }
		}
	} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
}

#----------------------------------------------------------------------
# 選んだ保存先への移動
#----------------------------------------------------------------------
function Move-VideoToNamedDir {
	<#
		.SYNOPSIS
			保存先を選んだキーワードでダウンロードした番組を、その保存先に移します。

		.DESCRIPTION
			ダウンロード先の中と同じフォルダの分け方で移します。番組のフォルダがなければ作ります。
			次の番組は移さずに残し、次の移動のときにもう一度試します。
			- 整合性検証が終わっていない番組(検証の前に移すと、ダウンロードに失敗したとみなして、もう一度ダウンロードするため)
			- 保存先のフォルダに接続できない番組
			登録から消した名前の番組は、いつもの場所の番組として扱います。

		.PARAMETER HeldPath
			移さずに残した番組のパスを追加する入れ物を指定します。いつもの移動先に移さないために使います。

		.OUTPUTS
			[String]
			画面に表示する、移した番組。
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.HashSet[String]]$HeldPath)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	try { $records = Import-VideoDestination }
	catch { Write-Warning ($script:msg.LoadFailed -f $script:destinationFilePath) ; return }
	if ($records.Count -eq 0) { return }
	$saveDirs = @(ConvertFrom-NamedSaveDirSetting -Setting ([String]$script:namedSaveDir))
	$unchecked = [System.Collections.Generic.HashSet[String]]::new([StringComparer]::Ordinal)
	if (!$script:disableValidation) {
		foreach ($hist in @(Get-LatestHistory)) { if ($hist -and ($hist.videoValidated -in '0', '2')) { $unchecked.Add((ConvertTo-VideoDestinationKey -Path ([String]$hist.videoPath))) | Out-Null } }
	}
	$moved = [System.Collections.Generic.List[Object]]::new()
	$warned = [System.Collections.Generic.HashSet[String]]::new([StringComparer]::OrdinalIgnoreCase)
	foreach ($key in @($records.Keys | Sort-Object)) {
		$record = $records[$key]
		if (!$record.destination) { continue }
		$sourcePath = Resolve-DownloadedVideoPath -RelativePath $record.videoPath
		if (!$sourcePath) { continue }
		$saveDir = $saveDirs.Where({ $_.Name -eq $record.destination }, 'First')
		if ($saveDir.Count -eq 0) {
			if ($warned.Add($record.destination)) { Write-Warning ($script:msg.NamedSaveDirUnknown -f $record.destination) }
			continue
		}
		$basePath = $saveDir[0].Path
		if ($unchecked.Contains($key)) { $HeldPath.Add($sourcePath) | Out-Null ; Write-Output ($script:msg.NamedSaveDirUnchecked -f (Split-Path -Leaf $sourcePath)) ; continue }
		if (!(Test-NamedSaveDirUsable -Path $basePath) -or !(Test-Path -LiteralPath $basePath -PathType Container)) {
			$HeldPath.Add($sourcePath) | Out-Null
			if ($warned.Add($record.destination)) { Write-Warning ($script:msg.NamedSaveDirNotAccessible -f $record.destination, $basePath) }
			continue
		}
		try {
			$destinationDir = $basePath
			# * 共有フォルダで濁点の形式が違う同じ名前のフォルダを作らないように、1つずつ、実在する名前を探しながらたどる
			foreach ($part in ([String](Split-Path -Parent $record.videoPath)).Split([Char[]]'\/', [StringSplitOptions]::RemoveEmptyEntries)) { $destinationDir = Resolve-ExistingPath -Path (Join-Path $destinationDir $part) }
			if (!(Test-Path -LiteralPath $destinationDir -PathType Container)) { [IO.Directory]::CreateDirectory($destinationDir) | Out-Null }
			Write-Output ('　{0} -> {1}' -f $sourcePath, $destinationDir)
			$result = Move-VideoFileToDestination -Path $sourcePath -DestinationDir $destinationDir -ConflictAction $script:moveConflictAction -DeleteSubtitleLess:([Boolean]$script:deleteSubtitleLessOnMove)
			Show-MoveResult -Result $result -Name (Split-Path -Leaf $sourcePath)
			if ($result.Result -in 'Skipped', 'SubtitleKept') { $HeldPath.Add($sourcePath) | Out-Null } else { $moved.Add($record) }
		} catch { $HeldPath.Add($sourcePath) | Out-Null ; Write-Warning ($script:msg.MoveFileFailed -f $sourcePath) ; Write-Warning ('　{0}' -f $_.Exception.Message) }
	}
	Remove-VideoDestination -Moved $moved.ToArray()
}

#----------------------------------------------------------------------
# ダウンロードした番組のパス
#----------------------------------------------------------------------
function Resolve-DownloadedVideoPath {
	<#
		.SYNOPSIS
			ダウンロード先からの相対パスを、実在する番組のパスにします。

		.PARAMETER RelativePath
			ダウンロード先からの相対パスを指定します。

		.OUTPUTS
			[String]
			番組のパス。番組がないとき、退避した番組、ダウンロード先の外を指すときは空文字。
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][String]$RelativePath)
	$path = $script:downloadBaseDir
	foreach ($part in $RelativePath.Split([Char[]]'\/', [StringSplitOptions]::RemoveEmptyEntries)) {
		if ($part -eq '..') { return '' }
		$path = Resolve-ExistingPath -Path (Join-Path $path $part)
	}
	if (!(Test-Path -LiteralPath $path -PathType Leaf) -or (Test-TrashPath -Path $path)) { return '' }
	return (Get-Item -LiteralPath $path -Force).FullName
}

#----------------------------------------------------------------------
# 番組の移動の結果を表示
#----------------------------------------------------------------------
function Show-MoveResult {
	<#
		.SYNOPSIS
			移さなかった番組や、名前を変えた番組を、画面に表示します。

		.PARAMETER Result
			Move-VideoFileToDestinationの戻り値を指定します。

		.PARAMETER Name
			番組のファイル名を指定します。

		.OUTPUTS
			[String]
			画面に表示する文。そのまま移したときは、何も返しません。
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][PSCustomObject]$Result,
		[Parameter(Mandatory = $true)][String]$Name
	)
	switch ($Result.Result) {
		'Skipped' { Write-Warning ($script:msg.MoveFileSkipped -f $Name) }
		'SubtitleKept' { Write-Warning ($script:msg.MoveFileSubtitleKept -f $Name) }
		'SubtitleDiscarded' { Write-Output ($script:msg.MoveFileSubtitleDiscarded -f $Name) }
		'Renamed' { Write-Output ($script:msg.MoveFileRenamed -f $Name, (Split-Path -Leaf $Result.Destination)) }
	}
}
#endregion キーワードごとの保存先
