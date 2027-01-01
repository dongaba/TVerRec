@echo off
rem ###################################################################################
rem #  TVerRec : TVerダウンローダ
rem #
rem #		診断処理スクリプト
rem #
rem ###################################################################################

rem 文字コードをUTF8に
chcp 65001 > nul

setlocal enabledelayedexpansion
cd /d %~dp0

title TVerRec Diagnosis

call .\common.cmd run_pwsh "..\src\diagnose.ps1"

pause
exit
