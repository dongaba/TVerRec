# Change Log

## [4.0.3](https://github.com/dongaba/TVerRec/releases/tag/v4.0.3)

### 4.0.3 Added

- 自分のPCで動くAI(ローカルLLM)から使いやすくする機能を、ブラウザーで操作するGUIの「AIとつなぐ」に追加 ([#383](https://github.com/dongaba/TVerRec/issues/383))
  - つなぐAIごとに、AIにできる操作を「全部」と「基本だけ」(番組を探す、保存する、様子を見る、ダウンロードの開始と停止など)から選択。「基本だけ」では、AIに渡す説明が短くなり、一度に読める量の少ないモデルでも使いやすくなる
  - 押すだけでLM Studioに設定を加える「LM Studioに追加」ボタンを追加
  - 2つの違いを説明するWikiのページを、選ぶところから開くリンクを追加
- AIがキーワードを調べるときに、言葉で絞り込む機能と、有効・無効の件数を追加。ダウンロードの状況には、次の開始や終わる予定までの残り時間を追加 ([#383](https://github.com/dongaba/TVerRec/issues/383))
- Dockerで動かしているTVerRecにも、画面を開いているPCのAIアプリ(Claude、LM Studioなど)をつなげる機能を追加。画面の「AIとつなぐ」で設定 ([#382](https://github.com/dongaba/TVerRec/issues/382))
- Dockerで動かしているTVerRecを、iPadやスマートフォン、別のPCから開ける機能を追加。イメージに[Tailscale](https://tailscale.com/)を入れたので、画面の「ほかの端末で開く」からTailscaleに1回ログインすると使える。使うことにするまでは動かない ([#384](https://github.com/dongaba/TVerRec/issues/384))
- Dockerで動かしているときに、使えない機能と代わりの方法を見せる「Dockerでの違い」を、画面の上に追加。設定画面では、Dockerで使えない設定を変えられないようにし、理由を表示 ([#382](https://github.com/dongaba/TVerRec/issues/382))
- キーワードごとに番組の保存先を選ぶ機能を追加。番組を選ぶ画面の「保存先を分ける」で、フォルダに「アニメ」「家族用」などの名前を付けて登録し、選んだキーワードの下で名前を選ぶ。番組は、整合性検証のあと、番組の移動で保存先に移動。番組のフォルダは自動で作成。選ばないものは、これまでどおりの場所に保存 ([#372](https://github.com/dongaba/TVerRec/issues/372))
  - ファイルに直接書く場合は、`user_setting.ps1`の`$script:namedSaveDir`に「名前=フォルダ」、キーワードの行に`to:名前`を記入
  - 複数のキーワードに当てはまる番組は、番組を指定したキーワード、タレント、そのほか(ジャンルなど)の順に優先
  - ダウンロードリストに、保存先の列(`destination`)を追加
- ロゴの付いたアイコンからTVerRecを起動する機能を追加。ブラウザーで操作するGUIの設定画面の「起動用のアイコン」で、Windowsはデスクトップのショートカット、Macはホームフォルダの「アプリケーション」の小さなアプリ、Linuxはアプリの一覧の項目を作成。起動ファイルは、これまでどおり使える。TVerRecのフォルダを動かしたときは、作り直しが必要 ([#373](https://github.com/dongaba/TVerRec/issues/373))

### 4.0.3 Changed

- Dockerの見本の`docker-compose.yaml`に、`log`のボリュームを追加。コンテナを更新しても、実行ログのファイルと「操作の記録」が残る。前から使っている場合は、自分で追加が必要 ([#382](https://github.com/dongaba/TVerRec/issues/382))
- キーワードが1つも設定されていないときの文を変更。ループ実行を自動で始めるとき(Dockerなど)は、終わらずに1分ごとにやり直すので、「終了します」を削除。直し方は、画面の「キーワードファイル」ボタンで番組を選ぶ方法を先に案内 ([#378](https://github.com/dongaba/TVerRec/issues/378))
- 「再配信された同じ話をダウンロードしない」で、「No.5」「Vol.5」「5話」の書き方の話数も読み取るように変更。「No.1決定戦」や「全10話」のように、話数ではないものは対象外 ([#379](https://github.com/dongaba/TVerRec/issues/379)、[元の投稿](https://github.com/dongaba/TVerRec/issues/190#issuecomment-8299273611))
- ダウンロードと番組の整合性検証の間も、ほかのアプリが先にCPUを使えるように、yt-dlpとffmpegの優先度を下げて起動するように変更。設定画面の「処理中もほかのアプリを優先」(`$script:lowerToolPriority`)で、元の動きに戻せる ([#376](https://github.com/dongaba/TVerRec/issues/376))

### 4.0.3 Fixed

- 長い番組名で、最後の全角のかっこ(「（前編）」「（後編）」など)の中だけが違うと、同じファイル名になる問題を修正。v4.0.2の修正では、半角のかっこだけに対応していた ([#380](https://github.com/dongaba/TVerRec/issues/380))
- 長い番組名を切り詰めた結果、履歴にある別の番組と同じファイル名になるときに、ファイル名の最後にエピソードIDを付けて、上書きを防ぐように変更。ほかの番組のファイル名は変わらない ([#381](https://github.com/dongaba/TVerRec/issues/381))
- Tailscaleでの自分のPCの名前が変わると、「ほかの端末で開く」に、開けない前のURLが出たままになる問題を修正。名前が変わったことを知らせ、ボタンを押すと、新しい名前で開けるように変更 ([#385](https://github.com/dongaba/TVerRec/issues/385))
- 個別ダウンロードで番組を保存できなかったときに、失敗したことが画面に出ない問題を修正。一括ダウンロードと同じように、終わったあとに保存と失敗の本数を表示し、保存できなかった番組は、番組名を表示して履歴から外すように変更 ([#386](https://github.com/dongaba/TVerRec/issues/386))
- yt-dlpとffmpegの自動更新に失敗したときに、失敗した理由も表示するように変更 ([#386](https://github.com/dongaba/TVerRec/issues/386))
- 起動元が終了して取り残されたyt-dlpがあると、ダウンロードの終了を待ち続けて、整合性検証に進まない問題を修正。取り残されたものは、ダウンロード中には数えず、見つけたことをプロセスIDと一緒に表示するように変更 ([#387](https://github.com/dongaba/TVerRec/issues/387)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/349#discussioncomment-21014318))

## [4.0.2](https://github.com/dongaba/TVerRec/releases/tag/v4.0.2)

### 4.0.2 Added

- Prime Videoの視聴履歴の取り込み(ベータ版)を、ブラウザーで操作するGUIに追加。Amazonにリクエストして届いた視聴履歴(CSVファイル)から、同じ番組を探して、まとめて視聴済みにすることが可能。「番組を見る」の「Netflixの履歴を取り込む」は、NetflixとPrime Videoの両方に使う「視聴履歴を取り込む」に変更
- ほかの端末とAIがTVerRecでした操作の記録を、ブラウザーで操作するGUIに追加。「接続中」の「操作の記録」で、いつ、どの端末やAIが、何をしたかを、90日前まで表示。設定の値や、TVerのID、パスワードは記録しない
- ダウンロードの失敗が5本続いたときの案内を追加。TVerの変更にyt-dlpが対応していない可能性と、対処の方法を表示。ブラウザーで操作するGUIでは、画面の上の案内のボタンで、yt-dlpの更新(自動アップデートを止めているとき)や、開発版(yt-dlp-nightly)への切り替えができる。自動では切り替えない
- 新しく入れた人には、ブラウザーで操作するGUIの処理のボタンを、ループ実行、個別ダウンロード、一括ダウンロードだけにして見せるように追加。ほかの処理とクイックリンクは、見出しを押すと表示。前から使っている人の画面は変わらない

### 4.0.2 Changed

- yt-dlpの個人用の設定ファイル(`~/.config/yt-dlp/config`など)とプラグイン、PowerShellのプロファイルを読み込まないように変更。TVerRecとは別に使っているyt-dlpやPowerShellの設定で、保存先や動きが変わることを防止。yt-dlpの設定ファイルを使い続ける場合は、「youtube-dlオプション」に`--config-locations "設定ファイルの場所"`を指定し、プラグインは`bin/yt-dlp-plugins`に配置
- 設定画面の説明から開くWikiのページを、分類ごとに分けた新しい設定のページ(「一般の設定」「ダウンロードの設定」「youtube-dlとffmpegの設定」)に変更
- ダウンロード履歴の保持日数(`$script:histRetentionPeriod`)の既定を、`30`から`100`に変更。30日を超えて配信される番組を、もう一度ダウンロードすることを減らすため。`user_setting.ps1`に日数を書いている場合は、その日数のまま
- 一括ダウンロードとリストダウンロードの終わりに、始めた本数、保存できた本数、失敗した本数と、保存できなかった番組名を表示するように変更 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/358))
- ダウンロードの終了を確かめる間隔を60秒から10秒に、同時ダウンロードの空きを確かめる間隔を10秒から5秒に短縮 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/358))
- 番組の整合性検証で、音声が入っていない番組を見つけたときに、警告と、ダウンロードし直す方法を表示するように変更。番組ファイルは削除しない
- 日本のIPアドレスの一覧(`resources/geoip/jp.csv`)を最新の割り当てに更新
- 英語のREADME(`README.en.md`)を、`README.md`にまとめるように変更。日本語の後に英語を記載

### 4.0.2 Fixed

- v2.8.2〜v2.9.7の`system_setting.ps1`をコピーして作った`user_setting.ps1`を使っていると、起動に失敗する問題を修正。v2.9.8で場所を変えたフォルダを読む行を、更新時と起動時に自動で削除
- v3.3.9に同梱していた、TVer用のyt-dlpのプラグイン(`bin/yt-dlp-plugins`の`tver.py`)が残っていると、ダウンロードに失敗する問題を修正。起動時に、TVerRecに同梱していたものと同じ場合だけ、自動で削除
- 保存済みの番組を、履歴から消えたあとに、もう一度ダウンロードする問題を修正。一括ダウンロードとリストダウンロードで、履歴になく、同じ名前のファイルがある番組は、ダウンロードせずに、履歴に登録して整合性検証だけをするように変更。個別ダウンロードでは、これまでどおりもう一度ダウンロード。番組の多いタグ(`tag/drama`など)を使っていると、v4.0.0以降への更新の直後に、大量の番組がもう一度ダウンロードされることがあった ([元の投稿](https://github.com/dongaba/TVerRec/discussions/349#discussioncomment-20984226))
- 履歴(`db/history.csv`)をExcelなどで保存し直すと、番組の整合性検証のときに、履歴が警告なしに消え、もう一度ダウンロードされることがある問題を修正
  - 日時の形や文字コードが変わった行は、元の形に戻して残すように変更
  - 読み取れない行を削除するときは、件数を警告し、削除する前の履歴を`history.csv.日時.bak`に残すように変更
- 番組名に`%(`があると、ダウンロードに失敗する問題を修正。保存先のフォルダ名に`’`や`$`があると、ダウンロードしたファイルの名前がエピソードIDのままになる問題も修正
- 保存先、作業フォルダ、番組移動先のフォルダ名に`[`と`]`があると、「存在しません」と表示されて起動できない問題を修正
- 番組移動先(`$script:saveBaseDir`)の`;`が余っていると、起動できない問題を修正
- 作業フォルダや番組移動先を、ダウンロード先の中に置いていると、空のときに削除される問題を修正
- 「番組Ⅱ」と「番組II」のように、見た目の似た別の文字のフォルダがあると、番組の移動が途中で止まる問題を修正
- 長い番組名で、最後の「(前編)」「(後編)」や「#1」「#2」だけが違うと、同じファイル名になる問題を修正。長い名前を切り詰めるときも、最後の部分を残すように変更
- 番組名とエピソード名の両方を取得できないと、ファイル名が`.mp4`だけになることがある問題を修正。もう一度別の方法で取得し、それでも分からないときはエピソードIDを使用
- TVerの応答の項目が欠けているときや、話数に大きな数が入っているときに、処理が止まる問題を修正
- Windowsで、保存先にドライブの直下(`D:`など)を指定すると、別の場所に保存されることがある問題を修正
- 一括ダウンロードとリストダウンロードで、保存に失敗した番組がダウンロード履歴に残り、次の実行で飛ばされる問題を修正。整合性検証をしなくても、終わったときに履歴から外し、次の実行でもう一度ダウンロードの対象にするように変更 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/358))

## [4.0.1](https://github.com/dongaba/TVerRec/releases/tag/v4.0.1)

### 4.0.1 Added

- 番組ごとのフォルダの名前に、番組ID(TVerのシリーズID)を付ける設定`$script:addSeriesIdToDir`を追加。同じ番組名のドラマとアニメなどを、ダウンロードの時点で別のフォルダに分けることが可能(例: `番組名 (sr1234abcd)`)。既定は無効(`$false`)。有効にした場合、番組移動で移動するのは、移動先に同じ番組IDの付いたフォルダがある番組だけ ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-20970392))
- ダウンロードの速度の表示を、ブラウザーで操作するGUIに追加。状態の帯に合計(Mbps)とダウンロード中の本数、「実行中のプロセス」に番組ごとの速度を表示。約10秒の平均の目安で、TVer以外の動画は合計だけを表示
- キーワードごとの、いまTVerで配信中の番組の数の表示を、ブラウザーで操作するGUIの番組を選ぶ画面に追加。画面を開いてから順に調べ、分かったものから表示(ダウンロード済みの番組と、ダウンロード対象外の番組も含む) ([#348](https://github.com/dongaba/TVerRec/issues/348))
- 裏で動いている処理を待つ間に、動いていることが分かる表示を、ブラウザーで操作するGUIに追加。押したボタンと案内の文に回る印を、まだ中身のない一覧に流れる仮の枠を表示(診断、番組の移動、番組の一覧の作成、統計の集計など)
- 「AIとつなぐ」の「つなぐAI」に、Grok BuildとLM Studioを追加

### 4.0.1 Changed

- ブラウザーで操作するGUIの個別ダウンロードを、終わらせ方が分かるように変更。URLの入力欄の「入力を終了」を「個別ダウンロードを終える」に改名し、始めたダウンロードがすべて終わると、続けるか終えるかの案内を入力欄に表示
- スマートフォンの幅では、ブラウザーで操作するGUIの上のメニューを、右上のボタンにまとめるように変更。主な画面(ダウンロード・番組を見る・統計)のタブは、そのまま表示。処理とクイックリンクは、3列のアイコンに詰めて見出しの1行に、実行中の状態は処理の名前と件数だけに、それぞれたためる形に変更
- 無限一括ダウンロードの待ち時間の、残り時間の表示を、1分ごとから5分ごとに変更

### 4.0.1 Fixed

- `system_setting.ps1`を丸ごとコピーして作った`user_setting.ps1`を使っていると、v4.0.0に更新したあとに起動できない問題を修正。廃止したGUIだけで使っていた設定の行(`$script:b64Dir`、`$script:xamlDir`、`$script:iconBase64`、`$script:logoBase64`)を、更新時と起動時に自動で削除 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/349#discussioncomment-20981071))

## [4.0.0](https://github.com/dongaba/TVerRec/releases/tag/v4.0.0)

### 4.0.0 大きく変わったこと

設定、番組選び、ダウンロード、再生までを、ブラウザーの画面で操作できるようにしたメジャーバージョンアップ。起動ファイルなどの場所も変わるため、更新する前に、下の「アップデートするときの注意」の確認が必要

これまでの利用と、要望・バグ報告・PR・スポンサーでの支援に感謝。GitHubに寄せられた要望とバグ報告は、過去に見送ったものも含めて見直し、可能な限り対応(一覧は、下の「対応した要望とバグ報告」)

- **GUIを、ブラウザーで操作する画面に一新**: Windows・Mac・Linux・Dockerで同じ画面を使えるように変更。Windows専用だった、専用のウィンドウのGUIは廃止
- **保存した番組を、ブラウザーで再生**: 検索や絞り込み、続きからの再生に加えて、視聴済みの番組だけの移動と、Netflixの視聴履歴の取り込みに対応。[Tailscale](https://tailscale.com/)と組み合わせると、iPadやスマートフォンからも、外出先でも視聴と操作が可能
- **AIとの連携**: ClaudeやChatGPTなどのAIから、状況の確認、番組探し、ダウンロードの開始に加えて、場面さがし、あらすじ、番組の目次、字幕の翻訳、片付けや設定の相談などが可能
- **設定ファイルを編集せずに、使い始めることが可能**: フォルダの指定、動作の診断、番組選びまでを、初回起動時に画面で案内。マイページの番組に使う認証情報も、Chrome拡張機能なしで取得
- **準備の手間を削減**: Mac・Linux(32ビットを除く)で、Pythonとpycryptodomexのインストールが不要。動かない原因と直し方を表示する診断と、質問のときに貼る情報を集める「困ったときは」も追加
- **ダウンロードを高速化**: 番組探しと字幕の確認にかかる時間を短縮し、配信終了が近い番組から順にダウンロード
- **ダウンロードする番組を、より細かく選択**: キーワードとジャンルの組み合わせ、本編ではない番組(種類ごと)と再配信の除外、見つからなくなったキーワードの整理に対応。番組の多いタグ、新着、まもなく配信終了の番組も、件数の上限なしで対象
- **番組ファイルと履歴を失う問題を修正**: 正常な番組ファイルの削除、ダウンロード履歴の破損、同じ番組の二重ダウンロードなど、v3.4.9までの不具合を多数修正
- **ファイルの場所と名前を変更**: コマンドで使う起動ファイルを`cui`フォルダに、ffmpegとyt-dlpをOSごとのフォルダに移動

### 4.0.0 アップデートするときの注意

- v3.xからv4.0.0への更新は、利用者が選んだ場合だけ進めるように変更。`update_tverrec`を実行すると、変わる点を表示し、`yes`と入力した場合だけ更新(入力できないタスクスケジューラなどからの実行では、更新せずに終了)。元のバージョンに自動で戻す機能はないため、必要に応じて、更新する前にTVerRecのフォルダのコピーを推奨(設定と履歴だけは、更新のたびに`backup`フォルダへ自動で保存)
- Windowsの、専用のウィンドウのGUIを廃止。`win/TVerRec.cmd`で、ブラウザーで操作するGUIを起動するように変更。設定、キーワード、ダウンロードリスト、ダウンロード履歴は、そのまま引き継ぎ
- 専用のウィンドウの設定画面(`win/Setting.cmd`)を廃止。設定は、ブラウザーで操作するGUIの設定画面で変更可能
- 使わなくなった古いファイル(廃止したGUIのファイル、移動前の起動ファイルなど)は、アップデート時に自動で削除
- コマンドで使う起動ファイル(`start_tverrec`、`stop_tverrec`、`a.download_bulk`～`d.move_video`、`x.generate_list`～`z.download_single`)を、`win`・`unix`フォルダの中の`cui`フォルダに移動。ショートカット、タスクスケジューラ、cronなどに登録している場合は、新しい場所への変更が必要
- 番組名に含まれる`$`とバッククォートを、ファイル名・フォルダ名では全角(`＄`、`｀`)に置き換えるように変更
- 移動先の不要ファイルの削除(`$script:cleanupSaveBaseDir`)が有効な場合に、v3.4.6から止まっていた`*.jpg`・`*.webp`・`*.srt`・`*.vtt`などの削除を再開
- ループ処理の間隔の設定を、秒で指定する`$script:loopCycle`から、分で指定する`$script:loopIntervalMin`に変更(既定は`60`)。`user_setting.ps1`に書かれた秒の設定は、アップデート時に分に書き換え(1分未満の端数は切り上げ)。書き換えていない場合も、秒の設定のまま使用可能
- ffmpegとyt-dlpの置き場所を、`bin`の直下から`bin/<OS>-<アーキテクチャ>`に変更。使用中のものは、起動時に自動で移動
- 無限一括ダウンロードのPIDファイルの置き場所を、`win`・`unix`フォルダから`log`フォルダに変更。古いバージョンで起動したままのものも、`stop_tverrec`で停止可能
- ダウンロード対象外リスト(`ignore.conf`)の`[`と`]`を、ただの文字として扱うように変更(ワイルドカードとして使えるのは、`*`と`?`のみ) ([Issue #190](https://github.com/dongaba/TVerRec/issues/190))

### 4.0.0 Added

- ブラウザーで操作するGUI
  - Windows・Mac・Linuxで使えるGUIを追加。各処理の実行と強制停止、実行ログの表示、設定、各ファイルの編集に対応。起動ファイルは、Windowsは`win/TVerRec.cmd`、Macは`unix/TVerRec.command`、Linuxは`unix/TVerRec.sh`(はじめは、TVerRecを起動したPCのブラウザーからのみ利用可能)
  - 初回起動時に、フォルダの指定、診断、試しに1本ダウンロード、番組選びの順に案内する機能を追加(フォルダの初期値は、おすすめの場所)
  - ダウンロードする番組を、番組名の検索、TVerのページのURL、ジャンルや放送局の一覧、TVerのお気に入り(`mypage/favorite`)から選べる画面を追加(`keyword.conf`の直接の編集は不要)
  - マイページの番組のダウンロードに使う認証情報を、TVerのページから受け取る「TVerと連携」を追加(Chrome拡張機能は不要。SafariやFirefoxにも対応)
  - ダウンロードリストとダウンロード履歴を表で表示し、絞り込みと並べ替えができる画面を追加。リストは編集も可能(保存前の内容は`list.csv.bak`に退避)
  - ダウンロードリストの表に、番組をダウンロードせずに履歴に移す「履歴に移す」ボタンを追加。履歴に残っている間は、リスト作成と一括ダウンロードの対象外 ([Issue #311](https://github.com/dongaba/TVerRec/issues/311)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-18534218)、[Issue #330](https://github.com/dongaba/TVerRec/issues/330))
  - キーワード、ダウンロード対象外リスト、ユーザー設定ファイルの編集画面で、コメントを色分けして表示する機能を追加
  - 実行ログに、スクロールを止めるボタン、最新行へ移動するボタン、コピーするボタンを追加
  - 処理の実行中に、今の段階の名前、何件目か、残り時間と終了見込みの時刻を表示する機能を追加(見込みは、これまでの速さから計算した目安)。ループ実行の待ち時間には、次に開始する時刻を表示
  - 実行中のyt-dlpとffmpegを、親子関係、番組名、経過時間と一緒に表示する「実行中のプロセス」を追加(開いている間だけ、3秒ごとに更新)。横幅が広い画面では、実行ログの右に並べるか、上に置くかを選択可能
  - 画面の上に「ダウンロード」「番組を見る」「統計」のタブを追加。いつでも切り替えられ、再生中にほかのタブへ移ると一時停止し、戻ると続きから再生可能
  - メイン画面の左のメニューを、アイコンだけの細い形にたたむ機能を追加(たたんだままでも、処理やクイックリンクを選べる)。iPadの縦向きなどの幅の狭い画面では、アイコンを横に並べた帯にたたみ、実行ログの場所を広く表示
  - 週ごとの本数、キーワード・番組・放送局ごとの本数、検証の結果などを表示する、ダウンロードの統計の画面を追加(記録は`db/download_stats.csv`に保存し、外部への送信はなし)
  - 保存した番組をブラウザーで再生する「番組を見る」画面を追加。早送り、ほかの端末で見た続きからの再生、番組名と説明文での検索、見た状態・放送年・長さなどでの絞り込みに対応(TS形式のファイルは再生不可)
  - 「番組を見る」画面の一覧に、保存先のフォルダの構成のとおりに並べる「フォルダ」を追加。フォルダごとにたたむことができ、番組のあるフォルダの場所も表示
  - 「番組を見る」画面に、番組の一覧を最初から作り直す「作り直す」ボタンを追加。作り直している間も、番組の選択と再生が可能(見た記録は維持。番組の追加や削除だけなら、「一覧を更新」で反映)
  - Netflixで見た番組と同じ番組を、保存した番組から探して、まとめて視聴済みにする機能を追加。「番組を見る」の「Netflixの履歴を取り込む」で、Netflixから保存した視聴履歴(CSVファイル)を選択(ファイルはブラウザーの中だけで読み、外部への送信はなし)
  - 視聴済みの番組だけを選んで、ダウンロード先から移動先へ移す機能を追加。「番組を見る」の「視聴済みを移動する」で、番組と、移動元・移動先の場所を確かめてから移動し、移動中は本数、容量、残り時間を、どの画面を開いていても表示(移動が終わるまで、TVerRecの終了と自動の電源オフはできない。いまの1本が終わったところで、止めることも可能。移動先に同じ名前のフォルダがなければ、置く場所を選んで作成。同じ名前のファイルがある番組と、検証が終わっていない番組は移動しない)
  - iPadやスマートフォンなどのほかの端末から、GUIの操作と番組の再生ができる機能を追加。「番組を見る」の「ほかの端末で開く」で使えるようにし、開いてよい端末を1台ずつ許可。端末ごとに「番組を見る」「AIとつなぐ」「操作と設定」から許可する内容を選べ、あとから変更も可能。TVerの認証情報は隠して表示し、隠したまま設定を保存しても、元の値を維持(自分の端末どうしを安全につなぐ別のアプリ[Tailscale](https://tailscale.com/)が必要。家のLANやインターネットには非公開。既定は無効)
  - ほかの端末やAIが、いまつないでいるかどうかを確認できる画面を追加。上の帯の「接続中」に数を表示し、押すと、端末の名前、見ている番組、AIの最後の操作を表示。許可を待っている端末があるときは、「許可待ち」に変えて表示
  - ClaudeやChatGPTなどのAIとつなぐ窓口(MCP)を追加。状況、空き容量、警告とエラー、保存した番組、ダウンロードの記録、統計、診断の確認と、TVerの番組の検索、キーワードの追加・無効化、ダウンロードの開始・停止を、AIに頼むことが可能。つなぎ方は「AIとつなぐ」に表示し、Claudeのデスクトップアプリには、開いてインストールするだけでつながるファイル(`TVerRec.mcpb`)を用意。ほかの端末のAIは、ClaudeやMuseなどの種類を選ぶと、そのまま使える設定を表示し、その端末に「AIとつなぐ」を許可した場合だけ利用可能(番組の移動は不可)
  - 上の窓口から、AIに次のことも頼める機能を追加
    - 番組を1本だけ選んで保存(ほかの番組のダウンロード中は、いまの番組の次に開始)
    - 配信がもうすぐ終わるのに、まだ保存していない番組の確認
    - 保存した番組の字幕から、言葉が出てくる場面を検索し、番組と時刻を表示(TVerの字幕が付いた番組のみ。字幕は`db/subtitle_index.tsv`と`db/subtitle_index.bin`に保存)
    - 見終わった番組や容量の大きい番組から、消す候補を提案。1本も見ていない番組や番宣から、ダウンロード対象外リストに加える候補を提案。どちらも、TVerRecの画面の「AIからの提案」で確認するまで、変更なし
    - 保存した番組の字幕を読んで、前回までのあらすじをまとめる、番組の目次を作る(TVerの字幕が付いた番組のみ)。目次は「番組を見る」に表示し、選んだ場面へ移動(`db/chapters.tsv`に保存)
    - いま「番組を見る」で見ている番組について質問。見ている位置までの字幕だけをAIに渡すので、先の内容は伝えない
    - 見る番組を選んで並べた「見るリスト」を「番組を見る」に表示し、順番に続けて再生(`db/watch_list.json`に保存)
    - 見どころの場面を選んで「番組を見る」に表示し、その場面だけを続けて再生(TVerの字幕が付いた番組のみ。`db/highlights.tsv`に保存)
    - 番組の字幕を、ほかの言語に翻訳して「番組を見る」に表示(TVerの字幕が付いた番組のみ。`db/translations`に保存)
    - シリーズの話数から、保存していない回を確認
    - 途中まで見た番組、見ているシリーズの次の回、まだ見ていない番組から、長さや内容に合う番組を提案。見た記録と保存の記録から、好みの傾向も確認
    - 設定の確認と、変更の提案。提案は「AIからの提案」で確認するまで、変更なし。認証情報、フォルダの場所、自由に書ける項目の内容は、AIに渡さない。番組を消す設定と、更新を止める設定は、提案の対象外
  - キーワードの画面に、最後の検索で番組が見つからなかったキーワードと、いつから見つからないかを表示し、選んで外せる欄を追加(自動では外さない。記録は`db/keyword_missing.csv`に保存) ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-5078202)、[関連する投稿](https://github.com/dongaba/TVerRec/discussions/13#discussioncomment-12818170))
  - TVerの番組・タレント・エピソードのページで押すと、その番組をキーワードの画面に追加できるブックマークを追加。エピソードのページから追加した場合は、その回だけのダウンロードも可能 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-4477334))
  - メイン画面に、実行中の処理(ループ実行は、今の1周)が終わったらPCの電源を切る「電源を切る」を追加。切る前に60秒の猶予があり、取り消しも可能(Dockerを除く) ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-6651072))
  - 配色を、OSに合わせる・ライト・ダークから選べる設定を追加
  - ブラウザーを閉じた後にもう一度起動すると、起動中の画面を開き直す機能を追加(アップデート後などに起動し直す場合は、画面の「終了」ボタンで終了してから起動)
  - 画面の「終了」ボタンで終了すると、ブラウザーのタブも自動で閉じる機能を追加(ブラウザーが閉じることを許さない場合は、タブを閉じてよいことを表示)
  - 画面がブラウザーに表示されたら、起動したウィンドウ(コマンドプロンプトやターミナル)を最小化する設定`$script:guiMinimizeWindow`を追加(WindowsとMacのみ)。既定は最小化する(`$true`)。起動に失敗した場合は、開いたまま
  - 起動時に無限一括ダウンロードを自動で始めるオプション`-StartLoop`を追加(例: `TVerRec.cmd -StartLoop`。PCの起動時の自動実行に利用可能)。エラーで止まった場合は、1分後に再開
  - 起動時に「ループ実行」を自動で始めるPCを、設定画面から選べる設定`$script:guiStartLoop`を追加。選んだPCだけで始まるので、同じ設定ファイルを複数のPCで使っていても、ほかのPCでは始まらない。既定は始めない
  - TVerの仕様の変更で急に動かなくなったときなどに、TVerRecの運営からのお知らせを、GUIの画面の上と、コマンドの起動時に表示する機能を追加。GitHubに置いたお知らせを、起動時と3時間ごとに確認(文字とリンクのみ。読めなくても処理は継続)。確認を止める設定`$script:disableCheckNotice`も追加。既定は確認する(`$false`)
  - TVerRecの新しいバージョンが公開されると、GUIの画面の上にも、更新の方法とリリースへのリンクを自動で表示する機能を追加。閉じると、次の新しいバージョンまで非表示
  - エラーが出たときに、原因を調べるための情報を集めて質問できる「困ったときは」を追加。診断の結果、変えている設定、最近の警告・エラーと実行ログをまとめて表示し、コピーとファイルへの保存に対応(ユーザー名、フォルダの場所、認証情報、プロキシは伏せて表示。自動での送信はなし)
- Docker
  - コンテナで、ブラウザーで操作するGUIを使う機能を追加(無限一括ダウンロードは、従来どおり自動で開始)。GUIを使う場合は、`docker-compose.yaml`に`ports`の`127.0.0.1:8765:8765`を追加し、`docker logs`に表示されるURLを、Dockerを動かしているPCのブラウザーで表示(`ports`を追加しない場合は、従来どおりダウンロードのみ)
- 準備と診断
  - TVerRecを動かす準備ができているかを確認し、問題の直し方を表示する診断(`win/diagnose.cmd`、`unix/diagnose.sh`)を追加。結果は、個人の情報を伏せて、GitHubのIssueなどに貼れる形でも表示。変えている設定と、最近の警告・エラー・実行ログも含め、`log/support_report.txt`にも保存
  - Mac・LinuxでGUIを起動するときに、PowerShellの有無を確認し、ない場合に入れ方を表示する機能を追加。HomebrewのあるMacと、Debian・Ubuntu系のLinuxでは、確認後のインストールにも対応
  - リリースに、使うだけなら不要なファイルを除いた配布用のzipを追加
  - アップデートの前に、設定や履歴の入った`conf`フォルダと`db`フォルダを、まるごと`backup`フォルダのzipに自動で保存する機能を追加(新しい5件を保存。保存できない場合は、アップデートを中止)。zipには認証情報も含まれるため、ほかの人に渡さないよう注意 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/1#discussioncomment-4602010)、[関連する投稿](https://github.com/dongaba/TVerRec/discussions/69#discussioncomment-8574945))
- ダウンロードと整理
  - ダウンロードリストの配信終了日時を過ぎた番組をスキップする設定`$script:skipEndedEpisodeInList`を追加。既定はスキップしない(`$false`) ([Issue #327](https://github.com/dongaba/TVerRec/issues/327))
  - 番組移動で、移動先に字幕付きの同名のファイルがある場合に、字幕のない移動元のファイルを削除する設定`$script:deleteSubtitleLessOnMove`を追加。既定は削除しない(`$false`) ([Issue #312](https://github.com/dongaba/TVerRec/issues/312))
  - 同じ番組名のドラマとアニメなどで、移動先に同じ名前のフォルダが複数ある場合に、番組のジャンルで移動先を選ぶ設定`$script:moveDirByGenre`を追加(例: `アニメ=Anime;ドラマ=Drama`)。既定は指定なし(従来どおり、移動せずに警告を表示) ([Issue #314](https://github.com/dongaba/TVerRec/issues/314)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-13819317))
  - 字幕を、番組ファイルとは別の字幕ファイル(`.srt`)としても保存する設定`$script:saveSubtitleFile`を追加。既定は保存しない(`$false`)。番組移動では、番組ファイルと一緒に移動 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-19443202))
  - 動画の中の題名を、拡張子を除いたファイル名に合わせる設定`$script:embedFileNameAsTitle`を追加。既定は合わせない(`$false`)。長くてファイル名が省略される番組でも、題名は省略しない ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-6711853)、[関連する投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-11653785))
  - 動画の中のコメントに、番組ページのURLを書き込まない設定`$script:embedWithoutPageUrl`を追加。既定は書き込む(`$false`) ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-6711853))
  - 保存済みの番組の、表示時間が0秒で表示されない字幕をまとめて直す処理を追加(GUIのボタンと、`cui/e.repair_subtitle`) ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-19407026))
  - 予告、番宣、ダイジェスト、解説放送版など、本編ではない番組を、一括ダウンロードとリスト作成の対象から外す設定`$script:skipNonMainEpisode`を追加。外す種類を、予告(`trailer`)、PR・CM(`pr`)、番宣(`promo`)、ダイジェスト(`digest`)、解説放送(`audiodesc`)、手話(`sign`)、スマホ用(`mobile`)から選択(例: `'audiodesc,sign'`。`$true`はすべて)。番組名のかっこの中の言葉で判定し、判定に使う言葉は設定画面に表示。既定は外さない(`$false`) ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-17805556)、[関連する投稿](https://github.com/dongaba/TVerRec/discussions/13#discussioncomment-15467649)、[関連する投稿](https://github.com/dongaba/TVerRec/discussions/13#discussioncomment-20947500))
  - 保存済みの話が、放送日を変えて再配信されたときに、ダウンロードの対象から外す設定`$script:skipRebroadcastEpisode`を追加。シリーズ、シーズン、話数、題名で判定し、保存した番組の一覧は`db/saved_episode.csv`に保存。既定は外さない(`$false`) ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-6711845)、[関連する投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-9997073)、[Issue #190](https://github.com/dongaba/TVerRec/issues/190#issuecomment-6407607698))
  - キーワードに、ジャンルの条件を付ける機能を追加。`刑事 genre:ドラマ`でドラマだけ、`刑事 -genre:報道`で報道以外を、一括ダウンロードとリスト作成の対象にする ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-4475968))
  - 不要ファイル削除や、AIの片付けの提案などで削除する番組や画像、字幕を、すぐに消さずに、指定した日数だけ退避用のフォルダ(`.tverrec_trash`)に残す設定`$script:trashRetentionDays`を追加。既定は残さない(`0`) ([Issue #201](https://github.com/dongaba/TVerRec/issues/201))
  - `z.download_single`に番組のURLを付けて実行すると、入力を待たずにダウンロードする機能を追加(Windowsでは7件まで) ([元の投稿](https://github.com/dongaba/TVerRec/discussions/13#discussioncomment-13192330))
  - 個別ダウンロードがすべて終わったことを、OSの通知で知らせる機能を追加 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/13#discussioncomment-12711639))
  - 処理をしている間、PCが自動でスリープしないようにする設定`$script:preventSleep`を追加。既定は無効(`$false`) ([元の投稿](https://github.com/dongaba/TVerRec/discussions/13#discussioncomment-13116472))
  - 実行ログを`log`フォルダのファイルに保存する設定`$script:saveExecLog`と、残す日数の設定`$script:execLogRetentionDays`(既定は30日)を追加。既定は保存しない(`$false`) ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-7741160))
  - 起動時のTVerRecの新しいバージョンの確認を止める設定`$script:disableCheckTVerRecUpdate`を追加。VPNなどでGitHubにつながりにくく、起動に時間がかかる場合に使用。既定は確認する(`$false`) ([元の投稿](https://github.com/dongaba/TVerRec/discussions/216#discussioncomment-12636087))
  - 起動時のPowerShellの新しいバージョンの確認を止める設定(`$script:disableCheckPowerShellUpdate`)を、GUIの設定画面に追加
  - キーワードサンプルファイルに、ニュースのジャンルと放送局のtagを追加

### 4.0.0 Changed

- ダウンロード
  - 一括ダウンロードとリストダウンロードで、配信終了が近い番組から順にダウンロードするように変更
  - 字幕なしで保存済みの番組の字幕の確認(`$script:redownloadWhenSubtitleAdded`)を、新しい番組のダウンロードの後に行うように変更。画面の進み具合も、ダウンロードと字幕の確認を分けて表示
  - 一括ダウンロード、リスト作成、不要ファイル削除を高速化(履歴・ダウンロード対象外リスト・検索結果の使い回し、番組情報の並列取得、ダウンロードの空きを確認する間隔の短縮)
  - キーワードの`series/`などで、シリーズの番組をまとめて取得するように変更(TVerへの通信を約半分に削減。取得できない場合は、シーズンごとに取得)
  - キーワードの`tag/`で、番組が1,000件を超えるタグでも、すべての番組を対象にするように変更。これまでは、新しい順に1,000件までが対象
  - キーワードの`new/`(新着)と`end/`(まもなく配信終了)で、すべての番組を対象にするように変更。これまでは、100件までが対象
  - キーワードのサンプル(`keyword.sample.conf`)に、地方局などの放送局のタグと名作ドラマのタグを追加
  - 番組情報を、TVerの新しいAPIから取得するように変更(取得できない場合は、従来のAPIを使用)
  - 字幕の有無を、番組情報から判定するように変更(yt-dlpの起動が不要になり、番組情報をまとめて並列で取得するため、字幕の追加の確認を高速化) ([Discussion #12](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-20877154))
  - 字幕の追加の確認で、TVerの字幕がある番組の一覧を使うように変更(番組を1件ずつ確認せずに済むため、TVerへの通信を大幅に削減。対象が20本以下の場合と、一覧を取得できない場合は、番組情報で確認) ([Discussion #12](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-20877154))
  - TVerへの問い合わせに付ける日本のIPアドレスの一覧(`resources/geoip/jp.csv`)を最新の割り当てに更新し、海外で使われている範囲を除外
- ffmpeg・yt-dlp
  - ffmpegとyt-dlpの置き場所を、OSとアーキテクチャごとに分けるように変更(TVerRecのフォルダを複数のOSで共有した場合の上書きを防止) ([PR #329](https://github.com/dongaba/TVerRec/pull/329))
  - macOS・Linuxで、Pythonを内蔵したyt-dlpを使うように変更。Pythonとpycryptodomexのインストールは不要(32ビットのLinuxを除く) ([Issue #307](https://github.com/dongaba/TVerRec/issues/307)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/292#discussioncomment-17460115))
  - `ytdl-patched`のサポートを終了(2024年9月から更新がないため)。設定していた場合は、自動で`yt-dlp`に切り替え
  - ffmpegとyt-dlpの更新で、起動を確認できたものだけを入れ替えるように変更(更新に失敗した場合は、使用中のものを維持)
- 表示と説明
  - ロゴとアイコンを変更(テレビと録画の赤い丸)。コマンドで実行したときのロゴにも色を追加
  - 無限一括ダウンロードの待ち時間に、残り時間(`1時間5分`のような形)と、次に始める時刻を、1分ごとに表示するように変更(これまでは、100秒ごとに残りの秒数を表示)
  - 各処理の開始日時と終了日時を表示するように変更 ([Issue #288](https://github.com/dongaba/TVerRec/issues/288)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-13963474)、[関連する投稿](https://github.com/dongaba/TVerRec/discussions/320#discussioncomment-19405520))
  - 字幕の再確認の対象がある場合に、新規のダウンロードの対象と分けて件数を表示するように変更
  - 整合性チェックで、番組ファイルがない場合は「ファイルが見つかりません」と表示し、ファイルが壊れている場合と区別するように変更。保存先のフォルダにアクセスできない場合は、チェックを中断 ([Discussion #320](https://github.com/dongaba/TVerRec/discussions/320#discussioncomment-20875983))
  - 設定やツールの不備で終了するときに、確認する場所・直し方・Wikiのリンクを表示するように変更
  - PowerShellの新しいバージョンの案内に、入れ方に合わせた更新のコマンドを表示するように変更 ([Issue #313](https://github.com/dongaba/TVerRec/issues/313)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-14643351))
  - Windowsで、yt-dlpとffmpegのウィンドウを最小化で開くとき(`$script:windowShowStyle`が`Minimized`。既定値)に、入力中のウィンドウからフォーカスを移さないように変更 ([Issue #299](https://github.com/dongaba/TVerRec/issues/299)、[同じ内容の要望](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-14853999))
  - 設定の説明に、既定値と、整合性チェックのハードウェアアクセラレーション・簡素化の注意点を追記
  - ダウンロードした番組のリネームに失敗した場合に、原因をログに残すように変更
  - 利用状況の統計で送信する内容に、タイムゾーンの名前(`Asia/Tokyo`など)を追加
  - 番組検索のエラーの警告に失敗したAPIのURLを、ファイルの削除のときに削除するファイル名を、履歴の更新の失敗の警告に原因を表示するように変更
- 起動と設定
  - Windowsの、専用のウィンドウのGUI(`src/gui/gui_main.ps1`、`src/gui/gui_setting.ps1`、`resources/xaml`、`resources/b64`)と、このGUIだけで使っていた設定`$script:guiRefreshIntervalMs`(GUIの更新間隔)を廃止
  - 設定ファイルの後ろの行にも同じ項目が書かれていて、GUIで保存した値が使われない場合に、設定画面で項目と行番号を知らせるように変更
  - 設定画面の説明を、短い段落と箇条書きに書き直し、くわしい説明があるWikiのページへのリンクを追加。分類ごとに、すべての説明をまとめて開く・たたむボタンも追加
  - Windowsで、PowerShellをインストールした後、起動し直さずに、続けて処理を始めるように変更(`update_tverrec.cmd`を除く)。インストールの案内に、英語の表示を追加
  - Mac・Linuxで、`update_tverrec.sh`をダブルクリックなどで実行した場合に、結果を読めるように、Enterを押すまで端末を閉じないように変更。シェルから実行した場合は、これまでどおりすぐに終了 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/209#discussioncomment-12583613))
  - 空白を含むパスのフォルダに置いても使えるように変更
  - Chrome拡張機能「TVerRec Assistant」をv0.2.1に更新。認証情報を、通信からではなく、開いているTVerのページから取得するように変更
  - デバッグ用コンソールの起動ファイル(`win/debug_console.cmd`、`unix/debug_console.sh`)と、使われていないスクリプトを削除

### 4.0.0 Fixed

- 番組ファイルやデータが失われる問題
  - ffprobe・ffmpegを起動できない場合に、整合性チェックが正常な番組ファイルを削除する問題を修正(次回の実行で再チェック) ([PR #329](https://github.com/dongaba/TVerRec/pull/329))
  - ffmpegの出力が30行を超えただけで、整合性チェックが正常な番組ファイルを削除する問題を修正(合否は、ffmpegの終了コードのみで判定)
  - 処理を強制停止したときに、ダウンロード履歴が途中で切れることがある問題を修正(直前の履歴は`history.csv.bak`に退避。v3.4.9で重複の削除に取り入れた保存方法を、履歴のほかの更新にも適用) ([PR #304](https://github.com/dongaba/TVerRec/pull/304))
  - ダウンロード履歴を読み込めない場合に、すべての番組を未ダウンロードとして扱う恐れがある問題を修正(エラーを表示して中断)
  - ダウンロード対象外リストを読み込めない場合に、登録済みの番組がすべて消えることがある問題を修正
  - ダウンロード対象外リストに`[字]`のような行があると、不要ファイル削除が、名前に「字」を含む無関係な番組のフォルダまで削除する問題を修正
  - ダウンロード対象外リストの`regex:\d`と`regex:\D`のように、大文字と小文字だけが違う行の片方が消える問題を修正 ([Issue #190](https://github.com/dongaba/TVerRec/issues/190))
  - 共有フォルダなどで、ダウンロード履歴とダウンロード対象外リストを更新できないことがある問題への対策として、ファイルを置き換えられない場合は、内容をコピーして保存するように変更 ([Discussion #320](https://github.com/dongaba/TVerRec/discussions/320#discussioncomment-19543220))
  - 他のPCなどが履歴を開いていると、履歴の追記に失敗することがある問題を修正(間隔をあけて再試行)
- ダウンロード
  - macOSで、ffmpeg 9.0以降に更新するとダウンロードできず、整合性チェックがNGになることがある問題を修正 ([Issue #308](https://github.com/dongaba/TVerRec/issues/308)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/292#discussioncomment-17899128))
  - 字幕が追加された番組の再ダウンロードで、字幕が入らない番組を、実行のたびに再ダウンロードし続ける問題を修正(再ダウンロードは、1番組につき1回のみ) ([Issue #312](https://github.com/dongaba/TVerRec/issues/312))
  - 複数のPCなどで同時に実行すると、同じ番組を二重にダウンロードすることがある問題を修正
  - 帯域制限(`$script:rateLimit`)に小さい値を設定すると、設定より何倍も速くなる問題を修正
  - Windowsで、ダウンロード先や作業ディレクトリが`D:`のようなドライブ名だけの場合に、正しく扱えない問題を修正
  - ダウンロードを止める時間帯に23時台を含めると、約24時間後まで待ち続ける問題を修正
  - 無限一括ダウンロードの待機時間(`$script:loopCycle`)の、100秒未満の分を待っていなかった問題を修正
  - キーワードの番組が0件の場合や、キーワードに`series/`のようにIDのない行がある場合に、処理全体が止まることがある問題を修正
  - 字下げした`#`の行を、コメントではなくキーワードとして扱う問題を修正
  - macOSで、ダウンロード先の空き容量を実際の2倍と判定する問題を修正
- ファイル名と移動・削除
  - macOSの共有フォルダ(SMB)で、濁点・半濁点の付いた名前の番組のダウンロード・整合性チェック・移動・削除に失敗する問題を修正
  - 番組名に`$`・`[`・`]`・絵文字・半角カタカナの濁点を含む場合に、リネームやファイルの検索に失敗したり、名前が正しく変換されなかったりする問題を修正
  - 番組名の`【再】`などの短い注釈まで削除することがある問題を修正
  - ファイル名に使えない文字の置き換え方が、OSによって違っていた問題を修正
  - リネームに失敗したファイルのパスが文字化けし、削除できない警告が出続ける問題を修正
  - エピソードIDが11文字の番組で、リネームや移動に失敗して残ったファイルが、削除も警告もされない問題を修正
  - リネームに失敗したファイルの削除で、`episode001.mp4`のような名前の無関係なファイルまで削除する恐れがある問題を修正
  - 不要ファイル削除で、移動先の不要ファイル(`$script:cleanupSaveBaseDir`)が削除されない問題と、ダウンロード先が空の場合に途中で終了する問題を修正
  - 番組移動で、ダウンロード先のパスに`$`を含む場合や、シンボリックリンクの場合に、番組が移動されない問題を修正
  - 番組移動で、並列処理が無効で移動する番組がない場合に、空のフォルダの削除でエラーが表示され続ける問題を修正
- 整合性チェック
  - NGになった番組ファイルを削除できない場合に、同じ番組を繰り返しチェックする問題を修正(次回の実行で再チェック)
  - チェックの途中でTVerRecやPCが止まると、「チェック中」のまま残る問題を修正(6時間が過ぎたら再チェック)
  - 言語が設定されていない字幕で、表示時間が0秒の字幕を修復できない問題を修正 ([Issue #168](https://github.com/dongaba/TVerRec/issues/168))
  - 同じ秒に記録された履歴で、古いほうの結果が残ることがある問題を修正
- 起動・停止・強制終了
  - yt-dlpが、タイムアウトしても強制終了されない問題を修正。yt-dlpが起動したffmpegなども終了し、終了したことを知らせる警告を表示するように変更
  - `stop_tverrec`とyt-dlpのタイムアウトで、無関係なプログラムを終了する恐れがある問題を修正
  - macOS・Linuxで、`stop_tverrec.sh`で停止しても、yt-dlpやffmpegが動き続ける問題と、ターミナルを閉じた後などに停止できない問題を修正 ([Issue #243](https://github.com/dongaba/TVerRec/issues/243))
  - macOS・Linuxで、`stop_tverrec.sh`やタイムアウトでyt-dlpを終了すると、一時フォルダに約85MBのファイルが残る問題を修正
  - `start_tverrec`を同じPCで2回実行すると、二重に動く問題を修正
  - 終了したときに、バックグラウンドの処理が残る問題を修正
  - macOS・Linuxで、`unix`フォルダ以外から実行すると、シェルスクリプトが動かない問題を修正。エラーで終了した場合は、エラーの終了コードを返すように変更
  - TVerRecを置いたフォルダのパスに`gui`という文字が含まれると、起動時の更新確認などが行われない問題を修正
  - PowerShell 7.0・7.1で起動できない問題を修正
  - 日本のIPアドレスを確かめるサイト(ip-api.com)から応答がないと、処理を始めるたびに約5分待つ問題を修正(最長でも15秒ほどに短縮) ([Issue #277](https://github.com/dongaba/TVerRec/issues/277))
- 更新
  - アップデートで、上書きできないファイルがあっても、成功と表示していた問題を修正。配置できなかったファイルを表示し、失敗として終了するように変更(TVerRecを終了してから、もう一度アップデートすれば完了)
  - ffmpeg・yt-dlpの最新バージョンを確認できない場合に、入っていなくても「最新です」と表示する問題と、ffmpegのバージョンの表記によっては、エラーで終了する問題を修正
  - 新しいバージョンの判定を修正。バージョンの番号を、区切りごとに数値で比較するように統一(`3.10.0`のような版の変更履歴が表示されない問題、ベータ版を使っていると、同じ番号の正式版の公開が案内されない問題を解消)
- Docker
  - `docker-compose.yaml`のサンプルで、コンテナを起動できない問題を修正。時刻と表示を、日本時間・日本語に変更
- GUIと設定
  - 「処理強制停止」で処理が止まらず、GUIが固まる問題と、処理の終わりに出力した内容が、実行ログに表示されないことがある問題を、ブラウザーで操作するGUIへの置き換えで解消
  - 設定画面で、`'`・`$`・`{`・`}`を含む値を保存すると、`user_setting.ps1`を読み込めなくなる問題を修正
  - 設定画面で、`user_setting.ps1`の手で書き換えた行(引用符で囲んだ値、コメントのある行、式)を読み込んで保存すると、値が変わる問題を修正
- 利用状況の統計
  - 送信する設定値に、認証情報を書ける項目(プロキシのURL、youtube-dlの追加オプション、HTTPヘッダ)と、利用者が独自に定義した変数が含まれていた問題を修正
  - 送信する設定値の数が、Googleアナリティクスの上限を超えていた問題を修正
- その他
  - フォルダの作成やファイルの削除などに失敗しても、警告を出さずに続行する問題を修正
  - 番組情報の表示で、番組名の中の`mp4`などの文字が消える問題を修正
  - 足りないメッセージや、誤ったメッセージを修正
  - 画面と実行ログのメッセージのうち、実際の動きと違うものを修正(不要ファイル削除で古いログも削除することが書かれていない、エピソードIDが変わっていないのに「変更になりました」と出る、移動先が未設定でも「移動しています」と出る、など)。英語のメッセージも全体を見直し
  - ダウンロードリストに、ダウンロードする番組がないときの警告が表示されない問題を修正
  - 日本語以外の表示で、残り時間の単位が日本語になる問題を修正

### 4.0.0 Internal

- 大きなファイル(`tverrec_functions.ps1`、`common_functions.ps1`、`tver_functions.ps1`)を、用途別のファイルに分割(元の名前のファイルから、分割したファイルを読み込み)
- 番組のダウンロード、番組情報の取得、ffmpeg・yt-dlpの更新、設定ファイルの読み書きの処理を、テストできる関数に分けて整理
- 残り時間の計算、フォルダの削除、検証結果の履歴への書き込み、番組集めとダウンロードの繰り返し、設定項目の一覧など、複数の場所にあった同じ処理を共通化
- ブラウザー版GUIの設定画面の項目を、XAMLを使わずに定義するように変更
- ブラウザー版GUIの関数(`gui_web_functions.ps1`)とテスト(`tverrec_functions.Tests.ps1`)を、用途別のファイルに分割
- `master`・`beta`・`dev`用に分かれていたDockerfileを、1つに統合
- ソースコードの書き方(引数の名前、否定、結果の捨て方、字下げなど)を統一し、GitHub Actionsで確認する決まりを追加
- 放送局IDと放送局名の対応表(`resources/broadcaster/broadcaster.conf`)を追加。対応表にない放送局は、従来のAPIで調べて、自動で追記
- 使われていないメッセージとコードを削除
- `resources/geoip/jp.csv`を、最新の割り当て情報に更新
- 改行コードをLFにそろえる`.gitattributes`を追加(`cmd`・`bat`・`wsb`はCRLF)
- テストをPester 6に統一
- ブラウザー版GUIの画面(`resources/web`)とChrome拡張機能(`resources/crx`)の自動テスト(`test/web`)を追加し、GitHub Actionsで実行
- 処理ごとのスクリプト(`src`の直下)とブラウザー版GUIの関数(`src/gui`)も、テストのカバレッジを計測するように変更(`test/run_coverage.ps1`)
- 個別ダウンロードから、廃止したGUI用の入力ダイアログを削除
- PowerShell 7.0～7.2にない機能を使っていた箇所を修正
- GitHub Actionsの各アクションを更新し、DependabotのPRを`dev`ブランチに作成するように設定 ([PR #321](https://github.com/dongaba/TVerRec/pull/321)、[#322](https://github.com/dongaba/TVerRec/pull/322)、[#323](https://github.com/dongaba/TVerRec/pull/323)、[#324](https://github.com/dongaba/TVerRec/pull/324)、[#325](https://github.com/dongaba/TVerRec/pull/325)、[#326](https://github.com/dongaba/TVerRec/pull/326))

### 4.0.0 対応した要望とバグ報告

GitHubに寄せられた要望とバグ報告のうち、このバージョンで対応したものの一覧。詳しい内容は、上の各項目に記載

- 要望
  - 番組を選ぶ
    - ダウンロードリストの番組を、ダウンロード済みとして扱いたい: 「履歴に移す」ボタンを追加 ([Issue #311](https://github.com/dongaba/TVerRec/issues/311)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-18534218))
    - 一括ダウンロードの前に、要らない番組を外したい: ダウンロードリストを作り、要らない番組を「履歴に移す」で外す方法で対応 ([Issue #330](https://github.com/dongaba/TVerRec/issues/330))
    - 再配信された番組を、もう一度ダウンロードしたくない: `$script:skipRebroadcastEpisode`を追加 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-6711845)、[Issue #190](https://github.com/dongaba/TVerRec/issues/190#issuecomment-6407607698))
    - 予告や解説放送版などを除いて、本編だけをダウンロードしたい: `$script:skipNonMainEpisode`を追加 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-17805556)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/13#discussioncomment-15467649))
    - 解説放送版だけを外すなど、外す種類を選びたい: `$script:skipNonMainEpisode`で、7種類から選べるように変更 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/13#discussioncomment-20947500))
    - キーワードを、特定のジャンルに絞りたい: `genre:`の条件を追加 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-4475968))
    - 番組が見つからなくなったキーワードを整理したい: キーワードの画面に、選んで外せる欄を追加 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-5078202)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/13#discussioncomment-12818170))
    - TVerのページから、番組を簡単に追加したい: 「TVerRecに追加」のブックマークを追加 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-4477334))
    - 配信が終わった番組を、リストダウンロードで飛ばしたい: `$script:skipEndedEpisodeInList`を追加 ([Issue #327](https://github.com/dongaba/TVerRec/issues/327))
    - URLを書いたCMDファイルから、個別ダウンロードをしたい: `z.download_single`でURLの指定に対応 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/13#discussioncomment-13192330))
  - 保存する・整理する
    - 同じ番組名のドラマとアニメなどを、別のフォルダに分けたい: 移動先をジャンルで選ぶ`$script:moveDirByGenre`を追加 ([Issue #314](https://github.com/dongaba/TVerRec/issues/314)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-13819317))
    - 字幕付きのファイルを、字幕のないファイルで上書きしたくない: `$script:deleteSubtitleLessOnMove`を追加(ファイル名への目印の追加は見送り) ([Issue #312](https://github.com/dongaba/TVerRec/issues/312))
    - 字幕を、別のファイルでも残したい: `$script:saveSubtitleFile`を追加 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-19443202))
    - 保存済みの番組の、表示されない字幕を直したい: 字幕をまとめて直す処理を追加 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-19407026))
    - 動画の中の題名の重複や、余分な情報、URLをなくしたい: `$script:embedFileNameAsTitle`と`$script:embedWithoutPageUrl`を追加 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-6711853)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-11653785))
    - 不要ファイル削除を間違って実行しても、元に戻したい: `$script:trashRetentionDays`を追加 ([Issue #201](https://github.com/dongaba/TVerRec/issues/201))
    - アップデートの前に、設定や履歴を自動で保存したい: `backup`フォルダへの自動保存を追加 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/1#discussioncomment-4602010)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/69#discussioncomment-8574945))
  - 実行と表示
    - 処理が終わったら、PCの電源を切りたい: 「電源を切る」を追加 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-6651072))
    - 処理の途中で、PCをスリープさせたくない: `$script:preventSleep`を追加 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/13#discussioncomment-13116472))
    - 実行ログを、ファイルに残したい: `$script:saveExecLog`を追加 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-7741160))
    - 個別ダウンロードでも、通知がほしい: すべて終わったときの通知を追加 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/13#discussioncomment-12711639))
    - 処理にかかった時間が分かるように、日時を表示してほしい: 各処理の開始日時と終了日時を表示 ([Issue #288](https://github.com/dongaba/TVerRec/issues/288)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-13963474)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/320#discussioncomment-19405520))
    - 字幕の追加の確認に、時間がかかりすぎる: 確認の方法を変えて高速化 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-20877154))
    - 入力中に、ダウンロードのウィンドウへフォーカスを移さないでほしい: 最小化で開くときに、フォーカスを移さないように変更 ([Issue #299](https://github.com/dongaba/TVerRec/issues/299)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-14853999))
    - PowerShellの新しいバージョンを知らせてほしい: 案内に、入れ方に合わせた更新のコマンドを表示 ([Issue #313](https://github.com/dongaba/TVerRec/issues/313)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/12#discussioncomment-14643351))
    - VPNを使うと起動が遅いので、TVerRecの更新の確認を止めたい: `$script:disableCheckTVerRecUpdate`を追加 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/216#discussioncomment-12636087))
    - `update_tverrec.sh`の結果を読む前に、端末が閉じてしまう: ダブルクリックなどで実行した場合に、Enterを押すまで待つように変更 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/209#discussioncomment-12583613))
- バグ報告
  - macOSで、ffmpeg 9.0以降に更新するとダウンロードできない: 修正 ([Issue #308](https://github.com/dongaba/TVerRec/issues/308)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/292#discussioncomment-17899128))
  - macOS・Linuxで、pycryptodomexがないとダウンロードできない: Pythonを内蔵したyt-dlpに変更 ([Issue #307](https://github.com/dongaba/TVerRec/issues/307)、[元の投稿](https://github.com/dongaba/TVerRec/discussions/292#discussioncomment-17460115))
  - macOSで、「ダウンロードの終了を待機しています」から先に進まないことがある: 停止しても、yt-dlpやffmpegが動き続ける問題を修正 ([Issue #243](https://github.com/dongaba/TVerRec/issues/243))
  - ip-api.comから応答がないと、処理が止まる: 待つ時間を、最長でも15秒ほどに短縮 ([Issue #277](https://github.com/dongaba/TVerRec/issues/277))
  - 同時に表示される字幕の、一部しか表示されない: 修復できていなかった字幕も直すように修正 ([Issue #168](https://github.com/dongaba/TVerRec/issues/168))
  - `[`と`]`を含む番組名が、ダウンロード対象外リストに一致しない: ただの文字として扱うように変更 ([Issue #190](https://github.com/dongaba/TVerRec/issues/190))
  - 整合性検証で、チェックNGが多発する: 番組ファイルがない場合を、壊れている場合と分けて表示 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/320#discussioncomment-20875983))
  - ダウンロード履歴を更新できず、警告が表示される: ファイルを置き換えられない場合に、別の方法で保存するように変更 ([元の投稿](https://github.com/dongaba/TVerRec/discussions/320#discussioncomment-19543220))

## [3.4.9](https://github.com/dongaba/TVerRec/releases/tag/v3.4.9)

### 3.4.9 Added

- TVerの番組URLからエピソードIDを抽出する`Get-EpisodeIDFromURL`を追加
- TVerのtagを収集してキーワードサンプルファイルとの漏れを確認するスクリプト`dev/check_tags.ps1`を追加
- macOS/Linuxで、yt-dlpが使うPythonにpycryptodomexが導入されていない場合に、起動時に警告を表示する`Test-YtdlCryptoModule`を追加 #307
- ダウンロード対象外リスト(`ignore.conf`)で、行頭に`regex:`を付けた行を正規表現として扱えるように`Test-IgnoreMatch`を追加(`regex:`で始まらない行の動作は従来どおり) #190
- 番組移動時に、移動先のファイルに字幕があり、移動元のファイルに字幕がない場合は、字幕が失われるため上書きしないように変更(`$script:moveConflictAction`が`Overwrite`の場合。字幕の有無の確認にffprobeを使用) #312
- 番組移動時に移動先に同名のファイルがある場合の動作を選べる設定`$script:moveConflictAction`(Overwrite/Skip/Rename)を追加。既定は従来どおりの上書き(Overwrite) #230
- GUIの更新間隔(ミリ秒)を設定ファイルとGUI設定画面から指定できる`$script:guiRefreshIntervalMs`と、`Get-GuiRefreshInterval`を追加。#306で100msに変更された既定値は10msに戻し、CPU使用率が気になる場合は100などを指定できるようにした
- 起動時にPowerShellの新しいバージョンが公開されている場合に案内を表示(自動更新は行わない)。GitHubへの問い合わせは24時間に1回で、`$script:disableCheckPowerShellUpdate`で無効化可能(#313)
- 字幕なしでダウンロードした番組に字幕が追加された場合に、再ダウンロードして上書きする機能を追加(`$script:redownloadWhenSubtitleAdded`、既定は無効)。ダウンロード履歴(`history.csv`)に字幕の有無を記録する`subtitle`列を追加(#312)
- ダウンロードフォルダに残ったリネームに失敗したファイルを、削除するか残すかを選べる設定`$script:deleteUnrenamedFile`を追加。既定は従来どおり削除(`$true`)。`$false`の場合は削除せず、残したファイルを警告として表示する。あわせて、削除中のメッセージは削除する設定のときだけ表示するように変更 #297
- ダウンロードしたファイルにサムネイルを埋め込むかを選べる設定`$script:embedThumbnail`を追加。既定は従来どおり埋め込む(`$true`) #315
- ダウンロード作業ディレクトリがダウンロード先ディレクトリと同じ、またはダウンロード先を含むフォルダの場合、不要ファイル削除でダウンロード済みのファイルを消す恐れがあるため、起動時にエラーで終了するように変更(#315)
- 埋め込み字幕のうち、表示時間が0秒になって表示されない字幕(同時刻に始まる2行表示の字幕の1つ目)を、整合性チェック時に自動で修復する`Merge-ZeroDurationSubtitle`と`Repair-SubtitleTiming`を追加(`$script:embedSubtitle`が有効な場合のみ。修復に失敗した場合は元のファイルをそのまま使用) #168

### 3.4.9 Changed

- ffprobeを必須のコンポーネントとして、起動時に存在を確認するように変更(従来は`$script:simplifiedValidation`が有効な場合のみ。字幕の有無の確認に使用するため)(#312)
- ダウンロード履歴(`history.csv`)のレイアウトを変更し、字幕の有無を記録する`subtitle`列を追加(`history.sample.csv`も同様)。`update_tverrec.ps1`による更新時、または起動時に自動で追加される。**履歴ファイルを複数のPCで共有している環境では、すべてのTVerRecをv3.4.9以降にすること**(古いバージョンは列が増えた履歴ファイルに追記できず、ダウンロードがスキップされる)(#312)
- キーワードサンプルファイルに不足していたジャンル(13件)、放送局(23件)、ランキング(6件)を追加し、重複していたtagを整理
- Dockerのベースイメージをサポート終了済みのubuntu:25.04からubuntu:24.04(LTS)に変更(あわせて`libicu76`を`libicu74`に変更) #293
- `tver_functions.Test.ps1`を現行の関数構成に合わせて全面的に書き直し(モックテストと実接続テストを分離)
- `common_functions.Test.ps1`、`initialize.Test.ps1`、`tverrec_functions.Test.ps1`を現行の仕様に合わせて修正
  - `user_setting.ps1`がない環境(クローン直後やCI)でもテストを実行できるように変更
  - テストを配置したパスに`test`や`src`などの文字列が含まれていてもテスト対象を正しく読み込めるように変更
- `master`ブランチの修正(#272、#273、#275、Dependabotによる更新)を取り込み
- ファイルロックの取得待ちに60秒の上限を設け、`Lock-File`が失敗理由(`errorMessage`)を返すように変更(`Wait-FileLock`を追加)
- ダウンロード履歴の整合性チェック(`validate_video.ps1`)で、履歴ファイルのロック待ちに`Wait-FileLock`を使用するように変更
- 設定ファイルの読み込みに失敗した場合に、例外の詳細とスタックトレースを表示するように変更 #300
- 状態を変更する関数に`SupportsShouldProcess`を追加し(PSScriptAnalyzerの`PSUseShouldProcessForStateChangingFunctions`の指摘に対応)、コメントベースヘルプ(SYNOPSISなど)がなかった関数にヘルプを追加
- `return`の後ろにあり実行されない`Remove-Variable`を削除(15か所。関数のローカル変数は関数終了時に破棄されるため動作への影響なし)
- GitHub Actionsの`actions/checkout`(#298)、`github/codeql-action`(#296)、`peter-evans/dockerhub-description`(#295)を更新

### 3.4.9 Fixed

- TVerの仕様変更により、トップページ(`toppage`)からの番組取得が例外で停止する問題を修正(`v1/callHome`→`v2/callHome`)
- トップページで`live`の後ろにあるコンテンツを取りこぼす問題を修正
- 個別ダウンロードやキーワードファイルで`?p=0`などのクエリ文字列付きURLを指定すると400 (Bad Request)になる問題を修正 #301
- カテゴリページの検索結果が取得できない問題を修正
- サイトマップの特集ページを誤ったAPIで検索し404の警告が大量に出る問題を修正
- ip-api.comに接続できない環境で起動時に無限ループする問題を修正 #277
- Windows環境でyoutube-dl/ffmpegのプロセスが1個以下のときにプロセス数が常に0と判定され、並列数制御やダウンロード完了待ちが機能しないことがある問題を修正
- `https://tver.jp/lp/episodes/...`形式のURLを個別ダウンロードやキーワードファイルで指定するとダウンロードできない問題を修正
- `Remove-File`で削除条件(`-conditions`)を指定した場合にファイルが削除されない問題を修正
- 番組名(シリーズ名)が長い場合にシリーズ名のフォルダ作成が失敗する問題を修正(フォルダ名もファイル名と同様に255バイト制限でトリミング)
- `common_functions.Test.ps1`が構文エラーで実行できなくなっていた問題を修正
- キーワードに「&」「#」を含む場合(例: `King & Prince`)に検索語が途中で切れる問題を修正(URLエンコードを追加)
- トップページ取得時に`channel`コンポーネントで「未知のコンポーネント」警告が出る問題を修正
- 日本時間のPCで配信終了日時(`endTime`)が9時間ずれて表示・記録される問題を修正
- 未知のマイページ名を指定すると警告後に例外で停止する問題を修正
- `initialize.ps1`と`initialize_child.ps1`でTVer API用HTTPヘッダーが異なっていたのを統一
- 共有フォルダ上のロックファイルを他プロセスが保持したままの場合などに「ファイルのロック解除待ち中です」が無限に表示され続ける問題を修正(タイムアウト時にロック対象のパスと理由を警告)
- 他プロセスがロックを短い間隔で取り直し続けると、ロックの取得待ちが解放の隙間に入れずタイムアウトしやすい問題を軽減(再試行間隔を100〜500ミリ秒のランダムにし、ダウンロード対象外リストの更新を一時ファイル経由の置換にして書き込み途中の内容が読まれないようにした)
- 番組移動時、移動先に同名のフォルダが複数ある場合に後から見つかったフォルダへ黙って移動していた問題を修正。判断できないため移動せず、候補を警告に表示するように変更(#314)
- 番組移動時、移動元に同名のフォルダが複数ある場合(放送局別フォルダなど)に最初の1つしか移動されなかった問題を修正(#314)
- yt-dlp/ffmpegのプロセス数を、プロセス名ではなくTVerRecが使う実行ファイルのパスで数えるように修正。TVerRec以外で動いている同名のプロセスがあると「ダウンロードの終了を待機しています」から進まなくなる問題を解消(#243)
- `Invoke-ListMatchCheck`などがURLではなくエピソードIDで照合するように修正
- ダウンロード履歴が1件だけのとき、ダウンロードリストに有効な行がないとき(ヘッダーのみ、またはすべてコメントアウト)、キーワードファイルがないときに、重複チェックや読み込みが正しく動作しない問題を修正
- 履歴の修復(`videoValidated`が失敗のレコードの削除)中に別のプロセスが追記した履歴が失われることがある問題を修正。読み込みから置換まで同じロックを保持し、一時ファイル経由で置換して直前の履歴を`.bak`に退避するようにした。全件削除でもCSVヘッダーを残す #304

## [3.4.8](https://github.com/dongaba/TVerRec/releases/tag/v3.4.8)

### 3.4.8 Added

### 3.4.8 Changed

- Dockerのベースイメージをubuntu:25.04に更新

### 3.4.8 Fixed

- Ffmpegのメジャーバージョンアップに対応 #287
- リスト作成時に対象番組が1件時にエラーとなる問題を修正 #269

## [3.4.7](https://github.com/dongaba/TVerRec/releases/tag/v3.4.7)

### 3.4.7 Added

### 3.4.7 Changed

### 3.4.7 Fixed

- 放送局ごとのフォルダや番組ごとのフォルダを作成しない設定だとダウンロードに失敗する不具合を修正 #264

## [3.4.6](https://github.com/dongaba/TVerRec/releases/tag/v3.4.6)

### 3.4.6 Added

- デバッグモードの追加
- コメントベースヘルプの追加(AIにお任せ)

### 3.4.6 Changed

- 作業ディレクトリをTVerRec専用で使わない人がいるようなので、不要ファイル削除の処理を変更
- ファイル名、ディレクトリ名のクリーニングロジックを変更(代替文字が連続する場合に1つだけに)
- キーワードからのリンク抽出を終えてからダウンロードやリスト作成を実行するように変更

### 3.4.6 Fixed

- 番組ごとのディレクトリ配下にダウンロードファイルを保存「しない」設定をすると動画のない空のフォルダが作成される不具合を修正 #256
- フリーワード検索が400 (Bad Request)を返す不具合を修正 #257

## [3.4.5](https://github.com/dongaba/TVerRec/releases/tag/v3.4.5)

### 3.4.5 Added

### 3.4.5 Changed

- 作業フォルダ配下のゴミ掃除時にmp4とtsファイルを削除しないように変更
  - 以前に勝手にファイルが消されたと報告があった件に対する対策になるかも?

### 3.4.5 Fixed

- フリーズしたような状態になる問題を解決したつもり #251 #252

## [3.4.4](https://github.com/dongaba/TVerRec/releases/tag/v3.4.4)

### 3.4.4 Added

### 3.4.4 Changed

### 3.4.4 Fixed

- TVerRecのアップデータの不具合を修正 #249
- `common_functions.ps1`のマージミス不具合を修正

## [3.4.3](https://github.com/dongaba/TVerRec/releases/tag/v3.4.3)

### 3.4.3 Added

- yt-dlpのフリーズ対策として、yt-dlpに対するタイムアウトを設定可能に #243
- yt-dlpのフリーズ対策として、yt-dlpに対するタイムアウトを設定するオプションをGUIに追加
- 作業フォルダとダウンロード先フォルダの容量が少ないときに処理を中断する設定オプションをGUIに追加
- Linux/Macでyt-dlpのログをlogフォルダに出力する機能を追加 #240

### 3.4.3 Changed

- 海外からVPNやProxy使ってる方向けのチューニング
- リネームに失敗したファイルを削除を高速化(`for`コマンドと`find`コマンドを使用する方式に変更)
- フォルダ名、ファイル名から`,`を削除しないように変更
- 容量不足の判定時にマウントしていないUNCパスを処理できるように変更
- ランダムIPアドレスを取得する際にホスティングIPを許容するように変更
- ダウンロード履歴ファイルを追記方式に変更(ダウンロード履歴ファイルの破損リスク低減)
- ダウンロード履歴の不整合解消時にNULL文字を含む行を削除するように変更

### 3.4.3 Fixed

- 進捗バー付きトースト(Windows環境)でメッセージが不正だった問題を修正
- 容量不足時のメッセージが表示されなかった問題を修正
- `’`をファイル名やフォルダ名に含む動画のリネーム処理がされない不具合を修正 #242

## [3.4.2](https://github.com/dongaba/TVerRec/releases/tag/v3.4.2)

### 3.4.2 Added

### 3.4.2 Changed

- 作業フォルダとダウンロード先フォルダの容量が少ないときに処理を中断するように変更

### 3.4.2 Fixed

- 使っているPowerShellCoreが古いとエラーが出る問題を修正 #236

## [3.4.1](https://github.com/dongaba/TVerRec/releases/tag/v3.4.1)

### 3.4.1 Added

### 3.4.1 Changed

- Brightcoveからデータが取得できない際のメッセージを抑止
- Brightcoveからのデータ取得を停止
- HTTPタイムアウト処理の追加
- m3u8情報の取得を停止

### 3.4.1 Fixed

- ファイル名が長すぎてダウンロードされないことがある問題を修正 #227
- exFATでフォーマットされているディスクにダウンロードできない不具合を修正 #228
- ダウンロードができない問題を修正 #231

## [3.4.0](https://github.com/dongaba/TVerRec/releases/tag/v3.4.0)

### 3.4.0 Added

### 3.4.0 Changed

- yt-dlpがTVerの仕様変更に対応したので`tver.py`の同梱を廃止

### 3.4.0 Fixed

- 今日のわんこのダウンロードフォルダがおかしくなる問題を修正

## [3.3.9](https://github.com/dongaba/TVerRec/releases/tag/v3.3.9)

### 3.3.9 Added

### 3.3.9 Changed

- `tver.py`をうまく配置できない人が多いようなので`tver.py`を同梱(暫定)
- なので、ffmpegを使ったダウンロード機能を削除
- Brightcoveからデータ取得できない場合のメッセージをWarningからInformationに

### 3.3.9 Fixed

## [3.3.8](https://github.com/dongaba/TVerRec/releases/tag/v3.3.8)

### 3.3.8 Added

- 空フォルダを削除しないオプション`$script:emptyDownloadBaseDir`を追加(既定値は`$true`)

### 3.3.8 Changed

- StreaksのGeoIPチェック対策として、`$script:proxyUrl`が設定されている場合はyoutube-dlでもGeoIPチェック時のみProxyを使うように変更
- Brightcoveの情報が取れなくてもyt-dlpに任せて処理を継続するように変更

### 3.3.8 Fixed

## [3.3.7](https://github.com/dongaba/TVerRec/releases/tag/v3.3.7)

### 3.3.7 Added

### 3.3.7 Changed

### 3.3.7 Fixed

- 3.3.6で追加になった設定項目の初期設定値を`system_setting.ps1`に追加

## [3.3.6](https://github.com/dongaba/TVerRec/releases/tag/v3.3.6)

### 3.3.6 Added

- TVerの仕様変更対策として**暫定で**ffmpegでダウンロードできるように対応
  - ただし、サムネイルやメタデータの埋め込み、帯域制限など、これまでTVerRecが提供していた便利機能の大半は効かない
  - かつ、ダウンロードはyoutube-dlより10倍以上遅い
  - でも、**ダウンロードできないよりはマシ、という人向け**
  - `user_setting.ps1`に`$script:useFfmpegDownload`として`$true`と指定してください。Streaksからのダウンロード時にはffmpegを使用するようになります。(GUIでは設定できません、すみません)

- TVerの仕様変更対策として**暫定で**TVer用のエクストラクタをローカル配置してyoutube-dlでダウンロードできるように対応
  - 配置場所は`bin`ディレクトリ配下の`yt-dlp-plugins/tver/yt_dlp_plugins/extractor/`です
  - トラブル対応したくないため、同梱しませんので自身で`tver.py`を用意できる人向け
  - youtube-dl側でTVerの仕様変更への対応がされたら削除予定
  - でも、**ダウンロードできないよりはマシ、という人向け**
  - カスタムエクストラクタを使いたくない人は`bin`ディレクトリ配下の`yt-dlp-plugins`ディレクトリを削除してください

- Streaks用のm3u8の取得エラーが出る人向けにProxy接続をサポート
  - TVerの仕様変更に伴い、**日本国外からのダウンロードはエラーとなる可能性が非常に高いです**
  - **VPNやProxyなどを使って日本国内経由で利用**することでエラーを回避できる可能性があります
  - `user_setting.ps1`に`$script:proxyUrl`として`http://123.45.67.89:12345`形式で指定してください。Streaksからのマニフェスト取得時にはProxyを使用するようになります

### 3.3.6 Changed

- ForEach-Objectの利用を極力避け、高速化
- ファイルシステムへのアクセスを極力減らし、高速化
- youtube-dlの実行ファイル名を`youtube-dl`から`yt-dlp`に変更

### 3.3.6 Fixed

- 放送局ごとのフォルダを作成している際にファイルの移動に失敗する問題を修正 [Issue #204](https://github.com/dongaba/TVerRec/issues/204)

## [3.3.5](https://github.com/dongaba/TVerRec/releases/tag/v3.3.5)

### 3.3.5 Added

- yt-dlp-nightlyのサポート

### 3.3.5 Changed

- 番組移動時のディレクトリ検出を高速化
- ファイルシステム上のファイル名の最大長を超えるケースがあったため、ファイル名の最大長を変更

### 3.3.5 Fixed

- ダウンロード対象外ファイルがクリアされてしまうことがある問題を修正(できてるといいな) [Issue #187](https://github.com/dongaba/TVerRec/issues/187)
- ダウンロード履歴ファイルにも同様の対策を実施
- スケジュール設定の読み込みに失敗する問題を修正 [Issue #195](https://github.com/dongaba/TVerRec/issues/195)

## [3.3.4](https://github.com/dongaba/TVerRec/releases/tag/v3.3.4)

### 3.3.4 Added

### 3.3.4 Changed

### 3.3.4 Fixed

- mac環境の一部でyoutube-dlのプロセス数を正しくカウントできない問題を修正 [Issue #186](https://github.com/dongaba/TVerRec/issues/186)  [Issue #188](https://github.com/dongaba/TVerRec/issues/188) [Issue #189](https://github.com/dongaba/TVerRec/issues/189)

## [3.3.3](https://github.com/dongaba/TVerRec/releases/tag/v3.3.3)

### 3.3.3 Added

- 番組ディレクトリを作成せずにダウンロードするオプションを追加 [Issue #176](https://github.com/dongaba/TVerRec/issues/176)
- youtube-dlを使ったダウンロード時に、ランダムに生成したIPアドレスを使用するオプションを追加[Issue #180](https://github.com/dongaba/TVerRec/issues/180) [Issue #181](https://github.com/dongaba/TVerRec/issues/181)

### 3.3.3 Changed

- 個別ダウンロード時にダウンロード完了を待つまで処理を終了しないように変更 [Issue #175](https://github.com/dongaba/TVerRec/issues/175)
- DockerコンテナのベースイメージをUbuntu24.10に更新
- Dockerコンテナのフリーズ対策として、コンテナ実行時にはyoutube-dlにタイムアウトを設定
- Dockerコンテナでのダウンロードを高速化
- エピソード抽出処理を高速化

### 3.3.3 Fixed

- 放送年がわからない際に2/29の日付が取得されると処理が停止する問題を修正

## [3.3.2](https://github.com/dongaba/TVerRec/releases/tag/v3.3.2)

### 3.3.2 Added

### 3.3.2 Changed

- 移動先ディレクトリのチェックNGの場合でも処理停止しないように変更 [Issue #167](https://github.com/dongaba/TVerRec/issues/167)

### 3.3.2 Fixed

- リストダウンロード時にエラー表示される問題を修正 [Issue #169](https://github.com/dongaba/TVerRec/issues/169)

## [3.3.1](https://github.com/dongaba/TVerRec/releases/tag/v3.3.1)

### 3.3.1 Added

- 日本語以外の表記ができる機能を追加。とりあえず英語をサポート(その他の言語は言語ファイルの提供があれば追加)
- GUIから言語の切り替えができる機能を追加
- まもなく配信終了をダウンロードするキーワードを追加 [Issue #157](https://github.com/dongaba/TVerRec/issues/157)

### 3.3.1 Changed

- サンプルキーワードファイルのすべてのエントリーをコメントアウト。[Issue #156](https://github.com/dongaba/TVerRec/issues/156) & [Issue #135](https://github.com/dongaba/TVerRec/issues/135)

### 3.3.1 Fixed

## [3.3.0](https://github.com/dongaba/TVerRec/releases/tag/v3.3.0)

### 3.3.0 Added

### 3.3.0 Changed

### 3.3.0 Fixed

- Linuxでトースト通知時にコンソールにエラーメッセージが出る場合がある問題を修正

## [3.2.9](https://github.com/dongaba/TVerRec/releases/tag/v3.2.9)

### 3.2.9 Added

- 番組のエピソードIDが変更になった際に再ダウンロードする機能を追加

### 3.2.9 Changed

- それぞれのキーワードにマッチする番組の中で配信終了までの短いものからダウンロードするように
- 各種Typoを修正

### 3.2.9 Fixed

## [3.2.8](https://github.com/dongaba/TVerRec/releases/tag/v3.2.8)

### 3.2.8 Added

### 3.2.8 Changed

### 3.2.8 Fixed

- GUIからスケジュールベースの動作停止設定の設定値が保存されなかった不具合を修正 [Issue #143](https://github.com/dongaba/TVerRec/issues/143)

## [3.2.7](https://github.com/dongaba/TVerRec/releases/tag/v3.2.7)

### 3.2.7 Added

### 3.2.7 Changed

### 3.2.7 Fixed

- 変数名の命名規則違反を修正

## [3.2.6](https://github.com/dongaba/TVerRec/releases/tag/v3.2.6)

### 3.2.6 Added

- トップページの新しいコンポーネントをパース可能に
- サイトマップの新しいコンポーネントをパース可能に
- 曜日ごとのダウンロード休止時間を指定できるように [Issue #131](https://github.com/dongaba/TVerRec/issues/131)

### 3.2.6 Changed

- シリーズ名、シーズン名がエピソード名と同一の場合に、番組ファイル名にシリーズ名、シーズン名が重複しないように変更 [Issue #130](https://github.com/dongaba/TVerRec/issues/130)
- 個別ダウンロード時に、一度に大量のURLを指定しても同時ダウンロード数制御をするように変更 [Issue #132](https://github.com/dongaba/TVerRec/issues/132)
- メモリ使用量の削減と高速化

### 3.2.6 Fixed

- リスト作成の初回実行時にエラーメッセージが出る不具合を修正 [Issue #134](https://github.com/dongaba/TVerRec/issues/134)

## [3.2.5](https://github.com/dongaba/TVerRec/releases/tag/v3.2.5)

### 3.2.5 Added

- Windows用Arm版ffmpegのダウンロード機能を追加

### 3.2.5 Changed

- 「放送分」だけでなく「配信分」からも日付を取得
- サイトマップとトップページにアクセスできない際のエラーを抑止
- TVerIDを登録している状態でもマイページ以外ではTVerIDの情報を使わないように変更
- 個別ダウンロード時に同時ダウンロード数の制御をするように変更 [Issue #124](https://github.com/dongaba/TVerRec/issues/124)

### 3.2.5 Fixed

- フリーワードサーチが失敗する問題を修正
- Windows GUI版で、個別ダウンロードがエラーとなる問題を修正 [Issue #125](https://github.com/dongaba/TVerRec/issues/125)

## [3.2.4](https://github.com/dongaba/TVerRec/releases/tag/v3.2.4)

### 3.2.4 Added

### 3.2.4 Changed

### 3.2.4 Fixed

- サイトマップとトップページからの動画取得に失敗する問題を修正

## [3.2.3](https://github.com/dongaba/TVerRec/releases/tag/v3.2.3)

### 3.2.3 Added

- キーワード指定ファイルに番組エピソードの指定をできる機能を追加
- TVerIDを使っている人のマイページからの番組取得に対応
  - 設定ファイルに$script:myMemberSIDを追加
  - 本機能により、ダウンロード対象番組の管理をブラウザ上のマイページで管理することができるようになります
- Chrome拡張機能のTVerRec AssistantにMember SIDの取得機能を追加(TVerにログインして使用する場合に必要)
  - [使い方はWikiのこちらのページ参照](https://github.com/dongaba/TVerRec/wiki/platform_uid%E3%80%81platform_token%E3%80%81member_sid%E3%81%AE%E5%8F%96%E5%BE%97)
- GUI版の設定画面からMember SIDを指定できる機能を追加
- 個別ダウンロード時に複数URLを指定できる機能を追加

### 3.2.3 Changed

- GUI版の設定画面の高度な設定のグルーピングを変更
- Windows Sandbox環境の環境構築スクリプトを高速化
- Dockerコンテナにvimを同梱

### 3.2.3 Fixed

- 動画移動時に「Cannot create 'example' because a file or directory with the same name already exists.」が出てファイルの移動が出来ない問題を修正
- Windows SandBox環境でmshtaによるメッセージボックス描画が動作しない問題を修正

## [3.2.2](https://github.com/dongaba/TVerRec/releases/tag/v3.2.2)

### 3.2.2 Added

### 3.2.2 Changed

- シリーズタイトルの取得先を変更 (理由は、Series.Content.Titleだとファイル名が冗長になることがあることと、複数シーズン配信時に最新シーズン名になってしまうことがあるため)
- 番組移動時に、mp4とtsファイルだけでなくすべてのファイルを移動の対象にするように変更

### 3.2.2 Fixed

- ダウンロード先ディレクトリ、作業ディレクトリ、移動先ディレクトリの指定時に、末尾に`\`や`/`が入っていてもエラーとならないように修正
- 番組移動時に特殊文字を含むフォルダの取り扱いができていなかった問題を修正

## [3.2.1](https://github.com/dongaba/TVerRec/releases/tag/v3.2.1)

### 3.2.1 Added

- 動画の移動先ディレクトリがジャンクションとなっていて正常にファイル移動ができない場合の救済オプションを追加
- BS局のタグを追加
- 移動先ディレクトリのWindowsジャンクションのサポート (Thanks to [@seijit](https://github.com/seijit))

### 3.2.1 Changed

- 番組名から「《」と「》」に加え「【」と「】」で挟まれた文字も除去するように変更
- 番組名から「《」と「》」、「【」と「】」で挟まれた文字を削除する際に一定の長さ(10文字)がないと除去しないように変更
- エピソード番号が10の倍数になっている際に正しいエピソード番号を極力類推するように変更

### 3.2.1 Fixed

- GUI実行時にコマンドプロンプトに`True`と出力され続ける不具合を修正
- GUI設定画面表示時にエラーが出る不具合を修正

## [3.2.0](https://github.com/dongaba/TVerRec/releases/tag/v3.2.0)

### 3.2.0 Added

- TVerRecの自動アップデートでアップデートチャネルを選択可能に
- m3u8ファイルの取得、mpdファイルの取得に対応
- TVer番組のtsファイルのダウンロードに対応

### 3.2.0 Changed

- 念の為にGeoIP対策実施
- GUI設定画面にプリセットを呼び出す機能を追加
- 不要ファイル削除時にダウンロードディレクトリと保存ディレクトリのチェックの可否を選択可能に(デフォルトはチェックしない)
- GUI設定画面で、未設定項目について`デフォルト値`または`未設定`を表示するように変更
- エピソード番号が1桁の際に頭0埋めして2桁にするように変更
- GUI設定画面から設定できる項目を追加
- GUI設定画面でテキストボックスの幅が足りない場合に複数行化

### 3.2.0 Fixed

- アップデータがリストファイルのレイアウト変更に失敗するケースがある不具合を修正
- キーワードファイルに`epsodes/epxxxxxxxx`を指定すると`epsodes/epxxxxxxxx`でキーワード検索をしてしまう不具合を修正
- 低解像度ファイルのダウンロードのオプション指定の記載例に誤りがあった問題を修正
- Dockerコンテナで最新のPowerShellに実行権限がつかない問題を修正

## [3.1.0](https://github.com/dongaba/TVerRec/releases/tag/v3.1.0)

### 3.1.0 Added

- マイページからの番組取得に対応
  - 設定ファイルに`$script:myPlatformUID`を追加
  - 設定ファイルに`$script:myPlatformToken`を追加
- 新規キーワードの追加
  - `mypage/fav` = マイページ > お気に入り (TVerが管理する情報を取得)
  - `mypage/favorite` = マイページ > お気に入り (TVerRecがお気に入り番組、出演者、特集から各エピソードに変換)
  - `mypage/later` = マイページ > あとでみる
  - `mypage/resume` = マイページ > 続きから再生
  - `tag/independence` = 独立局
  - `tag/texttrackon` = 字幕あり
  - `tag/short` = 短尺(10分以内)
  - `tag/trailer` = 予告
- Chrome拡張機能のTVerRec Assistantを同梱
  - [使い方はWikiのこちらのページ参照](https://github.com/dongaba/TVerRec/wiki/platform_uid%E3%81%A8platform_token%E3%81%AE%E5%8F%96%E5%BE%97#chrome%E6%8B%A1%E5%BC%B5%E6%A9%9F%E8%83%BD%E3%81%AEtverrec-assistant%E3%82%92%E4%BD%BF%E3%81%86)
- トップページで急上昇バラエティを処理可能に
- ダウンロードリスト作成処理でリストファイルにあるリンクを除外するオプションを追加
  - 設定ファイルに`$script:listGenHistoryCheck`を追加
- Windows環境でGUI版の実行ログ表示について最大行数を設定可能に
  - 設定ファイルに`$script:guiMaxExecLogLines`を追加
- ダウンロードリスト作成処理でマルチスレッド処理を可能に(数倍の高速化)
- WSBの日本語化用スクリプトの追加
  - [使い方はWikiのこちらのページ参照](https://github.com/dongaba/TVerRec/wiki/Windows%E3%82%B5%E3%83%B3%E3%83%89%E3%83%9C%E3%83%83%E3%82%AF%E3%82%B9)

### 3.1.0 Changed

- メッセージ出力フォーマットの変更
- ファイルロックの精度を改善(ファイルロックのメカニズムを変更)
- エラーハンドリングを改善
- TVerからの情報取得処理を正規化・高速化
- トップページのパース精度向上
- マルチスレッド処理のデフォルトスレッド数を10に変更(ダウンロードリスト作成処理のマルチスレッド対応に伴うAPIアクセス集中の抑制)
- 連続稼働時のメモリ使用量の削減
- リストファイル出力時にキーワードファイルのコメントを削除
- DockerコンテナのBaseImageをUbuntu:24.04に変更
- キーワードサンプルファイルで`tag/short`のみを有効化(キーワードファイル未設定でも動作イメージがわかりやすいように)
- Dockerfileを最新のコードに合わせて修正
- GUIから設定をする際の高度な設定を複数タブに分割
- Mac用のffmpegをVersion7に対応
- Mac用のffmpegでApple Silicon対応

### 3.1.0 Fixed

- `&amp;`が正しく置換されない不具合を修正
- Unix時間への変換にタイムゾーンが考慮されていなかった不具合を修正
- トップページの処理でシリーズやシーズンを取得できていなかった不具合を修正
- リストファイルのサンプルファイルのレイアウトが間違っていた問題を修正
- WSB用のスクリプトが壊れていた問題を修正
- GUIからの設定の際に`$script:ytdlNonTVerFileName`の保存が正しくできなかった問題を修正
- GUIから設定の際に設定値に`=`を含む場合に正しく読み込まれたなかった問題を修正

## [3.0.2](https://github.com/dongaba/TVerRec/releases/tag/v3.0.2)

### 3.0.2 Added

### 3.0.2 Changed

- 不要ファイル削除処理の可読性とパフォーマンスを向上

### 3.0.2 Fixed

- MacとWindows/Linux混在環境で移動処理が濁点や半濁点を含むディレクトリを取りこぼす問題を修正

## [3.0.1](https://github.com/dongaba/TVerRec/releases/tag/v3.0.1)

### 3.0.1 Added

### 3.0.1 Changed

### 3.0.1 Fixed

- サイトマップダウンロード時に内部ファイル名が表示される不具合を修正

## [3.0.0](https://github.com/dongaba/TVerRec/releases/tag/v3.0.0)

### 3.0.0 Added

- TVerの提供するエピソード番号が｢1｣のときに、適切なエピソード番号を類推して置換する機能を追加
- ダウンロードリストに番組説明を出力するオプションを追加
- アップデータ自身のアップデート機能を追加
- DockerコンテナにおけるApple Siliconのサポート

### 3.0.0 Changed

- コード最適化によるメモリ使用量の削減
- 動画移動時に子ディレクトリだけでなく配下のディレクトリ全てを移動の対象にするように変更
- dash形式の動画を極力ダウンロードしないように変更
- logディレクトリの新設
- Mac混在環境でダウンロード対象外リストがNFDで記載されてしまった場合にNFCで出力するように変更
- ダウンロード対象外リストとの比較をNFCに変換して実施するように変更
- ダウンロード対象外リストとの比較でワイルドカードを処理可能に変更
- メモリ使用量削減
- トップページからのダウンロードの大幅高速化

### 3.0.0 Fixed

- GUI版の実行ログを取りこぼすことがある不具合を修正
- Windows環境でフォルダ指定にドライブを指定した際にエラーが発生する場合がある不具合を修正

## [2.9.9](https://github.com/dongaba/TVerRec/releases/tag/v2.9.9)

### 2.9.9 Added

### 2.9.9 Changed

### 2.9.9 Fixed

- GUI版で「キーワードファイル」「除外リスト」「リストファイル」のクイックリンクが動作しない不具合の修正
- Tver以外のサイトからダウンロードが出来なくなっていた不具合の修正

## [2.9.8](https://github.com/dongaba/TVerRec/releases/tag/v2.9.8)

### 2.9.8 Added

- 個別ダウンロードでTVer以外のURLも許容する機能を追加(ただし整合性検証等の追加機能には未対応)

### 2.9.8 Changed

- CUI版でループ処理実行時に待機残り時間を表示する機能を改善
- コードリファクタリング
- Windows環境でwingetがない場合にwingetの入手先へのリンクを表示する機能を追加
- 番組の情報を引き回すためにカスタムオブジェクトを作成
- ディレクトリ体系を整理

### 2.9.8 Fixed

- ffmpeg 6.1に対応
- Windows環境でPowerShell 7.4.0のバグにより整合性検証が必ず失敗する問題に対処

## [2.9.7](https://github.com/dongaba/TVerRec/releases/tag/v2.9.7)

### 2.9.7 Added

- 個別ダウンロード時にダウンロード対象外リストや履歴を無視して強制ダウンロードする機能を追加

### 2.9.7 Changed

- tver_functions.ps1を分割

### 2.9.7 Fixed

- 履歴ファイルが0件時にリストダウンロードが失敗する問題を修正

## [2.9.6](https://github.com/dongaba/TVerRec/releases/tag/v2.9.6)

### 2.9.6 Added

### 2.9.6 Changed

### 2.9.6 Fixed

- 1ファイルコミット漏れ

## [2.9.5](https://github.com/dongaba/TVerRec/releases/tag/v2.9.5)

### 2.9.5 Added

- CUI版でループ処理実行時に待機残り時間を表示する機能を追加
- TVerRecの配置ディレクトリをチェックする機能を追加(スペースを含むディレクトリでは動作不可)

### 2.9.5 Changed

- 変数のスコープを調整
- 帯域制限しない設定を追加
- 設定ファイルの項目名を調整
- 一部処理の共通化とリファクタリング
- リストダウンロード処理のリファクタリング
- ダウンロードリスト作成処理のリファクタリング
- ダウンロードリスト作成処理の進捗表示を変更
- ダウンロード作成処理のマルチスレッド処理を廃止
- ダウンロード対象外ファイルとの突合処理の精度を向上
- ダウンロード対象外ファイル更新処理の信頼性を改善
- ダウンロード履歴との突合処理をリファクタリング(不具合があったかも?)

### 2.9.5 Fixed

- ffprobeの簡易検証が失敗する問題を修正
- 検証を無効化している際にループ処理が番組移動処理にいかない問題を修正
- 不要ファイル削除処理で、ダウンロード対象外リストに入っているディレクトリが削除されないことがある問題を修正
- GUI版の設定画面で設定値に`=`を含む値の読み込み不具合を修正
- ダウンロード履歴やダウンロード対象外リストが0件時にエラーが出ることがある不具合を修正
- Linux/Mac環境でホームディレクトリ配下にダウンロード先ディレクトリを設定し`~`で設定ファイルを記載している場合の不具合を修正

## [2.9.4](https://github.com/dongaba/TVerRec/releases/tag/v2.9.4)

### 2.9.4 Added

### 2.9.4 Changed

### 2.9.4 Fixed

- 個別ダウンロードが失敗する不具合を修正

## [2.9.3](https://github.com/dongaba/TVerRec/releases/tag/v2.9.3)

### 2.9.3 Added

### 2.9.3 Changed

- ダウンロード履歴がない場合のエラーメッセージを抑制

### 2.9.3 Fixed

- サイトマップからの全件ダウンロード時のパースエラーを修正
- ダウンロード対象外リストがからの場合の削除処理の不具合を修正

## [2.9.2](https://github.com/dongaba/TVerRec/releases/tag/v2.9.2)

### 2.9.2 Added

### 2.9.2 Changed

- どうやら自動アップデート機能に不具合あるようなので自動アップデートを無効化

### 2.9.2 Fixed

## [2.9.1](https://github.com/dongaba/TVerRec/releases/tag/v2.9.1)

### 2.9.1 Added

### 2.9.1 Changed

### 2.9.1 Fixed

- GUI版もTVerRecの自動アップデートの不具合を修正(できたかな?)

## [2.9.0](https://github.com/dongaba/TVerRec/releases/tag/v2.9.0)

v2.8.2以降で特定条件下でTVerRecの自動アップデートがされない不具合がありました。
自動アップデートがされずに毎回自動アップデートの画面が出ている場合は、win/update_tverrec.cmdまたはunix/update_tverrec.shを実行するか、v2.9.0まで手動でバージョンアップをお願いします。

### 2.9.0 Added

### 2.9.0 Changed

### 2.9.0 Fixed

- GUI版もTVerRecの自動アップデートの不具合を修正(できたかな?)

## [2.8.9](https://github.com/dongaba/TVerRec/releases/tag/v2.8.9)

v2.8.2以降で特定条件下でTVerRecの自動アップデートがされない不具合がありました。
自動アップデートがされずに毎回自動アップデートの画面が出ている場合は、win/update_tverrec.cmdまたはunix/update_tverrec.shを実行するか、v2.8.9まで手動でバージョンアップをお願いします。

### 2.8.9 Added

### 2.8.9 Changed

### 2.8.9 Fixed

## [2.8.8](https://github.com/dongaba/TVerRec/releases/tag/v2.8.8)

### 2.8.8 Added

### 2.8.8 Changed

### 2.8.8 Fixed

- ダウンロードディレクトリがからの場合のエラーハンドリングを追加
- TVerRecの自動アップデートの不具合を修正(できたかな?)

## [2.8.7](https://github.com/dongaba/TVerRec/releases/tag/v2.8.7)

自動アップデートテストのための空アップデート

### 2.8.7 Added

### 2.8.7 Changed

### 2.8.7 Fixed

## [2.8.6](https://github.com/dongaba/TVerRec/releases/tag/v2.8.6)

### 2.8.6 Added

### 2.8.6 Changed

- likeをmatchに置き換えることによる性能改善

### 2.8.6 Fixed

- TVerRecの自動アップデートの不具合を修正(できたかな?)

## [2.8.5](https://github.com/dongaba/TVerRec/releases/tag/v2.8.5)

### 2.8.5 Added

### 2.8.5 Changed

- likeをmatchに置き換えることによる性能改善

### 2.8.5 Fixed

- ダウンロード対象外リストのディレクトリが削除されないことがある不具合を修正

## [2.8.4](https://github.com/dongaba/TVerRec/releases/tag/v2.8.4)

### 2.8.4 Added

### 2.8.4 Changed

### 2.8.4 Fixed

- ダウンロード対象外リストのディレクトリが削除されないことがある不具合を修正

## [2.8.3](https://github.com/dongaba/TVerRec/releases/tag/v2.8.3)

### 2.8.3 Added

### 2.8.3 Changed

### 2.8.3 Fixed

- 空ディレクトリ削除時のメッセージ出力不正を修正

## [2.8.2](https://github.com/dongaba/TVerRec/releases/tag/v2.8.2)

### 2.8.2 Added

- ダウンロード済み番組の番組IDが変更になった際にも履歴ファイルに追記し以後処理しない機能を追加
- ダウンロード速度を制限する機能を追加
- Mac/Linux環境でトースト通知する機能を追加

### 2.8.2 Changed

- Doceker環境で各種設定ファイルをcontainer-dataディレクトリにコピーするように
- linux/386とlinux/arm/v7のDocker作成を廃止
- Windows/Linux環境でのffmpegの取得先をyt-dlpの自動ビルド版に変更
- Mac環境でのffmpegの最新バージョンの取得方法を改善
- Linux/Mac環境でExecutionPolicyの指定を削除
- Docker環境ではTVerRecの自動更新を無効化
- youtube-dlの更新スクリプトを1本化
- Join-Pathの利用を拡大
- GUIの画像データの外出し
- アップデートスクリプト実行時に最新のアップデートスクリプトをダウンロードするように
- コンソール表示の文字色を変更
- ループ処理改善による処理の高速化
- 配列をリストにすることで処理の高速化
- 正規表現のエスケープ･案エスケープ処理を改善
- メモリ開放タイミングの調整による高速化
- メモリ使用量の削減
- トースト通知を無効化するオプションを追加
- 可読性の向上と性能向上
- 無視対象のディレクトリ削除処理を高速化
- ディレクトリ移動処理の高速化
- if文削減による処理の高速化
- 空ディレクトリ削除処理の高速化
- ダウンロード履歴との照合を高速化
- ループ処理時に整合性検証で不整合があった場合には再度ダウンロードからやり直すように
- youtube-dlのオプションを追加で設定できるように
- GUIでエラーメッセージ、警告メッセージを色付きで出力するように

### 2.8.2 Fixed

- Docker環境でxz-utilsが漏れていた問題修正
- Docker環境でsedによる置換が間違っていた問題を修正
- Docker環境でsleepが効いていなかった問題を修正
- Linux環境で自動ダウンロードするffmpegに起因するダウンロードエラーが発生する問題を修正
- ファイル削除時にアクセスできないファイルの存在を無視するように修正
- ダウンロードリスト作成スクリプトの変数未定義不具合を修正
- Windows環境のリストダウンロードスクリプトのファイル名が間違っていた問題を修正
- アップデートスクリプトが自身を更新しないように修正
- ファイルロックの精度を向上
- 半角カタカナの変換不具合を修正
- 整合性検証中にダウンロード履歴が破損する場合がある問題を修正

## [2.8.1](https://github.com/dongaba/TVerRec/releases/tag/v2.8.1)

### 2.8.1 Added

- 番組シリーズ名、番組シーズン名、番組放送日、番組エピソード番号をファイル名に含めるかどうかを個別設定可能に
- ダウンロード履歴の保持日数を変更可能に
- 番組ファイルへの字幕データの埋め込みを選択可能に
- 番組ファイルへのメタタグの埋め込みを選択可能に

### 2.8.1 Changed

- ダウンロードしようとしているファイル名をダウンロード履歴にあるファイル名と比較し、同じ場合には処理をスキップするように

### 2.8.1 Fixed

- Mac環境でffmpegが正常に更新されない問題を修正
- Mac環境/Linux環境でstop_tverrec.shが正しく動作しなかった問題を修正

## [2.8.0](https://github.com/dongaba/TVerRec/releases/tag/v2.8.0)

### 2.8.0 Added

- サイトマップを処理して番組をダウンロードする機能を追加
- トップページ配下の特集ページからの番組取得機能を追加

### 2.8.0 Changed

- GUIの設定画面で設定をしない場合の表示を変更
- 処理の進捗をより詳細に表示するように変更
- GUIでループ処理をする際に定期的にメモリ解放をするように変更(ただし高価は低い模様)

### 2.8.0 Fixed

## [2.7.9](https://github.com/dongaba/TVerRec/releases/tag/v2.7.9)

### 2.7.9 Added

### 2.7.9 Changed

- Windows環境でuser_setting.ps1が存在しない場合に、GUIの設定画面を表示するように変更

### 2.7.9 Fixed

- GUIの設定画面がフリーズする問題を修正

## [2.7.8](https://github.com/dongaba/TVerRec/releases/tag/v2.7.8)

### 2.7.8 Added

### 2.7.8 Changed

### 2.7.8 Fixed

- TVerRecの自動更新時にwinディレクトリ内が消失する問題を修正
- Windows環境でuser_setting.ps1が存在しない際にフリーズする問題を修正

## [2.7.7](https://github.com/dongaba/TVerRec/releases/tag/v2.7.7)

### 2.7.7 Added

### 2.7.7 Changed

### 2.7.7 Fixed

- TVerRecの自動更新機能の不具合を修正(まだ残っているかも。。)
- Alpine LinuxのDockerfileの不具合を修正

## [2.7.6](https://github.com/dongaba/TVerRec/releases/tag/v2.7.6)

### 2.7.6 Added

- Windows環境向けにGUI画面を追加(予定)
- Windows Sandbox環境の設定ファイルを追加

### 2.7.6 Changed

- 移動先ディレクトリを複数指定した際に区切り文字前後にスペースがあっても動作するように
- 文言の微調整
- アプリロゴの変更
- トースト通知のアイコンの切り抜きを丸から四角に変更
- TVerRecの更新処理を改善

### 2.7.6 Fixed

- 個別ダウンロードでTVerの番組URL以外を入力した際に無限ループになっていた問題を修正
- ffmpegとyoutube-dlのバー助演チェックに失敗する場合がある問題を修正

## [2.7.5](https://github.com/dongaba/TVerRec/releases/tag/v2.7.5)

### 2.7.5 Added

### 2.7.5 Changed

### 2.7.5 Fixed

- 整合性チェックに失敗した履歴の削除ができなかった問題を修正

## [2.7.4](https://github.com/dongaba/TVerRec/releases/tag/v2.7.4)

### 2.7.4 Added

### 2.7.4 Changed

### 2.7.4 Fixed

- 整合性チェックに失敗した履歴の削除ができなかった問題を修正

## [2.7.3](https://github.com/dongaba/TVerRec/releases/tag/v2.7.3)

### 2.7.3 Added

### 2.7.3 Changed

- ダウンロードリスト作成時に、すでにダウンロード履歴ファイルにある番組を除外するように変更
- ダウンロードの進行状況がわかるように、Windows環境におけるyoutube-dlやffmpegのウィンドウ表示を「最小化」を初期値に変更
- ダウンロード履歴の重複削除のロジックを変更(videoPageで単一のものを残すように)

### 2.7.3 Fixed

- ファイルの削除処理の並列化でファイルが削除されないことがあるので廃止
- ファイルの移動処理の並列化でファイルが移動されないことがあるので廃止
- 「.」で終わる番組名のダウンロード不具合を修正
- チェック対象に同一のファイル名が複数ある際の整合性チェックを改善

## [2.7.2](https://github.com/dongaba/TVerRec/releases/tag/v2.7.2)

### 2.7.2 Added

- リストファイル0件時のエラー処理追加

### 2.7.2 Changed

- 並列処理時に逐次進捗を表示するように変更
- Google Colab用のテンプレートを複数Cellに分割
- Google Colab用のテンプレートにGoogle Driveをマウントする処理を追加
- Write-Hostの廃止
- TVerの仕様変更に伴いダウンロード履歴の重複削除ロジックを変更
- 動画ファイルの簡易検証実行する際に必ずエラーになってした不具合を修正

### 2.7.2 Fixed

- ytdl-patchedの自動更新でエラーメッセージの間違いを修正
- ffmpegの自動更新でffprobeのダウンロード不具合を修正
- リストダウンロードでダウンロード済判定の不具合を修正

- ## [2.7.1](https://github.com/dongaba/TVerRec/releases/tag/v2.7.1)

### 2.7.1 Added

- Google Colab用のテンプレートを追加

### 2.7.1 Changed

### 2.7.1 Fixed

- Dockerコンテナ版の設定ファイル不備を修正
- ダウンロード対象外リストが0件の際にエラーとなる不具合を修正

## [2.7.0](https://github.com/dongaba/TVerRec/releases/tag/v2.7.0)

### 2.7.0 Added

- Dockerコンテナの作成に対応
- TVerRecの自動アップデート機能を追加
- Mac/Linux環境向けのffmpeg自動更新機能を追加
- Windows環境でZone Identifier削除機能を追加

### 2.7.0 Changed

- ソースコード内のPath表記をUnix形式に統一
- ソースコードの折り返しを極力短く
- batファイルをcmdファイルに変更
- cmdファイル以外をBOMなしUTF-8、LFに統一
- `$script:addEpisodeNumber` のデフォルト値を `$true` に変更
- `$script:removeSpecialNote` のデフォルト値を `$true` に変更
- ダウンロード対象外番組判定を高速化(対象外判定されたキーワードを優先的に判定)
- ファイルの削除処理の並列化(環境によっては高速化)
- ファイルの移動処理の並列化(環境によっては高速化)
- 番組移動先ディレクトリ`$script:saveBaseDir`に複数ディレクトリを指定可能に
- `keyword.sample.conf`の初期状態をすべてコメントアウトに

### 2.7.0 Fixed

- Linux環境でnohupのエラーメッセージが出ないように修正
- Windows環境でWindowsTerminal.exeで実行されたプロセスが終了されない問題を修正
- 特殊文字を含むダンロード対象外判定が正しく実行されていなかった不具合を修正
- 個別ダウンロード処理が終了しない不具合を修正

## [2.6.9](https://github.com/dongaba/TVerRec/releases/tag/v2.6.9)

3件のプルリクを取り込み

### 2.6.9 Added

### 2.6.9 Changed

- youtube-dlにffmpegのPathを渡すように変更

### 2.6.9 Fixed

- TV局毎のディレクトリに保存している際に、番組を最終移動先に正しく移動できるように修正
- youtube-dlの実行監視の不具合を修正

## [2.6.8](https://github.com/dongaba/TVerRec/releases/tag/v2.6.8)

### 2.6.8 Added

### 2.6.8 Changed

### 2.6.8 Fixed

- v2.6.7で追加した2つのBATファイルの改行コードが不正だった問題を修正

## [2.6.7](https://github.com/dongaba/TVerRec/releases/tag/v2.6.7)

### 2.6.7 Added

### 2.6.7 Changed

- シーズン名の取得方法を変更(複数シーズンがある際に現在メインで配信中のシリーズ名が返ってくることがあるため)
- ネット界隈で設定が難しいと指摘があったので`system_settings.ps1`に追加の説明を記載
- シリーズ名がシーズン名を含む場合はシーズン名をクリア

### 2.6.7 Fixed

- ReadmeのWikiへのリンク切れを修正

## [2.6.6](https://github.com/dongaba/TVerRec/releases/tag/v2.6.6)

### 2.6.6 Added

- エピソード番号を取得しファイル名に付加する機能を追加(下位互換性担保のため初期値はオフ)
- 番組名に付く「《」と「》」で挟まれたコメント(補足情報?)を削除する機能を追加(下位互換性担保のため初期値はオフ)
- ダウンロード履歴ファイルの破損レコードを削除する機能を追加
- キーワードから番組リストを出力する機能を追加

### 2.6.6 Changed

- Readmeを修正、更新
- 用語の統一(ビデオ、番組を番組に統一、など)
- シーズン名が「本編」の場合にシーズン名をクリア
- 一部特殊文字の扱いを変更(削除や半角変換をせず全角で出力)
- 機能追加に伴い、変数名やファイル名を変更

### 2.6.6 Fixed

- youtube-dlの仕様により一部特殊文字を含む番組がダウンロードされなかった問題を修正
- 処理済み番組本数のカウントが不正だった問題を修正

## [2.6.5](https://github.com/dongaba/TVerRec/releases/tag/v2.6.5)

### 2.6.5 Added

### 2.6.5 Changed

- Readmeを少し修正

### 2.6.5 Fixed

- v2.6.4で個別ダウンロードの修正を漏らしていた[不具合](https://github.com/dongaba/TVerRec/issues/22)を修正

## [2.6.4](https://github.com/dongaba/TVerRec/releases/tag/v2.6.4)

### 2.6.4 Added

### 2.6.4 Changed

- ファイルI/Oの削減による大幅高速化(条件により最大で数十～数百倍)
- ダウンロード対象外との照合を高速化

### 2.6.4 Fixed

## [2.6.3](https://github.com/dongaba/TVerRec/releases/tag/v2.6.3)

### 2.6.3 Added

### 2.6.3 Changed

### 2.6.3 Fixed

- youtube-dlのプロセス数取得の[不具合](https://github.com/dongaba/TVerRec/issues/21)を修正

## [2.6.2](https://github.com/dongaba/TVerRec/releases/tag/v2.6.2)

### 2.6.2 Added

### 2.6.2 Changed

- ハングアップ対策としてWebアクセスにタイムアウトを設定(system_setting.ps1で秒数を指定可能)
- Linuxでのyoutube-dlの多重度チェックをより正確に
- エラーハンドリングの改善
- TVer側の仕様変更により、番組名検索を廃止
- Windowsでの 処理の高速化

### 2.6.2 Fixed

- ダウンロード先ディレクトリが空の際にエラーとなる問題を修正
- LinuxとMacでファイル名・ディレクトリ名に使えない文字のチェックが不完全だったのを修正

## [2.6.1](https://github.com/dongaba/TVerRec/releases/tag/v2.6.1)

### 2.6.1 Added

### 2.6.1 Changed

### 2.6.1 Fixed

- youtube-dlの多重度チェックが正しく機能せずyoutube-dlを無限に起動していた問題修正

## [2.6.0](https://github.com/dongaba/TVerRec/releases/tag/v2.6.0)

### 2.6.0 Added

### 2.6.0 Changed

### 2.6.0 Fixed

- `system_setting.ps1`にTypoがあったのを修正

## [2.5.9](https://github.com/dongaba/TVerRec/releases/tag/v2.5.9)

### 2.5.9 Added

### 2.5.9 Changed

### 2.5.9 Fixed

- `$script:saveBaseDir`で指定されるディレクトリが空の際にエラーとなる[問題](https://github.com/dongaba/TVerRec/issues/19)を修正

## [2.5.8](https://github.com/dongaba/TVerRec/releases/tag/v2.5.8)

### 2.5.8 Added

### 2.5.8 Changed

### 2.5.8 Fixed

- Linux用の番組移動先先ディレクトリの指定が間違っている[問題](https://github.com/dongaba/TVerRec/issues/18)を修正

## [2.5.7](https://github.com/dongaba/TVerRec/releases/tag/v2.5.7)

### 2.5.7 Added

- PowerShell CoreがインストールされていないWindowsで実行した場合に、PowerShellを自動でインストールするか確認する機能を追加

### 2.5.7 Changed

- Windows PowerShellのサポートを終了(Windows PowerShellに起因する不具合が多いため。ご理解ください)

### 2.5.7 Fixed

## [2.5.6](https://github.com/dongaba/TVerRec/releases/tag/v2.5.6)

### 2.5.6 Added

### 2.5.6 Changed

- 標準のyoutube-dlをyt-dlpに変更
- 番組検証時のデコードオプションが設定されている際のメッセージの色を変更
- ソースコードの可読性を向上
- 番組検証時に検証結果をOK/NGで表示するように変更
- Linuxで一括ダウンロードを即時再実行できるように変更

### 2.5.6 Fixed

- Linuxでyoutube-dlの指定をyt-dlpにした際に、同時多重ダウンロードの上限が効いていなかった問題を修正
- 一部Linux環境でyoutube-dlの実行に失敗する問題の修正
- サンプルファイルの名称設定ミスを修正
- トップページの特集ページの処理のバグを修正

## [2.5.5](https://github.com/dongaba/TVerRec/releases/tag/v2.5.5)

### 2.5.5 Added

### 2.5.5 Changed

- TVerRecのバージョンアップチェック機能を改良
- コンソールウィンドウ内のプログレスバーを廃止
- コンソール表示を簡素化
- PowerShell Coreの存在チェックを改良(Microsoft Store版も判定可能に)
- ソースコードのリファクタリング
- 番組移動時に空ディレクトリを削除しない仕様に変更

### 2.5.5 Fixed

- ゴミファイルの削除が不完全な場合がある問題を修正
- ダウンロード対象外に入っている番組がダウンロードされることがある問題を修正

## [2.5.4](https://github.com/dongaba/TVerRec/releases/tag/v2.5.4)

### 2.5.4 Added

### 2.5.4 Changed

- Powershell Desktopで放送日のパースに失敗する問題を修正

### 2.5.4 Fixed

## [2.5.3](https://github.com/dongaba/TVerRec/releases/tag/v2.5.3)

### 2.5.3 Added

### 2.5.3 Changed

- 関数の引数チェックを厳密するように変更
- PowerShell Coreが使える際には、PowerShell Desktop用のファイルを生成しないように変更 (Windows限定)
- バージョンアップ時に設定ファイルがクリアされないようにする
- リアルタイム配信には対応していないため、ダウンロードを試みないように変更
- 番組説明の取得用URLの動的変化に対応
- ファイル名を生成する際に全角ピリオドも半角に変更するように変更

### 2.5.3 Fixed

- 空白を含むタイトル検索が正しく処理できていなかった問題を修正
- バージョンアップ通知が正しくされていなかった問題を修正

## [2.5.2](https://github.com/dongaba/TVerRec/releases/tag/v2.5.2)

### 2.5.2 Added

### 2.5.2 Changed

### 2.5.2 Fixed

- 一部変数の展開に失敗していたのを修正

## [2.5.1](https://github.com/dongaba/TVerRec/releases/tag/v2.5.1)

### 2.5.1 Added

- バージョンアップ時にリストファイル(Keywordファイル、Ignoreファイル)がクリアされないようにする

### 2.5.1 Changed

- TVerへのAPIコール数を削減し高速化
- ファイルアクセスを削減し高速化
- ソースコードのリファクタリングを実施
- GEO IPのチェックの完全廃止

### 2.5.1 Fixed

- トーストメッセージの誤植を修正
- エラーメッセージの誤植を修正

## [2.5.0](https://github.com/dongaba/TVerRec/releases/tag/v2.5.0)

### 2.5.0 Added

- 新着番組リストからのダウンロード機能を追加
- ランキングからのダウンロード機能を追加

### 2.5.0 Changed

- トップページの解析を最新のトップページレイアウトに合わせて改良
- ジャンルIDなどの指定による検索を変更し、タグ検索として新着番組以外からも対象を検索するように改良
- 指定可能な タグ検索 (旧ID検索) に使用するTagの最新化(Keyword.confを更新しています)
- 指定可能なTV局の最新化(Keyword.confを更新しています)
- 標準のyoutube-dlをytdl-patchedに変更
- ダウンロード対象外リストの判定を番組シリーズ名だけでなく番組名でも判定するように変更

### 2.5.0 Fixed

## [2.4.9](https://github.com/dongaba/TVerRec/releases/tag/v2.4.9)

### 2.4.9 Added

### 2.4.9 Changed

- youtube-dlの取得元を2箇所から選択できるように変更

### 2.4.9 Fixed

- 毎回yt-dlpがダウンロードされる問題を修正

## [2.4.8](https://github.com/dongaba/TVerRec/releases/tag/v2.4.8)

### 2.4.8 Added

### 2.4.8 Changed

- トースト表示時の不要なメッセージを削減
- youtube-dlを別バージョンに差し替え

### 2.4.8 Fixed

## [2.4.7](https://github.com/dongaba/TVerRec/releases/tag/v2.4.7)

### 2.4.7 Added

### 2.4.7 Changed

### 2.4.7 Fixed

- Windows用の起動BATがLOOPに失敗する不具合を修正 (泣)

## [2.4.6](https://github.com/dongaba/TVerRec/releases/tag/v2.4.6)

### 2.4.6 Added

### 2.4.6 Changed

### 2.4.6 Fixed

- Windows用の起動BATがLOOPに失敗する不具合を修正

## [2.4.5](https://github.com/dongaba/TVerRec/releases/tag/v2.4.5)

### 2.4.5 Added

- Windows向けトースト通知機能を追加

### 2.4.5 Changed

- バージョンアップ時にダウンロード履歴ファイルが上書きされないように修正
- Windowsの一括実行BATでキーボード入力による終了処理を追加

### 2.4.5 Fixed

- Windows PowerShell環境でダウンロードファイルの移動に失敗する不具合を修正

## [2.4.4](https://github.com/dongaba/TVerRec/releases/tag/v2.4.4)

### 2.4.4 Added

- ハートビート機能を追加

### 2.4.4 Changed

- ライセンスをApache 2ライセンスからMITライセンスに変更

### 2.4.4 Fixed

- ダウンロード履歴の引き落としがされない問題を修正

## [2.4.3](https://github.com/dongaba/TVerRec/releases/tag/v2.4.3)

### 2.4.3 Added

- ツールの自動アップデートを無効化するオプションを追加(「$true」で無効化。いずれも初期値は$false)
  - youtube-dlの自動アップデートを無効化 $script:disableUpdateYoutubedl = $true
  - ffmpegの自動アップデートを無効化$script:disableUpdateFfmpeg = $true

### 2.4.3 Changed

### 2.4.3 Fixed

## [2.4.2](https://github.com/dongaba/TVerRec/releases/tag/v2.4.2)

### 2.4.2 Added

- 番組検証の高速化オプションを2つ追加(「$true」で高速化。いずれも初期値は$false)
  - ffprobeを使った簡易検証 $script:simplifiedValidation = $true
  - 番組検証を全く行わない $script:disableValidation = $true
- 放送局ごとのディレクトリを作ってからダウンロードするオプションを追加(「$true」で有効化。初期値は$false)

### 2.4.2 Changed

- ダウンロードファイル検証時の冗長なメッセージを削除

### 2.4.2 Fixed

- ステータスバーが表示されない問題を修正

## [2.4.1](https://github.com/dongaba/TVerRec/releases/tag/v2.4.1)

### 2.4.1 Added

### 2.4.1 Changed

- user_setting.ps1にMacやLinux用の指定方法を追加

### 2.4.1 Fixed

- Linux/Macでyoutube-dlがダウンロードされない問題を修正
- Windows Power Shellで不要ファイル削除機能でエラーとなっていた問題を修正

## [2.4.0](https://github.com/dongaba/TVerRec/releases/tag/v2.4.0)

### 2.4.0 Added

- TVerのトップページに表示される番組をダウンロードするキーワード「toppage」を追加

### 2.4.0 Changed

- Invoke-WebRequestのプログレスバーを非表示に変更

### 2.4.0 Fixed

- youtube-dlがダウンロードされない問題を修正
- ffmpegがダウンロードされない問題を修正
- 一部ファイルの読み込みに失敗していた問題を修正

## [2.3.9](https://github.com/dongaba/TVerRec/releases/tag/v2.3.9)

### 2.3.9 Added

- TVerRec自身のバージョンチェック機能を追加

### 2.3.9 Changed

- `src`ディレクトリ内の構成を変更
- 設定ファイルの拡張子を変更
- Windows PowerShell環境用のソースコードの精製方法を変更

### 2.3.9 Fixed

- Invoke-Expressionの使用を中止
- ffmpegErrorLogのゴミが削除されなかった不具合を修正
- ffmpegのMac/Linux向けダウンロード機能が失敗する不具合を修正
- Windows PowerShell環境での複数のバグを修正

## [2.3.8](https://github.com/dongaba/TVerRec/releases/tag/v2.3.8)

### 2.3.8 Added

- TVerのリニューアルによりフリーワード検索の精度が大幅に下がっていますので、できればタレントID指定、番組ID指定でダウンロードしたほうが確実です。
- 同様にジャンル指定の精度も大幅に下がっているようですのでご注意ください。

### 2.3.8 Changed

- `conf/keyword.conf`をテキストエディターで開いてダウンロード対象のタレントの名前や番組名、ジャンル、TV局などを設定します
  - 不要なキーワードは `#` でコメントアウトするか削除してください。
  - 主なジャンルは網羅しているつもりですが、不足があるかもしれませんので、必要に応じて適宜自分で補ってください。
  - ダウンロード対象の指定の方法はいくつかありますが、現在のところaとbが確実にダウンロードする方法です。cとdとeはTVerの検索機能が改善されるまで番組を取りこぼす可能性や不要な番組が山ほどダウンロードされる可能性が高いです。
    1. **タレントID指定**(番組IDはTVerのサイトで確認できます)
    2. **番組ID指定**(番組IDはTVerのサイトで確認できます)
    3. **ジャンル指定**(事前に用意されているもののみ)
    4. **番組タイトル**のみを対象としたフリーワード検索
    5. **フリーワード指定**

### 2.3.8 Fixed
