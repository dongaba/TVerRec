#!/bin/bash

###################################################################################
#  TVerRec : TVerダウンローダ
#
#		各シェルスクリプトの共通処理(単体では実行しません)
#
###################################################################################

# yt-dlpが動くPythonの最低バージョン(yt-dlpの条件が変わったら、READMEとあわせて直す)
PYTHON_MIN_MINOR=11

PWSH_WIKI="https://github.com/dongaba/TVerRec/wiki/PowerShell%E3%81%AE%E3%82%A4%E3%83%B3%E3%82%B9%E3%83%88%E3%83%BC%E3%83%AB"

#----------------------------------------------------------------------
# PowerShellがなければ、入れ方を表示して終了
#----------------------------------------------------------------------
check_pwsh() {
	if ! command -v pwsh >/dev/null 2>&1 ; then
		echo "❌️ PowerShell(pwsh)が見つかりません。PowerShell (pwsh) is not installed."
		echo "　　直し方: PowerShellをインストールしてから、もう一度実行してください。Install PowerShell, then run this again."
		echo "　　詳しくは: $PWSH_WIKI"
		exit 127
	fi
}

#----------------------------------------------------------------------
# Homebrewでインストールするかを確認し、「y」と答えたときだけインストール
#	macOSで、Homebrewがあり、画面から答えられるときだけ確認する
#	引数: 画面に出す名前、Homebrewでの名前
#	戻り値: インストールできたら0
#----------------------------------------------------------------------
offer_brew_install() {
	[ "$(uname -s)" = "Darwin" ] || return 1
	[ -t 0 ] || return 1
	command -v brew >/dev/null 2>&1 || return 1
	local answer
	read -r -p "　　Homebrewで $1 をインストールしますか? Install $1 with Homebrew? [y/N]: " answer
	case "$answer" in
		[yY]|[yY][eE][sS]) ;;
		*) return 1 ;;
	esac
	brew install "$2" || return 1
	# インストールした場所を探し直す
	hash -r
}

#----------------------------------------------------------------------
# Pythonが、yt-dlpが動くバージョンかどうか
#----------------------------------------------------------------------
python_usable() {
	local path
	path="$(command -v python3)" || return 1
	# macOSの/usr/bin/python3は、開発ツールが無いと本体がなく、実行するとインストールの画面が開くので、実行しない
	if [ "$(uname -s)" = "Darwin" ] && [ "$path" = "/usr/bin/python3" ] && ! xcode-select -p >/dev/null 2>&1 ; then return 1 ; fi
	python3 -c "import sys; sys.exit(0 if sys.version_info >= (3, $PYTHON_MIN_MINOR) else 1)" >/dev/null 2>&1
}

#----------------------------------------------------------------------
# 画面を開く前に、PowerShellとPythonを確かめる
#	PowerShellがなければ終了する。Pythonは、画面の診断でも確かめられるので、案内だけして続ける
#----------------------------------------------------------------------
check_requirements() {
	if ! command -v pwsh >/dev/null 2>&1 ; then
		echo "⚠️ TVerRecを動かすには、PowerShellが必要です。TVerRec requires PowerShell."
		offer_brew_install "PowerShell" "powershell"
	fi
	check_pwsh
	if ! python_usable ; then
		echo "⚠️ ダウンロードに使うyt-dlpには、Python 3.$PYTHON_MIN_MINOR以上が必要です。yt-dlp requires Python 3.$PYTHON_MIN_MINOR or later."
		offer_brew_install "Python" "python"
		if ! python_usable ; then
			echo "　　直し方: Python 3.$PYTHON_MIN_MINOR以上をインストールしてから、ターミナルを開き直して、もう一度起動してください。"
			echo "　　Install Python 3.$PYTHON_MIN_MINOR or later, open a new terminal, then start TVerRec again."
			echo "　　macOS: https://www.python.org/downloads/macos/"
			echo "　　このまま画面を開きますが、番組をダウンロードできないことがあります。Opening TVerRec anyway, but downloads may fail."
		fi
	fi
}

#----------------------------------------------------------------------
# 動いている無限一括ダウンロード(周回。loop.ps1)を、PIDファイルの番号から探す
#	番号は、start_tverrec.sh 自身のプロセスID。旧バージョンでは、start_tverrec.sh を起動したシェルのプロセスIDなので、その子も候補にする
#	PIDファイルは、stop_tverrec.sh を使わずに終了すると残る。そのあと番号が別のプロセスに使い回されていることがあるので、
#	候補のうち、周回を実行しているPowerShellを起動しているものだけを表示する
#	引数: PIDファイル
#	出力: start_tverrec.sh のプロセスIDと、周回のPowerShellのプロセスID(空白区切りで、1つの周回につき1行)
#----------------------------------------------------------------------
find_loop_processes() {
	local recordedPID startPIDs startPID loopPID
	[ -e "$1" ] || return 0
	read -r recordedPID _ < "$1"
	[[ "$recordedPID" =~ ^[0-9]+$ ]] && [ "$recordedPID" -ge 1 ] || return 0
	startPIDs=$recordedPID
	if [ "$recordedPID" -gt 1 ] ; then
		startPIDs="$startPIDs $(pgrep -P "$recordedPID")"
	fi
	for startPID in $startPIDs ; do
		loopPID=$(pgrep -P "$startPID" -f 'pwsh.*loop\.ps1')
		if [ -n "$loopPID" ] ; then
			echo "$startPID" $loopPID
		fi
	done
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
