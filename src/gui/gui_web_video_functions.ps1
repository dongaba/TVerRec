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
		3. 番組の長さと説明文
		4. 番組を見た記録
		5. 番組のファイルの送信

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
					# 名前は見えるのに開けないファイルは、大きさを-1にする(画面で、再生できないことを知らせる)
					try { $files.Add(@($entry.Name, $(if ($entry.Exists) { $entry.Length } else { -1 }), [DateTimeOffset]::new($entry.LastWriteTimeUtc).ToUnixTimeMilliseconds())) } catch { continue }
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
			Version(一覧の中身から作った番号)、Paths(番組の番号と、ファイルの場所)、Bytes(画面に送る一覧。gzipで圧縮したJSON)、
			Sizes(番組の番号と、ファイルの大きさ)、Order(番組の番号を、一覧と同じ順に並べたもの)。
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
			if (($cache['format'] -ne 3) -or ($cache['root'] -cne $rootText) -or ($cache['folders'] -isnot [System.Collections.IDictionary])) { $cache = $null }
		}
	} catch {
		# 壊れていれば使わない。探し終わったときに、作り直される
		Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
		$cache = $null
	}

	if ($Saved) {
		if ($null -eq $cache) { return }
		return [PSCustomObject]@{ Version = [String]$cache['version'] ; Paths = $cache['paths'] ; Bytes = [Convert]::FromBase64String([String]$cache['items']) ; Sizes = $cache['sizes'] ; Order = $cache['order'] }
	}

	# 同じ名前のまま中身が変わったファイルは、フォルダの日時では分からないので、週に1度は、すべて調べ直す
	$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
	$isReusable = ($null -ne $cache) -and ([Math]::Abs($now - $cache['full']) -lt 7 * 86400)
	$fullTime = if ($isReusable) { $cache['full'] } else { $now }
	$folders = Find-WebVideoFile -Root $Root -Known $(if ($isReusable) { $cache['folders'] } else { @{} })

	$paths = @{}
	$sizes = @{}
	$rootPaths = @($Root.ForEach({ [System.IO.Path]::TrimEndingDirectorySeparator($_) }))
	$sha256 = [System.Security.Cryptography.SHA256]::Create()
	try {
		$videos = foreach ($folderPath in $folders.Keys) {
			$series = if ($folderPath -cin $rootPaths) { '' } else { [System.IO.Path]::GetFileName($folderPath) }
			# 保存先が入れ子になっているときは、内側の保存先の番組として扱う
			$place = -1
			for ($i = 0 ; $i -lt $rootPaths.Count ; $i++) {
				if ((($folderPath -ceq $rootPaths[$i]) -or $folderPath.StartsWith([System.IO.Path]::Join($rootPaths[$i], [String][System.IO.Path]::DirectorySeparatorChar), [StringComparison]::Ordinal)) -and
					(($place -lt 0) -or ($rootPaths[$i].Length -gt $rootPaths[$place].Length))) { $place = $i }
			}
			# 番組のフォルダを分けているフォルダ(ジャンルや年など)。保存先のすぐ下にあるもの。分けていなければ、空文字列
			$group = if ($place -ge 0) { [System.IO.Path]::GetRelativePath($rootPaths[$place], $folderPath).Split([System.IO.Path]::DirectorySeparatorChar) } else { @() }
			$group = if (@($group).Count -ge 2) { @($group)[0] } else { '' }
			foreach ($file in $folders[$folderPath]['files']) {
				$path = [System.IO.Path]::Combine($folderPath, $file[0])
				$id = [BitConverter]::ToString($sha256.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($path)), 0, 8).Replace('-', '').ToLowerInvariant()
				$paths[$id] = $path
				$sizes[$id] = $file[1]
				[PSCustomObject]@{ id = $id ; place = $place ; group = $group ; name = [System.IO.Path]::GetFileNameWithoutExtension($file[0]) ; series = $series ; size = $file[1] ; time = $file[2] ; playable = ($file[1] -ge 0) -and ([System.IO.Path]::GetExtension($file[0]) -eq '.mp4') }
			}
		}
	} finally { $sha256.Dispose() }
	# 同じ日時の番組も、いつも同じ順に並べる(並び順だけが変わって、画面が一覧を受け取り直すのを防ぐ)
	$items = @($videos | Sort-Object -Property @{ Expression = 'time' ; Descending = $true }, 'id')
	$order = [String[]]@($items.ForEach({ $_.id }))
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
			$cache = [Ordered]@{ format = 3 ; root = $rootText ; version = $version ; items = [Convert]::ToBase64String($bytes) ; paths = $paths ; sizes = $sizes ; order = $order ; full = $fullTime ; folders = $folders }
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
	return [PSCustomObject]@{ Version = $version ; Paths = $paths ; Bytes = $bytes ; Sizes = $sizes ; Order = $order }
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
			scanning、hasFolder(番組を保存しているフォルダがあるかどうか)、places(保存先の名前)、version(一覧の番号。まだ一覧がなければ空文字列)、
			detailed(長さと説明文を調べ終わった番組の数。すべて終わっていれば-1)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ([Switch]$Refresh)
	$isScanNeeded = $Refresh -or ($null -eq $script:webVideoIndex)
	$isFirst = $null -eq $script:webVideoIndex
	if ($isFirst -and ($null -eq $script:webVideoScan)) { Compress-WebWatchRecord }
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
	Start-WebVideoDetail
	return [Ordered]@{
		scanning  = $null -ne $script:webVideoScan
		hasFolder = $script:webVideoRoots.Count -gt 0
		# 絞り込みに使う、保存先の名前。同じ名前のフォルダがあれば、場所で見分ける
		places    = @($script:webVideoRoots.ForEach({
					$name = [System.IO.Path]::GetFileName([System.IO.Path]::TrimEndingDirectorySeparator($_))
					if (($name -eq '') -or (@($script:webVideoRoots.Where({ [System.IO.Path]::GetFileName([System.IO.Path]::TrimEndingDirectorySeparator($_)) -eq $name })).Count -gt 1)) { $_ } else { $name }
				}))
		version   = if ($null -ne $script:webVideoIndex) { $script:webVideoIndex.Version } else { '' }
		# 長さと説明文を調べ終わった番組の数。調べ終わっていれば-1
		detailed  = if ($script:webVideoDetail.Shared.IsDone) { -1 } else { $script:webVideoDetail.Shared.Checked }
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
#region 番組の長さと説明文

#----------------------------------------------------------------------
# mp4のファイルの情報
#----------------------------------------------------------------------
function Read-WebVideoDetail {
	<#
		.SYNOPSIS
			mp4のファイルから、番組の長さ、放送日の年、説明文を読みます。

		.DESCRIPTION
			ffprobeを番組の数だけ起動すると時間がかかるので、必要なところだけを直接読みます。
			mp4は、「大きさ、名前、中身」のかたまり(ボックス)が並んだ形で、中身がまたボックスの並びになっているものがあります。
			長さは moov/mvhd、説明文などは moov/udta/meta/ilst にあります(yt-dlpとffmpegが書き込みます)。

		.PARAMETER Path
			ファイルのパス。

		.OUTPUTS
			[Object[]]
			長さ(秒。分からなければ0)、放送日の年(分からなければ0)、説明文(なければ空文字列)。
	#>
	[OutputType([Object[]])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	$seconds = 0 ; $year = 0 ; $text = ''
	# 動画の本体は読まないので、先読みを小さくする
	$stream = [System.IO.FileStream]::new($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete, 4096)
	try {
		$reader = [System.IO.BinaryReader]::new($stream)
		$readNumber = { Param ($Count) $bytes = $reader.ReadBytes($Count) ; if ($bytes.Length -lt $Count) { throw 'unexpected end of file' } ; [Array]::Reverse($bytes) ; if ($Count -eq 8) { [BitConverter]::ToUInt64($bytes, 0) } else { [BitConverter]::ToUInt32($bytes, 0) } }
		$boxes = [System.Collections.Generic.Stack[Object]]::new()
		$boxes.Push(@('', 0L, $stream.Length))
		while ($boxes.Count -gt 0) {
			$parent, $position, $end = $boxes.Pop()
			if ($position + 8 -gt $end) { continue }
			$stream.Position = $position
			[Int64]$size = & $readNumber 4
			$name = [System.Text.Encoding]::GetEncoding(28591).GetString($reader.ReadBytes(4))
			$start = $position + 8
			if ($size -eq 1) { $size = & $readNumber 8 ; $start += 8 } elseif ($size -eq 0) { $size = $end - $position }
			$next = $position + $size
			# 大きさが正しくなければ、その先は読まない
			if (($next -lt $start) -or ($next -gt $end)) { continue }
			# 情報の入っているmoovは1つだけなので、読み終えたら、その後ろの動画の本体は調べない
			if (($name -cne 'moov') -or ($parent -ne '')) { $boxes.Push(@($parent, $next, $end)) }
			switch -CaseSensitive ('{0}/{1}' -f $parent, $name) {
				'/moov' { $boxes.Push(@('moov', $start, $next)) ; break }
				'moov/udta' { $boxes.Push(@('udta', $start, $next)) ; break }
				'udta/meta' { $boxes.Push(@('meta', ($start + 4), $next)) ; break }
				'meta/ilst' { $boxes.Push(@('ilst', $start, $next)) ; break }
				'moov/mvhd' {
					$version = $reader.ReadByte()
					$stream.Position = $start + $(if ($version -eq 1) { 20 } else { 12 })
					$scale = & $readNumber 4
					$length = & $readNumber $(if ($version -eq 1) { 8 } else { 4 })
					if ($scale -gt 0) { $seconds = [Int][Math]::Min([Math]::Round($length / $scale), [Int]::MaxValue) }
					break
				}
				# 中身は、dataのボックス(大きさ、名前、種類、言語の16バイトの後ろに文字)
				{ $_ -cin 'ilst/desc', 'ilst/ldes', "ilst/$([Char]0xA9)day" } {
					if (($next - $start -le 16) -or ($next - $start -gt 65536)) { break }
					$stream.Position = $start + 16
					$value = [System.Text.Encoding]::UTF8.GetString($reader.ReadBytes($next - $start - 16)).Trim([Char]0, ' ')
					if ($name.EndsWith('day')) { if ($value -match '\A((?:19|20)[0-9]{2})') { $year = [Int]$Matches[1] } }
					elseif ($value.Length -gt $text.Length) { $text = $value }
					break
				}
			}
		}
	} finally { $stream.Dispose() }
	return @($seconds, $year, $text)
}

#----------------------------------------------------------------------
# 番組の長さと説明文を調べる(別の実行空間で動かす)
#----------------------------------------------------------------------
function Update-WebVideoDetail {
	<#
		.SYNOPSIS
			番組の長さと説明文を、新しい番組から順に調べます。調べた結果はファイルに残し、次からは読み直しません。

		.DESCRIPTION
			番組が何万本もあると、初めてのときは1時間以上かかります。1本ずつファイルに追記するので、途中で終了しても、続きから調べます。
			ファイルの名前と大きさで見分けるので、番組をほかのフォルダに移しても、調べ直しません。

		.PARAMETER Index
			番組の一覧(New-WebVideoIndexの結果)。

		.PARAMETER Path
			結果を残すファイル。1行に、大きさ、名前、長さ、年、説明文(タブ区切り)。

		.PARAMETER Known
			調べた結果(大きさと名前ごと)。

		.PARAMETER Found
			調べた結果(番組の番号ごと)。画面からの要求に答えるときに使います。検索用にそろえた文字も入れます。

		.PARAMETER Shared
			ほかの処理と共有する状態。Checked(調べ終わった数)、IsDone(終わったか)、Stop(止める合図)。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'GUIの中だけで使う情報を集めるだけで、システムの状態は変更しない')]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][PSCustomObject]$Index,
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][System.Collections.IDictionary]$Known,
		[Parameter(Mandatory = $true)][System.Collections.IDictionary]$Found,
		[Parameter(Mandatory = $true)][Hashtable]$Shared
	)
	# ダウンロードや再生の邪魔をしない
	[System.Threading.Thread]::CurrentThread.Priority = [System.Threading.ThreadPriority]::BelowNormal
	$writer = $null
	try {
		[System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($Path)) | Out-Null
		if (![System.IO.File]::Exists($Path)) {
			[System.IO.File]::WriteAllText($Path, '')
			if (!$IsWindows) { & chmod 600 $Path 2>$null }
		}
		if ($Known.Count -eq 0) {
			foreach ($line in [System.IO.File]::ReadLines($Path)) {
				$fields = $line.Split("`t")
				# 途中で終了して、書きかけになった行は使わない
				if ($fields.Length -eq 6) { $Known[$fields[0] + "`t" + $fields[1]] = @([Int]$fields[2], [Int]$fields[3], $fields[4]) }
			}
		}
		$writer = [System.IO.StreamWriter]::new($Path, $true)
		# 書きかけの行が残っていても、次の行とつながらないようにする
		$writer.WriteLine()
		$waiting = [System.Collections.Generic.List[Object]]::new()
		$add = {
			Param ($Id, $FilePath, $Detail)
			$folder = [System.IO.Path]::GetFileName([System.IO.Path]::GetDirectoryName($FilePath))
			$words = ('{0} {1} {2}' -f $folder, [System.IO.Path]::GetFileNameWithoutExtension($FilePath), $Detail[2]).Normalize([System.Text.NormalizationForm]::FormKC).ToLowerInvariant()
			$Found[$Id] = @($Detail[0], $Detail[1], $Detail[2], $words)
			$Shared.Checked++
		}
		# 前に調べた番組を、先に使えるようにする
		foreach ($id in $Index.Order) {
			if ($Shared.Stop) { return }
			$filePath = [String]$Index.Paths[$id]
			$key = '{0}{1}{2}' -f $Index.Sizes[$id], "`t", [System.IO.Path]::GetFileName($filePath).Normalize([System.Text.NormalizationForm]::FormC)
			if ($Known.ContainsKey($key)) { & $add $id $filePath $Known[$key] } else { $waiting.Add(@($id, $filePath, $key)) }
		}
		foreach ($item in $waiting) {
			if ($Shared.Stop) { return }
			$id, $filePath, $key = $item
			$detail = @(0, 0, '')
			if ([System.IO.Path]::GetExtension($filePath) -eq '.mp4') {
				try {
					$detail = Read-WebVideoDetail -Path $filePath
					$detail[2] = $detail[2] -replace '\s+', ' '
					$Known[$key] = $detail
					$writer.WriteLine(('{0}{1}{2}{1}{3}{1}{4}{1}' -f $key, "`t", $detail[0], $detail[1], $detail[2]))
					$writer.Flush()
				} catch {
					# 開けない番組や、いま書き込んでいる番組は残さない。次に一覧を作ったときに、もう一度調べる
					Write-Debug ('{0} - {1}' -f $filePath, $_.Exception.Message)
				}
			}
			& $add $id $filePath $detail
		}
		$Shared.IsDone = $true
	} catch {
		Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
		$Shared.IsDone = $true
	} finally { if ($null -ne $writer) { $writer.Dispose() } }
}

#----------------------------------------------------------------------
# 番組の長さと説明文を調べ始める
#----------------------------------------------------------------------
function Start-WebVideoDetail {
	<#
		.SYNOPSIS
			番組の一覧が新しくなっていれば、番組の長さと説明文を、裏で調べ始めます。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'GUIの中だけで使う処理を始めるだけで、システムの状態は変更しない')]
	[OutputType([Void])]
	Param ()
	$detail = $script:webVideoDetail
	if (($null -eq $script:webVideoIndex) -or ($detail.Version -ceq $script:webVideoIndex.Version)) { return }
	if ($null -ne $detail.Background) {
		# 前の一覧で調べている処理を止める。1本読む間だけかかるので、待たずに次の機会に始める
		$detail.Shared.Stop = $true
		if (!$detail.Background.Handle.IsCompleted) { return }
		$detail.Background.PowerShell.Dispose()
	}
	$detail.Version = $script:webVideoIndex.Version
	$detail.Found = [System.Collections.Concurrent.ConcurrentDictionary[String, Object]]::new()
	$detail.Shared = [Hashtable]::Synchronized(@{ Checked = 0 ; IsDone = $false ; Stop = $false })
	$detail.Background = Start-WebBackground -Name 'Update-WebVideoDetail', 'Read-WebVideoDetail' -Arguments @{
		Index  = $script:webVideoIndex
		Path   = (Get-WebInstanceFilePath) -replace 'gui-([0-9a-f]+)\.json\z', 'videos-$1.tsv'
		Known  = $detail.Known
		Found  = $detail.Found
		Shared = $detail.Shared
	}
}

#----------------------------------------------------------------------
# 番組の長さと放送日の年の応答
#----------------------------------------------------------------------
function New-WebVideoDetailResponse {
	<#
		.SYNOPSIS
			番組の番号ごとの、長さ(秒)と放送日の年を送る応答のオブジェクトを作ります。番組が多いので、gzipで圧縮します。

		.OUTPUTS
			[PSCustomObject]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'オブジェクトを作るだけで、システムの状態は変更しない')]
	[OutputType([PSCustomObject])]
	Param ()
	$json = [System.Text.StringBuilder]::new('{')
	foreach ($pair in $script:webVideoDetail.Found.GetEnumerator()) {
		if (($pair.Value[0] -eq 0) -and ($pair.Value[1] -eq 0)) { continue }
		if ($json.Length -gt 1) { $json.Append(',') | Out-Null }
		$json.Append('"').Append($pair.Key).Append('":[').Append($pair.Value[0]).Append(',').Append($pair.Value[1]).Append(']') | Out-Null
	}
	$bytes = [System.Text.Encoding]::UTF8.GetBytes($json.Append('}').ToString())
	$memory = [System.IO.MemoryStream]::new()
	$gzip = [System.IO.Compression.GZipStream]::new($memory, [System.IO.Compression.CompressionLevel]::Fastest)
	try { $gzip.Write($bytes, 0, $bytes.Length) } finally { $gzip.Dispose() }
	$bytes = $memory.ToArray()
	return (New-WebResponse -Headers @{ 'Content-Encoding' = 'gzip' } -Stream ([System.IO.MemoryStream]::new($bytes, $false)) -StreamLength $bytes.Length)
}

#----------------------------------------------------------------------
# 説明文も含めて探す
#----------------------------------------------------------------------
function Find-WebVideoText {
	<#
		.SYNOPSIS
			フォルダの名前、番組の名前、説明文のどこかに、すべての言葉が入っている番組の番号を返します。

		.DESCRIPTION
			説明文は、全部で何十MBにもなることがあるので、画面には送らず、ここで探します。

		.PARAMETER Text
			探す言葉。空白で区切ります。

		.OUTPUTS
			[String[]]
	#>
	[OutputType([String[]])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	$words = @($Text.Normalize([System.Text.NormalizationForm]::FormKC).ToLowerInvariant().Split([Char[]]$null, [System.StringSplitOptions]::RemoveEmptyEntries))
	if (($words.Count -eq 0) -or ($words.Count -gt 20)) { return @() }
	return @(foreach ($pair in $script:webVideoDetail.Found.GetEnumerator()) {
			$isFound = $true
			foreach ($word in $words) { if ($pair.Value[3].IndexOf($word, [StringComparison]::Ordinal) -lt 0) { $isFound = $false ; break } }
			if ($isFound) { $pair.Key }
		})
}

#endregion 番組の長さと説明文

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 番組を見た記録

#----------------------------------------------------------------------
# 記録の読み込み
#----------------------------------------------------------------------
function Get-WebWatchRecord {
	<#
		.SYNOPSIS
			番組を見た記録を、番組のファイルの名前(拡張子を除いたもの)ごとに返します。

		.DESCRIPTION
			記録は、TVerRecのフォルダ(db/watch_history.csv)に置くので、どの端末から見ても、続きから再生できます。
			場所ではなく名前で記録するので、番組を移動先に移動しても引き継がれます。
			ファイルには追記だけをするので、同じ番組の行は、最後の行を使います。
			ほかのPCで動くTVerRecも書くので、ファイルが変わっていれば読み直します。

		.OUTPUTS
			[Hashtable]
			番組の名前ごとに、at(見た位置。秒)、of(番組の長さ。秒)、done(最後まで見たかどうか)。
	#>
	[OutputType([Hashtable])]
	Param ()
	$file = [System.IO.FileInfo]::new($script:watchFilePath)
	if (!$file.Exists) { return @{} }
	$stamp = '{0}|{1}' -f $file.Length, $file.LastWriteTimeUtc.Ticks
	if ($script:webWatchStamp -ceq $stamp) { return $script:webWatch }
	$records = [Hashtable]::new([StringComparer]::Ordinal)
	$rows = @(Import-Csv -LiteralPath $script:watchFilePath -Encoding UTF8)
	foreach ($row in $rows) {
		if ([String]::IsNullOrEmpty($row.videoName)) { continue }
		if ($row.status -notin 'watching', 'watched') { $records.Remove($row.videoName) ; continue }
		$position = 0 ; $duration = 0
		[Int]::TryParse($row.position, [Ref]$position) | Out-Null
		[Int]::TryParse($row.duration, [Ref]$duration) | Out-Null
		$records[$row.videoName] = @{ at = $position ; of = $duration ; done = $row.status -eq 'watched' }
	}
	$script:webWatch = $records
	$script:webWatchStamp = $stamp
	return $records
}

#----------------------------------------------------------------------
# 記録の追記
#----------------------------------------------------------------------
function Save-WebWatchRecord {
	<#
		.SYNOPSIS
			番組を見た記録を追記します。

		.PARAMETER Data
			画面から届いた内容。id(一覧の番号)、status(watching=途中まで、watched=最後まで見た、none=記録を消す)、
			at(見た位置。秒)、of(番組の長さ。秒)。

		.OUTPUTS
			[Int]
			応答の状態コード。200=保存した、400=内容が正しくない、404=一覧にない番組、409=ほかの処理が書き込み中。
	#>
	[OutputType([Int])]
	Param ([Parameter(Mandatory = $true)][Hashtable]$Data)
	$path = if ($null -ne $script:webVideoIndex) { [String]$script:webVideoIndex.Paths[[String]$Data['id']] } else { '' }
	if ($path -eq '') { return 404 }
	$position = 0 ; $duration = 0
	if (([String]$Data['status'] -cnotin 'watching', 'watched', 'none') -or
		![Int]::TryParse([String]$Data['at'], [Ref]$position) -or ![Int]::TryParse([String]$Data['of'], [Ref]$duration) -or
		($position -lt 0) -or ($duration -lt 0)) { return 400 }
	if (!(Test-Path -LiteralPath $script:watchLockFilePath -PathType Leaf)) { New-Item -ItemType File -Path $script:watchLockFilePath -ErrorAction SilentlyContinue | Out-Null }
	if (!(Wait-WebFileLock -Path $script:watchLockFilePath -TimeoutSeconds 2)) { return 409 }
	try {
		[PSCustomObject]@{
			updateDate = [DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss', [CultureInfo]::InvariantCulture)
			# macOSのファイル名は、濁点が別の文字に分かれていることがあるので、そろえておく
			videoName  = [System.IO.Path]::GetFileNameWithoutExtension($path).Normalize([System.Text.NormalizationForm]::FormC)
			position   = $position
			duration   = $duration
			status     = [String]$Data['status']
		} | Add-CsvRecordWithRetry -Path $script:watchFilePath -MaxAttempts 2 -RetryDelaySeconds 0
	} finally { Unlock-File $script:watchLockFilePath | Out-Null }
	return 200
}

#----------------------------------------------------------------------
# 記録の整理
#----------------------------------------------------------------------
function Compress-WebWatchRecord {
	<#
		.SYNOPSIS
			番組を見た記録のうち、古くなった行を減らします(起動して、初めて番組を見る画面を開いたときに呼び出します)。

		.DESCRIPTION
			再生している間は少しずつ追記するので、番組ごとの最後の行だけを残します。できなくても、次の機会に行います。

		.PARAMETER MinRows
			これより行が少なければ、何もしません。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param ([Int]$MinRows = 2000)
	if (![System.IO.File]::Exists($script:watchFilePath) -or !(Test-Path -LiteralPath $script:watchLockFilePath -PathType Leaf)) { return }
	if (!(Wait-WebFileLock -Path $script:watchLockFilePath -TimeoutSeconds 0)) { return }
	$tempPath = '{0}.{1}.tmp' -f $script:watchFilePath, [Guid]::NewGuid().ToString('N')
	try {
		$rows = @(Import-Csv -LiteralPath $script:watchFilePath -Encoding UTF8)
		if ($rows.Count -lt $MinRows) { return }
		$last = [Ordered]@{}
		foreach ($row in $rows) { $last.Remove([String]$row.videoName) ; $last[[String]$row.videoName] = $row }
		$rest = @($last.Values.Where({ $_.status -in 'watching', 'watched' }))
		if (($rest.Count -eq 0) -or ($rest.Count * 2 -gt $rows.Count)) { return }
		$rest | Export-Csv -LiteralPath $tempPath -Encoding UTF8
		Move-TempFileOver -TempPath $tempPath -Path $script:watchFilePath
	} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	finally {
		Unlock-File $script:watchLockFilePath | Out-Null
		if ([System.IO.File]::Exists($tempPath)) { Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue }
	}
}

#endregion 番組を見た記録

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
			番組の送信と、番組を探す処理、長さと説明文を調べる処理を止めます。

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
	$script:webVideoDetail.Shared.Stop = $true
	foreach ($background in $script:webStreamPump, $script:webVideoScan, $script:webVideoDetail.Background) {
		if ($null -eq $background) { continue }
		try { $background.PowerShell.Stop() ; $background.PowerShell.Dispose() }
		catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
	}
	$script:webStreamPump = $null
	$script:webVideoScan = $null
	$script:webVideoDetail.Background = $null
}

#endregion 番組の送信
