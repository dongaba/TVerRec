# TVerRec

テレビ番組の配信サイトTVerの番組を、自動でダウンロードして保存するツール「TVerRec」の、公式のDockerイメージです。
番組名、出演タレント、ジャンルなどを登録して動かしておくと、新しい番組が配信されるたびに保存します。NASや、常時起動しているPCに向いています。

- 操作は、ブラウザーの画面でできます。はじめは、Dockerを動かしているPCからだけ開けます。Tailscaleを使うと、スマートフォンや別のPCからも開けます(4.0.3以降)。
- ダウンロード、不要なファイルの削除、検証、保存先への整理を行い、1時間待ってから、また繰り返します。
- PowerShellはイメージに入っています。ffmpegとyt-dlpは、最初に動かしたときに自動で入ります。
- TVerを使えるのは日本国内だけなので、日本国内で動かしてください。

![メイン画面](https://raw.githubusercontent.com/dongaba/TVerRec/master/resources/img/GUI-Main.png)

**English**: This is the official Docker image of TVerRec, which automatically downloads and saves programs from TVer, a Japanese TV streaming site. It works only from within Japan. To see the screen and messages in English, change `LANG` below to `en_US.UTF-8`. See the [English README](https://github.com/dongaba/TVerRec/blob/master/README.md#english) for what it does.

## できること

- **番組をまとめて選ぶ**: 番組名、出演タレント、ジャンル、放送局、TVerのマイページなどで登録します。すべての番組を保存することもできます。
- **1本ずつ保存する**: 番組のURLを指定してダウンロードします。
- **対象外を決める**: 保存したくない番組を、名前で除外できます。
- **高速にダウンロードする**: 複数の番組を同時にダウンロードします。配信の終了が近い番組が先です。
- **字幕とサムネイルを付ける**: 番組のファイルに埋め込みます。字幕は、TVerにある場合だけです。
- **確かめて整理する**: ファイルが壊れていないかを確かめ、番組ごとのフォルダに分けます。
- **時間帯を決める**: ダウンロードを止めておく曜日と時間帯を指定できます。
- **統計を見る**: 週ごと、番組ごとなどの本数を、画面で見られます。

## 必要なもの

- Docker Engine と Docker Compose(Docker Desktopには、どちらも入っています)
- 番組を保存する空き容量
- 日本国内のインターネット接続

## タグ

| タグ | 内容 |
| --- | --- |
| `latest` | 安定版。ふだんはこれを使ってください |
| `beta` | 次の版の試験用 |
| `dev` | 開発中のもの。動かないことがあります |

どのタグも、Intel・AMD(`linux/amd64`)と ARM(`linux/arm64`)に対応しています。

## はじめかた

### 1. docker-compose.yamlを作る

新しいフォルダに、次の内容を`docker-compose.yaml`という名前で保存します。

```yaml
services:
  tverrec:
    container_name: TVerRec-loop
    image: dongaba/tverrec:latest
    hostname: "tverrec"
    restart: unless-stopped
    tty: true
    stdin_open: true

    environment:
      POWERSHELL_TELEMETRY_OPTOUT: 1
      TZ: Asia/Tokyo
      LANG: ja_JP.UTF-8

    # ブラウザーの画面。このPCからだけ開けるように、「127.0.0.1:」を消さない
    ports:
      - "127.0.0.1:8765:8765"

    volumes:
      - temp:/mnt/Temp
      - work:/mnt/Work
      - save:/mnt/Save
      - container-data:/app/TVerRec/container-data
      - log:/app/TVerRec/log

volumes:
  temp:
  work:
  save:
  container-data:
  log:
```

### 2. 起動する

```shell
docker compose up -d
```

### 3. ブラウザーで画面を開く

ログに出る「TVerRec GUI:」の行のURL(`http://127.0.0.1:8765/?token=…`)を、Dockerを動かしているPCのブラウザーで開きます。

```shell
docker compose logs
```

- URLには、画面を開くための合言葉が入っています。ほかの人に見せないでください。
- URLは、再起動や更新をしても変わりません。
- `ports:`の`127.0.0.1:`を消さないでください。消すと、ほかの機器からも接続できるようになります。通信は暗号化されません。
- 8765番をほかのソフトが使っているときは、`ports:`を`"127.0.0.1:9000:8765"`のように変え、URLの`8765`も`9000`に変えて開きます。

NASやサーバーなど、ブラウザーのない機器で動かしているときは、下の「スマートフォンや別のPCから開く」を使うか、手元のPCで次のコマンドを実行し、つないだまま、手元のPCで上のURLを開きます(SSHが使える機器だけ)。

```shell
ssh -L 8765:127.0.0.1:8765 ユーザー名@NASのアドレス
```

くわしい手順は、[Dockerの画面を別のPCで開く](https://github.com/dongaba/TVerRec/wiki/Docker%E3%81%AE%E7%94%BB%E9%9D%A2%E3%82%92%E5%88%A5%E3%81%AEPC%E3%81%A7%E9%96%8B%E3%81%8F)を参照してください。

### 4. ダウンロードする番組を選ぶ

最初は、番組が1つも選ばれていません。このため、ログに「キーワードが1つも設定されていません」と出て、1分ごとにやり直します。

画面の「キーワードファイル」ボタンを押し、番組を選んで保存してください。次のやり直しから、ダウンロードが始まります。

## 画面の使い方

- コンテナを起動すると、ダウンロードから整理までを繰り返す「ループ実行」が、自動で始まります。
- 1本だけ保存するときは、「処理強制停止」を押してから「個別ダウンロード」を押し、番組のURLを入力します。終わったら「ループ実行」を押して、元に戻してください。
- 設定は「設定」ボタンで変えられます。`/mnt/`で始まる3つのフォルダは変えずに、`docker-compose.yaml`の`volumes:`で変えてください。
- 設定や番組の変更は、次の回から使われます。
- 「終了」ボタンはありません。止めるときは`docker compose stop`を使います。
- 「AIとつなぐ」で、画面を開いているPCのClaudeなどから、番組を探したり、状況を調べたりできます(4.0.3以降)。
- Dockerで使えない機能と代わりの方法は、画面の上の「Dockerでの違い」で見られます(4.0.3以降)。

## スマートフォンや別のPCから開く

イメージに、自分の端末どうしを安全につなぐ[Tailscale](https://tailscale.com/)が入っています(4.0.3以降)。別の会社のサービスで、個人の非商用の利用なら無料です。使うことにするまでは動きません。家のLANやインターネットにも公開しません。

先に、使いたい端末に[Tailscale](https://tailscale.com/download)を入れて、ログインしておきます。

**画面を開けるとき**: 「番組を見る」→「ほかの端末で開く」で「ほかの端末から開けるようにする」を押し、出てきたリンクからTailscaleにログインします。表示されたURLをほかの端末で開き、画面に出た端末の名前を確かめて許可します。

**ブラウザーのない機器のとき**:

1. `docker-compose.yaml`の`environment:`に`TVERREC_TAILSCALE: 1`を足して、`docker compose up -d`を実行します。
2. `docker compose logs`に出るURLを手元のPCで開いて、Tailscaleにログインします。
3. もう一度`docker compose logs`を見ると、最後に`?token=`の付いた`https://`のURLが出ます。使いたい端末で開くと、その端末に「操作と設定」が許可されます。はじめに出る`http://127.0.0.1`のURLは、Dockerを動かしているPCで開くためのものです。

- `?token=`の付いたURLは、ほかの人に見せないでください。
- HTTPSを使う許可を求められたら、出てきたURLを開いて許可します。
- ログインした状態は`container-data`に保存するので、更新しても、ログインし直さずに使えます。
- Tailscaleのログインには期限があり、はじめは180日です。切れると、ログインのURLがまた出ます。Tailscaleの管理画面で、この端末の期限をなくすこともできます。

## 番組をいつものフォルダに保存する

`volumes:`の`save`の行の左側を、保存したいフォルダに変えて、`docker compose up -d`をもう一度実行します。

```yaml
      - /volume1/video/TVer:/mnt/Save
```

LinuxやNASでは、ユーザーIDとグループIDが、どちらも1000のユーザーが書き込めるフォルダにしてください。TVerRec専用のフォルダなら、次のコマンドで書き込めるようになります。

```shell
sudo chown 1000:1000 /volume1/video/TVer
```

| コンテナの中の場所 | 入っているもの |
| --- | --- |
| `/mnt/Temp` | ダウンロード中の一時ファイル |
| `/mnt/Work` | 検証と整理を待っている番組 |
| `/mnt/Save` | 完成した番組 |
| `/app/TVerRec/container-data` | 設定、キーワード、ダウンロード履歴。フォルダには置き換えず、ボリュームのまま使ってください |
| `/app/TVerRec/log` | 実行ログのファイルと、ほかの端末やAIの操作の記録 |

## 環境変数

| 名前 | 内容 |
| --- | --- |
| `TZ` | タイムゾーン。ダウンロードを止める時間帯などに使うので、`Asia/Tokyo`にします |
| `LANG` | 画面とログの言語。日本語は`ja_JP.UTF-8`、英語は`en_US.UTF-8` |
| `TVERREC_TAILSCALE` | `1`にすると、起動したときに、ほかの端末から開くためのTailscaleを動かします。画面の「ほかの端末で開く」から使うときは、いりません |
| `POWERSHELL_TELEMETRY_OPTOUT` | `1`にすると、PowerShellがMicrosoftに利用状況を送りません |

保存先や同時にダウンロードする本数などは、環境変数ではなく、画面の「設定」で変えます。

## 止める・動かす・更新する

| したいこと | コマンド |
| --- | --- |
| 止める | `docker compose stop` |
| また動かす | `docker compose start` |
| ログを見る | `docker compose logs -f` |
| 新しい版にする | `docker compose pull`の後に`docker compose up -d` |

- 止めると、ダウンロード中の番組は途中で終わります。次に動かしたときに、もう一度ダウンロードします。
- 更新しても、番組、設定、ダウンロード履歴は残ります。実行ログのファイルも残すには、前に作った`docker-compose.yaml`に、`log`の2行(`- log:/app/TVerRec/log`と、いちばん下の`log:`)を足してください。
- `docker compose down -v`は、設定と履歴、ボリュームに保存した番組をすべて消すので、使わないでください。

以前から使っている`docker-compose.yaml`は、そのままでもダウンロードを続けます。画面を使うには、上の例の`ports:`の2行を足してください。

## 画面を使わずに操作する

設定ファイルは、取り出して、編集し、戻します。

```shell
docker cp TVerRec-loop:/app/TVerRec/container-data/keyword.conf .
docker cp keyword.conf TVerRec-loop:/app/TVerRec/container-data/keyword.conf
docker compose restart
```

- `keyword.conf`: ダウンロードする番組。行の先頭の`#`を消すと、有効になります
- `ignore.conf`: ダウンロードしない番組
- `user_setting.ps1`: 設定。最初から入っている行は変えずに、下に書き足します

番組を1本だけダウンロードするときは、次のコマンドを実行し、番組のURLを貼り付けます。

```shell
docker exec -it TVerRec-loop bash cui/z.download_single.sh
```

## うまく動かないとき

まず、診断を実行してください。設定、保存先に書き込めるか、TVerにつながるかを確かめて、直し方を表示します。

```shell
docker exec TVerRec-loop bash diagnose.sh
```

| 症状 | 確かめること |
| --- | --- |
| 画面が開かない | `docker-compose.yaml`に`ports:`があるか、`docker compose ps`でコンテナが動いているか |
| 「このURLは開けません」と出る | URLの`?token=`から後ろが抜けていないか |
| 「キーワードが1つも設定されていません」と出る | 「キーワードファイル」で、番組を選んで保存したか |
| 保存先に書き込めない | フォルダの持ち主が、ユーザーIDとグループIDとも1000になっているか |
| TVerに接続できない | 日本国内のインターネット接続か |

解決しないときは、診断の結果を付けて、[GitHubのIssue](https://github.com/dongaba/TVerRec/issues)で知らせてください。

## くわしい説明

- [Dockerコンテナの使い方](https://github.com/dongaba/TVerRec/wiki/Docker%E3%82%B3%E3%83%B3%E3%83%86%E3%83%8A)
- [画面の使い方](https://github.com/dongaba/TVerRec/wiki/GUI%E7%89%88%E3%81%AE%E4%BD%BF%E3%81%84%E6%96%B9)
- [ダウンロードする番組の決め方](https://github.com/dongaba/TVerRec/wiki/%E3%83%80%E3%82%A6%E3%83%B3%E3%83%AD%E3%83%BC%E3%83%89%E5%AF%BE%E8%B1%A1%E7%95%AA%E7%B5%84%E3%81%AE%E8%A8%AD%E5%AE%9A)
- [ソースコードと、Docker以外での使い方](https://github.com/dongaba/TVerRec)
- [変更の履歴](https://github.com/dongaba/TVerRec/blob/master/CHANGELOG.MD)
- [不具合の報告と要望](https://github.com/dongaba/TVerRec/issues)

公式の配布元は、このDocker Hubのページと、[GitHub](https://github.com/dongaba/TVerRec)の2つだけです。

## 利用状況の統計と注意事項

- 改善の参考にするため、利用状況の統計(処理の種類、バージョン、IPアドレスと推定した地域、主な設定の値など)を送信します。送信を止める設定はありません。TVerのIDやトークン、番組の名前は送信しません。くわしくは、GitHubの[利用状況の統計](https://github.com/dongaba/TVerRec/blob/master/README.md#%E5%88%A9%E7%94%A8%E7%8A%B6%E6%B3%81%E3%81%AE%E7%B5%B1%E8%A8%88)を参照してください。
- イメージには、[Tailscale](https://github.com/tailscale/tailscale)のプログラムをそのまま入れています([BSD 3-Clauseライセンス](https://github.com/tailscale/tailscale/blob/main/LICENSE))。
- このソフトウェアを使用して発生したいかなる損害にも、作者は責任を負いません。
- [MITライセンス](https://opensource.org/licenses/MIT)で配布しています。
