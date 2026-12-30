###################################################################################
#
#		TVerRec固有関数スクリプト(TVer番組のダウンロード処理、保存ファイル名の決定、失敗ファイルの削除)
#
###################################################################################
<#
	.SYNOPSIS
		TVer番組のダウンロード処理、保存ファイル名の決定、失敗ファイルの削除の関数を定義します。

	.NOTES
		このファイルはtverrec_functions.ps1から読み込まれます。
		単体で読み込まず、tverrec_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#region ダウンロード関連
#----------------------------------------------------------------------
# 「《」と「》」、「【」と「】」で挟まれた文字を除去
#----------------------------------------------------------------------
function Remove-SpecialNote {
	<#
		.SYNOPSIS
			特定の特殊文字で囲まれた文字列を削除します。

		.DESCRIPTION
			入力テキストから特定の特殊文字（《》、【】）で囲まれた文字列を削除します。
			ただし、括弧の組ごとに判定し、括弧の間が10文字以上ある組だけを削除します（短い組は残します）。

		.PARAMETER text
			処理対象のテキストを指定します。

		.OUTPUTS
			[String]
			特殊文字で囲まれた文字列が削除されたテキスト。

		.EXAMPLE
			$cleanedText = Remove-SpecialNote -text "これは【テスト】です"

		.NOTES
			この関数は以下の処理を行います：
			1. 《》と【】の組を1組ずつ検出
			2. 括弧の間が10文字以上ある組だけを削除(括弧を含めた長さが11文字を超えるもの。従来の「開き括弧と閉じ括弧の位置の差が10を超える」と同じ基準)
			3. 1組でも削除した場合は、余分な空白を除去(何も削除しなければ元のテキストのまま)
			4. 処理後のテキストを返す
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	Param ([Parameter(Mandatory = $false)][String]$text = '')
	begin {
		Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	}
	process {
		if ($PSCmdlet.ShouldProcess($text, 'Trim characters')) {
			# 括弧の組ごとに、間が10文字以上ある組だけを削除する(長い組が1つあるだけで、【再】のような短い組まで消さないため)
			# * 括弧を含めた長さ-1が、従来の「開き括弧と閉じ括弧の位置の差」にあたる
			# * 置換のスクリプトブロックの中から削除の有無を伝えるため、ハッシュテーブルを使う
			$state = @{ Removed = $false }
			$result = [regex]::Replace($text, '《.*?》|【.*?】', {
					Param ($m)
					if (($m.Value.Length - 1) -gt 10) { $state.Removed = $true ; return '' }
					return $m.Value
				})
			if ($state.Removed) { $text = ($result -replace '\s+', ' ').Trim() }
		}
	}
	end {
		return $text
	}
}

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

		.PARAMETER VideoInfo
			番組情報を指定します。合致した場合は、この番組情報が変更されます。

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
		[Parameter(Mandatory = $true)][Ref]$Result
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	foreach ($ignoreTitle in @(Get-IgnoreListCached)) {
		if (Test-IgnoreMatch -Pattern $ignoreTitle -Target @($VideoInfo.fileName, $VideoInfo.seriesName) -Mode Wildcard) {
			Update-IgnoreList $ignoreTitle ; Write-Warning ($script:msg.IgnoreEpisodeAdded)
			$VideoInfo | Add-Member -MemberType NoteProperty -Name 'validated' -Value '0'
			$VideoInfo.fileName = '-- IGNORED --'
			$VideoInfo.fileRelPath = '-- IGNORED --'
			$Result.Value = Format-HistoryRecord $VideoInfo
			return
		}
	}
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
		[Parameter(Mandatory = $true)][Ref]$Result
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$newVideo = $null
	$skipDownload = $false
	if ($VideoInfo.fileRelPath) {
		# * 履歴が渡されていない(キャッシュ有効)ときは索引で判定し、履歴の全件走査を避ける
		if ($null -eq $HistFileData) {
			Sync-LatestHistoryCache
			$histMatch = @(if ((Get-HistoryCacheIndex).Paths.Contains([String]$VideoInfo.fileRelPath)) { $true })
		} else { $histMatch = @($HistFileData.Where({ $_.videoPath -eq $VideoInfo.fileRelPath })) }
	}
	else {
		Write-Warning ($script:msg.FileNameRetrievalFailed)
		$Result.Value = [PSCustomObject]@{ Stop = $true ; NewVideo = $null ; SkipDownload = $false }
		return
	}

	$checkIgnoreAndDownload = $false
	$downloadMessage = $null
	if ($script:downloadWhenEpisodeIdChanged) {
		# 履歴ファイルまたは実ファイルに存在する	→エピソードIDが変更になったのでダウンロードする
		# 履歴ファイルにも実ファイルにも存在しない	→新規の番組なのでダウンロードする
		$checkIgnoreAndDownload = $true
		if (($histMatch.Count -ne 0) -or (Test-Path -LiteralPath (Resolve-ExistingPath -Path $VideoInfo.filePath))) { $downloadMessage = $script:msg.DownloadEpisodeIdChanged }
		else { $downloadMessage = $script:msg.DownloadEpisodeAdded }
	} elseif ($histMatch.Count -ne 0) {
		# 履歴ファイルに存在する	→スキップして次のファイルに
		Write-Warning ($script:msg.DownloadHistExists)
		$VideoInfo | Add-Member -MemberType NoteProperty -Name 'validated' -Value '1' ; $VideoInfo.fileName = '-- SKIPPED --'
		$newVideo = Format-HistoryRecord $VideoInfo ; $skipDownload = $true
	} elseif (Test-Path -LiteralPath (Resolve-ExistingPath -Path $VideoInfo.filePath)) {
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
		Register-IgnoredVideo -VideoInfo $VideoInfo -Result ([Ref]$ignoredVideo)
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
			そのあとyoutube-dlを起動し、1秒待機します。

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

		.PARAMETER keyword
			検索キーワードを参照で指定します。

		.PARAMETER videoLink
			ダウンロードするTVer番組のURLを参照で指定します。

		.PARAMETER force
			強制的にダウンロードを実行するかどうかを指定します。
			デフォルトは$falseです。

		.PARAMETER skipIfRegistered
			別の処理(別のPCなど)が、先に同じ番組のダウンロードを始めていれば、ダウンロードしません。
			履歴にない番組だけを集めてから順にダウンロードする、一括ダウンロードとリストダウンロードで指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.EXAMPLE
			Invoke-VideoDownload -keyword $keyword -episodeID $episodeID -force $true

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
		[Parameter(Mandatory = $false)][String]$keyword,
		[Parameter(Mandatory = $true)][String]$episodeID,
		[Parameter(Mandatory = $false)][Boolean]$force = $false,
		[Switch]$skipIfRegistered
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$newVideo = $null
	$skipDownload = $false
	# TVerのAPIを叩いて番組情報取得
	Invoke-StatisticsCheck -Operation 'getinfo'
	$videoInfo = Get-VideoInfo $episodeID
	if ($null -eq $videoInfo) { Write-Warning ($script:msg.EpisodeInfoRetrievalFailed) ; return }
	$videoInfo | Add-Member -MemberType NoteProperty -Name 'keyword' -Value $keyword
	# ダウンロードファイル名を生成
	Format-VideoFileInfo $videoInfo
	# 番組タイトルが取得できなかった場合はスキップ次の番組へ
	if (($videoInfo.fileName -eq '.mp4') -or ($videoInfo.fileName -eq '.ts')) { Write-Warning ($script:msg.EpisodeTitleRetrievalFailed) ; return }
	# 番組情報のコンソール出力
	Show-VideoInfo $videoInfo
	if ($DebugPreference -ne 'SilentlyContinue') { Show-VideoDebugInfo $videoInfo }
	# 字幕の有無の記録と、字幕が追加された番組の再ダウンロード判定
	$subtitleTracking = Test-SubtitleTrackingEnabled
	$subtitleCheck = [PSCustomObject]@{ Stop = $false ; Status = $null ; Recheck = $false }
	$histFileData = $null
	if (!$force -and $subtitleTracking) {
		Resolve-SubtitleRecheck -VideoInfo $videoInfo -HistFileData ([Ref]$histFileData) -Result ([Ref]$subtitleCheck)
		if ($subtitleCheck.Stop) { return }
	}
	if ($force -or $subtitleCheck.Recheck) {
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
		Resolve-DownloadDecision -VideoInfo $videoInfo -HistFileData $histFileData -Result ([Ref]$decision)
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
	Save-VideoHistory -NewVideo $newVideo -Result ([Ref]$historySaved) -SkipIfRegistered:$skipIfRegistered -SubtitleRecheck:$subtitleCheck.Recheck
	if (!$historySaved) { return }
	# スキップ対象やダウンロード対象外は飛ばして次のファイルへ
	if ($skipDownload) { return }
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

		.PARAMETER videoInfo
			ビデオ情報を含むオブジェクトを指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.EXAMPLE
			Format-VideoFileInfo -videoInfo $videoInfo

		.NOTES
			この関数は以下の処理を行います：
			1. シリーズ名、シーズン名、エピソード番号などからファイル名を生成
			2. メディア名やシリーズ名に基づいてディレクトリパスを生成
			3. ファイル名の長さ制限を適用
			4. ビデオ情報オブジェクトに保存情報を追加
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$videoInfo)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$videoName = ''
	# ファイル名を生成
	if ($script:addSeriesName) { $videoName = ('{0}{1} ' -f $videoName, $videoInfo.seriesName) }
	if ($script:addSeasonName) { $videoName = ('{0}{1} ' -f $videoName, $videoInfo.seasonName) }
	if ($videoName.Trim() -ne $videoInfo.episodeName.Trim() ) {
		if ($script:addBroadcastDate) { $videoName = ('{0}{1} ' -f $videoName, $videoInfo.broadcastDate.replace('/', '-')) }	#きょうのわんこなど「2025/3/17週放送」のようなパターン
		if ($script:addEpisodeNumber) { $videoName = ('{0}Ep{1} ' -f $videoName, $videoInfo.episodeNum) }
		$videoName = ('{0}{1}' -f $videoName, $videoInfo.episodeName)
	} else {
		if ($script:addBroadcastDate) { $videoName = ('{0}{1} ' -f $videoName, $videoInfo.broadcastDate.replace('/', '-')) }	#きょうのわんこなど「2025/3/17週放送」のようなパターン
		if ($script:addEpisodeNumber) { $videoName = ('{0}Ep{1} ' -f $videoName, $videoInfo.episodeNum) }
	}
	# ファイル名にできない文字列を除去
	$videoName = ((Get-FileNameWoInvalidChar (Remove-SpecialCharacter $videoName)) -replace '\s+', ' ').Trim()
	# SMBで255バイトまでしかファイル名を持てないらしいので、超えないようにファイル名をトリミング。安全目の上限値としており、限界値は攻めていない
	# * macOSでは濁点などが分解(NFD)されて増えるため、NFDでのバイト数で数える
	$fileNameLimit = $script:fileNameLengthMax - 30
	if ((Get-FileNameByteCount $videoName) -gt $fileNameLimit) {
		$videoName = ('{0}……' -f (Limit-FileNameByteCount -Name $videoName -Limit $fileNameLimit))
	}
	$videoName = ('{0}.{1}' -f $videoName, $script:videoContainerFormat)
	$videoInfo | Add-Member -MemberType NoteProperty -Name 'fileName' -Value $videoName

	# フォルダ名を生成
	$videoFileDir = @()
	if ($script:sortVideoByMedia) { $videoFileDir += Get-FileNameWoInvalidChar (Remove-SpecialCharacter ($videoInfo.mediaName).Trim(' ', '.')) }
	if ($script:sortVideoBySeries) {
		$seriesDirName = Get-FileNameWoInvalidChar (Remove-SpecialCharacter ('{0} {1}' -f $videoInfo.seriesName, $videoInfo.seasonName ).Trim(' ', '.'))
		# フォルダ名もSMBの255バイト制限があるため、長い場合はトリミング(末尾の空白・ピリオドはWindowsで使えないので除去)
		$dirNameLimit = $script:fileNameLengthMax - 30
		if ((Get-FileNameByteCount $seriesDirName) -gt $dirNameLimit) {
			$seriesDirName = ('{0}……' -f (Limit-FileNameByteCount -Name $seriesDirName -Limit $dirNameLimit).Trim(' ', '.'))
		}
		$videoFileDir += $seriesDirName
	}
	if ($videoFileDir) { $videoFileDir = Join-Path $script:downloadBaseDir @videoFileDir }		# 3コ以上行けるので配列のまま渡す
	else { $videoFileDir = $script:downloadBaseDir }
	$videoInfo | Add-Member -MemberType NoteProperty -Name 'fileDir' -Value $videoFileDir.Replace('\', '/')

	$videoFilePath = Join-Path $videoFileDir $videoInfo.fileName
	$videoInfo | Add-Member -MemberType NoteProperty -Name 'filePath' -Value $videoFilePath.Replace('\', '/')
	$videoFileRelPath = $videoFilePath.Replace($script:downloadBaseDir, '')
	$videoInfo | Add-Member -MemberType NoteProperty -Name 'fileRelPath' -Value $videoFileRelPath.Replace('\', '/').TrimStart('/')

	Remove-Variable -Name videoName, fileNameLimit, seriesDirName, dirNameLimit, videoFileDir, videoFilePath, videoFileRelPath -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# 番組情報表示
#----------------------------------------------------------------------
function Show-VideoInfo {
	<#
		.SYNOPSIS
			番組の基本情報をコンソールに表示します。

		.DESCRIPTION
			指定されたビデオ情報から、番組名、放送日、メディア名、終了日時、
			エピソード詳細などの情報をコンソールに表示します。

		.PARAMETER videoInfo
			表示する番組情報を含むオブジェクトを指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.EXAMPLE
			Show-VideoInfo -videoInfo $videoInfo

		.NOTES
			この関数は以下の情報を表示します：
			1. エピソード名（ファイル名から拡張子を除いたもの）
			2. 放送日
			3. メディア名
			4. 終了日時
			5. エピソード詳細（説明文）
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$videoInfo)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# 末尾の「.拡張子」だけを取り除く(Replaceだと、番組名の中の「mp4」「ts」まで消えてしまうため)
	$ext = ('.{0}' -f $script:videoContainerFormat)
	$episodeName = if ($videoInfo.fileName.EndsWith($ext, [StringComparison]::OrdinalIgnoreCase)) { $videoInfo.fileName.Substring(0, $videoInfo.fileName.Length - $ext.Length) } else { $videoInfo.fileName }
	Write-Output ($script:msg.EpisodeName -f $episodeName)
	Write-Output ($script:msg.BroadcastDate -f $videoInfo.broadcastDate)
	Write-Output ($script:msg.MediaName -f $videoInfo.mediaName)
	Write-Output ($script:msg.EndDate -f $videoInfo.endTime)
	<#
		Write-Output ($script:msg.IsBrightcove -f $videoInfo.isBrightcove)
		Write-Output ($script:msg.IsStreaks -f $videoInfo.isStreaks)
	#>
	Write-Output ($script:msg.EpisodeDetail -f $videoInfo.descriptionText)
}

#----------------------------------------------------------------------
# 番組情報デバッグ表示
#----------------------------------------------------------------------
function Show-VideoDebugInfo {
	<#
		.SYNOPSIS
			番組のデバッグ情報をコンソールに表示します。

		.DESCRIPTION
			指定されたビデオ情報から、デバッグ用の情報（エピソードページURL）を
			コンソールに表示します。

		.PARAMETER videoInfo
			表示する番組情報を含むオブジェクトを指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.EXAMPLE
			Show-VideoDebugInfo -videoInfo $videoInfo

		.NOTES
			この関数は以下の情報を表示します：
			1. エピソードページのURL
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$videoInfo)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	Write-Debug $videoInfo.episodePageURL
}

#----------------------------------------------------------------------
# ダウンロードスケジュールに合わせたスケジュール制御
#----------------------------------------------------------------------
function Suspend-Process () {
	<#
		.SYNOPSIS
			ダウンロードスケジュールに基づいてプロセスを一時停止します。

		.DESCRIPTION
			ダウンロードスケジュールに基づいてプロセスを一時停止します。
			指定された曜日と時間にダウンロードを停止し、次の正時まで待機します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.NOTES
			この関数は以下の処理を行います：
			1. 現在の日付と時刻を取得
			2. スケジュールに基づいて停止時間を確認
			3. 停止時間の場合は次の正時まで待機
	#>
	[OutputType([Void])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if ($script:scheduleStop) {
		Write-Debug ('Checking execution schedule')
		while ($true) {
			$currentDateTime = Get-Date
			$currentDay = ($currentDateTime).DayOfWeek.ToString().Substring(0, 3)
			$currentHour = ($currentDateTime).Hour
			if ($script:stopSchedule.ContainsKey($currentDay)) {
				if ($script:stopSchedule[$currentDay] -contains $currentHour) {
					Write-Output ($script:msg.WaitSuspendTime -f ($currentDateTime))
					# 次の正時までの時間差を計算
					$timeDifference = $currentDateTime.Date.AddHours($currentDateTime.Hour + 1) - $currentDateTime
					Start-Sleep -Seconds ([math]::Ceiling($timeDifference.TotalSeconds))
				} else { break }
			} else { break }
		}
	}
	Remove-Variable -Name currentDateTime, currentDay, currentHour, timeDifference -ErrorAction SilentlyContinue
}
#endregion ダウンロード関連


#region ダウンロード失敗ファイル削除関連
#----------------------------------------------------------------------
# 移動に失敗したファイルを削除(作業フォルダ)
#----------------------------------------------------------------------
function Remove-UnMovedTempFile {
	<#
		.SYNOPSIS
			作業フォルダ内の移動に失敗したファイルを削除します。

		.DESCRIPTION
			作業フォルダ内の移動に失敗したファイルを削除します。
			ファイル名が特定のパターンに一致するファイルを削除します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.NOTES
			この関数は以下の処理を行います：
			1. 作業フォルダ内のファイルを検索
			2. ファイル名が特定のパターンに一致するファイルを削除
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	Param ()
	begin {
		Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
		$targetFiles = (Get-ChildItem -LiteralPath $script:downloadWorkDir -File).Where({ $_.Name -match '^ep[a-z0-9]{8}\..*(\.)*(mp4|ts)$' })
	}
	process {
		foreach ($file in $targetFiles) {
			try {
				if ($PSCmdlet.ShouldProcess($file, 'Remove file')) {
					Write-Information ($script:msg.DeleteFile -f $file)
					Remove-Item -LiteralPath $file -Force -ErrorAction Stop
				}
			} catch { Write-Warning ('{0} : {1}' -f $file, $script:msg.FileCannotBeDeleted) }
		}
	}
}

#----------------------------------------------------------------------
# リネームに失敗したファイルを削除(ダウンロード先フォルダ)
#----------------------------------------------------------------------
function Remove-UnRenamedTempFile {
	<#
		.SYNOPSIS
			ダウンロード先フォルダ内のリネームに失敗したファイルを削除します。

		.DESCRIPTION
			ダウンロード先フォルダ内のリネームに失敗したファイルを削除します。
			ファイル名が特定のパターンに一致するファイルを削除します。
			`$script:deleteUnrenamedFile`が`$false`の場合は、削除せずに、残したファイルを警告として表示します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。

		.NOTES
			この関数は以下の処理を行います：
			1. ダウンロード先フォルダ内のファイルを検索
			2. 削除しない設定の場合は、見つけたファイルを警告として表示して終了
			3. ファイル名が特定のパターンに一致するファイルを削除
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	Param ()
	begin {
		Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
		# * cmdやfindの出力を経由すると、コンソールのコードページ(932など)で表せない文字を含むパスが文字化けして削除できないため、.NETで列挙する
		$enumOptions = [IO.EnumerationOptions]::new()
		$enumOptions.RecurseSubdirectories = $true
		$enumOptions.IgnoreInaccessible = $true
		$targetFiles = @()
		try {
			$foundFiles = @(@('ep*.mp4', 'ep*.ts').ForEach({ [IO.Directory]::EnumerateFiles($script:downloadBaseDir, $_, $enumOptions) }))
			$targetFiles = @($foundFiles.Where({ [IO.Path]::GetFileName($_) -cmatch '^ep[a-z0-9]{8}\.(mp4|ts)$' }))
		} catch { Write-Warning ('{0} : {1}' -f $script:downloadBaseDir, $_.Exception.Message) }
	}
	process {
		# 削除しない設定の場合は、削除せずに残したファイルを警告として表示する
		if (!$script:deleteUnrenamedFile) {
			foreach ($file in $targetFiles) { Write-Warning ($script:msg.UnrenamedFileKept -f $file) }
			return
		}
		Write-Output ($script:msg.DeleteFilesFailedToRename)
		foreach ($file in $targetFiles) {
			try {
				if ($PSCmdlet.ShouldProcess($file, 'Remove file')) {
					Write-Information ($script:msg.DeleteFile -f $file)
					Remove-Item -LiteralPath $file -Force -ErrorAction Stop
				}
			} catch { Write-Warning ('{0} : {1}' -f $file, $script:msg.FileCannotBeDeleted) }
		}
	}
}
#endregion ダウンロード失敗ファイル削除関連
