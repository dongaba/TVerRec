@echo off
rem ###################################################################################
rem #  TVerRec : TVerダウンローダ
rem #
rem #		一括ダウンロード処理停止スクリプト
rem #
rem ###################################################################################

rem 文字コードをUTF8に
chcp 65001 > nul

setlocal enabledelayedexpansion
cd /d %~dp0..

for /f %%i in ('hostname') do set HostName=%%i
set PIDFile=..\log\pid-%HostName%.txt
rem Older versions put the PID file in the win folder
if not exist %PIDFile% if exist pid-%HostName%.txt set PIDFile=pid-%HostName%.txt

if not exist %PIDFile% goto :NOT_RUNNING

rem Find the loop process to stop (*1)
set targetPID=
set killOption=
for /f %%i in ('pwsh -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "..\src\find_loop_process.ps1" "%PIDFile%" "%CD%\cui\start_tverrec.cmd"') do (
	set targetPID=!targetPID! %%i
	set killOption=!killOption! /PID %%i
)
if not defined targetPID goto :NOT_RUNNING

:RUNNING
	echo kill process:!targetPID!
	taskkill /F /T!killOption! 2> nul
	del !PIDFile! 2> nul
	goto :END

:NOT_RUNNING
	echo not running
	del !PIDFile! 2> nul
	goto :END

:END
	exit

rem ###################################################################################
rem 補足(ここより後ろは実行されない)
rem ・文字コードをUTF8にした後の、実行される範囲のコメントは、日本語で書かない。
rem   cmd.exeが読む位置を間違えて、コメントの途中からコマンドとして実行することがある(Windowsの実機で発生)
rem ・(*1) 無限一括ダウンロードを実行しているプロセスを探して、止める対象を決める
rem   (PIDファイルは、このスクリプトを使わずに終了すると残る。そのあと番号が別のプロセスに使い回されていても、そのプロセスを止めないように)
