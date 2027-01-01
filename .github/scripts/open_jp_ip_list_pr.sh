#!/bin/bash

###################################################################################
#  TVerRec : TVerダウンローダ
#
#		日本のIPアドレスの一覧(resources/geoip/jp.csv)の変更を、dev宛てのPRにするスクリプト(GitHub Actions用)
#
#	使い方: open_jp_ip_list_pr.sh <変更の内容を書いたMarkdownのファイル>
#	* 前のPRが開いたままのときは、そのPRを新しい内容に置き換える
#
###################################################################################

set -euo pipefail

summary="$1"
list='resources/geoip/jp.csv'
branch='update-jp-ip-list'
title='chore: 日本のIPアドレスの一覧を最新の割り当てに更新'

if git diff --quiet -- "$list" ; then echo '一覧に変更はありません' ; exit 0 ; fi

git config user.name 'dongabacho'
git config user.email '83079591+dongaba@users.noreply.github.com'
git switch -C "$branch"
git commit -m "$title" -- "$list"
git push --force origin "$branch"

body="$(mktemp)"
{
	cat "$summary"
	printf '\n%s\n' 'APNICの最新の割り当てから作り直し、ip-api.comで海外と判定された範囲を外しています。'
	printf '\n%s\n' 'テストは自動では始まりません。このページの「Approve workflows to run」を押して、成功してからマージしてください。'
} > "$body"

number="$(gh pr list --base dev --head "$branch" --state open --json number --jq '.[0].number // empty')"
if [ -n "$number" ] ; then
	gh pr edit "$number" --title "$title" --body-file "$body"
else
	gh pr create --base dev --head "$branch" --title "$title" --body-file "$body"
fi
