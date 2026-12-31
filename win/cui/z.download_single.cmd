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

rem URLs given as arguments are downloaded without asking (ex. z.download_single.cmd "https://tver.jp/episodes/xxxxxxxxxx"). Up to 7 URLs
call .\common.cmd run_pwsh "..\src\download_single.ps1" %*

rem When URLs are given, return to the caller without waiting for a key
if not "%~1"=="" exit /b

pause
exit
