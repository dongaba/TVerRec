###################################################################################
#
#		TVerRec自動アップデート処理スクリプト
#
###################################################################################
<#
	.SYNOPSIS
		TVerRecを最新バージョンに更新するスクリプト

	.DESCRIPTION
		TVerRecの最新バージョンをダウンロードし、インストールします。
		以下のチャンネルから選択してダウンロードできます：
		- release（安定版）
		- prerelease（プレリリース版）
		- master（開発版）
		- beta（ベータ版）
		- dev（開発版）

	.NOTES
	前提条件:
	- Windows、Linux、またはmacOS環境で実行する必要があります
	- PowerShell 7.0以上を推奨です
	- インターネット接続が必要です
	- TVerRecの設定ファイルが正しく設定されている必要があります
	- 設定ファイルでupdateChannelが正しく設定されている必要があります
	- 十分なディスク容量が必要です
	- 管理者権限が必要な場合があります

	更新チャンネル:
	1. release
	- 安定版
	- 一般利用向け
	2. prerelease
	- プレリリース版
	- テスト版
	3. master
	- 開発版メイン
	- 最新機能テスト用
	4. beta
	- ベータ版
	- テスト用
	5. dev
	- 開発版
	- 開発者向け

	処理の流れ:
	1. 準備
	1.1 作業ディレクトリの作成
	1.2 古いファイルの削除
	2. ダウンロード
	2.1 チャンネルの選択
	2.2 最新バージョンの取得
	3. インストール
	3.1 アーカイブの展開
	3.2 ファイルの配置
	4. クリーンアップ
	4.1 古いファイルの削除
	4.2 権限の設定
	5. 移行処理
	5.1 設定ファイルの更新
	5.2 ディレクトリ構造の更新

	.EXAMPLE
		# スクリプトの実行（デフォルトのチャンネル）
		.\update_tverrec.ps1

	.OUTPUTS
		System.Void
		このスクリプトは以下の出力を行います：
		- 更新処理の開始通知
		- 作業ディレクトリの作成状況
		- ダウンロードの進捗状況
		- ファイルの配置状況
		- クリーンアップ処理の状況
		- 更新完了通知
		- エラー発生時のエラーメッセージ
		- デバッグ情報（設定時）

	.LINK
		https://github.com/dongaba/TVerRec
#>

Set-StrictMode -Version Latest
Add-Type -AssemblyName System.IO.Compression.FileSystem | Out-Null

#----------------------------------------------------------------------
# Zipファイルを解凍
#----------------------------------------------------------------------
function Expand-Zip {
	<#
		.SYNOPSIS
			Zipファイルを解凍します。

		.DESCRIPTION
			指定したZipファイルを、指定したディレクトリに解凍します。
			解凍先に同名のファイルがある場合は上書きします。

		.PARAMETER Path
			解凍するZipファイルのパスを指定します。

		.PARAMETER Destination
			解凍先のディレクトリのパスを指定します。

		.OUTPUTS
			[Void]

		.EXAMPLE
			Expand-Zip -Path "./ffmpeg.zip" -Destination "./bin"

		.NOTES
			Zipファイルが存在しない場合は例外を発生させます。
	#>
	[CmdletBinding()]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][String]$Destination
	)
	Write-Debug ('{0} - {1}' -f $MyInvocation.MyCommand.Name, $Path)
	if (Test-Path -Path $Path) {
		Write-Verbose ('Extracting {0} into {1}' -f $Path, $Destination)
		[System.IO.Compression.ZipFile]::ExtractToDirectory($Path, $Destination, $true)
		Write-Verbose ('Extracted {0}' -f $Path)
	} else { throw ($script:msg.FileNotFound -f $Path) }
	Remove-Variable -Name path, destination -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# ディレクトリの上書き
#----------------------------------------------------------------------
function Move-File() {
	<#
		.SYNOPSIS
			ディレクトリまたはファイルを、移動先に上書きして移動します。

		.DESCRIPTION
			移動元が移動先に存在するディレクトリの場合は、配下のファイルとディレクトリを再帰的に移動(上書き)し、移動後の空の移動元を削除します。
			それ以外の場合は、Move-Itemで強制的に移動します。移動に失敗したものは、$script:moveErrorsに記録して、続行します。
			ただし、アップデータ自身(update_tverrec.ps1・update_tverrec.sh・update_tverrec.cmd)は、実行中のため移動の対象から除外します。

		.PARAMETER Source
			移動元のファイルまたはディレクトリのパスを指定します。

		.PARAMETER Destination
			移動先のパスを指定します。

		.OUTPUTS
			[Void]

		.EXAMPLE
			Move-File -Source "./TVerRec-master" -Destination "../"
	#>
	[CmdletBinding()]
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][String]$Source,
		[Parameter(Mandatory = $true)][String]$Destination
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if ((Test-Path $Destination) -and (Test-Path -PathType Container $Source)) {
		# ディレクトリ上書き(移動先に存在 かつ ディレクトリ)は再帰的にMove-File呼び出し
		$items = (Get-ChildItem $Source).Where({ $_.Name -notin 'update_tverrec.ps1', 'update_tverrec.sh', 'update_tverrec.cmd' })
		foreach ($item in $items) { Move-File -Source $item.FullName -Destination (Join-Path $Destination $item.Name) }
		# 移動し終わったディレクトリを削除
		Remove-Item -LiteralPath $Source -Recurse -Force | Out-Null
	} else {
		# 移動先に対象なし または ファイルのMove-Itemに-Forceつけて実行
		Write-Output ('{0} → {1}' -f $Source, $Destination)
		Move-Item -LiteralPath $Source -Destination $Destination -Force -ErrorVariable moveItemErrors | Out-Null
		# * 使用中などで上書きできなくても、Move-Itemのエラーでは処理が止まらないため、呼び出し元で確認できるように記録する
		foreach ($moveItemError in $moveItemErrors) { $script:moveErrors += ('{0} ({1})' -f $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination), $moveItemError.Exception.Message) }
	}
	Remove-Variable -Name source, destination, items, item, moveItemErrors, moveItemError -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# 存在したら削除
#----------------------------------------------------------------------
function Remove-IfExist {
	<#
		.SYNOPSIS
			存在する場合に、ファイルまたはディレクトリを削除します。

		.DESCRIPTION
			指定したパスが存在する場合に限り、配下を含めて強制的に削除します。存在しない場合は何もしません。
			-WhatIfと-Confirmに対応しています。

		.PARAMETER Path
			削除するファイルまたはディレクトリのパスを指定します。ワイルドカードも指定できます。

		.OUTPUTS
			[Void]

		.EXAMPLE
			Remove-IfExist -Path "../docker"
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if ((Test-Path $Path) -and $PSCmdlet.ShouldProcess($Path, 'Remove')) { Remove-Item -LiteralPath $Path -Force -Recurse | Out-Null }
	Remove-Variable -Name path -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# 存在したらリネーム
#----------------------------------------------------------------------
function Rename-IfExist {
	<#
		.SYNOPSIS
			存在する場合に、ファイルの名前を変更します。

		.DESCRIPTION
			指定したパスにファイルが存在する場合に限り、名前を変更します。存在しない場合や、ディレクトリの場合は何もしません。

		.PARAMETER Path
			名前を変更するファイルのパスを指定します。

		.PARAMETER NewName
			新しいファイル名を指定します(パスではなく名前のみ)。

		.OUTPUTS
			[Void]

		.EXAMPLE
			Rename-IfExist -Path "./a.txt" -NewName "b.txt"
	#>
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][String]$NewName
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (Test-Path $Path -PathType Leaf) { Rename-Item -LiteralPath $Path -NewName $NewName -Force }
	Remove-Variable -Name path, newName -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# 存在したら移動
#----------------------------------------------------------------------
function Move-IfExist {
	<#
		.SYNOPSIS
			存在する場合に、ファイルを移動します。

		.DESCRIPTION
			指定したパスにファイルが存在する場合に限り、移動先に強制的に移動(上書き)します。存在しない場合や、ディレクトリの場合は何もしません。

		.PARAMETER Path
			移動するファイルのパスを指定します。

		.PARAMETER Destination
			移動先のパスを指定します。

		.OUTPUTS
			[Void]

		.EXAMPLE
			Move-IfExist -Path "./a.txt" -Destination "../b.txt"
	#>
	Param (
		[Parameter(Mandatory = $true)][String]$Path,
		[Parameter(Mandatory = $true)][String]$Destination
	)
	Write-Debug ('{0}' -f $MyInvocation.MyCommand.Name)
	if (Test-Path $Path -PathType Leaf) { Move-Item -LiteralPath $Path -Destination $Destination -Force | Out-Null }
	Remove-Variable -Name path, destination -ErrorAction SilentlyContinue
}

#----------------------------------------------------------------------
# 設定と履歴のバックアップ
#----------------------------------------------------------------------
function New-SettingBackup {
	<#
		.SYNOPSIS
			更新の前に、設定(conf)と、ダウンロードリスト・履歴(db)のフォルダを、まるごと1つのZipファイルに保存します。

		.DESCRIPTION
			TVerRecのフォルダの中のbackupフォルダに、日時とバージョンを付けた名前で保存します。新しいほうから指定した数だけを残し、古いものは削除します。
			Dockerで使うcontainer-dataフォルダがあれば、それも保存します。処理中だけ使うファイル(*.lock、*.tmp)、名前が「.」で始まるファイル、コンテナの中のTailscaleのログインの情報は含めません。
			使用中のファイルも読めるように、ほかの処理の書き込みを許したまま読みます。
			設定ファイルにはTVerのログイン情報が入っていることがあるため、macOS・Linuxでは、自分だけが読めるようにします。

		.PARAMETER RootDir
			TVerRecのフォルダを指定します。

		.PARAMETER Version
			使用中のバージョンを指定します。ファイル名に使います。

		.PARAMETER KeepCount
			残すバックアップの数を指定します。

		.OUTPUTS
			[String]
			保存したZipファイルのパス。保存するファイルがなければ空文字。

		.NOTES
			保存できなかった場合は、例外を発生させます。
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '更新処理からのみ呼び出す内部関数のため')]
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][String]$RootDir,
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$Version,
		[Parameter(Mandatory = $false)][Int]$KeepCount = 5
	)
	$RootDir = Convert-Path -LiteralPath $RootDir
	# コンテナの中のTailscaleのログインの情報(鍵)は、ほかの場所に写さない
	$tailscaleDir = (Join-Path $RootDir 'container-data' 'tailscale') + [IO.Path]::DirectorySeparatorChar
	$files = @(
		foreach ($name in 'conf', 'db', 'container-data') { Get-ChildItem -LiteralPath (Join-Path $RootDir $name) -File -Recurse -ErrorAction SilentlyContinue | Where-Object { ($_.Extension -notin '.lock', '.tmp') -and !$_.Name.StartsWith('.') -and !$_.FullName.StartsWith($tailscaleDir) } }
	)
	if ($files.Count -eq 0) { return '' }
	$backupDir = Join-Path $RootDir 'backup'
	if (!(Test-Path -LiteralPath $backupDir -PathType Container)) { New-Item -ItemType Directory -Path $backupDir -ErrorAction Stop | Out-Null }
	$versionText = ($Version.Trim() -replace '^v' -replace '[^0-9A-Za-z._-]', '_')
	$zipPath = Join-Path $backupDir ('tverrec-backup_{0}{1}.zip' -f [DateTime]::Now.ToString('yyyyMMdd-HHmmss', [CultureInfo]::InvariantCulture), $(if ($versionText) { '_v{0}' -f $versionText }))
	$isSaved = $false
	try {
		$zipStream = [IO.File]::Open($zipPath, [IO.FileMode]::Create)
		try {
			if (!$IsWindows) { & chmod 600 $zipPath }
			$zip = [IO.Compression.ZipArchive]::new($zipStream, [IO.Compression.ZipArchiveMode]::Create, $true)
			try {
				foreach ($file in $files) {
					$entry = $zip.CreateEntry([IO.Path]::GetRelativePath($RootDir, $file.FullName).Replace('\', '/'))
					$entry.LastWriteTime = [DateTimeOffset]$file.LastWriteTime
					$source = [IO.File]::Open($file.FullName, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
					try {
						$target = $entry.Open()
						try { $source.CopyTo($target) } finally { $target.Dispose() }
					} finally { $source.Dispose() }
				}
			} finally { $zip.Dispose() }
		} finally { $zipStream.Dispose() }
		$isSaved = $true
	} finally {
		# 途中で失敗したときは、作りかけのファイルを残さない
		if (!$isSaved) { Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue }
	}
	Get-ChildItem -LiteralPath $backupDir -Filter 'tverrec-backup_*.zip' -File | Sort-Object -Property Name -Descending | Select-Object -Skip $KeepCount | Remove-Item -Force -ErrorAction SilentlyContinue
	return $zipPath
}

#----------------------------------------------------------------------
# VERSIONファイルのメジャーバージョン
#----------------------------------------------------------------------
Function Get-MajorVersion {
	<#
		.SYNOPSIS
			VERSIONファイルに書かれた番号の、先頭の区切り(4.0.0なら4)を返します。

		.PARAMETER Path
			VERSIONファイルのパスを指定します。

		.OUTPUTS
			[Int]
			メジャーバージョン。ファイルがない場合や、番号を読み取れない場合は0。

		.EXAMPLE
			Get-MajorVersion -Path '../VERSION'
	#>
	[OutputType([Int])]
	Param ([Parameter(Mandatory = $true)][String]$Path)
	if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { return 0 }
	if ([IO.File]::ReadAllText($Path) -match '^\s*v?(\d+)') { return [Int]$Matches[1] }
	return 0
}

#----------------------------------------------------------------------
# 入力を受け付けられるか
#----------------------------------------------------------------------
Function Test-InputAvailable {
	<#
		.SYNOPSIS
			利用者が、画面から入力できる状態で実行しているかを返します。

		.DESCRIPTION
			タスクスケジューラやcronなどから実行している場合は、確認の入力を待つと止まったままになるため、確認の前に判定します。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ()
	return ([Environment]::UserInteractive -and ![Console]::IsInputRedirected)
}

#----------------------------------------------------------------------
# 3.xから4.0.0以降への更新の確認
#----------------------------------------------------------------------
Function Confirm-MajorUpdate {
	<#
		.SYNOPSIS
			3.xから4.0.0以降に更新すると変わることを表示し、更新してよいかを確認します。

		.DESCRIPTION
			「yes」と入力された場合だけ、$trueを返します。入力を受け付けられない場合は、確認せずに$falseを返します。
			この更新処理は、3.xの起動ファイル(update_tverrec)からも、最新のものを取得して実行されるため、3.xの利用者にも表示されます。

		.PARAMETER CurrentVersion
			使用中のバージョンを指定します。

		.PARAMETER NewVersion
			更新後のバージョンを指定します。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param (
		[Parameter(Mandatory = $true)][AllowEmptyString()][String]$CurrentVersion,
		[Parameter(Mandatory = $true)][String]$NewVersion
	)
	Write-Warning ('⚠️ {0}から{1}への更新では、使い方が大きく変わります' -f $(if ($CurrentVersion) { $CurrentVersion } else { '以前のバージョン' }), $NewVersion)
	$notes = @(
		if ($IsWindows) {
			'専用のウィンドウで開くGUIは、なくなります。更新後は、win/TVerRec.cmdを実行すると、ブラウザーで操作するGUIが開きます'
			'専用のウィンドウの設定画面(win/Setting.cmd)も、なくなります。設定は、ブラウザーで操作するGUIで変更します'
		}
		'コマンドで使う起動ファイル(start_tverrec、a.download_bulkなど)を、cuiフォルダに移動します。ショートカット、タスクスケジューラ、cronなどに登録しているときは、更新後に、新しい場所に変えてください'
		'設定、キーワード、ダウンロードリスト、ダウンロード履歴は、そのまま引き継ぎます'
		'使わなくなった古いファイルは、更新の最後に、自動で削除します'
		'更新する前に、設定や履歴などの入ったconfフォルダとdbフォルダを、まるごとbackupフォルダに自動で保存します'
		'元のバージョンに自動で戻す機能はありません。TVerRec全体を戻せるようにしておきたいときは、更新する前に、TVerRecのフォルダをコピーしてください'
		'TVerRecを使用中のときは、更新する前に終了してください'
	)
	foreach ($note in $notes) { Write-Warning ('　・{0}' -f $note) }
	Write-Warning ('　詳しい内容: https://github.com/dongaba/TVerRec/blob/master/CHANGELOG.MD')
	Write-Warning ('　This is a major update. The Windows-only GUI window is removed and replaced by a GUI in your browser, and the command launchers move to the cui folder. Type yes to update.')
	if (!(Test-InputAvailable)) { return $false }
	try { return ([String](Read-Host -Prompt '更新するときは「yes」と入力して、Enterキーを押してください。それ以外は、更新せずに終了します (yes/no)')).Trim() -eq 'yes' }
	catch { return $false }
}

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# 環境設定
#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
try {
	if ($myInvocation.MyCommand.CommandType -eq 'ExternalScript') { $scriptRoot = Split-Path -Parent -Path (Split-Path -Parent -Path $myInvocation.MyCommand.Definition) }
	else { $scriptRoot = Convert-Path .. }
	Set-Location $scriptRoot
} catch { throw ('❌️ ディレクトリ設定に失敗しました') }
try {
	$script:confDir = Convert-Path (Join-Path $script:scriptRoot '../conf')
	. (Convert-Path (Join-Path $script:scriptRoot '../conf/system_setting.ps1'))
	if ( Test-Path (Join-Path $script:scriptRoot '../conf/user_setting.ps1') ) { . (Convert-Path (Join-Path $script:scriptRoot '../conf/user_setting.ps1')) }
} catch { Write-Warning ('⚠️ 設定ファイルの読み込みをせずに実行します') }

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# メイン処理
Write-Output ('')
Write-Output ('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━')
Write-Output ('                       TVerRecアップデート処理')
Write-Output ('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━')

$repo = 'dongaba/TVerRec'
$releases = ('https://api.github.com/repos/{0}/releases' -f $repo)

# 念のため過去のバージョンがあれば削除し、作業ディレクトリを作成
Write-Output ('')
Write-Output ('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━')
Write-Output ('作業ディレクトリを作成します')
$updateTemp = Join-Path $scriptRoot '../tverrec-update-temp'
if (Test-Path $updateTemp ) { Remove-Item -LiteralPath $updateTemp -Force -Recurse -ErrorAction SilentlyContinue }
try { New-Item -ItemType Directory -Path $updateTemp | Out-Null }
catch { throw ('❌️ 作業ディレクトリの作成に失敗しました') }

# TVerRecの最新バージョン取得
Write-Output ('')
Write-Output ('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━')
Write-Output ('TVerRecの最新版をダウンロードします')
if (!(Test-Path Variable:Script:updateChannel)) { $script:updateChannel = 'release' }
try {
	$zipURL = switch ($script:updateChannel) {
		'dev' { 'https://github.com/dongaba/TVerRec/archive/refs/heads/dev.zip' ; break }
		'beta' { 'https://github.com/dongaba/TVerRec/archive/refs/heads/beta.zip' ; break }
		'master' { 'https://github.com/dongaba/TVerRec/archive/refs/heads/master.zip' ; break }
		'prerelease' { (Invoke-RestMethod -Uri $releases -Method 'GET' -TimeoutSec $script:timeoutSec).where{ ($_.prerelease -eq $true) }[0].zipball_url ; break }
		default { (Invoke-RestMethod -Uri $releases -Method 'GET' -TimeoutSec $script:timeoutSec).where{ ($_.prerelease -eq $false) }[0].zipball_url }
	}
	Invoke-WebRequest -Uri $zipURL -OutFile (Join-Path $updateTemp 'TVerRecLatest.zip') -TimeoutSec $script:timeoutSec
} catch { throw ('❌️ ダウンロードに失敗しました');	exit 1 }

# 最新バージョンがダウンロードできていたら展開
Write-Output ('')
Write-Output ('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━')
Write-Output ('ダウンロードしたTVerRecを解凍します')
try {
	if (Test-Path (Join-Path $updateTemp 'TVerRecLatest.zip') -PathType Leaf) { Expand-Zip -Path (Join-Path $updateTemp 'TVerRecLatest.zip') -Destination $updateTemp }
	else { throw ('❌️ ダウンロードしたファイルが見つかりません') }
} catch { throw ('❌️ ダウンロードしたファイルの解凍に失敗しました') }

# 3.xから4.0.0以降への更新は、使い方が大きく変わるので、利用者が明示的に選んだときだけ進める
$versionPath = Join-Path $script:scriptRoot '../VERSION'
$newVersionPath = Join-Path (Get-ChildItem -LiteralPath $updateTemp -Directory).FullName 'VERSION'
if (((Get-MajorVersion -Path $versionPath) -lt 4) -and ((Get-MajorVersion -Path $newVersionPath) -ge 4)) {
	$currentVersion = if (Test-Path -LiteralPath $versionPath -PathType Leaf) { [IO.File]::ReadAllText($versionPath).Trim() } else { '' }
	Write-Output ('')
	Write-Output ('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━')
	if (!(Confirm-MajorUpdate -CurrentVersion $currentVersion -NewVersion ([IO.File]::ReadAllText($newVersionPath).Trim()))) {
		Remove-Item -LiteralPath $updateTemp -Force -Recurse -ErrorAction SilentlyContinue
		Write-Output ('')
		Write-Output ('💡 更新しませんでした。TVerRecは、今のバージョンのまま使えます。更新するときは、画面からupdate_tverrecを実行して「yes」と入力してください。')
		exit 0
	}
}

# ファイルを配置する前に、設定と履歴を保存する。保存できなければ、何も変えずに中止する
Write-Output ('')
Write-Output ('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━')
Write-Output ('設定と履歴をバックアップします')
try {
	$backupPath = New-SettingBackup -RootDir (Join-Path $script:scriptRoot '..') -Version $(if (Test-Path -LiteralPath $versionPath -PathType Leaf) { [IO.File]::ReadAllText($versionPath) } else { '' })
	if ($backupPath) { Write-Output ('　{0}' -f $backupPath) }
} catch {
	Remove-Item -LiteralPath $updateTemp -Force -Recurse -ErrorAction SilentlyContinue
	throw ('❌️ 設定と履歴のバックアップに失敗したため、更新を中止しました。空き容量と、TVerRecのフォルダに書き込めることを確認してください: {0}' -f $_.Exception.Message)
}

# ディレクトリは上書きできないので独自関数で以下のディレクトリをループ
Write-Output ('')
Write-Output ('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━')
Write-Output ('ダウンロードしたTVerRecを配置します')
try {
	$newTVerRecDir = (Get-ChildItem -LiteralPath $updateTemp -Directory ).fullname
	$script:moveErrors = @()
	# * VERSIONは、ほかのファイルをすべて配置できたときだけ、最後に配置する(古いファイルが残ったままVERSIONだけが新しくなると、次の起動時にアップデートが案内されなくなるため)
	Get-ChildItem -LiteralPath $newTVerRecDir -Force | Where-Object { $_.Name -ne 'VERSION' } | ForEach-Object { Move-File -Source $_.FullName -Destination ('{0}{1}' -f (Join-Path $scriptRoot '../'), $_.Name ) }
	if ($script:moveErrors.Count -eq 0) { Move-File -Source (Join-Path $newTVerRecDir 'VERSION') -Destination (Join-Path $scriptRoot '../VERSION') }
} catch { throw ('❌️ ダウンロードしたTVerRecの配置に失敗しました') }
if ($script:moveErrors.Count -gt 0) {
	# * 例外のメッセージは、改行が空白に置き換えられて表示されるため、配置できなかったファイルは、1つずつ先に表示する
	$script:moveErrors | ForEach-Object { Write-Warning ('⚠️ 配置できませんでした: {0}' -f $_) }
	throw ('❌️ ダウンロードしたTVerRecの配置に失敗しました。TVerRecを終了してから、もう一度アップデートしてください')
}

# 作業ディレクトリを削除
Write-Output ('')
Write-Output ('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━')
Write-Output ('アップデートの作業ディレクトリを削除します')
try { if (Test-Path $updateTemp ) { Remove-Item -LiteralPath $updateTemp -Force -Recurse } }
catch { throw ('❌️ 作業ディレクトリの削除に失敗しました') }

# 過去のバージョンで使用していたファイルを削除、または移行
Write-Output ('')
Write-Output ('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━')
Write-Output ('過去のバージョンで使用していたファイルを削除、または移行します')
# tver.lockをhistory.lockに移行(v2.6.5→v2.6.6)
Remove-IfExist -Path (Join-Path $script:scriptRoot '../db/tver.lock')

# tver.sample.csvをhistory.sample.csvに移行(v2.6.5→v2.6.6)
Remove-IfExist -Path (Join-Path $script:scriptRoot '../db/tver.sample.csv')

# tver.csvをhistory.csvに移行(v2.6.5→v2.6.6)
Rename-IfExist -Path (Join-Path $script:scriptRoot '../db/tver.csv') -NewName 'history.csv'

# *.batを*.cmdに移行(v2.6.9→v2.7.0)
Remove-IfExist -Path (Join-Path $script:scriptRoot '../win/*.bat')

# TVerRec-Logo-Low.pngを削除(v2.7.5→v2.7.6)
Remove-IfExist -Path (Join-Path $script:scriptRoot '../img/TVerRec-Logo-Low.png')

# ダウンロード用のps1をリネーム(v2.7.5→v2.7.6)
Remove-IfExist -Path (Join-Path $script:scriptRoot 'tverrec_bulk.ps1')
Remove-IfExist -Path (Join-Path $script:scriptRoot 'tverrec_list.ps1')
Remove-IfExist -Path (Join-Path $script:scriptRoot 'tverrec_single.ps1')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../win/a.download_video.cmd')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../win/y.tverrec_list.cmd')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../win/z.download_single_video.cmd')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../unix/a.download_video.sh')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../unix/y.tverrec_list.sh')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../unix/z.download_single_video.sh')

# ダウンロード用のps1をリネーム(v2.7.6→v2.7.7)
Remove-IfExist -Path (Join-Path $script:scriptRoot '../.wsb/setup/TVerRec')

# dev containerの廃止(v2.8.0→v2.8.1)
Remove-IfExist -Path (Join-Path $script:scriptRoot '../.devcontainer')

# youtube-dlの旧更新スクリプトの削除(v2.8.1→v2.8.2)
Remove-IfExist -Path (Join-Path $script:scriptRoot 'functions/update_yt-dlp.ps1')
Remove-IfExist -Path (Join-Path $script:scriptRoot 'functions/update_ytdl-patched.ps1')

# ディレクトリ体系変更(v2.9.7→v2.9.8)
Move-IfExist -Path (Join-Path $script:scriptRoot '../list/list.csv') -Destination (Join-Path $script:scriptRoot '../db/list.csv')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../.wsb')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../colab')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../docker')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../list')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../img')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../lib')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../conf/ignore.sample.conf')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../conf/keyword.sample.conf')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../db/history.sample.csv')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../db/history.lock')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../db/ignore.lock')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../db/list.lock')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../resources/Icon.b64')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../resources/Logo.b64')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../resources/TVerRecMain.xaml')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../resources/TVerRecSetting.xaml')

# リストファイルのレイアウト変更(v2.9.9→v3.0.0)
if (Test-Path (Join-Path $script:scriptRoot '../db/list.csv')) {
	$currentListFile = [PSCustomObject](Import-Csv (Join-Path $script:scriptRoot '../db/list.csv'))
	$propertyNames = @('episodePageURL', 'seriesPageURL', 'descriptionText')
	if ($currentListFile) {
		$currentProperties = @($currentListFile | Get-Member -MemberType NoteProperty).Name
		if ($propertyNames.Where({ $currentProperties -notContains $_ })) {
			foreach ($propertyName in $propertyNames) {
				if ($currentProperties -notContains $propertyName) { $currentListFile | Add-Member -MemberType NoteProperty -Name $propertyName -Value '' }
			}
			Set-Content -LiteralPath (Join-Path $script:scriptRoot '../db/list.csv') -Value 'episodeID,episodePageURL,episodeNo,episodeName,seriesID,seriesPageURL,seriesName,seasonID,seasonName,media,provider,broadcastDate,endTime,keyword,ignoreWord,descriptionText'
			$currentListFile | Export-Csv -LiteralPath (Join-Path $script:scriptRoot '../db/list.csv') -Encoding UTF8 -Append
		}
	} else { Copy-Item -Path (Join-Path $script:scriptRoot '../resources/sample/list.sample.csv') -Destination (Join-Path $script:scriptRoot '../db/list.csv') }
}

# ThunderClientの廃止(v2.9.9→v3.0.0)
Remove-IfExist -Path (Join-Path $script:scriptRoot '../.vscode/thunder-tests')

# 変数名のTypo修正(v3.2.8→v3.2.9)
(Get-Content (Convert-Path (Join-Path $script:scriptRoot '../conf/system_setting.ps1')) -Encoding UTF8) |
	ForEach-Object { $_ -replace 'addBrodcastDate', 'addBroadcastDate' } |
	Out-File (Convert-Path (Join-Path $script:scriptRoot '../conf/system_setting.ps1')) -Encoding UTF8
if ( Test-Path (Join-Path $script:scriptRoot '../conf/user_setting.ps1') ) {
	(Get-Content (Convert-Path (Join-Path $script:scriptRoot '../conf/user_setting.ps1')) -Encoding UTF8) |
		ForEach-Object { $_ -replace 'addBrodcastDate', 'addBroadcastDate' } |
		Out-File (Convert-Path (Join-Path $script:scriptRoot '../conf/user_setting.ps1')) -Encoding UTF8

	(Get-Content (Convert-Path (Join-Path $script:scriptRoot '../conf/system_setting.ps1')) -Encoding UTF8) |
		ForEach-Object { $_ -replace 'addBrodcastDate', 'addBroadcastDate' } |
		Out-File (Convert-Path (Join-Path $script:scriptRoot '../conf/system_setting.ps1')) -Encoding UTF8
	if (Test-Path (Join-Path $script:scriptRoot '../conf/user_setting.ps1')) {
		(Get-Content (Convert-Path (Join-Path $script:scriptRoot '../conf/user_setting.ps1')) -Encoding UTF8) |
			ForEach-Object { $_ -replace 'addBrodcastDate', 'addBroadcastDate' } |
			Out-File (Convert-Path (Join-Path $script:scriptRoot '../conf/user_setting.ps1')) -Encoding UTF8
	}
}

# 実行ファイル名変更(v3.3.5→v3.3.6)
Remove-IfExist -Path (Join-Path $script:scriptRoot '../bin/youtube-dl.exe')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../bin/youtube-dl')

# 使われていないスクリプトの廃止(v3.4.9→v4.0.0)
Remove-IfExist -Path (Join-Path $script:scriptRoot '../src/generate_list_child.ps1')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../src/functions/initialize_child.ps1')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../test/functions/initialize_child.Tests.ps1')

# テストのファイル名の変更と、使わなくなったワークフロー・ツールの廃止(v3.4.9→v4.0.0)
Remove-IfExist -Path (Join-Path $script:scriptRoot '../.github/workflows/push-to-dh-beta.yml')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../.github/workflows/push-to-dh-dev.yml')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../test/functions/common_functions.Test.ps1')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../test/functions/initialize.Test.ps1')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../test/functions/tver_functions.Test.ps1')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../test/functions/tverrec_functions.Test.ps1')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../test/tools/check_tags.ps1')
$testToolsDir = Join-Path $script:scriptRoot '../test/tools'
if ((Test-Path -LiteralPath $testToolsDir) -and !(Get-ChildItem -LiteralPath $testToolsDir -Force)) { Remove-IfExist -Path $testToolsDir }

# beta・dev用のDockerfileを、1つのDockerfileに統合(v3.4.9→v4.0.0)
Remove-IfExist -Path (Join-Path $script:scriptRoot '../resources/docker/beta/Dockerfile')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../resources/docker/dev/Dockerfile')
foreach ($name in 'beta', 'dev') {
	$dockerDir = Join-Path $script:scriptRoot ('../resources/docker/{0}' -f $name)
	if ((Test-Path -LiteralPath $dockerDir) -and !(Get-ChildItem -LiteralPath $dockerDir -Force)) { Remove-IfExist -Path $dockerDir }
}

# デバッグ用コンソールの起動ファイルの廃止(v3.4.9→v4.0.0)
Remove-IfExist -Path (Join-Path $script:scriptRoot '../win/debug_console.cmd')
Remove-IfExist -Path (Join-Path $script:scriptRoot '../unix/debug_console.sh')

# 英語のREADMEを、README.mdに統合(v4.0.1→v4.0.2)
Remove-IfExist -Path (Join-Path $script:scriptRoot '../README.en.md')

# コマンドで使う起動ファイルを、cuiフォルダに移動(v3.4.9→v4.0.0)
# * 新しい場所にファイルがあるときだけ削除する(移動する前の版を配置したときに、起動ファイルがなくならないようにするため)
$movedLaunchers = @(
	$launchers = @(
		foreach ($name in 'start_tverrec', 'stop_tverrec', 'a.download_bulk', 'b.delete_trash', 'c.validate_video', 'd.move_video', 'x.generate_list', 'y.download_list', 'z.download_single') {
			@{ dir = 'win' ; old = ('{0}.cmd' -f $name) ; new = ('cui/{0}.cmd' -f $name) }
			@{ dir = 'unix' ; old = ('{0}.sh' -f $name) ; new = ('cui/{0}.sh' -f $name) }
		}
	)
	foreach ($launcher in $launchers) {
		$oldLauncher = '{0}/{1}' -f $launcher.dir, $launcher.old
		$newLauncher = '{0}/{1}' -f $launcher.dir, $launcher.new
		if ((Test-Path -LiteralPath (Join-Path $script:scriptRoot ('../{0}' -f $oldLauncher))) -and (Test-Path -LiteralPath (Join-Path $script:scriptRoot ('../{0}' -f $newLauncher)))) {
			Remove-Item -LiteralPath (Join-Path $script:scriptRoot ('../{0}' -f $oldLauncher)) -Force
			# 案内には、いま使っているOSのものだけを表示する
			if (($launcher.dir -eq 'win') -eq $IsWindows) { '{0} → {1}' -f $oldLauncher, $newLauncher }
		}
	}
	if ($IsWindows -and (Test-Path -LiteralPath (Join-Path $script:scriptRoot '../src/gui/gui_web.ps1')) -and (Test-Path -LiteralPath (Join-Path $script:scriptRoot '../win/Setting.cmd'))) { 'win/Setting.cmd → win/TVerRec.cmd' }
)

# Windowsの専用のウィンドウのGUIの廃止(v3.4.9→v4.0.0)
# * ブラウザー版GUIがあるときだけ削除する(廃止する前の版を配置したときに、GUIがなくならないようにするため)
if (Test-Path -LiteralPath (Join-Path $script:scriptRoot '../src/gui/gui_web.ps1')) {
	Remove-IfExist -Path (Join-Path $script:scriptRoot '../win/Setting.cmd')
	Remove-IfExist -Path (Join-Path $script:scriptRoot '../win/Setting_Legacy.cmd')
	Remove-IfExist -Path (Join-Path $script:scriptRoot '../win/TVerRec_Legacy.cmd')
	Remove-IfExist -Path (Join-Path $script:scriptRoot '../src/gui/gui_main.ps1')
	Remove-IfExist -Path (Join-Path $script:scriptRoot '../src/gui/gui_setting.ps1')
	Remove-IfExist -Path (Join-Path $script:scriptRoot '../src/gui/gui_label_functions.ps1')
	Remove-IfExist -Path (Join-Path $script:scriptRoot '../src/gui/gui_wpf_functions.ps1')
	Remove-IfExist -Path (Join-Path $script:scriptRoot '../resources/b64')
	Remove-IfExist -Path (Join-Path $script:scriptRoot '../resources/xaml')
	Remove-IfExist -Path (Join-Path $script:scriptRoot '../test/functions/gui_label_functions.Tests.ps1')
	Remove-IfExist -Path (Join-Path $script:scriptRoot '../test/functions/gui_main.Tests.ps1')
	Remove-IfExist -Path (Join-Path $script:scriptRoot '../test/functions/gui_setting.Tests.ps1')
}

# 廃止したGUIだけで使っていた設定の行と、なくなったフォルダを読む設定の行を、削除する(v2.9.7→v2.9.8、v3.4.9→v4.0.0)
# * system_setting.ps1をコピーして作ったuser_setting.ps1には、上で削除したフォルダを読む行が残り、起動できなくなるため
# * 配置した版に関数がない場合(v4.0.0)にも直せるよう、setting_migration_functions.ps1のConvertTo-CurrentUserSettingと同じ置き換えを、ここに書く
$userSettingPath = Join-Path $script:scriptRoot '../conf/user_setting.ps1'
if ((Test-Path -LiteralPath $userSettingPath) -and !(Test-Path -LiteralPath (Join-Path $script:scriptRoot '../resources/b64'))) {
	try {
		$userSettingPath = Convert-Path -LiteralPath $userSettingPath
		$currentSetting = [IO.File]::ReadAllText($userSettingPath)
		$newSetting = $currentSetting -replace '(?m)^[ \t]*\$script:(?:(?:b64Dir|xamlDir|iconBase64|logoBase64|wpfDir)[ \t]*=|(?:libDir|imgDir|listDir)[ \t]*=[ \t]*Convert-Path \(Join-Path \$scriptRoot ''\.\./(?:lib|img|list)''\)).*\n?', ''
		if ($newSetting -cne $currentSetting) {
			[IO.File]::WriteAllText($userSettingPath, $newSetting, [Text.UTF8Encoding]::new($false))
			Write-Output ('user_setting.ps1に残っていた、廃止した設定の行を、削除しました')
		}
	} catch { Write-Warning ('⚠️ user_setting.ps1に残っている、廃止した設定の行を、削除できませんでした') }
}

# ループ処理の間隔を、秒で書く$script:loopCycleから、分で書く$script:loopIntervalMinに変更(v3.4.9→v4.0.0)
# * 分で書く設定がある版を配置したときだけ書き換える(変更する前の版では、分の設定が使われず、間隔が既定値に戻ってしまうため)
$userSettingPath = Join-Path $script:scriptRoot '../conf/user_setting.ps1'
$migrationFile = Join-Path $script:scriptRoot '../src/functions/setting_migration_functions.ps1'
if ((Test-Path -LiteralPath $userSettingPath) -and (Test-Path -LiteralPath $migrationFile) -and (Select-String -LiteralPath (Join-Path $script:scriptRoot '../conf/system_setting.ps1') -Pattern '^\$script:loopIntervalMin\s*=' -Quiet)) {
	try {
		. $migrationFile
		$userSettingPath = Convert-Path -LiteralPath $userSettingPath
		$currentSetting = [IO.File]::ReadAllText($userSettingPath)
		$newSetting = ConvertTo-LoopIntervalSetting -Text $currentSetting
		if ($newSetting -cne $currentSetting) {
			[IO.File]::WriteAllText($userSettingPath, $newSetting, [Text.UTF8Encoding]::new($false))
			Write-Output ('ループ処理の間隔の設定を、秒($script:loopCycle)から分($script:loopIntervalMin)に書き換えました')
		}
	} catch { Write-Warning ('⚠️ ループ処理の間隔の設定を書き換えられませんでした。以前の設定(秒)のまま動作します') }
}

# 実行権限の付与
if (!$IsWindows) {
	Write-Output ('')
	Write-Output ('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━')
	Write-Output ('実行権限を付与します')
	# * パスに空白を含むと、外部コマンドに渡した「*」は展開されないため、ファイルを1つずつ渡す
	$launchers = @(Get-ChildItem -LiteralPath (Join-Path $script:scriptRoot '../unix') -File -Recurse).Where({ $_.Extension -in '.sh', '.command' })
	foreach ($file in $launchers) { & chmod a+x $file.FullName }
}

# 履歴ファイルのレイアウト変更(v3.4.8→v3.4.9)
$histFilePath = Join-Path $script:scriptRoot '../db/history.csv'
if (Test-Path -LiteralPath $histFilePath -PathType Leaf) {
	try {
		$histFilePath = Convert-Path -LiteralPath $histFilePath
		$histHeader = Get-Content -LiteralPath $histFilePath -Encoding UTF8 -TotalCount 1
		if ($histHeader -and ($histHeader -notmatch '(^|,)"?subtitle"?(,|$)')) {
			$histTempPath = '{0}.{1}.tmp' -f $histFilePath, [Guid]::NewGuid().ToString('N')
			$currentHistFile = @(Import-Csv -LiteralPath $histFilePath -Encoding UTF8)
			if ($currentHistFile.Count -gt 0) {
				$currentHistFile | Select-Object -Property *, @{ Name = 'subtitle' ; Expression = { '' } } | Export-Csv -LiteralPath $histTempPath -Encoding UTF8
			} else {
				[IO.File]::WriteAllText($histTempPath, ('{0},"subtitle"{1}' -f $histHeader, [Environment]::NewLine), [Text.UTF8Encoding]::new($false))
			}
			[IO.File]::Replace($histTempPath, $histFilePath, ('{0}.bak' -f $histFilePath))
			Write-Output ('履歴ファイルに字幕の有無を記録する列(subtitle)を追加しました')
		}
	} catch { Write-Warning ('⚠️ 履歴ファイルのレイアウト変更に失敗しました。次回起動時に再度試行します') }
}

# アップデータ自体の更新のためのファイル作成
New-Item (Join-Path $script:scriptRoot '../log/updater_update.txt') -Type file -Force | Out-Null
'このファイルはアップデータ自身のアップデートを完了させるために必要です。' | Out-File -FilePath (Join-Path $script:scriptRoot '../log/updater_update.txt')

# 起動ファイルの場所が変わったことの案内(ほかの表示に埋もれないように、最後に表示する)
if ($movedLaunchers.Count -gt 0) {
	Write-Output ('')
	Write-Warning ('⚠️ 次の起動ファイルの場所か名前が変わりました。ショートカット、タスクスケジューラ、cronなどに登録しているときは、新しいものに変えてください')
	$movedLaunchers | ForEach-Object { Write-Output ('　　{0}' -f $_) }
}

Write-Output ('')
Write-Output ('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━')
Write-Output ('')
Write-Output ('💡 TVerRecのアップデートを終了しました。TVerRecを再実行してください。')
Write-Output ('')
Write-Output ('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━')

Remove-Variable -Name repo, releases, updateTemp, zipURL, newTVerRecDir, versionPath, newVersionPath, currentVersion, moveErrors, testToolsDir, dockerDir, movedLaunchers, name, launcher, oldLauncher, newLauncher, userSettingPath, migrationFile, currentSetting, newSetting, currentListFile, propertyNames, currentProperties, propertyName -ErrorAction SilentlyContinue

exit 0
