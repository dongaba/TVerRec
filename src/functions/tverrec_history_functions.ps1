###################################################################################
#
#		TVerRec固有関数スクリプト(ダウンロード履歴の読み書き・整理・字幕の記録)
#
###################################################################################
<#
	.SYNOPSIS
		ダウンロード履歴の読み書き・整理・字幕の記録の関数を定義します。

	.NOTES
		このファイルはtverrec_functions.ps1から読み込まれます。
		単体で読み込まず、tverrec_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#region ダウンロード履歴関連
#----------------------------------------------------------------------
# ダウンロード履歴の最新履歴を取得
#----------------------------------------------------------------------
function Get-LatestHistory {
	<#
		.SYNOPSIS
			ダウンロード履歴ファイルから各ビデオページの最新の履歴を取得します。

		.DESCRIPTION
			ダウンロード履歴ファイルを読み込み、各ビデオページごとに
			最新のダウンロード日時を持つレコードを取得します。

		.OUTPUTS
			[PSCustomObject[]] 各ビデオページの最新履歴レコードの配列

		.EXAMPLE
			$latestHists = Get-LatestHistory

		.NOTES
			この関数は以下の処理を行います：
			1. 履歴ファイルをロック
			2. CSVファイルとして読み込み
			3. ビデオページごとにグループ化
			4. 各グループから最新のレコードを取得
			5. ロックを解除
	#>
	[OutputType([PSCustomObject])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$latestHists = @()
	try {
		Wait-FileLock $script:histLockFilePath
		$latestHists = Import-LatestHistoryRecord
	} catch { throw ($script:msg.LoadFailed -f $script:msg.HistFile) }	# * 履歴を読めないまま空で続行すると全番組を未ダウンロード扱いにしてしまうため、他のRead系関数と同様に例外とする
	finally { Unlock-File $script:histLockFilePath | Out-Null }
	return $latestHists
}

#----------------------------------------------------------------------
# ダウンロード履歴ファイルから、各ビデオページの最新の履歴を読み込み(ロックなし)
#----------------------------------------------------------------------
function Import-LatestHistoryRecord {
	<#
		.SYNOPSIS
			ダウンロード履歴ファイルを読み込み、ビデオページごとに最新のレコードを返します。

		.DESCRIPTION
			履歴ファイルのロックは取得しません。読み込みから追記までを1回のロックの中で行うときに、ロックを取得した状態で呼び出します。
			読み込むだけのときは、Get-LatestHistoryを使ってください。

		.OUTPUTS
			[PSCustomObject[]] 各ビデオページの最新履歴レコードの配列
	#>
	[OutputType([PSCustomObject])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# videoPageごとに最新のdownloadDateを持つレコードを取得
	# * downloadDateは秒単位のため、同じ秒のレコードは後から追記したほうを最新とする(Group-Objectはグループ内の順序を保ち、-Stableは同じ値の順序を保つ)
	# * videoValidatedの大小で選ぶと、先に追記した「3:チェック失敗」が後から追記した「1:チェック済」を覆ってしまう
	return (Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8 -ErrorAction Stop) |
		Group-Object -Property 'videoPage' |
		ForEach-Object { $_.Group | Sort-Object -Property downloadDate -Stable | Select-Object -Last 1 }
}

#----------------------------------------------------------------------
# ダウンロード履歴ファイルの更新状態を取得
#----------------------------------------------------------------------
function Get-HistoryFileStamp {
	<#
		.SYNOPSIS
			ダウンロード履歴ファイルの更新日時とサイズから、更新の有無を判定するための文字列を返します。

		.DESCRIPTION
			更新日時の精度が粗いファイルシステム(FAT、一部の共有フォルダなど)でも追記を検知できるよう、サイズも含めます。
			ファイルが読めない場合は空文字を返します。

		.OUTPUTS
			[String]
			「更新日時(Ticks):サイズ」の形式の文字列。
	#>
	[OutputType([String])]
	Param ()
	try {
		$histFile = [IO.FileInfo]::new($script:histFilePath)
		if (!$histFile.Exists) { return '' }
		return ('{0}:{1}' -f $histFile.LastWriteTimeUtc.Ticks, $histFile.Length)
	} catch { return '' }
}

#----------------------------------------------------------------------
# ダウンロード履歴のキャッシュを、履歴ファイルが更新されていれば読み直す
#----------------------------------------------------------------------
function Sync-LatestHistoryCache {
	<#
		.SYNOPSIS
			ダウンロード履歴のキャッシュを作成したあとに、履歴ファイルが更新されていれば、キャッシュを読み直します。

		.DESCRIPTION
			`$script:histCache`が設定されている場合だけ動作します。
			他のPCや別の処理(個別ダウンロードなど)が履歴ファイルに追記していれば、`$script:histCacheStamp`と一致しなくなるため、
			履歴ファイルを読み直し、ダウンロード済みIDのキャッシュ(`$script:histIdSet`)も作り直させます。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'スクリプト内のキャッシュ変数を更新するだけで、システムの状態は変更しない')]
	[OutputType([Void])]
	Param ()
	if (!(Test-Path Variable:Script:histCache) -or ($null -eq $script:histCache)) { return }
	$currentStamp = Get-HistoryFileStamp
	# * 更新状態が未記録のキャッシュは、現在の状態を基準として記録するだけで読み直さない
	if (!(Test-Path Variable:Script:histCacheStamp)) { $script:histCacheStamp = $currentStamp ; return }
	if ($currentStamp -eq $script:histCacheStamp) { return }
	Write-Debug ('{0} - History file was updated. Reloading.' -f $MyInvocation.MyCommand.Name)
	# * 読み込みの前に更新状態を記録する(読み込み中に追記されても、次回の判定で読み直される)
	$script:histCacheStamp = $currentStamp
	$script:histCache = @(Get-LatestHistory)
	$script:histIdSet = $null
}

#----------------------------------------------------------------------
# ダウンロード履歴の最新レコードを取得(一括ダウンロード中はキャッシュを使用)
#----------------------------------------------------------------------
function Get-LatestHistoryCached {
	<#
		.SYNOPSIS
			ダウンロード履歴の最新レコードを取得します。キャッシュがあればキャッシュを返します。

		.DESCRIPTION
			`$script:histCache`が設定されている場合は、履歴ファイルが更新されていない限り、読み直さずにその内容を返します。
			設定されていない場合は`Get-LatestHistory`で履歴ファイルを読み込みます。
			一括ダウンロードで番組ごとに履歴ファイル(CSV)の全件読み込みが走るのを避けるために使用します。

		.OUTPUTS
			[PSCustomObject[]] 各ビデオページの最新履歴レコードの配列

		.NOTES
			キャッシュは呼び出し元(download_bulk.ps1、generate_list.ps1)が設定・破棄します。
			他のPCや別の処理が履歴ファイルに追記した場合は、Sync-LatestHistoryCacheが読み直します。
	#>
	[OutputType([PSCustomObject])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if ((Test-Path Variable:Script:histCache) -and ($null -ne $script:histCache)) {
		Sync-LatestHistoryCache
		return $script:histCache
	}
	return (Get-LatestHistory)
}

#----------------------------------------------------------------------
# ダウンロード履歴のキャッシュに新しいレコードを反映
#----------------------------------------------------------------------
function Add-LatestHistoryCache {
	<#
		.SYNOPSIS
			ダウンロード履歴のキャッシュに、履歴ファイルへ追記したレコードを反映します。

		.DESCRIPTION
			`$script:histCache`が設定されている場合に、同じビデオページのレコードを新しいレコードで置き換えます。
			キャッシュが設定されていない場合は何もしません。

		.PARAMETER Record
			履歴ファイルに追記したレコードを指定します。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'スクリプト内のキャッシュ変数を更新するだけで、システムの状態は変更しない')]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $false)][AllowNull()][PSCustomObject]$Record)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (!(Test-LatestHistoryCacheActive) -or ($null -eq $Record)) { return }
	# * 配列への追加は全件のコピーになるため、初回にListへ変換する
	if ($script:histCache -isnot [System.Collections.Generic.List[Object]]) { $script:histCache = [System.Collections.Generic.List[Object]]::new([Object[]]@($script:histCache)) }
	$index = Get-HistoryCacheIndex
	$old = $null
	if ($index.ByPage.TryGetValue([String]$Record.videoPage, [Ref]$old)) {
		$script:histCache.Remove($old) | Out-Null
		# 置き換えるレコードの保存パスを索引から外す(残ると、同じパスの別の番組をダウンロード済みと誤判定するため)
		# * 別の番組のレコードが同じパスを持っていれば外さないよう、パスごとのレコード数で判定する(全件の走査はしない)
		if ($old -and $old.PSObject.Properties['videoPath'] -and $old.videoPath) { Remove-HistoryCachePath -Index $index -Path ([String]$old.videoPath) }
	}
	$script:histCache.Add($Record)
	$index.ByPage[[String]$Record.videoPage] = $Record
	if ($Record.PSObject.Properties['videoPath'] -and $Record.videoPath) { Add-HistoryCachePath -Index $index -Path ([String]$Record.videoPath) }
	# ダウンロード済みIDの集合は全件を作り直さず差分だけ更新する(字幕の再確認の対象は「ダウンロード済み」に含めない)
	if ((Test-Path Variable:Script:histIdSet) -and ($null -ne $script:histIdSet)) {
		$episodeID = ([String]$Record.videoPage).Replace('https://tver.jp/episodes/', '')
		if ((Test-SubtitleTrackingEnabled) -and $Record.PSObject.Properties['subtitle'] -and ($Record.subtitle -eq '0')) { $script:histIdSet.Remove($episodeID) | Out-Null }
		else { $script:histIdSet.Add($episodeID) | Out-Null }
	}
}

#----------------------------------------------------------------------
# ダウンロード履歴のキャッシュが有効かの判定
#----------------------------------------------------------------------
function Test-LatestHistoryCacheActive {
	<#
		.SYNOPSIS
			ダウンロード履歴のキャッシュ(`$script:histCache`)が設定されているかを返します。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ()
	return [Boolean]((Test-Path Variable:Script:histCache) -and ($null -ne $script:histCache))
}

#----------------------------------------------------------------------
# ダウンロード履歴のキャッシュの索引を取得
#----------------------------------------------------------------------
function Get-HistoryCacheIndex {
	<#
		.SYNOPSIS
			ダウンロード履歴のキャッシュを、ビデオページと保存パスで高速に検索するための索引を返します。

		.DESCRIPTION
			番組ごとにキャッシュの全件を走査しないよう、キャッシュから索引を作って使い回します。
			キャッシュの実体が差し替わった場合(読み直しなど)は、自動的に作り直します。

		.OUTPUTS
			[Hashtable]
			Source(索引の元のキャッシュ)、ByPage(videoPage→レコード)、Paths(videoPathの集合)を持つハッシュテーブル。
	#>
	[OutputType([Hashtable])]
	Param ()
	if ((Test-Path Variable:Script:histIndex) -and ($null -ne $script:histIndex) -and [Object]::ReferenceEquals($script:histIndex.Source, $script:histCache)) { return $script:histIndex }
	$byPage = [System.Collections.Generic.Dictionary[String, Object]]::new([System.StringComparer]::OrdinalIgnoreCase)
	$paths = [System.Collections.Generic.HashSet[String]]::new([System.StringComparer]::OrdinalIgnoreCase)
	# * 保存パスごとのレコード数。置き換えで古いパスを外すとき、別の番組が同じパスを持っていないかを全件の走査なしで判定するために使う
	$pathCounts = [System.Collections.Generic.Dictionary[String, Int]]::new([System.StringComparer]::OrdinalIgnoreCase)
	$index = @{ Source = $script:histCache ; ByPage = $byPage ; Paths = $paths ; PathCounts = $pathCounts }
	foreach ($record in $script:histCache) {
		if (!$record) { continue }
		if ($record.PSObject.Properties['videoPage'] -and $record.videoPage) { $byPage.TryAdd([String]$record.videoPage, $record) | Out-Null }
		if ($record.PSObject.Properties['videoPath'] -and $record.videoPath) { Add-HistoryCachePath -Index $index -Path ([String]$record.videoPath) }
	}
	$script:histIndex = $index
	return $script:histIndex
}

#----------------------------------------------------------------------
# ダウンロード履歴のキャッシュの索引に、保存パスを追加・削除
#----------------------------------------------------------------------
function Add-HistoryCachePath {
	<#
		.SYNOPSIS
			ダウンロード履歴のキャッシュの索引に保存パスを追加し、そのパスを持つレコード数を1増やします。
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][Hashtable]$Index, [Parameter(Mandatory = $true)][String]$Path)
	$count = 0
	$Index.PathCounts.TryGetValue($Path, [Ref]$count) | Out-Null
	$Index.PathCounts[$Path] = $count + 1
	$Index.Paths.Add($Path) | Out-Null
}
function Remove-HistoryCachePath {
	<#
		.SYNOPSIS
			ダウンロード履歴のキャッシュの索引で、保存パスを持つレコード数を1減らし、0になったらパスを索引から外します。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'スクリプト内のキャッシュの索引を更新するだけで、システムの状態は変更しない')]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][Hashtable]$Index, [Parameter(Mandatory = $true)][String]$Path)
	$count = 0
	if (!$Index.PathCounts.TryGetValue($Path, [Ref]$count)) { return }
	if ($count -le 1) {
		$Index.PathCounts.Remove($Path) | Out-Null
		$Index.Paths.Remove($Path) | Out-Null
	} else { $Index.PathCounts[$Path] = $count - 1 }
}

#----------------------------------------------------------------------
# ダウンロード履歴から、指定したビデオページのレコードを取得
#----------------------------------------------------------------------
function Get-LatestHistoryRecord {
	<#
		.SYNOPSIS
			ダウンロード履歴から、指定したビデオページのレコードを取得します。

		.DESCRIPTION
			キャッシュが有効な場合は索引で検索します。無効な場合は履歴を読み込んで検索します。
			見つからない場合は`$null`を返します。

		.PARAMETER VideoPage
			エピソードページのURLを指定します。

		.OUTPUTS
			[PSCustomObject]
	#>
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $true)][String]$VideoPage)
	if (Test-LatestHistoryCacheActive) {
		Sync-LatestHistoryCache
		$record = $null
		if ((Get-HistoryCacheIndex).ByPage.TryGetValue($VideoPage, [Ref]$record)) { return $record }
		return $null
	}
	$found = @(@(Get-LatestHistoryCached).Where({ $_ -and ($_.videoPage -eq $VideoPage) }, 'First'))
	if ($found.Count -ne 0) { return $found[0] }
	return $null
}

#----------------------------------------------------------------------
# ダウンロード対象外リストを取得(一括ダウンロード中はキャッシュを使用)
#----------------------------------------------------------------------
function Get-IgnoreListCached {
	<#
		.SYNOPSIS
			ダウンロード対象外番組のリストを取得します。キャッシュがあればキャッシュを返します。

		.DESCRIPTION
			`$script:ignoreCache`が設定されている場合は、ファイルを読み直さずにその内容を返します。
			設定されていない場合は`Read-IgnoreList`でファイルを読み込みます。

		.OUTPUTS
			[String[]] ダウンロード対象外番組名の配列

		.NOTES
			キャッシュは呼び出し元(download_bulk.ps1、generate_list.ps1)が設定・破棄します。
	#>
	[OutputType([String[]])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if ((Test-Path Variable:Script:ignoreCache) -and ($null -ne $script:ignoreCache)) { return $script:ignoreCache }
	return (Read-IgnoreList)
}

#----------------------------------------------------------------------
# 字幕の有無の記録と再ダウンロードが有効かの判定
#----------------------------------------------------------------------
function Test-SubtitleTrackingEnabled {
	<#
		.SYNOPSIS
			字幕の有無の記録と、字幕が追加された番組の再ダウンロードが有効かを判定します。

		.DESCRIPTION
			`$script:redownloadWhenSubtitleAdded`が有効で、字幕の埋め込みが有効、かつ、mp4形式のときだけ有効とみなします。
			(字幕を埋め込まない場合は、字幕の有無を判定する意味がないため)

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ()
	return [Boolean]($script:redownloadWhenSubtitleAdded -and $script:embedSubtitle -and ($script:videoContainerFormat -eq 'mp4'))
}

#----------------------------------------------------------------------
# 番組の字幕の有無をyoutube-dlで確認
#----------------------------------------------------------------------
function Get-VideoSubtitleStatus {
	<#
		.SYNOPSIS
			TVerの番組に字幕が提供されているかを、ダウンロード前に確認します。

		.DESCRIPTION
			エピソードJSONのisSubtitle(Get-VideoInfoが取得済み)が渡されたときは、それをそのまま使います。
			渡されなかったとき(取得できなかったとき)は、
			`yt-dlp --skip-download --print %(subtitles)j`で字幕の一覧だけを取得します。
			字幕があれば`1`、字幕がなければ`0`を返します。
			取得に失敗した場合(配信終了や通信エラーなど)は、字幕の有無を判断できないため空文字を返します。

		.PARAMETER EpisodePageURL
			エピソードページのURLを指定します。

		.OUTPUTS
			[String]
			`1`: 字幕あり、`0`: 字幕なし、空文字: 不明
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][String]$EpisodePageURL,
		[Object]$IsSubtitle = $null
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if ($IsSubtitle -is [Boolean]) { return $(if ($IsSubtitle) { '1' } else { '0' }) }
	$ytdlArgs = @('--ignore-config', '--skip-download', '--no-warnings', '--socket-timeout', '30', '--print', '%(subtitles)j')
	# * yt-dlpはOS・アーキテクチャごとの配置先に置くため、bin直下の共通のプラグインを明示して読み込ませる(yt-dlp・yt-dlp-nightlyのときだけ)
	$ytdlArgs += @(Get-YtdlPluginArgument)
	if ($script:proxyUrl) { $ytdlArgs += @('--geo-verification-proxy', $script:proxyUrl) }
	if (($script:ytdlRandomIp) -and (!$script:proxyUrl)) { $ytdlArgs += @('--xff', ('{0}/32' -f $script:jpIP)) }
	$ytdlArgs += $EpisodePageURL
	try {
		$output = @(& $script:ytdlPath @ytdlArgs 2>$null)
		if ($LASTEXITCODE -ne 0) { return '' }
		$text = ($output -join '').Trim()
		if (($text -eq 'NA') -or ($text -eq 'null')) { return '0' }	# 字幕がない番組はNAが返る
		$subtitles = $text | ConvertFrom-Json -ErrorAction Stop
		if ($subtitles -isnot [PSCustomObject]) { return '' }
		if (@($subtitles.PSObject.Properties).Count -gt 0) { return '1' }
		return '0'
	} catch { Write-Debug $_ ; return '' }
}

#----------------------------------------------------------------------
# 番組ファイルの字幕の有無をffprobeで確認
#----------------------------------------------------------------------
function Test-VideoFileHasSubtitle {
	<#
		.SYNOPSIS
			番組ファイルに字幕ストリームが含まれているかをffprobeで確認します。

		.PARAMETER VideoPath
			番組ファイルのパスを指定します。

		.OUTPUTS
			[Nullable[Boolean]]
			字幕があれば$true、なければ$false、確認できなければ$nullを返します。
	#>
	[OutputType([Object])]
	Param ([Parameter(Mandatory = $true)][String]$VideoPath)
	return Test-VideoFileHasStream -VideoPath $VideoPath -StreamType 's'
}

#----------------------------------------------------------------------
# 番組ファイルに指定した種類のストリームが含まれているかの確認
#----------------------------------------------------------------------
function Test-VideoFileHasStream {
	<#
		.SYNOPSIS
			番組ファイルに、音声や字幕のストリームが含まれているかをffprobeで確認します。

		.PARAMETER VideoPath
			番組ファイルのパスを指定します。

		.PARAMETER StreamType
			調べるストリームの種類を指定します。(a:音声、s:字幕)

		.OUTPUTS
			[Nullable[Boolean]]
			指定した種類のストリームがあれば$true、なければ$false、確認できなければ$nullを返します。
	#>
	[OutputType([Object])]
	Param (
		[Parameter(Mandatory = $true)][String]$VideoPath,
		[Parameter(Mandatory = $true)][ValidateSet('a', 's')][String]$StreamType
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (!(Test-Path -LiteralPath $VideoPath -PathType Leaf)) { return $null }
	if (!(Test-Path -LiteralPath $script:ffprobePath -PathType Leaf)) { return $null }
	$probeOutPath = Join-Path ([IO.Path]::GetTempPath()) ('tverrec_streamprobe_{0}.txt' -f [Guid]::NewGuid().ToString('N'))
	try {
		$probeArgs = ('-v error -select_streams {0} -show_entries stream=index -of csv=p=0 "{1}"' -f $StreamType, $VideoPath)
		$probe = Start-Process -FilePath $script:ffprobePath -ArgumentList $probeArgs -RedirectStandardOutput $probeOutPath -NoNewWindow -Wait -PassThru
		if (($probe.ExitCode -ne 0) -or !(Test-Path -LiteralPath $probeOutPath)) { return $null }
		return [Boolean](@(Get-Content -LiteralPath $probeOutPath -Encoding UTF8 | Where-Object { $_.Trim() -ne '' }).Count -gt 0)
	} catch { Write-Debug $_ ; return $null }
	finally { Remove-Item -LiteralPath $probeOutPath -Force -ErrorAction SilentlyContinue }
}

#----------------------------------------------------------------------
# ダウンロード履歴にsubtitle列があるかの判定
#----------------------------------------------------------------------
function Test-HistorySubtitleColumn {
	<#
		.SYNOPSIS
			ダウンロード履歴ファイルに字幕の有無を記録する列(subtitle)があるかを判定します。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ()
	if ((Test-Path Variable:Script:histHasSubtitleColumn) -and $script:histHasSubtitleColumn) { return $true }
	try {
		$reader = [IO.StreamReader]::new($script:histFilePath, [Text.Encoding]::UTF8, $true)
		try { $header = $reader.ReadLine() } finally { $reader.Dispose() }
	} catch { return $false }
	$has = [Boolean]($header -and ($header -match '(^|,)"?subtitle"?(,|$)'))
	if ($has) { $script:histHasSubtitleColumn = $true }
	return $has
}

#----------------------------------------------------------------------
# ダウンロード履歴にsubtitle列を追加
#----------------------------------------------------------------------
function Add-HistorySubtitleColumn {
	<#
		.SYNOPSIS
			ダウンロード履歴ファイルに字幕の有無を記録する列(subtitle)を追加します。

		.DESCRIPTION
			既存の履歴の字幕の有無は不明なので、追加する列は空にします。
			すでに列がある場合は何もしません。
			追加前の履歴は`history.csv.bak`に退避します。

		.OUTPUTS
			[String]
			`Exists`: すでに列がある、`Added`: 追加した、`Failed`: 追加に失敗した
	#>
	[OutputType([String])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (Test-HistorySubtitleColumn) { return 'Exists' }
	$locked = $false
	$tempPath = $null
	try {
		Wait-FileLock $script:histLockFilePath
		$locked = $true
		# ロックを待つ間に他のプロセスが追加した場合
		if (Test-HistorySubtitleColumn) { return 'Exists' }
		$tempPath = '{0}.{1}.tmp' -f $script:histFilePath, [Guid]::NewGuid().ToString('N')
		$hists = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8 -ErrorAction Stop)
		if ($hists.Count -gt 0) {
			$hists | Select-Object -Property *, @{ Name = 'subtitle' ; Expression = { '' } } | Export-Csv -LiteralPath $tempPath -Encoding UTF8 -ErrorAction Stop
		} else {
			$reader = [IO.StreamReader]::new($script:histFilePath, [Text.Encoding]::UTF8, $true)
			try { $header = $reader.ReadLine() } finally { $reader.Dispose() }
			if ([String]::IsNullOrWhiteSpace($header)) { throw 'History CSV header is missing.' }
			[IO.File]::WriteAllText($tempPath, ('{0},"subtitle"{1}' -f $header, [Environment]::NewLine), [Text.UTF8Encoding]::new($false))
		}
		Move-TempFileOver -TempPath $tempPath -Path $script:histFilePath -BackupPath ('{0}.bak' -f $script:histFilePath)
		$script:histHasSubtitleColumn = $true
		return 'Added'
	} catch { Write-Debug $_ ; return 'Failed' }
	finally {
		try { if ($null -ne $tempPath -and [IO.File]::Exists($tempPath)) { [IO.File]::Delete($tempPath) } }
		finally { if ($locked) { Unlock-File $script:histLockFilePath | Out-Null } }
	}
}

#----------------------------------------------------------------------
# ダウンロード履歴に、番組の状態を更新するレコードを追記
#----------------------------------------------------------------------
function Add-HistoryRecord {
	<#
		.SYNOPSIS
			内容を変更した番組の履歴レコードを、現在の日時でダウンロード履歴に追記します。

		.DESCRIPTION
			ダウンロード履歴は、番組ごとに、日時(downloadDate)が最も新しいレコードを有効とします。
			続けて追記したレコードの日時が同じにならないよう、追記したあと、1秒待ちます。
			追記できなかったときは、例外にせず、警告を表示します。

		.PARAMETER Record
			追記するレコードを指定します。downloadDateは、現在の日時に書き換えます。

		.OUTPUTS
			[Boolean]
			追記できたときは$true、できなかったときは$false。

		.EXAMPLE
			$targetHist.videoValidated = '1'
			Add-HistoryRecord -Record $targetHist | Out-Null
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)]$Record)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$Record.downloadDate = Get-TimeStamp
	Wait-FileLock $script:histLockFilePath
	try { $Record | Add-CsvRecordWithRetry -Path $script:histFilePath ; Start-Sleep -Seconds 1 ; return $true }
	catch { Write-Warning ($script:msg.HistUpdateFailed) ; Write-Warning ('　{0}' -f $_.Exception.Message) ; return $false }
	finally { Unlock-File $script:histLockFilePath | Out-Null }
}

#----------------------------------------------------------------------
# ダウンロード履歴の字幕の有無を更新
#----------------------------------------------------------------------
function Set-HistorySubtitleStatus {
	<#
		.SYNOPSIS
			ダウンロード履歴の字幕の有無を更新するレコードを追記します。

		.PARAMETER VideoHist
			更新対象の番組の履歴レコード(Get-LatestHistoryで取得したもの)を指定します。

		.PARAMETER Status
			`1`: 字幕あり、`0`: 字幕なし、空文字: 不明
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)]$VideoHist,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Status
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (!(Test-HistorySubtitleColumn)) { return }
	if (!$PSCmdlet.ShouldProcess($script:histFilePath, 'Update subtitle status')) { return }
	$record = $VideoHist.PSObject.Copy()
	$record.subtitle = $Status
	Add-HistoryRecord -Record $record | Out-Null
}

#----------------------------------------------------------------------
# 字幕の再確認の対象をダウンロード済みから除外
#----------------------------------------------------------------------
function Remove-SubtitleRecheckTarget {
	<#
		.SYNOPSIS
			ダウンロード履歴から、字幕の再確認の対象になる番組(字幕なしで保存済み)を除きます。

		.DESCRIPTION
			ダウンロード済みの番組を判定する際に、字幕の再確認の対象を「ダウンロード済み」に含めないために使用します。
			字幕の再確認が有効でない場合は、履歴をそのまま返します。

		.PARAMETER Hist
			ダウンロード履歴のレコードを指定します。

		.OUTPUTS
			[Object[]]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '履歴のレコードを絞り込んで返すだけで、システムの状態は変更しない')]
	[OutputType([Object[]])]
	Param ([Parameter(Mandatory = $true)][AllowNull()][AllowEmptyCollection()][Object[]]$Hist)
	if (!(Test-SubtitleTrackingEnabled)) { return @($Hist) }
	return @($Hist.Where({ !($_.PSObject.Properties['subtitle'] -and ($_.subtitle -eq '0')) }))
}

#----------------------------------------------------------------------
# 字幕の再確認の対象のエピソードIDの集合を取得
#----------------------------------------------------------------------
function Get-SubtitleRecheckIDSet {
	<#
		.SYNOPSIS
			字幕の再確認の対象になる番組(字幕なしで保存済み)の、エピソードIDの集合(HashSet)を返します。

		.DESCRIPTION
			字幕の再確認が有効でない場合は、履歴を読まずに、空の集合を返します。

		.OUTPUTS
			[System.Collections.Generic.HashSet[String]] 大文字小文字を区別しないエピソードIDの集合
	#>
	[OutputType([System.Collections.Generic.HashSet[String]])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$idSet = [System.Collections.Generic.HashSet[String]]::new([System.StringComparer]::OrdinalIgnoreCase)
	if (Test-SubtitleTrackingEnabled) {
		foreach ($record in @(Get-LatestHistoryCached)) {
			if ($record -and $record.videoPage -and $record.PSObject.Properties['subtitle'] -and ($record.subtitle -eq '0')) { $idSet.Add($record.videoPage.Replace('https://tver.jp/episodes/', '')) | Out-Null }
		}
	}
	return , $idSet
}

#----------------------------------------------------------------------
# ダウンロード履歴データの成形
#----------------------------------------------------------------------
function Format-HistoryRecord {
	<#
		.SYNOPSIS
			ビデオ情報をダウンロード履歴レコードの形式に整形します。

		.DESCRIPTION
			ビデオ情報オブジェクトを参照で受け取り、ダウンロード履歴ファイルに
			保存するための形式に整形します。

		.PARAMETER VideoInfo
			ビデオ情報を含むオブジェクトを参照で指定します。

		.OUTPUTS
			[PSCustomObject]
			ダウンロード履歴レコード。以下のプロパティを含みます：
			- videoPage: エピソードページのURL
			- videoSeriesPage: シリーズページのURL
			- genre: ジャンル
			- series: シリーズ名
			- season: シーズン名
			- title: エピソードタイトル
			- media: メディア名
			- broadcastDate: 放送日
			- downloadDate: ダウンロード日時
			- videoDir: ビデオディレクトリ
			- videoName: ビデオファイル名
			- videoPath: ビデオファイルの相対パス
			- videoValidated: 検証状態
			- subtitle: 字幕の有無(1:字幕あり、0:字幕なし、2:字幕の追加による再ダウンロード済み、空:不明)

		.EXAMPLE
			$historyRecord = Format-HistoryRecord -VideoInfo $VideoInfo

		.NOTES
			この関数は以下の処理を行います：
			1. ビデオ情報から必要なデータを抽出
			2. ダウンロード履歴レコードの形式に整形
			3. 整形したレコードを返す
	#>
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$VideoInfo)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	return [PSCustomObject]@{
		videoPage       = $VideoInfo.episodePageURL
		videoSeriesPage = $VideoInfo.seriesPageURL
		genre           = $VideoInfo.keyword
		series          = $VideoInfo.seriesName
		season          = $VideoInfo.seasonName
		title           = $VideoInfo.episodeName
		media           = $VideoInfo.mediaName
		broadcastDate   = $VideoInfo.broadcastDate
		downloadDate    = Get-TimeStamp
		videoDir        = $VideoInfo.fileDir
		videoName       = $VideoInfo.fileName
		videoPath       = $VideoInfo.fileRelPath
		videoValidated  = $VideoInfo.validated
		subtitle        = if ($VideoInfo.PSObject.Properties['subtitle']) { [String]$VideoInfo.subtitle } else { '' }
	}
}

#----------------------------------------------------------------------
# ダウンロードリストの番組を、ダウンロードせずにダウンロード履歴に追記
#----------------------------------------------------------------------
function Add-ListRecordToHistory {
	<#
		.SYNOPSIS
			ダウンロードリストの番組を、ダウンロードしたことにして、ダウンロード履歴に追記します。

		.DESCRIPTION
			履歴に登録した番組は、リスト作成・一括ダウンロード・リストダウンロードで飛ばされます。
			番組のファイルはないので、ダウンロード対象外の番組と同じく、ファイル名を'-- IGNORED --'にします(整合性検証と統計の対象になりません)。
			すでに履歴にある番組は、ダウンロードの記録を隠さないよう、追記しません。
			ただし、最新の履歴が「3:チェック失敗」の番組は、履歴の整理で消えてまた取り直されるため、追記します。
			履歴ファイルのロックは取得しません。呼び出し元で、ロックを取得した状態で使用してください。

		.PARAMETER ListRecord
			ダウンロードリストの行を指定します。episodeIDの先頭の「#」(ダウンロード対象外の印)は除きます。

		.OUTPUTS
			[Void]
			この関数は値を返しません。エピソードIDを読み取れない行があればFormatException、追記に失敗すればその例外をスローします(どちらも、1件も追記しません)。
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][Object[]]$ListRecord)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$newHists = [Ordered]@{}
	foreach ($record in $ListRecord) {
		# 古い版で作ったリストには無い列があるので、無ければ空にする
		$value = @{}
		foreach ($name in 'episodeID', 'seriesPageURL', 'keyword', 'seriesName', 'seasonName', 'episodeName', 'media', 'broadcastDate') {
			$value[$name] = if ($record.PSObject.Properties[$name]) { [String]$record.$name } else { '' }
		}
		$episodeID = $value.episodeID -replace '^#', ''
		if ($episodeID -notmatch '\A[A-Za-z0-9_-]+\z') { throw [System.FormatException]::new($script:msg.WebTableMoveInvalid) }
		$videoPage = 'https://tver.jp/episodes/{0}' -f $episodeID
		$newHists[$videoPage] = Format-HistoryRecord ([PSCustomObject]@{
				episodePageURL = $videoPage
				seriesPageURL  = $value.seriesPageURL
				keyword        = $value.keyword
				seriesName     = $value.seriesName
				seasonName     = $value.seasonName
				episodeName    = $value.episodeName
				mediaName      = $value.media
				broadcastDate  = $value.broadcastDate
				fileDir        = ''
				fileName       = '-- IGNORED --'
				fileRelPath    = '-- IGNORED --'
				validated      = '0'
			})
	}
	if (Test-Path -LiteralPath $script:histFilePath -PathType Leaf) {
		foreach ($hist in @(Import-LatestHistoryRecord)) {
			if ($hist -and $newHists.Contains([String]$hist.videoPage) -and ($hist.videoValidated -ne '3')) { $newHists.Remove([String]$hist.videoPage) }
		}
	}
	if ($newHists.Count -eq 0) { return }
	@($newHists.Values) | Add-CsvRecordWithRetry -Path $script:histFilePath
	Start-Sleep -Seconds 1
}

#----------------------------------------------------------------------
# ダウンロード履歴ファイルの安全な保存(一時ファイル経由で置換)
#----------------------------------------------------------------------
function Save-HistoryFile {
	<#
		.SYNOPSIS
			ダウンロード履歴ファイルを、一時ファイル経由で安全に書き換えます。

		.DESCRIPTION
			履歴の内容をいったん一時ファイルに書き出し、書き出しが成功してから履歴ファイルと置換します。
			書き出し中に失敗したり、処理が強制停止されたりしても、元の履歴ファイルは変更されません。
			置換時には直前の履歴を「.bak」として退避します。
			呼び出し元で履歴ファイルのロック(Wait-FileLock)を取得した状態で使用してください。

		.PARAMETER Records
			CSV形式で保存するレコードを指定します。0件の場合は元のCSVヘッダーだけを残します。

		.PARAMETER Lines
			テキスト行として保存する内容を指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。失敗時は例外をスローします。
	#>
	[CmdletBinding(DefaultParameterSetName = 'Csv')]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true, ParameterSetName = 'Csv')][AllowEmptyCollection()][AllowNull()][Object[]]$Records,
		[Parameter(Mandatory = $true, ParameterSetName = 'Text')][AllowEmptyCollection()][AllowNull()][String[]]$Lines
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$tempPath = '{0}.{1}.tmp' -f $script:histFilePath, [Guid]::NewGuid().ToString('N')
	try {
		if ($PSCmdlet.ParameterSetName -eq 'Text') {
			if ($Lines) { $Lines | Set-Content -LiteralPath $tempPath -Encoding UTF8 -ErrorAction Stop }
			else { New-Item -ItemType File -Path $tempPath -Force -ErrorAction Stop | Out-Null }
		} elseif ($null -ne $Records -and @($Records).Count -gt 0) {
			$Records | Export-Csv -LiteralPath $tempPath -Encoding UTF8 -ErrorAction Stop
		} else {
			# 全件削除でもCSVヘッダーを残し、次回の追記を読み取れるようにする
			$reader = [IO.StreamReader]::new($script:histFilePath, [Text.Encoding]::UTF8, $true)
			try { $header = $reader.ReadLine() } finally { $reader.Dispose() }
			if ([String]::IsNullOrWhiteSpace($header)) { throw 'History CSV header is missing.' }
			[IO.File]::WriteAllText($tempPath, $header + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
		}
		Move-TempFileOver -TempPath $tempPath -Path $script:histFilePath -BackupPath ('{0}.bak' -f $script:histFilePath)
	} finally {
		try { if ([IO.File]::Exists($tempPath)) { [IO.File]::Delete($tempPath) } } catch { Write-Debug $_.Exception.Message }
	}
}

#----------------------------------------------------------------------
# ダウンロード履歴の日時の形をそろえる
#----------------------------------------------------------------------
function ConvertTo-HistoryDateText {
	<#
		.SYNOPSIS
			ダウンロード履歴の日時を、TVerRecが書く形(yyyy-MM-dd HH:mm:ss)にそろえて返します。

		.DESCRIPTION
			履歴のCSVをExcelなどで保存し直すと、日時が「2026/12/5 9:03」のような形に変わるためです。
			年から始まる形のほか、このPCの地域の設定で使う形(「12/5/2026 9:03」など)も読み取ります。

		.PARAMETER Text
			履歴に書かれている日時を指定します。

		.OUTPUTS
			[String]
			そろえた日時。日時として読み取れない場合は、空の文字列。

		.EXAMPLE
			ConvertTo-HistoryDateText -Text '2026/12/5 9:03'
			「2026-12-05 09:03:00」を返す
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$Text)
	$format = 'yyyy-MM-dd HH:mm:ss'
	$invariant = [Globalization.CultureInfo]::InvariantCulture
	$style = [Globalization.DateTimeStyles]::None
	$date = [DateTime]::MinValue
	# * ほとんどの行は元の形のままなので、先に調べる
	if ([DateTime]::TryParseExact($Text, $format, $invariant, $style, [Ref]$date)) { return $Text }
	$yearFirst = [String[]]@('yyyy/M/d H:m:s', 'yyyy/M/d H:m', 'yyyy/M/d', 'yyyy-M-d H:m:s', 'yyyy-M-d H:m', 'yyyy-M-d')
	if ([DateTime]::TryParseExact($Text, $yearFirst, $invariant, $style, [Ref]$date)) { return $date.ToString($format, $invariant) }
	# * 4桁の年がないもの(時刻だけなど)は、今日の日付で補われて、壊れた行を正しい行として扱ってしまうため、読み取らない
	if (($Text -match '\d{4}') -and [DateTime]::TryParse($Text, [Globalization.CultureInfo]::CurrentCulture, $style, [Ref]$date)) { return $date.ToString($format, $invariant) }
	return ''
}

#----------------------------------------------------------------------
# ダウンロード履歴の行を、文字コードを確かめて読み込み
#----------------------------------------------------------------------
function Read-HistoryLine {
	<#
		.SYNOPSIS
			ダウンロード履歴ファイルを、行ごとに読み込みます。

		.DESCRIPTION
			履歴はUTF-8ですが、日本語版のExcelで「CSV(コンマ区切り)」として保存すると、シフトJISに変わります。
			その後にTVerRecが追記すると、1つのファイルに両方の文字コードが混ざるため、UTF-8として読めない行だけを、シフトJISとして読みます。

		.OUTPUTS
			[String[]]
			履歴ファイルの行。
	#>
	[OutputType([String[]])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$bytes = [IO.File]::ReadAllBytes($script:histFilePath)
	$strictUtf8 = [Text.UTF8Encoding]::new($false, $true)
	$pattern = '\r\n|\n|\r'
	try { $lines = $strictUtf8.GetString($bytes).TrimStart([Char]0xFEFF) -split $pattern }
	catch {
		$latin1 = [Text.Encoding]::GetEncoding(28591)	# * [Text.Encoding]::Latin1は、PowerShell 7.0にない
		$shiftJis = [Text.Encoding]::GetEncoding(932)
		$lines = foreach ($line in ($latin1.GetString($bytes) -split $pattern)) {
			$lineBytes = $latin1.GetBytes($line)
			try { $strictUtf8.GetString($lineBytes).TrimStart([Char]0xFEFF) } catch { $shiftJis.GetString($lineBytes) }
		}
	}
	return @($lines).Where({ $_ -ne '' })
}

#----------------------------------------------------------------------
# ダウンロード履歴の不整合を解消
#----------------------------------------------------------------------
function Optimize-HistoryFile {
	<#
		.SYNOPSIS
			ダウンロード履歴ファイルの不整合を解消します。

		.DESCRIPTION
			ダウンロード履歴ファイルの不整合を解消します。
			NULL文字を含む行を削除し、videoValidatedとdownloadDateの形式を検証します。
			Excelなどで保存し直して、文字コードやdownloadDateの形が変わった行は、削除せずに元の形に戻します。
			番組のURLがあるのにdownloadDateを読み取れない行は、もう一度ダウンロードしないように、現在の日時にして残します。
			行を削除するときは、件数を警告し、削除する前の履歴を「history.csv.日時.bak」に残します(「history.csv.bak」は、整合性検証のたびに上書きされるため)。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.NOTES
			この関数は以下の処理を行います：
			1. 履歴ファイルをロック
			2. NULL文字を含む行を削除
			3. videoValidatedとdownloadDateの形式を検証
			4. 検証に合格したレコードのみを残す
	#>
	[OutputType([Void])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	try {
		Wait-FileLock $script:histLockFilePath
		$originalLists = @(Read-HistoryLine)
		# NULL文字(0x00)を含む行をフィルタリング
		$cleanedHist = $originalLists.Where({ $_ -notmatch "`0" })
		# 一時ファイル経由で置換(途中で失敗・強制停止されても元の履歴は壊れない)
		try { Save-HistoryFile -Lines $cleanedHist }
		finally { Start-Sleep -Seconds 1 }
	} catch { Write-Warning ($script:msg.OptimizeHistFailed) }
	finally { Unlock-File $script:histLockFilePath | Out-Null }
	try {
		Wait-FileLock $script:histLockFilePath
		$originalLists = Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8
		# downloadDateの形をそろえる(日付に変換できないものは、番組のURLがあれば現在の日時、なければ空になる)
		$now = Get-TimeStamp
		foreach ($hist in $originalLists) {
			if ($null -eq $hist.downloadDate) { continue }
			$hist.downloadDate = ConvertTo-HistoryDateText -Text $hist.downloadDate
			if (!$hist.downloadDate -and ($hist.videoPage -match '^https?://\S+$')) { $hist.downloadDate = $now }
		}
		# videoValidatedがNullでなく、整数に変換可能。downloadDateが日付に変換できるものを残す
		$cleanedHist = $originalLists.Where({ ($null -ne $_.videoValidated) -and [Int]::TryParse($_.videoValidated, [Ref]0) -and $_.downloadDate })
		$removedCount = @($originalLists).Count - $cleanedHist.Count
		if ($removedCount -gt 0) {
			$backupPath = '{0}.{1}.bak' -f $script:histFilePath, (Get-Date -Format 'yyyyMMdd_HHmmss')
			Copy-Item -LiteralPath $script:histFilePath -Destination $backupPath -Force -ErrorAction Stop
			Write-Warning ($script:msg.HistoryBrokenRecordRemoved -f $removedCount, $backupPath)
		}
		# 一時ファイル経由で置換(途中で失敗・強制停止されても元の履歴は壊れない)
		try { Save-HistoryFile -Records $cleanedHist }
		finally { Start-Sleep -Seconds 1 }
	} catch {
		Write-Warning ($script:msg.OptimizeHistFailed)
	} finally {
		Unlock-File $script:histLockFilePath | Out-Null
		Remove-Variable -Name cleanedHist -ErrorAction SilentlyContinue
	}
}

#----------------------------------------------------------------------
# 指定日以上前に処理したものはダウンロード履歴から削除
#----------------------------------------------------------------------
function Limit-HistoryFile {
	<#
		.SYNOPSIS
			指定された期間より古いダウンロード履歴を削除します。

		.DESCRIPTION
			指定された期間より古いダウンロード履歴を削除します。
			保持期間を過ぎたレコードは履歴ファイルから削除されます。

		.PARAMETER RetentionPeriod
			履歴を保持する期間（日数）を指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.EXAMPLE
			Limit-HistoryFile -RetentionPeriod 30

		.NOTES
			この関数は以下の処理を行います：
			1. 履歴ファイルをロック
			2. 指定期間より古いレコードをフィルタリング
			3. フィルタリングされたレコードを履歴ファイルに保存
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'スクリプトブロックの中で使っている(RetentionPeriod)')]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][Int32]$RetentionPeriod)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	try {
		Wait-FileLock $script:histLockFilePath
		$originalLists = Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8
		$purgedHist = $originalLists.Where({ [DateTime]::ParseExact($_.downloadDate, 'yyyy-MM-dd HH:mm:ss', $null) -gt (Get-Date).AddDays(-1 * $RetentionPeriod) })
		# 一時ファイル経由で置換(途中で失敗・強制停止されても元の履歴は壊れない)
		try { Save-HistoryFile -Records $purgedHist }
		finally { Start-Sleep -Seconds 1 }
	} catch {
		Write-Warning ($script:msg.CleanupHistFailed)
	} finally {
		Unlock-File $script:histLockFilePath | Out-Null
		Remove-Variable -Name retentionPeriod, purgedHist -ErrorAction SilentlyContinue
	}
}

#----------------------------------------------------------------------
# ダウンロード履歴の重複削除
#----------------------------------------------------------------------
function Repair-HistoryFile {
	<#
		.SYNOPSIS
			ダウンロード履歴から重複を削除します。

		.DESCRIPTION
			ダウンロード履歴から重複を削除します。
			videoPageごとに最新のdownloadDateを持つレコードを残し、
			videoValidatedが「3:チェック失敗」のものと同じvideoPageを持つレコードを削除します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.NOTES
			この関数は以下の処理を行います：
			1. videoPageごとに最新のdownloadDateを持つレコードを取得
			2. videoValidatedが「3:チェック失敗」のものと同じvideoPageを持つレコードを削除
			3. 重複削除されたレコードを履歴ファイルに保存
	#>
	[OutputType([Void])]
	Param ()
	$locked = $false
	$tempPath = $null
	try {
		# 読み込みから置換まで同じロックを保持し、途中の追記を失わないようにする
		Wait-FileLock $script:histLockFilePath
		$locked = $true
		$latestHists = @(Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8 -ErrorAction Stop |
				Group-Object -Property 'videoPage' |
				ForEach-Object { $_.Group | Sort-Object -Property downloadDate -Stable | Select-Object -Last 1 })	# * 同じ秒のレコードは後から追記したほうを最新とする(Get-LatestHistoryと同じ)
		$uniquedHist = @($latestHists.Where({ $_.videoValidated -ne '3' }))
		$tempPath = '{0}.{1}.tmp' -f $script:histFilePath, [Guid]::NewGuid().ToString('N')
		if ($uniquedHist.Count -gt 0) {
			$uniquedHist | Export-Csv -LiteralPath $tempPath -Encoding UTF8 -ErrorAction Stop
		} else {
			# 全件削除でもCSVヘッダーを残し、次回の追記を読み取れるようにする
			$reader = [IO.StreamReader]::new($script:histFilePath, [Text.Encoding]::UTF8, $true)
			try { $header = $reader.ReadLine() } finally { $reader.Dispose() }
			if ([String]::IsNullOrWhiteSpace($header)) { throw 'History CSV header is missing.' }
			[IO.File]::WriteAllText($tempPath, $header + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
		}
		# 一時ファイルの保存失敗時は元履歴に触れず、置換時に直前の履歴を退避する
		Move-TempFileOver -TempPath $tempPath -Path $script:histFilePath -BackupPath ('{0}.bak' -f $script:histFilePath)
	} catch {
		Write-Debug $_.Exception.Message
		Write-Warning ($script:msg.DistinctHistFailed)
	} finally {
		try {
			if ($null -ne $tempPath -and [IO.File]::Exists($tempPath)) { [IO.File]::Delete($tempPath) }
		} finally {
			if ($locked) { Unlock-File $script:histLockFilePath | Out-Null }
		}
	}

}
#endregion ダウンロード履歴関連
