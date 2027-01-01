###################################################################################
#
#		ブラウザー版GUIに、実行中のyoutube-dl・ffmpegを表示するための関数
#
###################################################################################
<#
	.SYNOPSIS
		TVerRecが使うyoutube-dl・ffmpeg・ffprobeの、実行中のプロセスを、親子関係と一緒に調べる関数を定義します。

	.DESCRIPTION
		このPCで動いているプロセスのうち、TVerRecが使うツール($script:ytdlPathなど)から起動されたものだけを対象にします。
		ほかのアプリが使っている同じ名前のツールは、対象にしません。

		コマンドラインには、認証情報やプロキシのパスワードが含まれることがあります。画面はほかの端末からも開けるため、
		コマンドラインそのものは画面に返さず、番組の名前など、表示に使う部分だけを取り出して返します。

	.NOTES
		このファイルは、gui_web.ps1から読み込まれます。読み込んだだけでは、何も実行しません。
		gui_web_functions.ps1を、先に読み込んでおく必要があります。
#>

Set-StrictMode -Version Latest

#----------------------------------------------------------------------
# プロセスの一覧の取得
#----------------------------------------------------------------------
function Get-WebProcessEntry {
	<#
		.SYNOPSIS
			このPCのプロセスの、ID・親のID・実行ファイル・コマンドラインを返します。

		.DESCRIPTION
			Linuxでは/procから、macOSではpsコマンドから、すべてのプロセスを取得します。
			Windowsでは、時間がかかるため、ツールと同じ名前のプロセスだけを取得します。

		.OUTPUTS
			[PSCustomObject[]]
			Id、ParentId、Path(実行ファイル。Windowsだけ。ほかのOSでは空文字列)、CommandLine。
	#>
	[OutputType([PSCustomObject[]])]
	Param ()
	if ($IsWindows) {
		$names = @($script:ytdlPath, $script:ffmpegPath, $script:ffprobePath).ForEach({ "Name='{0}'" -f [System.IO.Path]::GetFileName($_).Replace("'", "\'") })
		foreach ($process in @(Get-CimInstance -ClassName Win32_Process -Filter ($names -join ' OR ') -Property ProcessId, ParentProcessId, ExecutablePath, CommandLine)) {
			[PSCustomObject]@{ Id = [Int]$process.ProcessId ; ParentId = [Int]$process.ParentProcessId ; Path = [String]$process.ExecutablePath ; CommandLine = [String]$process.CommandLine }
		}
	} elseif ($IsLinux) {
		foreach ($processDir in [System.IO.Directory]::GetDirectories('/proc')) {
			$name = [System.IO.Path]::GetFileName($processDir)
			if ($name -notmatch '^\d+$') { continue }
			try {
				$commandLine = [System.IO.File]::ReadAllText(('{0}/cmdline' -f $processDir)).Replace([Char]0, ' ').Trim()
				$stat = [System.IO.File]::ReadAllText(('{0}/stat' -f $processDir))
			} catch { continue }	# 調べている間に終了したプロセスは、除く
			# statは「ID (名前) 状態 親のID …」。名前には空白やかっこが入ることがあるので、最後の「)」より後ろを読む
			if ($stat.Substring($stat.LastIndexOf(')') + 1) -notmatch '^\s+\S+\s+(\d+)') { continue }
			[PSCustomObject]@{ Id = [Int]$name ; ParentId = [Int]$Matches[1] ; Path = '' ; CommandLine = $commandLine }
		}
	} elseif ($IsMacOS) {
		# psは、文字コードの設定がないと日本語を記号に置き換えるので、指定して実行する。-ww は、長いコマンドラインを途中で切らないための指定
		foreach ($psLine in @(& '/usr/bin/env' 'LC_ALL=en_US.UTF-8' '/bin/ps' -axww -o 'pid=' -o 'ppid=' -o 'args=' 2>$null)) {
			if ([String]$psLine -match '^\s*(\d+)\s+(\d+)\s+(.*)$') { [PSCustomObject]@{ Id = [Int]$Matches[1] ; ParentId = [Int]$Matches[2] ; Path = '' ; CommandLine = $Matches[3].Trim() } }
		}
	}
}

#----------------------------------------------------------------------
# プロセスが、どのツールのものかの判定
#----------------------------------------------------------------------
function Get-WebProcessToolName {
	<#
		.SYNOPSIS
			プロセスが、TVerRecが使うツールから起動されたものなら、ツールの名前(yt-dlp、ffmpeg、ffprobe)を返します。

		.DESCRIPTION
			yt-dlpの引数にはffmpegのパスが含まれるので、コマンドラインの先頭だけを調べます。
			Pythonのスクリプトとして動くyt-dlpは、「python3 ツールのパス …」の形も対象にします。

		.PARAMETER Entry
			Get-WebProcessEntryが返すプロセス。

		.OUTPUTS
			[String]
			ツールの名前。ツールでなければ、空文字列。
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$Entry)
	foreach ($toolPath in $script:ytdlPath, $script:ffmpegPath, $script:ffprobePath) {
		if (!$toolPath) { continue }
		$fullPath = [System.IO.Path]::GetFullPath($toolPath)
		$isTool = if ($Entry.Path) { $Entry.Path -eq $fullPath }
		else {
			$pattern = '{0}(?:{1}|{2})(?:\s|$)' -f $(if ($toolPath -eq $script:ytdlPath) { '^(?:\S*python\S*\s+)?' } else { '^' }), [Regex]::Escape($toolPath), [Regex]::Escape($fullPath)
			$Entry.CommandLine -match $pattern
		}
		if ($isTool) { return [System.IO.Path]::GetFileNameWithoutExtension($toolPath) }
	}
	return ''
}

#----------------------------------------------------------------------
# プロセスが扱っている番組・ファイル
#----------------------------------------------------------------------
function Get-WebProcessTarget {
	<#
		.SYNOPSIS
			コマンドラインから、扱っている番組やファイルの名前だけを取り出します。

		.DESCRIPTION
			TVerの番組は、ダウンロードを始めたときに記録した番組のファイル名(なければエピソードID)、
			TVer以外の動画は、サイトの名前だけを返します(URLに認証情報が含まれることがあるため)。
			ffmpeg・ffprobeは、最初に出てくる動画などのファイルの名前を、フォルダを除いて返します。
			取り出せなければ、空文字列を返します。コマンドラインの、ほかの部分は返しません。

		.PARAMETER CommandLine
			プロセスのコマンドライン。

		.PARAMETER IsYtdl
			youtube-dlのプロセスかどうか。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$CommandLine,
		[Parameter(Mandatory = $true)][Boolean]$IsYtdl
	)
	if ($IsYtdl) {
		if ($CommandLine -match '\shttps://tver\.jp/episodes/(\w+)') {
			$episodeId = $Matches[1]
			$title = ''
			if ($script:webProgress.Titles.TryGetValue($episodeId, [Ref]$title)) { return $title }
			return $episodeId
		}
		# TVer以外の動画のURLは、--outputの直前にある(プロキシのURLなどと間違えない)
		$uri = $null
		if (($CommandLine -match '\s"?(https?://[^\s"]+)"?\s+--output\s') -and [Uri]::TryCreate($Matches[1], [UriKind]::Absolute, [Ref]$uri)) { return $uri.Host }
		return ''
	}
	# パスの区切りから拡張子までで、後ろが次の引数か行末のもの(「?」などが続くURLは、当てはまらない)
	$pattern = '[/\\]((?:(?!\s--?[a-z])[^/\\"])+\.(?:mp4|ts|mkv|webm|m4a|m4v|mov|srt|vtt|jpe?g|png|webp))(?="?(?:\s+"?-|\s*$))'
	# macOSでは、濁点が分かれた形(NFD)で届くことがあるので、1文字にまとめる
	if ($CommandLine -match $pattern) { return $Matches[1].Normalize() }
	return ''
}

#----------------------------------------------------------------------
# ダウンロード中のファイルの大きさ
#----------------------------------------------------------------------
function Get-WebDownloadSize {
	<#
		.SYNOPSIS
			作業フォルダにある、yt-dlpがダウンロードしている途中のファイルの大きさを、番組ごとに合計して返します。

		.DESCRIPTION
			対象は「番組.mp4.part」と、分割してダウンロードしている「番組.mp4.part-Frag12」「番組.mp4.part-Frag12.part」です。
			ダウンロードが終わったファイルや、後処理のffmpegが書き込むファイルは、ダウンロードの速度と関係がないので数えません。
			作業フォルダが共有フォルダにあると、1つのファイルの大きさを調べるだけでも時間がかかり、分割したファイルは数百個になることがあります。
			ダウンロードの終わった分割ファイル(Frag12)は大きさが変わらないので、1度だけ調べます。
			別の実行空間で動かすので(Start-WebBackground)、この中では、ほかの関数や変数を使いません。

		.PARAMETER Path
			作業フォルダ。

		.PARAMETER Known
			調べ終わった分割ファイルの大きさ(キーはファイル名)。次に調べるときに使えるように、この中で書き換えます。

		.OUTPUTS
			[Hashtable]
			At(調べ始めた日時。UTC)、Seconds(かかった秒数)、Sizes(番組ごとの大きさ)。
			Sizesのキーは、ファイル名の最初の「.」より前(TVerの番組ではエピソードID)。値は、Bytes(大きさの合計)と、Parts(ダウンロード中の本体のファイルの名前。映像と音声の切り替わりを見分けるために使う)。
	#>
	[OutputType([Hashtable])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Path,
		[Parameter(Mandatory = $false)][Hashtable]$Known = @{}
	)
	$watch = [System.Diagnostics.Stopwatch]::StartNew()
	# * 分割ファイルの一覧は調べ始めの時点のものなので、日時もそのときにする。終わりの日時にすると、調べる時間が延びた分だけ、速度が低く計算される
	$at = [DateTime]::UtcNow
	$sizes = @{}
	$found = @{}
	# * ファイルの情報を一覧と一緒に受け取ると、すべてのファイルの大きさを調べてしまうので、名前だけを受け取る
	$files = if ($Path -and [System.IO.Directory]::Exists($Path)) { [System.IO.Directory]::GetFiles($Path, '*.part*') } else { @() }
	foreach ($file in $files) {
		$name = [System.IO.Path]::GetFileName($file)
		if ($name -notmatch '^([^.]+)\..*?\.part(-Frag\d+(\.part)?)?$') { continue }
		$key = $Matches[1]
		$isMain = !$Matches.ContainsKey(2)
		$isFinished = !$isMain -and !$Matches.ContainsKey(3)
		try {
			if ($isFinished -and $Known.ContainsKey($name)) { $length = $Known[$name] }
			elseif ($isMain -and $IsWindows) {
				# * Windowsのファイルの一覧にある大きさは、書き込み中のファイルでは古いままになるので、開いて調べる。yt-dlpが名前を変えたり消したりできるように、すべての共有を許可する
				$stream = [System.IO.FileStream]::new($file, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
				try { $length = $stream.Length } finally { $stream.Dispose() }
			} else { $length = [System.IO.FileInfo]::new($file).Length }
		} catch { continue }	# 調べている間になくなったファイルは、除く
		if ($isFinished) { $found[$name] = $length }
		if (!$sizes.ContainsKey($key)) { $sizes[$key] = @{ Bytes = [Int64]0 ; Parts = @() } }
		$sizes[$key].Bytes += $length
		if ($isMain) { $sizes[$key].Parts += $name }
	}
	$Known.Clear()
	foreach ($name in $found.Keys) { $Known[$name] = $found[$name] }
	return @{ At = $at ; Seconds = $watch.Elapsed.TotalSeconds ; Sizes = $sizes }
}

#----------------------------------------------------------------------
# 速度の計算
#----------------------------------------------------------------------
function Update-WebDownloadRate {
	<#
		.SYNOPSIS
			調べた大きさを記録に加えて、番組ごとの速度を計算し直します。

		.DESCRIPTION
			書き込みはまとめて行われ、短い時間では値が大きく揺れるので、約10秒の平均にします。
			作業フォルダが遅く、前に調べてから12秒を過ぎているときは、前回からの平均にします。

		.PARAMETER Result
			Get-WebDownloadSizeの結果。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '記録を書き換えるだけで、システムの状態は変更しない')]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][Hashtable]$Result)
	$holder = $script:webDownloadRate
	$samples = @{}
	$rates = @{}
	foreach ($key in $Result.Sizes.Keys) {
		$size = $Result.Sizes[$key]
		$list = [System.Collections.Generic.List[Object]]::new()
		if ($holder.Samples.ContainsKey($key)) {
			# 本体のファイルがなくなっていたら、映像から音声に移ったところなので、計算をやり直す。画面を閉じていた間の古い記録も使わない
			$usable = @($holder.Samples[$key].Where({ (($Result.At - $_.At).TotalSeconds -le 120) -and !@($_.Parts).Where({ $_ -cnotin $size.Parts }) }))
			$recent = @($usable.Where({ ($Result.At - $_.At).TotalSeconds -le 12 }))
			foreach ($sample in $(if ($recent.Count -gt 0) { $recent } else { $usable | Select-Object -Last 1 })) { $list.Add($sample) }
		}
		$list.Add(@{ At = $Result.At ; Bytes = $size.Bytes ; Parts = $size.Parts })
		$samples[$key] = $list
		$seconds = ($Result.At - $list[0].At).TotalSeconds
		$rates[$key] = if ($seconds -gt 0) { [Math]::Max(0, ($size.Bytes - $list[0].Bytes) * 8 / $seconds) } else { $null }
	}
	$holder.Samples = $samples
	$holder.Rates = $rates
}

#----------------------------------------------------------------------
# 番組ごとのダウンロードの速度
#----------------------------------------------------------------------
function Get-WebDownloadRate {
	<#
		.SYNOPSIS
			ダウンロード中の番組ごとの速度を、ファイルの大きさの増え方から計算して返します。

		.DESCRIPTION
			yt-dlpの画面の出力は、ウィンドウを表示する設定(Windows)では読み取れないため、作業フォルダのファイルを調べます。
			共有フォルダなどでは、調べるのに何十秒もかかることがあるため、裏で調べ、画面を待たせません。終わるまでは、前に計算した速度を返します。
			画面は1秒ごとに状態を取りに来るので、調べるのは2秒に1回にします。時間がかかるときは、作業フォルダの負担にならないように、かかった時間と同じだけ間隔をあけます。

		.OUTPUTS
			[Hashtable]
			キーは、Get-WebDownloadSizeのSizesと同じ。値は、1秒あたりのビット数。調べ始めたばかりで、まだ計算できない番組は$null。
	#>
	[OutputType([Hashtable])]
	Param ()
	$holder = $script:webDownloadRate
	$now = [DateTime]::UtcNow
	if (($null -ne $holder.Background) -and $holder.Background.Handle.IsCompleted) {
		$background = $holder.Background
		$holder.Background = $null
		$holder.NextAt = $now.AddSeconds(2)
		try {
			$result = $background.PowerShell.EndInvoke($background.Handle) | Select-Object -First 1
			Update-WebDownloadRate -Result $result
			$holder.NextAt = $now.AddSeconds([Math]::Max(2, $result.Seconds))
		} catch { Write-Debug ('作業フォルダを調べられませんでした: {0}' -f $_.Exception.Message) ; $holder.Rates = @{} }
		finally { $background.PowerShell.Dispose() }
	}
	if (($null -eq $holder.Background) -and ($now -ge $holder.NextAt)) {
		$holder.StartedAt = $now
		$holder.Background = Start-WebBackground -Name 'Get-WebDownloadSize' -Arguments @{ Path = [String](Get-Variable -Name downloadWorkDir -Scope Script -ValueOnly -ErrorAction SilentlyContinue) ; Known = $holder.Known }
	}
	# 調べている途中で長く止まったら(共有フォルダにつながらないときなど)、古い速度を出し続けない
	if (($null -ne $holder.Background) -and (($now - $holder.StartedAt).TotalSeconds -gt 120)) { return @{} }
	return $holder.Rates
}

#----------------------------------------------------------------------
# ダウンロードの速度の合計
#----------------------------------------------------------------------
function Get-WebDownloadSpeedData {
	<#
		.SYNOPSIS
			この画面で実行中の処理がダウンロードしている番組の、速度の合計と本数を返します。

		.DESCRIPTION
			作業フォルダを複数のPCで共有していても、ほかのPCの分や、前に途中で止まった番組を数えないように、この処理でダウンロードを始めた番組だけを合計します。
			個別ダウンロードでは、TVer以外の動画(ファイル名が動画の題名になる)も合計に入れます。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			bps(1秒あたりのビット数)、count(ダウンロード中の本数)。実行中でないとき、ダウンロード中の番組がないとき、まだ計算できないときは、$null。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	if (!$script:webRunning -or $script:webForceStopRequested) { return $null }
	$rates = Get-WebDownloadRate
	$isSingle = $script:webRunning -eq 'btnSingle'
	$values = @($rates.Keys.Where({ ($null -ne $rates[$_]) -and ($script:webProgress.Titles.ContainsKey($_) -or ($isSingle -and ($_ -cnotmatch '^ep[a-z0-9]{8,}$'))) }).ForEach({ $rates[$_] }))
	if ($values.Count -eq 0) { return $null }
	return [Ordered]@{ bps = [Int64]($values | Measure-Object -Sum).Sum ; count = $values.Count }
}

#----------------------------------------------------------------------
# 画面に返すプロセスの一覧
#----------------------------------------------------------------------
function Get-WebProcessData {
	<#
		.SYNOPSIS
			実行中のyoutube-dl・ffmpeg・ffprobeを、親子関係と一緒に返します。

		.DESCRIPTION
			親は、親をたどって最初に見つかるツールのプロセスです。
			Pythonを内蔵したyt-dlpは、1回の実行で2つのプロセス(親子)になるので、1つにまとめて、親のほうを返します。
			複数の画面から続けて要求されても調べ直しすぎないよう、2秒間は、前の結果を返します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			id(このGUIのプロセスID)と、processes。processesの1件は、id、parent(親のツールのID。なければ0)、
			name(ツールの名前)、target(番組やファイルの名前)、seconds(起動してからの秒数)、own(このGUIから起動されたか)、
			bps(TVerの番組をダウンロードしている速度。1秒あたりのビット数。ダウンロード中でなければ$null)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	if (($null -ne $script:webProcessCache) -and (([DateTime]::UtcNow - $script:webProcessCache.At).TotalSeconds -lt 2)) { return $script:webProcessCache.Data }
	$entries = @{}
	$tools = @{}
	foreach ($entry in @(Get-WebProcessEntry)) {
		$entries[$entry.Id] = $entry
		$toolName = Get-WebProcessToolName -Entry $entry
		if ($toolName) { $tools[$entry.Id] = $toolName }
	}
	$ytdlName = [System.IO.Path]::GetFileNameWithoutExtension($script:ytdlPath)
	$parents = @{}
	$owned = @{}
	foreach ($id in $tools.Keys) {
		$parents[$id] = 0
		$owned[$id] = $false
		$ancestorId = $entries[$id].ParentId
		# たどった回数の上限は、調べている間にIDが使い回されて、親子が輪になったときのため
		for ($i = 0 ; $i -lt 50 ; $i++) {
			if ($ancestorId -eq $PID) { $owned[$id] = $true ; break }
			if (($parents[$id] -eq 0) -and $tools.ContainsKey($ancestorId)) { $parents[$id] = $ancestorId }
			if (!$entries.ContainsKey($ancestorId)) { break }
			$ancestorId = $entries[$ancestorId].ParentId
		}
	}
	# yt-dlpが起動したyt-dlpは、同じ1回の実行なので、親のほうにまとめる
	$isInner = { Param ($Id) ($tools[$Id] -eq $ytdlName) -and ($parents[$Id] -ne 0) -and ($tools[$parents[$Id]] -eq $ytdlName) }
	$rates = if ($tools.Values -contains $ytdlName) { Get-WebDownloadRate } else { @{} }
	$processes = foreach ($id in @($tools.Keys | Sort-Object)) {
		if (& $isInner $id) { continue }
		$parentId = $parents[$id]
		if (($parentId -ne 0) -and (& $isInner $parentId)) { $parentId = $parents[$parentId] }
		try { $startTime = [System.Diagnostics.Process]::GetProcessById($id).StartTime }
		catch { continue }	# 調べている間に終了したプロセスは、除く
		[Ordered]@{
			id      = $id
			parent  = $parentId
			name    = $tools[$id]
			target  = Get-WebProcessTarget -CommandLine $entries[$id].CommandLine -IsYtdl ($tools[$id] -eq $ytdlName)
			seconds = [Math]::Max(0, [Int]([DateTime]::Now - $startTime).TotalSeconds)
			own     = $owned[$id]
			bps     = if (($tools[$id] -eq $ytdlName) -and ($entries[$id].CommandLine -match '\shttps://tver\.jp/episodes/(\w+)') -and ($null -ne $rates[$Matches[1]])) { [Int64]$rates[$Matches[1]] } else { $null }
		}
	}
	$data = [Ordered]@{ id = $PID ; processes = @($processes) }
	$script:webProcessCache = @{ At = [DateTime]::UtcNow ; Data = $data }
	return $data
}
