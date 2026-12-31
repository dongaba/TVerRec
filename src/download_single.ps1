###################################################################################
#
#		個別ダウンロード処理スクリプト
#
###################################################################################
<#
	.SYNOPSIS
		TVerRecで個別の番組URLをダウンロードするスクリプト

	.DESCRIPTION
		指定されたURLの番組を個別にダウンロードします。
		以下の機能を提供します：
		1. TVer番組の個別ダウンロード
		2. 複数URLの一括ダウンロード
		3. GUI/CUIでのURL入力
		4. TVer以外のサイトからのダウンロード対応

	.PARAMETER guiMode
		オプションのパラメータ。GUIモードで実行するかどうかを指定します。
		- 指定なし: CUIモードで実行（コンソールでURL入力）
		- 'gui': GUIモードで実行（ダイアログでURL入力）
		- 'web': ブラウザー版GUIから実行（ブラウザーの画面でURL入力。URLの受け渡しに使う入れ物を、2つ目の引数で受け取ります）
		- 番組のURL(複数可): 入力を待たずに、指定した番組をダウンロードして終了

	.NOTES
		前提条件:
		- Windows、Linux、またはmacOS環境で実行する必要があります
		- PowerShell 7.0以上を推奨します
		- TVerRecの設定ファイルが正しく設定されている必要があります
		- GUIモードの場合、Windows Formsが利用可能である必要があります（Windowsのみ）
		- 十分なディスク容量が必要です
		- インターネット接続が必要です
		- TVerのアカウントが必要な場合があります

		処理の流れ:
		1. 初期設定
		1.1 環境チェック
		1.2 トークンの取得
		1.3 GUI/CUIモードの判定
		2. URL入力処理
		2.1 GUIモード: ダイアログでの入力
		2.2 CUIモード: コンソールでの入力
		3. ダウンロード処理
		3.1 URLの種類判定（TVer/その他）
		3.2 並列ダウンロードの制御
		3.3 個別番組のダウンロード
		4. 後処理
		4.1 ダウンロード完了の待機
		4.2 一時ファイルの削除

		対応URL:
		- TVer: https://tver.jp/で始まるURL
		- その他: youtube-dlでサポートされているサイトのURL

	.EXAMPLE
		# 通常モードで実行（CUI）
		.\download_single.ps1

		# GUIモードで実行
		.\download_single.ps1 gui

		# 番組のURLを指定して実行
		.\download_single.ps1 'https://tver.jp/episodes/epXXXXXXXX' 'https://tver.jp/episodes/epYYYYYYYY'

	.OUTPUTS
		System.Void
		このスクリプトは以下の出力を行います：
		- コンソールへの進捗状況の表示
		- GUIモードの場合、URL入力ダイアログの表示
		- エラー発生時のエラーメッセージ
		- 処理完了時のサマリー情報
		- ダウンロードした動画ファイル
#>

Set-StrictMode -Version Latest
# 1つ目の引数がguiかwebなら、GUIからの起動。それ以外の引数は、ダウンロードする番組のURL
$script:guiMode = if ($args -and ([String]$args[0] -in 'gui', 'web')) { [String]$args[0] } else { '' }
$script:argumentUrls = @(if (!$script:guiMode) { @($args).Where({ ![String]::IsNullOrWhiteSpace([String]$_) }) })

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# 関数定義
#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#----------------------------------------------------------------------
# ダウンロードの完了の通知
#----------------------------------------------------------------------
function Show-SingleDownloadToast {
	<#
		.SYNOPSIS
			始めたダウンロードがすべて終わったことを、トースト通知で知らせます。

		.DESCRIPTION
			前回の通知のあとにダウンロードを始めていなければ($script:isDownloadStartedが$falseなら)、何もしません。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param ()
	if (!$script:isDownloadStarted) { return }
	$script:isDownloadStarted = $false
	Show-GeneralToast -Text1 $script:msg.SingleDownloadToastTitle -Text2 $script:msg.SingleDownloadToastText
}

#----------------------------------------------------------------------
# ブラウザー版GUIでのURL入力
#----------------------------------------------------------------------
function Read-WebGuiUrlInput {
	<#
		.SYNOPSIS
			ブラウザー版GUI(gui_web.ps1)の画面で入力されたURLを受け取ります。

		.DESCRIPTION
			入力待ちであることをGUIに知らせ、画面で入力されるまで待ちます。
			GUIとは、同じプロセスの中で共有する入れ物(入力待ちの目印と、入力を受け取る待ち行列)でやり取りします。
			複数のURLは、改行または空白で区切って入力できます。

		.PARAMETER Bridge
			GUIと共有する入れ物。Pending(入力待ちなら$true)と、Queue(入力された文字列を受け取るConcurrentQueue)を持ちます。

		.OUTPUTS
			[String[]]
			入力されたURLの配列。何も入力されずに終了が選ばれた場合は、空の配列。

		.EXAMPLE
			$videoPageList = Read-WebGuiUrlInput -Bridge $script:webGuiBridge

		.NOTES
			強制停止を受け付けられるよう、短い間隔で確認しながら待ちます。
			待っている間に、先に始めたダウンロードがすべて終われば、トースト通知で知らせます(終わったかどうかは、5秒ごとに確かめます)。
	#>
	[OutputType([String[]])]
	Param ([Parameter(Mandatory = $true)]$Bridge)
	$text = ''
	# 画面から、URLを付けて始められたときは、入力欄を出さずに、そのURLを使う
	if ($Bridge.Queue.TryDequeue([Ref]$text)) { return @(([String]$text -split '\s+').Where({ $_ -ne '' })) }
	$Bridge.Pending = $true
	$waitCount = 0
	while (!$Bridge.Queue.TryDequeue([Ref]$text)) {
		Start-Sleep -Milliseconds 200
		$waitCount++
		if ((($waitCount % 25) -eq 0) -and $script:isDownloadStarted -and ((Get-YtdlProcessCount) -eq 0)) { Show-SingleDownloadToast }
	}
	$Bridge.Pending = $false
	return @(([String]$text -split '\s+').Where({ $_ -ne '' }))
}

#----------------------------------------------------------------------
# URL入力ダイアログの表示
#----------------------------------------------------------------------
function Show-UrlInputDialog {
	<#
		.SYNOPSIS
			TVerの番組URLを入力するダイアログを表示します。

		.DESCRIPTION
			URLを入力するテキストボックスとOKボタンを持つダイアログを表示します。
			複数のURLは、改行または空白で区切って入力できます。OKボタンで入力内容をURLの配列として返します。

		.OUTPUTS
			[String[]]
			入力されたURLの配列。OKボタンを押さずに閉じた場合は、呼び出し元で初期化された値(通常は空の配列)になります。

		.EXAMPLE
			$videoPageList = Show-UrlInputDialog

		.NOTES
			Windows.Forms(GUI)を使用します。Escキーでダイアログを閉じられます。
			ダイアログの表示中にエラーが発生した場合は、エラーを出力して例外を再スローします。
	#>
	try {
		# アセンブリの読み込み
		Add-Type -AssemblyName System.Windows.Forms | Out-Null
		Add-Type -AssemblyName System.Drawing | Out-Null

		# フォームの作成
		$inputForm = New-Object System.Windows.Forms.Form -Property @{
			Text            = $script:msg.SingleDownloadFormTitle
			Size            = New-Object System.Drawing.Size(520, 300)
			StartPosition   = 'CenterScreen'
			MaximizeBox     = $False
			MinimizeBox     = $False
			FormBorderStyle = 'Fixed3D'
			KeyPreview      = $True
			TopLevel        = $true
			ShowIcon        = $False
		}
		$inputForm.Add_KeyDown({ if ($_.KeyCode -eq 'Escape') { $inputForm.Close() } })
		$inputForm.Add_Shown({ $inputForm.Activate() })

		# ボタンの作成
		$okButton = New-Object System.Windows.Forms.Button -Property @{
			Location = New-Object System.Drawing.Size(415, 10)
			Size     = New-Object System.Drawing.Size(75, 20)
			Text     = $script:msg.SingleDownloadGUIOkButton
		}
		$okButton.Add_Click({ $script:videoPageList = @($inputTextBox.Text.Split("`r`n").Split()) ; $inputForm.Close() })
		$inputForm.Controls.Add($okButton)

		# テキストラベルの作成
		$inputTextLabel = New-Object System.Windows.Forms.Label -Property @{
			Location = New-Object System.Drawing.Size(10, 10)
			Size     = New-Object System.Drawing.Size(480, 20)
			Text     = $script:msg.SingleDownloadGUIMessage
		}
		$inputForm.Controls.Add($inputTextLabel)

		# テキストボックスの作成
		$inputTextBox = New-Object System.Windows.Forms.TextBox -Property @{
			Location   = New-Object System.Drawing.Size(10, 40)
			Size       = New-Object System.Drawing.Size(480, 200)
			Multiline  = $true
			ScrollBars = [System.Windows.Forms.ScrollBars]::Vertical
		}
		$inputForm.Controls.Add($inputTextBox)

		# ダイアログの表示
		$inputForm.ShowDialog() | Out-Null

		return $script:videoPageList
	} catch {
		Write-Error "URL入力ダイアログの表示中にエラーが発生しました: $($_.Exception.Message)"
		Write-Error "Stack trace: $($_.ScriptStackTrace)"
		throw
	}
}

#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# 環境設定
#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
try {
	if ($myInvocation.MyCommand.CommandType -ne 'ExternalScript') { $script:scriptRoot = Convert-Path . }
	else { $script:scriptRoot = Split-Path -Parent -Path $myInvocation.MyCommand.Definition }
	Set-Location $script:scriptRoot
} catch { throw '❌️ カレントディレクトリの設定に失敗しました。Failed to set current directory.' }
. (Convert-Path (Join-Path $script:scriptRoot '../src/functions/initialize.ps1'))

# ブラウザー版GUIとURLの入力を受け渡すための入れ物(ブラウザー版GUIから起動されたときだけ、2つ目の引数で渡される)
$script:webGuiBridge = if ($script:guiMode -and ($args.Count -ge 2)) { $args[1] } else { $null }
# ダウンロードを始めて、終わったことをまだ知らせていないかどうか
$script:isDownloadStarted = $false

# ジョブ管理の初期化
Register-JobCleanup


#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# メイン処理
#━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
try {
	# 必須ファイルのチェックとトークンの取得
	Invoke-RequiredFileCheck
	Write-Output ($script:msg.ProcessStartedAt -f (Get-TimeStamp))
	Suspend-Process
	Get-Token

	# キーワードの設定
	$keyword = $script:msg.KeywordForSingleDownload

	# GUIモードの判定
	if (!$script:guiMode) { $script:guiMode = $false }

	# ジョブ管理の初期化
	Register-JobCleanup

	# 先に保存するよう頼まれた番組があれば、URLの入力を待たずにダウンロードする
	$saveQueue = Get-Variable -Name guiSaveQueue -Scope Global -ValueOnly -ErrorAction SilentlyContinue
	if (($null -ne $saveQueue) -and !$saveQueue.IsEmpty) { $script:isDownloadStarted = $true }
	Invoke-SaveRequest

	#----------------------------------------------------------------------
	# 無限ループ
	while ($true) {
		# 初期化
		$videoLink = ''
		$script:videoPageList = @()

		# ディレクトリの存在確認
		if (!(Test-Path $script:downloadBaseDir -PathType Container)) { throw $script:msg.DownloadDirNotAccessible }

		# youtube-dlプロセスの制御
		Wait-YtdlProcess $script:parallelDownloadFileNum
		Suspend-Process

		# URL入力処理
		if ($script:argumentUrls.Count -ne 0) {
			# 引数で指定されたURL(1回だけ処理して、入力を待たずに終了する)
			$script:videoPageList = $script:argumentUrls
		} elseif (!$script:guiMode) {
			# CUIモードでの入力
			$script:videoPageList = @((Read-Host $script:msg.SingleDownloadCUIMessage).Trim().Split())
		} elseif ($script:guiMode -eq 'web') {
			# ブラウザー版GUIでの入力
			$script:videoPageList = Read-WebGuiUrlInput -Bridge $script:webGuiBridge
		} else {
			# GUIモードでの入力
			$script:videoPageList = Show-UrlInputDialog
		}

		# 入力の検証
		$script:videoPageList = $script:videoPageList.Where({ $_ -ne '' })
		if (!$script:videoPageList) { break }

		# ダウンロード処理
		foreach ($videoLink in $script:videoPageList) {
			# プロセス制御
			Wait-YtdlProcess $script:parallelDownloadFileNum
			Suspend-Process

			# URLの種類に応じた処理
			switch -Regex ($videoLink) {
				'^https?://(?:www\.)?tver\.jp/' {
					# TVer番組のダウンロード
					Write-Output ('')
					Write-Output ($script:msg.MediumBoldBorder)
					Write-Output ('{0}: {1}' -f $script:msg.SingleDownloadTVerURL, $videoLink)
					# * 共有URLに付与される「?p=0」「?play=feature」などのクエリ文字列を除いてエピソードIDを抽出 (#301)
					$episodeID = Get-EpisodeIDFromURL -Url $videoLink
					if ($episodeID) { Invoke-VideoDownload -Keyword $keyword -EpisodeID $episodeID -Force $script:forceSingleDownload ; $script:isDownloadStarted = $true }
					else { Write-Warning ('{0}: {1}' -f $script:msg.SingleDownloadNotURL, $videoLink) }
					break
				}
				'^.*://' {
					# その他のサイトのダウンロード
					Write-Output ('')
					Write-Output ($script:msg.MediumBoldBorder)
					Write-Output ('{0}: {1}' -f $script:msg.SingleDownloadNonTVerURL, $videoLink)
					Invoke-NonTverYtdl $videoLink
					$script:isDownloadStarted = $true
					Start-Sleep -Seconds 1
					break
				}
				default {
					Write-Warning ('{0}: {1}' -f $script:msg.SingleDownloadNotURL, $videoLink)
				}
			}
		}
		if ($script:argumentUrls.Count -ne 0) { break }
	}

	# ダウンロード完了待機
	Write-Output ('')
	Write-Output ($script:msg.WaitingDownloadCompletion)
	Wait-DownloadCompletion

	# リネーム失敗ファイルの削除
	Write-Output ('')
	Remove-UnRenamedTempFile

	# 終わったことを、トースト通知で知らせる
	Show-SingleDownloadToast

} catch {
	# 直し方つきのエラーは、throwで表示されるメッセージだけで対処できるため、スタックトレースを表示しない
	if (!(Test-GuidedError $_)) {
		Write-Error "Error occurred: $($_.Exception.Message)"
		Write-Error "Stack trace: $($_.ScriptStackTrace)"
	}
	throw
} finally {
	# 変数のクリーンアップ
	Remove-Variable -Name args, keyword, videoPageURL, episodeID -ErrorAction SilentlyContinue
	Invoke-GarbageCollection

	# 完了メッセージ
	Write-Output ('')
	Write-Output ($script:msg.LongBoldBorder)
	Write-Output ($script:msg.SingleDownloadCompleted)
	Write-Output ($script:msg.ProcessEndedAt -f (Get-TimeStamp))
	Write-Output ($script:msg.LongBoldBorder)
}
