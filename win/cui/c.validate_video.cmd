@echo off
rem ###################################################################################
rem #  TVerRec : TVerダウンローダ
rem #
rem #		番組チェック処理スクリプト
rem #
rem ###################################################################################

rem 文字コードをUTF8に
chcp 65001 > nul

setlocal enabledelayedexpansion
cd /d %~dp0..

title TVerRec Video File Checker

call .\common.cmd run_pwsh "..\src\validate_video.ps1"

pause
exit
