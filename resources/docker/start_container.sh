#!/bin/bash

###################################################################################
#  TVerRec : TVerダウンローダ
#
#		コンテナ起動スクリプト(Dockerfileから実行します)
#
#		無限一括ダウンロードを始め、ブラウザーで操作する画面も使えるようにする
#
###################################################################################

cd "$(dirname "$(readlink -f "$0")")/../../unix" || exit 1

# docker stop の合図(SIGTERM)を、Ctrl+Cと同じ合図(SIGINT)にして伝え、yt-dlpやffmpegを片付けてから終わらせる
# * bashは、裏で動かすプログラムにSIGINTを無視させるので、trapで元に戻してから起動する
( trap - INT ; exec pwsh -NoProfile "../src/gui/gui_web.ps1" -Container "$@" ) &
guiPID=$!
trap 'kill -INT "$guiPID" 2> /dev/null' TERM INT

# waitは、合図を受けると途中で戻るので、終わるまで待ち直す
while kill -0 "$guiPID" 2> /dev/null ; do
	wait "$guiPID"
	status=$?
done
exit "$status"
