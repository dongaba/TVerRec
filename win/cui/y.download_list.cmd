@echo off
rem ###################################################################################
rem #  TVerRec : TVerダウンローダ
rem #
rem #		リストダウンロード処理スクリプト
rem #
rem ###################################################################################

rem 文字コードをUTF8に
chcp 65001 > nul

setlocal enabledelayedexpansion
cd /d %~dp0..

title TVerRec List Based Video File Downloader

call .\common.cmd run_pwsh "..\src\download_list.ps1"

pause
exit
