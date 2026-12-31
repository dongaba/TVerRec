#!/bin/bash

###################################################################################
#  TVerRec : TVerダウンローダ
#
#		TVerRec自動アップデート処理スクリプト
#
###################################################################################

# どこから実行しても動くように、このスクリプトのあるフォルダへ移動
cd "$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")" || exit 1

# 終わるとすぐに閉じる端末で結果を読めるように、Enterを待つ
# * 待つのは、入力できる端末で、シェルから実行していないとき(ファイルマネージャーのダブルクリックなど)だけ
wait_before_close() {
	[ -t 0 ] || return 0
	local parent
	parent="$(ps -o comm= -p "$PPID" 2>/dev/null)"
	case "${parent##*/}" in
		'' | *sh | sshd* | sudo) return 0 ;;
	esac
	read -r -p "Enterキーを押すと閉じます。Press Enter to close: "
	return 0
}

# * このファイルは単体で更新されることがあるため、common.shを使わずに確認する
if ! command -v pwsh >/dev/null 2>&1 ; then
	echo "❌️ PowerShell(pwsh)が見つかりません。PowerShell (pwsh) is not installed."
	echo "　　詳しくは: https://github.com/dongaba/TVerRec/wiki/PowerShell%E3%81%AE%E3%82%A4%E3%83%B3%E3%82%B9%E3%83%88%E3%83%BC%E3%83%AB"
	wait_before_close
	exit 127
fi

echo -en "\033];TVerRec Updater\007"

pwsh -NoProfile -Command "Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/dongaba/TVerRec/master/src/functions/update_tverrec.ps1' -OutFile '..\src\functions\update_tverrec.ps1'"

pwsh -NoProfile "../src/functions/update_tverrec.ps1"

echo "Completed ..."
wait_before_close
