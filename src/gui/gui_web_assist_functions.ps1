###################################################################################
#
#		ブラウザー版GUIの、AIの便利機能の関数
#
###################################################################################
<#
	.SYNOPSIS
		AI専用の窓口(gui_web_mcp_functions.ps1)から使う、1本だけの保存、見逃し防止、字幕の検索、片付け・除外・設定の提案の関数を定義します。

	.DESCRIPTION
		番組の削除、ダウンロード対象外リストへの追加、設定の変更は、AIにはできません。
		AIができるのは提案だけで、TVerRecの画面で利用者が確かめて「はい」と答えたときに、はじめて行います。

	.NOTES
		このファイルは、gui_web.ps1から読み込まれます。読み込んだだけでは、何も実行しません。
#>

Set-StrictMode -Version Latest

# 先に保存するよう頼める番組の数と、確認を待つ提案の数の上限
$script:webSaveMax = 20
$script:webProposalMax = 10
# 1回の字幕の検索にかける時間(秒)。この間、画面の応答が止まるので、短くする
$script:webSubtitleSearchSec = 4

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 番組を選んで保存

#----------------------------------------------------------------------
# 履歴にある番組
#----------------------------------------------------------------------
function Get-WebSavedEpisode {
	<#
		.SYNOPSIS
			ダウンロード履歴にあるエピソードIDを返します。履歴のファイルが変わっていなければ、前の結果を返します。

		.OUTPUTS
			[System.Collections.Generic.HashSet[String]]
	#>
	[OutputType([System.Collections.Generic.HashSet[String]])]
	Param ()
	$file = [System.IO.FileInfo]::new($script:histFilePath)
	$stamp = if ($file.Exists) { '{0}|{1}' -f $file.Length, $file.LastWriteTimeUtc.Ticks } else { '' }
	if (($null -eq $script:webSavedEpisode) -or ($script:webSavedEpisode.Stamp -cne $stamp)) {
		$ids = [System.Collections.Generic.HashSet[String]]::new([StringComparer]::OrdinalIgnoreCase)
		if ($file.Exists) {
			$stream = [System.IO.FileStream]::new($script:histFilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete)
			$reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::UTF8)
			try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
			foreach ($match in [Regex]::Matches($text, 'tver\.jp/episodes/(\w+)')) { $ids.Add($match.Groups[1].Value) | Out-Null }
		}
		$script:webSavedEpisode = @{ Stamp = $stamp ; Ids = $ids }
	}
	return , $script:webSavedEpisode.Ids
}

#----------------------------------------------------------------------
# TVerへの問い合わせ
#----------------------------------------------------------------------
function Get-WebTverResult {
	<#
		.SYNOPSIS
			TVerに問い合わせ、結果の一覧(contents)を返します。利用者の認証情報は使わず、匿名のトークンを使います。

		.PARAMETER Path
			問い合わせる内容(callSeriesSeasons/～など)。

		.OUTPUTS
			[Object[]]
			問い合わせに失敗したら、例外をスローします。
	#>
	[OutputType([Object[]])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	foreach ($attempt in 1, 2) {
		try {
			# トークンは使い回し、失敗したとき(期限切れなど)に1回だけ取り直す
			if (($attempt -eq 2) -or !(Get-Variable -Name 'platformToken' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)) { Get-Token }
			$uri = 'https://platform-api.tver.jp/service/api/v1/{0}?platform_uid={1}&platform_token={2}' -f $Path, $script:platformUID, $script:platformToken
			$response = Invoke-RestMethod -Uri $uri -Method 'GET' -Headers $script:commonHttpHeader -TimeoutSec 10
			return @(Get-JsonProperty $response @('result', 'contents')).Where({ $null -ne $_ })
		} catch { if ($attempt -eq 2) { throw } }
	}
}

function Format-WebTverTime {
	<#
		.SYNOPSIS
			配信が終わる日時(UNIX秒)を、日本時間の文字にします。分からなければ、$nullを返します。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowNull()]$UnixSeconds)
	if (!$UnixSeconds) { return $null }
	return [DateTimeOffset]::FromUnixTimeSeconds([Int64]$UnixSeconds).ToOffset([TimeSpan]::FromHours(9)).ToString('yyyy-MM-dd HH:mm')
}

#----------------------------------------------------------------------
# 番組の回の一覧
#----------------------------------------------------------------------
function Get-WebMcpEpisode {
	<#
		.SYNOPSIS
			TVerで配信中の、番組の回の一覧と、それぞれを保存してあるかどうかを返します。

		.PARAMETER Text
			番組のキーワード(series/～)か、番組のページのURL。

		.OUTPUTS
			[Object]
			調べられなければ、理由の文字列。
	#>
	[OutputType([Object])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	if ($Text -cnotmatch '\A(?:(?:https?://)?(?:www\.)?tver\.jp/(?:lp/)?)?series/(\w+)(?:[/?#]\S*)?\z') { return [String]$script:msg.McpEpisodeProgramInvalid }
	$seriesID = $Matches[1]
	$saved = Get-WebSavedEpisode
	$waiting = @($script:webSaveQueue.ToArray())
	try {
		# 期が多い番組でも、画面の応答を長く止めない
		$seasons = @((Get-WebTverResult -Path ('callSeriesSeasons/{0}' -f $seriesID)).Where({ $_.type -eq 'season' }) | Select-Object -First 4)
		$contents = @(foreach ($season in $seasons) { (Get-WebTverResult -Path ('callSeasonEpisodes/{0}' -f $season.content.id)).Where({ $_.type -eq 'episode' }) })
	} catch { return [String]$script:msg.WebKeywordSearchFailed }
	$items = @(foreach ($entry in ($contents | Select-Object -First 60)) {
			$id = [String](Get-JsonProperty $entry @('content', 'id'))
			[Ordered]@{
				episode = $id ; title = [String](Get-JsonProperty $entry @('content', 'title')) ; date = [String](Get-JsonProperty $entry @('content', 'broadcastDateLabel'))
				ends    = Format-WebTverTime -UnixSeconds (Get-JsonProperty $entry @('content', 'endAt'))
				saved   = $saved.Contains($id) ; waiting = $id -cin $waiting
			}
		})
	return [Ordered]@{
		program  = $(if ($contents.Count -gt 0) { [String](Get-JsonProperty $contents[0] @('content', 'seriesTitle')) } else { '' })
		episodes = $items
		more     = $contents.Count -gt $items.Count
	}
}

#----------------------------------------------------------------------
# 1本だけの保存
#----------------------------------------------------------------------
function Add-WebMcpSave {
	<#
		.SYNOPSIS
			番組の回を1本だけ選んで、先に保存するよう頼みます。

		.DESCRIPTION
			ダウンロードの実行中は、いまの番組の次に保存し、検証や移動の実行中は、終わってから保存します。何も動いていなければ、すぐに始めます。
			実在しない番組を頼まないように、TVerに問い合わせて、名前を確かめます。

		.PARAMETER Text
			エピソードID(ep～)か、番組の回のページのURL。

		.OUTPUTS
			[Object]
			頼めなければ、理由の文字列。
	#>
	[OutputType([Object])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text)
	if ($Text -cnotmatch '\A(?:(?:https?://)?(?:www\.)?tver\.jp/(?:lp/)?episodes/)?(ep\w+)(?:[/?#]\S*)?\z') { return [String]$script:msg.McpSaveInvalid }
	$id = $Matches[1]
	if (Test-WebSettingRequired) { return [String]$script:msg.McpSaveNoSetting }
	$waiting = @($script:webSaveQueue.ToArray())
	if ($id -cin $waiting) { return [Ordered]@{ result = 'already_waiting' ; episode = $id ; title = [String]$script:webSaveTitles[$id] } }
	try {
		$response = Invoke-RestMethod -Uri ('https://contents-api.tver.jp/contents/api/v2/episodes/{0}' -f $id) -Method 'GET' -Headers $script:commonHttpHeader -TimeoutSec 10
		$title = (('{0} {1}' -f (Get-JsonProperty $response @('series', 'title')), (Get-JsonProperty $response @('episode', 'title'))) -replace '\s+', ' ').Trim()
		if (!$title) { throw 'title is missing' }
	} catch { return [String]$script:msg.McpSaveNotFound }
	if ((Get-WebSavedEpisode).Contains($id)) { return [Ordered]@{ result = 'already_saved' ; episode = $id ; title = $title } }
	if ($waiting.Count -ge $script:webSaveMax) { return ([String]$script:msg.McpSaveFull -f $script:webSaveMax) }
	$script:webSaveTitles[$id] = $title
	$script:webSaveQueue.Enqueue($id)
	Add-WebLog -Type 'Information' -Text ([String]$script:msg.McpSaveLog -f $title)
	return [Ordered]@{
		result = 'accepted' ; episode = $id ; title = $title
		starts = $(if (!$script:webRunning) { 'now' } elseif ($script:webRunning -in 'btnLoop', 'btnBulk', 'btnList', 'btnSingle') { 'after_current_program' } else { 'after_current_process' })
	}
}

function Get-WebMcpWaiting {
	<#
		.SYNOPSIS
			保存を頼まれて、まだ始めていない番組の名前を返します。

		.OUTPUTS
			[String[]]
	#>
	[OutputType([String[]])]
	Param ()
	return @($script:webSaveQueue.ToArray().ForEach({ if ($script:webSaveTitles.ContainsKey($_)) { [String]$script:webSaveTitles[$_] } else { $_ } }))
}

#endregion 番組を選んで保存

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 見逃し防止

#----------------------------------------------------------------------
# 配信が終わりそうで、まだ保存していない番組
#----------------------------------------------------------------------
function Get-WebMcpExpiring {
	<#
		.SYNOPSIS
			有効なキーワードに合う番組のうち、配信がもうすぐ終わり、まだ保存していないものを返します。

		.DESCRIPTION
			キーワードの数だけTVerに問い合わせるので、数分かかることがあります。そのため、裏で調べ(gui_find_expiring.ps1)、2回目からの呼び出しで結果を返します。
			調べた結果は3時間使い回します。その間に保存した番組は、返すときに除きます。

		.PARAMETER Days
			何日以内に終わるものを返すか。

		.OUTPUTS
			[Object]
	#>
	[OutputType([Object])]
	Param ([Parameter(Mandatory = $true)][Int]$Days)
	if (Test-WebSettingRequired) { return [String]$script:msg.McpSaveNoSetting }
	$job = $script:webExpiringJob
	if (($null -ne $job) -and ([String]$job.State -in 'Completed', 'Failed', 'Stopped')) {
		$output = @(Receive-Job -Job $job -ErrorAction SilentlyContinue 3>$null 6>$null).Where({ ($null -ne $_) -and $_.PSObject.Properties['Episodes'] })
		# 例外の内容には、フォルダの場所などが入ることがあるので、AIには返さず、このPCにだけ表示する
		if ($null -ne $job.JobStateInfo.Reason) { Write-Warning ('gui_find_expiring: {0}' -f $job.JobStateInfo.Reason.Message) }
		Remove-Job -Job $job -Force
		$script:webExpiringJob = $null
		if ($output.Count -eq 0) { return [String]$script:msg.McpExpiringFailed }
		$script:webExpiring = @{ At = [DateTime]::Now ; Data = $output[-1] }
	}
	$isFresh = ($null -ne $script:webExpiring) -and (([DateTime]::Now - $script:webExpiring.At).TotalHours -lt 3)
	if (!$isFresh) {
		if ($null -eq $script:webExpiringJob) { $script:webExpiringJob = Start-ThreadJob -Name 'expiring' -ArgumentList (Join-Path $script:scriptRoot 'gui/gui_find_expiring.ps1') -ScriptBlock { & $args[0] } }
		return [Ordered]@{ finished = $false ; note = [String]$script:msg.McpExpiringRunning }
	}
	$saved = Get-WebSavedEpisode
	$waiting = @($script:webSaveQueue.ToArray())
	$now = [DateTimeOffset]::UtcNow
	$limit = $now.AddDays($Days).ToUnixTimeSeconds()
	$rest = @($script:webExpiring.Data.Episodes.Where({ ($_.EndAt -gt $now.ToUnixTimeSeconds()) -and ($_.EndAt -le $limit) -and !$saved.Contains($_.EpisodeID) }))
	$targets = @($rest.Where({ !$_.Ignored }))
	return [Ordered]@{
		finished            = $true
		checked_at          = $script:webExpiring.At.ToString('yyyy-MM-dd HH:mm')
		download_running    = $script:webRunning -in 'btnLoop', 'btnBulk'
		total               = $targets.Count
		# ダウンロード対象外リストに合うものは、わざと保存していないので、数だけを返す
		ignored             = $rest.Count - $targets.Count
		episodes            = @($targets | Select-Object -First 50 | ForEach-Object {
				[Ordered]@{
					episode = $_.EpisodeID ; program = $_.Series ; title = $_.Title ; broadcaster = $_.Media ; keyword = $_.Keyword
					ends    = Format-WebTverTime -UnixSeconds $_.EndAt ; hours_left = [Int][Math]::Floor(($_.EndAt - $now.ToUnixTimeSeconds()) / 3600) ; waiting = $_.EpisodeID -cin $waiting
				}
			})
	}
}

#endregion 見逃し防止

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 字幕の検索

#----------------------------------------------------------------------
# 字幕の文字の読み取り
#----------------------------------------------------------------------
function ConvertFrom-WebSubtitle {
	<#
		.SYNOPSIS
			字幕(SRTかWebVTT)を、1行に1つの「始まる秒数、タブ、文字」にします。文字の色などの指定は除きます。

		.PARAMETER Timing
			「始まるミリ秒、タブ、終わるミリ秒、タブ、文字」にします(翻訳した字幕を、同じ時刻に出すため)。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		[Switch]$Timing
	)
	$lines = [System.Collections.Generic.List[String]]::new()
	$last = ''
	foreach ($block in ($Text -replace '\r\n?', "`n") -split '\n{2,}') {
		if ($block -notmatch '(?m)^\s*(?:(\d+):)?(\d{1,2}):(\d{2})[,.](\d+)\s*-->\s*(?:(?:(\d+):)?(\d{1,2}):(\d{2})[,.](\d+))?.*$') { continue }
		$seconds = [Int]('0{0}' -f $Matches[1]) * 3600 + [Int]$Matches[2] * 60 + [Int]$Matches[3]
		$start = $seconds * 1000 + [Int]$Matches[4].PadRight(3, '0').Substring(0, 3)
		$end = if ($Matches.ContainsKey(8)) { ([Int]('0{0}' -f $Matches[5]) * 3600 + [Int]$Matches[6] * 60 + [Int]$Matches[7]) * 1000 + [Int]$Matches[8].PadRight(3, '0').Substring(0, 3) } else { $start + 3000 }
		$body = $block.Substring($block.IndexOf($Matches[0], [StringComparison]::Ordinal) + $Matches[0].Length)
		$body = ([System.Net.WebUtility]::HtmlDecode(($body -replace '<[^>]*>|\{\\[^}]*\}', '')) -replace '\s+', ' ').Trim()
		if (!$body) { continue }
		if ($Timing) { Add-WebSubtitleCue -Line $lines -Start $start -End $end -Text $body }
		# 同じ文字が続けて出るときは、最初の1つだけを残す
		elseif ($body -cne $last) { $lines.Add(('{0}{1}{2}' -f $seconds, "`t", $body)) ; $last = $body }
	}
	return ($lines -join "`n")
}

function Add-WebSubtitleCue {
	<#
		.SYNOPSIS
			終わりの時刻が付いた字幕の行を足します。同じ文字がすぐに続くときは、行を足さずに、前の行の終わりを延ばします。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[String]]$Line,
		[Parameter(Mandatory = $true)][Int64]$Start,
		[Parameter(Mandatory = $true)][Int64]$End,
		[Parameter(Mandatory = $true)][String]$Text
	)
	if ($Line.Count -gt 0) {
		$fields = $Line[$Line.Count - 1].Split([Char[]]"`t", 3)
		if (($fields[2] -ceq $Text) -and ($Start - [Int64]$fields[1] -le 500)) {
			$Line[$Line.Count - 1] = '{0}{1}{2}{1}{3}' -f $fields[0], "`t", $End, $Text
			return
		}
	}
	$Line.Add(('{0}{1}{2}{1}{3}' -f $Start, "`t", $End, $Text))
}

#----------------------------------------------------------------------
# 1本の番組の字幕の取り出し
#----------------------------------------------------------------------
function Read-WebSubtitle {
	<#
		.SYNOPSIS
			番組の字幕を取り出します。同じ名前の字幕のファイル(.srtか.vtt)があればそれを、なければ、mp4の中の字幕を使います。

		.OUTPUTS
			[String]
			1行に1つの「始まる秒数、タブ、文字」。Timingを指定すると「始まるミリ秒、タブ、終わるミリ秒、タブ、文字」。字幕がなければ、空文字列。読めなければ、例外をスローします。
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Switch]$Timing
	)
	$base = [System.IO.Path]::Combine([System.IO.Path]::GetDirectoryName($Path), [System.IO.Path]::GetFileNameWithoutExtension($Path))
	foreach ($extension in '.srt', '.vtt', '.ja.srt', '.ja.vtt') {
		if ([System.IO.File]::Exists($base + $extension)) { return (ConvertFrom-WebSubtitle -Text ([System.IO.File]::ReadAllText($base + $extension)) -Timing:$Timing) }
	}
	if ([System.IO.Path]::GetExtension($Path) -ne '.mp4') { return '' }
	return (Read-WebMp4Subtitle -Path $Path -Timing:$Timing)
}

function Read-WebMp4Subtitle {
	<#
		.SYNOPSIS
			mp4の中の字幕(mov_text)を取り出します。

		.DESCRIPTION
			ffmpegで取り出すと、共有フォルダでは1本に数秒かかり、番組が何万本もあると何日もかかるので、必要なところだけを直接読みます。
			mp4は、「大きさ、名前、中身」のかたまり(ボックス)が並んだ形で、動画・音声・字幕ごとに moov/trak があります。
			字幕の trak の stbl から、文字のある場所(stsc、stsz、stco)と、表示する長さ(stts)を読みます。

		.PARAMETER Path
			ファイルのパス。

		.OUTPUTS
			[String]
			1行に1つの「始まる秒数、タブ、文字」。Timingを指定すると「始まるミリ秒、タブ、終わるミリ秒、タブ、文字」。字幕がなければ、空文字列。
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Switch]$Timing
	)
	# 動画の本体は読まないので、先読みを小さくする
	$stream = [System.IO.FileStream]::new($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete, 4096)
	try {
		$reader = [System.IO.BinaryReader]::new($stream)
		$number = { Param ($Bytes, $Offset) ([Int64]$Bytes[$Offset] -shl 24) -bor ([Int64]$Bytes[$Offset + 1] -shl 16) -bor ([Int64]$Bytes[$Offset + 2] -shl 8) -bor [Int64]$Bytes[$Offset + 3] }
		# 中にあるボックスの、名前、中身の位置、終わりの位置
		$list = {
			Param ([Int64]$Position, [Int64]$End)
			while ($Position + 8 -le $End) {
				$stream.Position = $Position
				$head = $reader.ReadBytes(16)
				if ($head.Length -lt 8) { return }
				$size = & $number $head 0
				$start = $Position + 8
				if ($size -eq 1) { $size = ((& $number $head 8) -shl 32) -bor (& $number $head 12) ; $start += 8 } elseif ($size -eq 0) { $size = $End - $Position }
				if (($size -lt 8) -or ($Position + $size -gt $End)) { return }
				, @([System.Text.Encoding]::GetEncoding(28591).GetString($head, 4, 4), $start, ($Position + $size))
				$Position += $size
			}
		}
		$find = { Param ($Box, $Name) foreach ($child in (& $list $Box[1] $Box[2])) { if ($child[0] -ceq $Name) { return , $child } } }
		$read = { Param ($Box) $length = $Box[2] - $Box[1] ; if ($length -gt 64MB) { throw 'box is too large' } ; $stream.Position = $Box[1] ; $bytes = $reader.ReadBytes([Int]$length) ; if ($bytes.Length -lt $length) { throw 'unexpected end of file' } ; , $bytes }
		$moov = & $find @('', 0L, $stream.Length) 'moov'
		if ($null -eq $moov) { throw 'moov is missing' }
		$movieScale = 0
		foreach ($track in (& $list $moov[1] $moov[2])) {
			if ($track[0] -ceq 'mvhd') { $bytes = & $read $track ; $movieScale = & $number $bytes $(if ($bytes[0] -eq 1) { 20 } else { 12 }) }
			if ($track[0] -cne 'trak') { continue }
			$media = & $find $track 'mdia'
			if ($null -eq $media) { continue }
			$handler = & $find $media 'hdlr'
			if (($null -eq $handler) -or ([System.Text.Encoding]::ASCII.GetString((& $read $handler), 8, 4) -cnotin 'sbtl', 'text', 'subt')) { continue }
			$bytes = & $read (& $find $media 'mdhd')
			$scale = & $number $bytes $(if ($bytes[0] -eq 1) { 20 } else { 12 })
			$table = & $find (& $find $media 'minf') 'stbl'
			$boxes = @{}
			foreach ($box in (& $list $table[1] $table[2])) { if ($box[0] -cin 'stts', 'stsc', 'stsz', 'stco', 'co64') { $boxes[$box[0]] = & $read $box } }
			# 始まりをずらす指定(何も表示しない時間)
			$time = [Double]0
			$edit = & $find $track 'edts'
			if ($null -ne $edit) { $edit = & $find $edit 'elst' }
			if (($null -ne $edit) -and ($movieScale -gt 0)) {
				$bytes = & $read $edit
				if (($bytes[0] -eq 0) -and ((& $number $bytes 4) -gt 0) -and ((& $number $bytes 12) -eq 4294967295)) { $time = (& $number $bytes 8) / $movieScale * $scale }
			}
			$sizes = $boxes['stsz']
			$fixedSize = & $number $sizes 4
			$total = & $number $sizes 8
			$isLong = $boxes.ContainsKey('co64')
			$chunks = if ($isLong) { $boxes['co64'] } else { $boxes['stco'] }
			$chunkCount = & $number $chunks 4
			$rule = $boxes['stsc']
			$ruleCount = & $number $rule 4
			$durations = $boxes['stts']
			$durationIndex = 0 ; $durationRest = & $number $durations 8 ; $ruleIndex = 0 ; $sample = 0
			$lines = [System.Collections.Generic.List[String]]::new()
			$last = ''
			for ($chunk = 1 ; ($chunk -le $chunkCount) -and ($sample -lt $total) ; $chunk++) {
				while (($ruleIndex + 1 -lt $ruleCount) -and ((& $number $rule (8 + 12 * ($ruleIndex + 1))) -le $chunk)) { $ruleIndex++ }
				$perChunk = & $number $rule (12 + 12 * $ruleIndex)
				$position = if ($isLong) { ((& $number $chunks (8 * $chunk)) -shl 32) -bor (& $number $chunks (8 * $chunk + 4)) } else { & $number $chunks (4 + 4 * $chunk) }
				for ($i = 0 ; ($i -lt $perChunk) -and ($sample -lt $total) ; $i++) {
					$size = if ($fixedSize -gt 0) { $fixedSize } else { & $number $sizes (12 + 4 * $sample) }
					while (($durationRest -eq 0) -and ($durationIndex + 1 -lt (& $number $durations 4))) { $durationIndex++ ; $durationRest = & $number $durations (8 + 8 * $durationIndex) }
					$length = & $number $durations (12 + 8 * $durationIndex)
					# 先頭の2バイトは、文字の長さ。その後ろには、文字の色などが入る
					if (($size -gt 2) -and ($size -lt 65536)) {
						$stream.Position = $position
						$bytes = $reader.ReadBytes([Int]$size)
						if ($bytes.Length -lt $size) { throw 'unexpected end of file' }
						$body = ([System.Text.Encoding]::UTF8.GetString($bytes, 2, [Math]::Min([Int]$bytes[0] * 256 + $bytes[1], $bytes.Length - 2)) -replace '\s+', ' ').Trim()
						if ($body -and $Timing) { Add-WebSubtitleCue -Line $lines -Start ([Math]::Floor($time * 1000 / $scale)) -End ([Math]::Floor(($time + $length) * 1000 / $scale)) -Text $body }
						elseif ($body -and ($body -cne $last)) { $lines.Add(('{0}{1}{2}' -f [Int][Math]::Floor($time / $scale), "`t", $body)) ; $last = $body }
					}
					$time += $length
					$durationRest--
					$position += $size
					$sample++
				}
			}
			return ($lines -join "`n")
		}
		return ''
	} finally { $stream.Dispose() }
}

#----------------------------------------------------------------------
# 字幕を集める(別の実行空間で動かす)
#----------------------------------------------------------------------
function Update-WebSubtitle {
	<#
		.SYNOPSIS
			保存した番組の字幕を、新しい番組から順に取り出して、1つのファイルにためます。

		.DESCRIPTION
			番組ごとに小さなファイルを作ると、共有フォルダで遅くなるので、字幕の本体(圧縮したもの)は1つのファイルの後ろに足していき、
			どこにあるかを、別のファイルに、1行に「大きさ、名前、位置、長さ」(タブ区切り。長さ0は、字幕がない番組)で書きます。
			番組は、ファイルの名前と大きさで見分けるので、ほかのフォルダに移しても、取り出し直しません。

		.PARAMETER Index
			番組の一覧(New-WebVideoIndexの結果)。

		.PARAMETER Path
			字幕の場所を書くファイル(.tsv)。本体は、拡張子を.binにしたファイルです。

		.PARAMETER Known
			取り出した結果(大きさと名前ごとに、位置と長さ)。

		.PARAMETER Found
			取り出した結果(番組の番号ごと)。字幕のある番組だけを入れます。

		.PARAMETER Shared
			ほかの処理と共有する状態。Checked(調べ終わった数)、Total(番組の数)、IsDone(終わったか)、Stop(止める合図)。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'GUIの中だけで使う控えを作るだけで、システムの状態は変更しない')]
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
	$dataPath = [System.IO.Path]::ChangeExtension($Path, '.bin')
	try {
		if ([System.IO.File]::Exists($Path)) {
			$reader = [System.IO.StreamReader]::new([System.IO.FileStream]::new($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
			try {
				while ($null -ne ($line = $reader.ReadLine())) {
					$fields = $line.Split("`t")
					if ($fields.Length -eq 5) { $Known[$fields[0] + "`t" + $fields[1]] = @([Int64]$fields[2], [Int]$fields[3]) }
				}
			} finally { $reader.Dispose() }
		}
		$Shared.Total = @($Index.Order).Count
		$waiting = [System.Collections.Generic.List[Object]]::new()
		foreach ($id in $Index.Order) {
			if ($Shared.Stop) { return }
			$filePath = [String]$Index.Paths[$id]
			$key = '{0}{1}{2}' -f $Index.Sizes[$id], "`t", [System.IO.Path]::GetFileName($filePath).Normalize([System.Text.NormalizationForm]::FormC)
			if (!$Known.ContainsKey($key)) { $waiting.Add(@($id, $filePath, $key)) ; continue }
			if ($Known[$key][1] -gt 0) { $Found[$id] = $Known[$key] }
			$Shared.Checked++
		}
		foreach ($item in $waiting) {
			if ($Shared.Stop) { return }
			$id, $filePath, $key = $item
			try {
				# 大きさの分からない番組は、開けないリンクなど
				if ($Index.Sizes[$id] -ge 0) {
					$text = Read-WebSubtitle -Path (Resolve-WebVideoPath -Path $filePath)
					$bytes = [Byte[]]@()
					if ($text) {
						$memory = [System.IO.MemoryStream]::new()
						$deflate = [System.IO.Compression.DeflateStream]::new($memory, [System.IO.Compression.CompressionLevel]::Optimal)
						$source = [System.Text.Encoding]::UTF8.GetBytes($text)
						try { $deflate.Write($source, 0, $source.Length) } finally { $deflate.Dispose() }
						$bytes = $memory.ToArray()
					}
					# 場所のファイルを、書き終わるまで独占して、ほかのPCと同時に足さないようにする
					$stream = $null
					for ($i = 0 ; $null -eq $stream ; $i++) {
						try { $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None) }
						catch { if (($i -ge 20) -or $Shared.Stop) { throw } ; Start-Sleep -Milliseconds 250 }
					}
					try {
						$position = 0L
						if ($bytes.Length -gt 0) {
							$data = [System.IO.File]::Open($dataPath, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
							try { $position = $data.Position ; $data.Write($bytes, 0, $bytes.Length) } finally { $data.Dispose() }
						}
						$prefix = ''
						# 書きかけの行が残っていれば、次の行とつながらないようにする
						if ($stream.Length -gt 0) { $stream.Position = $stream.Length - 1 ; if ($stream.ReadByte() -ne 10) { $prefix = "`n" } }
						$stream.Position = $stream.Length
						$line = [System.Text.Encoding]::UTF8.GetBytes(('{0}{1}{2}{3}{2}{4}{2}{5}' -f $prefix, $key, "`t", $position, $bytes.Length, "`n"))
						$stream.Write($line, 0, $line.Length)
					} finally { $stream.Dispose() }
					$Known[$key] = @($position, $bytes.Length)
					if ($bytes.Length -gt 0) { $Found[$id] = $Known[$key] }
				}
			} catch {
				# 開けない番組や、いま書き込んでいる番組は残さない。次に一覧を作ったときに、もう一度調べる
				Write-Debug ('{0} - {1}' -f $filePath, $_.Exception.Message)
			}
			$Shared.Checked++
		}
		$Shared.IsDone = $true
	} catch {
		Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message)
		$Shared.IsDone = $true
	}
}

#----------------------------------------------------------------------
# 字幕を集め始める
#----------------------------------------------------------------------
function Start-WebSubtitle {
	<#
		.SYNOPSIS
			番組の一覧が新しくなっていれば、番組の字幕を、裏で集め始めます。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'GUIの中だけで使う処理を始めるだけで、システムの状態は変更しない')]
	[OutputType([Void])]
	Param ()
	$subtitle = $script:webSubtitle
	if (($null -eq $script:webVideoIndex) -or ($subtitle.Version -ceq $script:webVideoIndex.Version)) { return }
	if ($null -ne $subtitle.Background) {
		# 前の一覧で調べている処理を止める。1本読む間だけかかるので、待たずに次の機会に始める
		$subtitle.Shared.Stop = $true
		if (!$subtitle.Background.Handle.IsCompleted) { return }
		$subtitle.Background.PowerShell.Dispose()
	}
	$subtitle.Version = $script:webVideoIndex.Version
	$subtitle.Found = [System.Collections.Concurrent.ConcurrentDictionary[String, Object]]::new()
	$subtitle.Shared = [Hashtable]::Synchronized(@{ Checked = 0 ; Total = @($script:webVideoIndex.Order).Count ; IsDone = $false ; Stop = $false })
	$subtitle.Background = Start-WebBackground -Name 'Update-WebSubtitle', 'Read-WebSubtitle', 'Read-WebMp4Subtitle', 'ConvertFrom-WebSubtitle', 'Resolve-WebVideoPath' -Arguments @{
		Index = $script:webVideoIndex ; Path = $script:subtitleIndexFilePath ; Known = $subtitle.Known ; Found = $subtitle.Found ; Shared = $subtitle.Shared
	}
}

function Stop-WebAssist {
	<#
		.SYNOPSIS
			字幕を集める処理と、配信が終わりそうな番組を調べる処理を止めます。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'GUIの終了時にのみ呼び出す')]
	[OutputType([Void])]
	Param ()
	$script:webSubtitle.Shared.Stop = $true
	if ($null -ne $script:webSubtitle.Background) {
		# 書き込みの途中で止めないように、いま調べている1本が終わるのを、少しだけ待つ
		$script:webSubtitle.Background.Handle.AsyncWaitHandle.WaitOne(3000) | Out-Null
		try { $script:webSubtitle.Background.PowerShell.Stop() ; $script:webSubtitle.Background.PowerShell.Dispose() }
		catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
		$script:webSubtitle.Background = $null
	}
	if ($null -ne $script:webExpiringJob) {
		Remove-Job -Job $script:webExpiringJob -Force -ErrorAction SilentlyContinue
		$script:webExpiringJob = $null
	}
	if ($null -ne $script:webNotice.Job) {
		Remove-Job -Job $script:webNotice.Job -Force -ErrorAction SilentlyContinue
		$script:webNotice.Job = $null
	}
}

#----------------------------------------------------------------------
# 字幕の検索
#----------------------------------------------------------------------
function Search-WebMcpSubtitle {
	<#
		.SYNOPSIS
			保存した番組の字幕から言葉を探し、番組と、その場面の時刻、前後の字幕を、新しい番組から順に返します。

		.DESCRIPTION
			画面の応答を長く止めないように、決めた時間だけ探します。残りがあれば、next_offsetを返すので、続きから探せます。

		.PARAMETER Text
			探す言葉。空白で区切ると、続いた3つの字幕の中に、すべてが出てくる場面を探します。

		.PARAMETER Title
			番組名かフォルダの名前に含まれる言葉。空文字列なら、すべての番組から探します。

		.PARAMETER Limit
			返す番組の数。

		.PARAMETER Offset
			何本目の番組から探すか。

		.OUTPUTS
			[Object]
	#>
	[OutputType([Object])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Title,
		[Parameter(Mandatory = $true)][Int]$Limit,
		[Parameter(Mandatory = $true)][Int]$Offset
	)
	$simplify = { Param ($Value) $Value.Normalize([System.Text.NormalizationForm]::FormKC).ToLowerInvariant() }
	$words = @((& $simplify $Text).Split([Char[]]$null, [System.StringSplitOptions]::RemoveEmptyEntries))
	if ($words.Count -eq 0) { return [String]$script:msg.McpQueryRequired }
	$state = Get-WebMcpVideoState
	$index = $script:webVideoIndex
	if ($null -eq $index) { return [String]$(if ($state.scanning) { $script:msg.McpVideosNotReady } else { $script:msg.McpVideosNoFolder }) }
	Start-WebSubtitle
	$subtitle = $script:webSubtitle
	$titleWords = @((& $simplify $Title).Split([Char[]]$null, [System.StringSplitOptions]::RemoveEmptyEntries))
	$dataPath = [System.IO.Path]::ChangeExtension($script:subtitleIndexFilePath, '.bin')
	$deadline = [DateTime]::UtcNow.AddSeconds($script:webSubtitleSearchSec)
	$videos = [System.Collections.Generic.List[Object]]::new()
	$order = $index.Order
	$next = $null
	$stream = $null
	try {
		for ($i = $Offset ; $i -lt $order.Count ; $i++) {
			if (($videos.Count -ge $Limit) -or ([DateTime]::UtcNow -ge $deadline)) { $next = $i ; break }
			$id = $order[$i]
			$place = $null
			if (!$subtitle.Found.TryGetValue($id, [Ref]$place)) { continue }
			$path = [String]$index.Paths[$id]
			$name = [System.IO.Path]::GetFileNameWithoutExtension($path)
			if ($titleWords.Count -gt 0) {
				$fullName = & $simplify ('{0} {1}' -f [System.IO.Path]::GetFileName([System.IO.Path]::GetDirectoryName($path)), $name)
				if ($titleWords.Where({ !$fullName.Contains($_) }, 'First').Count -gt 0) { continue }
			}
			if ($null -eq $stream) { $stream = [System.IO.FileStream]::new($dataPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete) }
			$stream.Position = $place[0]
			$reader = [System.IO.StreamReader]::new([System.IO.Compression.DeflateStream]::new([System.IO.MemoryStream]::new([System.IO.BinaryReader]::new($stream).ReadBytes($place[1])), [System.IO.Compression.CompressionMode]::Decompress))
			try { $source = $reader.ReadToEnd() } finally { $reader.Dispose() }
			$plain = & $simplify $source
			$isFound = $true
			foreach ($word in $words) { if ($plain.IndexOf($word, [StringComparison]::Ordinal) -lt 0) { $isFound = $false ; break } }
			if (!$isFound) { continue }
			$lines = $source.Split("`n")
			$plainLines = @($plain.Split("`n").ForEach({ $_.Substring($_.IndexOf("`t") + 1) }))
			$scenes = [System.Collections.Generic.List[Object]]::new()
			$count = 0
			$lastSeconds = -60
			for ($n = 0 ; $n -lt $lines.Count ; $n++) {
				if (!$plainLines[$n].Contains($words[0])) { continue }
				$from = [Math]::Max(0, $n - 1)
				$to = [Math]::Min($lines.Count - 1, $n + 1)
				$near = $plainLines[$from..$to] -join ' '
				if (($words.Count -gt 1) -and ($words.Where({ !$near.Contains($_) }, 'First').Count -gt 0)) { continue }
				$seconds = [Int]$lines[$n].Substring(0, $lines[$n].IndexOf("`t"))
				# すぐ近くの字幕は、同じ場面とみなす
				if ($seconds - $lastSeconds -lt 30) { continue }
				$lastSeconds = $seconds
				$count++
				if ($scenes.Count -ge 5) { continue }
				$scenes.Add([Ordered]@{ time = [TimeSpan]::FromSeconds($seconds).ToString('h\:mm\:ss') ; text = (@($lines[$from..$to].ForEach({ $_.Substring($_.IndexOf("`t") + 1) })) -join ' / ') })
			}
			if ($count -gt 0) { $videos.Add([Ordered]@{ id = $id ; title = $name ; scenes = $scenes.ToArray() ; scene_count = $count }) }
		}
	} finally { if ($null -ne $stream) { $stream.Dispose() } }
	$result = [Ordered]@{ videos = $videos.ToArray() ; with_subtitles = $subtitle.Found.Count ; next_offset = $next }
	if (!$subtitle.Shared.IsDone) { $result.note = [String]$script:msg.McpSubtitlePartial -f $subtitle.Shared.Checked, $subtitle.Shared.Total }
	return $result
}

#endregion 字幕の検索

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 片付けと除外の候補

#----------------------------------------------------------------------
# 番組の一覧の中身
#----------------------------------------------------------------------
function Get-WebVideoItem {
	<#
		.SYNOPSIS
			番組の一覧の中身(番号、名前、フォルダの名前、大きさ、日時)に、見た記録を加えて返します。

		.OUTPUTS
			[Object[]]
			id、name、series、size(バイト)、time(保存した日時)、watched(no、partly、yes)。
	#>
	[OutputType([Object[]])]
	Param ()
	$index = $script:webVideoIndex
	$records = Get-WebWatchRecord
	$version = '{0}|{1}' -f $index.Version, $script:webWatchStamp
	if (($null -ne $script:webVideoItems) -and ($script:webVideoItems.Version -ceq $version)) { return $script:webVideoItems.Items }
	$reader = [System.IO.StreamReader]::new([System.IO.Compression.GZipStream]::new([System.IO.MemoryStream]::new($index.Bytes, $false), [System.IO.Compression.CompressionMode]::Decompress))
	try { $source = @($reader.ReadToEnd() | ConvertFrom-Json) } finally { $reader.Dispose() }
	$items = @(foreach ($item in $source) {
			if ($item.size -lt 0) { continue }
			$record = $records[$item.name]
			[PSCustomObject]@{
				id = $item.id ; name = $item.name ; series = $item.series ; size = [Int64]$item.size ; time = [DateTimeOffset]::FromUnixTimeMilliseconds([Int64]$item.time).LocalDateTime
				watched = $(if ($null -eq $record) { 'no' } elseif ($record.done) { 'yes' } else { 'partly' })
			}
		})
	$script:webVideoItems = @{ Version = $version ; Items = $items }
	return $items
}

function Get-WebMcpVideoState {
	<#
		.SYNOPSIS
			番組の一覧の状態を返します。前に探してから30分たっていれば、裏で探し直します。

		.DESCRIPTION
			画面を開いたままで、番組を見る画面を使っていないと、一覧は新しくならないので、AIから聞かれたときに探し直します。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			Get-WebVideoStateの結果。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$isOld = ([DateTime]::UtcNow - $script:webMcpVideoAt).TotalMinutes -ge 30
	if ($isOld) { $script:webMcpVideoAt = [DateTime]::UtcNow }
	return (Get-WebVideoState -Refresh:($isOld -and ($null -ne $script:webVideoIndex)))
}

function Test-WebVideoReady {
	<#
		.SYNOPSIS
			番組の一覧を使えるかどうかを確かめます。使えなければ、理由の文字列を返します。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ()
	$state = Get-WebMcpVideoState
	if ($null -ne $script:webVideoIndex) { return '' }
	return [String]$(if ($state.scanning) { $script:msg.McpVideosNotReady } else { $script:msg.McpVideosNoFolder })
}

#----------------------------------------------------------------------
# 片付けの候補
#----------------------------------------------------------------------
function Get-WebMcpCleanup {
	<#
		.SYNOPSIS
			容量を空けるために消してもよさそうな番組を、大きい順か古い順に返します。消しません。

		.OUTPUTS
			[Object]
	#>
	[OutputType([Object])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Watched,
		[Parameter(Mandatory = $true)][Int]$OlderThanDays,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Sort,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		[Parameter(Mandatory = $true)][Int]$Limit,
		[Parameter(Mandatory = $true)][Int]$Offset
	)
	$reason = Test-WebVideoReady
	if ($reason) { return $reason }
	if ($Watched -cnotin 'yes', 'partly', 'no', 'any') { $Watched = 'yes' }
	$items = @(Get-WebVideoItem)
	$simplify = { Param ($Value) $Value.Normalize([System.Text.NormalizationForm]::FormKC).ToLowerInvariant() }
	$words = @((& $simplify $Text).Split([Char[]]$null, [System.StringSplitOptions]::RemoveEmptyEntries))
	$oldest = [DateTime]::Now.AddDays(-$OlderThanDays)
	$found = @(foreach ($item in $items) {
			if (($Watched -cne 'any') -and ($item.watched -cne $Watched)) { continue }
			if (($OlderThanDays -gt 0) -and ($item.time -gt $oldest)) { continue }
			if ($words.Count -gt 0) {
				$name = & $simplify ('{0} {1}' -f $item.series, $item.name)
				if ($words.Where({ !$name.Contains($_) }, 'First').Count -gt 0) { continue }
			}
			$item
		})
	$sum = { Param ($List) $total = [Int64]0 ; foreach ($entry in $List) { $total += $entry.size } ; [Math]::Round($total / 1GB, 1) }
	$sorted = if ($Sort -ceq 'oldest') { @($found | Sort-Object -Property time) } else { @($found | Sort-Object -Property size -Descending) }
	$result = [Ordered]@{
		total    = $found.Count
		total_gb = & $sum $found
		watched  = [Ordered]@{ yes = $items.Where({ $_.watched -ceq 'yes' }).Count ; partly = $items.Where({ $_.watched -ceq 'partly' }).Count ; no = $items.Where({ $_.watched -ceq 'no' }).Count }
		disks    = @(Get-WebMcpDisk)
		programs = @($found | Group-Object -Property series | ForEach-Object { [PSCustomObject]@{ series = $_.Name ; count = $_.Count ; gb = (& $sum $_.Group) } } | Sort-Object -Property gb -Descending | Select-Object -First 10)
		videos   = @($sorted | Select-Object -Skip $Offset -First $Limit | ForEach-Object {
				[Ordered]@{ id = $_.id ; title = $_.name ; series = $_.series ; gb = [Math]::Round($_.size / 1GB, 2) ; saved = $_.time.ToString('yyyy-MM-dd') ; watched = $_.watched }
			})
	}
	if ($null -ne $script:webVideoScan) { $result.note = [String]$script:msg.McpVideosPartial }
	return $result
}

#----------------------------------------------------------------------
# 除外の候補
#----------------------------------------------------------------------
function Get-WebMcpIgnoreCandidate {
	<#
		.SYNOPSIS
			何本も保存したのに1本も見ていない番組と、予告や番宣のような短い番組を返します。何も変えません。

		.PARAMETER MinCount
			何本以上保存した番組を候補にするか。

		.OUTPUTS
			[Object]
	#>
	[OutputType([Object])]
	Param ([Parameter(Mandatory = $true)][Int]$MinCount)
	$reason = Test-WebVideoReady
	if ($reason) { return $reason }
	$items = @(Get-WebVideoItem)
	$ignored = @(Get-WebIgnoreLine)
	# 番組ごとの、最後に使ったキーワード
	$keywords = @{}
	Initialize-DownloadStats
	foreach ($record in @(Import-WebStatsRecord)) { if ($record.Series -and $record.Keyword) { $keywords[$record.Series] = $record.Keyword } }
	$month = [DateTime]::Now.AddDays(-30)
	$programs = @(foreach ($group in ($items.Where({ $_.series }) | Group-Object -Property series)) {
			# 保存したばかりの番組は、これから見るのかもしれないので、30日より前から保存しているものだけにする
			if (($group.Count -lt $MinCount) -or ($group.Group.Where({ $_.watched -cne 'no' }, 'First').Count -gt 0)) { continue }
			$times = $group.Group | Measure-Object -Property time -Minimum -Maximum
			if ($times.Minimum -gt $month) { continue }
			$size = ($group.Group | Measure-Object -Property size -Sum).Sum
			[PSCustomObject]@{ name = $group.Name ; count = $group.Count ; gb = [Math]::Round($size / 1GB, 1) ; first_saved = $times.Minimum.ToString('yyyy-MM-dd') ; last_saved = $times.Maximum.ToString('yyyy-MM-dd') ; keyword = [String]$keywords[$group.Name] }
		})
	if (($programs.Count -gt 0) -and ($ignored.Count -gt 0)) {
		$listed = [System.Collections.Generic.HashSet[Int]]::new([Int[]]@((Find-IgnoreMatchedIndex -Name $programs.name -IgnoreTitle $ignored).Index))
		$programs = @(for ($i = 0 ; $i -lt $programs.Count ; $i++) { if (!$listed.Contains($i)) { $programs[$i] } })
	}
	$programs = @($programs | Sort-Object -Property count -Descending | Select-Object -First 30)
	$trailers = @(foreach ($item in $items) {
			if ($item.name -notmatch '予告|番宣|PR動画|PR映像|見どころ|ダイジェスト|直前SP|ティザー') { continue }
			$detail = $script:webVideoDetail.Found[$item.id]
			# 題名に「予告」などを含む本編もあるので、10分より短いものだけにする
			if (($null -eq $detail) -or ($detail[0] -le 0) -or ($detail[0] -ge 600)) { continue }
			[Ordered]@{ title = $item.name ; series = $item.series ; minutes = [Math]::Round($detail[0] / 60, 1) ; saved = $item.time.ToString('yyyy-MM-dd') }
		})
	$result = [Ordered]@{
		watch_records    = (Get-WebWatchRecord).Count
		never_watched    = $programs
		trailers         = @($trailers | Select-Object -First 30)
		ignore_list_size = $ignored.Count
	}
	if (($null -ne $script:webVideoScan) -or !$script:webVideoDetail.Shared.IsDone) { $result.note = [String]$script:msg.McpVideosPartial }
	return $result
}

function Get-WebIgnoreLine {
	<#
		.SYNOPSIS
			ダウンロード対象外リストの行のうち、コメントと空行でないものを返します。ファイルがなければ、空の配列を返します。

		.OUTPUTS
			[String[]]
	#>
	[OutputType([String[]])]
	Param ()
	if (!(Test-Path -LiteralPath $script:ignoreFilePath -PathType Leaf)) { return @() }
	return @((Read-WebFileText -Path $script:ignoreFilePath).Split("`n").ForEach({ $_.TrimEnd("`r") }).Where({ $_.Trim() -and !$_.StartsWith(';') }))
}

#endregion 片付けと除外の候補

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#region 提案と確認

#----------------------------------------------------------------------
# 片付けの提案
#----------------------------------------------------------------------
function Add-WebMcpCleanup {
	<#
		.SYNOPSIS
			番組を消す提案を、TVerRecの画面に出します。消すのは、利用者が画面で確かめたあとです。

		.PARAMETER Id
			番組の番号(find_cleanup_candidatesが返したid)。

		.PARAMETER Reason
			利用者に見せる理由。

		.OUTPUTS
			[Object]
			提案できなければ、理由の文字列。
	#>
	[OutputType([Object])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][String[]]$Id,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Reason
	)
	$problem = Test-WebVideoReady
	if ($problem) { return $problem }
	if ($script:webProposals.Count -ge $script:webProposalMax) { return [String]$script:msg.McpProposalFull }
	$ids = [System.Collections.Generic.HashSet[String]]::new([String[]]$Id, [StringComparer]::Ordinal)
	$videos = @((Get-WebVideoItem).Where({ $ids.Contains($_.id) }) | Select-Object -First 200)
	if ($videos.Count -eq 0) { return [String]$script:msg.McpCleanupNone }
	$items = @($videos.ForEach({ [Ordered]@{ id = $_.id ; title = $_.name ; series = $_.series ; size = $_.size ; saved = $_.time.ToString('yyyy-MM-dd') ; watched = $_.watched } }))
	$size = ($videos | Measure-Object -Property size -Sum).Sum
	Add-WebProposal -Type 'cleanup' -Reason $Reason -Content @{ items = $items }
	return [Ordered]@{ result = 'waiting_for_user' ; count = $videos.Count ; gb = [Math]::Round($size / 1GB, 1) ; not_found = $ids.Count - $videos.Count ; note = [String]$script:msg.McpProposalNote }
}

#----------------------------------------------------------------------
# 除外の提案
#----------------------------------------------------------------------
function Add-WebMcpIgnore {
	<#
		.SYNOPSIS
			ダウンロード対象外リストに加える提案を、TVerRecの画面に出します。加えるのは、利用者が画面で確かめたあとです。

		.PARAMETER Text
			加える行。番組名の一部。

		.PARAMETER Reason
			利用者に見せる理由。

		.OUTPUTS
			[Object]
			提案できなければ、理由の文字列。
	#>
	[OutputType([Object])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Text,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Reason
	)
	$problem = Test-WebVideoReady
	if ($problem) { return $problem }
	$text = $Text.Normalize([System.Text.NormalizationForm]::FormC)
	# 短すぎる言葉や、何にでも合う書き方は、ほとんどの番組が対象外になるので受け付けない
	if (($text -match '\A\s*;|\Aregex:') -or ($text.Length -gt 100) -or (($text -replace '[\s*?\p{P}\p{S}]', '').Length -lt 2)) { return [String]$script:msg.McpIgnoreInvalid }
	if ($text -cin @(Get-WebIgnoreLine)) { return [Ordered]@{ result = 'already_listed' ; text = $text } }
	if ($script:webProposals.Count -ge $script:webProposalMax) { return [String]$script:msg.McpProposalFull }
	# 判定は、Test-IgnoreMatch -Mode Wildcardと同じ。番組が何万本もあると、1本ずつ呼び出すのは遅い
	$pattern = [System.Management.Automation.WildcardPattern]::new(('*{0}*' -f (Protect-IgnoreWildcard $text)), [System.Management.Automation.WildcardOptions]::IgnoreCase)
	$matched = @((Get-WebVideoItem).Where({ $pattern.IsMatch([String]$_.name) -or $pattern.IsMatch([String]$_.series) }))
	$programs = @($matched | Group-Object -Property series | Sort-Object -Property Count -Descending | ForEach-Object { [Ordered]@{ series = $_.Name ; count = $_.Count ; watched = @($_.Group.Where({ $_.watched -cne 'no' })).Count } })
	Add-WebProposal -Type 'ignore' -Reason $Reason -Content @{ text = $text ; matched = $matched.Count ; programs = @($programs | Select-Object -First 20) }
	return [Ordered]@{ result = 'waiting_for_user' ; text = $text ; matching_saved_videos = $matched.Count ; matching_programs = @($programs | Select-Object -First 20) ; note = [String]$script:msg.McpProposalNote }
}

#----------------------------------------------------------------------
# 設定の提案
#----------------------------------------------------------------------
function Get-WebSettingRule {
	<#
		.SYNOPSIS
			AIが変更を提案できる設定項目と、選べる値を返します。

		.DESCRIPTION
			選択肢から選ぶ項目と、数の項目のうち、変えても、番組や記録が消えず、更新も止まらないものだけです。
			番組を消す設定や、ツールの更新を止める設定、PCの名前が入る設定は、利用者が設定画面で変えます。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			項目の名前ごとに、Choices(選べる値)か、Min、Max。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$definition = Get-WebSettingDefinition
	$rules = [Ordered]@{}
	foreach ($entry in @(
			@('loopIntervalMin', 1, 1440), @('execLogRetentionDays', 1, 3650), @('multithreadNum', 1, 100), @('guiMaxExecLogLines', 100, 100000),
			@('parallelDownloadFileNum', 1, 20), @('parallelDownloadNumPerFile', 1, 50), @('rateLimit', 0, 1000000), @('ytdlTimeoutSec', 0, 86400), @('timeoutSec', 5, 600),
			@('minDownloadWorkDirCapacity', 100, 10000000), @('minDownloadBaseDirCapacity', 100, 10000000)
		)) { $rules[$entry[0]] = @{ Min = $entry[1] ; Max = $entry[2] } }
	$blocked = @(
		'cleanupDownloadBaseDir', 'cleanupSaveBaseDir', 'emptyDownloadBaseDir', 'deleteUnrenamedFile', 'deleteSubtitleLessOnMove', 'moveConflictAction',
		'updateChannel', 'disableUpdateYoutubedl', 'disableUpdateFfmpeg', 'disableCheckPowerShellUpdate', 'disableCheckTVerRecUpdate', 'disableCheckNotice', 'preferredYoutubedl', 'disableValidation', 'guiStartLoop'
	)
	foreach ($name in $definition.TrueFalseItems) { if ($name -cnotin $blocked) { $rules[$name] = @{ Choices = @([String]$script:msg.SettingTrue, [String]$script:msg.SettingFalse) } } }
	foreach ($name in $definition.Options.Keys) { if ($name -cnotin $blocked) { $rules[$name] = @{ Choices = @($definition.Options[$name]) } } }
	# いくつでも選べる項目は、すべてを選ぶ(する)か、何も選ばない(しない)かだけにする
	foreach ($name in $definition.CheckItems.Keys) { if ($name -cnotin $blocked) { $rules[$name] = @{ Choices = @([String]$script:msg.SettingTrue, [String]$script:msg.SettingFalse) } } }
	# 画質を選ぶ項目。自由に書ける項目なので、設定画面のボタンにある値だけにする
	$rules['ytdlOption'] = @{ Choices = @($definition.Presets['ytdlOption'].ForEach({ $_.Value }).Where({ $_ })) }
	return $rules
}

function Get-WebMcpSetting {
	<#
		.SYNOPSIS
			設定項目の名前、説明、いまの値を返します。認証情報、フォルダの場所、自由に書ける項目の内容は返しません。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param ()
	$schema = Get-WebSettingSchema
	$rules = Get-WebSettingRule
	$definition = Get-WebSettingDefinition
	$fixed = @($schema.overrides.ForEach({ $_.name }))
	$hidden = [System.Collections.Generic.List[String]]::new()
	$items = @(foreach ($item in $schema.items) {
			$rule = $rules[$item.name]
			$choices = @(if ($null -eq $rule) { $item.options } elseif ($rule.ContainsKey('Choices')) { $rule.Choices })
			# 選択肢も数の範囲もない項目には、フォルダの場所や認証情報が入ることがある
			if (($null -eq $rule) -and ($choices.Count -eq 0)) { $hidden.Add($item.label) ; continue }
			$isCustom = !(Test-WebSettingValue -Rule $(if ($null -ne $rule) { $rule } else { @{ Choices = $choices } }) -Value $item.value) -or ($item.name -cin $fixed)
			$entry = [Ordered]@{
				name = $item.name ; label = $item.label ; description = $item.desc
				value = $(if ($isCustom) { [String]$script:msg.McpSettingCustom } elseif ($item.value) { $item.value } else { 'default' })
				default = [String]$item.defaultText ; can_propose = ($null -ne $rule) -and !$isCustom
			}
			if ($choices.Count -gt 0) { $entry.choices = $choices } else { $entry.min = $rule.Min ; $entry.max = $rule.Max }
			if ($item.name -cin @($definition.Presets.Keys)) { $entry.choice_labels = @($definition.Presets[$item.name].Where({ $_.Value }).ForEach({ [String]$script:msg.($_.Label) })) }
			$entry
		})
	return [Ordered]@{ settings = $items ; not_shown = $hidden.ToArray() }
}

function Test-WebSettingValue {
	<#
		.SYNOPSIS
			設定の値が、選択肢か、数の範囲に入っているかどうかを返します。空文字列(デフォルト値)は、入っているとみなします。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $true)][Hashtable]$Rule,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Value
	)
	if (!$Value) { return $true }
	if ($Rule.ContainsKey('Choices')) { return $Value -cin $Rule.Choices }
	$number = 0
	return ($Value -cmatch '\A[0-9]{1,9}\z') -and [Int]::TryParse($Value, [Ref]$number) -and ($number -ge $Rule.Min) -and ($number -le $Rule.Max)
}

function Add-WebMcpSetting {
	<#
		.SYNOPSIS
			設定を変える提案を、TVerRecの画面に出します。変えるのは、利用者が画面で確かめたあとです。

		.PARAMETER Change
			name(項目の名前)と、value(新しい値。defaultなら、デフォルト値に戻す)の組。

		.PARAMETER Reason
			利用者に見せる理由。

		.OUTPUTS
			[Object]
			提案できなければ、理由の文字列。
	#>
	[OutputType([Object])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][Object[]]$Change,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Reason
	)
	if ($script:webProposals.Count -ge $script:webProposalMax) { return [String]$script:msg.McpProposalFull }
	$rules = Get-WebSettingRule
	$schema = Get-WebSettingSchema
	$fixed = @($schema.overrides.ForEach({ $_.name }))
	$items = [Ordered]@{}
	foreach ($entry in $Change) {
		$name = [String]$entry['name']
		$value = [String]$entry['value']
		if ($value -ceq 'default') { $value = '' }
		# 「する」「しない」は、AIがtrueやfalseと書くことがある
		$rule = if ($rules.Contains($name)) { $rules[$name] } else { $null }
		if (($null -ne $rule) -and $rule.ContainsKey('Choices') -and ($rule.Choices -ccontains [String]$script:msg.SettingTrue)) { if ($value -eq 'true') { $value = [String]$script:msg.SettingTrue } elseif ($value -eq 'false') { $value = [String]$script:msg.SettingFalse } }
		if (($null -eq $rule) -or ($name -cin $fixed)) { return ([String]$script:msg.McpSettingBlocked -f $name) }
		if (!(Test-WebSettingValue -Rule $rule -Value $value)) { return ([String]$script:msg.McpSettingInvalid -f $name) }
		$item = $schema.items.Where({ $_.name -ceq $name }, 'First')[0]
		# 自分で書いた式などは、置き換えない
		if (!(Test-WebSettingValue -Rule $rule -Value $item.value)) { return ([String]$script:msg.McpSettingBlocked -f $name) }
		# デフォルト値と同じ値を書いても、動きは変わらない
		if (($item.value -ceq $value) -or (!$item.value -and ($value -ceq [String]$item.defaultText))) { continue }
		$items[$name] = [Ordered]@{ name = $name ; label = $item.label ; desc = $item.desc ; from = $item.value ; to = $value ; defaultText = [String]$item.defaultText }
	}
	if ($items.Count -eq 0) { return [Ordered]@{ result = 'no_change' } }
	Add-WebProposal -Type 'setting' -Reason $Reason -Content @{ items = @($items.Values) }
	return [Ordered]@{ result = 'waiting_for_user' ; count = $items.Count ; note = [String]$script:msg.McpProposalNote }
}

function Set-WebProposedSetting {
	<#
		.SYNOPSIS
			利用者が画面で選んだ設定の変更を、設定ファイルに保存します。ほかの設定は変えません。

		.PARAMETER Change
			変える項目(Add-WebMcpSettingが作ったもの)。

		.OUTPUTS
			[String]
			変えたら空文字列。変えられなければ、理由。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面のボタンからのみ呼び出し、確認は画面で行う')]
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][Object[]]$Change)
	if ($Change.Count -eq 0) { return '' }
	$schema = Get-WebSettingSchema
	$values = @{}
	foreach ($item in $schema.items) { $values[$item.name] = $item.value }
	$fixed = @($schema.overrides.ForEach({ $_.name }))
	foreach ($item in $Change) {
		# 提案のあとに、設定が変わっていれば、上書きしない
		if (($values[$item.name] -cne $item.from) -or ($item.name -cin $fixed)) { return ([String]$script:msg.WebProposalSettingChanged -f $item.label) }
		$values[$item.name] = $item.to
	}
	$reason = Save-WebUserSetting -Values $values -Schedule $schema.schedule
	if ($reason) { return ([String]$script:msg.WebSettingNotSaved -f $reason) }
	try { Update-WebSetting }
	catch { return ([String]$script:msg.WebSettingLoadFailed -f $_.Exception.Message) }
	return ''
}

#----------------------------------------------------------------------
# 提案の追加
#----------------------------------------------------------------------
function Add-WebProposal {
	<#
		.SYNOPSIS
			確認を待つ提案に加えます。同じ種類の、同じ内容の提案があれば、置き換えます。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][ValidateSet('cleanup', 'ignore', 'setting')][String]$Type,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Reason,
		[Parameter(Mandatory = $true)][Hashtable]$Content
	)
	$proposal = [Ordered]@{ id = [Guid]::NewGuid().ToString('N') ; type = $Type ; reason = $Reason ; at = [DateTime]::Now.ToString('yyyy-MM-dd HH:mm') }
	foreach ($key in $Content.Keys) { $proposal[$key] = $Content[$key] }
	if ($Type -ceq 'ignore') { $script:webProposals.RemoveAll([Predicate[Object]] { Param ($Item) ($Item.type -ceq 'ignore') -and ($Item.text -ceq $Content.text) }) | Out-Null }
	$script:webProposals.Add($proposal)
	Add-WebLog -Type 'Information' -Text ([String]$script:msg.McpProposalLog)
}

#----------------------------------------------------------------------
# 提案への返事
#----------------------------------------------------------------------
function Complete-WebProposal {
	<#
		.SYNOPSIS
			提案への利用者の返事を受け取り、「はい」なら行います。TVerRecの画面からだけ呼び出します(AIからは呼び出せません)。

		.PARAMETER Id
			提案の番号。

		.PARAMETER Accept
			行うかどうか。

		.PARAMETER Item
			片付けの提案で利用者が選んだ番組の番号か、設定の提案で利用者が選んだ項目の名前。提案にないものは、消したり変えたりしません。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			ok、message。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面のボタンからのみ呼び出し、確認は画面で行う')]
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'スクリプトブロックの中で使っている(Id、Item)')]
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Id,
		[Parameter(Mandatory = $true)][Boolean]$Accept,
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][String[]]$Item
	)
	$proposal = $script:webProposals.Where({ $_.id -ceq $Id }, 'First')
	if ($proposal.Count -eq 0) { return [Ordered]@{ ok = $false ; message = [String]$script:msg.WebProposalGone } }
	$proposal = $proposal[0]
	$result = [Ordered]@{ ok = $true ; message = '' }
	if ($Accept -and ($proposal.type -ceq 'ignore')) {
		$file = Get-WebFileContent -Name 'btnIgnoreOpen'
		$text = $file.text
		if ($text -and !$text.EndsWith("`n")) { $text += "`n" }
		if ((Save-WebFileContent -Name 'btnIgnoreOpen' -Text ('{0}{1}{2}' -f $text, $proposal.text, "`n") -Stamp $file.stamp) -ne 'saved') { return [Ordered]@{ ok = $false ; message = [String]$script:msg.WebFileBusy } }
		$result.message = [String]$script:msg.WebProposalIgnoreDone -f $proposal.text
	} elseif ($Accept -and ($proposal.type -ceq 'setting')) {
		$chosen = @($proposal.items.Where({ $_.name -cin $Item }))
		$problem = Set-WebProposedSetting -Change $chosen
		if ($problem) { return [Ordered]@{ ok = $false ; message = $problem } }
		$result.message = [String]$script:msg.WebProposalSettingDone -f $chosen.Count
	} elseif ($Accept) {
		$chosen = @($proposal.items.Where({ $_.id -cin $Item }))
		$done = @(Remove-WebVideo -Video $chosen)
		$size = [Int64]0
		foreach ($video in $done) { $size += $video.size }
		$trashDays = Get-WebTrashDay
		$result.message = if ($trashDays -gt 0) { [String]$script:msg.WebProposalCleanupTrashed -f $done.Count, [Math]::Round($size / 1GB, 1), $trashDays } else { [String]$script:msg.WebProposalCleanupDone -f $done.Count, [Math]::Round($size / 1GB, 1) }
		if ($done.Count -lt $chosen.Count) { $result.message += "`n" + ([String]$script:msg.WebProposalCleanupRest -f ($chosen.Count - $done.Count)) }
		if ($done.Count -gt 0) { Get-WebVideoState -Refresh | Out-Null }
	}
	if ($result.message) { Add-WebLog -Type 'Information' -Text $result.message }
	$script:webProposals.Remove($proposal) | Out-Null
	return $result
}

function Get-WebTrashDay {
	<#
		.SYNOPSIS
			削除するファイルを、すぐに消さずに残す日数($script:trashRetentionDays)を返します。設定がなければ0です。

		.OUTPUTS
			[Int]
	#>
	[OutputType([Int])]
	Param ()
	if (!(Test-Path Variable:Script:trashRetentionDays)) { return 0 }
	return [Math]::Max(0, [Int]$script:trashRetentionDays)
}

function Remove-WebVideo {
	<#
		.SYNOPSIS
			番組のファイルと、同じ名前の字幕のファイルを消します。

		.DESCRIPTION
			削除するファイルを残す日数($script:trashRetentionDays)を設定しているときは、消す代わりに、保存場所の中の退避用のフォルダに移します。
			設定していないときは、元に戻せません。
			提案したときから大きさが変わったファイルと、まだ検証が終わっていない番組は消しません
			(検証の前に消すと、ダウンロードに失敗したとみなして、もう一度ダウンロードするため)。

		.PARAMETER Video
			消す番組(id、title、size)。

		.OUTPUTS
			[Object[]]
			消した番組。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '画面のボタンからのみ呼び出し、確認は画面で行う')]
	[OutputType([Object[]])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][Object[]]$Video)
	if ($Video.Count -eq 0) { return }
	$form = [System.Text.NormalizationForm]::FormC
	$unchecked = [System.Collections.Generic.HashSet[String]]::new([StringComparer]::Ordinal)
	$roots = @(if ((Get-WebTrashDay) -gt 0) { Get-WebVideoRoot })
	foreach ($record in @(Get-LatestHistory)) { if ($record.videoValidated -ne '1') { $unchecked.Add([System.IO.Path]::GetFileName(([String]$record.videoPath).Replace('\', '/')).Normalize($form)) | Out-Null } }
	foreach ($item in $Video) {
		$path = if ($null -ne $script:webVideoIndex) { [String]$script:webVideoIndex.Paths[$item.id] } else { '' }
		if (!$path -or $unchecked.Contains([System.IO.Path]::GetFileName($path).Normalize($form))) { continue }
		try {
			$file = [System.IO.FileInfo]::new((Resolve-WebVideoPath -Path $path))
			if (!$file.Exists -or ($file.Length -ne $item.size)) { continue }
			$base = [System.IO.Path]::Combine($file.DirectoryName, [System.IO.Path]::GetFileNameWithoutExtension($file.Name))
			$targets = @($file.FullName) + @(('.srt', '.vtt', '.ja.srt', '.ja.vtt').ForEach({ $base + $_ }).Where({ [System.IO.File]::Exists($_) }))
			# 番組のある保存場所。入れ子のときは、いちばん深いもの
			$root = @($roots.Where({ $file.FullName.StartsWith($_.TrimEnd('/', '\') + [System.IO.Path]::DirectorySeparatorChar, [StringComparison]::Ordinal) }) | Sort-Object -Property Length -Descending)
			foreach ($target in $targets) { if ($root.Count -gt 0) { Move-ToTrash -Path $target -BaseDir $root[0] } else { [System.IO.File]::Delete($target) } }
			$item
		} catch { Write-Warning ('{0}: {1}' -f $item.title, $_.Exception.Message) }
	}
}

#endregion 提案と確認
