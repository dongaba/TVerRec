#!/bin/bash

###################################################################################
#  TVerRec : TVerダウンローダ
#
#		リリースに添付する配布用のzipを作るスクリプト
#
#	使い方: make_release_zip.sh <タグまたはコミット> <出力先のフォルダ>
#
###################################################################################

set -euo pipefail

ref="$1"
out_dir="$2"
version="$(git show "${ref}:VERSION" | tr -d '[:space:]')"

# タグの名前とVERSIONの食い違い(どちらかの更新忘れ)があれば、作らずに終了する
if [[ "$ref" == v[0-9]* ]] && [ "$ref" != "v${version}" ] ; then
	echo "❌️ タグ(${ref})とVERSION(${version})が一致しません" >&2
	exit 1
fi

# * .gitattributesのexport-ignoreは使わない(GitHubが作る「Source code (zip)」と、アップデート処理が使うzipからも消えてしまうため)
# * 展開先のフォルダ名には、これまでの「Source code (zip)」と同じく、バージョンを付ける
mkdir -p "$out_dir"
zip_path="${out_dir}/TVerRec-${version}.zip"
git archive --format=zip --prefix="TVerRec-${version}/" --output="$zip_path" "$ref" -- . \
	':(exclude).github' \
	':(exclude).vscode' \
	':(exclude).gitattributes' \
	':(exclude).gitignore' \
	':(exclude)TODO.md' \
	':(exclude)test' \
	':(exclude)resources/colab' \
	':(exclude)resources/docker'
echo "$zip_path"
