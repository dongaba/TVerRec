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
		# * エピソードIDは10文字または11文字。「episode001.mp4」のような通常のファイルを誤って削除しないよう、長さを限り、episodeで始まる名前を除く
		$targetFiles = (Get-ChildItem -LiteralPath $script:downloadWorkDir -File).Where({ $_.Name -match '^ep(?!isode)[a-z0-9]{8,9}\..*(\.)*(mp4|ts)$' })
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
		# * エピソードIDは10文字または11文字。「episode001.mp4」のような通常のファイルを誤って削除しないよう、長さを限り、episodeで始まる名前を除く
		$targetFiles = @()
		try {
			$foundFiles = @(@('ep*.mp4', 'ep*.ts').ForEach({ [IO.Directory]::EnumerateFiles($script:downloadBaseDir, $_, $enumOptions) }))
			$targetFiles = @($foundFiles.Where({ [IO.Path]::GetFileName($_) -cmatch '^ep(?!isode)[a-z0-9]{8,9}\.(mp4|ts)$' }))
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
		[Switch]$NameOnly
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$total = $Directory.Count
	if ($total -eq 0) { return }
	$targets = @(for ($i = 0 ; $i -lt $total ; $i++) {
			[PSCustomObject]@{ Num = $i + 1 ; Path = $Directory[$i].FullName ; Label = if ($NameOnly) { $Directory[$i].Name } else { $Directory[$i].FullName } }
		})
	if ($script:enableMultithread) {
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
		try { Remove-Item -LiteralPath $target.Path -Recurse -Force -ErrorAction Stop | Out-Null }
		catch { Write-Warning ($FailureMessage -f $target.Path) }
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
			中身を調べられないフォルダ(アクセス権がないものなど)は、削除せずに飛ばします。

		.EXAMPLE
			Remove-EmptyDownloadDirectory -ToastGroup 'Delete'
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '不要なファイルの削除と番組の移動の処理からのみ呼び出す')]
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][String]$ToastGroup)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	$emptyDirs = [System.IO.DirectoryInfo[]]@(foreach ($dir in (Get-ChildItem -Path $script:downloadBaseDir -Directory -Recurse -ErrorAction SilentlyContinue)) {
			try { $visibleItems = @($dir.GetFileSystemInfos().Where({ !$_.Attributes.HasFlag([System.IO.FileAttributes]::Hidden) })) }
			catch { Write-Debug ('{0} - {1}' -f $dir.FullName, $_.Exception.Message) ; continue }
			if ($visibleItems.Count -eq 0) { $dir }
		})
	Remove-DirectoryWithProgress -Directory $emptyDirs -FailureMessage $script:msg.DeleteEmptyDirsFailed -ToastGroup $ToastGroup
}
