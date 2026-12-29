#!/bin/bash

###################################################################################
#  TVerRec : TVerダウンローダ
#
#		GUI版(ブラウザーで表示)をMacのFinderからダブルクリックで起動するファイル
#
###################################################################################

cd "$(dirname "$0")" || exit 1

# ログインシェルの設定にHomebrewなどの場所が入っていなくても、PowerShellとPythonを見つけられるようにする
for dir in /usr/local/bin /opt/homebrew/bin ; do
	case ":$PATH:" in
		*":$dir:"*) ;;
		*) [ -d "$dir" ] && PATH="$dir:$PATH" ;;
	esac
done
export PATH

bash unix/TVerRec.sh "$@"
status=$?

# エラーで終了したときは、内容を読めるように、ウィンドウを閉じずに待つ
if [ $status -ne 0 ] && [ -t 0 ] ; then
	read -r -p "Enterキーを押すと終了します。Press Enter to exit: "
fi
exit $status
