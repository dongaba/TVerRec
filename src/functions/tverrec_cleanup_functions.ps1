###################################################################################
#
#		TVerRec固有関数スクリプト(失敗ファイルと不要なフォルダの削除)
#
###################################################################################
<#
	.SYNOPSIS
		移動やリネームに失敗して残ったファイルと、不要になったフォルダの削除の関数を定義します。

	.NOTES
		このファイルはtverrec_functions.ps1から読み込まれます。
		単体で読み込まず、tverrec_functions.ps1を読み込んでください。

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest

# 削除する番組やファイルを、しばらく残しておくフォルダの名前(保存場所ごとに作る)
# * 「.」で始まる名前にして、番組を見る画面や、メディアサーバーなどで番組として扱われないようにする
$script:trashDirName = '.tverrec_trash'

#----------------------------------------------------------------------
# 退避用のフォルダの中かどうかの判定
#----------------------------------------------------------------------
function Test-TrashPath {
	<#
		.SYNOPSIS
			パスが、退避用のフォルダ(.tverrec_trash)か、その中のものかどうかを返します。番組やフォルダを探すときに除くために使います。

		.PARAMETER Path
			ファイルやフォルダのパスを指定します。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Path)
	return ('/{0}/' -f $Path.Replace('\', '/')).Contains(('/{0}/' -f $script:trashDirName), [StringComparison]::OrdinalIgnoreCase)
}

#----------------------------------------------------------------------
# 削除する代わりに退避
#----------------------------------------------------------------------
function Move-ToTrash {
	<#
		.SYNOPSIS
			ファイルやフォルダを、削除する代わりに、同じ保存場所の中の退避用のフォルダに移します。

		.DESCRIPTION
			「保存場所/.tverrec_trash/日時/元の相対パス」に移します。日時は、処理を始めてから最初に退避したときのもので、処理ごとに1つのフォルダになります。
			同じ保存場所の中の移動なので、大きな番組でもすぐに終わります。移せなかったときは、例外を出します(元の場所に残ります)。

		.PARAMETER Path
			退避するファイルやフォルダのパスを指定します。

		.PARAMETER BaseDir
			保存場所(ダウンロード先、作業フォルダ、移動先)のパスを指定します。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '削除の代わりに、内部の関数からのみ呼び出す')]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][String]$BaseDir
	)
	if (!(Test-Path Variable:Script:trashRunName) -or !$script:trashRunName) { $script:trashRunName = [DateTime]::Now.ToString('yyyyMMdd_HHmmss', [Globalization.CultureInfo]::InvariantCulture) }
	$basePath = Convert-Path -LiteralPath $BaseDir
	$relativePath = [IO.Path]::GetRelativePath($basePath, $Path)
	if ([IO.Path]::IsPathRooted($relativePath) -or $relativePath.StartsWith('..')) { $relativePath = [IO.Path]::GetFileName($Path) }
	$destination = [IO.Path]::Combine($basePath, $script:trashDirName, $script:trashRunName, $relativePath)
	# 同じ名前のものがあれば、上書きせずに番号を付ける
	$uniquePath = $destination
	for ($i = 2 ; [IO.File]::Exists($uniquePath) -or [IO.Directory]::Exists($uniquePath) ; $i++) {
		$uniquePath = [IO.Path]::Combine([IO.Path]::GetDirectoryName($destination), ('{0} ({1}){2}' -f [IO.Path]::GetFileNameWithoutExtension($destination), $i, [IO.Path]::GetExtension($destination)))
	}
	[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($uniquePath)) | Out-Null
	if ([IO.Directory]::Exists($Path)) { [IO.Directory]::Move($Path, $uniquePath) } else { [IO.File]::Move($Path, $uniquePath) }
}

#----------------------------------------------------------------------
# 退避してから日数が過ぎたものを削除
#----------------------------------------------------------------------
function Remove-ExpiredTrash {
	<#
		.SYNOPSIS
			退避用のフォルダから、残す日数($script:trashRetentionDays)を過ぎたものを削除します。

		.DESCRIPTION
			残す日数が0日なら、前の設定で退避したものを、すべて削除します。
			名前が日時の形のフォルダだけを削除します。退避用のフォルダが空になったら、それも削除します。

		.PARAMETER BaseDir
			保存場所(ダウンロード先、作業フォルダ、移動先)のパスを指定します。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '不要なファイルの削除の処理からのみ呼び出す')]
	[OutputType([Void])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][AllowEmptyString()][String[]]$BaseDir)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$limit = [DateTime]::Now.AddDays(-[Math]::Max(0, [Int]$script:trashRetentionDays))
	foreach ($dir in $BaseDir) {
		if (!$dir) { continue }
		$trashDir = Join-Path $dir $script:trashDirName
		if (!(Test-Path -LiteralPath $trashDir -PathType Container)) { continue }
		foreach ($runDir in @(Get-ChildItem -LiteralPath $trashDir -Directory -Force -ErrorAction SilentlyContinue)) {
			$movedAt = [DateTime]::MinValue
			if (![DateTime]::TryParseExact($runDir.Name, 'yyyyMMdd_HHmmss', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [Ref]$movedAt)) { continue }
			if (([Int]$script:trashRetentionDays -gt 0) -and ($movedAt -gt $limit)) { continue }
			Write-Information ($script:msg.DeleteFile -f $runDir.FullName)
			try { Remove-Item -LiteralPath $runDir.FullName -Recurse -Force -ErrorAction Stop }
			catch { Write-Warning ('{0} : {1}' -f $runDir.FullName, $script:msg.FileCannotBeDeleted) }
		}
		if (@(Get-ChildItem -LiteralPath $trashDir -Force -ErrorAction SilentlyContinue).Count -eq 0) { Remove-Item -LiteralPath $trashDir -Force -ErrorAction SilentlyContinue }
	}
}

#----------------------------------------------------------------------
# ダウンロードの途中で残ったファイルの削除
#----------------------------------------------------------------------
function Remove-LeftoverFile {
	<#
		.SYNOPSIS
			ダウンロードの途中で残ったファイルを削除します。残す日数を設定しているときは、画像と字幕を、削除する代わりに退避します。

		.DESCRIPTION
			画像(.jpg、.webp)と字幕(.srt、.vtt)は、利用者が自分で置いたファイルのことがあるため、退避します。
			それ以外(.part、.ytdlなど)は、ダウンロードの途中にしかできないファイルなので、すぐに削除します。

		.PARAMETER File
			削除するファイルを、パイプラインで指定します。

		.PARAMETER BaseDir
			保存場所(ダウンロード先、作業フォルダ、移動先)のパスを指定します。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '不要なファイルの削除の処理からのみ呼び出す')]
	[OutputType([Void])]
	Param (
		[Parameter(ValueFromPipeline = $true)][System.IO.FileInfo]$File,
		[Parameter(Mandatory = $true)][String]$BaseDir
	)
	begin { $files = [System.Collections.Generic.List[System.IO.FileInfo]]::new() }
	# * 列挙しながら退避すると、退避したファイルがもう一度見つかることがあるため、すべて集めてから処理する
	process { if ($File -and !(Test-TrashPath -Path $File.FullName)) { $files.Add($File) } }
	end {
		foreach ($item in $files) {
			if (([Int]$script:trashRetentionDays -le 0) -or ($item.Extension -notin '.jpg', '.webp', '.srt', '.vtt')) { $item | Remove-File -DelPeriod 0 ; continue }
			try { Move-ToTrash -Path $item.FullName -BaseDir $BaseDir }
			catch { Write-Warning ('{0} : {1}' -f $item.FullName, $script:msg.FileCannotBeDeleted) }
		}
	}
}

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
			残す日数($script:trashRetentionDays)を設定しているときは、削除する代わりに退避します。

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
		# * エピソードIDは10文字または11文字。「episode001.mp4」のような通常のファイルを誤って削除しないよう、長さを限り、episodeで始まる名前を除く
		$targetFiles = (Get-ChildItem -LiteralPath $script:downloadWorkDir -File).Where({ $_.Name -match '^ep(?!isode)[a-z0-9]{8,9}\..*(\.)*(mp4|ts)$' })
	}
	process {
		foreach ($file in $targetFiles) {
			try {
				if ($PSCmdlet.ShouldProcess($file, 'Remove file')) {
					Write-Information ($script:msg.DeleteFile -f $file)
					if ([Int]$script:trashRetentionDays -gt 0) { Move-ToTrash -Path ([String]$file) -BaseDir $script:downloadWorkDir }
					else { Remove-Item -LiteralPath $file -Force -ErrorAction Stop }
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
			残す日数($script:trashRetentionDays)を設定しているときは、削除する代わりに退避します。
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
		# * エピソードIDは10文字または11文字。「episode001.mp4」のような通常のファイルを誤って削除しないよう、長さを限り、episodeで始まる名前を除く
		$targetFiles = @()
		try {
			$foundFiles = @(@('ep*.mp4', 'ep*.ts').ForEach({ [IO.Directory]::EnumerateFiles($script:downloadBaseDir, $_, $enumOptions) }))
			$targetFiles = @($foundFiles.Where({ [IO.Path]::GetFileName($_) -cmatch '^ep(?!isode)[a-z0-9]{8,9}\.(mp4|ts)$' -and !(Test-TrashPath -Path $_) }))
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
					if ([Int]$script:trashRetentionDays -gt 0) { Move-ToTrash -Path ([String]$file) -BaseDir $script:downloadBaseDir }
					else { Remove-Item -LiteralPath $file -Force -ErrorAction Stop }
				}
			} catch { Write-Warning ('{0} : {1}' -f $file, $script:msg.FileCannotBeDeleted) }
		}
	}
}

#----------------------------------------------------------------------
# フォルダをまとめて削除(進捗を表示)
#----------------------------------------------------------------------
function Remove-DirectoryWithProgress {
	<#
		.SYNOPSIS
			フォルダを中身ごと、1つずつ進捗を表示しながら削除します。

		.DESCRIPTION
			並列処理が有効なら並列で、無効なら順番に、進捗のトースト通知を更新しながら削除します。
			削除できないフォルダは、警告を表示して、残りの削除を続けます。

		.PARAMETER Directory
			削除するフォルダを指定します。

		.PARAMETER FailureMessage
			削除できなかったときの警告を指定します。{0}は、フォルダのパスに置き換わります。

		.PARAMETER ToastGroup
			進捗を更新するトースト通知のグループを指定します。

		.PARAMETER NameOnly
			画面に、パスの代わりにフォルダの名前だけを表示します。

		.PARAMETER TrashBaseDir
			保存場所のパスを指定します。残す日数($script:trashRetentionDays)を設定しているときは、削除する代わりに、この中の退避用のフォルダに移します。

		.OUTPUTS
			[String]
			画面に表示する、削除するフォルダの一覧。

		.EXAMPLE
			Remove-DirectoryWithProgress -Directory $ignoreDirs -FailureMessage $script:msg.FileCannotBeDeleted -ToastGroup 'Delete' -NameOnly
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '不要なファイルの削除と番組の移動の処理からのみ呼び出す')]
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyCollection()][System.IO.FileSystemInfo[]]$Directory,
		[Parameter(Mandatory = $true)][String]$FailureMessage,
		[Parameter(Mandatory = $true)][String]$ToastGroup,
		[Switch]$NameOnly,
		[String]$TrashBaseDir = ''
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$total = $Directory.Count
	if ($total -eq 0) { return }
	$targets = @(for ($i = 0 ; $i -lt $total ; $i++) {
			[PSCustomObject]@{ Num = $i + 1 ; Path = $Directory[$i].FullName ; Label = if ($NameOnly) { $Directory[$i].Name } else { $Directory[$i].FullName } }
		})
	$useTrash = $TrashBaseDir -and ([Int]$script:trashRetentionDays -gt 0)
	# 退避は、同じ保存場所の中の移動で、すぐに終わるため、並列にしない
	if ($script:enableMultithread -and !$useTrash) {
		Write-Debug ('Multithread Processing Enabled')
		$targets | ForEach-Object -Parallel {
			$target = $_	# catchの中の$_はエラーの内容に変わるため、変数に取っておく
			Write-Output ('　{0}/{1} - {2}' -f $target.Num, $using:total, $target.Label)
			try { Remove-Item -LiteralPath $target.Path -Recurse -Force -ErrorAction Stop | Out-Null }
			catch { Write-Warning ($using:FailureMessage -f $target.Path) }
		} -ThrottleLimit $script:multithreadNum
		return
	}
	$startTime = Get-Date
	foreach ($target in $targets) {
		# 1件目は、かかる時間がまだ分からないので、残り時間を表示しない
		$isFirst = $target.Num -eq 1
		$toastUpdateParams = @{
			Title     = $target.Label
			Rate      = if ($isFirst) { 0 } else { [Float]($target.Num / $total) }
			LeftText  = ('{0}/{1}' -f $target.Num, $total)
			RightText = if ($isFirst) { '' } else { Get-RemainingTimeText -StartTime $startTime -Current $target.Num -Total $total }
			Tag       = $script:appName
			Group     = $ToastGroup
		}
		Update-ProgressToast @toastUpdateParams
		Write-Output ('　{0}/{1} - {2}' -f $target.Num, $total, $target.Label)
		try {
			if ($useTrash) { Move-ToTrash -Path $target.Path -BaseDir $TrashBaseDir }
			else { Remove-Item -LiteralPath $target.Path -Recurse -Force -ErrorAction Stop | Out-Null }
		} catch { Write-Warning ($FailureMessage -f $target.Path) }
	}
}

#----------------------------------------------------------------------
# 空のフォルダと、隠しファイルしか入っていないフォルダを削除(ダウンロード先フォルダ)
#----------------------------------------------------------------------
function Remove-EmptyDownloadDirectory {
	<#
		.SYNOPSIS
			ダウンロード先フォルダの中の、空のフォルダと、隠しファイルしか入っていないフォルダを削除します。

		.PARAMETER ToastGroup
			進捗を更新するトースト通知のグループを指定します。

		.OUTPUTS
			[String]
			画面に表示する、削除するフォルダの一覧。

		.NOTES
			作業フォルダや番組移動先がダウンロード先の中にあるときは、空でも削除しません。
			中身を調べられないフォルダ(アクセス権がないものなど)は、削除せずに飛ばします。

		.EXAMPLE
			Remove-EmptyDownloadDirectory -ToastGroup 'Delete'
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '不要なファイルの削除と番組の移動の処理からのみ呼び出す')]
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][String]$ToastGroup)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	# * 共有フォルダなどで、濁点の形式(NFC・NFD)が設定と実際の名前で違うことがあるため、そろえて比べる
	$keepDirs = @(@(@($script:downloadWorkDir) + @(([String]$script:saveBaseDir).Split(';').Trim())).Where({ $_ }).ForEach({
				$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($_).TrimEnd('\', '/').Normalize([Text.NormalizationForm]::FormC)
			}))
	$emptyDirs = [System.IO.DirectoryInfo[]]@(foreach ($dir in (Get-ChildItem -LiteralPath $script:downloadBaseDir -Directory -Recurse -ErrorAction SilentlyContinue)) {
			if (Test-TrashPath -Path $dir.FullName) { continue }
			if ($keepDirs -contains $dir.FullName.Normalize([Text.NormalizationForm]::FormC)) { continue }
			try { $visibleItems = @($dir.GetFileSystemInfos().Where({ !$_.Attributes.HasFlag([System.IO.FileAttributes]::Hidden) })) }
			catch { Write-Debug ('{0} - {1}' -f $dir.FullName, $_.Exception.Message) ; continue }
			if ($visibleItems.Count -eq 0) { $dir }
		})
	Remove-DirectoryWithProgress -Directory $emptyDirs -FailureMessage $script:msg.DeleteEmptyDirsFailed -ToastGroup $ToastGroup
}
