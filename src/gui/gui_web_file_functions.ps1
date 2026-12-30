###################################################################################
#
#		GUI(ブラウザー版)関数スクリプト(ファイルとフォルダ)
#
###################################################################################
<#
	.SYNOPSIS
		ブラウザーで表示するGUI(gui_web.ps1)の、リストや設定のファイルを画面で編集し、フォルダを開くための関数を定義します。

	.DESCRIPTION
		キーワード・ダウンロード対象外・ダウンロードリスト・履歴などのファイルの読み書きと、
		フォルダを開く処理、フォルダを選ぶ画面の一覧を扱います。

	.NOTES
		このファイルは、gui_web_functions.ps1から読み込まれます。読み込んだだけでは、何も実行しません。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#----------------------------------------------------------------------
# 画面で開けるファイル
#----------------------------------------------------------------------
function Get-WebFileDefinition {
	<#
		.SYNOPSIS
			ボタンの名前から、画面で開くファイルのパス、見本のファイルのパス、種類、編集できるかどうかを返します。

		.PARAMETER Name
			ボタンの名前(btnKeywordOpen、btnIgnoreOpen、btnListOpen、btnHistoryOpen、btnUserSettingOpen)。

		.OUTPUTS
			[Hashtable]
			Path、Sample、Kind、Editable、Lock。知らない名前なら$null。
			Kindは、text(文字のファイル。無ければ見本から作れる)、table(CSV。画面では表で開く)、script(PowerShellの設定ファイル)。
			Lockは、書き換えるときに取るロックのファイル(ほかの処理と同じものを使う)。ロックが要らなければ空文字。
	#>
	[OutputType([Hashtable])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Name)
	switch -CaseSensitive ($Name) {
		'btnKeywordOpen' { return @{ Path = $script:keywordFilePath ; Sample = $script:keywordFileSamplePath ; Kind = 'text' ; Editable = $true ; Lock = '' } }
		'btnIgnoreOpen' { return @{ Path = $script:ignoreFilePath ; Sample = $script:ignoreFileSamplePath ; Kind = 'text' ; Editable = $true ; Lock = '' } }
		'btnListOpen' { return @{ Path = $script:listFilePath ; Sample = '' ; Kind = 'table' ; Editable = $true ; Lock = $script:listLockFilePath } }
		# ダウンロード履歴は、ほかのPCの処理も書き足すので、画面では見るだけにする
		'btnHistoryOpen' { return @{ Path = $script:histFilePath ; Sample = '' ; Kind = 'table' ; Editable = $false ; Lock = '' } }
		'btnUserSettingOpen' { return @{ Path = $script:webUserSettingFile ; Sample = '' ; Kind = 'script' ; Editable = $true ; Lock = '' } }
	}
	return $null
}

function Get-WebFileStamp {
	<#
		.SYNOPSIS
			ファイルが、画面で開いたあとに書き換えられていないかを確かめるための目印(更新日時と大きさ)を返します。

		.DESCRIPTION
			共有フォルダでは更新日時が粗いことがあるので、大きさも合わせて見ます(処理が行を書き足すと、大きさが必ず変わります)。

		.OUTPUTS
			[String]
			ファイルがあれば「更新日時-大きさ」、なければ空文字。
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
	$item = Get-Item -LiteralPath $Path -Force
	return ('{0}-{1}' -f $item.LastWriteTimeUtc.Ticks, $item.Length)
}

function Read-WebFileText {
	<#
		.SYNOPSIS
			ファイルの文字を、ほかの処理が書き足している最中でも読めるように開いて返します(UTF-8。先頭のBOMは除く)。

		.DESCRIPTION
			ほかの処理がファイルを独占して開いている間は読めないので、少し待って数回試します。それでも読めなければ、例外をスローします。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	for ($retry = 1 ; ; $retry++) {
		try {
			$stream = [System.IO.FileStream]::new($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
			try {
				$reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::UTF8, $true)
				return $reader.ReadToEnd()
			} finally { $stream.Dispose() }
		} catch [System.IO.IOException], [System.UnauthorizedAccessException] {
			if ($retry -ge 3) { throw }
			Start-Sleep -Milliseconds 200
		}
	}
}

function Get-WebScriptSyntaxError {
	<#
		.SYNOPSIS
			PowerShellのスクリプトとして読めるかを確かめ、読めなければ、最初のエラーの行番号と内容を返します(実行はしません)。

		.OUTPUTS
			[String]
			読めれば空文字。
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	$tokens = $null
	$parseErrors = $null
	[System.Management.Automation.Language.Parser]::ParseInput($Text, [ref]$tokens, [ref]$parseErrors) | Out-Null
	if (($null -eq $parseErrors) -or ($parseErrors.Count -eq 0)) { return '' }
	return ($script:msg.WebScriptErrorLine -f $parseErrors[0].Extent.StartLineNumber, $parseErrors[0].Message)
}

#----------------------------------------------------------------------
# ファイルの内容の取得
#----------------------------------------------------------------------
function Get-WebFileContent {
	<#
		.SYNOPSIS
			キーワード・ダウンロード対象外・ダウンロードリスト・ダウンロード履歴・ユーザー設定のファイルの内容を返します。

		.DESCRIPTION
			文字のファイル(キーワード・ダウンロード対象外)がまだ無い場合は、見本のファイルの内容を返します(保存すると、その内容でファイルを作ります)。
			それ以外のファイルは、まだ無ければ、空の内容を、編集できないものとして返します。
			ファイルを読めないとき(ほかの処理が独占して開いているとき)は、例外をスローします。

		.PARAMETER Name
			ボタンの名前(btnKeywordOpen、btnIgnoreOpen、btnListOpen、btnHistoryOpen、btnUserSettingOpen)。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			path、kind、text、exists、editable、stamp。知らない名前なら$null。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Name)
	$file = Get-WebFileDefinition -Name $Name
	if ($null -eq $file) { return $null }
	$exists = Test-Path -LiteralPath $file.Path -PathType Leaf
	$source = if ($exists) { $file.Path } elseif ($file.Sample -and (Test-Path -LiteralPath $file.Sample -PathType Leaf)) { $file.Sample } else { '' }
	# 目印は、内容より先に取る(読んでいる間に書き足されたら、保存のときに気付けるように)
	$stamp = Get-WebFileStamp -Path $file.Path
	return [Ordered]@{
		path     = [String]$file.Path
		kind     = [String]$file.Kind
		text     = if ($source) { Read-WebFileText -Path $source } else { '' }
		exists   = [Boolean]$exists
		editable = [Boolean]($file.Editable -and ($exists -or ($file.Kind -eq 'text')))
		stamp    = $stamp
	}
}

#----------------------------------------------------------------------
# ファイルの内容の保存
#----------------------------------------------------------------------
function Save-WebFileContent {
	<#
		.SYNOPSIS
			画面で編集した、キーワード・ダウンロード対象外・ダウンロードリスト・ユーザー設定のファイルの内容を保存します。

		.DESCRIPTION
			画面で開いたあとに、ファイルが書き換えられていた場合(処理が行を書き足した場合など)は、その変更を消さないよう、保存しません。
			文字のファイルとユーザー設定ファイルは、改行コードと、先頭のBOMの有無を、元のファイルに合わせます(新しく作るときは、LF・BOMなし)。
			ユーザー設定ファイルは、PowerShellのスクリプトとして読める内容だけを保存します。
			ダウンロードリストは、リスト作成の処理と同じロックを取ってから、受け取った文字をそのまま書きます
			(別のファイルに書いてから置き換え、置き換える前の内容を「リストのファイル名.bak」に残します)。見出しの行は変えられません。
			MovedTextを指定すると、その番組をダウンロード履歴に追記してから、リストを保存します。追記できなければ、リストは変えません。

		.PARAMETER Name
			ボタンの名前(btnKeywordOpen、btnIgnoreOpen、btnListOpen、btnUserSettingOpen)。

		.PARAMETER Text
			保存する内容。

		.PARAMETER Stamp
			画面で開いたときに受け取った目印(Get-WebFileContentのstamp)。

		.PARAMETER MovedText
			ダウンロードリストから履歴に移す番組(見出しの行を含むCSV)。リストのときだけ指定できます。

		.PARAMETER LockTimeoutSeconds
			ダウンロードリストと履歴のロックを待つ秒数。

		.OUTPUTS
			[String]
			保存したら'saved'、編集できないファイルや知らない名前なら'unknown'、開いたあとに書き換えられていたら'changed'、
			スクリプトとして読めなければ'syntax'、見出しの行が変わっていれば'invalid'、ロックを取れなければ'busy'、
			履歴に移す番組のエピソードIDを読み取れなければ'moveInvalid'、履歴に追記できなければ'moveFailed'。
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Name,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Stamp = '',
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$MovedText = '',
		[Parameter(Mandatory = $false)][Int]$LockTimeoutSeconds = 3
	)
	$file = Get-WebFileDefinition -Name $Name
	if (($null -eq $file) -or !$file.Editable) { return 'unknown' }
	if ($MovedText -and ($file.Kind -ne 'table')) { return 'unknown' }
	if ((Get-WebFileStamp -Path $file.Path) -ne $Stamp) { return 'changed' }
	$isExisting = Test-Path -LiteralPath $file.Path -PathType Leaf
	# 見本から作れるのは、文字のファイルだけ
	if (!$isExisting -and ($file.Kind -ne 'text')) { return 'unknown' }
	if ($file.Kind -eq 'table') { return (Save-WebTableFile -File $file -Text $Text -Stamp $Stamp -MovedText $MovedText -LockTimeoutSeconds $LockTimeoutSeconds) }
	if (($file.Kind -eq 'script') -and (Get-WebScriptSyntaxError -Text $Text)) { return 'syntax' }
	$hasBom = $false
	$newLine = "`n"
	if ($isExisting) {
		$bytes = [System.IO.File]::ReadAllBytes($file.Path)
		$hasBom = ($bytes.Length -ge 3) -and ($bytes[0] -eq 0xEF) -and ($bytes[1] -eq 0xBB) -and ($bytes[2] -eq 0xBF)
		if ([System.Text.Encoding]::UTF8.GetString($bytes).Contains("`r`n")) { $newLine = "`r`n" }
	}
	$normalizedText = $Text.Replace("`r`n", "`n").Replace("`r", "`n").Replace("`n", $newLine)
	[System.IO.File]::WriteAllText($file.Path, $normalizedText, [System.Text.UTF8Encoding]::new($hasBom))
	return 'saved'
}

function Wait-WebFileLock {
	<#
		.SYNOPSIS
			ファイルのロックを、指定した秒数だけ待って取ります(画面を長く待たせないよう、取れなければあきらめます)。

		.OUTPUTS
			[Boolean]
			ロックを取れたら$true。
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)][String]$Path, [Parameter(Mandatory = $true)][Int]$TimeoutSeconds)
	$deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
	while (!(Lock-File $Path).result) {
		if ([DateTime]::UtcNow -ge $deadline) { return $false }
		Start-Sleep -Milliseconds 200
	}
	return $true
}

function Save-WebTableFile {
	<#
		.SYNOPSIS
			表で開くファイル(ダウンロードリスト)を、ほかの処理と同じロックを取ってから、置き換えます。

		.DESCRIPTION
			Save-WebFileContentから呼び出します。ロックを取ったあとで、もう一度、画面で開いたあとに書き換えられていないかを確かめます。
			履歴に移す番組があれば、履歴への追記に成功してから、リストを置き換えます(途中で失敗しても、番組の情報は失われません)。

		.OUTPUTS
			[String]
			'saved'、'changed'、'invalid'、'busy'、'moveInvalid'、'moveFailed'。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面の保存ボタンから呼び出すため、確認は画面で行う')]
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][Hashtable]$File,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Stamp,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$MovedText = '',
		[Parameter(Mandatory = $true)][Int]$LockTimeoutSeconds
	)
	if (!(Wait-WebFileLock -Path $File.Lock -TimeoutSeconds $LockTimeoutSeconds)) { return 'busy' }
	$isHistoryLocked = $false
	$tempPath = '{0}.{1}.tmp' -f $File.Path, [Guid]::NewGuid().ToString('N')
	try {
		if ((Get-WebFileStamp -Path $File.Path) -ne $Stamp) { return 'changed' }
		$bytes = [System.IO.File]::ReadAllBytes($File.Path)
		$hasBom = ($bytes.Length -ge 3) -and ($bytes[0] -eq 0xEF) -and ($bytes[1] -eq 0xBB) -and ($bytes[2] -eq 0xBF)
		# 見出しの行(列の名前)は、処理が読むときの手がかりなので、変わっていたら保存しない
		$currentHeader = ([System.Text.Encoding]::UTF8.GetString($bytes).TrimStart([Char]0xFEFF) -split "`r`n|`r|`n", 2)[0]
		$newHeader = ($Text -split "`r`n|`r|`n", 2)[0]
		if (!$newHeader -or ($newHeader -cne $currentHeader)) { return 'invalid' }
		[System.IO.File]::WriteAllText($tempPath, $Text, [System.Text.UTF8Encoding]::new($hasBom))
		if ($MovedText) {
			$isHistoryLocked = Wait-WebFileLock -Path $script:histLockFilePath -TimeoutSeconds $LockTimeoutSeconds
			if (!$isHistoryLocked) { return 'busy' }
			try { Add-ListRecordToHistory -ListRecord @($MovedText | ConvertFrom-Csv) }
			catch [System.FormatException] { return 'moveInvalid' }
			catch { Write-Warning ('{0} {1}' -f $script:msg.WebTableMoveFailed, $_.Exception.Message) ; return 'moveFailed' }
		}
		Move-TempFileOver -TempPath $tempPath -Path $File.Path -BackupPath ('{0}.bak' -f $File.Path)
		return 'saved'
	} finally {
		if ([System.IO.File]::Exists($tempPath)) { try { [System.IO.File]::Delete($tempPath) } catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) } }
		if ($isHistoryLocked) { Unlock-File $script:histLockFilePath | Out-Null }
		Unlock-File $File.Lock | Out-Null
	}
}

#----------------------------------------------------------------------
# フォルダを開く
#----------------------------------------------------------------------
function Open-WebFolder {
	<#
		.SYNOPSIS
			作業フォルダ・ダウンロード先・保存先を、このPCの画面で開きます。

		.DESCRIPTION
			このPCに画面(デスクトップ)が無い場合や、開けなかった場合は、開かずに、フォルダの場所を返します
			(画面には、その場所を表示します)。

		.PARAMETER Target
			ボタンの名前(btnWorkOpen、btnDownloadOpen、btnSaveOpen)。

		.PARAMETER PathOnly
			開かずに、フォルダの場所だけを返します(ほかの端末から操作しているとき)。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			opened(開けたかどうか)、paths(フォルダの場所)、error(開けなかった理由)。
			知らない名前なら$null。フォルダが設定されていなければ、pathsが空になります。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Target,
		[Switch]$PathOnly
	)
	$names = @{ btnWorkOpen = 'downloadWorkDir' ; btnDownloadOpen = 'downloadBaseDir' ; btnSaveOpen = 'saveBaseDir' }
	if (!$names.ContainsKey($Target)) { return $null }
	$value = if (Test-Path ('Variable:Script:{0}' -f $names[$Target])) { [String](Get-Variable -Name $names[$Target] -Scope Script -ValueOnly) } else { '' }
	# 保存先は、「;」で区切って複数指定できる
	$paths = @($value.Split(';').Trim().Where({ $_ -ne '' }))
	$result = [Ordered]@{ opened = $false ; paths = $paths ; error = '' }
	if (($paths.Count -eq 0) -or $PathOnly -or !(Test-WebDesktopAvailable)) { return $result }
	try {
		foreach ($path in $paths) { Invoke-Item -LiteralPath $path -ErrorAction Stop }
		$result.opened = $true
	} catch { $result.error = [String]$_.Exception.Message }
	return $result
}

#----------------------------------------------------------------------
# フォルダ選択用の、フォルダの一覧
#----------------------------------------------------------------------
function Get-WebFolderList {
	<#
		.SYNOPSIS
			設定画面でフォルダを選ぶために、指定したフォルダの中にあるフォルダの一覧を返します。

		.PARAMETER Path
			一覧を取得するフォルダ。空か、存在しない場合は、ホームフォルダの一覧を返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			path(一覧を取得したフォルダ)、parent(上のフォルダ。なければ空)、dirs(中にあるフォルダの名前)、
			roots(起点にできる場所)、sep(パスの区切り文字)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ([Parameter(Mandatory = $false)][AllowEmptyString()][String]$Path = '')
	if ([String]::IsNullOrWhiteSpace($Path) -or !(Test-Path -LiteralPath $Path -PathType Container)) { $Path = [Environment]::GetFolderPath('UserProfile') }
	$item = Get-Item -LiteralPath $Path -Force
	$dirs = @(Get-ChildItem -LiteralPath $item.FullName -Directory -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object { $_.Name })
	$roots = @(
		if ($IsWindows) { [System.IO.DriveInfo]::GetDrives().ForEach({ $_.Name }) }
		elseif ($IsMacOS) { @('/', '/Volumes') }
		else { @('/', '/mnt', '/media').Where({ Test-Path -LiteralPath $_ -PathType Container }) }
	)
	return [Ordered]@{
		path   = [String]$item.FullName
		parent = if ($item.Parent) { [String]$item.Parent.FullName } else { '' }
		dirs   = $dirs
		roots  = $roots
		sep    = [String][System.IO.Path]::DirectorySeparatorChar
	}
}
