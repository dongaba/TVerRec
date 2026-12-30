#!/bin/bash

###################################################################################
#  TVerRec : TVerダウンローダ
#
#		各シェルスクリプトの共通処理(単体では実行しません)
#
###################################################################################

# yt-dlpが動くPythonの最低バージョン(yt-dlpの条件が変わったら、READMEとあわせて直す)
PYTHON_MIN_MINOR=11

# Linuxの種類を調べるファイル
OS_RELEASE="/etc/os-release"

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
# 画面から答えられるかどうか
#----------------------------------------------------------------------
can_ask() {
	[ -t 0 ]
}

#----------------------------------------------------------------------
# 質問を表示し、「y」と答えたら0
#	引数: 質問
#----------------------------------------------------------------------
confirm() {
	local answer
	read -r -p "　　$1 [y/N]: " answer
	case "$answer" in
		[yY]|[yY][eE][sS]) return 0 ;;
	esac
	return 1
}

#----------------------------------------------------------------------
# Homebrewでインストールするかを確認し、「y」と答えたときだけインストール
#	macOSで、Homebrewがあり、画面から答えられるときだけ確認する
#	引数: 画面に出す名前、Homebrewでの名前
#	戻り値: インストールできたら0
#----------------------------------------------------------------------
offer_brew_install() {
	[ "$(uname -s)" = "Darwin" ] || return 1
	can_ask || return 1
	command -v brew >/dev/null 2>&1 || return 1
	confirm "Homebrewで $1 をインストールしますか? Install $1 with Homebrew?" || return 1
	brew install "$2" || return 1
	# インストールした場所を探し直す
	hash -r
}

#----------------------------------------------------------------------
# aptでインストールするかを確認できる環境(Debian・Ubuntuとその派生)かどうか
#----------------------------------------------------------------------
can_offer_apt() {
	[ "$(uname -s)" = "Linux" ] || return 1
	can_ask || return 1
	command -v apt-get >/dev/null 2>&1 && command -v dpkg >/dev/null 2>&1 || return 1
	[ "$(id -u)" -eq 0 ] || command -v sudo >/dev/null 2>&1
}

#----------------------------------------------------------------------
# 管理者として実行(管理者でなければsudoを使う)
#----------------------------------------------------------------------
as_root() {
	if [ "$(id -u)" -eq 0 ] ; then "$@" ; else sudo "$@" ; fi
}

#----------------------------------------------------------------------
# URLの内容を標準出力に出す(UbuntuやDebianには、curlが入っていないことがある)
#----------------------------------------------------------------------
fetch() {
	if command -v curl >/dev/null 2>&1 ; then curl -fsSL "$1"
	elif command -v wget >/dev/null 2>&1 ; then wget -qO- "$1"
	else return 1
	fi
}

#----------------------------------------------------------------------
# PowerShellをaptでインストールするかを確認し、「y」と答えたときだけインストール
#	Microsoftの配布元にPowerShellがある環境では、配布元を登録する(apt upgradeで更新される)
#	配布元にないUbuntu(サポートの短い版やARM版)では、GitHubで公開されている公式の.debを使う(自動では更新されない)
#	戻り値: インストールできたら0
#----------------------------------------------------------------------
offer_apt_pwsh() {
	can_offer_apt || return 1
	[ -r "$OS_RELEASE" ] || return 1
	local ubuntu codename arch repo url deb version dir status
	# Linux Mintなどの派生では、元になったUbuntuやDebianの名前を使う
	ubuntu="$(. "$OS_RELEASE" ; echo "$UBUNTU_CODENAME")"
	codename="$(. "$OS_RELEASE" ; echo "${UBUNTU_CODENAME:-${DEBIAN_CODENAME:-$VERSION_CODENAME}}")"
	arch="$(dpkg --print-architecture)"

	# Microsoftの配布元にPowerShellがあるもの(2026-12-30に確認)
	case "$codename/$arch" in
		jammy/amd64) repo="ubuntu/22.04" ;;
		noble/amd64) repo="ubuntu/24.04" ;;
		resolute/amd64) repo="ubuntu/26.04" ;;
		bookworm/amd64|bookworm/arm64) repo="debian/12" ;;
		trixie/amd64|trixie/arm64) repo="debian/13" ;;
		*) repo="" ;;
	esac

	if [ -n "$repo" ] ; then
		deb="packages-microsoft-prod.deb"
		url="https://packages.microsoft.com/config/$repo/$deb"
		echo "　　Microsoftの配布元を登録して、PowerShellをインストールできます。管理者のパスワードが必要です。"
		echo "　　PowerShell can be installed from the Microsoft package repository. Your administrator password is required."
	else
		[ -n "$ubuntu" ] || return 1
		case "$arch" in amd64|arm64) ;; *) return 1 ;; esac
		version="$(fetch "https://api.github.com/repos/PowerShell/PowerShell/releases/latest" | sed -n 's/.*"tag_name": *"v\([0-9.]*\)".*/\1/p' | head -n 1)"
		[ -n "$version" ] || return 1
		deb="powershell_${version}-1.deb_${arch}.deb"
		url="https://github.com/PowerShell/PowerShell/releases/download/v$version/$deb"
		echo "　　公式の配布ファイルから、PowerShellをインストールできます(自動では更新されません)。管理者のパスワードが必要です。"
		echo "　　PowerShell can be installed from the official package file (no automatic updates). Your administrator password is required."
	fi
	echo "　　　　$url"
	[ -n "$repo" ] && echo "　　　　dpkg -i $deb"
	echo "　　　　apt-get update"
	if [ -n "$repo" ] ; then echo "　　　　apt-get install powershell" ; else echo "　　　　apt-get install ./$deb" ; fi
	confirm "上の内容でPowerShellをインストールしますか? Install PowerShell as shown above?" || return 1

	dir="$(mktemp -d)" || return 1
	# aptは専用のユーザーでファイルを読むので、読めるようにしておく
	chmod 755 "$dir"
	if fetch "$url" > "$dir/$deb" ; then
		if [ -n "$repo" ] ; then
			# ほかの配布元のエラーで止まらないように、updateの結果は見ない(入らなければ、次のinstallが失敗する)
			as_root dpkg -i "$dir/$deb" && { as_root apt-get update ; as_root apt-get install -y powershell ; }
		else
			as_root apt-get update
			as_root apt-get install -y "$dir/$deb"
		fi
		status=$?
	else
		echo "　　ダウンロードできませんでした。Download failed."
		status=1
	fi
	rm -rf "$dir"
	# インストールした場所を探し直す
	hash -r
	return $status
}

#----------------------------------------------------------------------
# Pythonをaptでインストールするかを確認し、「y」と答えたときだけインストール
#	aptで入る版が、yt-dlpが動くバージョンのときだけ確認する
#	戻り値: インストールできたら0
#----------------------------------------------------------------------
offer_apt_python() {
	can_offer_apt || return 1
	# すでに入っているのに使えないとき(別の古いPythonが優先されているなど)は、入れ直しても変わらない
	dpkg -s python3 >/dev/null 2>&1 && return 1
	local minor
	minor="$(LC_ALL=C apt-cache policy python3 2>/dev/null | sed -n 's/^ *Candidate: *3\.\([0-9]*\).*/\1/p')"
	[ -n "$minor" ] && [ "$minor" -ge "$PYTHON_MIN_MINOR" ] || return 1
	confirm "aptでPythonをインストールしますか?(管理者のパスワードが必要です) Install Python with apt? (administrator password required)" || return 1
	as_root apt-get install -y python3 || return 1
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
		offer_brew_install "PowerShell" "powershell" || offer_apt_pwsh
	fi
	check_pwsh
	if ! python_usable ; then
		echo "⚠️ ダウンロードに使うyt-dlpには、Python 3.$PYTHON_MIN_MINOR以上が必要です。yt-dlp requires Python 3.$PYTHON_MIN_MINOR or later."
		offer_brew_install "Python" "python" || offer_apt_python
		if ! python_usable ; then
			echo "　　直し方: Python 3.$PYTHON_MIN_MINOR以上をインストールしてから、ターミナルを開き直して、もう一度起動してください。"
			echo "　　Install Python 3.$PYTHON_MIN_MINOR or later, open a new terminal, then start TVerRec again."
			[ "$(uname -s)" = "Darwin" ] && echo "　　macOS: https://www.python.org/downloads/macos/"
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
