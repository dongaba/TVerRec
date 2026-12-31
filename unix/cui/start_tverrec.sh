#!/bin/bash

###################################################################################
#  TVerRec : TVerダウンローダ
#
#		一括ダウンロード処理開始スクリプト
#
###################################################################################

# どこから実行しても動くように、このスクリプトのあるフォルダの1つ上(unix)へ移動
cd "$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")/.." || exit 1
. ./common.sh

echo -en "\033];TVerRec\007"

export HostName="$(hostname)"
export PIDFile="../log/pid-$HostName.txt"

# すでに動いていれば、二重に起動しない(2つ動くと、PIDファイルが上書きされ、先に起動したほうを stop_tverrec.sh で止められなくなる)
# (旧バージョンで起動したものは、PIDファイルが unix フォルダにある)
for file in "$PIDFile" "pid-$HostName.txt" ; do
	runningPID="$(find_loop_processes "$file")"
	if [ -n "$runningPID" ] ; then
		echo "⚠️ 無限一括ダウンロードは、すでに動いています。TVerRec is already running. (PID: ${runningPID%% *})"
		echo "　　止めるときは、stop_tverrec.sh を実行してください。Run stop_tverrec.sh to stop it."
		exit 1
	fi
done

# このスクリプト自身のプロセスIDを記録する(stop_tverrec.sh が、止める対象を確かめるのに使う)
echo $$ > "$PIDFile"
# 旧バージョンが unix フォルダに作ったPIDファイルは、不要なので削除
rm -f "pid-$HostName.txt"

run_pwsh "../src/loop.ps1"
