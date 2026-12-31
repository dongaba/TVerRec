#!/bin/bash

###################################################################################
#  TVerRec : TVerダウンローダ
#
#		個別ダウンロードスクリプト
#
###################################################################################

# どこから実行しても動くように、このスクリプトのあるフォルダの1つ上(unix)へ移動
cd "$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")/.." || exit 1
. ./common.sh

echo -en "\033];TVerRec Video File Downloader\007"

# 番組のURLを付けて実行すると、入力を待たずにダウンロードする(例: ./z.download_single.sh "https://tver.jp/episodes/xxxxxxxxxx")
run_pwsh "../src/download_single.ps1" "$@"
