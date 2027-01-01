#!/bin/bash

###################################################################################
#  TVerRec : TVerダウンローダ
#
#		配布用のzipを作って、リリースに添付するスクリプト(GitHub Actions用)
#
#	使い方: attach_release_zip.sh <タグ(空なら、VERSIONから決める)> <出力先のフォルダ>
#
###################################################################################

set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
tag="${1:-v$(tr -d '[:space:]' < VERSION)}"
out_dir="$2"
head="$(git rev-parse HEAD)"

fail() { echo "::error::$1" ; exit 1 ; }

is_draft="$(gh release view "$tag" --json isDraft --jq .isDraft)" || fail "リリース ${tag} が見つかりません。先に、下書きを保存してください"

if [ "$is_draft" = true ] ; then
	# 下書きのとき: タグは公開したときに作られるので、今のコミットから作る
	[ "${GITHUB_REF_NAME:-}" = master ] || fail "masterで実行してください(今のブランチ: ${GITHUB_REF_NAME:-不明})"
	version="$(tr -d '[:space:]' < VERSION)"
	[ "$tag" = "v${version}" ] || fail "タグ(${tag})とVERSION(${version})が一致しません"
	if tag_commit="$(git rev-parse -q --verify "refs/tags/${tag}^{commit}")" && [ "$tag_commit" != "$head" ] ; then
		fail "タグ ${tag} が、別のコミットにすでに付いています"
	fi
	bash "${script_dir}/make_release_zip.sh" "$head" "$out_dir"
	gh release upload "$tag" "${out_dir}/TVerRec-${version}.zip" --clobber
	# タグが、zipと同じコミットに付くようにする(公開までにブランチが進んでも、中身がずれないように)
	gh release edit "$tag" --target "$head" || echo "::warning::タグを付けるコミットを固定できませんでした。公開するまで、masterを変えないでください"
	echo "下書き ${tag} にzipを添付しました。確かめてから公開してください"
else
	# 公開済みのとき: zipがなければ、添付を試みる
	assets="$(gh release view "$tag" --json assets --jq '.assets[].name')"
	if grep -q '^TVerRec-.*\.zip$' <<< "$assets" ; then echo "${tag} には、zipが添付されています" ; exit 0 ; fi
	bash "${script_dir}/make_release_zip.sh" "$tag" "$out_dir"
	gh release upload "$tag" "$out_dir"/TVerRec-*.zip || fail "公開したリリース ${tag} に、zipを添付できませんでした"
fi
