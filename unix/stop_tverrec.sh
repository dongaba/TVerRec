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

# PIDファイルの番号から、start_tverrec.sh のプロセスIDの候補を求める
# (番号は、start_tverrec.sh 自身のプロセスID。旧バージョンでは、start_tverrec.sh を起動したシェルのプロセスIDなので、その子も候補にする)
startPIDs=""
if [ -e "$PIDFile" ] ; then
	read -r recordedPID _ < "$PIDFile"
	if [[ "$recordedPID" =~ ^[0-9]+$ ]] && [ "$recordedPID" -ge 1 ] ; then
		startPIDs=$recordedPID
		if [ "$recordedPID" -gt 1 ] ; then
			startPIDs="$startPIDs $(pgrep -P "$recordedPID")"
		fi
	fi
fi

# 候補のうち、周回(loop.ps1)を実行しているPowerShellを起動しているものだけを、止める対象にする
# (PIDファイルは、このスクリプトを使わずに終了すると残る。そのあと番号が別のプロセスに使い回されていても、そのプロセスを止めないように)
targetPID=""
loopPIDs=""
for startPID in $startPIDs ; do
	loopPID=$(pgrep -P "$startPID" -f 'pwsh.*loop\.ps1')
	if [ -n "$loopPID" ] ; then
		targetPID="$targetPID $startPID $loopPID"
		loopPIDs="$loopPIDs $loopPID"
	fi
done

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
