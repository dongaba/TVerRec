###################################################################################
#
#		TVerRec固有関数スクリプト(番組ファイルの移動)
#
###################################################################################
<#
	.SYNOPSIS
		番組ファイルの移動の関数を定義します。

	.NOTES
		このファイルはtverrec_functions.ps1から読み込まれます。
		単体で読み込まず、tverrec_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

#region 番組ファイル移動関連
#----------------------------------------------------------------------
# ディレクトリのパスを末尾のフォルダ名ごとにグループ化
#----------------------------------------------------------------------
function Group-DirectoryPathByLeaf {
	<#
		.SYNOPSIS
			ディレクトリのパスを、末尾のフォルダ名ごとにまとめます。

		.DESCRIPTION
			番組の移動元と移動先を「末尾のフォルダ名」で突き合わせるために、パスをフォルダ名ごとに集約します。
			同じフォルダ名のディレクトリが複数ある場合は、すべてのパスを保持します。
			(後から見つかったもので上書きしたり、先に見つかったものだけを採用したりしません)
			同じパスが重複して渡された場合は1つにまとめます。パスの大文字小文字は区別しません。

		.PARAMETER Path
			ディレクトリのパスの配列を指定します。

		.OUTPUTS
			[Hashtable]
			キーがフォルダ名、値がそのフォルダ名のパスの配列。キーの大文字小文字は区別しません。
	#>
	[OutputType([Hashtable])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][AllowNull()][AllowEmptyString()][String[]]$Path)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$groups = @{}
	foreach ($dirPath in $Path) {
		if ([String]::IsNullOrWhiteSpace($dirPath)) { continue }
		$trimmedPath = $dirPath.TrimEnd('\', '/')
		if (!$trimmedPath) { continue }
		$leaf = Split-Path -Leaf $trimmedPath
		if (!$leaf) { continue }
		# * macOSの共有フォルダでは、濁点などが分解形式(NFD)の名前になることがある。移動元と移動先で形式が違っても一致するように、キーは合成形式(NFC)にそろえる
		$leaf = $leaf.Normalize([Text.NormalizationForm]::FormC)
		if (!$groups.ContainsKey($leaf)) { $groups[$leaf] = [Collections.Generic.List[String]]::new() }
		if ($groups[$leaf] -inotcontains $trimmedPath) { $groups[$leaf].Add($trimmedPath) }
	}
	return $groups
}

#----------------------------------------------------------------------
# 番組のジャンルを記録
#----------------------------------------------------------------------
function Save-SeriesGenre {
	<#
		.SYNOPSIS
			シリーズごとの番組のジャンルを、ファイル(db/series_genre.csv)に記録します。

		.DESCRIPTION
			番組を移動するときに、ジャンルで移動先を選ぶために使います。配信が終わった番組のジャンルはTVerから取得できないため、ダウンロードするときに記録します。
			同じ内容がすでに記録されていれば、何もしません。記録できなくても、ダウンロードは続けます。

		.PARAMETER VideoInfo
			ダウンロードする番組の情報を指定します。

		.OUTPUTS
			[Void]
			この関数は値を返しません。
	#>
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][PSCustomObject]$VideoInfo)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (!(Test-Path Variable:Script:genreFilePath) -or !$script:genreFilePath) { return }
	foreach ($name in 'seriesID', 'genre') { if (!$VideoInfo.PSObject.Properties[$name] -or !$VideoInfo.$name) { return } }
	$seriesID = [String]$VideoInfo.seriesID
	$genre = [String]$VideoInfo.genre
	try {
		if (!(Test-Path Variable:Script:seriesGenreSaved) -or ($null -eq $script:seriesGenreSaved)) { $script:seriesGenreSaved = Import-SeriesGenre }
		if ($script:seriesGenreSaved[$seriesID] -eq $genre) { return }
		# * ロックファイルがないと、ロックできずに待ち続けてしまう
		if (!(Test-Path -LiteralPath $script:genreLockFilePath -PathType Leaf)) { New-Item -ItemType File -Path $script:genreLockFilePath -ErrorAction SilentlyContinue | Out-Null }
		Wait-FileLock $script:genreLockFilePath
		try { [PSCustomObject]@{ seriesID = $seriesID ; genre = $genre } | Add-CsvRecordWithRetry -Path $script:genreFilePath }
		finally { Unlock-File $script:genreLockFilePath | Out-Null }
		$script:seriesGenreSaved[$seriesID] = $genre
	} catch { Write-Warning ($script:msg.GenreSaveFailed) ; Write-Warning ('　{0}' -f $_.Exception.Message) }
}

#----------------------------------------------------------------------
# 記録した番組のジャンルを読み込み
#----------------------------------------------------------------------
function Import-SeriesGenre {
	<#
		.SYNOPSIS
			記録した番組のジャンルを読み込みます。

		.OUTPUTS
			[Hashtable]
			キーがシリーズのID、値がジャンル。同じシリーズの記録が複数あれば、後のものを使います。記録がなければ空。
	#>
	[OutputType([Hashtable])]
	Param ()
	$genres = @{}
	if (Test-Path -LiteralPath $script:genreFilePath -PathType Leaf) {
		foreach ($record in (Import-Csv -LiteralPath $script:genreFilePath -Encoding UTF8 -ErrorAction Stop)) {
			if ($record.seriesID) { $genres[$record.seriesID] = [String]$record.genre }
		}
	}
	return $genres
}

#----------------------------------------------------------------------
# ジャンルごとの移動先の設定を読み取り
#----------------------------------------------------------------------
function ConvertFrom-GenreMoveSetting {
	<#
		.SYNOPSIS
			ジャンルごとの移動先の設定($script:moveDirByGenre)を、ジャンルとフォルダの組にします。

		.PARAMETER Setting
			「アニメ=Anime;ドラマ=Drama」の形の文字列を指定します。

		.OUTPUTS
			[PSCustomObject[]]
			Genre(ジャンル)とFolder(フォルダ)を持つオブジェクト。形が違う指定は、警告を表示して除きます。
	#>
	[OutputType([PSCustomObject])]
	Param ([Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$Setting)
	foreach ($entry in $Setting.Split(';').Trim().Where({ $_ })) {
		$genre, $folder = ($entry -split '[=＝]', 2).ForEach({ $_.Trim() })
		if (!$genre -or !$folder -or !$folder.Trim('\', '/')) { Write-Warning ($script:msg.MoveGenreRuleInvalid -f $entry) ; continue }
		[PSCustomObject]@{ Genre = $genre ; Folder = $folder }
	}
}

#----------------------------------------------------------------------
# 番組のジャンルで移動先を選択
#----------------------------------------------------------------------
function Select-DestinationByGenre {
	<#
		.SYNOPSIS
			移動先の候補から、番組のジャンルに合うものを1つ選びます。

		.DESCRIPTION
			番組のジャンルに指定したフォルダの中にある候補が1つなら、それを選びます。
			1つもなければ、ほかのジャンルに指定したフォルダの中にある候補を除き、残りが1つなら、それを選びます。
			フォルダの大文字小文字と、濁点などの形式(NFC/NFD)の違いは区別しません。

		.PARAMETER Path
			移動先の候補のパスを指定します。

		.PARAMETER Genre
			番組のジャンル(Format-GenreTextの戻り値)を指定します。

		.PARAMETER Rule
			ジャンルとフォルダの組(ConvertFrom-GenreMoveSettingの戻り値)を指定します。

		.OUTPUTS
			[String]
			選んだ移動先のパス。1つに決まらなければ空文字。
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][String[]]$Path,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][String]$Genre,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyCollection()][PSCustomObject[]]$Rule
	)
	if (!$Genre -or !$Rule) { return '' }
	$genreWords = $Genre.Split('／')
	$own = [Collections.Generic.List[String]]::new()
	$unassigned = [Collections.Generic.List[String]]::new()
	foreach ($candidate in $Path) {
		# パスを「/」で区切った形にそろえ、フォルダの名前が途中で切れずに一致するかを調べる
		$target = '/{0}/' -f $candidate.Normalize([Text.NormalizationForm]::FormC).Replace('\', '/').Trim('/')
		$matched = @($Rule.Where({ $target.Contains(('/{0}/' -f $_.Folder.Normalize([Text.NormalizationForm]::FormC).Replace('\', '/').Trim('/')), [StringComparison]::OrdinalIgnoreCase) }))
		if ($matched.Count -eq 0) { $unassigned.Add($candidate) }
		elseif ($matched.Where({ @($_.Genre -split '\s*[／/]\s*').Where({ $_ -in $genreWords }) })) { $own.Add($candidate) }
	}
	$selected = @(if ($own.Count -ne 0) { $own } else { $unassigned })
	if ($selected.Count -eq 1) { return $selected[0] }
	return ''
}

#----------------------------------------------------------------------
# ダウンロード済みの番組ファイルのジャンルを取得
#----------------------------------------------------------------------
function Get-VideoFileGenre {
	<#
		.SYNOPSIS
			ダウンロードディレクトリにある番組ファイルのジャンルを返します。

		.DESCRIPTION
			ダウンロード履歴から番組のシリーズを調べ、記録したジャンルを返します。
			記録がなければ、TVerから番組情報を取得します(配信が終わった番組は取得できません)。
			ダウンロード履歴とジャンルの記録は、はじめて使うときに読み込み、使い回します。

		.PARAMETER Path
			番組ファイルのパスを指定します。

		.OUTPUTS
			[String]
			ジャンル(Format-GenreTextの戻り値)。分からなければ空文字。
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# 字幕などのファイルも番組ファイルと同じ場所へ移動するため、拡張子を除いて比べる
	$toKey = { Param ([String]$Value) ([IO.Path]::ChangeExtension($Value, $null)).Normalize([Text.NormalizationForm]::FormC).Replace('\', '/').Trim('/').ToLowerInvariant() }
	try {
		if (!(Test-Path Variable:Script:moveHistoryIndex) -or ($null -eq $script:moveHistoryIndex)) {
			$index = @{}
			foreach ($record in (Import-Csv -LiteralPath $script:histFilePath -Encoding UTF8 -ErrorAction Stop)) {
				if ($record.videoPath -and ($record.videoPath -ne '-- IGNORED --')) { $index[(& $toKey $record.videoPath)] = $record }
			}
			$script:moveSeriesGenre = Import-SeriesGenre
			$script:moveHistoryIndex = $index
		}
		$record = $script:moveHistoryIndex[(& $toKey ([IO.Path]::GetRelativePath((Convert-Path -LiteralPath $script:downloadBaseDir), $Path)))]
		if (!$record) { return '' }
		$seriesID = ([String]$record.videoSeriesPage).Split('/')[-1]
		if (!$script:moveSeriesGenre.ContainsKey($seriesID)) {
			# * 取得できなくても、同じシリーズの番組ごとに問い合わせないように、結果を残す
			$script:moveSeriesGenre[$seriesID] = ''
			$videoInfo = Get-VideoInfo -EpisodeID (([String]$record.videoPage).Split('/')[-1]) -WarningAction SilentlyContinue 3>$null
			if ($videoInfo) { $script:moveSeriesGenre[$seriesID] = [String]$videoInfo.genre }
		}
		return $script:moveSeriesGenre[$seriesID]
	} catch { Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $_.Exception.Message) ; return '' }
}

#----------------------------------------------------------------------
# 移動するファイルを移動先ごとにまとめる
#----------------------------------------------------------------------
function Get-MoveFileGroup {
	<#
		.SYNOPSIS
			同じ名前の移動元と移動先のフォルダについて、移動するファイルを移動先ごとにまとめます。

		.DESCRIPTION
			移動先が1つなら、すべてのファイルをその移動先にまとめます。
			移動先が複数あるときは、ファイルごとに、番組のジャンルで移動先を選びます。

		.PARAMETER SourceDir
			移動元のフォルダのパスを指定します。

		.PARAMETER DestinationDir
			移動先のフォルダのパスを指定します。

		.PARAMETER Rule
			ジャンルとフォルダの組(ConvertFrom-GenreMoveSettingの戻り値)を指定します。

		.OUTPUTS
			[PSCustomObject[]]
			Source(移動元)、Destination(移動先。決まらなければ空文字)、Files(ファイル)を持つオブジェクト。
	#>
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][String[]]$SourceDir,
		[Parameter(Mandatory = $true)][String[]]$DestinationDir,
		[Parameter(Mandatory = $true)][AllowNull()][AllowEmptyCollection()][PSCustomObject[]]$Rule
	)
	foreach ($source in $SourceDir) {
		# 番組と一緒に保存した字幕ファイルは、番組ファイルと一緒に移動するため、ここには含めない
		$files = @(@(Get-ChildItem -LiteralPath $source -File -ErrorAction SilentlyContinue).Where({ !(Test-SubtitleFileHasVideo -Path $_.FullName) }))
		if ($DestinationDir.Count -eq 1) { [PSCustomObject]@{ Source = $source ; Destination = $DestinationDir[0] ; Files = $files } ; continue }
		if (!$Rule) { [PSCustomObject]@{ Source = $source ; Destination = '' ; Files = $files } ; continue }
		$files |
			Group-Object -Property { Select-DestinationByGenre -Path $DestinationDir -Genre (Get-VideoFileGenre -Path $_.FullName) -Rule $Rule } |
			ForEach-Object { [PSCustomObject]@{ Source = $source ; Destination = $_.Name ; Files = @($_.Group) } }
	}
}

#----------------------------------------------------------------------
# 番組ファイルの隣に保存した字幕ファイルの取得
#----------------------------------------------------------------------
function Get-VideoSubtitleFile {
	<#
		.SYNOPSIS
			番組ファイルと同じフォルダにある、その番組の字幕ファイル(.srt)を取得します。

		.DESCRIPTION
			番組ファイルが「番組.mp4」のとき、「番組.srt」と「番組.言語.srt」を、その番組の字幕ファイルとします。
			番組ファイル自体は、なくてもかまいません(移動や削除のあとにも使えます)。

		.PARAMETER VideoPath
			番組ファイルのパスを指定します。

		.OUTPUTS
			[PSCustomObject[]]
			Path(字幕ファイルのパス)とSuffix(番組ファイルの名前から拡張子を除いた部分に続く文字列。例: .ja.srt)を持つオブジェクト。
	#>
	[OutputType([PSCustomObject[]])]
	Param ([Parameter(Mandatory = $true)][String]$VideoPath)
	$dir = Split-Path -Parent $VideoPath
	if (!$dir -or !(Test-Path -LiteralPath $dir -PathType Container)) { return @() }
	# * macOSの共有フォルダでは、濁点などが分解形式(NFD)の名前になることがあるため、合成形式(NFC)にそろえて比べる
	$baseName = [IO.Path]::GetFileNameWithoutExtension($VideoPath).Normalize([Text.NormalizationForm]::FormC)
	$pattern = '^{0}(?<suffix>(\.[A-Za-z0-9_-]{{1,20}})?\.srt)$' -f [Regex]::Escape($baseName)
	return @(foreach ($file in @(Get-ChildItem -LiteralPath $dir -Filter '*.srt' -File -ErrorAction SilentlyContinue)) {
			if ($file.Name.Normalize([Text.NormalizationForm]::FormC) -match $pattern) { [PSCustomObject]@{ Path = $file.FullName ; Suffix = $Matches['suffix'] } }
		})
}

#----------------------------------------------------------------------
# 字幕ファイルの隣に、その番組のファイルがあるかの確認
#----------------------------------------------------------------------
function Test-SubtitleFileHasVideo {
	<#
		.SYNOPSIS
			字幕ファイル(.srt)と同じフォルダに、その番組のファイル(mp4かts)があるかどうかを確認します。

		.DESCRIPTION
			ダウンロードが中断して残った字幕ファイルと、番組と一緒に保存した字幕ファイルを見分けるために使います。

		.PARAMETER Path
			字幕ファイルのパスを指定します。

		.OUTPUTS
			[Boolean]
			番組のファイルがあれば$true、なければ$false。字幕ファイル(.srt)でないときも$false。
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	if ([IO.Path]::GetExtension($Path) -ne '.srt') { return $false }
	$dir = Split-Path -Parent $Path
	$baseName = [IO.Path]::GetFileNameWithoutExtension($Path)
	$baseNames = @($baseName ; if ($baseName -match '^(?<video>.+)\.[A-Za-z0-9_-]{1,20}$') { $Matches['video'] })
	foreach ($name in $baseNames) {
		foreach ($extension in '.mp4', '.ts') {
			if (Test-Path -LiteralPath (Resolve-ExistingPath -Path (Join-Path $dir ($name + $extension))) -PathType Leaf) { return $true }
		}
	}
	return $false
}

#----------------------------------------------------------------------
# 番組ファイルの移動(移動先に同名ファイルがある場合の動作を指定可能)
#----------------------------------------------------------------------
function Move-VideoFileToDestination {
	<#
		.SYNOPSIS
			ファイルを移動先ディレクトリに移動します。移動先に同名ファイルがある場合の動作を指定できます。

		.DESCRIPTION
			ファイルを移動先ディレクトリに移動します。
			移動先に同名のファイルが既に存在する場合は、ConflictActionに従って動作します。
			- Overwrite: 上書きします(既定。従来の動作)
			            ただし、移動先のファイルに字幕があり、移動元のファイルに字幕がない場合は、字幕が失われるため上書きしません(Result=SubtitleKept)
			            このとき DeleteSubtitleLess を指定すると、移動元のファイルを削除します(Result=SubtitleDiscarded)
			- Skip     : 移動せず、移動元にファイルを残します
			- Rename   : 「ファイル名 (1).mp4」のように、重複しない名前を付けて移動します
			上記以外の値はOverwriteとして扱います。
			番組ファイルの隣に字幕ファイル(.srt)があれば、番組ファイルと一緒に移動します(名前を変えたときは、字幕ファイルの名前もそろえます)。

		.PARAMETER Path
			移動するファイルのパスを指定します。

		.PARAMETER DestinationDir
			移動先ディレクトリのパスを指定します。

		.PARAMETER ConflictAction
			移動先に同名ファイルがある場合の動作(Overwrite/Skip/Rename)を指定します。

		.OUTPUTS
			[PSCustomObject]
			Result(Moved/Overwritten/Skipped/Renamed/SubtitleKept/SubtitleDiscarded)とDestination(移動後のパス。Skipped/SubtitleKept/SubtitleDiscardedの場合は$null)を持つオブジェクト。

		.EXAMPLE
			Move-VideoFileToDestination -Path '/download/番組/第1話.mp4' -DestinationDir '/save/番組' -ConflictAction 'Skip'
	#>
	[CmdletBinding()]
	[OutputType([PSCustomObject])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][String]$DestinationDir,
		[Parameter(Mandatory = $false)][String]$ConflictAction = 'Overwrite',
		[Parameter(Mandatory = $false)][Switch]$DeleteSubtitleLess
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$fileName = Split-Path -Leaf $Path
	$subtitleFiles = @(if ([IO.Path]::GetExtension($fileName) -in '.mp4', '.ts') { Get-VideoSubtitleFile -VideoPath $Path })
	# 移動先に同名の番組があるかを、名前の正規化形式(NFC/NFD)の違いを吸収して確認するため、実在する名前のパスに解決する
	$DestinationDir = Resolve-ExistingPath -Path $DestinationDir
	$destPath = Resolve-ExistingPath -Path (Join-Path $DestinationDir $fileName)
	$result = 'Moved'
	if (Test-Path -LiteralPath $destPath) {
		if ($ConflictAction -eq 'Skip') { return [PSCustomObject]@{ Result = 'Skipped' ; Destination = $null } }
		elseif ($ConflictAction -eq 'Rename') {
			$baseName = [System.IO.Path]::GetFileNameWithoutExtension($fileName)
			$extension = [System.IO.Path]::GetExtension($fileName)
			$num = 1
			do {
				$destPath = Resolve-ExistingPath -Path (Join-Path $DestinationDir ('{0} ({1}){2}' -f $baseName, $num, $extension))
				$num++
			} while (Test-Path -LiteralPath $destPath)
			$result = 'Renamed'
		} else {
			# 上書きの場合、移動先に字幕があり、移動元に字幕がなければ、字幕が失われるため上書きしない
			if (((Test-VideoFileHasSubtitle -VideoPath $destPath) -eq $true) -and ((Test-VideoFileHasSubtitle -VideoPath $Path) -eq $false)) {
				# 削除指定の場合は、移動先に字幕付きのファイルがあるため、字幕なしの移動元のファイルを削除する
				if ($DeleteSubtitleLess) {
					Remove-Item -LiteralPath $Path -Force -ErrorAction Stop
					foreach ($subtitleFile in $subtitleFiles) { Remove-Item -LiteralPath $subtitleFile.Path -Force -ErrorAction SilentlyContinue }
					return [PSCustomObject]@{ Result = 'SubtitleDiscarded' ; Destination = $null }
				}
				return [PSCustomObject]@{ Result = 'SubtitleKept' ; Destination = $null }
			}
			$result = 'Overwritten'
		}
	}
	Move-Item -LiteralPath $Path -Destination $destPath -Force -ErrorAction Stop
	$destBasePath = Join-Path (Split-Path -Parent $destPath) ([IO.Path]::GetFileNameWithoutExtension($destPath))
	foreach ($subtitleFile in $subtitleFiles) {
		$destSubtitlePath = Resolve-ExistingPath -Path ($destBasePath + $subtitleFile.Suffix)
		try { Move-Item -LiteralPath $subtitleFile.Path -Destination $destSubtitlePath -Force -ErrorAction Stop }
		catch { Write-Warning ($script:msg.MoveFileFailed -f $subtitleFile.Path) }
	}
	return [PSCustomObject]@{ Result = $result ; Destination = $destPath }
}
#endregion 番組ファイル移動関連
