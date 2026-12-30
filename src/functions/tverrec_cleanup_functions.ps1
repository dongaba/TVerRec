###################################################################################
#
#		TVerRec固有関数スクリプト(失敗ファイルの削除)
#
###################################################################################
<#
	.SYNOPSIS
		移動やリネームに失敗して残ったファイルの削除の関数を定義します。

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
