@echo off
rem ###################################################################################
rem #  TVerRec : TVerダウンローダ
rem #
rem #		番組移動処理スクリプト
rem #
rem ###################################################################################

rem 文字コードをUTF8に
chcp 65001 > nul

setlocal enabledelayedexpansion
cd /d %~dp0..

title TVerRec Video File Mover

call .\common.cmd run_pwsh "..\src\move_video.ps1"

pause
exit
