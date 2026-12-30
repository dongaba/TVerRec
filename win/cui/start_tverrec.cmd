@echo off
rem ########################################################################
rem TVerRec : start the endless bulk download (*1)

chcp 65001 > nul
setlocal enabledelayedexpansion
cd /d %~dp0..
title TVerRec

where /Q pwsh
if %ERRORLEVEL% neq 0 (goto :INSTALL)

for /f %%i in ('hostname') do set HostName=%%i
set PIDFile=..\log\pid-%HostName%.txt

rem Do not start twice (*2)
for /f %%i in ('pwsh -NoProfile -ExecutionPolicy Bypass -File "..\src\find_loop_process.ps1" "%PIDFile%" "%CD%\cui\start_tverrec.cmd" -ExcludeOtherFolder') do echo Already running (PID %%i). Run stop_tverrec.cmd to stop it.& pause & exit
pwsh -Command "Get-ChildItem ..\ -Recurse | Unblock-File"

for /f "tokens=2" %%i in ('tasklist /FI "WINDOWTITLE eq TVerRec" /NH') do set myPID=%%i
echo %myPID% > %PIDFile% 2> nul
if exist pid-%HostName%.txt del pid-%HostName%.txt

pwsh -NoProfile -ExecutionPolicy Unrestricted "..\src\loop.ps1"

pause
exit

:INSTALL
	where /Q winget
	if %ERRORLEVEL% neq 0 (goto :NOWINGET)
	echo.
	echo PowerShell Coreをインストールします。インストールしたくない場合はこのままウィンドウを閉じてください。
	echo.
	pause
	winget install --id Microsoft.Powershell --source winget
	echo PowerShell Coreをインストールしました。TVerRecを再実行してください。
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

rem ###################################################################################
rem 補足(ここより後ろは実行されない)
rem ・文字コードをUTF8にした後の、実行される範囲のコメントは、日本語で書かない。
rem   cmd.exeが読む位置を間違えて、コメントの途中からコマンドとして実行することがある(Windowsの実機で発生)
rem ・(*1) 一括ダウンロード処理開始スクリプト。周回(loop.ps1)の行の位置(先頭からのバイト数)は、変えない。
rem   cmd.exeは、周回が終わると、起動したときに覚えた位置から続きを読む。起動したまま更新されて、位置が変わっていると、
rem   周回がもう一度起動することがある。周回の行より前を変えるときは、2行目の # の数で、位置を合わせる
rem ・(*2) すでに動いていれば、二重に起動しない。動いているかは、find_loop_process.ps1 で確かめる
