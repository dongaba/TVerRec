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

rem Zone Identifierの削除
pwsh -Command "Get-ChildItem ..\ -Recurse | Unblock-File"

rem 次の行の前は、602バイトにする
if not defined tverrecWebGui exit
rem ↑ v3.4.x以前のTVerRec.cmd(今のTVerRec_Legacy.cmdと同じ内容)で開いたGUIを、TVerRecの更新後に閉じると、
rem    cmd.exeは、新しいTVerRec.cmdの同じ位置(先頭から602バイトの後)から続きを実行する。
rem    そのときにブラウザー版を起動しないように、ここで終了させる。上の行より前を変えるときは、合計のバイト数を変えないこと
rem ウィンドウの名前(title)は、「TVerRec」だけにしない
rem    (start_tverrec.cmdが、その名前のウィンドウを探して、止めるときに使うPIDを記録するため)

rem 引数は、そのままGUIに渡す(例: -Port 8800 -NoBrowser)
pwsh -NoProfile -ExecutionPolicy Unrestricted -File "..\src\gui\gui_web.ps1" %*

rem エラーで終了したときは、内容を読めるように、ウィンドウを閉じずに待つ
if %ERRORLEVEL% neq 0 pause

exit

:INSTALL
	where /Q winget
	if %ERRORLEVEL% neq 0 (goto :NOWINGET)
	echo.
	echo PowerShell Coreをインストールします。インストールしたくない場合はこのままウィンドウを閉じてください。
	echo.
	pause
	winget install --id Microsoft.Powershell --source winget
	rem このウィンドウには、インストールで増えたPATHが反映されないので、インストール先(MSI版とMSIX版)を足してから探す
	set "PATH=%PATH%;%ProgramFiles%\PowerShell\7;%LOCALAPPDATA%\Microsoft\WindowsApps"
	where /Q pwsh
	if %ERRORLEVEL% neq 0 (goto :RESTART)
	pwsh -Command "Get-ChildItem ..\ -Recurse | Unblock-File"
	pwsh -NoProfile -ExecutionPolicy Unrestricted -File "..\src\gui\gui_web.ps1" %*
	if %ERRORLEVEL% neq 0 pause
	exit

:RESTART
	echo PowerShell Coreが見つかりませんでした。インストールが終わっていれば、TVerRecを再実行してください。
	echo.
	pause
	exit

:NOWINGET
	echo.
	echo PowerShell Coreを自動インストールするにはアプリインストーラーをインストールする必要があります。
	echo.
	echo https://apps.microsoft.com/detail/9NBLGGH4NNS1 に移動してアプリインストーラーをインストールしてください。
	echo.
	pause
	exit
