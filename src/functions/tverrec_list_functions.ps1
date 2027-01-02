###################################################################################
#
#		TVerRec固有関数スクリプト(ダウンロードリストとキーワードの読み込み・作成)
#
###################################################################################
<#
	.SYNOPSIS
		ダウンロードリストとキーワードの読み込み・作成の関数を定義します。

	.NOTES
		このファイルはtverrec_functions.ps1から読み込まれます。
		単体で読み込まず、tverrec_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#region ダウンロードリスト関連
#----------------------------------------------------------------------
# ダウンロードリストの読み込み
#----------------------------------------------------------------------
function Read-DownloadList {
	<#
		.SYNOPSIS
			ダウンロードリストファイルからダウンロード対象の情報を読み込みます。

		.DESCRIPTION
			ダウンロードリストファイルをCSV形式で読み込み、ダウンロード対象の
			情報を配列として返します。

		.OUTPUTS
			[PSCustomObject[]] ダウンロード対象の情報の配列

		.EXAMPLE
			$downloadList = Read-DownloadList

		.NOTES
			この関数は以下の処理を行います：
			1. リストファイルをロック
			2. CSVファイルとして読み込み
			3. ロックを解除
	#>
	[OutputType([String[]])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$listFileData = @()
	try {
		Wait-FileLock $script:listLockFilePath
		$listFileData = Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8
	} catch { throw ($script:msg.LoadFailed -f $script:msg.ListFile) }
	finally { Unlock-File $script:listLockFilePath | Out-Null }
	return $listFileData
}

#----------------------------------------------------------------------
# ダウンロードリストからダウンロードリンクの読み込み
#----------------------------------------------------------------------
function Get-LinkFromDownloadList {
	<#
		.SYNOPSIS
			ダウンロードリストからTVerのエピソードリンクを取得します。

		.DESCRIPTION
			ダウンロードリストファイルからEpisodeIDを抽出し、TVerのエピソード
			リンクに変換して返します。

		.OUTPUTS
			[String[]] TVerのエピソードリンクの配列

		.EXAMPLE
			$videoLinks = Get-LinkFromDownloadList

		.NOTES
			この関数は以下の処理を行います：
			1. リストファイルをロック
			2. CSVファイルとして読み込み
			3. 空行とダウンロード対象外（#で始まる行）を除外
			4. $script:skipEndedEpisodeInListが有効なら、配信終了日時を過ぎた番組を除外し、件数を$script:endedEpisodeCountに記録
			5. EpisodeIDをTVerのエピソードリンクに変換
			6. ロックを解除
	#>
	[OutputType([String[]])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$script:endedEpisodeCount = 0
	if (Test-Path $script:listFilePath -PathType Leaf) {
		try {
			Wait-FileLock $script:listLockFilePath
			# 空行とダウンロード対象外を除外
			$listRecords = @((Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8).Where({ !($_ -cmatch '^\s*$') }).Where({ !($_.EpisodeID -cmatch '^#') }))
			# 配信終了日時を過ぎた番組を除外
			if ($script:skipEndedEpisodeInList) {
				$activeRecords = @($listRecords.Where({ !(Test-EndedListRecord $_) }))
				$script:endedEpisodeCount = $listRecords.Count - $activeRecords.Count
				$listRecords = $activeRecords
			}
			$videoLinks = @($listRecords | Select-Object episodeID)
		} catch { throw ($script:msg.LoadFailed -f $script:msg.ListFile) }
		finally { Unlock-File $script:listLockFilePath | Out-Null }
	} else { $videoLinks = @() }
	# 有効な行がない場合(ヘッダーのみ、またはすべてコメントアウト)は、StrictModeで空配列のプロパティ参照がエラーになるため、先に返す
	if ($videoLinks.Count -eq 0) { return @() }
	$episodeIDs = [String[]]$videoLinks.episodeID
	return @($episodeIDs)
}

#----------------------------------------------------------------------
# ダウンロードリストの番組の配信が終了しているかの判定
#----------------------------------------------------------------------
function Test-EndedListRecord {
	<#
		.SYNOPSIS
			ダウンロードリストの番組が、配信終了日時を過ぎているかを判定します。

		.DESCRIPTION
			配信終了日時(endTime)は日本時間で記録されているため、日本時間の現在日時と比べます。
			配信終了日時の列がない場合、空の場合、日時として読み取れない場合は、終了していないものとして扱います。

		.PARAMETER Record
			ダウンロードリストの1行分のレコードを指定します。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)]$Record)
	$endTimeProperty = $Record.PSObject.Properties['endTime']
	if (!$endTimeProperty -or [String]::IsNullOrWhiteSpace($endTimeProperty.Value)) { return $false }
	$endTime = [DateTime]::MinValue
	# * Export-Csvの日時の書式は環境の言語設定によって異なるため、現在の言語設定で読み取れなければ、言語によらない書式で読み取る
	$isParsed = $false
	foreach ($culture in [CultureInfo]::CurrentCulture, [CultureInfo]::InvariantCulture) {
		if ([DateTime]::TryParse($endTimeProperty.Value, $culture, [System.Globalization.DateTimeStyles]::None, [Ref]$endTime)) { $isParsed = $true ; break }
	}
	if (!$isParsed) { return $false }
	return ($endTime -le [DateTimeOffset]::UtcNow.ToOffset([TimeSpan]::FromHours(9)).DateTime)
}

#----------------------------------------------------------------------
# ダウンロードリストデータの成形
#----------------------------------------------------------------------
function Format-ListRecord {
	<#
		.SYNOPSIS
			ビデオ情報をダウンロードリストレコードの形式に整形します。

		.DESCRIPTION
			ビデオ情報オブジェクトを参照で受け取り、ダウンロードリストファイルに
			保存するための形式に整形します。

		.PARAMETER VideoInfo
			ビデオ情報を含むオブジェクトを指定します。

		.OUTPUTS
			[PSCustomObject]
			ダウンロードリストレコード。以下のプロパティを含みます：
			- seriesName: シリーズ名
			- seriesID: シリーズID
			- seriesPageURL: シリーズページのURL
			- seasonName: シーズン名
			- seasonID: シーズンID
			- episodeNo: エピソード番号
			- episodeName: エピソードタイトル
			- episodeID: エピソードID
			- episodePageURL: エピソードページのURL
			- media: メディア名
			- provider: プロバイダー名
			- broadcastDate: 放送日
			- endTime: 終了時間
			- keyword: キーワード
			- ignoreWord: 無視する単語
			- descriptionText: 説明文（オプション）
			- destination: 保存先の名前

		.EXAMPLE
			$listRecord = Format-ListRecord -VideoInfo $VideoInfo

		.NOTES
			この関数は以下の処理を行います：
			1. ビデオ情報から必要なデータを抽出
			2. ダウンロードリストレコードの形式に整形
			3. 説明文の有無に応じてプロパティを追加
			4. 整形したレコードを返す
	#>
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$VideoInfo)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$downloadListItem = [PSCustomObject]@{
		seriesName     = $VideoInfo.seriesName
		seriesID       = $VideoInfo.seriesID
		seriesPageURL  = $VideoInfo.seriesPageURL
		seasonName     = $VideoInfo.seasonName
		seasonID       = $VideoInfo.seasonID
		episodeNo      = $VideoInfo.episodeNum
		episodeName    = $VideoInfo.episodeName
		episodeID      = $VideoInfo.episodeID
		episodePageURL = $VideoInfo.episodePageURL
		media          = $VideoInfo.mediaName
		provider       = $VideoInfo.providerName
		broadcastDate  = $VideoInfo.broadcastDate
		endTime        = $VideoInfo.endTime
		keyword        = $VideoInfo.keyword
		ignoreWord     = $VideoInfo.ignoreWord
	}
	if ($script:extractDescTextToList) { $downloadListItem | Add-Member -NotePropertyName descriptionText -NotePropertyValue $VideoInfo.descriptionText }
	else { $downloadListItem | Add-Member -NotePropertyName descriptionText -NotePropertyValue '' }
	$downloadListItem | Add-Member -NotePropertyName destination -NotePropertyValue $(if ($VideoInfo.PSObject.Properties['destination']) { [String]$VideoInfo.destination } else { '' })
	return $downloadListItem
}

#----------------------------------------------------------------------
# ダウンロードリストに、保存先の列を追加
#----------------------------------------------------------------------
function Add-ListDestinationColumn {
	<#
		.SYNOPSIS
			ダウンロードリストに、保存先の名前の列(destination)がなければ追加します。

		.DESCRIPTION
			4.0.2までに作ったリストには、この列がありません。列がないまま番組を追加すると、保存先が書き込まれないため、先に追加します。
			リストのファイルは、呼び出す側でロックしてください。

		.OUTPUTS
			[Void]
			この関数は値を返しません。
	#>
	[OutputType([Void])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (!(Test-Path -LiteralPath $script:listFilePath -PathType Leaf)) { return }
	$header = [String](Get-Content -LiteralPath $script:listFilePath -Encoding UTF8 -TotalCount 1)
	if (!$header -or ($header.Replace('"', '').Split(',').Trim() -contains 'destination')) { return }
	$records = @(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8 -ErrorAction Stop)
	$tempPath = '{0}.{1}.tmp' -f $script:listFilePath, [Guid]::NewGuid().ToString('N')
	try {
		if ($records.Count -gt 0) { $records | Select-Object -Property *, @{ Name = 'destination' ; Expression = { '' } } | Export-Csv -LiteralPath $tempPath -Encoding UTF8 -ErrorAction Stop }
		else { [IO.File]::WriteAllText($tempPath, ('{0},destination{1}' -f $header, [Environment]::NewLine), [Text.UTF8Encoding]::new($false)) }
		Move-TempFileOver -TempPath $tempPath -Path $script:listFilePath -BackupPath ('{0}.bak' -f $script:listFilePath)
	} finally { if (Test-Path -LiteralPath $tempPath) { Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue } }
}

#----------------------------------------------------------------------
# ダウンロードリストの番組の保存先を取得
#----------------------------------------------------------------------
function Get-ListDestination {
	<#
		.SYNOPSIS
			ダウンロードリストに書かれた、番組ごとの保存先の名前を返します。

		.DESCRIPTION
			登録されていない名前は、警告を表示して除きます(その番組は、いつもの場所に保存します)。

		.OUTPUTS
			[Hashtable]
			キーがエピソードID、値が保存先の名前。保存先を選んでいない番組は含みません。
	#>
	[CmdletBinding()]
	[OutputType([Hashtable])]
	Param ()
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$destinations = @{}
	if (!(Test-Path -LiteralPath $script:listFilePath -PathType Leaf)) { return $destinations }
	$saveDirNames = @(@(Get-NamedSaveDir).ForEach({ $_.Name }))
	$unknownNames = [System.Collections.Generic.HashSet[String]]::new([StringComparer]::OrdinalIgnoreCase)
	try {
		Wait-FileLock $script:listLockFilePath
		foreach ($record in @(Import-Csv -LiteralPath $script:listFilePath -Encoding UTF8)) {
			$name = if ($record.PSObject.Properties['destination']) { ([String]$record.destination).Trim().Normalize([Text.NormalizationForm]::FormC) } else { '' }
			if (!$name -or !$record.episodeID -or $record.episodeID.StartsWith('#')) { continue }
			if ($name -in $saveDirNames) { $destinations[$record.episodeID] = $name }
			elseif ($unknownNames.Add($name)) { Write-Warning ($script:msg.NamedSaveDirUnknown -f $name) }
		}
	} catch { throw ($script:msg.LoadFailed -f $script:msg.ListFile) }
	finally { Unlock-File $script:listLockFilePath | Out-Null }
	return $destinations
}

#----------------------------------------------------------------------
# TVer番組ダウンロードリスト作成のメイン処理
#----------------------------------------------------------------------
function Update-VideoList {
	<#
		.SYNOPSIS
			TVer番組のダウンロードリストを作成します。

		.DESCRIPTION
			指定されたキーワードでTVer番組を検索し、ダウンロードリストを作成します。
			無視リストに登録されている番組は除外されます。
			$script:skipNonMainEpisodeが有効なときは、本編ではない番組(予告、解説放送版など)も除外されます。
			$script:skipRebroadcastEpisodeが有効なときは、再配信された保存済みの話も除外されます。

		.PARAMETER Keyword
			検索キーワードを指定します。

		.PARAMETER Destination
			保存先の名前($script:namedSaveDirで付けた名前)を指定します。省略すると、いつもの場所に保存します。

		.OUTPUTS
			System.Void

		.EXAMPLE
			Update-VideoList -Keyword "ドラマ"

		.NOTES
			処理の流れ:
			1. キーワードでTVer番組を検索
			2. 無視リストに登録されている番組を除外
			3. ダウンロードリストをCSVファイルに出力
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$Keyword,
		[Parameter(Mandatory = $true)][String]$EpisodeID,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Destination = ''
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$ignoreWord = ''
	$newVideo = $null
	$ignore = $false
	# TVerのAPIを叩いて番組情報取得
	Invoke-StatisticsCheck -Operation 'getinfo'
	$videoInfo = Get-VideoInfo $EpisodeID
	if ($null -eq $videoInfo) { Write-Warning ($script:msg.EpisodeInfoRetrievalFailed) ; return }
	$videoInfo | Add-Member -MemberType NoteProperty -Name 'keyword' -Value $Keyword
	$videoInfo | Add-Member -MemberType NoteProperty -Name 'destination' -Value $Destination
	# ダウンロード対象外に入っている番組の場合はリスト出力しない
	$ignoreTitles = @(Get-IgnoreListCached)	# リスト作成中はキャッシュを使い、番組ごとにファイルを読み直さない
	foreach ($ignoreTitle in $ignoreTitles) {
		if ($ignoreTitle) {
			if (Test-IgnoreMatch -Pattern $ignoreTitle -Target @($videoInfo.seriesName, $videoInfo.episodeName) -Mode Literal) {
				$ignoreWord = $ignoreTitle ; Update-IgnoreList $ignoreTitle ; $ignore = $true
				$videoInfo.episodeID = ('#{0}' -f $videoInfo.episodeID)
				break
			}
		}
	}
	# 本編だけをダウンロードする設定なら、予告や解説放送版なども対象外にする
	if (!$ignore) {
		$ignoreWord = Get-NonMainEpisodeTag -Name @($videoInfo.episodeName, $videoInfo.seriesName) -Kind @(Get-NonMainEpisodeKind)
		if ($ignoreWord) {
			$ignore = $true
			$videoInfo.episodeID = ('#{0}' -f $videoInfo.episodeID)
		}
	}
	# 再配信された同じ話を飛ばす設定なら、保存済みの話の再配信も対象外にする
	if (!$ignore -and $script:skipRebroadcastEpisode -and (Find-SavedBroadcast -VideoInfo $videoInfo)) {
		$ignoreWord = $script:msg.RebroadcastTag
		$ignore = $true
		$videoInfo.episodeID = ('#{0}' -f $videoInfo.episodeID)
	}
	$videoInfo | Add-Member -MemberType NoteProperty -Name 'ignoreWord' -Value $ignoreWord
	# 番組情報のコンソール出力
	if ($DebugPreference -ne 'SilentlyContinue') { Show-VideoDebugInfo $videoInfo }
	# スキップフラグが立っているかチェック
	if ($ignore) { Write-Warning ($script:msg.ListIgnoredAdded) ; $newVideo = Format-ListRecord $videoInfo }
	else { Write-Output ($script:msg.ListAdded) ; $newVideo = Format-ListRecord $videoInfo }
	# ダウンロードリストCSV書き出し
	try {
		Wait-FileLock $script:listLockFilePath
		if ($Destination) { Add-ListDestinationColumn }
		if ($PSCmdlet.ShouldProcess($script:listFilePath, 'Add to download list')) { $newVideo | Export-Csv -LiteralPath $script:listFilePath -Encoding UTF8 -Append }
		Write-Debug ($script:msg.ListWritten)
	} catch {
		Write-Warning ($script:msg.ListUpdateFailed) ; return
	} finally {
		Unlock-File $script:listLockFilePath | Out-Null
		Remove-Variable -Name keyword, videoLink, ignoreWord, newVideo, ignore, episodeID, ignoreTitles, ignoreTitle -ErrorAction SilentlyContinue
	}
}

#endregion ダウンロードリスト関連
