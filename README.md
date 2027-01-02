<h1 align="center">🎞TVerRec📺 TVer一括ダウンロード・保存</h1>

<div align="center">

[🇯🇵日本語](#japanese) | [🇺🇸English](#english)

<img src="https://raw.githubusercontent.com/dongaba/TVerRec/master/resources/img/TVerRec-Logo-Readme.png" alt="TVerRec" width="480">

<table>
<tr>
<td align="right" nowrap><b>入手</b></td>
<td>

[![Release](https://img.shields.io/github/v/release/dongaba/TVerRec?style=social&logo=github&label=Release)](https://github.com/dongaba/TVerRec/releases)
[![Docker Pulls](https://img.shields.io/docker/pulls/dongaba/tverrec?style=social&logo=docker&label=Docker%20Pulls)](https://hub.docker.com/repository/docker/dongaba/tverrec/general)
[![License](https://img.shields.io/github/license/dongaba/TVerRec?style=social&logo=github&label=License)](https://opensource.org/licenses/MIT)

</td>
</tr>
<tr>
<td align="right" nowrap><b>利用</b></td>
<td>

[![Launched](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fhits.sh%2Fapi%2Furns%2Fgithub.com%2Fdongaba%2FTVerRec%2Flaunch&query=total&style=social&logo=data:image/svg%2bxml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCA2NCA2NCI%2BPHJlY3Qgd2lkdGg9IjY0IiBoZWlnaHQ9IjY0IiByeD0iMTQiIGZpbGw9IiMzODM4MzgiLz48ZyBmaWxsPSJub25lIiBzdHJva2U9IiNmZmYiIHN0cm9rZS13aWR0aD0iNiIgc3Ryb2tlLWxpbmVjYXA9InJvdW5kIj48cmVjdCB4PSI5IiB5PSIxMCIgd2lkdGg9IjQ2IiBoZWlnaHQ9IjM1IiByeD0iNyIgc3Ryb2tlPSIjNzc3Ii8%2BPHBhdGggZD0iTTMyIDEwSDQ4QTcgNyAwIDAgMSA1NSAxN1YzOEE3IDcgMCAwIDEgNDggNDVIMTZBNyA3IDAgMCAxIDkgMzhWMzBNMjIgNTRINDIiLz48L2c%2BPGNpcmNsZSBjeD0iMzIiIGN5PSIyNy41IiByPSIxMCIgZmlsbD0iI2Q5NDUzZCIvPjwvc3ZnPgoK&label=Launched)](https://hits.sh/github.com/dongaba/TVerRec/launch)
[![Searched](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fhits.sh%2Fapi%2Furns%2Fgithub.com%2Fdongaba%2FTVerRec%2Fsearch&query=total&style=social&logo=data:image/svg%2bxml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCA2NCA2NCI%2BPHJlY3Qgd2lkdGg9IjY0IiBoZWlnaHQ9IjY0IiByeD0iMTQiIGZpbGw9IiMzODM4MzgiLz48ZyBmaWxsPSJub25lIiBzdHJva2U9IiNmZmYiIHN0cm9rZS13aWR0aD0iNiIgc3Ryb2tlLWxpbmVjYXA9InJvdW5kIj48cmVjdCB4PSI5IiB5PSIxMCIgd2lkdGg9IjQ2IiBoZWlnaHQ9IjM1IiByeD0iNyIgc3Ryb2tlPSIjNzc3Ii8%2BPHBhdGggZD0iTTMyIDEwSDQ4QTcgNyAwIDAgMSA1NSAxN1YzOEE3IDcgMCAwIDEgNDggNDVIMTZBNyA3IDAgMCAxIDkgMzhWMzBNMjIgNTRINDIiLz48L2c%2BPGNpcmNsZSBjeD0iMzIiIGN5PSIyNy41IiByPSIxMCIgZmlsbD0iI2Q5NDUzZCIvPjwvc3ZnPgoK&label=Searched)](https://hits.sh/github.com/dongaba/TVerRec/search)
[![Downloaded](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fhits.sh%2Fapi%2Furns%2Fgithub.com%2Fdongaba%2FTVerRec%2Fdownload&query=total&style=social&logo=data:image/svg%2bxml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCA2NCA2NCI%2BPHJlY3Qgd2lkdGg9IjY0IiBoZWlnaHQ9IjY0IiByeD0iMTQiIGZpbGw9IiMzODM4MzgiLz48ZyBmaWxsPSJub25lIiBzdHJva2U9IiNmZmYiIHN0cm9rZS13aWR0aD0iNiIgc3Ryb2tlLWxpbmVjYXA9InJvdW5kIj48cmVjdCB4PSI5IiB5PSIxMCIgd2lkdGg9IjQ2IiBoZWlnaHQ9IjM1IiByeD0iNyIgc3Ryb2tlPSIjNzc3Ii8%2BPHBhdGggZD0iTTMyIDEwSDQ4QTcgNyAwIDAgMSA1NSAxN1YzOEE3IDcgMCAwIDEgNDggNDVIMTZBNyA3IDAgMCAxIDkgMzhWMzBNMjIgNTRINDIiLz48L2c%2BPGNpcmNsZSBjeD0iMzIiIGN5PSIyNy41IiByPSIxMCIgZmlsbD0iI2Q5NDUzZCIvPjwvc3ZnPgoK&label=Downloaded)](https://hits.sh/github.com/dongaba/TVerRec/download)
[![Validated](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fhits.sh%2Fapi%2Furns%2Fgithub.com%2Fdongaba%2FTVerRec%2Fvalidate&query=total&style=social&logo=data:image/svg%2bxml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCA2NCA2NCI%2BPHJlY3Qgd2lkdGg9IjY0IiBoZWlnaHQ9IjY0IiByeD0iMTQiIGZpbGw9IiMzODM4MzgiLz48ZyBmaWxsPSJub25lIiBzdHJva2U9IiNmZmYiIHN0cm9rZS13aWR0aD0iNiIgc3Ryb2tlLWxpbmVjYXA9InJvdW5kIj48cmVjdCB4PSI5IiB5PSIxMCIgd2lkdGg9IjQ2IiBoZWlnaHQ9IjM1IiByeD0iNyIgc3Ryb2tlPSIjNzc3Ii8%2BPHBhdGggZD0iTTMyIDEwSDQ4QTcgNyAwIDAgMSA1NSAxN1YzOEE3IDcgMCAwIDEgNDggNDVIMTZBNyA3IDAgMCAxIDkgMzhWMzBNMjIgNTRINDIiLz48L2c%2BPGNpcmNsZSBjeD0iMzIiIGN5PSIyNy41IiByPSIxMCIgZmlsbD0iI2Q5NDUzZCIvPjwvc3ZnPgoK&label=Validated)](https://hits.sh/github.com/dongaba/TVerRec/validate)

</td>
</tr>
<tr>
<td align="right" nowrap><b>開発</b></td>
<td>

[![Stars](https://img.shields.io/github/stars/dongaba/tverrec?style=social&logo=github&label=Stars)](https://github.com/dongaba/TVerRec/stargazers)
[![Commits](https://img.shields.io/github/commit-activity/y/dongaba/TVerRec?style=social&logo=github&label=Commits)](https://github.com/dongaba/TVerRec/commits/master/)
[![Last commit](https://img.shields.io/github/last-commit/dongaba/TVerRec?style=social&logo=github&label=Last%20commit)](https://github.com/dongaba/TVerRec/commits/master/)
[![Sponsors](https://img.shields.io/github/sponsors/dongaba?style=social&logo=githubsponsors&label=Sponsors)](https://github.com/sponsors/dongaba)

</td>
</tr>
<tr>
<td align="right" nowrap><b>品質</b></td>
<td>

[![CodeFactor](https://img.shields.io/codefactor/grade/github/dongaba/tverrec?logo=codefactor&style=social&label=CodeFactor)](https://www.codefactor.io/repository/github/dongaba/tverrec)
[![Codacy](https://img.shields.io/codacy/grade/1b42499be57b48818db8c3c90d73adb3?logo=codacy&style=social&label=Codacy)](https://app.codacy.com/gh/dongaba/TVerRec/dashboard)
[![PSScriptAnalyzer](https://img.shields.io/github/actions/workflow/status/dongaba/tverrec/powershell.yml?style=social&logo=githubactions&label=PSScriptAnalyzer)](https://github.com/dongaba/TVerRec/actions/workflows/powershell.yml)
[![DevSkim](https://img.shields.io/github/actions/workflow/status/dongaba/tverrec/devskim.yml?style=social&logo=githubactions&label=DevSkim)](https://github.com/dongaba/TVerRec/actions/workflows/devskim.yml)
[![Docker image](https://img.shields.io/github/actions/workflow/status/dongaba/tverrec/push-to-dh.yml?style=social&logo=githubactions&label=Docker%20image)](https://github.com/dongaba/TVerRec/actions/workflows/push-to-dh.yml)

</td>
</tr>
</table>

</div>

<a id="japanese"></a>

TVerRecは、テレビ番組の配信サイトTVerの番組を、自動でダウンロードして保存するツールです。
番組名、出演タレント、ジャンルなどを登録して動かしておくと、新しい番組が配信されるたびに保存します。
CMは入りません。気に入った番組を、配信が終わったあとも残しておけます。

Windows、Mac、Linuxで動きます。操作はブラウザーの画面でも、コマンドでもできます。保存した番組は、そのままブラウザーで見られ、iPadやスマートフォンからも、AIからも使えます。

<img src="https://raw.githubusercontent.com/dongaba/TVerRec/master/resources/img/GUI-Main.png" alt="メイン画面" width="800">

## できること

主な機能を、59秒の動画でひとめぐりできます。

https://github.com/user-attachments/assets/e799f112-d56c-48c8-96cb-afda4c157e9c

### 番組を選ぶ

好きな番組を登録して、毎週保存する様子です。(45秒)

https://github.com/user-attachments/assets/49a4dc97-62e0-4b6c-9f8a-50c1483dc253

- **まとめて**: 番組名、出演タレント、ジャンル、放送局などを登録し、当てはまる番組を一括でダウンロードします。TVerのマイページに登録した番組や特集も対象にできます。すべての番組を保存する**全録**もできます。
- **絞り込んで**: ジャンルと組み合わせたり、予告や解説放送版などの本編ではない番組(種類ごとに選べます)や、保存済みの話の再配信を除いたりできます。
- **一覧から選んで**: 当てはまる番組の一覧を作り、残したものだけをダウンロードします。
- **1本ずつ**: 番組のURLを指定してダウンロードします。

### ダウンロードして保存する

番組を探してから保存するまでの流れです。(65秒)

https://github.com/user-attachments/assets/11f4c9fd-50c7-4653-893a-a2647c3beadd

- 複数の番組を同時にダウンロードするので、**高速**です。(作者の環境では、1Gbpsの回線で1Gbps)
- 配信終了が近い番組から順にダウンロードします。
- 番組の**サムネイル**と、TVerにある場合は**字幕**を、ファイルに埋め込みます。字幕は、字幕ファイル(`.srt`)としても残せます。
- 保存したファイルが**壊れていないか**を確かめます。
- 番組ごとのフォルダに**自動で整理**します。

### 保存した番組を見る

保存した番組を探して、続きから見る様子です。(35秒)

https://github.com/user-attachments/assets/4a7c0c3c-3aab-4ed1-bbff-a49e6ecc5a06

- 保存した番組を、ブラウザーの画面で探して再生します。途中まで見た番組は、続きから見られます。
- 見終わった番組だけを選んで、別のフォルダへまとめて移せます。
- Netflixや、Prime Video(ベータ版)の視聴履歴のファイルから、すでに見た番組を探して、まとめて視聴済みにできます。
- iPadやスマートフォンからも、外出先でも、番組を見たり、TVerRecを操作したりできます。(自分の端末どうしを安全につなぐ[Tailscale](https://tailscale.com/)と組み合わせて使います)

<img src="https://raw.githubusercontent.com/dongaba/TVerRec/master/resources/img/GUI-Video.png" alt="保存した番組を見る画面" width="800">

### AIに頼む

ClaudeやChatGPTなどの**AI**とつなぐと、ふだんの言葉で頼めます。

頼むとどうなるかを、58秒の動画で見られます。

https://github.com/user-attachments/assets/26c997af-3a25-4556-a469-4a6308abb964

- 「いま何をダウンロードしてる?」「昨夜のエラーの原因は?」と、状況を聞く。
- 「今夜のあのドラマを保存して」「もうすぐ配信が終わる番組は?」と、番組探しや保存を頼む。
- 保存した番組の字幕から、「あの話が出てきた場面」を探す。あらすじ、番組の目次、字幕の翻訳も頼める。
- 見終わった番組の片付けや、設定の見直しを相談する。AIの提案は、画面で確認するまで反映されません。

番組名や字幕をAIの会社に送りたくないときは、[LM Studio](https://lmstudio.ai/)など、**自分のPCの中で動くAI**ともつなげます。頼めることは少なくなりますが、番組探し、保存、ダウンロードの開始と停止などができます。AIとつながない限り、TVerRecからAIに情報が送られることはありません。

AIやほかの端末がしたことは、画面の「操作の記録」に90日残ります。できることとできないことは、Wikiの[安全に使うために](https://github.com/dongaba/TVerRec/wiki/%E5%AE%89%E5%85%A8%E3%81%AB%E4%BD%BF%E3%81%86%E3%81%9F%E3%82%81%E3%81%AB)にまとめています。

くわしくは、Wikiの[AIから使う](https://github.com/dongaba/TVerRec/wiki/AI%E3%81%8B%E3%82%89%E4%BD%BF%E3%81%86)へ。

### 動かし続ける

動かす時間を決める様子です。(52秒)

https://github.com/user-attachments/assets/c5adc358-0d15-4ad6-998a-1711efa10651

- 曜日と時間帯を指定して、ダウンロードを止めておけます。
- 動いている間のスリープを防ぎ、終わったらPCの電源を切れます。
- 動作の状況を、デスクトップの通知でお知らせします。
- youtube-dlとffmpegは、自動で最新版になります。TVerRecの新しい安定版が出たときは、お知らせします。更新の前に、設定と履歴を自動で保存します。
- うまく動かないときは、**診断**が原因と直し方を表示します。質問するときに貼る情報も、画面の「困ったときは」で集められます。
- TVerの仕様の変更などで急に動かなくなったときは、お知らせを画面に表示します。ダウンロードの失敗が続いたときも、対処の方法を表示します。
- 日本国内からの接続かどうかの確認(Geo IPチェック)を避けるために、プロキシを指定できます。

くわしくは、Wikiの[主な機能](https://github.com/dongaba/TVerRec/wiki/%E4%B8%BB%E3%81%AA%E6%A9%9F%E8%83%BD)へ。

## 必要なもの

| | Windows | Mac・Linux |
| --- | --- | --- |
| PowerShell Core(バージョン7以降) | なければ、起動したときにインストールを案内します | [先にインストール](https://github.com/dongaba/TVerRec/wiki/PowerShell%E3%81%AE%E3%82%A4%E3%83%B3%E3%82%B9%E3%83%88%E3%83%BC%E3%83%AB)してください(HomebrewのあるMacやDebian・Ubuntu系のLinuxでは、GUIの起動時にインストールを案内します) |
| youtube-dl、ffmpeg | 自動でダウンロードします | 自動でダウンロードします |

- Windowsに最初から入っている「Windows PowerShell」では動きません。
- [Tailscale](https://tailscale.com/download)を入れると、iPadやスマートフォンからも使えて、さらに便利になります(別の会社のサービスで、個人の非商用の利用なら無料)。入れなくても、TVerRecを動かしているPCでは、すべての機能を使えます。
- Dockerでも動かせます。ブラウザーで操作するGUIも、Dockerを動かしているPCから使えます。くわしくは、Wikiの[Dockerコンテナ](https://github.com/dongaba/TVerRec/wiki/Docker%E3%82%B3%E3%83%B3%E3%83%86%E3%83%8A)へ。

Dockerで動かす場合の始め方は、71秒の動画で見られます。

https://github.com/user-attachments/assets/5edf805b-90a4-45f0-99b4-80662e637e23

## 使い方

はじめて使うときは、Wikiの[TVerRecの使い方](https://github.com/dongaba/TVerRec/wiki/TVerRec%E3%81%AE%E4%BD%BF%E3%81%84%E6%96%B9)に、入手してから最初の1本を保存するまでの手順があります。
したいことが決まっているときは、[やりたいことから探す](https://github.com/dongaba/TVerRec/wiki/Home#%E3%82%84%E3%82%8A%E3%81%9F%E3%81%84%E3%81%93%E3%81%A8%E3%81%8B%E3%82%89%E6%8E%A2%E3%81%99)から、目的ごとの手順を開けます。

入手してから自動で保存できるようになるまでを、65秒の動画でも見られます。

https://github.com/user-attachments/assets/0bd9bc0c-c05a-40c6-837e-8ed3f4f501e2

### ブラウザーの画面で使う

画面の見かたとボタンの働きです。(75秒)

https://github.com/user-attachments/assets/467fa8fa-97d9-4023-959a-2b1f1e85ca0f

次のファイルで起動すると、ブラウザーで画面が開きます。はじめてのときは、初期設定の案内が始まります。

| OS | 起動するファイル |
| --- | --- |
| Windows | `win/TVerRec.cmd` |
| Mac | `unix/TVerRec.command` |
| Linux | `unix/TVerRec.sh` |

- TVerRecを更新したあとなどに起動し直すときは、先に画面の「終了」ボタンで終了してください。
- Windowsの、専用のウィンドウで開く画面(v3.4.9まで)は、v4.0.0で廃止しました。設定、キーワード、ダウンロード履歴は、そのまま引き継がれます。

### iPadやスマートフォンからも使う

ほかの端末から開けるようにする様子です。(49秒)

https://github.com/user-attachments/assets/86de1a38-4304-432e-b4bc-707e54993ba5

Tailscaleを入れると、TVerRecはPCで動かしたまま、番組を見るのも、ダウンロードを始めるのも、手元の端末でできます。TVerRecは、家のLANにもインターネットにも公開しません。開けるのは、Tailscaleでつながっていて、自分が許可した端末だけです。

1. TVerRecを動かすPCと、使いたい端末に[Tailscale](https://tailscale.com/download)を入れ、同じアカウントでログインします。
2. PCの画面で「番組を見る」→「ほかの端末で開く」→「ほかの端末から開けるようにする」を押します。
3. 表示されたURLを使いたい端末で開き、PCの画面に出た端末の名前の横の「許可」を押します。許可は、端末ごとに1回だけです。

くわしくは、Wikiの[ほかの端末から使う](https://github.com/dongaba/TVerRec/wiki/%E3%81%BB%E3%81%8B%E3%81%AE%E7%AB%AF%E6%9C%AB%E3%81%8B%E3%82%89%E4%BD%BF%E3%81%86)へ。Dockerで動かしているTVerRecでは、この方法は使えません。

### コマンドで使う

ファイルを実行して動かす様子です。(61秒)

https://github.com/user-attachments/assets/bd5bd8e2-8679-4ed1-8eaa-c35c923e248f

Windowsは`win`フォルダの`.cmd`、Mac・Linuxは`unix`フォルダの`.sh`を実行します。多くは、その中の`cui`フォルダにあります。

| ファイル | すること |
| --- | --- |
| `cui/start_tverrec` | ダウンロード、不要なファイルの削除、検証、整理を、止めるまで繰り返す |
| `cui/stop_tverrec` | `cui/start_tverrec`を止める |
| `cui/a.download_bulk`、`cui/b.delete_trash`、`cui/c.validate_video`、`cui/d.move_video` | 上の4つの処理を、1つずつ動かす |
| `cui/e.repair_subtitle` | 保存済みの番組の、表示されない字幕(0秒字幕)をまとめて直す |
| `cui/x.generate_list`、`cui/y.download_list` | 番組の一覧を作る、一覧からダウンロードする |
| `cui/z.download_single` | 番組を1本ずつダウンロードする(番組のURLを付けて実行すると、入力を待たずにダウンロードする) |
| `diagnose` | 動かす準備ができているかを診断する |
| `update_tverrec` | TVerRecを更新する |

<img src="https://raw.githubusercontent.com/dongaba/TVerRec/master/resources/img/CUI-Start.png" alt="コマンドで実行した画面" width="640">

## くわしい説明(Wiki)

| 知りたいこと | ページ |
| --- | --- |
| 目的ごとの手順 | [やりたいことから探す](https://github.com/dongaba/TVerRec/wiki/Home#%E3%82%84%E3%82%8A%E3%81%9F%E3%81%84%E3%81%93%E3%81%A8%E3%81%8B%E3%82%89%E6%8E%A2%E3%81%99) |
| 画面の使い方 | [GUI版の使い方](https://github.com/dongaba/TVerRec/wiki/GUI%E7%89%88%E3%81%AE%E4%BD%BF%E3%81%84%E6%96%B9) |
| iPadやスマートフォンからの使い方 | [ほかの端末から使う](https://github.com/dongaba/TVerRec/wiki/%E3%81%BB%E3%81%8B%E3%81%AE%E7%AB%AF%E6%9C%AB%E3%81%8B%E3%82%89%E4%BD%BF%E3%81%86) |
| AIからの使い方 | [AIから使う](https://github.com/dongaba/TVerRec/wiki/AI%E3%81%8B%E3%82%89%E4%BD%BF%E3%81%86) |
| AIやほかの端末を、安心して使うために | [安全に使うために](https://github.com/dongaba/TVerRec/wiki/%E5%AE%89%E5%85%A8%E3%81%AB%E4%BD%BF%E3%81%86%E3%81%9F%E3%82%81%E3%81%AB) |
| コマンドの使い方 | [CUI版の使い方](https://github.com/dongaba/TVerRec/wiki/CUI%E7%89%88%E3%81%AE%E4%BD%BF%E3%81%84%E6%96%B9) |
| ダウンロードする番組の決め方 | [ダウンロード対象番組の設定](https://github.com/dongaba/TVerRec/wiki/%E3%83%80%E3%82%A6%E3%83%B3%E3%83%AD%E3%83%BC%E3%83%89%E5%AF%BE%E8%B1%A1%E7%95%AA%E7%B5%84%E3%81%AE%E8%A8%AD%E5%AE%9A) |
| ダウンロードしない番組の決め方 | [ダウンロード対象外番組の設定](https://github.com/dongaba/TVerRec/wiki/%E3%83%80%E3%82%A6%E3%83%B3%E3%83%AD%E3%83%BC%E3%83%89%E5%AF%BE%E8%B1%A1%E5%A4%96%E7%95%AA%E7%B5%84%E3%81%AE%E8%A8%AD%E5%AE%9A) |
| 保存先などの設定 | [初期設定・環境設定の方法](https://github.com/dongaba/TVerRec/wiki/%E5%88%9D%E6%9C%9F%E8%A8%AD%E5%AE%9A%E3%83%BB%E7%92%B0%E5%A2%83%E8%A8%AD%E5%AE%9A%E3%81%AE%E6%96%B9%E6%B3%95) |
| 困ったとき | [うまく動かないとき](https://github.com/dongaba/TVerRec/wiki/%E3%81%86%E3%81%BE%E3%81%8F%E5%8B%95%E3%81%8B%E3%81%AA%E3%81%84%E3%81%A8%E3%81%8D) |
| 動作のしくみと、ソースファイルの役割 | [TVerRecの動作と作り](https://github.com/dongaba/TVerRec/wiki/TVerRec%E3%81%AE%E5%8B%95%E4%BD%9C%E3%81%A8%E4%BD%9C%E3%82%8A) |

## 公式の配布元

TVerRecの公式の配布元は、次の2つだけです。

- GitHub: [dongaba/TVerRec](https://github.com/dongaba/TVerRec) (安定版は[リリース](https://github.com/dongaba/TVerRec/releases)から取得してください)
- Docker Hub: [dongaba/tverrec](https://hub.docker.com/r/dongaba/tverrec)

このGitHubのページとWiki以外に、TVerRecの公式サイトはありません。
TVerRecの名前を使った紹介サイトなどは、作者(dongaba)が運営するものではなく、内容も確認していません。

## 利用状況の統計

TVerRecは、改善の参考にするため、起動・番組検索・ダウンロード・ファイルの検証などの際に、利用状況の統計を送信します。送信を止める設定はありません。

- [hits.sh](https://hits.sh/): 処理の種類ごとの回数を数えるために使います。
- Googleアナリティクス: 以下の情報を送信します。
  - 処理の種類、TVerRecとPowerShellのバージョン、OSとCPUの種類、PCの言語・地域とタイムゾーン
  - IPアドレスから推定した国・地域・市区町村と、回線の種類(推定には[ip-api.com](https://ip-api.com/)を使います)
  - IPアドレスと、そこから推定した緯度・経度、郵便番号
  - 主な設定項目の値
  - 利用者数を数えるための、PCごとのID

TVerのIDやトークン、保存先のフォルダやファイルのパス、プロキシのURL、ダウンロードした番組の名前は送信しません。

## フォルダの構成

    TVerRec/
    ├─ win/ .............. Windowsで起動するファイル
    ├─ unix/ ............. Mac・Linuxで起動するファイル
    ├─ conf/ ............. 設定
    │  ├─ keyword.conf ...... ダウンロードする番組(なければ自動で作成)
    │  ├─ ignore.conf ....... ダウンロードしない番組(なければ自動で作成)
    │  ├─ user_setting.ps1 .. 自分の設定(画面で設定を保存すると自動で作成)
    │  └─ system_setting.ps1  設定の初期値(変更しない)
    ├─ db/ ............... 記録
    │  ├─ history.csv ....... ダウンロードの履歴
    │  ├─ list.csv .......... リストダウンロードの一覧
    │  └─ その他 ............ 統計、見た記録、番組情報や字幕の控えなど
    ├─ backup/ ........... 更新前の控え
    ├─ log/ .............. ログ(一定の時間が過ぎると自動で削除)
    ├─ bin/ .............. youtube-dlとffmpeg(自動でダウンロード)
    └─ src/、resources/、test/  プログラム本体、画像や言語ファイル、自動テスト

`src`の中のファイルの役割は、Wikiの[TVerRecの動作と作り](https://github.com/dongaba/TVerRec/wiki/TVerRec%E3%81%AE%E5%8B%95%E4%BD%9C%E3%81%A8%E4%BD%9C%E3%82%8A)を参照してください。
変更の履歴は[CHANGELOG.MD](https://github.com/dongaba/TVerRec/blob/master/CHANGELOG.MD)、今後の改善の予定は[TODO.md](https://github.com/dongaba/TVerRec/blob/master/TODO.md)にあります。

## 注意事項

- 著作権
  - このプログラムの著作権はdongabaが保有しています。

- 免責
  - このソフトウェアを使用して発生したいかなる損害にも、作者は責任を負わないものとします。
    ご利用の際は各自の自己責任で使用してください。

## ライセンス

- TVerRecは[The MIT License](https://opensource.org/licenses/MIT)に基づき、複製や再配布、改変が許可されます。

Copyright (c) dongaba. All rights reserved.

---

## English

[🇯🇵日本語](#japanese)

TVerRec automatically downloads and saves programs from TVer, a Japanese TV streaming site.
Register program names, performers, genres and so on, leave it running, and it saves new programs as they become available.
There are no commercials in the files, and you can keep your favorite programs after they leave TVer.

It runs on Windows, Mac and Linux. You can use it from a screen in your web browser or from the command line. Saved programs play right in the browser, and you can also use TVerRec from a tablet or phone, or through an AI.

<img src="https://raw.githubusercontent.com/dongaba/TVerRec/master/resources/img/GUI-Main-en.png" alt="Main screen" width="800">

### What it does

#### Choose programs

- **In bulk**: register program names, performers, genres, TV stations and so on, and download every program that matches. Programs and specials registered on your TVer My Page can also be used. You can even save **every program on TVer**.
- **Narrowed down**: combine a search with a genre, and leave out trailers, audio-described versions and other programs that are not main episodes (chosen by kind), or reruns of episodes you already have.
- **From a list**: create a list of matching programs and download only the ones you keep in it.
- **One by one**: download a program by its URL.

#### Download and save

- Downloads several programs at the same time, so it is **fast**. (1 Gbps on a 1 Gbps line in the author's environment)
- Downloads the programs that expire soonest first.
- Embeds the **thumbnail** and, when TVer has them, the **subtitles** in the file. Subtitles can also be saved as separate `.srt` files.
- Checks that the saved files are **not broken**.
- **Organizes** the files into a folder for each program.

#### Watch saved programs

- Find and play saved programs in your web browser, and pick up where you left off.
- Pick only the programs you have finished and move them to another folder at once.
- Find the programs you have already seen from your Netflix or Prime Video (beta) viewing history file, and mark them as watched at once.
- You can also watch programs and control TVerRec from a tablet or phone, even away from home. (This uses [Tailscale](https://tailscale.com/), which connects your own devices securely)

#### Ask an AI

Connect an **AI** such as Claude or ChatGPT and ask in everyday words.

- Ask how things are going: "What is downloading now?" "Why did it fail last night?"
- Have it find and save programs: "Save tonight's drama." "What expires soon?"
- Search the subtitles of saved programs for the scene where something was said. It can also write a recap, make chapters, or translate subtitles.
- Get advice on cleaning up watched programs or on your settings. Nothing changes until you confirm the AI's proposal on the screen.

If you'd rather not send program names or subtitles to an AI company, you can connect an **AI that runs on your own PC**, such as [LM Studio](https://lmstudio.ai/). It can do less, but it can still find and save programs and start or stop downloads. TVerRec sends nothing to any AI unless you connect one.

What an AI or another device did is kept for 90 days in the activity log on the screen. See [安全に使うために](https://github.com/dongaba/TVerRec/wiki/%E5%AE%89%E5%85%A8%E3%81%AB%E4%BD%BF%E3%81%86%E3%81%9F%E3%82%81%E3%81%AB) in the Wiki (in Japanese) for what they can and cannot do.

See [AIから使う](https://github.com/dongaba/TVerRec/wiki/AI%E3%81%8B%E3%82%89%E4%BD%BF%E3%81%86) in the Wiki (in Japanese).

#### Keep running

- You can pause downloads on the days and at the hours you choose.
- TVerRec can keep the PC awake while it is working and turn it off when it is done.
- Desktop notifications tell you what is going on.
- youtube-dl and ffmpeg, which are used for downloading, are kept up to date automatically. You are notified when a new stable version of TVerRec is released. Your settings and history are backed up automatically before an update.
- If something does not work, the **diagnosis** shows what is wrong and how to fix it. "Need help?" on the screen gathers the information to paste when you ask a question.
- When TVerRec suddenly stops working, for example after a change on TVer, a notice is shown on the screen. When downloads keep failing, TVerRec also shows what you can do.
- You can specify a proxy to get around the check that you are connecting from Japan (Geo IP check). The proxy is used only for that check.

For details, see [Main features](https://github.com/dongaba/TVerRec/wiki/%E4%B8%BB%E3%81%AA%E6%A9%9F%E8%83%BD) on the Wiki. (The Wiki is in Japanese.)

### Requirements

| | Windows | Mac and Linux |
| --- | --- | --- |
| PowerShell Core (version 7 or later) | If it is missing, TVerRec offers to install it at startup | [Install it first](https://github.com/dongaba/TVerRec/wiki/PowerShell%E3%81%AE%E3%82%A4%E3%83%B3%E3%82%B9%E3%83%88%E3%83%BC%E3%83%AB) (on Macs with Homebrew and on Debian/Ubuntu-based Linux, TVerRec offers to install it when you start the GUI) |
| youtube-dl, ffmpeg | Downloaded automatically | Downloaded automatically |

- TVerRec does not run on "Windows PowerShell", which comes with Windows.
- With [Tailscale](https://tailscale.com/download), TVerRec becomes even handier: you can also use it from your tablet or phone. Tailscale is a service from another company, with a free plan for personal, non-commercial use. Without it, you can still use every feature on the PC running TVerRec.
- TVerRec also runs on Docker. PowerShell is included in the container, and ffmpeg and yt-dlp are installed automatically the first time it runs. You can also use the browser GUI from the PC running Docker. See [Docker container](https://github.com/dongaba/TVerRec/wiki/Docker%E3%82%B3%E3%83%B3%E3%83%86%E3%83%8A) on the Wiki.

### How to use

If this is your first time, see [How to use TVerRec](https://github.com/dongaba/TVerRec/wiki/TVerRec%E3%81%AE%E4%BD%BF%E3%81%84%E6%96%B9) on the Wiki. It covers everything from getting TVerRec to saving your first program.
If you already know what you want to do, such as saving a weekly program automatically or skipping programs you do not need, see [やりたいことから探す](https://github.com/dongaba/TVerRec/wiki/Home#%E3%82%84%E3%82%8A%E3%81%9F%E3%81%84%E3%81%93%E3%81%A8%E3%81%8B%E3%82%89%E6%8E%A2%E3%81%99) for step-by-step guides by goal.

#### From your web browser

Start TVerRec with the file below, and the screen opens in your web browser. The first time, the setup guide starts.

| OS | File to start |
| --- | --- |
| Windows | `win/TVerRec.cmd` |
| Mac | `unix/TVerRec.command` |
| Linux | `unix/TVerRec.sh` |

- If you close the screen, start TVerRec again to reopen it.
- To restart TVerRec (for example, after updating it), press the Exit button on the screen first.
- On Windows, the screen that opened in its own window (up to v3.4.9) was removed in v4.0.0. Your settings, keywords and download history are kept.

<img src="https://raw.githubusercontent.com/dongaba/TVerRec/master/resources/img/GUI-Setting-en.png" alt="Settings screen" width="800">

#### From your tablet or phone

Adding Tailscale makes TVerRec even handier. Leave TVerRec running on your PC, and watch programs or start downloads from the device in your hand, even away from home. TVerRec is not opened to your home network or the internet. Only devices that are connected through Tailscale and that you allow can open it.

1. Install [Tailscale](https://tailscale.com/download) on the PC running TVerRec and on the other device, and sign in with the same account.
2. On the PC, choose Watch > Open on another device > Let other devices connect.
3. Open the URL shown there on the other device, then choose Allow next to its name on the PC. You do this once per device.

For details, see [ほかの端末から使う](https://github.com/dongaba/TVerRec/wiki/%E3%81%BB%E3%81%8B%E3%81%AE%E7%AB%AF%E6%9C%AB%E3%81%8B%E3%82%89%E4%BD%BF%E3%81%86) on the Wiki. This does not work when TVerRec runs on Docker.

#### From the command line

Run the `.cmd` files in the `win` folder on Windows, or the `.sh` files in the `unix` folder on Mac and Linux. Most of them are in the `cui` folder inside it.

| File | What it does |
| --- | --- |
| `cui/start_tverrec` | Repeats downloading, deleting unneeded files, checking and organizing until you stop it |
| `cui/stop_tverrec` | Stops `cui/start_tverrec` |
| `cui/a.download_bulk`, `cui/b.delete_trash`, `cui/c.validate_video`, `cui/d.move_video` | Run the four steps above one at a time |
| `cui/e.repair_subtitle` | Fixes subtitles that never appear (zero-second subtitles) in all saved programs |
| `cui/x.generate_list`, `cui/y.download_list` | Create a list of programs, and download from the list |
| `cui/z.download_single` | Downloads programs one by one (add program URLs when you run it to skip the prompt) |
| `diagnose` | Checks whether TVerRec is ready to run |
| `update_tverrec` | Updates TVerRec |

<img src="https://raw.githubusercontent.com/dongaba/TVerRec/master/resources/img/CUI-Start-en.png" alt="Running from the command line" width="640">

### More information (Wiki, in Japanese)

| Topic | Page |
| --- | --- |
| Guides by goal | [やりたいことから探す](https://github.com/dongaba/TVerRec/wiki/Home#%E3%82%84%E3%82%8A%E3%81%9F%E3%81%84%E3%81%93%E3%81%A8%E3%81%8B%E3%82%89%E6%8E%A2%E3%81%99) |
| Using the screen | [GUI版の使い方](https://github.com/dongaba/TVerRec/wiki/GUI%E7%89%88%E3%81%AE%E4%BD%BF%E3%81%84%E6%96%B9) |
| Using TVerRec from a tablet or phone | [ほかの端末から使う](https://github.com/dongaba/TVerRec/wiki/%E3%81%BB%E3%81%8B%E3%81%AE%E7%AB%AF%E6%9C%AB%E3%81%8B%E3%82%89%E4%BD%BF%E3%81%86) |
| Using TVerRec from an AI | [AIから使う](https://github.com/dongaba/TVerRec/wiki/AI%E3%81%8B%E3%82%89%E4%BD%BF%E3%81%86) |
| Using AIs and other devices safely | [安全に使うために](https://github.com/dongaba/TVerRec/wiki/%E5%AE%89%E5%85%A8%E3%81%AB%E4%BD%BF%E3%81%86%E3%81%9F%E3%82%81%E3%81%AB) |
| Using the command line | [CUI版の使い方](https://github.com/dongaba/TVerRec/wiki/CUI%E7%89%88%E3%81%AE%E4%BD%BF%E3%81%84%E6%96%B9) |
| Choosing programs to download | [ダウンロード対象番組の設定](https://github.com/dongaba/TVerRec/wiki/%E3%83%80%E3%82%A6%E3%83%B3%E3%83%AD%E3%83%BC%E3%83%89%E5%AF%BE%E8%B1%A1%E7%95%AA%E7%B5%84%E3%81%AE%E8%A8%AD%E5%AE%9A) |
| Choosing programs not to download | [ダウンロード対象外番組の設定](https://github.com/dongaba/TVerRec/wiki/%E3%83%80%E3%82%A6%E3%83%B3%E3%83%AD%E3%83%BC%E3%83%89%E5%AF%BE%E8%B1%A1%E5%A4%96%E7%95%AA%E7%B5%84%E3%81%AE%E8%A8%AD%E5%AE%9A) |
| Save folder and other settings | [初期設定・環境設定の方法](https://github.com/dongaba/TVerRec/wiki/%E5%88%9D%E6%9C%9F%E8%A8%AD%E5%AE%9A%E3%83%BB%E7%92%B0%E5%A2%83%E8%A8%AD%E5%AE%9A%E3%81%AE%E6%96%B9%E6%B3%95) |
| Troubleshooting | [うまく動かないとき](https://github.com/dongaba/TVerRec/wiki/%E3%81%86%E3%81%BE%E3%81%8F%E5%8B%95%E3%81%8B%E3%81%AA%E3%81%84%E3%81%A8%E3%81%8D) |
| How TVerRec works and what each source file does | [TVerRecの動作と作り](https://github.com/dongaba/TVerRec/wiki/TVerRec%E3%81%AE%E5%8B%95%E4%BD%9C%E3%81%A8%E4%BD%9C%E3%82%8A) |

### Official Distribution

TVerRec is officially distributed only from the following two places.

- GitHub: [dongaba/TVerRec](https://github.com/dongaba/TVerRec) (get the stable version from [Releases](https://github.com/dongaba/TVerRec/releases))
- Docker Hub: [dongaba/tverrec](https://hub.docker.com/r/dongaba/tverrec)

There is no official TVerRec website other than this GitHub page and its Wiki.
Any other site using the TVerRec name is not run by the author (dongaba), and its contents have not been checked by the author.
Before downloading, please make sure that the source is one of the two above.

### Usage statistics

To help improve TVerRec, usage statistics are sent when you launch it, search for programs, download, validate files, and so on. There is no setting to turn this off.

- [hits.sh](https://hits.sh/): counts how many times each type of operation is run.
- Google Analytics receives the following:
  - The type of operation, the versions of TVerRec and PowerShell, the OS and CPU type, and the language, region and time zone of your PC
  - The country, region and city estimated from your IP address, and the type of connection (estimated with [ip-api.com](https://ip-api.com/))
  - Your IP address, and the latitude, longitude and postal code estimated from it
  - The values of the main settings
  - An ID for each PC, used to count users

Your TVer IDs and tokens, folder and file paths, proxy URL, and the names of the programs you download are not sent.

### Folder structure

You normally use only the files that start TVerRec, and the `conf`, `db` and `log` folders.

    TVerRec/
    ├─ win/ .............. Files to start on Windows
    ├─ unix/ ............. Files to start on Mac and Linux
    ├─ conf/ ............. Settings
    │  ├─ keyword.conf ...... Programs to download (created automatically if missing)
    │  ├─ ignore.conf ....... Programs not to download (created automatically if missing)
    │  ├─ user_setting.ps1 .. Your settings (created when you save the settings on the screen)
    │  └─ system_setting.ps1  Default settings (do not change)
    ├─ db/ ............... Records
    │  ├─ history.csv ....... Download history
    │  ├─ list.csv .......... List for downloading from a list
    │  └─ Others ............ Statistics, watch records, cached program information and subtitles
    ├─ backup/ ........... Settings and records saved before updates
    ├─ log/ .............. Logs (deleted automatically after a while)
    ├─ bin/ .............. youtube-dl and ffmpeg (downloaded automatically)
    ├─ src/ .............. The program itself
    ├─ resources/ ........ Images, language files, sample settings and so on
    └─ test/ ............. Automated tests

For what each file in `src` does, see [TVerRecの動作と作り](https://github.com/dongaba/TVerRec/wiki/TVerRec%E3%81%AE%E5%8B%95%E4%BD%9C%E3%81%A8%E4%BD%9C%E3%82%8A) on the Wiki (in Japanese).
See [CHANGELOG.MD](https://github.com/dongaba/TVerRec/blob/master/CHANGELOG.MD) for the change history and [TODO.md](https://github.com/dongaba/TVerRec/blob/master/TODO.md) for planned improvements.

### Precautions

- Copyright
  - This program is copyrighted by dongaba.

- Disclaimer
  - The author assumes no responsibility for any damage caused by the use of this software.
    Use at your own risk.

### License

- TVerRec may be copied, redistributed and/or modified under [The MIT License](https://opensource.org/licenses/MIT).

Copyright (c) dongaba. All rights reserved.
