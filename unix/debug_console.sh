#!/bin/bash

###################################################################################
#  TVerRec : TVerダウンローダ
#
#		個別ダウンロードスクリプト
#
###################################################################################

# どこから実行しても動くように、このスクリプトのあるフォルダへ移動
cd "$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")" || exit 1
. ./common.sh

echo -en "\033];TVerRec Debug Console\007"

check_pwsh
pwsh -NoProfile -NoExit "../src/debug_console.ps1"

echo "Debug Console Closed ..."
