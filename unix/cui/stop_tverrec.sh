#!/bin/bash

###################################################################################
#  TVerRec : TVerダウンローダ
#
#		一括ダウンロード処理停止スクリプト
#
###################################################################################

# どこから実行しても動くように、このスクリプトのあるフォルダの1つ上(unix)へ移動
cd "$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")/.." || exit 1
. ./common.sh

echo -en "\033];TVerRec\007"

export HostName="$(hostname)"
export PIDFile="../log/pid-$HostName.txt"
# 旧バージョンで起動したものは、PIDファイルが unix フォルダにあるので、そちらを使う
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
		for childPID in $(pgrep -P "$parentPID") ; do
			childPIDs="$childPIDs $childPID"
		done
	done
	parentPIDs=$childPIDs
	targetPID="$targetPID $parentPIDs"
done

# PIDは空白区切りで並べ、1つずつの引数に分けて渡すので、引用符で囲まない
# shellcheck disable=SC2086
if [ -n "$targetPID" ] ; then
	echo "kill process:" $targetPID
	# yt-dlpは、強制終了すると、一時フォルダに展開したファイル(1回につき約85MB)が残るので、自分で片付けて終わらせる
	ytdlPIDs=""
	otherPIDs=""
	for pid in $targetPID ; do
		case "$(ps -ww -o args= -p "$pid" 2> /dev/null) " in
			*"/yt-dlp "*) ytdlPIDs="$ytdlPIDs $pid" ;;
			*) otherPIDs="$otherPIDs $pid" ;;
		esac
	done
	[ -n "$otherPIDs" ] && kill -9 $otherPIDs
	if [ -n "$ytdlPIDs" ] ; then
		kill -TERM $ytdlPIDs 2> /dev/null
		kill -CONT $ytdlPIDs 2> /dev/null
		# 5秒待っても終わらなければ、強制終了する
		for _ in {1..25} ; do
			kill -0 $ytdlPIDs 2> /dev/null || break
			sleep 0.2
		done
		kill -9 $ytdlPIDs 2> /dev/null
	fi
else
	echo "not running"
fi
rm -f "$PIDFile"
