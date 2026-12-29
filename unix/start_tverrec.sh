#!/bin/bash

###################################################################################
#  TVerRec : TVerダウンローダ
#
#		一括ダウンロード処理開始スクリプト
#
###################################################################################

# どこから実行しても動くように、このスクリプトのあるフォルダへ移動
cd "$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")" || exit 1
. ./common.sh

echo -en "\033];TVerRec\007"

export HostName="$(hostname)"
export PIDFile="../log/pid-$HostName.txt"

# このスクリプト自身のプロセスIDを記録する(stop_tverrec.sh が、止める対象を確かめるのに使う)
echo $$ > "$PIDFile"
# 旧バージョンがこのフォルダに作ったPIDファイルは、不要なので削除
rm -f "pid-$HostName.txt"

run_pwsh "../src/loop.ps1"
