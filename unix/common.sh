#!/bin/bash

###################################################################################
#  TVerRec : TVerダウンローダ
#
#		各シェルスクリプトの共通処理(単体では実行しません)
#
###################################################################################

#----------------------------------------------------------------------
# PowerShellがなければ、入れ方を表示して終了
#----------------------------------------------------------------------
check_pwsh() {
	if ! command -v pwsh >/dev/null 2>&1 ; then
		echo "❌️ PowerShell(pwsh)が見つかりません。PowerShell (pwsh) is not installed."
		echo "　　直し方: PowerShellをインストールしてから、もう一度実行してください。Install PowerShell, then run this again."
		echo "　　詳しくは: https://github.com/dongaba/TVerRec/wiki/PowerShell%E3%81%AE%E3%82%A4%E3%83%B3%E3%82%B9%E3%83%88%E3%83%BC%E3%83%AB"
		exit 127
	fi
}

#----------------------------------------------------------------------
# PowerShellでスクリプトを実行し、終了コードを引き継いで終了
#	引数: 実行するスクリプト
#----------------------------------------------------------------------
run_pwsh() {
	check_pwsh
	pwsh -NoProfile "$@"
	local status=$?
	if [ $status -ne 0 ] ; then
		# 128より大きいときは、Ctrl+Cやstop_tverrec.shで止めた場合なので、エラーとは表示しない
		[ $status -le 128 ] && echo "エラーで終了しました。Terminated with an error. (exit code: $status)"
		exit $status
	fi
	echo "Completed ..."
}
