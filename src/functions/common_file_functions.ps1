###################################################################################
#
#		共通関数スクリプト(ファイル操作)
#
###################################################################################
<#
	.SYNOPSIS
		ファイルの削除、ZIPの展開、実在する名前のパスへの解決、ファイルロックの制御の関数を定義します。

	.NOTES
		このファイルはcommon_functions.ps1から読み込まれます。
		単体で読み込まず、common_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#region ファイル操作
#----------------------------------------------------------------------
# 指定したPath配下の指定した条件でファイルを削除
#----------------------------------------------------------------------
function Remove-File {
	<#
		.SYNOPSIS
			指定した条件に基づいて古いファイルを削除します。

		.DESCRIPTION
			この関数は、以下の2つの方法でファイル削除を実行します：

			1. 条件指定による削除:
			- 指定したディレクトリ (`basePath`) 内のファイルを、指定した条件 (`conditions`) に基づいて検索
			- 指定した削除期間 (`delPeriod`) よりも古いファイルを削除

			2. パイプライン入力による削除:
			- パイプラインから直接ファイルオブジェクトを受け取り
			- 指定した削除期間よりも古いファイルを削除

			パフォーマンス最適化:
			- マルチスレッド処理をサポート (`$script:enableMultithread` が `$true` の場合)
			- 並列処理数は `$script:multithreadNum` で制御
			- メモリ効率を考慮した動的なファイルリスト管理
			- パイプライン処理の最適化

			進捗表示:
			- `Write-Information` を使用して処理状況を表示
			- 検索条件、削除対象ファイル、実際の削除操作を表示

		.PARAMETER basePath
			検索対象のディレクトリまたはファイルを指定します。
			パイプライン入力の場合は、FileInfo オブジェクトとして受け取ります。

		.PARAMETER conditions
			削除対象のファイル名パターン（ワイルドカード可）の配列。
			パイプライン入力の場合は不要です。

		.PARAMETER delPeriod
			削除対象となるファイルの最終更新日時の閾値（日数単位）。
			この日数よりも古いファイルが削除されます。

		.INPUTS
			System.IO.FileInfo
			- パイプラインからファイルオブジェクトを受け取ることができます。
			- ファイルの LastWriteTime プロパティを使用して経過日数を判定します。

		.OUTPUTS
			なし（[Void]）

		.EXAMPLE
			PS> Remove-File -basePath "C:\Logs" -conditions @("*.log", "*.tmp") -delPeriod 30

			`C:\Logs` 内の `*.log` および `*.tmp` ファイルのうち、
			最終更新日時が 30 日よりも古いファイルを削除します。

		.EXAMPLE
			PS> Get-ChildItem -Path "C:\Logs" -Recurse -File | Remove-File -delPeriod 7

			パイプラインを使用して、`C:\Logs` 内のすべてのファイルから
			7日以上経過したものを削除します。

		.NOTES
			- マルチスレッド処理を有効にする場合は、`$script:enableMultithread` を `$true` に設定
			- 並列処理数は `$script:multithreadNum` で調整可能
			- 処理状況は `Write-Information` で確認可能 (-InformationAction Continue を指定)
			- エラー発生時は Warning として記録
			- ShouldProcess をサポートしており、-WhatIf で削除前の確認が可能
	#>
	[CmdletBinding(SupportsShouldProcess = $true, SupportsPaging = $true)]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
		[System.IO.FileInfo]$basePath,

		[Parameter(Mandatory = $false)]
		[String[]]$conditions,

		[Parameter(Mandatory = $true)]
		[int32]$delPeriod
	)
	begin {
		Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
		$limitDateTime = (Get-Date).AddDays(-1 * $delPeriod)
		$targetFiles = [System.Collections.Generic.List[String]]::new()
	}

	process {
		if ($conditions) {
			# 条件指定がある場合の処理
			if ($script:enableMultithread) {
				Write-Debug ('Multithread Processing Enabled')
				try {
					# 並列処理のrunspaceでは$script:が参照できないため、$using:で渡せるようローカル変数に退避
					$parallelMsg = $script:msg
					# 並列処理で見つかったファイルを一時的に格納
					$parallelResults = $conditions | ForEach-Object -ThrottleLimit $script:multithreadNum -Parallel {
						$deleteMsg = $using:parallelMsg	# * $using:x.Prop の形は PSScriptAnalyzer が誤検知するため、一度ローカル変数で受ける
						Write-Debug ($deleteMsg.DeleteCondition -f $_)
						Get-ChildItem -LiteralPath $using:basePath -Recurse -File -Filter $_ -ErrorAction SilentlyContinue |
							Where-Object { $_.LastWriteTime -lt $using:limitDateTime } |
							ForEach-Object { Write-Debug ($deleteMsg.DeleteTarget -f $_.FullName) ; $_.FullName }
						}
						# 並列処理の結果をまとめてリストに追加
						if ($parallelResults) { $targetFiles.AddRange([String[]]@($parallelResults)) }	# * Object[]や単一のStringのままではList[String].AddRangeに渡せず例外になる
					} catch { Write-Warning ($script:msg.FileCannotBeDeleted) }
				} else {
					try {
						foreach ($condition in $conditions) {
							Write-Debug ($script:msg.DeleteCondition -f $condition)
							$files = Get-ChildItem -LiteralPath $basePath -Recurse -File -Filter $condition -ErrorAction SilentlyContinue |
								Where-Object { $_.LastWriteTime -lt $limitDateTime } |
								ForEach-Object { Write-Debug ($script:msg.DeleteTarget -f $_.FullName) ; $_.FullName }
						if ($files) { $targetFiles.AddRange([String[]]@($files)) }	# * Object[]や単一のStringのままではList[String].AddRangeに渡せず例外になる
					}
				} catch { Write-Warning ($script:msg.FileCannotBeDeleted) }
			}
		} else {
			# パイプライン入力の場合の処理
			if ($basePath.LastWriteTime -lt $limitDateTime) { Write-Debug ($script:msg.DeleteTarget -f $basePath.FullName) ; $targetFiles.Add($basePath.FullName) }
		}
	}

	end {
		# ファイル削除の実行
		$targetFiles | ForEach-Object {
			try {
				if ($PSCmdlet.ShouldProcess($_, 'Remove file')) { Write-Information ($script:msg.DeleteFile -f $_) ; Remove-Item -LiteralPath $_ -Force -ErrorAction SilentlyContinue }
			} catch { Write-Warning $script:msg.FileCannotBeDeleted }
		}

		Remove-Variable -Name basePath, conditions, delPeriod, limitDateTime, targetFiles, parallelResults -ErrorAction SilentlyContinue
	}
}

#----------------------------------------------------------------------
# Zipファイルを解凍
#----------------------------------------------------------------------
function Expand-Zip {
	<#
		.SYNOPSIS
			ZIPファイルを指定したディレクトリに展開する。

		.DESCRIPTION
			指定したZIPファイル (`path`) を、指定した展開先 (`destination`) に解凍する。
			すでに展開先に同名のファイルが存在する場合は、上書きする。

		.PARAMETER path
			展開するZIPファイルのパス。

		.PARAMETER destination
			ZIPファイルを展開するディレクトリのパス。

		.INPUTS
			System.String
			- ZIPファイルのパスと展開先ディレクトリ。

		.OUTPUTS
			なし（[Void]）

		.EXAMPLE
			PS> Expand-Zip -path "C:\Backup\data.zip" -destination "C:\ExtractedData"

			`C:\Backup\data.zip` を `C:\ExtractedData` に展開する。

		.EXAMPLE
			PS> Expand-Zip -path "/home/user/archive.zip" -destination "/home/user/unpacked"

			`/home/user/archive.zip` を `/home/user/unpacked` に展開する（Linux環境）。

		.NOTES
			- ZIPファイルが存在しない場合、エラーをスローする。
			- すでに展開先にファイルが存在する場合は上書きされる。
			- .NET の `[System.IO.Compression.ZipFile]::ExtractToDirectory` を利用して展開を実施。
	#>
	[CmdletBinding()]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$path,
		[Parameter(Mandatory = $true)][String]$destination
	)
	Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $path)
	if (Test-Path -Path $path) {
		Write-Verbose ('Extracting {0} into {1}' -f $path, $destination)
		[System.IO.Compression.ZipFile]::ExtractToDirectory($path, $destination, $true)
		Write-Verbose ('Extracted {0}' -f $path)
	} else { throw ($script:msg.FileNotFound -f $path) }
	Remove-Variable -Name path, destination -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# 実在する名前のパスへの解決
#----------------------------------------------------------------------
function Resolve-ExistingPath {
	<#
		.SYNOPSIS
			指定したパスを、ファイルシステム上に実在する名前(Unicodeの正規化形式を含む)のパスに解決して返します。

		.DESCRIPTION
			同じSMB共有をMac・Linux・Windowsから使うと、Macが作成した濁点・半濁点を含む名前は分解形式(NFD)で保存され、
			WindowsやLinuxが作成した名前は合成形式(NFC)のままになります(どちらのOSも名前を正規化しません)。
			このとき、合成形式(NFC)のパスは、存在確認(stat)が通る場合でも、ファイルを開く・削除するなどの処理に失敗することがあります。
			そのため、パスの各階層について、親ディレクトリの一覧から正規化後に同じ名前のものを探し、
			一覧に実際に出てくる名前を使ったパスを返します(一覧と完全に一致する名前があれば、それを優先します)。
			次の場合は、指定のパスをそのまま返します。
			- パスがASCII文字だけの場合(正規化の違いによる問題が起きないため)
			- 親ディレクトリが存在しない場合
			同じ名前が見つからない場合は、親ディレクトリだけを実在する名前に解決したパスを返します。

		.PARAMETER Path
			ファイルまたはディレクトリのパスを指定します。
			区切り文字は「/」です。Windowsでは「\」も使えます。

		.OUTPUTS
			[String]
			実在する名前のパス。見つからなければ指定のパス。
			区切り文字は、指定のパスで使われているものをそのまま使います(Windowsで「\」と「/」が混ざらないようにするため)。
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if ($Path -cmatch '^[\x00-\x7F]*$') { return $Path }
	# * Split-Pathは、Windowsでは区切り文字を「\」に変えてしまい、「/」で指定したパスと「\」が混ざるため使わない
	# * macOS・Linuxでは「\」はファイル名に使える文字のため、区切り文字として扱わない
	$separators = if ($IsWindows) { [Char[]]@('/', '\') } else { [Char[]]@('/') }
	$trimmedPath = $Path.TrimEnd($separators)
	$sepIndex = $trimmedPath.LastIndexOfAny($separators)
	if (($trimmedPath.Length -eq 0) -or ($sepIndex -lt 0)) { return $Path }
	$separator = $trimmedPath[$sepIndex]
	$leaf = $trimmedPath.Substring($sepIndex + 1)
	$parent = $trimmedPath.Substring(0, $sepIndex)
	# * ルート(「/」や「C:\」)が親の場合は、区切り文字も含めて親とする(「C:」だけではカレントディレクトリを指すため)
	if (($parent.Length -eq 0) -or $parent.EndsWith(':')) { $parent = $trimmedPath.Substring(0, $sepIndex + 1) }
	$resolvedParent = Resolve-ExistingPath -Path $parent
	if (!(Test-Path -LiteralPath $resolvedParent -PathType Container)) { return $Path }
	$leafNfc = $leaf.Normalize([System.Text.NormalizationForm]::FormC)
	$matchedName = $null
	try {
		foreach ($entry in [System.IO.Directory]::EnumerateFileSystemEntries($resolvedParent)) {
			$name = [System.IO.Path]::GetFileName($entry)
			if ($name -ceq $leaf) { $matchedName = $name ; break }
			if (($null -eq $matchedName) -and ($name.Normalize([System.Text.NormalizationForm]::FormC) -ceq $leafNfc)) { $matchedName = $name }
		}
	} catch { Write-Verbose $_.Exception.Message }
	if ($null -eq $matchedName) {
		# 同じ名前がなくても、親ディレクトリが実在する名前に解決できていれば、それを使ったパスを返す(これから作成・移動する先のため)
		if ($resolvedParent -ceq $parent) { return $Path }
		return ('{0}{1}{2}' -f $resolvedParent.TrimEnd($separators), $separator, $leaf)
	}
	return ('{0}{1}{2}' -f $resolvedParent.TrimEnd($separators), $separator, $matchedName)
}
#endregion ファイル操作

#region ファイルの置き換え
#----------------------------------------------------------------------
# 一時ファイルで既存のファイルを置き換え(置き換えに対応しない環境ではコピーで代替)
#----------------------------------------------------------------------
function Move-TempFileOver {
	<#
		.SYNOPSIS
			書き出し済みの一時ファイルで、既存のファイルを置き換えます。

		.DESCRIPTION
			[IO.File]::Replaceで置き換えます。共有フォルダやウイルス対策ソフトによる一時的なアクセス競合に備えて、数回再試行します。
			NASの共有フォルダなど、置き換えに対応しない環境では何度試しても失敗するため、その場合は内容のコピーで上書きします。
			コピーに失敗したときは、置き換える前の内容に戻してから、例外をスローします。
			呼び出し元で、置き換えるファイルのロックを取得した状態で使用してください。

		.PARAMETER TempPath
			置き換える内容を書き出した一時ファイルのパスを指定します。成功すると削除されます。

		.PARAMETER Path
			置き換えるファイルのパスを指定します。

		.PARAMETER BackupPath
			置き換える前の内容を残すファイルのパスを指定します。省略すると残しません。

		.OUTPUTS
			[Void]
			この関数は値を返しません。失敗時は例外をスローします。
	#>
	[CmdletBinding()]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$TempPath,
		[Parameter(Mandatory = $true)][String]$Path,
		[String]$BackupPath = ''
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$isExisted = [IO.File]::Exists($Path)
	$replaceBackup = if ($BackupPath) { $BackupPath } else { [NullString]::Value }
	for ($retry = 1 ; $retry -le 5 ; $retry++) {
		try { Invoke-FileReplace -TempPath $TempPath -Path $Path -BackupPath $replaceBackup ; return }
		catch {
			Write-Debug $_.Exception.Message
			# * 置き換えるファイルが初めからない場合は、共有フォルダの切断などが考えられるため、コピーで新しく作らずに失敗とする
			if (($retry -ge 5) -and !$isExisted) { throw }
			if ($retry -lt 5) { Start-Sleep -Milliseconds 200 }
		}
	}
	# コピーでの上書きは途中で失敗しうるため、必ず元の内容を退避してから行う
	$copyBackup = if ($BackupPath) { $BackupPath } else { '{0}.{1}.bak' -f $Path, [Guid]::NewGuid().ToString('N') }
	# * 置き換えが途中で失敗すると、元のファイルが退避先に移されたままになることがある。その場合は、退避先をそのまま使う
	if ([IO.File]::Exists($Path)) { [IO.File]::Copy($Path, $copyBackup, $true) }
	try { Copy-FileContent -SourcePath $TempPath -Path $Path }
	catch {
		$copyError = $_
		try { if ([IO.File]::Exists($copyBackup)) { Copy-FileContent -SourcePath $copyBackup -Path $Path } }
		catch { Write-Debug $_.Exception.Message ; throw $copyError }	# * 元に戻せなかったときは、退避したファイルを残す
		if (!$BackupPath) { try { [IO.File]::Delete($copyBackup) } catch { Write-Debug $_.Exception.Message } }
		throw $copyError
	}
	foreach ($doneFile in @($TempPath) + @(if (!$BackupPath) { $copyBackup })) {
		try { [IO.File]::Delete($doneFile) } catch { Write-Debug $_.Exception.Message }
	}
}

# * .NETのメソッドを直接呼ぶ処理は、失敗をテストできるように関数に分ける
function Invoke-FileReplace {
	<#
		.SYNOPSIS
			[IO.File]::Replaceを呼び出します。
	#>
	[OutputType([Void])]
	Param ([String]$TempPath, [String]$Path, $BackupPath)
	[IO.File]::Replace($TempPath, $Path, $BackupPath)
}

function Copy-FileContent {
	<#
		.SYNOPSIS
			ファイルの内容をコピーして上書きします。
	#>
	[OutputType([Void])]
	Param ([String]$SourcePath, [String]$Path)
	[IO.File]::Copy($SourcePath, $Path, $true)
}
#endregion ファイルの置き換え

#region CSV追記
#----------------------------------------------------------------------
# CSVへの追記(他プロセスによる一時的な保持に備えた再試行付き)
#----------------------------------------------------------------------
function Add-CsvRecordWithRetry {
	<#
		.SYNOPSIS
			CSVファイルへレコードを追記する。書き込めなかった場合は間隔をあけて再試行する。

		.PARAMETER InputObject
			追記するレコード。

		.PARAMETER Path
			追記先のCSVファイルのパス。

		.PARAMETER MaxAttempts
			試行回数の上限(既定: 5)。

		.PARAMETER RetryDelaySeconds
			再試行までの待機秒数(既定: 2)。

		.NOTES
			- 共有フォルダ上のファイルは、他ホストのバックアップやインデックス作成などに一時的に開かれ、
			  「別のプロセスが使用中」で追記に失敗することがある。その取りこぼしを避けるための再試行。
			- ファイルを開けない時点で失敗するため、再試行で同じ行が二重に書かれることは通常ない。
			- 上限まで失敗した場合は最後の例外をそのままスローする。呼び出し元で try/catch すること。
	#>
	[CmdletBinding()]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true, ValueFromPipeline = $true)][AllowNull()]$InputObject,
		[Parameter(Mandatory = $true)][String]$Path,
		[Int32]$MaxAttempts = 5,
		[Int32]$RetryDelaySeconds = 2
	)
	begin { $records = [System.Collections.Generic.List[Object]]::new() }
	process { foreach ($item in @($InputObject)) { if ($null -ne $item) { $records.Add($item) } } }
	end {
		for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
			try {
				$records | Export-Csv -LiteralPath $Path -Encoding UTF8 -Append -ErrorAction Stop
				return
			} catch {
				if ($attempt -ge $MaxAttempts) { throw }
				Write-Warning ($script:msg.CsvAppendRetry -f $attempt, $MaxAttempts, $_.Exception.Message)
				Start-Sleep -Seconds $RetryDelaySeconds
			}
		}
	}
}
#endregion CSV追記

#region ファイルロック
#----------------------------------------------------------------------
# ファイルのロック
#----------------------------------------------------------------------
function Lock-File {
	<#
		.SYNOPSIS
			指定したファイルをロックする。

		.DESCRIPTION
			指定したファイル (`path`) を開き、読み書きロックを設定することで、他のプロセスによるアクセスを防ぐ。

		.PARAMETER path
			ロックするファイルのパス。

		.INPUTS
			System.String
			- ロックするファイルのパス。

		.OUTPUTS
			PSCustomObject
			- `path` : 指定されたファイルパス
			- `result` : ロックの成否（`$true` または `$false`）

		.EXAMPLE
			PS> Lock-File -path "C:\Temp\test.txt"

			`C:\Temp\test.txt` をロックする。

		.EXAMPLE
			PS> $lockResult = Lock-File -path "/home/user/data.log"
			PS> $lockResult.result

			`/home/user/data.log` をロックし、結果 (`$true` または `$false`) を取得。

		.NOTES
			- `[System.IO.FileInfo]` を使用してファイル情報を取得し、`Open` メソッドでロックを確立。
			- `FileShare.None` を指定することで、他のプロセスがファイルにアクセスできないようにする。
			- ロックに失敗すると `$false` を返す。
	#>
	[CmdletBinding()]
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $true)][String]$path)
	Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $path)
	try {
		# ファイルを開こうとしファイルロックを検出
		$script:fileInfo[$path] = [System.IO.FileInfo]::new($path)
		$script:fileStream[$path] = $script:fileInfo[$path].Open([System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
		$result = $true
		$errorMessage = ''
	} catch {
		# 失敗理由(他プロセス/他ホストによる保持、権限不足など)を呼び出し元で参照できるよう保持
		$result = $false
		$errorMessage = $_.Exception.Message
		Write-Debug ('{0} - Failed to lock {1}: {2}' -f $MyInvocation.MyCommand.Name, $path, $errorMessage)
	}
	# 結果の返却
	return [PSCustomObject]@{
		path         = $path
		result       = $result
		errorMessage = $errorMessage
	}
}

#----------------------------------------------------------------------
# ファイルロックの取得待ち(タイムアウト付き)
#----------------------------------------------------------------------
function Wait-FileLock {
	<#
		.SYNOPSIS
			ファイルのロックが取得できるまで待機する。上限時間を超えた場合は例外をスローする。

		.PARAMETER path
			ロックするファイルのパス。

		.PARAMETER timeoutSeconds
			待機の上限秒数(既定: 60)。

		.NOTES
			- `Lock-File` を100〜500ミリ秒のランダムな間隔で再試行する(他プロセスが短い間隔でロックを取り直す場合でも、解放の隙間に入りやすくするため)。
			- 上限を超えるとロック対象のパスと直近の失敗理由を警告に出し、例外をスローする。
			- 呼び出し元は try/catch/finally で囲み、finally で `Unlock-File` を呼ぶこと。
	#>
	[CmdletBinding()]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$path,
		[Int32]$timeoutSeconds = 60
	)
	$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
	$lastNoticeSeconds = -1
	while ($true) {
		$lockResult = Lock-File $path
		if ($lockResult.result) { return }
		if ($stopwatch.Elapsed.TotalSeconds -ge $timeoutSeconds) {
			Write-Warning ($script:msg.LockWaitTimeout -f $timeoutSeconds, $path, $lockResult.errorMessage)
			throw ($script:msg.LockWaitTimeout -f $timeoutSeconds, $path, $lockResult.errorMessage)
		}
		# 待機メッセージは再試行間隔が短くなっても約1秒に1回だけ表示する
		if (($stopwatch.Elapsed.TotalSeconds - $lastNoticeSeconds) -ge 1) {
			Write-Information ($script:msg.WaitingLock)
			$lastNoticeSeconds = $stopwatch.Elapsed.TotalSeconds
		}
		Start-Sleep -Milliseconds (Get-Random -Minimum 100 -Maximum 501)
	}
}

#----------------------------------------------------------------------
# ファイルのアンロック
#----------------------------------------------------------------------
function Unlock-File {
	<#
		.SYNOPSIS
			指定したファイルのロックを解除する。

		.DESCRIPTION
			`Lock-File` 関数でロックされたファイルを解放し、他のプロセスがアクセスできるようにする。

		.PARAMETER path
			ロックを解除するファイルのパス。

		.INPUTS
			System.String
			- ロックを解除するファイルのパス。

		.OUTPUTS
			PSCustomObject
			- `path` : 指定されたファイルパス
			- `result` : ロック解除の成否（`$true` または `$false`）

		.EXAMPLE
			PS> Unlock-File -path "C:\Temp\test.txt"

			`C:\Temp\test.txt` のロックを解除する。

		.EXAMPLE
			PS> $unlockResult = Unlock-File -path "/home/user/data.log"
			PS> $unlockResult.result

			`/home/user/data.log` のロックを解除し、結果 (`$true` または `$false`) を取得。

		.NOTES
			- `Lock-File` 関数でロックしたファイルを開放するために使用する。
			- `$script:fileStream` からエントリを削除し、リソースを解放する。
			- すでにロックが解除されている場合は何もしない。
	#>
	[CmdletBinding()]
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $true)][String]$path)
	Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $path)
	if (Test-Path $path) {
		if ($script:fileStream[$path]) {
			# ロックされていなければストリームを閉じる
			$script:fileStream[$path].Close()
			$script:fileStream[$path].Dispose()
			$script:fileStream[$path] = $null
			$script:fileStream.Remove($path)
		}
		$result = $true
	} else { $result = $false }
	# 結果の返却
	return [PSCustomObject]@{
		path   = $path
		result = $result
	}
}
#endregion ファイルロック
