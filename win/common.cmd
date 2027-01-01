@echo off
rem ###################################################################################
rem #  TVerRec : TVer downloader
rem #
rem #		Common functions for the launchers. Do not run this file by itself. (*1)
rem #
rem #			call .\common.cmd check_pwsh
rem #			call .\common.cmd run_pwsh "..\src\download_bulk.ps1"
rem #
rem ###################################################################################

if "%~1"=="check_pwsh" goto :check_pwsh
if "%~1"=="run_pwsh" goto :run_pwsh
exit /b 1

rem ----------------------------------------------------------------------
rem Check PowerShell. If it is missing, install it with winget (*2)
rem ----------------------------------------------------------------------
:check_pwsh
	where /Q pwsh
	if %ERRORLEVEL% equ 0 exit /b 0
	goto :install_pwsh

rem ----------------------------------------------------------------------
rem Check PowerShell, then run a script (*3)
rem ----------------------------------------------------------------------
:run_pwsh
	call :check_pwsh
	rem Remove Zone Identifier
	pwsh -NoProfile -Command "Get-ChildItem ..\ -Recurse | Unblock-File"
	pwsh -NoProfile -ExecutionPolicy Unrestricted "%~2" %3 %4 %5 %6 %7 %8 %9 & exit /b

:install_pwsh
	where /Q winget
	if %ERRORLEVEL% neq 0 goto :no_winget
	echo.
	echo PowerShell Coreをインストールします。インストールしたくない場合はこのままウィンドウを閉じてください。
	echo TVerRec requires PowerShell. It will be installed with winget. To cancel, close this window.
	echo.
	pause
	winget install --id Microsoft.Powershell --source winget
	rem This window does not have the updated PATH, so add the install folders (MSI and MSIX)
	set "PATH=%PATH%;%ProgramFiles%\PowerShell\7;%LOCALAPPDATA%\Microsoft\WindowsApps"
	where /Q pwsh
	if %ERRORLEVEL% equ 0 exit /b 0
	echo PowerShell Coreが見つかりませんでした。インストールが終わっていれば、TVerRecを再実行してください。
	echo PowerShell was not found. If the installation has finished, start TVerRec again.
	echo.
	pause
	exit

:no_winget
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
rem ・実行される範囲のコメントは、日本語で書かない。文字コードをUTF8にした後に呼び出されるので、
rem   cmd.exeが読む位置を間違えて、コメントの途中からコマンドとして実行することがある(Windowsの実機で発生)
rem ・(*1) 各起動ファイルの共通処理(単体では実行しない)。unix/common.sh と同じ役割で、処理の名前もそろえている。
rem   winフォルダに移動してから呼び出す。update_tverrec.cmd は単体で更新されることがあるため、このファイルを使わない
rem ・(*2) インストールできなければ、案内を表示して、呼び出した起動ファイルごと終了する(exit に /b を付けない)
rem ・(*3) 実行中にTVerRecが更新されて、このファイルが置き換わっても、続きを読まずに戻れるように、
rem   スクリプトの実行と exit /b は、同じ行に書く
