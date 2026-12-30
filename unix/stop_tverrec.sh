#!/bin/bash

###################################################################################
#  TVerRec : TVerダウンローダ
#
#		一括ダウンロード処理停止スクリプト
#
###################################################################################

# どこから実行しても動くように、このスクリプトのあるフォルダへ移動
cd "$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")" || exit 1
. ./common.sh

echo -en "\033];TVerRec\007"

export HostName="$(hostname)"
export PIDFile="../log/pid-$HostName.txt"
# 旧バージョンで起動したものは、PIDファイルがこのフォルダにあるので、そちらを使う
if [ ! -e "$PIDFile" ] && [ -e "pid-$HostName.txt" ] ; then
	export PIDFile="pid-$HostName.txt"
fi

# 止める対象は、周回(loop.ps1)を実行しているPowerShellと、それを起動した start_tverrec.sh
targetPID=""
loopPIDs=""
while read -r startPID loopPID ; do
	targetPID="$targetPID $startPID $loopPID"
	loopPIDs="$loopPIDs $loopPID"
done < <(find_loop_processes "$PIDFile")

# 周回のPowerShellが起動したプロセス(ダウンロード中の yt-dlp や ffmpeg など)と、その子孫も、止める対象にする
# (調べている間に新しいプロセスを起動されると、止めそこなうので、親を一時停止させてから、その子を調べる)
parentPIDs=$loopPIDs
while [ -n "$parentPIDs" ] ; do
	childPIDs=""
	for parentPID in $parentPIDs ; do
		kill -STOP "$parentPID" 2> /dev/null
		childPIDs="$childPIDs $(pgrep -P "$parentPID")"
	done
	parentPIDs=$(echo $childPIDs)
	targetPID="$targetPID $parentPIDs"
done

if [ -n "$targetPID" ] ; then
	echo "kill process:" $targetPID
	kill -9 $targetPID
else
	echo "not running"
fi
rm -f "$PIDFile"
