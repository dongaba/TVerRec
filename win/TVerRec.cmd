@echo off
rem ###################################################################################
rem #  TVerRec : TVerダウンローダ
rem #
rem #		TVerRec GUI
rem #
rem ###################################################################################

rem 文字コードをUTF8に
chcp 65001 > nul

setlocal enabledelayedexpansion
cd /d %~dp0

title TVerRec GUI
set tverrecWebGui=1

where /Q pwsh
if %ERRORLEVEL% neq 0 (goto :INSTALL)

rem Remove Zone Identifier -
pwsh -Command "Get-ChildItem ..\ -Recurse | Unblock-File"

rem Next line must start at byte 602 (*1) ----
if not defined tverrecWebGui exit

rem Pass the arguments to the GUI (e.g. -Port 8800 -NoBrowser)
pwsh -NoProfile -ExecutionPolicy Unrestricted -File "..\src\gui\gui_web.ps1" %*

rem Keep the window open to show the error
if %ERRORLEVEL% neq 0 pause

exit

:INSTALL
	where /Q winget
	if %ERRORLEVEL% neq 0 (goto :NOWINGET)
	echo.
	echo PowerShell Coreをインストールします。インストールしたくない場合はこのままウィンドウを閉じてください。
	echo TVerRec requires PowerShell. It will be installed with winget. To cancel, close this window.
	echo.
	pause
	winget install --id Microsoft.Powershell --source winget
	rem This window does not have the updated PATH, so add the install folders (MSI and MSIX)
	set "PATH=%PATH%;%ProgramFiles%\PowerShell\7;%LOCALAPPDATA%\Microsoft\WindowsApps"
	where /Q pwsh
	if %ERRORLEVEL% neq 0 (goto :RESTART)
	pwsh -Command "Get-ChildItem ..\ -Recurse | Unblock-File"
	pwsh -NoProfile -ExecutionPolicy Unrestricted -File "..\src\gui\gui_web.ps1" %*
	if %ERRORLEVEL% neq 0 pause
	exit

:RESTART
	echo PowerShell Coreが見つかりませんでした。インストールが終わっていれば、TVerRecを再実行してください。
	echo PowerShell was not found. If the installation has finished, start TVerRec again.
	echo.
	pause
	exit

:NOWINGET
	echo.
	echo PowerShell Coreを自動インストールするにはアプリインストーラーをインストールする必要があります。
	echo App Installer is required to install PowerShell automatically.
	echo.
	echo https://apps.microsoft.com/detail/9NBLGGH4NNS1 に移動してアプリインストーラーをインストールしてください。
	echo Open the URL above and install App Installer, then start TVerRec again.
	echo.
	pause
	exit

rem ###################################################################################
rem 補足(ここより後ろは実行されない)
rem ・文字コードをUTF8にした後の、実行される範囲のコメントは、日本語で書かない。
rem   cmd.exeが読む位置を間違えて、コメントの途中からコマンドとして実行することがある(Windowsの実機で発生)
rem ・(*1) v3.4.x以前のTVerRec.cmd(今のTVerRec_Legacy.cmdと同じ内容)で開いたGUIを、TVerRecの更新後に閉じると、
rem   cmd.exeは、新しいTVerRec.cmdの同じ位置(先頭から602バイトの後)から続きを実行する。
rem   そのときにブラウザー版を起動しないように、そこで終了させる。その行より前を変えるときは、合計のバイト数を変えないこと
rem ・ウィンドウの名前(title)は、「TVerRec」だけにしない
rem   (start_tverrec.cmdが、その名前のウィンドウを探して、止めるときに使うPIDを記録するため)
