@echo off
rem ###################################################################################
rem #  TVerRec : TVerダウンローダ
rem #
rem #		番組リストファイル出力処理スクリプト
rem #
rem ###################################################################################

rem 文字コードをUTF8に
chcp 65001 > nul

setlocal enabledelayedexpansion
cd /d %~dp0..

title TVerRec Video File List Generator

call .\common.cmd run_pwsh "..\src\generate_list.ps1"

pause
exit
