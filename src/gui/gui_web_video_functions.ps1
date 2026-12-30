###################################################################################
#
#		ブラウザー版GUIの、番組を見る画面の関数
#
###################################################################################
<#
	.SYNOPSIS
		保存した番組の一覧を作り、番組のファイルをブラウザーに送る関数を定義します。

	.DESCRIPTION
		1. 裏で動かす処理の起動と終了
		2. 番組の一覧(移動先とダウンロード先の中の、mp4とtsのファイル)
		3. 番組のファイルの送信

		番組の送信は、終わるまで何分もかかることがあります。待ち受けのループ(gui_web.ps1)で送ると、
		その間、画面の操作や実行ログの表示が止まるので、送信だけを引き受ける処理を、別の実行空間で1つ動かします。
		待ち受けのループは、要求を確かめてファイルを開くところまでを行い、残りをその処理に渡します。

	.NOTES
		このファイルは、gui_web.ps1から読み込まれます。読み込んだだけでは、何も実行しません。
		スレッドジョブは、同時に動かせる数に上限があり、ダウンロードなどの処理でも使うので、ここでは使いません。
#>

Set-StrictMode -Version Latest

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 裏で動かす処理

#----------------------------------------------------------------------
# 関数を、別の実行空間で動かす
#----------------------------------------------------------------------
function Start-WebBackground {
	<#
		.SYNOPSIS
			関数を、別の実行空間で動かし始めます。終わるのを待たずに戻ります。

		.PARAMETER Name
			動かす関数の名前。2つ目からは、その関数が中で使う関数の名前。

		.PARAMETER Arguments
			動かす関数に渡す引数。

		.OUTPUTS
			[PSCustomObject]
			PowerShell(実行空間)とHandle(終わったかどうかを調べるための情報)。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'GUIの中だけで使う処理を始めるだけで、システムの状態は変更しない')]
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][String[]]$Name,
		[Parameter(Mandatory = $true)][Hashtable]$Arguments
	)
	$definitions = $Name.ForEach({ 'function {0} {{ {1} }}' -f $_, (Get-Command -Name $_ -CommandType Function).Definition }) -join "`n"
	$powershell = [PowerShell]::Create()
	$powershell.AddScript(("Param (`$webArguments)`n{0}`n{1} @webArguments" -f $definitions, $Name[0])).AddArgument($Arguments) | Out-Null
	return [PSCustomObject]@{ PowerShell = $powershell ; Handle = $powershell.BeginInvoke() }
}

#endregion 裏で動かす処理

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 番組の一覧

#----------------------------------------------------------------------
# 番組を保存しているフォルダ
#----------------------------------------------------------------------
function Get-WebVideoRoot {
	<#
		.SYNOPSIS
			番組を保存しているフォルダ(移動先とダウンロード先)のうち、いま開けるものを返します。

		.OUTPUTS
			[String[]]
	#>
	[OutputType([String[]])]
	Param ()
	$roots = [System.Collections.Generic.List[String]]::new()
	foreach ($name in 'saveBaseDir', 'downloadBaseDir') {
		if (!(Test-Path ('Variable:Script:{0}' -f $name))) { continue }
		# 移動先は、「;」で区切って複数指定できる
		foreach ($path in ([String](Get-Variable -Name $name -Scope Script -ValueOnly)).Split(';').Trim()) {
			if (($path -ne '') -and (Test-Path -LiteralPath $path -PathType Container)) {
				$fullPath = (Get-Item -LiteralPath $path -Force).FullName
				if (!$roots.Contains($fullPath)) { $roots.Add($fullPath) }
			}
		}
	}
	return @($roots)
}

#----------------------------------------------------------------------
# 番組のファイルを探す(別の実行空間で動かす)
#----------------------------------------------------------------------
function Find-WebVideoFile {
	<#
		.SYNOPSIS
			フォルダの中の、番組のファイル(mp4とts)を探します。

		.DESCRIPTION
			隠しファイルと、リンクはたどりません(リンクの先にある、フォルダの外のファイルを見せないため)。
			共有フォルダでは、ファイルの大きさや日時を1つずつ問い合わせるので、番組が多いと何分もかかります。
			そこで、前に探したときから更新日時が変わっていないフォルダは、前の結果をそのまま使います
			(ファイルを足す、消す、名前を変えると、フォルダの更新日時が変わります)。

		.PARAMETER Root
			探すフォルダ。

		.PARAMETER Known
			前に探した結果。すべて調べ直すときは、空にします。

		.OUTPUTS
			[Hashtable]
			フォルダの場所ごとに、time(フォルダの更新日時)、folders(中のフォルダの場所)、
			files(中の番組。名前、大きさ、更新日時(1970年からのミリ秒)の配列)。
	#>
	[OutputType([Hashtable])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][String[]]$Root,
		[Parameter(Mandatory = $false)][System.Collections.IDictionary]$Known = @{}
	)
	$options = [System.IO.EnumerationOptions]::new()
	$options.IgnoreInaccessible = $true
	$options.AttributesToSkip = [System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::System -bor [System.IO.FileAttributes]::ReparsePoint
	# 大文字と小文字が違うだけのフォルダを、取り違えない
	$result = [Hashtable]::new([StringComparer]::Ordinal)
	$queue = [System.Collections.Generic.Queue[String]]::new([String[]]@($Root.ForEach({ [System.IO.Path]::TrimEndingDirectorySeparator($_) })))
	while ($queue.Count -gt 0) {
		$path = $queue.Dequeue()
		# 移動先の中にダウンロード先があるときなど、同じフォルダは1度だけ探す
		if ($result.ContainsKey($path)) { continue }
		$directory = [System.IO.DirectoryInfo]::new($path)
		try {
			# 探している間に、移動や削除されたフォルダは飛ばす
			if (!$directory.Exists) { continue }
			$time = $directory.LastWriteTimeUtc
			$folder = $Known[$path]
			if (($null -eq $folder) -or ($folder['time'] -ne $time.Ticks)) {
				$folders = [System.Collections.Generic.List[String]]::new()
				$files = [System.Collections.Generic.List[Object]]::new()
				foreach ($entry in $directory.EnumerateFileSystemInfos('*', $options)) {
					if ($entry -is [System.IO.DirectoryInfo]) { $folders.Add($entry.FullName) ; continue }
					if ($entry.Extension -notin '.mp4', '.ts') { continue }
					# 探している間に、移動や削除されたファイルは飛ばす
					try { $files.Add(@($entry.Name, $entry.Length, [DateTimeOffset]::new($entry.LastWriteTimeUtc).ToUnixTimeMilliseconds())) } catch { continue }
				}
				# 変わったばかりのフォルダは、大きな番組を書き込んでいる途中のことがあるので、次も調べ直す
				if ([Math]::Abs(([DateTime]::UtcNow - $time).TotalMinutes) -lt 10) { $time = [DateTime]::MinValue }
				$folder = @{ time = $time.Ticks ; folders = $folders.ToArray() ; files = $files.ToArray() }
			}
		} catch [System.IO.IOException], [System.UnauthorizedAccessException] {
			Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
			continue
		}
		$result[$path] = $folder
		foreach ($child in $folder['folders']) { $queue.Enqueue($child) }
	}
	return $result
}

#----------------------------------------------------------------------
# 番組の一覧を作る(別の実行空間で動かす)
#----------------------------------------------------------------------
function New-WebVideoIndex {
	<#
		.SYNOPSIS
			番組の一覧を作り、次に起動したときのために、ファイルに残します。

		.DESCRIPTION
			番組が多いと、探すのに何分もかかります。残した一覧を先に見せれば、起動し直した直後でも待たずに選べます。
			番組が何万本もあると、画面に送る一覧は10MBを超えるので、ここで圧縮まで済ませておきます。
			残せなくても、例外にしません(次に起動したときに、探し終わるまで待つだけです)。

		.PARAMETER Root
			探すフォルダ。

		.PARAMETER CachePath
			一覧を残すファイル。空文字列なら、残しません。

		.PARAMETER Saved
			探さずに、残してある一覧を返します。

		.OUTPUTS
			[PSCustomObject]
			Version(一覧の中身から作った番号)、Paths(番組の番号と、ファイルの場所)、Bytes(画面に送る一覧。gzipで圧縮したJSON)。
			Savedを指定したときは、残した一覧がないか、探すフォルダが変わっていれば、何も返しません。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'GUIの中だけで使う一覧を作るだけで、システムの状態は変更しない')]
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][String[]]$Root,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$CachePath,
		[Parameter(Mandatory = $false)][Switch]$Saved
	)
	$rootText = $Root -join "`n"
	$cache = $null
	try {
		if (($CachePath -ne '') -and [System.IO.File]::Exists($CachePath)) {
			$cache = [System.IO.File]::ReadAllText($CachePath) | ConvertFrom-Json -AsHashtable -ErrorAction Stop
			if (($cache['format'] -ne 2) -or ($cache['root'] -cne $rootText) -or ($cache['folders'] -isnot [System.Collections.IDictionary])) { $cache = $null }
		}
	} catch {
		# 壊れていれば使わない。探し終わったときに、作り直される
		Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
		$cache = $null
	}

	if ($Saved) {
		if ($null -eq $cache) { return }
		return [PSCustomObject]@{ Version = [String]$cache['version'] ; Paths = $cache['paths'] ; Bytes = [Convert]::FromBase64String([String]$cache['items']) }
	}

	# 同じ名前のまま中身が変わったファイルは、フォルダの日時では分からないので、週に1度は、すべて調べ直す
	$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
	$isReusable = ($null -ne $cache) -and ([Math]::Abs($now - $cache['full']) -lt 7 * 86400)
	$fullTime = if ($isReusable) { $cache['full'] } else { $now }
	$folders = Find-WebVideoFile -Root $Root -Known $(if ($isReusable) { $cache['folders'] } else { @{} })

	$paths = @{}
	$rootPaths = @($Root.ForEach({ [System.IO.Path]::TrimEndingDirectorySeparator($_) }))
	$sha256 = [System.Security.Cryptography.SHA256]::Create()
	try {
		$videos = foreach ($folderPath in $folders.Keys) {
			$series = if ($folderPath -cin $rootPaths) { '' } else { [System.IO.Path]::GetFileName($folderPath) }
			foreach ($file in $folders[$folderPath]['files']) {
				$path = [System.IO.Path]::Combine($folderPath, $file[0])
				$id = [BitConverter]::ToString($sha256.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($path)), 0, 8).Replace('-', '').ToLowerInvariant()
				$paths[$id] = $path
				[PSCustomObject]@{ id = $id ; name = [System.IO.Path]::GetFileNameWithoutExtension($file[0]) ; series = $series ; size = $file[1] ; time = $file[2] ; playable = [System.IO.Path]::GetExtension($file[0]) -eq '.mp4' }
			}
		}
	} finally { $sha256.Dispose() }
	# 同じ日時の番組も、いつも同じ順に並べる(並び順だけが変わって、画面が一覧を受け取り直すのを防ぐ)
	$items = @($videos | Sort-Object -Property @{ Expression = 'time' ; Descending = $true }, 'id')
	$json = [System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $items -Depth 3 -Compress))
	$sha256 = [System.Security.Cryptography.SHA256]::Create()
	try { $version = [BitConverter]::ToString($sha256.ComputeHash($json), 0, 8).Replace('-', '').ToLowerInvariant() } finally { $sha256.Dispose() }
	$memory = [System.IO.MemoryStream]::new()
	$gzip = [System.IO.Compression.GZipStream]::new($memory, [System.IO.Compression.CompressionLevel]::Optimal)
	try { $gzip.Write($json, 0, $json.Length) } finally { $gzip.Dispose() }
	$bytes = $memory.ToArray()

	if ($CachePath -ne '') {
		$tempPath = '{0}.tmp' -f $CachePath
		try {
			$cache = [Ordered]@{ format = 2 ; root = $rootText ; version = $version ; items = [Convert]::ToBase64String($bytes) ; paths = $paths ; full = $fullTime ; folders = $folders }
			[System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($CachePath)) | Out-Null
			# 先に、空のファイルを自分だけが読み書きできるようにしてから書く(Windowsでは、置き場所が、もともとユーザー専用)
			[System.IO.File]::WriteAllText($tempPath, '')
			if (!$IsWindows) {
				& chmod 600 $tempPath 2>$null
				if ($LASTEXITCODE -ne 0) { throw ('chmod failed: {0}' -f $tempPath) }
			}
			[System.IO.File]::WriteAllText($tempPath, (ConvertTo-Json -InputObject $cache -Depth 6 -Compress))
			# 途中で終了しても、壊れた一覧を残さないように、書き終えてから置き換える
			Move-Item -LiteralPath $tempPath -Destination $CachePath -Force -ErrorAction Stop
		} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	}
	return [PSCustomObject]@{ Version = $version ; Paths = $paths ; Bytes = $bytes }
}

#----------------------------------------------------------------------
# 番組の一覧の状態
#----------------------------------------------------------------------
function Get-WebVideoState {
	<#
		.SYNOPSIS
			番組の一覧の状態を返します。まだ一覧がなければ、作り始めます。

		.DESCRIPTION
			一覧は裏で作ります。起動して最初のときは、前に残した一覧を読み込んでから、いまのフォルダを探します。
			画面は、versionが変わったら一覧を受け取り直し、scanningが$falseになるまで、繰り返し確かめます。

		.PARAMETER Refresh
			もう一度探します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			scanning、hasFolder(番組を保存しているフォルダがあるかどうか)、version(一覧の番号。まだ一覧がなければ空文字列)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ([Switch]$Refresh)
	$isScanNeeded = $Refresh -or ($null -eq $script:webVideoIndex)
	$isFirst = $null -eq $script:webVideoIndex
	if (($null -ne $script:webVideoScan) -and $script:webVideoScan.Handle.IsCompleted) {
		$scan = $script:webVideoScan
		$script:webVideoScan = $null
		try { $index = $scan.PowerShell.EndInvoke($scan.Handle) | Select-Object -First 1 }
		finally { $scan.PowerShell.Dispose() }
		if ($null -ne $index) { $script:webVideoIndex = $index }
		# 残した一覧を読み込んだあとは、いまのフォルダを探して、新しくする
		$isScanNeeded = $scan.IsSaved
		$isFirst = $false
	}
	if (($null -eq $script:webVideoScan) -and $isScanNeeded) {
		$script:webVideoRoots = @(Get-WebVideoRoot)
		$arguments = @{ Root = $script:webVideoRoots ; CachePath = ((Get-WebInstanceFilePath) -replace 'gui-([0-9a-f]+)\.json\z', 'videos-$1.json') }
		if ($isFirst) { $arguments.Saved = $true }
		$script:webVideoScan = Start-WebBackground -Name 'New-WebVideoIndex', 'Find-WebVideoFile' -Arguments $arguments
		$script:webVideoScan | Add-Member -NotePropertyName 'IsSaved' -NotePropertyValue $isFirst
	}
	return [Ordered]@{
		scanning  = $null -ne $script:webVideoScan
		hasFolder = $script:webVideoRoots.Count -gt 0
		version   = if ($null -ne $script:webVideoIndex) { $script:webVideoIndex.Version } else { '' }
	}
}

#----------------------------------------------------------------------
# 番組の一覧の応答
#----------------------------------------------------------------------
function New-WebVideoListResponse {
	<#
		.SYNOPSIS
			番組の一覧(番号、名前、フォルダの名前、大きさ、日時、再生できるかどうか)を送る応答のオブジェクトを作ります。

		.DESCRIPTION
			回線が遅い端末に送っている間も、ほかの要求に応えられるように、番組と同じく、裏で動く処理から送ります。

		.OUTPUTS
			[PSCustomObject]
			応答のオブジェクト。まだ一覧がなければ404。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'オブジェクトを作るだけで、システムの状態は変更しない')]
	[OutputType([PSCustomObject])]
	Param ()
	if ($null -eq $script:webVideoIndex) { return (New-WebJsonResponse -Status 404 -Data @{ error = 'no list' }) }
	$bytes = $script:webVideoIndex.Bytes
	return (New-WebResponse -Headers @{ 'Content-Encoding' = 'gzip' } -Stream ([System.IO.MemoryStream]::new($bytes, $false)) -StreamLength $bytes.Length)
}

#endregion 番組の一覧

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 番組の送信

#----------------------------------------------------------------------
# 要求された範囲
#----------------------------------------------------------------------
function Get-WebByteRange {
	<#
		.SYNOPSIS
			要求のRangeヘッダーから、送る範囲を求めます。早送りや途中からの再生では、ブラウザーが、必要な範囲だけを要求してきます。

		.OUTPUTS
			[PSCustomObject]
			Status(200=全体、206=一部、416=範囲がファイルの外)、Offset(最初の位置)、Length(長さ)。
			読み取れない書き方と、複数の範囲の要求は、全体を送ります(HTTPの決まりで、サーバーは範囲の指定を無視してよい)。
	#>
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Range,
		[Parameter(Mandatory = $true)][Int64]$Size
	)
	$whole = [PSCustomObject]@{ Status = 200 ; Offset = [Int64]0 ; Length = $Size }
	if ($Range -notmatch '\Abytes=(\d{0,18})-(\d{0,18})\z') { return $whole }
	$first, $last = $Matches[1], $Matches[2]
	if (($first -eq '') -and ($last -eq '')) { return $whole }
	if ($first -eq '') {
		# 「-500」は、最後の500バイト
		$start = [Math]::Max([Int64]0, $Size - [Int64]$last)
		$end = $Size - 1
	} else {
		$start = [Int64]$first
		$end = if ($last -eq '') { $Size - 1 } else { [Math]::Min([Int64]$last, $Size - 1) }
		if (($last -ne '') -and ([Int64]$last -lt $start)) { return $whole }
	}
	if ($start -gt $end) { return [PSCustomObject]@{ Status = 416 ; Offset = [Int64]0 ; Length = [Int64]0 } }
	return [PSCustomObject]@{ Status = 206 ; Offset = $start ; Length = $end - $start + 1 }
}

#----------------------------------------------------------------------
# 番組のファイルの応答
#----------------------------------------------------------------------
function New-WebVideoResponse {
	<#
		.SYNOPSIS
			番組のファイル(または、その一部)を送る応答のオブジェクトを作ります。

		.DESCRIPTION
			番組は、一覧の番号で指定します。ファイルの場所は受け取らないので、一覧にないファイルは送りません。

		.PARAMETER Id
			一覧の番号。

		.PARAMETER Range
			要求のRangeヘッダー。

		.PARAMETER IfRange
			要求のIf-Rangeヘッダー。前に送ったときからファイルが変わっていれば、範囲の指定を無視して、全体を送ります。

		.OUTPUTS
			[PSCustomObject]
			応答のオブジェクト。ファイルが無ければ404。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '読み取り専用でファイルを開くだけで、システムの状態は変更しない')]
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Id,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Range = '',
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$IfRange = ''
	)
	$path = if ($null -ne $script:webVideoIndex) { [String]$script:webVideoIndex.Paths[$Id] } else { '' }
	if ($path -eq '') { return (New-WebTextResponse -Status 404 -Text 'Not Found') }
	try {
		# 再生している間も、番組の移動や削除ができるように、ほかの処理の読み書きと削除を許して開く
		$stream = [System.IO.FileStream]::new($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read,
			([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete), 1, [System.IO.FileOptions]::Asynchronous)
	} catch [System.IO.IOException], [System.UnauthorizedAccessException] {
		# 一覧を作ったあとに、移動や削除されたとき
		Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
		return (New-WebTextResponse -Status 404 -Text 'Not Found')
	}
	try {
		$size = $stream.Length
		$etag = '"{0:x}-{1:x}"' -f $size, [System.IO.File]::GetLastWriteTimeUtc($path).Ticks
		$part = Get-WebByteRange -Range $(if ($IfRange -and ($IfRange -cne $etag)) { '' } else { $Range }) -Size $size
		$headers = @{ 'Accept-Ranges' = 'bytes' ; 'ETag' = $etag }
		if ($part.Status -eq 416) {
			$stream.Dispose()
			$headers['Content-Range'] = 'bytes */{0}' -f $size
			return (New-WebResponse -Status 416 -ContentType 'text/plain; charset=utf-8' -Headers $headers)
		}
		if ($part.Status -eq 206) { $headers['Content-Range'] = 'bytes {0}-{1}/{2}' -f $part.Offset, ($part.Offset + $part.Length - 1), $size }
		$stream.Position = $part.Offset
		return (New-WebResponse -Status $part.Status -ContentType $(if ([System.IO.Path]::GetExtension($path) -eq '.mp4') { 'video/mp4' } else { 'video/mp2t' }) -Headers $headers -Stream $stream -StreamLength $part.Length)
	} catch { $stream.Dispose() ; throw }
}

#----------------------------------------------------------------------
# 送信を引き受ける処理(別の実行空間で動かす)
#----------------------------------------------------------------------
function Invoke-WebStreamPump {
	<#
		.SYNOPSIS
			渡されたファイルを、少しずつ読んで、ブラウザーに送ります。Stopが$trueになるまで続けます。

		.DESCRIPTION
			ブラウザーは、先読みが十分になると受け取りを止めるので、1つの送信が何十分も続くことがあります。
			読み書きの終わりを待つ間に、ほかの送信を進めるので、同時に何本再生しても、1つの処理で足ります。

		.PARAMETER Shared
			Queue(送るもの)、Signal(送るものが増えた合図)、Stop(終わるかどうか)を持つ、共有の入れ物。

		.PARAMETER ChunkBytes
			1回に読む大きさ。

		.PARAMETER IdleSec
			ブラウザーが受け取らないまま、この秒数がたった送信は、打ち切ります(一時停止のまま放置されたときなど。再生を続けると、ブラウザーか画面が、続きから要求し直します)。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][Hashtable]$Shared,
		[Parameter(Mandatory = $false)][Int]$ChunkBytes = 256KB,
		[Parameter(Mandatory = $false)][Int]$IdleSec = 1800
	)
	$active = [System.Collections.Generic.List[Object]]::new()
	$signal = $Shared.Signal.WaitAsync()
	try {
		while (!$Shared.Stop) {
			if ($signal.IsCompleted) { $signal = $Shared.Signal.WaitAsync() }
			$item = $null
			while ($Shared.Queue.TryDequeue([Ref]$item)) {
				$active.Add(@{ Context = $item.Context ; Stream = $item.Stream ; Remaining = [Int64]$item.Length ; Buffer = [Byte[]]::new($ChunkBytes) ; Task = $null ; IsWriting = $false ; Since = [DateTime]::UtcNow })
			}
			foreach ($item in $active.ToArray()) {
				$isFinished = $false
				try {
					if (($null -ne $item.Task) -and !$item.Task.IsCompleted) {
						if (([DateTime]::UtcNow - $item.Since).TotalSeconds -lt $IdleSec) { continue }
						throw 'idle'
					}
					$item.Since = [DateTime]::UtcNow
					if (($null -ne $item.Task) -and !$item.IsWriting) {
						# 読み終わった分を送る。途中でファイルが短くなったときは、打ち切る
						$readBytes = $item.Task.GetAwaiter().GetResult()
						if ($readBytes -le 0) { throw 'unexpected end of file' }
						$item.Remaining -= $readBytes
						$item.IsWriting = $true
						$item.Task = $item.Context.Response.OutputStream.WriteAsync($item.Buffer, 0, $readBytes)
						continue
					}
					if ($null -ne $item.Task) { $item.Task.GetAwaiter().GetResult() | Out-Null }
					if ($item.Remaining -gt 0) {
						$item.IsWriting = $false
						$item.Task = $item.Stream.ReadAsync($item.Buffer, 0, [Int][Math]::Min([Int64]$ChunkBytes, $item.Remaining))
						continue
					}
					$isFinished = $true
					$item.Context.Response.Close()
				} catch {
					# ブラウザーが、早送りや画面の切り替えで接続を切るのは、ふつうのこと
					if (!$isFinished) { try { $item.Context.Response.Abort() } catch { Write-Debug $_.Exception.Message } }
				}
				$item.Stream.Dispose()
				$active.Remove($item) | Out-Null
			}
			$tasks = [System.Threading.Tasks.Task[]](@($signal) + @($active.ToArray().ForEach({ $_.Task })))
			[System.Threading.Tasks.Task]::WaitAny($tasks, 1000) | Out-Null
		}
	} finally {
		$item = $null
		while ($Shared.Queue.TryDequeue([Ref]$item)) { $active.Add($item) }
		foreach ($item in $active) {
			try { $item.Context.Response.Abort() } catch { Write-Debug $_.Exception.Message }
			$item.Stream.Dispose()
		}
	}
}

#----------------------------------------------------------------------
# 送信を引き受ける処理に、ファイルを渡す
#----------------------------------------------------------------------
function Send-WebStream {
	<#
		.SYNOPSIS
			ファイルの送信を、裏で動く処理に渡します。まだ動いていなければ、始めます。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)]$Context,
		[Parameter(Mandatory = $true)]$Stream,
		[Parameter(Mandatory = $true)][Int64]$Length
	)
	if (($null -eq $script:webStreamPump) -or $script:webStreamPump.Handle.IsCompleted) {
		$script:webStreamShared = [Hashtable]::Synchronized(@{
				Queue  = [System.Collections.Concurrent.ConcurrentQueue[Object]]::new()
				Signal = [System.Threading.SemaphoreSlim]::new(0)
				Stop   = $false
			})
		$script:webStreamPump = Start-WebBackground -Name 'Invoke-WebStreamPump' -Arguments @{ Shared = $script:webStreamShared }
	}
	$script:webStreamShared.Queue.Enqueue([PSCustomObject]@{ Context = $Context ; Stream = $Stream ; Length = $Length })
	$script:webStreamShared.Signal.Release() | Out-Null
}

#----------------------------------------------------------------------
# 終了処理
#----------------------------------------------------------------------
function Stop-WebVideo {
	<#
		.SYNOPSIS
			番組の送信と、番組を探す処理を止めます。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'GUIの終了時にのみ呼び出す')]
	[OutputType([Void])]
	Param ()
	if ($null -ne $script:webStreamPump) {
		$script:webStreamShared.Stop = $true
		$script:webStreamShared.Signal.Release() | Out-Null
		$script:webStreamPump.Handle.AsyncWaitHandle.WaitOne(3000) | Out-Null
	}
	foreach ($background in $script:webStreamPump, $script:webVideoScan) {
		if ($null -eq $background) { continue }
		try { $background.PowerShell.Stop() ; $background.PowerShell.Dispose() }
		catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	}
	$script:webStreamPump = $null
	$script:webVideoScan = $null
}

#endregion 番組の送信
