#!/bin/bash

###################################################################################
#  TVerRec : TVerダウンローダ
#
#		一括ダウンロード処理停止スクリプト
#
###################################################################################

# どこから実行しても動くように、このスクリプトのあるフォルダへ移動
cd "$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")" || exit 1

echo -en "\033];TVerRec\007"

export HostName="$(hostname)"
export PIDFile="../log/pid-$HostName.txt"
# 旧バージョンで起動したものは、PIDファイルがこのフォルダにあるので、そちらを使う
if [ ! -e "$PIDFile" ] && [ -e "pid-$HostName.txt" ] ; then
	export PIDFile="pid-$HostName.txt"
fi

if [ -e "$PIDFile" ] ; then
	export targetPPID=$(pgrep -P $(cat "$PIDFile"))
	export targetPID=$(pgrep -P "$targetPPID")
	kill -9 "$targetPID"
	kill -9 "$targetPPID"
	rm -f "$PIDFile"
else
	rm -f "$PIDFile"
fi
