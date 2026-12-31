@echo off
rem ###################################################################################
rem #  TVerRec : TVerダウンローダ
rem #
rem #		ダウンロード対象外番組削除処理スクリプト
rem #
rem ###################################################################################

rem 文字コードをUTF8に
chcp 65001 > nul

setlocal enabledelayedexpansion
cd /d %~dp0..

title TVerRec Video File Deleter

call .\common.cmd run_pwsh "..\src\delete_trash.ps1"

pause
exit
