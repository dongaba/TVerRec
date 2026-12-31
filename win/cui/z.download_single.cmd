@echo off
rem ###################################################################################
rem #  TVerRec : TVerダウンローダ
rem #
rem #		個別ダウンロードスクリプト
rem #
rem ###################################################################################

rem 文字コードをUTF8に
chcp 65001 > nul

setlocal enabledelayedexpansion
cd /d %~dp0..

title TVerRec Video File Downloader

call .\common.cmd run_pwsh "..\src\download_single.ps1"

pause
exit
