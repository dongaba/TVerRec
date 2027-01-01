@echo off
rem ###################################################################################
rem #  TVerRec : TVerダウンローダ
rem #
rem #		保存済み番組の字幕修復処理スクリプト
rem #
rem ###################################################################################

rem 文字コードをUTF8に
chcp 65001 > nul

setlocal enabledelayedexpansion
cd /d %~dp0..

title TVerRec Subtitle Repairer

rem Folders given as arguments are used instead of the download and save folders. Use absolute paths. Up to 7 folders
call .\common.cmd run_pwsh "..\src\repair_subtitle.ps1" %*

pause
exit
