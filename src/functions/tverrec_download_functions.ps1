###################################################################################
#
#		TVerRec固有関数スクリプト(TVer番組のダウンロード処理、保存ファイル名の決定)
#
###################################################################################
<#
	.SYNOPSIS
		TVer番組のダウンロード処理、保存ファイル名の決定の関数を定義します。

	.NOTES
		このファイルはtverrec_functions.ps1から読み込まれます。
		単体で読み込まず、tverrec_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#region ダウンロード関連
#----------------------------------------------------------------------
# ダウンロード対象外リストと合致する番組を、対象外として履歴用レコードにする
#----------------------------------------------------------------------
function Register-IgnoredVideo {
	<#
		.SYNOPSIS
			番組がダウンロード対象外リストと合致するか確認し、合致すれば対象外として履歴用のレコードを作成します。

		.DESCRIPTION
			ダウンロード対象外リストを順に確認し、最初に合致した行について次の処理を行います。
			1. 対象外リストの並び順を更新(使用した行を上に移動)
			2. 警告を表示
			3. 番組情報のvalidatedを'0'、fileNameとfileRelPathを'-- IGNORED --'に変更
			4. 履歴用のレコードをResultに格納
			合致する行がなければ、番組情報を変更せず、Resultも変更しません。
			MainEpisodeOnlyを指定したときは、予告や解説放送版などの本編ではない番組も、同じように対象外にします。

		.PARAMETER VideoInfo
			番組情報を指定します。合致した場合は、この番組情報が変更されます。

		.PARAMETER MainEpisodeOnly
			本編ではない番組(予告、解説放送版など)も対象外にします。

		.PARAMETER NonMainKind
			MainEpisodeOnlyを指定したときに、対象外にする種類(trailer、sign など)を指定します。省略すると、すべての種類です。

		.PARAMETER SkipRebroadcast
			保存済みの話が、放送日を変えてもう一度配信されたものも対象外にします。

		.PARAMETER Result
			合致した場合に、履歴用のレコードを格納する変数を参照で指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。呼び出し元の出力を汚さないよう、結果は参照で返します。

		.EXAMPLE
			Register-IgnoredVideo -VideoInfo $videoInfo -Result ([Ref]$ignoredVideo)
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][PSCustomObject]$VideoInfo,
		[Parameter(Mandatory = $true)][Ref]$Result,
		[Switch]$MainEpisodeOnly,
		[Parameter(Mandatory = $false)][AllowNull()][AllowEmptyCollection()][String[]]$NonMainKind,
		[Switch]$SkipRebroadcast
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$isIgnored = $false
	foreach ($ignoreTitle in @(Get-IgnoreListCached)) {
		if (Test-IgnoreMatch -Pattern $ignoreTitle -Target @($VideoInfo.fileName, $VideoInfo.seriesName) -Mode Wildcard) {
			Update-IgnoreList $ignoreTitle ; Write-Warning ($script:msg.IgnoreEpisodeAdded)
			$isIgnored = $true
			break
		}
	}
	if (!$isIgnored -and $MainEpisodeOnly) {
		# 種類の指定がなければ、すべての種類を対象外にする
		$nonMainTag = if ($PSBoundParameters.ContainsKey('NonMainKind') -and ($null -ne $NonMainKind)) { Get-NonMainEpisodeTag -Name @($VideoInfo.episodeName, $VideoInfo.seriesName) -Kind $NonMainKind } else { Get-NonMainEpisodeTag -Name @($VideoInfo.episodeName, $VideoInfo.seriesName) }
		if ($nonMainTag) { Write-Warning ($script:msg.NonMainEpisodeIgnored -f $nonMainTag) ; $isIgnored = $true }
	}
	if (!$isIgnored -and $SkipRebroadcast) {
		$savedEpisode = Find-SavedBroadcast -VideoInfo $VideoInfo
		if ($savedEpisode) { Write-Warning ($script:msg.RebroadcastIgnored -f $savedEpisode.broadcastDate, $savedEpisode.title) ; $isIgnored = $true }
	}
	if (!$isIgnored) { return }
	$VideoInfo | Add-Member -MemberType NoteProperty -Name 'validated' -Value '0'
	$VideoInfo.fileName = '-- IGNORED --'
	$VideoInfo.fileRelPath = '-- IGNORED --'
	$Result.Value = Format-HistoryRecord $VideoInfo
}

#----------------------------------------------------------------------
# 字幕が追加された番組の再ダウンロード判定
#----------------------------------------------------------------------
function Resolve-SubtitleRecheck {
	<#
		.SYNOPSIS
			字幕なしで保存済みの番組について、字幕が追加されたかを確認し、再ダウンロードするかを判定します。

		.DESCRIPTION
			履歴に字幕なし(subtitle=0)で記録されている番組だけを対象にします。
			字幕の追加による再ダウンロードを済ませた番組(subtitle=2)は、対象にしません(再ダウンロードは1番組につき1回だけ)。
			ダウンロード対象外リストに合致する場合や、字幕が追加されていない場合は、Stopをtrueにして、以降の処理を中止させます。
			字幕が追加されていれば、Recheckをtrueにして、再ダウンロードさせます。

		.PARAMETER VideoInfo
			番組情報のオブジェクトを指定します。

		.PARAMETER HistFileData
			読み込んだダウンロード履歴を受け取る変数を参照で指定します。後続の処理で再利用します。

		.PARAMETER Result
			判定結果を受け取る変数を参照で指定します。Stop、Status(字幕の有無)、Recheckを持つオブジェクトが入ります。
			画面への出力と戻り値が混ざらないよう、結果は参照で返します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][PSCustomObject]$VideoInfo,
		[Parameter(Mandatory = $true)][Ref]$HistFileData,
		[Parameter(Mandatory = $true)][Ref]$Result
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$subtitleStatus = $null
	$subtitleRecheck = $false
	$stop = $false
	# * キャッシュが有効なときは索引で検索し、番組ごとの履歴の全件走査と配列のコピーを避ける
	if (Test-LatestHistoryCacheActive) { $HistFileData.Value = $null }
	else { $HistFileData.Value = @(Get-LatestHistoryCached) }
	$sameEpisodeHist = Get-LatestHistoryRecord -VideoPage $VideoInfo.episodePageURL
	if ($sameEpisodeHist -and $sameEpisodeHist.PSObject.Properties['subtitle'] -and ($sameEpisodeHist.subtitle -eq '0')) {
		# 字幕なしで保存済みの番組	→字幕が追加されたか確認する
		foreach ($ignoreTitle in @(Get-IgnoreListCached)) {
			if ($ignoreTitle -and (Test-IgnoreMatch -Pattern $ignoreTitle -Target @($VideoInfo.fileName, $VideoInfo.seriesName) -Mode Wildcard)) { $stop = $true ; break }
		}
		if (!$stop) {
			Write-Output ($script:msg.SubtitleRecheck)
			$subtitleStatus = Get-VideoSubtitleStatus -EpisodePageURL $VideoInfo.episodePageURL -IsSubtitle $VideoInfo.isSubtitle
			if ($subtitleStatus -ne '1') { Write-Output ($script:msg.SubtitleNotAdded) ; $stop = $true }
			else { Write-Output ($script:msg.SubtitleAdded) ; $subtitleRecheck = $true }
		}
	}
	$Result.Value = [PSCustomObject]@{ Stop = $stop ; Status = $subtitleStatus ; Recheck = $subtitleRecheck }
}

#----------------------------------------------------------------------
# 履歴・実ファイル・ダウンロード対象外リストから、ダウンロードの要否を判定
#----------------------------------------------------------------------
function Resolve-DownloadDecision {
	<#
		.SYNOPSIS
			番組をダウンロードするか、スキップするか、ダウンロード対象外とするかを判定します。

		.DESCRIPTION
			履歴ファイル、実ファイル、ダウンロード対象外リストの状態から、履歴に記録する行(NewVideo)と、
			ダウンロードを飛ばすか(SkipDownload)を決めます。番組のファイル名が取得できていない場合は、Stopをtrueにします。
			スキップする場合は、VideoInfoのfileNameを'-- SKIPPED --'に書き換えます。

		.PARAMETER VideoInfo
			番組情報のオブジェクトを指定します。

		.PARAMETER HistFileData
			読み込み済みのダウンロード履歴を指定します。

		.PARAMETER MainEpisodeOnly
			本編ではない番組(予告、解説放送版など)を、ダウンロード対象外にします。

		.PARAMETER NonMainKind
			MainEpisodeOnlyを指定したときに、対象外にする種類(trailer、sign など)を指定します。省略すると、すべての種類です。

		.PARAMETER SkipRebroadcast
			再配信された保存済みの話を、ダウンロード対象外にします。

		.PARAMETER KeepExistingFile
			履歴になく、実ファイルだけがある番組を、ダウンロードし直さずに、履歴に登録して検証だけします。
			(履歴は保持日数を過ぎると消えるため、履歴にないだけでは、エピソードIDが変わったとは言えない)

		.PARAMETER Result
			判定結果を受け取る変数を参照で指定します。Stop、NewVideo、SkipDownloadを持つオブジェクトが入ります。
			画面への出力と戻り値が混ざらないよう、結果は参照で返します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][PSCustomObject]$VideoInfo,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyCollection()][Object[]]$HistFileData,
		[Parameter(Mandatory = $true)][Ref]$Result,
		[Switch]$MainEpisodeOnly,
		[Parameter(Mandatory = $false)][AllowNull()][AllowEmptyCollection()][String[]]$NonMainKind,
		[Switch]$SkipRebroadcast,
		[Switch]$KeepExistingFile
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$newVideo = $null
	$skipDownload = $false
	if ($VideoInfo.fileRelPath) {
		# * 履歴が渡されていない(キャッシュ有効)ときは索引で判定し、履歴の全件走査を避ける
		if ($null -eq $HistFileData) {
			Sync-LatestHistoryCache
			$histIndex = Get-HistoryCacheIndex
			$histMatch = @(if ($histIndex.Paths.Contains([String]$VideoInfo.fileRelPath)) { $true })
			$sameIdRecord = $null
			if ($VideoInfo.episodePageURL) { $histIndex.ByPage.TryGetValue([String]$VideoInfo.episodePageURL, [Ref]$sameIdRecord) | Out-Null }
			$isSameId = ($null -ne $sameIdRecord) -and ($sameIdRecord.videoPath -eq $VideoInfo.fileRelPath)
		} else {
			$histMatch = @($HistFileData.Where({ $_.videoPath -eq $VideoInfo.fileRelPath }))
			$isSameId = $histMatch.Where({ $_.videoPage -eq $VideoInfo.episodePageURL }).Count -ne 0
		}
	} else {
		Write-Warning ($script:msg.FileNameRetrievalFailed)
		$Result.Value = [PSCustomObject]@{ Stop = $true ; NewVideo = $null ; SkipDownload = $false }
		return
	}

	$checkIgnoreAndDownload = $false
	$downloadMessage = $null
	$isFileOnly = ($histMatch.Count -eq 0) -and (Test-Path -LiteralPath (Resolve-ExistingPath -Path $VideoInfo.filePath))
	if ($script:downloadWhenEpisodeIdChanged -and !($isFileOnly -and $KeepExistingFile)) {
		# 履歴ファイルに同じエピソードIDで存在する	→ダウンロード済みの番組を、もう一度ダウンロードする(個別ダウンロードなど)
		# 履歴ファイルに別のエピソードIDで存在する	→エピソードIDが変更になったのでダウンロードする
		# 履歴ファイルに存在しないが、実ファイルが存在する	→個別ダウンロードで指定された番組なので、もう一度ダウンロードする
		# 履歴ファイルにも実ファイルにも存在しない	→新規の番組なのでダウンロードする
		$checkIgnoreAndDownload = $true
		if ($isSameId) { $downloadMessage = $script:msg.DownloadAgainSameId }
		elseif ($histMatch.Count -ne 0) { $downloadMessage = $script:msg.DownloadEpisodeIdChanged }
		elseif ($isFileOnly) { $downloadMessage = $script:msg.DownloadAgainNotInHistory }
		else { $downloadMessage = $script:msg.DownloadEpisodeAdded }
	} elseif ($histMatch.Count -ne 0) {
		# 履歴ファイルに存在する	→スキップして次のファイルに
		Write-Warning $(if ($isSameId) { $script:msg.DownloadAlreadyInHistory } else { $script:msg.DownloadHistExists })
		$VideoInfo | Add-Member -MemberType NoteProperty -Name 'validated' -Value '1' ; $VideoInfo.fileName = '-- SKIPPED --'
		$newVideo = Format-HistoryRecord $VideoInfo ; $skipDownload = $true
	} elseif ($isFileOnly) {
		# 履歴ファイルに存在しないが、実ファイルが存在する	→検証だけする
		Write-Warning ($script:msg.DownloadFileExists)
		$VideoInfo | Add-Member -MemberType NoteProperty -Name 'validated' -Value '0' ; $VideoInfo.fileName = '-- SKIPPED --'
		$newVideo = Format-HistoryRecord $VideoInfo ; $skipDownload = $true
	} else {
		# 履歴ファイルにも実ファイルにも存在しない	→新規の番組なのでダウンロードする
		$checkIgnoreAndDownload = $true
		$downloadMessage = $script:msg.DownloadEpisodeAdded
	}

	if ($checkIgnoreAndDownload) {
		# ダウンロード対象外リストと合致	→無視する
		$ignoredVideo = $null
		Register-IgnoredVideo -VideoInfo $VideoInfo -Result ([Ref]$ignoredVideo) -MainEpisodeOnly:$MainEpisodeOnly -NonMainKind $NonMainKind -SkipRebroadcast:$SkipRebroadcast
		if ($ignoredVideo) { $newVideo = $ignoredVideo ; $skipDownload = $true }
		else {
			# ダウンロード対象外リストとも合致しない	→ダウンロードする
			Write-Output $downloadMessage
			$VideoInfo | Add-Member -MemberType NoteProperty -Name 'validated' -Value '0'
			$newVideo = Format-HistoryRecord $VideoInfo
		}
	}
	$Result.Value = [PSCustomObject]@{ Stop = $false ; NewVideo = $newVideo ; SkipDownload = $skipDownload }
}

#----------------------------------------------------------------------
# ダウンロード履歴への1行の追記
#----------------------------------------------------------------------
function Save-VideoHistory {
	<#
		.SYNOPSIS
			ダウンロード履歴CSVに、番組1件分の行を追記します。

		.DESCRIPTION
			履歴ファイルのロックを取得して追記し、履歴のキャッシュにも反映します。ロックは、成功・失敗にかかわらず解除します。
			SkipIfRegisteredを指定すると、追記する直前に、ロックの中で履歴を読み直し、別の処理(別のPCなど)がすでに同じ番組を登録していれば、追記しません。
			(番組を集めてからダウンロードを始めるまでの間に、別の処理が先に始めた番組を、二重にダウンロードしないため)

		.PARAMETER NewVideo
			追記する履歴の行を指定します。

		.PARAMETER SkipIfRegistered
			同じ番組がすでに履歴にあれば、追記しません。このとき、Resultは$falseになります。

		.PARAMETER SubtitleRecheck
			字幕が追加された番組の再ダウンロードのときに指定します。履歴の番組が「0:字幕なし」のままなら、追記します。

		.PARAMETER Result
			追記できたかどうか($true/$false)を受け取る変数を参照で指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][AllowNull()]$NewVideo,
		[Parameter(Mandatory = $true)][Ref]$Result,
		[Switch]$SkipIfRegistered,
		[Switch]$SubtitleRecheck
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$Result.Value = $false
	Wait-FileLock $script:histLockFilePath
	try {
		if ($SkipIfRegistered -and $NewVideo) {
			# * キャッシュや更新日時では、別のPCの追記にすぐ気付けないことがあるため、必ず履歴ファイルを読む
			# * 履歴の件数が多いと集計に数秒かかり、その間ほかの処理を待たせるため、番組のURLが含まれているときだけ集計する
			$registered = @()
			if ([IO.File]::ReadAllText($script:histFilePath).Contains([String]$NewVideo.videoPage)) {
				$registered = @(@(Import-LatestHistoryRecord).Where({ $_ -and ($_.videoPage -eq $NewVideo.videoPage) }, 'First'))
			}
			if (($registered.Count -ne 0) -and !($SubtitleRecheck -and $registered[0].PSObject.Properties['subtitle'] -and ($registered[0].subtitle -eq '0'))) {
				Write-Warning ($script:msg.DownloadStartedByOther)
				return
			}
		}
		# キャッシュ作成後に他から追記されていなければ、自分の追記後の状態を記録する(自分の追記だけでキャッシュを読み直さないため)
		$stampBefore = Get-HistoryFileStamp
		$NewVideo | Add-CsvRecordWithRetry -Path $script:histFilePath
		if ((Test-Path Variable:Script:histCacheStamp) -and ($stampBefore -eq $script:histCacheStamp)) { $script:histCacheStamp = Get-HistoryFileStamp }
		Start-Sleep -Seconds 1
		Write-Debug ($script:msg.HistWritten)
		Add-LatestHistoryCache $NewVideo
		$Result.Value = $true
	} catch { Write-Warning ($script:msg.HistUpdateFailed) ; Write-Warning ('　{0}' -f $_.Exception.Message) }
	finally { Unlock-File $script:histLockFilePath | Out-Null }
}

#----------------------------------------------------------------------
# 番組ディレクトリの作成とyoutube-dlの起動
#----------------------------------------------------------------------
function Start-VideoDownloadProcess {
	<#
		.SYNOPSIS
			番組の保存先ディレクトリを作成し、youtube-dlを起動します。

		.DESCRIPTION
			番組ごとのディレクトリが必要な設定で、ディレクトリがなければ作成します(作成に失敗したら警告を出して中止します)。
			番組のジャンルと保存先を記録し(番組の移動先を選ぶために使います)、youtube-dlを起動して、1秒待機します。

		.PARAMETER VideoInfo
			ダウンロードする番組の情報を指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$VideoInfo)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# 番組ディレクトリがなければ作成
	if ($script:sortVideoBySeries -and !(Test-Path -LiteralPath (Resolve-ExistingPath -Path $VideoInfo.fileDir) -PathType Container)) {
		try { New-Item -ItemType Directory -Path $VideoInfo.fileDir -Force -ErrorAction Stop | Out-Null }
		catch { Write-Warning ($script:msg.CreateEpisodeDirFailed) ; return }
	}
	Save-SeriesGenre -VideoInfo $VideoInfo
	Save-VideoDestination -VideoInfo $VideoInfo
	# youtube-dl起動
	if ($script:ytdlRandomIp -and $script:proxyUrl) {
		Write-Output ($script:msg.MediumBoldBorder)
		Write-Output ($script:msg.NotifyYtdlOptions1)
		Write-Output ($script:msg.NotifyYtdlOptions2)
		Write-Output ($script:msg.NotifyYtdlOptions3)
		Write-Output ($script:msg.MediumBoldBorder)
	}
	try { Invoke-Ytdl $VideoInfo }
	catch { Write-Warning ($script:msg.InvokeYtdlFailed) }
	# 1秒待機
	Start-Sleep -Seconds 1
}

#----------------------------------------------------------------------
# TVer番組ダウンロードのメイン処理
#----------------------------------------------------------------------
function Invoke-VideoDownload {
	<#
		.SYNOPSIS
			TVer番組のダウンロードを実行するメイン処理です。

		.DESCRIPTION
			指定されたURLからTVer番組をダウンロードし、必要な情報を記録します。
			ダウンロード履歴とダウンロードリストの両方を更新します。

		.PARAMETER Keyword
			検索キーワードを参照で指定します。

		.PARAMETER videoLink
			ダウンロードするTVer番組のURLを参照で指定します。

		.PARAMETER Destination
			保存先の名前($script:namedSaveDirで付けた名前)を指定します。省略すると、いつもの場所に保存します。

		.PARAMETER Force
			強制的にダウンロードを実行するかどうかを指定します。
			デフォルトは$falseです。

		.PARAMETER SkipIfRegistered
			別の処理(別のPCなど)が、先に同じ番組のダウンロードを始めていれば、ダウンロードしません。
			履歴にない番組だけを集めてから順にダウンロードする、一括ダウンロードとリストダウンロードで指定します。
			履歴になく、ファイルだけがある番組も、ダウンロードし直さずに、履歴に登録して検証だけします。

		.PARAMETER MainEpisodeOnly
			本編ではない番組(予告、解説放送版など)をダウンロードしません。一括ダウンロードで、skipNonMainEpisodeを有効にしたときに指定します。

		.PARAMETER NonMainKind
			MainEpisodeOnlyを指定したときに、対象外にする種類(trailer、sign など)を指定します。省略すると、すべての種類です。

		.PARAMETER SkipRebroadcast
			再配信された保存済みの話をダウンロードしません。一括ダウンロードで、skipRebroadcastEpisodeが有効なときに指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.EXAMPLE
			Invoke-VideoDownload -Keyword $Keyword -EpisodeID $EpisodeID -Force $true

		.NOTES
			この関数は以下の処理を行います：
			1. 指定されたURLから番組情報を取得
			2. ダウンロード履歴とダウンロードリストを更新
			3. youtube-dlを使用して番組をダウンロード
			4. ダウンロード結果を記録

			状態の振り分け設定：
			- 履歴ファイルに存在する場合：
			- ID変更時のダウンロード設定あり：再ダウンロード
			- ID変更時のダウンロード設定なし：スキップ
			- 履歴ファイルに存在しない場合：
			- ファイルが存在する：検証のみ
			- ファイルが存在しない：
				- ダウンロード対象外リストに存在：無視
				- ダウンロード対象外リストに存在しない：ダウンロード
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $false)][String]$Keyword,
		[Parameter(Mandatory = $true)][String]$EpisodeID,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Destination = '',
		[Parameter(Mandatory = $false)][Boolean]$Force = $false,
		[Switch]$SkipIfRegistered,
		[Switch]$MainEpisodeOnly,
		[Parameter(Mandatory = $false)][AllowNull()][AllowEmptyCollection()][String[]]$NonMainKind,
		[Switch]$SkipRebroadcast
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$newVideo = $null
	$skipDownload = $false
	# TVerのAPIを叩いて番組情報取得
	Invoke-StatisticsCheck -Operation 'getinfo'
	$videoInfo = Get-VideoInfo $EpisodeID
	if ($null -eq $videoInfo) { Write-Warning ($script:msg.EpisodeInfoRetrievalFailed) ; return }
	$videoInfo | Add-Member -MemberType NoteProperty -Name 'keyword' -Value $Keyword
	$videoInfo | Add-Member -MemberType NoteProperty -Name 'destination' -Value $Destination
	# ダウンロードファイル名を生成
	Format-VideoFileInfo $videoInfo
	# 番組タイトルが取得できなかった場合はスキップ次の番組へ
	if (($videoInfo.fileName -eq '.mp4') -or ($videoInfo.fileName -eq '.ts')) { Write-Warning ($script:msg.EpisodeTitleRetrievalFailed) ; return }
	# 長い名前を切り詰めた結果、別の番組と同じファイル名になるなら、エピソードIDを付けて分ける
	Resolve-VideoFileNameConflict -VideoInfo $videoInfo
	# 番組情報のコンソール出力
	Show-VideoInfo $videoInfo
	if ($DebugPreference -ne 'SilentlyContinue') { Show-VideoDebugInfo $videoInfo }
	# 字幕の有無の記録と、字幕が追加された番組の再ダウンロード判定
	$subtitleTracking = Test-SubtitleTrackingEnabled
	$subtitleCheck = [PSCustomObject]@{ Stop = $false ; Status = $null ; Recheck = $false }
	$histFileData = $null
	if (!$Force -and $subtitleTracking) {
		Resolve-SubtitleRecheck -VideoInfo $videoInfo -HistFileData ([Ref]$histFileData) -Result ([Ref]$subtitleCheck)
		if ($subtitleCheck.Stop) { return }
	}
	if ($Force -or $subtitleCheck.Recheck) {
		$videoInfo | Add-Member -MemberType NoteProperty -Name 'validated' -Value '0'
		$newVideo = Format-HistoryRecord $videoInfo
	} else {
		<# * 状態の振り分け設定
			* ここまで来ているということはEpisodeIDでは履歴とマッチしなかったということ
			* 考えられる原因は履歴ファイルがクリアされてしまっていること、または、EpisodeIDが変更になったこと
				* 履歴ファイルに存在する	→番組IDが変更になったあるいは、番組名の重複
					* ID変更時のダウンロード設定あり
						検証済	→再ダウンロード
						検証中	→元々の番組IDとしてはそのうち検証されるので、再ダウンロード。検証に失敗しても新IDでダウンロード検証されるはず
						未検証	→元々の番組IDとしては次回検証されるので、再ダウンロード。検証に失敗しても新IDでダウンロード検証されるはず
					* ID変更時のダウンロード設定なし
						検証済	→元々の番組IDとしては問題ないのでSKIP
						検証中	→元々の番組IDとしてはそのうち検証されるのでSKIP
						未検証	→元々の番組IDとしては次回検証されるのでSKIP
				* 履歴ファイルに存在しない
					ファイルが存在する	→検証だけする
					ファイルが存在しない
						ダウンロード対象外リストに存在する	→無視
						ダウンロード対象外リストに存在しない	→ダウンロード
		#>
		#ダウンロード履歴ファイルのデータを読み込み(字幕の判定で読み込み済みの場合は再利用)
		if (($null -eq $histFileData) -and !(Test-LatestHistoryCacheActive)) { $histFileData = @(Get-LatestHistoryCached) }
		$decision = $null
		Resolve-DownloadDecision -VideoInfo $videoInfo -HistFileData $histFileData -Result ([Ref]$decision) -MainEpisodeOnly:$MainEpisodeOnly -NonMainKind $NonMainKind -SkipRebroadcast:$SkipRebroadcast -KeepExistingFile:$SkipIfRegistered
		if ($decision.Stop) { return }
		$newVideo = $decision.NewVideo ; $skipDownload = $decision.SkipDownload
	}

	# ダウンロードする番組の字幕の有無を記録
	if ($subtitleTracking -and !$skipDownload -and $newVideo) {
		$subtitleStatus = $subtitleCheck.Status
		if ($null -eq $subtitleStatus) { $subtitleStatus = Get-VideoSubtitleStatus -EpisodePageURL $videoInfo.episodePageURL -IsSubtitle $videoInfo.isSubtitle }
		# 字幕の追加による再ダウンロードは、「2:再ダウンロード済み」と記録して、1番組につき1回だけにする(以後は字幕の再確認の対象にしない)
		# * 「1:字幕あり」と記録すると、ファイルに字幕が入らなかったときに、検証で「0:字幕なし」に訂正され、毎回再ダウンロードし続けてしまう
		if ($subtitleCheck.Recheck) { $subtitleStatus = '2' }
		$newVideo.subtitle = $subtitleStatus
	}
	# ダウンロード履歴CSV書き出し
	$historySaved = $false
	Initialize-DownloadStats
	Save-VideoHistory -NewVideo $newVideo -Result ([Ref]$historySaved) -SkipIfRegistered:$SkipIfRegistered -SubtitleRecheck:$subtitleCheck.Recheck
	if (!$historySaved) { return }
	# スキップ対象やダウンロード対象外は飛ばして次のファイルへ
	if ($skipDownload) { return }
	Add-DownloadStats -Hist @($newVideo) -EventName 'download'
	Add-SavedEpisode -VideoInfo $videoInfo
	# 一括ダウンロードとリストダウンロードでは、終わったあとに保存できたかを確かめるため、始めた番組を覚えておく
	if (Get-Variable -Name startedDownloads -Scope Script -ErrorAction Ignore) { $script:startedDownloads[[String]$newVideo.videoPage] = [PSCustomObject]@{ Hist = $newVideo ; FilePath = $videoInfo.filePath ; Saved = $false } }
	# 番組ディレクトリの作成とyoutube-dlの起動
	Start-VideoDownloadProcess -VideoInfo $videoInfo
	Remove-Variable -Name newVideo, skipDownload, histFileData, subtitleTracking, subtitleCheck, subtitleStatus, decision, historySaved -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# ファイル名・フォルダ名のバイト数(濁点などを分解したNFD形式で数える)
#----------------------------------------------------------------------
function Get-FileNameByteCount {
	<#
		.SYNOPSIS
			ファイル名・フォルダ名のUTF-8バイト数を、濁点などを分解した形(NFD)で数えて返します。

		.DESCRIPTION
			macOSのSMB接続では、濁点・半濁点付きの文字(「ガ」など)が基底文字+結合文字(3バイト+3バイト)に
			分解された名前で扱われ、名前が255バイトを超えるとファイルを開けなくなります。
			そのため、Windowsなど合成済み(NFC)の文字列で数えるよりも多くなる分を含めて数えます。

		.PARAMETER Name
			バイト数を数える文字列を指定します。

		.OUTPUTS
			[Int] UTF-8でのバイト数
	#>
	[OutputType([Int])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Name)
	# * 対になっていないサロゲート(壊れた絵文字など)を含むとNormalizeが例外になるため、その場合は正規化せずに数える
	try { return [System.Text.Encoding]::UTF8.GetByteCount($Name.Normalize([System.Text.NormalizationForm]::FormD)) }
	catch { return [System.Text.Encoding]::UTF8.GetByteCount($Name) }
}

#----------------------------------------------------------------------
# ファイル名・フォルダ名を、指定したバイト数以下になるまで末尾から切り詰め
#----------------------------------------------------------------------
function Limit-FileNameByteCount {
	<#
		.SYNOPSIS
			ファイル名・フォルダ名を、Get-FileNameByteCountで数えたバイト数が上限以下になるまで、末尾から1文字ずつ切り詰めて返します。

		.DESCRIPTION
			絵文字などのサロゲートペアや、濁点などの結合文字を途中で切らないよう、見た目の1文字(テキスト要素)単位で切り詰めます。
			上限が0以下なら空文字を返します。

		.PARAMETER Name
			切り詰める文字列を指定します。

		.PARAMETER Limit
			バイト数の上限を指定します。

		.OUTPUTS
			[String] 切り詰めた文字列(上限以下ならそのまま)
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Name,
		[Parameter(Mandatory = $true)][Int]$Limit
	)
	while (($Name.Length -gt 0) -and ((Get-FileNameByteCount $Name) -gt $Limit)) {
		# 最後のテキスト要素の開始位置で切る(Substring(0, Length - 1)だとサロゲートペアの片方だけが残ることがある)
		$elementStarts = [System.Globalization.StringInfo]::ParseCombiningCharacters($Name)
		$Name = $Name.Substring(0, $elementStarts[-1])
	}
	return $Name
}

#----------------------------------------------------------------------
# 保存ファイル名を設定
#----------------------------------------------------------------------
function Format-VideoFileInfo {
	<#
		.SYNOPSIS
			ビデオファイルの保存情報を設定します。

		.DESCRIPTION
			ビデオ情報からファイル名、ディレクトリパス、相対パスなどの
			保存に必要な情報を生成します。

		.PARAMETER VideoInfo
			ビデオ情報を含むオブジェクトを指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.EXAMPLE
			Format-VideoFileInfo -VideoInfo $VideoInfo

		.NOTES
			この関数は以下の処理を行います：
			1. シリーズ名、シーズン名、エピソード番号などからファイル名を生成
			2. メディア名やシリーズ名に基づいてディレクトリパスを生成
			3. ファイル名の長さ制限を適用
			4. ビデオ情報オブジェクトに保存情報を追加(fileTitleは、動画に書き込む題名に使う、長さを切り詰める前のファイル名)
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$VideoInfo)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$videoName = ''
	# ファイル名を生成
	if ($script:addSeriesName) { $videoName = ('{0}{1} ' -f $videoName, $VideoInfo.seriesName) }
	if ($script:addSeasonName) { $videoName = ('{0}{1} ' -f $videoName, $VideoInfo.seasonName) }
	if ($videoName.Trim() -ne $VideoInfo.episodeName.Trim() ) {
		if ($script:addBroadcastDate) { $videoName = ('{0}{1} ' -f $videoName, $VideoInfo.broadcastDate.replace('/', '-')) }	#きょうのわんこなど「2025/3/17週放送」のようなパターン
		if ($script:addEpisodeNumber) { $videoName = ('{0}Ep{1} ' -f $videoName, $VideoInfo.episodeNum) }
		$videoName = ('{0}{1}' -f $videoName, $VideoInfo.episodeName)
	} else {
		if ($script:addBroadcastDate) { $videoName = ('{0}{1} ' -f $videoName, $VideoInfo.broadcastDate.replace('/', '-')) }	#きょうのわんこなど「2025/3/17週放送」のようなパターン
		if ($script:addEpisodeNumber) { $videoName = ('{0}Ep{1} ' -f $videoName, $VideoInfo.episodeNum) }
	}
	# ファイル名にできない文字列を除去
	$videoName = ((Get-FileNameWoInvalidChar (Remove-SpecialCharacter $videoName)) -replace '\s+', ' ').Trim()
	# * 番組名もエピソード名もないと、ファイル名が「.mp4」だけになるため、エピソードIDを使う
	if (!$videoName) { $videoName = [String]$VideoInfo.episodeID }
	$VideoInfo | Add-Member -MemberType NoteProperty -Name 'fileTitle' -Value $videoName
	# SMBで255バイトまでしかファイル名を持てないらしいので、超えないようにファイル名をトリミング。安全目の上限値としており、限界値は攻めていない
	# * macOSでは濁点などが分解(NFD)されて増えるため、NFDでのバイト数で数える
	$fileNameLimit = $script:fileNameLengthMax - 30
	if ((Get-FileNameByteCount $videoName) -gt $fileNameLimit) {
		# * 「(前編)」「#3」のような最後の部分だけが違う番組が、同じファイル名にならないように、最後の部分は残す
		$videoNameTail = if ($videoName -match '(?:[\(\uFF08【\[][^\(\uFF08【\[\)\uFF09】\]]{1,20}[\)\uFF09】\]]|[前中後][編篇]|(?:#|第|Part|Vol\.?)\s*\d{1,5}[話回]?)$') { $Matches[0] } else { '' }
		if ((Get-FileNameByteCount $videoNameTail) -ge $fileNameLimit) { $videoNameTail = '' }
		$videoNameHead = $videoName.Substring(0, $videoName.Length - $videoNameTail.Length)
		$videoName = ('{0}……{1}' -f (Limit-FileNameByteCount -Name $videoNameHead -Limit ($fileNameLimit - (Get-FileNameByteCount $videoNameTail))), $videoNameTail)
	}
	$videoName = ('{0}.{1}' -f $videoName, $script:videoContainerFormat)
	$VideoInfo | Add-Member -MemberType NoteProperty -Name 'fileName' -Value $videoName

	# フォルダ名を生成
	$videoFileDir = @()
	if ($script:sortVideoByMedia) { $videoFileDir += Get-FileNameWoInvalidChar (Remove-SpecialCharacter ($VideoInfo.mediaName).Trim(' ', '.')) }
	if ($script:sortVideoBySeries) {
		$seriesDirName = Get-FileNameWoInvalidChar (Remove-SpecialCharacter ('{0} {1}' -f $VideoInfo.seriesName, $VideoInfo.seasonName ).Trim(' ', '.'))
		# 番組IDを付ける設定なら、同じ名前の別の番組と分かれるように、フォルダ名の最後に付ける
		# * 角かっこは、PowerShellのパスでワイルドカードになるため使わない
		$dirNameSuffix = if ($script:addSeriesIdToDir -and $VideoInfo.PSObject.Properties['seriesID'] -and $VideoInfo.seriesID) { ' ({0})' -f $VideoInfo.seriesID } else { '' }
		# フォルダ名もSMBの255バイト制限があるため、長い場合はトリミング(末尾の空白・ピリオドはWindowsで使えないので除去)。番組IDは切らずに残す
		$dirNameLimit = $script:fileNameLengthMax - 30 - $dirNameSuffix.Length
		if ((Get-FileNameByteCount $seriesDirName) -gt $dirNameLimit) {
			$seriesDirName = ('{0}……' -f (Limit-FileNameByteCount -Name $seriesDirName -Limit $dirNameLimit).Trim(' ', '.'))
		}
		$videoFileDir += ($seriesDirName + $dirNameSuffix).Trim()
	}
	if ($videoFileDir) { $videoFileDir = Join-Path $script:downloadBaseDir @videoFileDir }		# 3コ以上行けるので配列のまま渡す
	else { $videoFileDir = $script:downloadBaseDir }
	$VideoInfo | Add-Member -MemberType NoteProperty -Name 'fileDir' -Value $videoFileDir.Replace('\', '/')

	$videoFilePath = Join-Path $videoFileDir $VideoInfo.fileName
	$VideoInfo | Add-Member -MemberType NoteProperty -Name 'filePath' -Value $videoFilePath.Replace('\', '/')
	$videoFileRelPath = $videoFilePath.Replace($script:downloadBaseDir, '')
	$VideoInfo | Add-Member -MemberType NoteProperty -Name 'fileRelPath' -Value $videoFileRelPath.Replace('\', '/').TrimStart('/')

	Remove-Variable -Name videoName, videoNameHead, videoNameTail, fileNameLimit, seriesDirName, dirNameLimit, videoFileDir, videoFilePath, videoFileRelPath -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# 切り詰めたファイル名が、別の番組と同じになるときに、エピソードIDを付ける
#----------------------------------------------------------------------
function Resolve-VideoFileNameConflict {
	<#
		.SYNOPSIS
			長い名前を切り詰めたために、履歴にある別の番組と同じファイル名になるときに、ファイル名の最後にエピソードIDを付けます。

		.DESCRIPTION
			別の番組のファイルを上書きしないためのものです。Format-VideoFileInfoで決めた、fileName、filePath、fileRelPathを書き換えます。
			エピソードIDと題名の両方が違うときだけ、別の番組とみなします(題名が同じなら、エピソードIDの変更とみなして、名前を変えません)。
			この番組を、前にエピソードIDの付いた名前で保存していれば、相手の番組が履歴から消えたあとも、同じ名前を使います。
			履歴から消えた番組とは、比べられません。

		.PARAMETER VideoInfo
			Format-VideoFileInfoで、ファイル名を決めた番組の情報を指定します。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$VideoInfo)
	if (!$VideoInfo.fileRelPath) { return }
	# 切り詰めていない名前は、対象にしない
	$extension = '.{0}' -f $script:videoContainerFormat
	$baseName = $VideoInfo.fileName.Substring(0, $VideoInfo.fileName.Length - $extension.Length)
	if (($baseName -ceq $VideoInfo.fileTitle) -or !$VideoInfo.episodeID) { return }
	$cutIndex = $baseName.LastIndexOf('……')
	if ($cutIndex -lt 0) { return }
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$tail = '{0} ({1})' -f $baseName.Substring($cutIndex + 2), $VideoInfo.episodeID
	$head = Limit-FileNameByteCount -Name $baseName.Substring(0, $cutIndex) -Limit ($script:fileNameLengthMax - 30 - (Get-FileNameByteCount $tail))
	$newName = '{0}……{1}{2}' -f $head, $tail, $extension
	$oldRelPath = [String]$VideoInfo.fileRelPath
	$parentLength = $oldRelPath.Length - $VideoInfo.fileName.Length
	$newRelPath = $oldRelPath.Substring(0, $parentLength) + $newName
	$newPath = $VideoInfo.filePath.Substring(0, $VideoInfo.filePath.Length - $VideoInfo.fileName.Length) + $newName
	$useNewName = $false
	$ownRecord = Get-LatestHistoryRecord -VideoPage $VideoInfo.episodePageURL
	if ($ownRecord -and ($ownRecord.videoPath -in $oldRelPath, $newRelPath)) { $useNewName = ($ownRecord.videoPath -eq $newRelPath) }
	elseif (Test-Path -LiteralPath (Resolve-ExistingPath -Path $newPath) -PathType Leaf) { $useNewName = $true }
	else {
		$useNewName = @(Get-LatestHistoryCached).Where({ $_ -and ($_.videoPath -eq $oldRelPath) -and ($_.videoPage -ne $VideoInfo.episodePageURL) -and ($_.title -cne $VideoInfo.episodeName) }, 'First').Count -ne 0
	}
	if (!$useNewName) { return }
	$VideoInfo.fileName = $newName
	$VideoInfo.filePath = $newPath
	$VideoInfo.fileRelPath = $newRelPath
}
#endregion ダウンロード関連

#----------------------------------------------------------------------
# 先に保存するよう頼まれた番組のダウンロード
#----------------------------------------------------------------------
function Invoke-SaveRequest {
	<#
		.SYNOPSIS
			ブラウザー版GUIで、先に保存するよう頼まれた番組があれば、順にダウンロードを始めます。

		.DESCRIPTION
			GUIは、処理を始めるときに、頼まれた番組のエピソードIDを入れる待ち行列を、グローバル変数guiSaveQueueに置きます。
			GUIからではない起動のときは、変数がないので、何もしません。
			利用者が番組を選んで頼んだものなので、ダウンロード対象外リストに合う番組も、ダウンロードします。
			途中で失敗しても、実行中の処理を止めないように、警告だけを表示します。

		.OUTPUTS
			[String]
			画面に表示する、ダウンロードの進み具合。
	#>
	[OutputType([String])]
	Param ()
	$queue = Get-Variable -Name guiSaveQueue -Scope Global -ValueOnly -ErrorAction SilentlyContinue
	if ($null -eq $queue) { return }
	$episodeID = ''
	while ($queue.TryDequeue([Ref]$episodeID)) {
		try {
			Write-Output ('')
			Write-Output ($script:msg.MediumBoldBorder)
			Write-Output ($script:msg.SaveRequestStarted -f $episodeID)
			$fullDir = @(@($script:downloadWorkDir, $script:minDownloadWorkDirCapacity), @($script:downloadBaseDir, $script:minDownloadBaseDirCapacity)).Where({ (Get-RemainingCapacity $_[0]) -lt $_[1] }, 'First')
			if ($fullDir.Count -gt 0) { Write-Warning ($script:msg.NoEnoughCapacity -f $fullDir[0][0]) ; continue }
			Wait-YtdlProcess $script:parallelDownloadFileNum
			Suspend-Process
			Invoke-VideoDownload -Keyword $script:msg.KeywordForSingleDownload -EpisodeID $episodeID -Force $true -SkipIfRegistered
		} catch { Write-Warning ($script:msg.SaveRequestFailed -f $episodeID, $_.Exception.Message) }
	}
}

#----------------------------------------------------------------------
# 先に保存するよう頼まれるのを待ちながらの待機
#----------------------------------------------------------------------
function Wait-SaveRequest {
	<#
		.SYNOPSIS
			指定した秒数だけ待ちます。待っている間に、先に保存するよう頼まれた番組があれば、個別ダウンロードで保存します。

		.DESCRIPTION
			loop.ps1の待ち時間に使います。
			loop.ps1は、ダウンロードに必要な初期化をしていないので、ここではInvoke-SaveRequestを使わず、個別ダウンロードのスクリプトを呼び出します。

		.PARAMETER Seconds
			待つ秒数。保存にかかった時間も含めます。

		.OUTPUTS
			[String]
			画面に表示する、ダウンロードの進み具合。
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][Int]$Seconds)
	$queue = Get-Variable -Name guiSaveQueue -Scope Global -ValueOnly -ErrorAction SilentlyContinue
	if ($null -eq $queue) { Start-Sleep -Seconds $Seconds ; return }
	$endAt = [DateTime]::UtcNow.AddSeconds($Seconds)
	while ($true) {
		$rest = ($endAt - [DateTime]::UtcNow).TotalMilliseconds
		if ($rest -le 0) { return }
		if ($queue.IsEmpty) { Start-Sleep -Milliseconds ([Int][Math]::Min(2000, [Math]::Ceiling($rest))) ; continue }
		# 空の入力を渡し、頼まれた番組だけで終わらせる
		$bridge = @{ Pending = $false ; Queue = [System.Collections.Concurrent.ConcurrentQueue[String]]::new() }
		$bridge.Queue.Enqueue('')
		$waiting = $queue.Count
		# 保存に失敗しても、ループ実行を止めない
		try { & ('{0}/download_single.ps1' -f $script:scriptRoot) 'web' $bridge } catch { Write-Warning ($script:msg.SaveRequestFailed -f '', $_.Exception.Message) }
		# 始められずに残ったときは、間をあけてからやり直す
		if ($queue.Count -ge $waiting) { Start-Sleep -Seconds ([Int][Math]::Max(0, [Math]::Min(30, ($endAt - [DateTime]::UtcNow).TotalSeconds))) }
	}
}

#----------------------------------------------------------------------
# 始めたダウンロードのうち、ファイルを保存できたものに印を付ける
#----------------------------------------------------------------------
function Update-StartedDownload {
	<#
		.SYNOPSIS
			この実行で始めたダウンロードのうち、番組ファイルができたものに、保存済みの印を付けます。

		.DESCRIPTION
			次の番組に進むたびに確かめます。長い実行の途中で、保存した番組を移動したり消したりしても、失敗と数えないためです。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '変数に印を付けるだけで、システムの状態は変更しない')]
	[OutputType([Void])]
	Param ()
	foreach ($download in @($script:startedDownloads.Values)) {
		# macOSのSMB共有で、ファイル名が分解形式(NFD)で保存されている場合も、存在するものとして扱う
		if (!$download.Saved -and (Test-Path -LiteralPath (Resolve-ExistingPath -Path $download.FilePath) -PathType Leaf)) { $download.Saved = $true }
	}
}

#----------------------------------------------------------------------
# ダウンロードの結果の表示と、保存できなかった番組の履歴からの除外
#----------------------------------------------------------------------
function Complete-StartedDownload {
	<#
		.SYNOPSIS
			この実行で始めたダウンロードの結果(開始、保存、失敗の本数)を表示し、保存できなかった番組を履歴から外します。

		.DESCRIPTION
			すべてのダウンロードが終わったあとに呼び出します。
			履歴は、ダウンロードを始めるときに書くため、外さないと、失敗した番組が次の実行で飛ばされます。
			整合性検証を無効にしていても外します。
			次の番組は、失敗とは言えないため、履歴から外しません。
			- この実行で始めていない番組
			- 別の処理(別のPCなど)が、移動先に移した番組
			- 別の処理が、検証を始めた番組
			ダウンロード先や移動先のフォルダにアクセスできないときは、確かめられないため、履歴を変更しません。

		.OUTPUTS
			[String]
			画面に表示する、ダウンロードの結果。
	#>
	[OutputType([String])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if ($script:startedDownloads.Count -eq 0) { return }
	if (!(Test-Path -LiteralPath $script:downloadBaseDir -PathType Container)) { Write-Warning ($script:msg.DownloadDirNotAccessible) ; return }
	Update-StartedDownload
	$failed = @(@($script:startedDownloads.Values).Where({ !$_.Saved }))
	$canRemove = $true
	$saveDirs = @(Get-SaveDirPath)
	if (($failed.Count -ne 0) -and $saveDirs) {
		# 別の処理が、移動先に移した番組を除く
		$enumOptions = [IO.EnumerationOptions]::new()
		$enumOptions.RecurseSubdirectories = $true
		$enumOptions.IgnoreInaccessible = $true
		$failedNames = [System.Collections.Generic.HashSet[String]]::new([String[]]@($failed.ForEach({ [IO.Path]::GetFileName($_.FilePath).Normalize() })), [StringComparer]::OrdinalIgnoreCase)
		$movedNames = [System.Collections.Generic.HashSet[String]]::new([StringComparer]::OrdinalIgnoreCase)
		foreach ($dir in $saveDirs) {
			try {
				foreach ($file in [IO.Directory]::EnumerateFiles($dir, ('*.{0}' -f $script:videoContainerFormat), $enumOptions)) {
					$name = [IO.Path]::GetFileName($file).Normalize()
					if ($failedNames.Contains($name) -and !(Test-TrashPath -Path $file)) { $movedNames.Add($name) | Out-Null }
				}
			} catch { $canRemove = $false ; Write-Warning ('{0} : {1}' -f $dir, $_.Exception.Message) }
		}
		$failed = @($failed.Where({ !$movedNames.Contains([IO.Path]::GetFileName($_.FilePath).Normalize()) }))
	}
	if ($failed.Count -ne 0) {
		# この実行で書いた履歴のままの番組だけを外す(別の処理が検証を始めた番組などは、その処理に任せる)
		$targetHists = @()
		if ($canRemove) {
			$failedDates = @{}
			foreach ($download in $failed) { $failedDates[[String]$download.Hist.videoPage] = [String]$download.Hist.downloadDate }
			$targetHists = @(@(Get-LatestHistory).Where({ $_ -and ($_.videoValidated -eq '0') -and $failedDates.ContainsKey([String]$_.videoPage) -and ($failedDates[[String]$_.videoPage] -eq $_.downloadDate) }))
		}
		if ($targetHists.Count -ne 0) {
			# 「3:チェック失敗」と記録してから、履歴を整理して消す(ファイルがない番組の名前は、この中で警告として表示する)
			Update-MissingVideoHistory -VideoHists $targetHists | Out-Null
			Optimize-HistoryFile
			Repair-HistoryFile
		}
		$targetPages = @($targetHists.ForEach({ $_.videoPage }))
		foreach ($download in $failed.Where({ $_.Hist.videoPage -notin $targetPages })) { Write-Warning ('{0} - {1}' -f $script:msg.ValidationFileNotFound, $download.Hist.videoPath) }
		if ($targetHists.Count -ne 0) { Write-Warning ($script:msg.DownloadFailedRemoved) }
	}
	$failedPages = @($failed.ForEach({ $_.Hist.videoPage }))
	Update-DownloadFailureCount -Failed @($script:startedDownloads.Keys).ForEach({ $_ -in $failedPages })
	Write-Output ($script:msg.DownloadResult -f $script:startedDownloads.Count, ($script:startedDownloads.Count - $failed.Count), $failed.Count)
}

#----------------------------------------------------------------------
# 複数の番組を順にダウンロード
#----------------------------------------------------------------------
function Invoke-EpisodeDownload {
	<#
		.SYNOPSIS
			指定した番組を順にダウンロードし、すべてのダウンロードが終わるまで待ちます。

		.DESCRIPTION
			一括ダウンロードと、リストダウンロードで使います。
			まだダウンロードしていない番組を先にダウンロードし、字幕なしで保存済みの番組の字幕の確認は、そのあとで行います(それぞれの中では、指定した順のまま)。
			字幕の確認では、TVerの字幕がある番組の一覧を取得し、一覧にない番組は、番組情報を取得せずに対象から外します。
			対象が20件以下のときと、一覧を取得できないときは、すべての番組の番組情報で確認します。
			番組情報は20件ずつまとめて読み、字幕が追加されていない番組は、ダウンロードの空きを待たずに次へ進みます。
			空き容量が設定より少なくなったときは、警告を表示して、残りの番組をダウンロードしません。
			終わったあとに、保存できた本数を表示し、保存できなかった番組を履歴から外します。

		.PARAMETER EpisodeID
			ダウンロードする番組のエピソードIDを、ダウンロードする順に指定します。

		.PARAMETER Keyword
			番組を見つけたキーワードを指定します。KeywordMapにある番組は、KeywordMapの値を使います。

		.PARAMETER KeywordMap
			エピソードIDと、番組を見つけたキーワードの対応を指定します。

		.PARAMETER DestinationMap
			エピソードIDと、保存先の名前の対応を指定します。ない番組は、いつもの場所に保存します。

		.PARAMETER StartTime
			残り時間の推計に使う、処理を始めた日時を指定します。

		.PARAMETER ToastTitle
			進捗のトースト通知のタイトルを指定します。省略すると、エピソードIDを表示します。

		.PARAMETER ToastGroup
			進捗を更新するトースト通知のグループを指定します。

		.PARAMETER MainEpisodeOnly
			本編ではない番組(予告、解説放送版など)をダウンロードしません。

		.PARAMETER NonMainKind
			MainEpisodeOnlyを指定したときに、対象外にする種類(trailer、sign など)を指定します。省略すると、すべての種類です。

		.PARAMETER SkipRebroadcast
			再配信された保存済みの話をダウンロードしません。

		.OUTPUTS
			[String]
			画面に表示する、ダウンロードの進み具合。
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][AllowEmptyString()][String[]]$EpisodeID,
		[String]$Keyword = '',
		[Hashtable]$KeywordMap = @{},
		[Hashtable]$DestinationMap = @{},
		[Parameter(Mandatory = $true)][DateTime]$StartTime,
		[String]$ToastTitle = '',
		[Parameter(Mandatory = $true)][String]$ToastGroup,
		[Switch]$MainEpisodeOnly,
		[Parameter(Mandatory = $false)][AllowNull()][AllowEmptyCollection()][String[]]$NonMainKind,
		[Switch]$SkipRebroadcast
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$script:startedDownloads = [Ordered]@{}
	$recheckIDs = Get-SubtitleRecheckIDSet
	$newVideoIDs = @($EpisodeID.Where({ !$recheckIDs.Contains($_) }))
	$recheckVideoIDs = @($EpisodeID.Where({ $recheckIDs.Contains($_) }))
	$recheckTotal = $recheckVideoIDs.Count
	# 字幕の確認で、番組情報を一度にまとめて読む件数
	$recheckBatchSize = 20
	$videoTotal = $newVideoIDs.Count
	$videoNum = 0
	$isRechecking = $false
	$subtitledIDs = $null
	Set-WorkProgress -Text $script:msg.WebProgressDownload
	foreach ($id in @($newVideoIDs) + $recheckVideoIDs) {
		Update-StartedDownload
		Invoke-SaveRequest
		if (!$isRechecking -and ($videoNum -eq $newVideoIDs.Count)) {
			# ここから先は、字幕の確認。件数と残り時間は、ダウンロードと分けて数え直す
			$isRechecking = $true
			$videoNum = 0
			$StartTime = Get-Date
			Set-WorkProgress -Text $script:msg.WebProgressSubtitle
			Write-Output ('')
			Write-Output ($script:msg.MediumBoldBorder)
			Write-Output ($script:msg.SubtitleRecheckStarted -f $recheckTotal)
			# 字幕がある番組の一覧にない番組は、字幕が追加されていないので、確認の対象から外す(対象が少なければ、一覧を取得するより1件ずつ確認するほうが、通信が少ない)
			if ($recheckTotal -gt $recheckBatchSize) {
				$subtitledIDs = Get-SubtitledEpisodeIDSet
				if ($null -ne $subtitledIDs) {
					$recheckVideoIDs = @($recheckVideoIDs.Where({ $subtitledIDs.Contains($_) }))
					Write-Output ($script:msg.SubtitleListChecked -f $recheckTotal, $recheckVideoIDs.Count)
					$recheckTotal = $recheckVideoIDs.Count
				}
			}
			$videoTotal = $recheckTotal
		}
		if ($isRechecking -and ($null -ne $subtitledIDs) -and !$subtitledIDs.Contains($id)) { continue }
		$videoNum++
		# ディレクトリの存在確認
		if (!(Test-Path -LiteralPath $script:downloadBaseDir -PathType Container)) { throw $script:msg.DownloadDirNotAccessible }

		# 空き容量少ないときは中断
		if ((Get-RemainingCapacity $script:downloadWorkDir) -lt $script:minDownloadWorkDirCapacity ) { Write-Warning ($script:msg.NoEnoughCapacity -f $script:downloadWorkDir ) ; break }
		if ((Get-RemainingCapacity $script:downloadBaseDir) -lt $script:minDownloadBaseDirCapacity ) { Write-Warning ($script:msg.NoEnoughCapacity -f $script:downloadBaseDir ) ; break }

		# 進捗情報の更新
		$toastUpdateParams = @{
			Title     = if ($ToastTitle) { $ToastTitle } else { $id }
			Rate      = [Float]($videoNum / $videoTotal)
			LeftText  = ('{0}/{1}' -f $videoNum, $videoTotal)
			RightText = Get-RemainingTimeText -StartTime $StartTime -Current $videoNum -Total $videoTotal
			Tag       = $script:appName
			Group     = $ToastGroup
		}
		Update-ProgressToast @toastUpdateParams

		Write-Output ($script:msg.ShortBoldBorder)
		Write-Output ('{0}/{1} - {2}' -f $videoNum, $videoTotal, $id)

		# 字幕の確認では、番組情報を、確認の直前に、小分けにまとめて読んでおく(1件ずつ通信を待たないため。先に全部を読むと、確認するころには古くなる)
		$needsSlot = $true
		if ($isRechecking) {
			if ((($videoNum - 1) % $recheckBatchSize) -eq 0) {
				try { Request-VideoInfoBatch -EpisodeIDs @($recheckVideoIDs[($videoNum - 1)..([Math]::Min($videoNum - 1 + $recheckBatchSize, $recheckTotal) - 1)]) }
				catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) }
			}
			# 字幕が追加されていない番組は、yt-dlpを起動しないので、ダウンロードの空きを待たない
			$needsSlot = $false -ne (Get-VideoInfoPrefetchSubtitle -EpisodeID $id)
		}

		# ダウンロードプロセスの制御
		if ($needsSlot) { Wait-YtdlProcess $script:parallelDownloadFileNum }
		Suspend-Process

		# ビデオのダウンロード
		$videoKeyword = if ($KeywordMap.ContainsKey($id)) { $KeywordMap[$id] } else { $Keyword }
		Invoke-VideoDownload -Keyword $videoKeyword -EpisodeID $id -Destination ([String]$DestinationMap[$id]) -Force $false -SkipIfRegistered -MainEpisodeOnly:$MainEpisodeOnly -NonMainKind $NonMainKind -SkipRebroadcast:$SkipRebroadcast
	}

	Invoke-SaveRequest

	# youtube-dlのプロセスが終わるまで待機
	if ($isRechecking) { Set-WorkProgress -Text $script:msg.WebProgressDownload }
	Write-Output ('')
	Write-Output ($script:msg.WaitingDownloadCompletion)
	Wait-DownloadCompletion
	Clear-VideoInfoPrefetch

	# リネームに失敗したファイルを削除
	Write-Output ('')
	Remove-UnRenamedTempFile

	# 結果を表示し、保存できなかった番組を履歴から外す
	try { Complete-StartedDownload }
	catch { Write-Warning $_.Exception.Message }
	Remove-Variable -Name startedDownloads -Scope Script -ErrorAction SilentlyContinue
}
