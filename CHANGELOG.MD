# Change Log

## [3.5.0](https://github.com/dongaba/TVerRec/releases/tag/v3.5.0)

### 3.5.0 Added

- GUI設定画面に、起動時のPowerShellの新バージョン確認を無効化する設定(`$script:disableCheckPowerShellUpdate`)を追加
- 新世代API(`contents-api.tver.jp`)が返す放送局IDと放送局名の対応表`resources/broadcaster/broadcaster.conf`と、対応表から放送局名を取得する`Get-BroadcasterName`を追加。放送局名は放送局別フォルダ名などに使われるため、旧APIの`BroadcasterName`と同じ名称を登録している。対応表にない放送局IDの場合は、旧APIで放送局名を取得して警告を表示し、取得できた放送局名を対応表のID順の位置に自動で追記する(`Add-BroadcasterMapping`)。読み込み済みの対応表にも反映するため、次の番組からは警告も旧APIの呼び出しもなくなる
- 番組情報のシーズン名・エピソード番号・放送日の整形処理を新旧のAPIで共通にする`Format-VideoInfoText`と、JSONの入れ子のプロパティを安全に取得する`Get-JsonProperty`を追加
- ダウンロード対象外リストにマッチする番組名を一括で特定する`Find-IgnoreMatchedIndex`を追加
- 一括ダウンロードとリストダウンロードで、配信終了が近い番組から順にダウンロードするように変更(`Sort-EpisodeIDByEndAt`)。一括ダウンロードでは、キーワードごとではなく全キーワードを通して並べ替える。配信終了日時が分からない番組は番組情報を並列に先読みして取得し、それでも分からない番組は最後に回す
- 番組移動時に、移動先に同名で字幕付きのファイルがあり、移動元のファイルに字幕がない場合に、移動元のファイルを削除できる設定`$script:deleteSubtitleLessOnMove`を追加(GUI設定画面からも設定可能)。既定は従来どおり削除せず、ダウンロードディレクトリに残す(`$false`)
- 検索結果の件数表示で、ダウンロード履歴に字幕なしで記録されている番組(字幕の再確認の対象)があるときは、「新規ダウンロード対象」と「字幕の再確認対象」を分けて表示するように変更(`Get-VideoCountMessage`)。字幕の再確認の対象がなければ従来どおりの表示
- 放送局名の対応表(`broadcaster.conf`)に、秋田朝日放送(`aab`)、福井テレビ(`ftb`)、北陸朝日放送(`hab`)、京都放送(`kbs`)、福島放送(`kfb`)、山口放送(`kry`)、静岡朝日テレビ(`satv`)、山形放送(`ybc`)を追加
- TVerRecを動かすための準備ができているかを確認する診断(`win/diagnose.cmd`、`unix/diagnose.sh`)を追加。PowerShellのバージョン、TVerRecの置き場所、設定ファイル、フォルダへの書き込み、yt-dlp・ffmpeg・ffprobeの起動、Python(macOS・Linuxで、Pythonのスクリプトのyt-dlpを使う場合のみ)、キーワード、TVerへの接続を確認し、問題があれば直し方を表示する。設定ファイルがない状態でも実行でき、設定の変更や番組のダウンロードは行わない。最後に、GitHubのIssueなどに貼れる形でも結果を表示する(ユーザー名、フォルダの場所、トークン、プロキシのURLは伏せる)
- ブラウザーで操作するGUIを追加(Windowsは`win/TVerRec.cmd`、macOS・Linuxは`unix/TVerRec.sh`で起動)。Windowsの、これまでの専用のウィンドウで表示するGUIと同じく、各処理の実行と強制停止、実行ログの表示、個別ダウンロードのURLの入力、キーワード・ダウンロード対象外・ダウンロードリストのファイルの編集や表示、各フォルダを開く操作、設定画面(項目・説明・選択肢は、Windowsの設定画面の定義から作成)が使える。メイン画面は、左に処理の一覧(処理ごとに説明つき)、右に状態と実行ログを表示する。配色は、OSに合わせる・ライト・ダークから選べる(選んだ配色は、ブラウザーが覚える)。TVerRecを起動したPCのブラウザーからだけ開ける(`127.0.0.1`でのみ待ち受け、起動のたびに変わる合言葉を付けたURLで開く)。設定ファイル(`user_setting.ps1`)がまだ無い場合など、必要な設定が済んでいないときは、起動後に、フォルダの指定(無いフォルダは確認してから作成)、診断、試しに1本ダウンロード、番組選び、の順に案内する。この案内と診断は、画面の上の「初期設定と診断」からも開ける(`src/gui/gui_web.ps1`、`src/gui/gui_web_functions.ps1`、`resources/web`)
- ブラウザーで操作するGUIで、一括ダウンロードとループ実行の対象(`keyword.conf`)を、ファイルを編集せずに選べる画面を追加。TVerの番組・エピソード・タレントのページのURLを貼り付けると、名前つきで登録する(エピソードのURLは、その番組として登録する)。ジャンルや放送局などは一覧から選ぶ(一覧は`keyword.sample.conf`から作成)。変えた行だけを書き換え、ほかの行の並び順やコメントは変えない。これまでどおり、ファイルを直接編集することもできる
- ブラウザーで操作するGUIの設定画面(マイページ)に、マイページの番組のダウンロードに使う認証情報(`myPlatformUID`・`myPlatformToken`・`myMemberSID`)を、TVerのページから受け取る「TVerと連携」を追加。画面のボタンをブックマークに登録し、TVerのページで押すと、設定画面に値が入る。Chrome拡張機能(TVerRec Assistant)を使わずに、SafariやFirefoxでも使える。認証情報は、画面では伏せて表示する
- ブラウザーで操作するGUIに、起動中にもう一度起動すると、2つ目を起動せずに、起動中の画面をブラウザーで開き直す動作を追加。ブラウザーを閉じてしまったときに、TVerRecをもう一度起動すれば、画面に戻れる。開き直すだけのときは、更新の確認などの初期化を行わない。GUIを起動し直すとき(TVerRecを更新した後など)は、画面の「終了」ボタンで終了してから起動する。起動中のGUIの情報(ポート番号と合言葉)は、TVerRecのフォルダではなく、PCのユーザー専用のフォルダ(Windowsは`%LOCALAPPDATA%\TVerRec`、macOSは`~/Library/Application Support/TVerRec`、Linuxは`~/.local/share/TVerRec`)に置く(`src/gui/gui_web_instance_functions.ps1`)
- ブラウザーで操作するGUIのクイックリンクに、ダウンロード履歴(`history.csv`)とユーザー設定ファイル(`user_setting.ps1`)を追加。ダウンロードリスト(`list.csv`)と履歴は表で開き、絞り込みと並べ替えができる。リストは、番組ごとのダウンロードする・しないの切り替え、行の削除、項目の編集ができ、保存の前の内容を`list.csv.bak`に残す(履歴は表示だけ)。ユーザー設定ファイルは、PowerShellのスクリプトとして読めるときだけ保存する
- ブラウザーで操作するGUIの実行ログに、スクロールを止めるボタン、最新行に追いついて自動スクロールに戻すボタン、ログをコピーするボタンを追加
- Macで、Finderからダブルクリックしてブラウザー版のGUIを起動できる`unix/TVerRec.command`を追加。`unix/TVerRec.command`と`unix/TVerRec.sh`は、画面を開く前にPowerShellを確かめ、なければ入れ方を表示する。MacでHomebrewがある場合と、Debian・Ubuntuとその派生のLinuxの場合は、確認してからインストールする(Linuxでは、Microsoftの配布元を登録して`apt`で入れる。配布元にないUbuntu 25.04やARM版のUbuntuでは、公式の`.deb`を使う)。アップデート処理では、`unix/TVerRec.command`にも実行権限を付ける
- リリースを公開すると、配布用のzip(`TVerRec-<バージョン>.zip`)を作ってリリースに添付するワークフロー(`.github/workflows/release-zip.yml`)を追加。テストやDocker用など、使うだけなら不要なファイルを除いている
- ブラウザーで操作するGUIの番組選びの画面で、番組名で検索して、候補から選べるように変更(`Search-WebKeyword`)。配信中の回がある番組が見つかる。URLを貼り付ける方法も、同じ入力欄で使える
- ブラウザーで操作するGUIの番組選びの画面に、TVerのお気に入りに登録した番組・タレントを対象にする項目(`mypage/favorite`)を追加。TVerと連携していないときは、連携の画面を案内する
- リストダウンロードで、ダウンロードリスト(`list.csv`)の配信終了日時を過ぎた番組をスキップする設定`$script:skipEndedEpisodeInList`を追加(GUI設定画面からも設定可能)。スキップした本数を表示し、ダウンロードリストの内容は変更しない。配信終了日時が空の番組や、日時として読み取れない番組はスキップしない。リストの作成後に配信期間が延長された番組もスキップされるため、既定は従来どおりスキップしない(`$false`) #327
- 一括・リスト・個別ダウンロード、リスト作成、不要ファイル削除、整合性チェック、番組移動の各処理で、開始日時と終了日時を表示するように変更 #288
- ブラウザーで操作するGUIに、ダウンロードの統計を見る画面を追加。画面の上の「統計」から開き、週ごとの本数、キーワードごとの本数と最後にダウンロードした日(1本もダウンロードしていないキーワードも表示)、検証の結果と最近の失敗、番組の長さとファイルの大きさの合計、多い番組、放送局ごとの本数を、12週間・1年・全期間で表示する。ダウンロードと検証のたびに、履歴とは別のファイル(`db/download_stats.csv`)に1行ずつ記録し、履歴の保存期間を過ぎても残る。最初の1回は、いまの履歴から件数を引き継ぐ(過去の検証の失敗、長さ、大きさは引き継げない)。記録は外部に送信しない(`src/functions/tverrec_stats_functions.ps1`、`src/gui/gui_web_stats_functions.ps1`)

### 3.5.0 Changed

- macOS・Linuxで、Pythonを内蔵したyt-dlpをダウンロードするように変更し、Pythonとpycryptodomexのインストールを不要にした。これまでのPythonのスクリプトのyt-dlpは、次の更新確認のときに自動で入れ替わる(ファイルは約40MBになる)。`ytdl-patched`を使う場合と、内蔵したものが配布されていない32ビットのLinuxでは、これまでどおりPythonが必要
- GUIのラベル設定を、部品ごとに1行ずつ書く方式から、XAMLのName属性と`messages.json`の同名のキーを突き合わせて設定する方式(`Initialize-GuiLabel`)に変更。GUI部品を増やすときは、XAMLと`messages.json`の両言語に同じ名前を追加するだけでよい。`gui_main.ps1`と`gui_setting.ps1`で重複していた`Sync-WpfEvent`を`gui_wpf_functions.ps1`に共通化
- GUI設定画面(`gui_setting.ps1`)の、`user_setting.ps1`の読み書きの処理を、`user_setting_functions.ps1`の関数(`ConvertTo-SettingDisplayText`・`ConvertTo-UserSettingLine`・`Merge-UserSettingContent`・`ConvertTo-StopScheduleLine`・`Get-StopScheduleFromSetting`)に切り出し。画面(WPF)に依存しないため、WPFの無い環境でもテストできる。保存時に言語設定の入力欄が一時的に`ja-JP`に書き換わる副作用はなくなった
- Chrome拡張機能「TVerRec Assistant」をv0.2.1に更新。TVerの通信をブロックしてURLから`platform_uid`・`platform_token`・`member_sid`を拾う方式をやめ、開いているTVerのページが提供するSDK(`window.TVer.getStatus()`)から取得するように変更。TVerのAPI仕様変更の影響を受けにくくなり、Refreshボタンやエラーモーダルの自動クリックが不要になった。未ログインの場合は`platform_uid`・`platform_token`、TVer IDにログイン中の場合は`member_sid`を表示し、`user_settings.ps1`用の形式でコピーできる
- 字幕の有無を、エピソード情報のJSON(`isSubtitle`)から取得するように変更(`Get-VideoInfo`が`isSubtitle`を返し、`Get-VideoSubtitleStatus`が優先して使用)。取得できない場合は従来どおりyt-dlpで確認する
- 不要ファイルやリネームに失敗したファイルを削除する際に、削除するファイル名を表示するように変更
- GUI設定画面の各設定の説明に、既定値を追記
- キーワードサンプルファイル(`keyword.sample.conf`)に、ニュースのジャンルと放送局のtagを追加
- 番組検索のHTTPエラー(404など)の警告に、失敗したAPIのURLを併記するように変更(`platform_uid`・`platform_token`・`member_sid`は伏せ字)。tagなどの検索結果から再帰的に呼ばれるAPIで失敗した場合も、原因となったIDを特定しやすくした
- `Get-VideoInfo`が新世代API(`contents-api.tver.jp`の`v2/episodes`)から番組情報を取得するように変更。従来は`callEpisode`と`statics.tver.jp`の2回のAPI呼び出しが必要だったが1回になり、`platform_uid`・`platform_token`も不要。新世代APIから取得できない場合や、放送局IDが対応表にない場合は、従来の処理(`Get-VideoInfoLegacy`)にフォールバックする。新世代APIで取得した場合、戻り値の`versionNum`は`$null`になる(`Get-VideoInfo`の外では使用していない)
- 一括ダウンロードの待ち時間を短縮。youtube-dlの同時実行数が上限に達したときの空き確認の間隔を60秒から10秒に、番組ごとのyoutube-dl起動後の待機を5秒から1秒に変更(`Wait-YtdlProcess`、`Invoke-VideoDownload`)
- 一括ダウンロードで、番組ごとにダウンロード履歴(`history.csv`)の全件読み込みとダウンロード対象外リストの読み込みを行っていたのを、実行開始時に1回だけ読み込んで使い回すように変更(`Get-LatestHistoryCached`、`Add-LatestHistoryCache`、`Get-IgnoreListCached`を追加)。ダウンロードした番組の履歴はキャッシュにも反映する。履歴ファイルを共有している環境で、実行中に他のPCや別の処理が履歴ファイルを更新した場合は、更新日時とサイズの変化を検知して読み直す(`Sync-LatestHistoryCache`)
- 一括ダウンロードの番組抽出を高速化。キーワードごとに履歴の全件を処理して突き合わせていたのを、ダウンロード済みのエピソードIDをHashSetにして使い回すように変更(`Invoke-HistoryMatchCheck`)。あわせて、シリーズ・シーズン・タレントのAPI(`callSeriesSeasons`、`callSeasonEpisodes`、`callTalentEpisode`)の結果を、実行中だけ使い回すように変更し、キーワード間で同じIDを何度も取得しないようにした(`Get-SearchResult`)。実行中に追加された番組は、その実行中は反映されない
- 不要ファイル削除の「ダウンロード対象外の番組を削除します」で、ダウンロード先のフォルダ数 x ダウンロード対象外リストの行数だけ`Test-IgnoreMatch`を呼んでいたのを、`Find-IgnoreMatchedIndex`による一括判定に変更し短縮(`delete_trash.ps1`)。あわせて、一致したフォルダごとに行っていたダウンロード対象外リストの並べ替え(`Update-IgnoreList`)を、一致したタイトルごとに1回だけ行うように変更
- `update_ffmpeg.ps1`と`update_youtube-dl.ps1`の更新処理を、それぞれ`Update-Ffmpeg`・`Update-Ytdl`の関数にまとめ、スクリプトとして実行したときだけ環境設定と更新処理を行うように変更(動作は同じ。ドット読み込みでは更新処理を実行しないため、テストできるようになった)
- `tverrec_functions.ps1`(約3,500行)を用途別の12ファイル(`tverrec_startup_functions.ps1`、`tverrec_history_functions.ps1`、`tverrec_list_functions.ps1`、`tverrec_ignore_functions.ps1`、`tverrec_match_functions.ps1`、`tverrec_ytdl_functions.ps1`、`tverrec_download_functions.ps1`、`tverrec_schedule_functions.ps1`、`tverrec_cleanup_functions.ps1`、`tverrec_integrity_functions.ps1`、`tverrec_environment_functions.ps1`、`tverrec_move_functions.ps1`)に分割。`tverrec_functions.ps1`は、これらを順に読み込む。関数の中身は変更していない
- `common_functions.ps1`(約1,660行)を用途別の5ファイル(`common_system_functions.ps1`、`common_time_functions.ps1`、`common_string_functions.ps1`、`common_file_functions.ps1`、`common_toast_functions.ps1`)に分割し、`common_functions.ps1`はそれらを読み込む入口にした(関数の中身は変更なし)
- `Invoke-VideoDownload`(約180行)を、字幕の再確認(`Resolve-SubtitleRecheck`)、ダウンロード要否の判定(`Resolve-DownloadDecision`)、履歴の追記(`Save-VideoHistory`)、ディレクトリ作成とyoutube-dl起動(`Start-VideoDownloadProcess`)に分割し、本体は流れだけを書く形にした(動作は変更なし)
- `tver_functions.ps1`(約1,200行)を用途別の4ファイル(`tver_access_functions.ps1`、`tver_link_functions.ps1`、`tver_format_functions.ps1`、`tver_info_functions.ps1`)に分割し、`tver_functions.ps1`はそれらを読み込む入口にした(関数の中身は変更なし)
- `Update-Ffmpeg`(約270行)のOSごとの処理を、`Update-FfmpegWindows`・`Update-FfmpegLinux`・`Update-FfmpegMac`に分割し、`Update-Ffmpeg`は`-WhatIf`の確認とOSによる振り分けだけにした(動作は変更なし)
- `Invoke-VideoDownload`で3か所に重複していたダウンロード対象外リストとの照合を`Register-IgnoredVideo`に集約し、履歴・実ファイルの有無による分岐を整理(動作は変更していない)。`Invoke-Ytdl`と`Invoke-NonTverYtdl`で重複していた引数の組み立てとプロセス起動を`Get-YtdlCommonArgument`・`Get-YtdlMp4Argument`・`Start-YtdlProcess`に集約
- `Get-VideoInfo`と`Get-VideoInfoLegacy`で重複していた番組情報の整形とオブジェクト生成を、`Format-TitleText`・`Format-NarrowText`・`Format-BroadcastDateLabel`・`Format-DescriptionText`・`ConvertFrom-UnixTimeToJst`・`Build-VideoInfoObject`に集約。旧API側で項目が`$null`の場合に、メソッド呼び出しのエラーにならず空文字として扱うようになった
- `Get-VideoInfoLegacy`内の、コメントアウトされていたStreaks・BrightcoveからのM3U8取得処理(約70行)を削除
- `download_bulk.ps1`・`download_list.ps1`・`download_single.ps1`で重複していた、スクリプト終了時にバックグラウンドジョブを停止する処理の登録を`Register-JobCleanup`に集約
- `Register-JobCleanup`の終了時処理が、`-Action`内では`$script:jobList`を参照できず実際には何も停止していなかったため、`Get-Job`で対象を取得する方式に修正
- `Invoke-Ytdl`・`Format-VideoFileInfo`・`Show-VideoInfo`・`Show-VideoDebugInfo`・`Format-ListRecord`の引数`videoInfo`から不要な`[Ref]`を削除(オブジェクトの中身を読み書きするだけで、変数自体は差し替えていないため)
- `resources/lang/messages.json`から、使われていないメッセージ(`GenerateList`、`InvokeFfmpegDownloadFailed`、`followOSSetting`と、削除済みのStreaks・Brightcove関連4件)を削除
- `resources/lang/messages.json`の英語版に不足していた`UpdateFailed`を追加し、`ToolArchitectureNotIdentified2`で同じ引数が2回表示される誤りを修正
- リスト作成(`generate_list.ps1`)を高速化。一括ダウンロードと同じく、ダウンロード履歴・ダウンロード対象外リスト・検索結果を実行中だけ使い回し、履歴やリストとの照合を`Compare-Object`からHashSetに変更(`Select-UnregisteredEpisodeID`、`Get-DownloadedEpisodeIDSet`、`Get-ListedEpisodeIDSet`)。番組情報は、同時ダウンロードファイル数ずつ並列に先読みする(`Request-VideoInfoBatch`。先読みに失敗した番組は従来どおり個別に取得)
- ダウンロード履歴のキャッシュに、番組URL(`videoPage`)と保存先(`videoPath`)の索引を追加し、字幕の再確認と履歴の照合で番組ごとに全件を調べていたのをやめた(`Get-HistoryCacheIndex`、`Get-LatestHistoryRecord`)。履歴の追加は配列の作り直しからListへの追加に変更
- ffmpeg・ffprobe・yt-dlpの配置先を、`bin`直下から`bin/<OS>-<アーキテクチャ>`(`bin/windows-x64`、`bin/macos-arm64`、`bin/linux-x64`など)に変更(`Get-FfmpegBinDir`、`Get-YtdlBinDir`)。TVerRecのフォルダを複数のOSで共有していても、互いのffmpeg・yt-dlpを上書きしない。旧配置(`bin`直下)のものがその環境で起動できる場合は、起動時に新しい配置先へ引き継ぎ、旧配置のものは削除する(`Initialize-FfmpegBinDir`、`Initialize-YtdlBinDir`)。yt-dlpのプラグインは`bin/yt-dlp-plugins`のままで、`--plugin-dirs`で読み込む(yt-dlp・yt-dlp-nightlyのみ)
- ffmpeg・yt-dlpの更新で、ダウンロードと展開をOSの一時フォルダで行い、起動を確認できたものだけを配置先に入れ替えるように変更(`New-ToolWorkDir`、`Install-ToolFile`)。更新に失敗しても、配置先のファイルは壊れない
- ファイル名・フォルダ名に含まれる`$`とバッククォートを、全角(`＄`、`｀`)に置換するように変更(`Remove-SpecialCharacter`)。macOS・Linuxでは、ダウンロード後のリネームのコマンドがシェルに展開されて失敗していたため。同じ共有フォルダを複数のOSで使っても同じ名前になるよう、OSに関係なく置換する
- ダウンロード履歴の整合性チェック(`validate_video.ps1`)で、番組ファイルが存在しない番組はffprobe・ffmpegで検証せず、警告を出してまとめて「チェック失敗」として履歴に記録するように変更(`Update-MissingVideoHistory`)。保存先のフォルダにアクセスできない場合は、全件を失敗扱いにしないよう中断する
- ダウンロード履歴の更新に失敗したときの警告に、例外の内容も表示するように変更
- ダウンロード後のリネームに失敗したときに、エラーの内容をyoutube-dlのログに残すように変更。`debug_console.ps1`の終了時にタイムアウト監視ジョブが残らないようにし、`Get-VideoInfoLegacy`の案内を追加
- `resources/geoip/jp.csv`を最新のAPNICの割り当て情報に更新
- 改行コードをLFに統一する`.gitattributes`を追加(Windows用の`cmd`・`bat`・`wsb`・`xaml`はCRLFのまま)
- テストをPester 6にそろえ、GitHub ActionsでもPester 6をインストールして実行するように変更
- GitHub Actionsの`actions/checkout`、`docker/metadata-action`、`docker/setup-qemu-action`、`docker/setup-buildx-action`、`docker/login-action`、`docker/build-push-action`を更新し、DependabotのPRを`dev`ブランチに作成するように設定
- 設定やツールの不備などで処理を終了するときに、エラーの内容に加えて、確認する場所・直し方・Wikiのリンクを表示するように変更(`New-GuidedError`)。対象は、ユーザ設定の未完了、ダウンロード先・作業ディレクトリの未指定や不在、youtube-dl・ffmpeg・ffprobeの不在、キーワードの未設定、TVerのトークンの取得失敗(場所やWikiのリンクは、案内できるものがある場合だけ表示)。これらのエラーでは、スタックトレースを表示しない
- 無限一括ダウンロードの起動時に作成するPIDファイル(`pid-<ホスト名>.txt`)の作成先を、`win`・`unix`フォルダから`log`フォルダに変更(`start_tverrec`・`stop_tverrec`)。旧バージョンで起動したままのものも、`win`・`unix`フォルダのPIDファイルを使って`stop_tverrec`で停止できる。`win`・`unix`フォルダに残ったPIDファイルは、次に`start_tverrec`で起動したときか、`stop_tverrec`で停止に使ったときに削除する
- youtube-dlとffmpegのウィンドウの表示方法(`$script:windowShowStyle`、Windowsのみ)の説明に、既定値の`Minimized`では、ウィンドウが作成されるたびに入力中のウィンドウからフォーカスが移ることと、`Hidden`を設定すると避けられることを追記。既定値は変更なし #299
- Windowsの`win/TVerRec.cmd`で起動するGUIを、専用のウィンドウで表示するGUIから、ブラウザーで操作するGUIに変更。これまでのGUIは、`win/TVerRec_Legacy.cmd`で起動できる(画面と動作は変更なし)。`win/TVerRec.cmd`へのショートカットは、更新後は、ブラウザーで操作するGUIを開く。ブラウザーで操作するGUIでは、起動用のウィンドウ(コンソール)が、GUIを使っている間、表示されたままになる
- 整合性検証の設定の説明を変更。ffmpegのデコードオプション(`$script:ffmpegDecodeOption`)とソフトウェアデコードの強制(`$script:forceSoftwareDecodeFlag`)に、ハードウェアアクセラレーションで検証が速くなるか遅くなるかは環境によって異なることと、その目安を追記。番組検証の簡素化(`$script:simplifiedValidation`)に、途中のデータが壊れた番組や、末尾が欠けた番組を見逃すことがあることを追記
- ブラウザーで操作するGUIの初期設定で、保存先と作業用のフォルダに、おすすめの場所を最初から入れておくように変更。そのまま「次へ」を押すと、フォルダを自動で作る
- Windowsの`win/TVerRec.cmd`で、PowerShell Coreをインストールした後、起動し直さなくても、そのまま続けてGUIを開くように変更。インストールしたものが見つからない場合は、これまでどおり再実行を案内する。インストールの案内は、日本語に加えて英語でも表示する
- PowerShellの新しいバージョンの案内に、入れ方に合わせた更新のコマンド(winget、Homebrew、apt)を表示するように変更。入れ方が分からない場合は、入れ方を説明したページのURLを表示する(`Get-PowerShellUpdateCommand`を追加)
- パスに空白を含むフォルダに置いても、TVerRecを使えるように変更
- 使われていないスクリプト(`src/generate_list_child.ps1`、`src/functions/initialize_child.ps1`)を削除。更新したときに、利用者の環境からも削除する
- デバッグ用コンソールの起動ファイル(`win/debug_console.cmd`、`unix/debug_console.sh`)を削除。開発で使うときは、`src/debug_console.ps1`をPowerShellから実行する
- ブラウザーで操作するGUIのボタンの絵文字を、OSによって見た目の変わらないアイコン(`resources/web/index.html`の中のSVG)に変更

### 3.5.0 Fixed

- GUI設定画面で、値に単一引用符(`'`)を含む設定を保存すると、`user_setting.ps1`が壊れる問題を修正。保存時に`''`にエスケープし、読み込み時に元に戻すようにした
- ダウンロード履歴(`history.csv`)を整理する`Optimize-HistoryFile`と`Limit-HistoryFile`が、履歴ファイルを直接上書きしていたため、書き込み中にGUIの「処理停止」などで強制停止されると履歴が途中で切れる恐れがあった問題を修正。一時ファイルに書き出してから置換する`Save-HistoryFile`を追加し、書き込みに失敗・中断しても元の履歴を保持するように変更(置換時は直前の履歴を`history.csv.bak`に退避)。整理の結果が0件になる場合は、空ファイルではなくCSVヘッダーだけを残す
- ダウンロードスケジュールによる停止(`Suspend-Process`)で、停止時間帯に23時台を含めると、翌日0時ではなく約24時間後まで待機してしまう問題を修正
- `Save-HistoryFile`に`$null`を渡すと例外になる問題を修正(0件として扱い、ヘッダーのみを残す)
- `Wait-DownloadProcess`が参照するメッセージ`WaitingDownloadProcess`が`messages.json`に存在しなかった問題を修正
- yt-dlpのタイムアウト監視ジョブ(`Invoke-Ytdl`、`Invoke-NonTverYtdl`)にプロセスIDなどが渡されておらず、タイムアウトしてもyt-dlpが強制終了されなかった問題を修正
- デバッグモードでyt-dlpの起動に失敗すると、後処理で例外が発生して元のエラーが隠れる問題を修正(`Invoke-Ytdl`)
- ダウンロード対象外リスト(`ignore.conf`)が存在しない場合に、`Read-IgnoreList`が読み込み失敗の例外にならず空として扱っていた問題を修正(読み込み失敗として例外にする)
- `Get-FileNameWoInvalidChar`が、Windowsでは`*?<>|`をファイル名から単純に除去し、macOS・Linuxと結果が異なっていた問題を修正(OSによらず`-`に置換)
- 新バージョンの通知で表示する変更履歴の対象を、文字列比較で判定していたため、`3.10.0`が`3.9.0`より古いと扱われ、変更履歴が表示されない問題を修正(`Invoke-TVerRecUpdateCheck`。`Compare-Version`で比較する)
- `update_ffmpeg.ps1`で、WindowsとLinuxのffmpegのバージョン表記が想定外の形式(ディストリビューション版の`6.1.1-3ubuntu5`など)だと、バージョン不明として扱わずに例外で終了する問題を修正
- ダウンロード履歴(`history.csv`)を読み込めなかった場合に、`Get-LatestHistory`が警告だけで空の履歴として続行し、全番組が未ダウンロード扱いになる恐れがあった問題を修正(読み込み失敗として例外にして中断する)
- 放送局名の対応表(`broadcaster.conf`)を読み込めなかった場合に、`Get-BroadcasterName`が警告を出さず(読み込み失敗が捕捉されず)に処理が続行していた問題を修正(読み込み失敗として扱う)
- 履歴ファイル(`history.csv`)が存在しない場合に、`Optimize-HistoryFile`の読み込み失敗が捕捉されず、警告ではなくエラーが画面に出ていた問題を修正
- ffmpegの更新で、配布物にffmpegが含まれていないなどで配置(`Move-Item`)に失敗しても、ワイルドカードが何にも一致しないとエラーにならず、失敗が警告されないまま「更新後のバージョン取得に失敗」などの別のエラーになっていた問題を修正(配置前に対象の有無を確認し、なければ配置の失敗として警告して中断する)
- ffmpegの整合性チェック、yt-dlpの起動時のログファイル作成、番組フォルダの作成に失敗しても、`New-Item`の失敗が捕捉されず、警告を出して中断する処理に入らないまま後続の処理が続行していた問題を修正(`-ErrorAction Stop`を指定)
- `Get-LinkFromKeyword`でリンクの種類を指定しなかった場合に、警告を出したあとも空のURLで検索を呼び出して引数エラーになっていた問題を修正(警告を出して終了する)
- `move_video.ps1`と`delete_trash.ps1`の空フォルダ・無視フォルダの削除で、削除に失敗してもエラーが捕捉されず警告が出ない問題を修正(`-ErrorAction Stop`を指定)。空フォルダ削除の逐次処理は従来エラーを握りつぶしていたが、失敗時に警告を出すようになる
- GUI設定(`gui_setting.ps1`)で設定ファイル末尾の読み込みに失敗しても警告が出ない問題を修正
- 整合性チェック(`Invoke-IntegrityCheck`)が、ffmpegの出力が30行を超えただけで、終了コードが0の正常な番組ファイルをNGと判定して削除していた問題を修正。出力には警告や非推奨の通知などエラーではない行も含まれ、ffmpegのバージョンで増減するため、合否は終了コードだけで判定する。出力が30行を超えた場合は、行数と先頭の数行を警告に表示するだけで、ファイルは削除しない。ffmpegのエラーログを読み込めなかった場合も、警告を出して終了コードだけで判定する
- `Invoke-IntegrityCheck`と`Remove-UnMovedTempFile`で、ファイルの削除に失敗しても警告が出ない問題を修正(`-ErrorAction SilentlyContinue`により`catch`に届いていなかった)
- `Remove-Variable`が`return`の後ろにあり実行されないコードを削除(`common_functions.ps1`、`tver_functions.ps1`、`tverrec_functions.ps1`)
- ffprobe・ffmpegを起動できない場合(更新中で存在しない、別のOS・アーキテクチャ用のバイナリ、実行権限がないなど)に、整合性チェックがNGと判定して番組ファイルを削除していた問題を修正。履歴を未チェックに戻して検証を中断し、次回の実行で再検証する
- 整合性チェックでNGになった番組ファイルを削除できなかったときに、履歴を未チェックに戻し、原因を警告に表示するように修正(`Remove-VideoFileSafely`)。削除できなかった番組は、同じ実行の中では繰り返しチェックせず、次回の実行で再チェックする(`Select-UnvalidatedHistory`)
- macOSでSMBの共有フォルダを使っている場合に、濁点・半濁点付きの名前の番組でダウンロード・整合性チェック・削除に失敗する問題を修正。SMB上の名前は各OSが正規化しないため、macOSが作る分解形式(NFD)の名前と、Windows・Linuxが作る合成形式(NFC)の名前が混在する。親フォルダの一覧から実在する名前に解決する`Resolve-ExistingPath`を追加し、整合性チェック・ダウンロード・移動の存在確認とパスに適用した。あわせて、ファイル名・フォルダ名の切り詰めをNFDのバイト数で数えるように変更(`Get-FileNameByteCount`)
- 番組名に`[`や`]`を含む場合に、ファイルやフォルダの存在確認・列挙でワイルドカードとして扱われる問題を修正(`-LiteralPath`を指定)
- 長いファイル名・フォルダ名の切り詰めで、絵文字などを途中で切って例外になる問題を修正(`Limit-FileNameByteCount`)
- 半角カタカナの濁点・半濁点が、実行によっては全角に置換されず残ることがある問題を修正(`Get-NarrowChar`。「ｶﾞ」より先に「ｶ」が置換されることがあったため、長いものから置換する)
- `Remove-SpecialNote`が、《》や【】で囲まれた長い注釈が1つあると、`【再】`などの短い注釈まで削除していた問題を修正(括弧の組ごとに長さを判定する)
- 番組情報の表示で、番組名の中の`mp4`・`ts`という文字まで消えていた問題を修正(`Show-VideoInfo`。末尾の拡張子だけを取り除く)
- GUIの「処理強制停止」で処理が止まらず、GUIが固まる問題を修正。ジョブの停止を非同期で要求し、ジョブを止めても残るyoutube-dl・ffmpeg・ffprobe・タイムアウト監視のプロセスを、プロセスツリーごと終了する。強制停止後のステータス表示が「処理完了」で上書きされないようにした
- 終了時やCtrl+Cでの中断時に、`Register-JobCleanup`の終了時処理がイベント購読のジョブ(PSEventJob)まで破棄し、PowerShellが異常終了する問題を修正。あわせて、`Register-JobCleanup`を呼ぶたびに終了時処理の購読が増えないようにした
- yt-dlpのタイムアウト監視が、プロセスIDだけで監視対象を判定していたため、yt-dlpの終了後に同じプロセスIDが再利用されると、別のプロセスを強制終了する恐れがあった問題を修正(プロセスの開始時刻も確認する)
- 帯域制限(`$script:rateLimit`)が、yt-dlpに渡すときに整数のMB/sに切り上げられ、設定値が小さいと設定より何倍も速くなる問題を修正(1スレッドあたりのバイト/秒で渡す)。同時ダウンロード数(`$script:parallelDownloadNumPerFile`)が0や空の場合にゼロ除算になる問題も修正
- Windowsでダウンロード先や作業ディレクトリが`D:`のようにドライブ名だけの場合に、末尾に`\\`を付けてyt-dlpに渡す処理が機能していなかった問題を修正(`Format-YtdlDirPath`)
- 共有フォルダ上の履歴ファイル(`history.csv`)が他のPCの処理などに一時的に開かれていると、追記に失敗して履歴を取りこぼすことがある問題を修正。間隔をあけて最大5回再試行する`Add-CsvRecordWithRetry`を追加
- 同じ秒に追記された履歴レコードのうち、`videoValidated`の値が大きいほうを最新として扱っていたため、先に追記された「チェック失敗」が、後から追記された「チェック済」を覆ってしまう問題を修正(後から追記したほうを最新とする)
- リネームに失敗したファイルの列挙を、`cmd`・`find`経由から.NETによる列挙に変更。コードページ932などで表せない文字を含むパスが文字化けし、削除できない警告が出続ける問題を修正(`Remove-UnRenamedTempFile`)
- ffmpeg・yt-dlpの更新で、最新バージョンを読み取れなかった場合に、未導入でも「最新です」と表示して導入されない問題を修正(取得失敗として警告を出して中断する)
- ループ処理(`loop.ps1`)で、待機時間(`$script:loopCycle`)の100秒未満の端数を待たず、100秒未満を指定すると待機なしで繰り返していた問題を修正
- 不要ファイル削除(`delete_trash.ps1`)で、移動先の不要ファイルの削除(`$script:cleanupSaveBaseDir`)が、v3.4.6以降エラーになり、何も削除していなかった問題を修正。この設定を有効にしている場合は、移動先の`*.jpg`・`*.webp`・`*.srt`・`*.vtt`などが、再び削除されるようになる
- 不要ファイル削除(`delete_trash.ps1`)で、ダウンロード先が空の場合や、ダウンロード対象外リストに番組が登録されていない場合に、以降の空フォルダの削除と完了の表示を行わずに終了していた問題を修正
- GUI設定画面で、`$`・`{`・`}`を含む値(`\\nas\video$\TVer`のようなパス、パスワードに`$`を含むプロキシのURL、`--exec "touch {}"`のようなオプションなど)を保存すると、引用符なしで書き出され、`user_setting.ps1`を読み込めなくなる問題を修正。PowerShellの式として解釈できる値(`$env:TEMP`、`"$HOME/TVer"`、`Join-Path $HOME 'TVer'`など)だけをそのまま書き出し、それ以外は文字列として書き出す(`Test-UserSettingExpression`)。あわせて、ディレクトリやTVerのIDなどの文字列の設定に数字だけの値を入力すると、数値として書き出されていた問題を修正(数値として書き出すのは、数値の設定項目のときだけ)
- GUI設定画面で、`user_setting.ps1`の手で書き換えた行を読み込んで保存すると、値が変わってしまう問題を修正。二重引用符で囲んだ文字列(`"D:\TVer"`)は引用符ごと、行末にコメントのある行(`3600 # 1時間`)はコメントごと、文字列として書き出されていた。行をPowerShellとして解釈し、値の部分だけを画面に表示する(`Get-UserSettingAssignment`)。また、`[Environment]::GetFolderPath('MyVideos')`や`5 * 1024`のように`$`・`{`・`}`を含まない式は、文字列として書き出されていたため、画面で変更していなければ式のまま書き出す。あわせて、`’`などPowerShellが単一引用符として扱う文字を含む値を保存すると、`user_setting.ps1`を読み込めなくなる問題を修正
- ダウンロード対象外リスト(`ignore.conf`)の並べ替え(`Update-IgnoreList`)で、リストの読み込みに失敗すると、番組が1件もない内容で上書きし、登録済みの番組をすべて失う問題を修正(警告を出して、元のファイルを変更しない)
- 字幕が追加された番組の再ダウンロード(`$script:redownloadWhenSubtitleAdded`)で、TVerでは字幕ありなのに、ダウンロードしたファイルに字幕が入らない番組を、実行のたびに再ダウンロードし続ける問題を修正。字幕の追加による再ダウンロードは1番組につき1回だけにし、ダウンロード履歴の`subtitle`列に`2`(再ダウンロード済み)を記録して、以後は再確認の対象にしない
- TVerRecを置いたフォルダのパスに`gui`という文字が含まれていると(ユーザー名が`guido`の場合など)、起動時のロゴの表示と、youtube-dl・ffmpeg・PowerShellの更新確認、pycryptodomexの導入確認が行われない問題を修正(スクリプトのファイル名で判定する`Test-GuiScriptPath`を追加)
- 統計情報として送信する設定値に、プロキシのURL(`$script:proxyUrl`)、youtube-dlの追加オプション(`$script:ytdlOption`)、HTTPヘッダ(`$script:ytdlHttpHeader`)が含まれていた問題を修正。自由に記述できて認証情報を書ける項目のため、送信しない(`Get-StatisticsEventParam`)。あわせて、`user_setting.ps1`に利用者が独自に定義した変数も送信の対象になっていたため、`system_setting.ps1`にある設定項目だけを対象にするように変更(`Get-Setting`)
- 統計情報として送信する設定値が31項目あり、Googleアナリティクスが1つのイベントで記録できる上限(25項目)を超えていた問題を修正。数値の調整項目(`$script:loopCycle`、`$script:multithreadNum`、`$script:guiRefreshIntervalMs`、`$script:rateLimit`)、ffmpegのデコードオプション(`$script:ffmpegDecodeOption`)、ウィンドウの表示方法(`$script:windowShowStyle`)を送信しないようにして、25項目に収めた(`Get-StatisticsEventParam`)
- GUIで、処理が終了する直前に出力した内容が、実行ログに表示されないことがある問題を修正。ジョブの出力を取得した後で終了を確認していたため、取得から確認までの間に出力して終了したジョブを、その出力を取得しないまま削除していた。終了の確認を、出力の取得より前に行うように変更
- `unix`フォルダのシェルスクリプトを、`unix`フォルダ以外をカレントディレクトリにして実行すると動かない問題を修正。あわせて、処理がエラーで終了しても「Completed ...」と表示して終了コード0を返していたのを、エラーで終了したことを表示してPowerShellの終了コードを返すように変更し、PowerShell(`pwsh`)が入っていない場合は、入れ方を案内して終了するようにした(共通処理を`unix/common.sh`に追加)
- ダウンロード履歴(`history.csv`)とダウンロード対象外リスト(`ignore.conf`)の更新で、ファイルの置き換えに失敗し続けた場合に、内容のコピーで上書きするように変更(`Move-TempFileOver`)。置き換えに対応していない共有フォルダなどで、履歴を保存できない問題への対策。コピーにも失敗した場合は、元の内容に戻してエラーにする #320
- macOSで、ffmpeg 9.0以降に更新すると番組をダウンロードできず、整合性チェックがNGになることがある問題を修正。ffmpeg 9.0から接続先の証明書の検証が既定で有効になったが、macOS用のffmpegは証明書の一覧を見つけられず、pycryptodomexがなくffmpegがダウンロードを受け持つ場合に接続が失敗していた。起動時に、macOSの証明書の一覧(`/etc/ssl/cert.pem`)を環境変数`SSL_CERT_FILE`で指定する(`Initialize-FfmpegCertificate`。利用者が`SSL_CERT_FILE`か`SSL_CERT_DIR`を設定している場合は変更しない) #308
- 無限一括ダウンロードの停止(`stop_tverrec`)が、PIDファイルのプロセスIDだけで停止する対象を判定していたため、`stop_tverrec`を使わずに終了したあとに同じプロセスIDが再利用されると、別のプロセスを強制終了する恐れがあった問題を修正(無限一括ダウンロードを実行しているプロセスであることを確認してから停止する。Windowsは`find_loop_process.ps1`で確認する)。あわせて、macOS・Linuxで、起動したターミナルを閉じたあとや、同じシェルから他のプログラムも起動しているときに停止できない問題を修正(PIDファイルに`start_tverrec.sh`自身のプロセスIDを記録する)
- macOS・Linuxで、無限一括ダウンロードを`stop_tverrec.sh`で停止しても、実行中のyt-dlpやffmpegは止まらず、そのダウンロードが終わるまで動き続けていた問題を修正(無限一括ダウンロードが起動したプロセスも、あわせて停止する。Windowsは、以前から停止していた)
- macOS・Linuxで、yt-dlpのタイムアウト監視がyt-dlpを強制終了しても、yt-dlpが起動したffmpegなどのプロセスは終了せず、動き続けることがあった問題を修正(yt-dlpが起動したプロセスも、あわせて強制終了する。Windowsは、以前から終了していた)
- yt-dlpのタイムアウト監視がyt-dlpを強制終了しても、強制終了したことを知らせる警告が表示されていなかった問題を修正(ダウンロードの空きを待つときと、ダウンロードの終了を待つときに表示する)
- 整合性チェックの途中でTVerRecやPCが止まると、履歴に「チェック中」のまま残った番組が、ほかに未チェックの番組がない限り、チェックし直されない問題を修正(チェックを始めてから6時間が過ぎた番組を、未チェックに戻してチェックする。`Reset-StalledValidation`)
- 無限一括ダウンロードの起動(`start_tverrec`)を、同じPCで2回実行すると、二重に動き、先に起動したほうを`stop_tverrec`で停止できなくなる問題を修正(すでに動いていれば、メッセージを表示して起動しない)
- 複数のPCなどで、一括ダウンロードやリストダウンロードを同時に実行すると、同じ番組を二重にダウンロードすることがある問題を修正(ダウンロードを始める直前に履歴を確認し、ほかの処理が先に始めた番組はスキップする)
- アップデート(`update_tverrec`)で、上書きできないファイルがあっても、古いファイルを残したまま「アップデートを終了しました」と表示して正常終了していた問題を修正(配置できなかったファイルを表示して、失敗として終了し、バージョンは古いままにする。TVerRecを終了してから、もう一度アップデートすれば完了する)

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
