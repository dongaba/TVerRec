#!/bin/bash

###################################################################################
#  TVerRec : TVerダウンローダ
#
#		リストダウンロード処理スクリプト
#
###################################################################################

# どこから実行しても動くように、このスクリプトのあるフォルダの1つ上(unix)へ移動
cd "$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")/.." || exit 1
. ./common.sh

echo -en "\033];TVerRec List Based Video File Downloader\007"

run_pwsh "../src/download_list.ps1"
