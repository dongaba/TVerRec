###################################################################################
#
#		システム設定
#
###################################################################################
#----------------------------------------------------------------------
#	「#」or「;」でコメントアウト
#	このファイルに書かれた内容はそのままPowershellスクリプトとして実行。
#----------------------------------------------------------------------
Set-StrictMode -Version Latest
$InformationPreference = 'Continue'

#----------------------------------------------------------------------
#	基本的な設定
#----------------------------------------------------------------------

# ダウンロード先のフルパス(絶対パス指定)
#　ダウンロード先とは、ダウンロードが終わった動画ファイルが配置される場所です。
#　例えばC:\Users\yamada-taro\Videoにダウンロードするのであれば
#　$script:downloadBaseDir = 'C:\Users\yamada-taro\Video' と設定します。
#　MacOSやLinuxでは $script:downloadBaseDir = '/mnt/Work' や
#　$script:downloadBaseDir = '/Volumes/Work' などのように設定します。
$script:downloadBaseDir = ''

# ダウンロード中の作業ディレクトリのフルパス(絶対パス指定)
#　作業ディレクトリは、動画のダウンロード中に処理途中のファイルが配置される場所です。
#　多数のファイルが作成され読み書きが多発するので、SSDやRamDriveなどの
#　高速なディスクを指定すると動作速度が向上します。
#　例えばC:\Tempにダウンロードするのであれば $script:downloadWorkDir = 'C:\Temp' と設定します。
#　MacOSやLinuxでは $script:downloadWorkDir = '/var/tmp' や
#　$script:downloadWorkDir = '/Volumes/RamDrive/Temp' などのように設定します。
$script:downloadWorkDir = ''

# 移動先のフルパス(絶対パス指定)
#　移動先とは、動画ファイルを最終的に整理するためのライブラリ等が配置されている場所です。
#　規定の設定では設定されていません。
#　ダウンロード先のディレクトリで動画を再生するのであれば、指定しなくてもOKです。
#　例えばC:\TverLibraryを移動先にするのであれば
#　$script:saveBaseDir = 'C:\TverLibrary' と設定します。
#　複数のディレクトリを移動先として指定する場合には
#　$script:saveBaseDir = 'V:;X:' のようにセミコロン区切りで複数指定可能です。
#　ただし、移動先の中に同じ名前の番組フォルダが2つ以上ある場合には、どちらに移動するかを決められないため、その番組は移動しません。
#　MacOSやLinuxでは $script:saveBaseDir = '/var/Video' や
#　$script:saveBaseDir = '/Volumes/RamDrive/Video' などのように設定します。
$script:saveBaseDir = ''

#----------------------------------------------------------------------
#	高度な設定
#----------------------------------------------------------------------

# 同時ダウンロードファイル数
#　同時に並行でダウンロードする番組の数を設定します。
#　ここの数字を増やすことで同時ダウンロード数を増やすことはできますが、
#　PCへの負荷が高まり逆にダウンロード効率が下がるのでご注意ください。
$script:parallelDownloadFileNum = 5

# 番組あたりの同時ダウンロード数
#　それぞれの番組をダウンロードする際の並行ダウンロード数を設定します。
#　ここの数字を増やすことで同時ダウンロード数を増やすことはできますが、
#　PCへの負荷が高まり逆にダウンロード効率が下がるのでご注意ください。
$script:parallelDownloadNumPerFile = 10

# youtube-dlのタイムアウト時間(秒)
#　たまにyoutube-dlのプロセスがフリーズしてしまうことがあり、
#　永遠にyoutube-dlの終了を待ち続けてしまうことがあります。
#　ここで設定した時間内にそれぞれのyoutube-dlのプロセスが完了しない場合に強制終了させることができます。
#　0を設定するとタイムアウトしないようになります。
$script:ytdlTimeoutSec = 0

# 作業フォルダの最低容量(MB)
#　作業フォルダの容量が少ないときに処理を中断するための設定です。
#　ダウンロード開始時点で作業フォルダが設定値を下回った場合にダウンロードを中断します。
#　0を設定する中断しないようになります。
$script:minDownloadWorkDirCapacity = 1000

# ダウンロード先フォルダの最低容量(MB)
#　ダウンロード先フォルダの容量が少ないときに処理を中断するための設定です。
#　ダウンロード開始時点でダウンロード先フォルダ容量が設定値を下回った場合にダウンロードを中断します。
#　0を設定する中断しないようになります。
$script:minDownloadBaseDirCapacity = 1000

# ループ処理の間隔(分)
#　1回分の処理が終わってから、次の回を始めるまで待つ時間を、分で指定します。
#　以前の$script:loopCycle(秒)が user_setting.ps1 に書かれていれば、分に直して使います。
$script:loopIntervalMin = 60

# 起動時に、「ループ実行」を自動で始めるPC
#　GUIを起動したら、「ループ実行」(無限一括ダウンロード)を自動で始めるPCの名前を指定します。例えば $script:guiStartLoop = 'my-pc' と設定します。
#　複数のPCで同じ設定を使う場合は、'my-pc,living-pc' のようにカンマ区切りで複数指定できます。書いていないPCでは、自動で始めません。
#　$trueに設定すると、この設定を使うすべてのPCで始めます。空のままにすると、自動で始めません。
#　エラーで止まったときは、1分後に始め直します。画面で強制停止したときは、始め直しません。
$script:guiStartLoop = ''

# マイページ処理用UIDとToken(TVerを匿名で利用する場合)
#　TVerIDを登録しない状態で、マイページに登録したお気に入りやあとでみる、続きから再生などを
#　TVerRecでダウンロードするためのplatform_uidとplatform_tokenを指定します。
#　TVerIDを登録しないで利用する場合、これを指定しないとマイページ配下の番組はダウンロードできません。
#　platform_uidとplatform_tokenはブラウザの開発者ツール、またはChrome拡張機能TVerRec Assistantを使って確認できます。
#　詳細はWiKiの[platform_uid、platform_token、member_sidの取得]を参照してください。
$script:myPlatformUID = ''
$script:myPlatformToken = ''

# マイページ処理用memberSID(TVerをユーザ登録して利用する場合)
#　TVerIDを登録した状態で、マイページに登録したお気に入りやあとでみる、続きから再生などを
#　TVerRecでダウンロードするためのmember_sidを指定します。
#　TVerIDを登録した状態でマイページに保存した番組をダウンロードするには、これを指定しないとダウンロードできません。
#　memberSIDはブラウザの開発者ツール、またはChrome拡張機能TVerRec Assistantを使って確認できるようになる予定です。
#　詳細はWiKiの[platform_uid、platform_token、member_sidの取得]を参照してください。
$script:myMemberSID = ''

# 並列処理の有効化
#　並列処理を有効化して処理を高速化するかを設定します。
#　ただし、並列処理を有効化すると履歴ファイルやダウンロード対象外リストの破損リスクが高まります。
#　現在のところ、並列処理を行うのはダウンロードリストの作成処理とダウンロード対象外番組の削除処理、
#　空ディレクトリの削除処理です。
$script:enableMultithread = $true

# 並列処理の同時スレッド数
#　PCの性能に応じて適度に設定してください。
#　最近のPCであれば50くらいの値を設定しても十分に動作すると思います。
#　あまり大きな数を指定すると逆に処理時間が長くなる可能性があります。
#　現在のところ、理並列処理を行うのはダウンロード対象外の番組削除と空ディレクトリの削除処理です。
$script:multithreadNum = 10

# トースト通知の無効化
#　トースト通知を無効化することが可能です。
$script:disableToastNotification = $false

# ダウンロード帯域制限
#　ネットワーク帯域を使い切らないようにダウンロード速度制限を設定することができます。
#　単位はMbpsです。
#　0を設定すると帯域制限をしません。
$script:rateLimit = 0

# HTTPアクセスのタイムアウト(sec)
#　各種HTTPのアクセス時のタイムアウト値(秒)です。
#　設定した時間以内にHTTPの応答がなければエラーとして判断されます。
$script:timeoutSec = 60

# GUI版の最大ログ行数
#　GUI版で実行ログの最大行数を制限することができます。
#　実行ログの行数が増えてくるとメモリ使用量の増大やレスポンスが低下する可能性が高いです。
#　規定の設定では1000行に設定されています。
#　0に設定することで無制限とすることができます。
$script:guiMaxExecLogLines = 1000

# 起動後のウィンドウの最小化(WindowsとMacのみ)
#　GUIがブラウザーに表示されたら、GUIを起動したウィンドウ(コマンドプロンプトやターミナル)を最小化します。
#　PowerShellのインストールの確認があるときや、起動に失敗したときは、内容を読めるように、最小化しません。
#　$falseに設定すると、ウィンドウを開いたままにします。
$script:guiMinimizeWindow = $true

# 処理中のスリープの防止
#　ダウンロードなどの処理をしている間、PCが自動でスリープしないようにするかを設定します。(ループ処理では、次の処理を待っている間も含みます)
#　画面が消えることは防ぎません。また、手動でスリープしたときや、ノートPCのふたを閉じたときのスリープは防げません。
#　Linuxでは、systemdを使っている環境だけで有効です。
$script:preventSleep = $false

# ほかのアプリの優先
#　ダウンロードや検証をしている間も、ほかのアプリが先にCPUを使えるように、youtube-dlとffmpegの優先度を下げるかを設定します。
#　ほかに重い処理をしていなければ、かかる時間はほとんど変わりません。
#　$falseに設定すると、ほかのアプリと同じ優先度で動かします。
$script:lowerToolPriority = $true

# 実行ログのファイルへの保存
#　画面に表示する実行ログを、logフォルダのファイル(exec_PC名_日付.log)に保存するかを設定します。
$script:saveExecLog = $false

# 実行ログのファイルの保存日数
#　保存した実行ログのファイルを残す日数を指定します。この日数より古いファイルは、自動で削除します。
#　0を設定すると削除しません。
$script:execLogRetentionDays = 30

# ダウンロード履歴保持日数
#　ダウンロード履歴を保持する日数を指定します。
#　保持期間を長くすると、同じ番組の再配信があった際に重複ダウンロードしなくて済む可能性が高くなりますが、
#　処理時間が長くなる可能性があります。
$script:histRetentionPeriod = 100

# 番組ディレクトリ配下にダウンロードファイルを保存
#　番組ごとのディレクトリを作って番組をダウンロードするかを設定します。
#　「$false」の際の移動先は以下
#　  ダウンロード先/
#　    └番組シリーズ名 番組シーズン名 放送日 番組タイトル名.mp4
#　「$true」の際の移動先は以下
#　  ダウンロード先/
#　    └番組シリーズ名 番組シーズン名/
#　      └番組シリーズ名 番組シーズン名 放送日 番組タイトル名.mp4
#　※厳密にはファイル名は他のオプションによって決定されます
$script:sortVideoBySeries = $true

# 放送局毎のディレクトリ配下にダウンロードファイルを保存
#　放送局(テレビ局)ごとのディレクトリを作って番組をダウンロードするかを設定します。
#　「$false」の際の移動先は以下
#　  ダウンロード先/
#　    └番組シリーズ名 番組シーズン名/
#　      └番組シリーズ名 番組シーズン名 放送日 番組タイトル名.mp4
#　「$true」の際の移動先は以下
#　  ダウンロード先/
#　    └放送局/
#　      └番組シリーズ名 番組シーズン名/
#　        └番組シリーズ名 番組シーズン名 放送日 番組タイトル名.mp4
#　※厳密にはファイル名は他のオプションによって決定されます
$script:sortVideoByMedia = $false

# 番組ディレクトリの名前に番組IDを付加
#　番組ごとのディレクトリの名前に、番組ID(TVerのシリーズID)を付けるかを設定します。
#　同じ番組名のドラマとアニメなどを、別のディレクトリに分けるための設定です。
#　「$false」の際のディレクトリ名は「番組シリーズ名 番組シーズン名」
#　「$true」の際のディレクトリ名は「番組シリーズ名 番組シーズン名 (番組ID)」
#　※「$true」にすると、移動先のディレクトリにも同じ番組IDが付いていないと、番組を移動しません。
#　※ $script:sortVideoBySeries が「$false」の場合は、番組ごとのディレクトリを作らないため、効果はありません。
$script:addSeriesIdToDir = $false

# ダウンロードファイル名に番組シリーズ名を付加
#　「$false」の場合のファイル名は以下
#　  番組シーズン名 放送日Epエピソード番号 番組タイトル名.mp4
#　「$true」の際のファイル名は以下
#　  番組シリーズ名 番組シーズン名 放送日Epエピソード番号 番組タイトル名.mp4
#　※厳密にはファイル名は他のオプションによって決定されます
$script:addSeriesName = $true

# ダウンロードファイル名に番組シーズン名を付加
#　「$false」の場合のファイル名は以下
#　  番組シリーズ名 放送日Epエピソード番号 番組タイトル名.mp4
#　「$true」の際のファイル名は以下
#　  番組シリーズ名 番組シーズン名 放送日Epエピソード番号 番組タイトル名.mp4
#　※厳密にはファイル名は他のオプションによって決定されます
$script:addSeasonName = $true

# ダウンロードファイル名に番組放送日を付加
#　「$false」の場合のファイル名は以下
#　  番組シリーズ名 番組シーズン名Epエピソード番号 番組タイトル名.mp4
#　「$true」の際のファイル名は以下
#　  番組シリーズ名 番組シーズン名 放送日Epエピソード番号 番組タイトル名.mp4
#　※厳密にはファイル名は他のオプションによって決定されます
$script:addBroadcastDate = $true

# ダウンロードファイル名にエピソード番号を付加
#　「$false」の場合のファイル名は以下
#　  番組シリーズ名 番組シーズン名 放送日 番組タイトル名.mp4
#　「$true」の際のファイル名は以下
#　  番組シリーズ名 番組シーズン名 放送日Epエピソード番号 番組タイトル名.mp4
#　※厳密にはファイル名は他のオプションによって決定されます
$script:addEpisodeNumber = $true

# 番組名に付くことがある不要なコメントを削除
#　「$false」の場合はTVerで配信されているとおりに番組名を設定
#　「$true」の場合は「《」と「》」、「【」と「】」で挟まれた部分を削除
#　《ドラマ特区》、《新シリーズ放送記念》、《ドラマParavi》、《〇〇出演 「〇〇」スタート記念》などを除去する目的
#　「《」と「》」、「【」と「】」で挟まれた部分が9文字以下の場合は削除されません
$script:removeSpecialNote = $true

# 番組ファイルへの字幕データの埋め込み
#　ダウンロードしたファイルに字幕データを埋め込むかを設定します。
#　字幕データが提供されていない番組も多くありますのでご注意ください。
$script:embedSubtitle = $true

# 字幕ファイル(.srt)の保存
#　字幕データが提供されているTVerの番組をダウンロードするときに、字幕ファイル(.srt)を、番組ファイルと同じフォルダに保存するかを設定します。
#　ファイル名は「番組ファイル名.言語.srt」(例: 番組名.ja.srt)です。
#　番組ファイルへの字幕の埋め込み($script:embedSubtitle)が無効のときや、ts形式のときにも保存できます。
#　保存した字幕ファイルは、番組の移動処理で、番組ファイルと一緒に移動します。
$script:saveSubtitleFile = $false

# 番組ファイルへのメタタグの埋め込み
#　ダウンロードしたファイルにメタタグを埋め込むかを設定します。
$script:embedMetatag = $true

# 動画の題名をファイル名に合わせる
#　「$true」の場合、TVerの番組の、動画の中の題名(プレーヤーなどに表示されるタイトル)を、拡張子を除いたファイル名と同じにします。
#　長くてファイル名の末尾が「……」に省略される番組でも、題名は省略しません。
#　「$false」の場合、youtube-dlが決める題名(番組名とエピソード名)のままにします。
#　メタタグの埋め込み($script:embedMetatag)が有効で、mp4形式のときだけ機能します。
$script:embedFileNameAsTitle = $false

# 番組ページのURLを書き込まない
#　「$true」の場合、動画の中のコメントに、番組ページのURLを書き込みません。
#　書き込まずに保存した番組は、動画から番組ページをたどれなくなります。
#　メタタグの埋め込み($script:embedMetatag)が有効で、mp4形式のときだけ機能します。
$script:embedWithoutPageUrl = $false

# 番組ファイルへのサムネイルの埋め込み
#　ダウンロードしたファイルにサムネイル画像を埋め込むかを設定します。
#　「$true」の場合はサムネイルを埋め込みます。
#　「$false」の場合はサムネイルを埋め込みません。
$script:embedThumbnail = $true

# 字幕が追加された番組の再ダウンロード
#　「$true」の場合、字幕なしでダウンロードした番組を、キーワードの検索結果に現れている間は毎回確認し、
#　字幕が追加されていれば再ダウンロードして上書きします。
#　ダウンロード履歴(history.csv)の字幕の有無を記録する列(subtitle)に、字幕の有無を記録します。
#　(subtitle列はv3.4.9以降の履歴ファイルに常にあり、この設定が有効なときだけ値を記録します)
#　番組ファイルへの字幕の埋め込み($script:embedSubtitle)が有効で、mp4形式のときだけ機能します。
#　※有効化前にダウンロードした番組は字幕の有無が不明なので、確認の対象になりません。
#　※字幕の有無は、番組情報から確認します。番組情報から分からないときだけyoutube-dlを起動して確認するため、その番組の分だけ処理時間が延びます。
#　※字幕の追加による再ダウンロードは、1番組につき1回だけ行います(再ダウンロードしたファイルに字幕が入らなくても、繰り返しません)。
#　※v3.4.9で履歴ファイルに列が増えたため、履歴ファイルを共有している環境では、すべてのTVerRecをv3.4.9以降にしてください。
#　　(古いバージョンのTVerRecは、列が増えた履歴ファイルに追記できなくなります)
$script:redownloadWhenSubtitleAdded = $false

# youtube-dlの取得元
#　youtube-dlに起因する問題(例えばダウンロードできないなど)が起きた際には2種類のyoutube-dlを使い分けることが可能です。
#　'yt-dlp'を設定するとyt-dlp(https://github.com/yt-dlp/yt-dlp)から取得します。
#　'yt-dlp-nightly'を設定するとyt-dlp-nightly(https://github.com/yt-dlp/yt-dlp-nightly-builds)から取得します。
$script:preferredYoutubedl = 'yt-dlp'

# youtube-dlの自動アップデートを無効化
#　youtube-dlの配布元の不具合等により自動アップデートがうまく動作しない場合には無効化することが可能です。
$script:disableUpdateYoutubedl = $false

# ffmpegの自動アップデートを無効化
#　ffmpegの配布元の不具合等により自動アップデートがうまく動作しない場合には無効化することが可能です。
$script:disableUpdateFfmpeg = $false

# TVerRecの新バージョン確認を無効化
#　起動時にGitHubに問い合わせ、TVerRecの新しいバージョンが公開されていると案内を表示します。GUIでは、画面の上にも表示します。(自動更新は行いません)
#　VPNなどでGitHubにつながりにくく、起動に時間がかかる場合は無効化することが可能です。
$script:disableCheckTVerRecUpdate = $false

# TVerRecの運営からのお知らせの確認を無効化
#　TVerの仕様の変更で急に動かなくなったときなどに、TVerRecの運営からの緊急のお知らせを、GUIの画面の上と、CUIの起動時に表示します。
#　GitHubに置いたお知らせのファイルを、起動時と、3時間ごとに読みます。読むのは文字とリンクだけで、お知らせから処理が動くことはありません。
#　お知らせが読めなくても、ダウンロードなどの処理は止まりません。お知らせが不要な場合は無効化することが可能です。
$script:disableCheckNotice = $false

# PowerShellの新バージョン通知を無効化
#　起動時にPowerShellの新しいバージョンが公開されていると案内を表示します。(自動更新は行いません)
#　GitHubへの問い合わせは24時間に1回です。案内が不要な場合は無効化することが可能です。
$script:disableCheckPowerShellUpdate = $false

# ソフトウェアデコードの強制(「$true」でソフトウェアデコードの強制。ただしCPU使用率が上がる)
#　ダウンロードファイルの整合性検証時にハードウェアアクセラレーションを使わなくすることができます。
#　高速なCPUが搭載されている場合は、ハードウェアアクセラレーションよりもCPUで処理したほうが早いことがあります。
#　概ね10世代以降のIntel Core CPUやApple Silicon搭載のMacでは、ソフトウェアデコードのほうが高速な傾向がありますが、環境によって異なります。
$script:forceSoftwareDecodeFlag = $false

# 番組の整合性検証の高速化
#　番組検証を簡素化するかどうかを設定します。
#　簡素化した場合、ffmpegによる番組の完全検証ではなく、ffprobeによる簡易検証に切り替えます。
#　番組1本あたり数秒で検証が完了しますが、検証精度は低く、途中のデータが壊れた番組や、末尾が欠けた番組を見逃すことがあります。
$script:simplifiedValidation = $false

# 番組の整合性検証の無効化
$script:disableValidation = $false

# サイトマップ処理時にエピソードのみ処理
#　キーワードファイルでサイトマップ指定をした際にエピソードのみを処理するかどうかを設定します。
#　現在のところ、エピソードだけの処理でもすべての番組動画が含まれているようなので、
#　エピソードだけの処理でも全番組のダウンロードが可能なようです。
#　処理時間が長くなりますが、エピソード以外も処理することでダウンロード対象番組が増える可能性があります。
$script:sitemapParseEpisodeOnly = $true

# エピソードID変更時の再ダウンロード
#　エピソードIDが変更された際に再ダウンロードするかを設定します。
#　同一番組(保存ファイル名が同一ファイル名になる番組)でもエピソードIDが変更になることがあります。
#　どのような場合にエピソードIDが変更されるのかはよくわかりませんが、字幕データの追加や配信内容が変更されている可能性があります。
#　「$true」の場合はエピソードID変更時に番組動画を再ダウンロードします。
#　「$false」の場合はエピソードID変更時に番組動画を再ダウンロードしません。
$script:downloadWhenEpisodeIdChanged = $true

# 予告や解説放送版などのダウンロード対象外
#　一括ダウンロードとダウンロードリストの作成のときに、本編ではない番組を、ダウンロードの対象から外すかを、種類ごとに設定します。
#　外したい種類の名前を、カンマで区切って指定します。例: 'trailer,pr,promo'
#　「$true」を指定すると7種類すべてを外し、「$false」を指定すると何も外しません。
#　番組名の、かっこ(【】［］＜＞（）など)の中の全体が、次の言葉のときに、その種類とみなします。
#　　trailer   (予告)      : 予告、次回予告、本予告、1話予告、30秒予告、予告編 など
#　　pr        (PR・CM)    : PR、番組PR、15秒PR、スポット、CM など
#　　promo     (番宣)      : 番宣、番宣動画 など
#　　digest    (ダイジェスト): ダイジェスト、ダイジェスト版 など
#　　audiodesc (解説放送)  : 解説放送、解説放送版、解説放送付き など
#　　sign      (手話)      : 手話、手話付き、手話通訳 など
#　　mobile    (スマホ用)  : スマホ用、スマホ版、縦型動画 など
#　　かっこの外にある言葉では判定しません(「第10話 逆襲の予告」などの本編を、外さないため)
#　　ここにない言葉で外したいときは、ダウンロード対象外リストを使います。
#　対象から外した番組は、ダウンロード対象外リストに合致した番組と同じように、ダウンロード履歴に記録します。
#　URLを指定する個別ダウンロードには、影響しません。
$script:skipNonMainEpisode = $false

# 再配信された同じ話をダウンロードしない
#　一括ダウンロードとダウンロードリストの作成のときに、保存済みの話が、放送日を変えてもう一度配信されたものを、ダウンロードの対象から外すかを設定します。
#　シリーズ、シーズン、話数、題名が同じで、放送日だけが違う番組を、再配信とみなします。
#　　題名は、【】に入った宣伝、「第7話」「#7」などの書き方、空白やかっこの違いを無視して比べます。
#　　長さが2分以上違う番組は、特別版などの別の編集とみなして、ダウンロードします。
#　保存した番組の一覧をdb/saved_episode.csvに残して、比べます。はじめて有効にしたときは、ダウンロード履歴に残っている番組を引き継ぎます。
#　対象から外した番組は、ダウンロード対象外リストに合致した番組と同じように、ダウンロード履歴に記録します。
#　URLを指定する個別ダウンロードには、影響しません。
$script:skipRebroadcastEpisode = $false

# youtube-dlとffmpegのウィンドウの表示方法(Windowsのみ) Normal/Maximized/Minimized/Hidden
#　youtube-dlとffmpegのウィンドウをどのように表示するかを設定します。
#　Minimizedに設定することで最小化状態でウィンドウが作成されるようになり必要なときにだけ進捗確認をすることができます。
#　　入力中のウィンドウからフォーカスを移さないように起動します。それでもフォーカスが移る場合は、Hiddenに設定してください。
#　Hiddenに設定すると非表示となります。
#　Normalに設定すると多数のウィンドウが表示され鬱陶しいのでおすすめしません。
#　Maximizedに設定すると最大化した状態でウィンドウが表示されますが、通常利用では利用することはないと思います。
$script:windowShowStyle = 'Minimized'

# ffmpegのデコードオプション
#　直接ffmpegのオプションを記載することができます。
#　ダウンロードファイルの整合性検証時にハードウェアアクセラレーションを有効化する際などに使用します。
#　例えばIntel CPUを搭載した一般的なPCであれば、-hwaccel qsv -c:v h264_qsvを設定することで、CPU内蔵のアクセラレータを使ってCPU負荷を下げることができます。
#　ハードウェアアクセラレーションで検証が速くなるか遅くなるかは、環境によって異なります。
#　　CPUが遅い場合や、CPUがほかの処理で忙しい場合は、速くなる可能性があります。
#　　CPUが速い場合は、遅くなることがあります。(例: M1のMac miniで1080pの番組を1本ずつ検証すると、「-hwaccel videotoolbox」ありはなしの約6倍の時間がかかりました。CPUの使用量は約3分の1でした)
#　設定する場合は、設定ありとなしの両方で検証にかかる時間を比べて選んでください。
#　この設定はソフトウェアデコードの強制を有効に設定されていると無効化されます。
$script:ffmpegDecodeOption = ''

# 以下は$script:ffmpegDecodeOptionの設定例
#	QSV : for Intel CPUs (Intel内蔵グラフィックを使用)
#	$script:ffmpegDecodeOption = '-hwaccel qsv -c:v h264_qsv'
#	Direct3D 11 : for Windows (GPUを使用)
#	$script:ffmpegDecodeOption = '-hwaccel d3d11va -hwaccel_output_format d3d11'
#	Direct3D 9 : for Windows (GPUを使用)
#	$script:ffmpegDecodeOption = '-hwaccel dxva2 -hwaccel_output_format dxva2_vld'
#	CUDA : for NVIDIA Graphic Cards
#	$script:ffmpegDecodeOption = '-hwaccel cuda -hwaccel_output_format cuda'
#	VideoToolbox : for Macs
#	$script:ffmpegDecodeOption = '-hwaccel videotoolbox'
#	for Raspberry Pi 4 64bit
#	$script:ffmpegDecodeOption = '-c:v h264_v4l2m2m -num_output_buffers 32 -num_capture_buffers 32'
#	for Raspberry Pi 3/4 32bit
#	$script:ffmpegDecodeOption = '-c:v h264_omx'

# youtube-dlオプション
#　直接youtube-dlのオプションを記載することができます。
#　動画の解像度を指定する場合などに使用します。
#　ここで設定した内容はTVer以外のサイトにも適用されます。
$script:ytdlOption = ''

# 以下は$script:ytdlOptionの設定例
#	1080p
#	$script:ytdlOption = '-f "bv[height<=1080]+ba/b[height<=1080]"'
#	720p
#	$script:ytdlOption = '-f "bv[height<=720]+ba/b[height<=720]"'
#	480p
#	$script:ytdlOption = '-f "bv[height<=480]+ba/b[height<=480]"'
#	360p
#	$script:ytdlOption = '-f "bv[height<=360]+ba/b[height<=360]"'

# ダウンロード時にのランダムIPアドレス使用
#　youtube-dlはデフォルトで固定の日本のIPアドレスを使用しますが、動画のダウンロード時にTVerRecが生成したランダムの日本のIPアドレスを使用することができます。
#　IPアドレスによるBANの可能性を低減できるかもしれません。
#　ここで設定した内容はTVer以外のサイトにも適用されます。
#　「$true」の場合は起動ごとに生成されるランダムIPアドレスを使用します。
#　「$false」の場合はyoutube-dlのデフォルト機能を使用します。
$script:ytdlRandomIp = $false

# Tverサイト以外のベースファイル名
$script:ytdlNonTVerFileName = '%(webpage_url_domain)s - %(upload_date)s - %(title)s - [%(id)s].%(ext)s'

# 個別ダウンロード時の強制ダウンロード
#　個別ダウンロードの際に過去履歴やダウンロード対象外リストとの照合をせずに強制ダウンロードするかを設定します。
#　この設定を有効にすると、不要ファイル削除処理時にダウンロード対象外リストとマッチするディレクトリの削除を行わなくなります。
$script:forceSingleDownload = $false

# ダウンロードリストファイルへの番組説明の出力
#　ダウンロードリストファイルに番組説明情報を出力するかを設定します。
$script:extractDescTextToList = $false

# ダウンロードリスト作成時のダウンロード履歴との突合
#　ダウンロードリストファイル作成時にダウンロード履歴に含まれる番組を除外するかを設定します。
#　「$true」の場合はダウンロード履歴に番組履歴がある際はリストファイルに出力しません。
#　「$false」の場合はダウンロード履歴に番組履歴があってもリストファイルに出力します。
$script:listGenHistoryCheck = $true

# リストダウンロード時に配信が終了した番組をスキップ
#　リストダウンロードの際に、ダウンロードリスト(list.csv)の配信終了日時(endTime)を過ぎた番組をスキップするかを設定します。
#　ダウンロードリストのファイル自体は変更しません。配信終了日時が空の番組や、日時として読み取れない番組はスキップしません。
#　「$true」の場合はスキップします。リストの作成後に配信期間が延長された番組も、リストの配信終了日時は古いままのため、スキップされます。
#　「$false」の場合はスキップしません。
$script:skipEndedEpisodeInList = $false

# TVerRecのアップデートチャネル
#　TVerRecのアップデータを実行した際に、どのチャネルから最新版をダウンロードするのかを設定します。
#　規定ではreleaseが設定されており、リリース版の最新版をダウンロードします。(プレリリースは除きます)
#　prereleaseに設定すると、プレリリース版の最新版をダウンロードします。(リリース版のほうが新しくても常に一番新しいプレリリース板となるのでご注意ください)
#　masterに設定すると、masterブランチの最新版を取得します。リリース前の機能を先行取得できます。
#　betaに設定すると、betaブランチの最新版を取得します。より新しい機能をお試しいただけますが、ベータ版のため不具合を含んでいる可能性があります。
#　devに設定すると、devブランチの最新版を取得します。開発中の最新機能をお試しいただけますが、安定動作しない可能性があるため特殊要件がなければおすすめしません。
$script:updateChannel = 'release'

# TVer番組ファイルの動画コンテナ形式
#　TVer番組ファイルの動画コンテナ形式を設定します。
#　デフォルトではmp4となっており、メタ情報や字幕、サムネイルなどの埋込はmp4形式のみで有効です。
#　主に音ズレ対策としてts形式を指定することもできますが、ts形式を使うことで音ズレがなくなるかどうかはよくわかりません。
#　ts形式を指定した場合、メタ情報や字幕、サムネイルなどの埋め込みは利用できなくなります。
#　機能に制限が出るため、基本的にはmp4を指定することが推奨で、特段理由がなければtsを指定しない方が良いと思います。
$script:videoContainerFormat = 'mp4'

# 不要ファイル削除時にダウンロードディレクトリのチェック
#　不要ファイル削除時にダウンロードディレクトリもチェック対象にするかを設定します。
#　「$true」の場合はダウンロードディレクトリにあるファイルも削除対象にします。
#　「$false」の場合はダウンロードディレクトリにあるファイルも削除対象にしません。
$script:cleanupDownloadBaseDir = $false

# 不要ファイル削除時に保存のチェック
#　不要ファイル削除時に保存ディレクトリもチェック対象にするかを設定します。
#　「$true」の場合は保存ディレクトリにあるファイルも削除対象にします。
#　「$false」の場合は保存ディレクトリにあるファイルも削除対象にしません。
$script:cleanupSaveBaseDir = $false

# 空ディレクトリ削除時処理を実行するかのチェック
#　不要ファイル削除処理時とファイル移動処理時に空ディレクトリを削除するかを設定します。
#　「$true」の場合は空ディレクトリ削除時処理を実行します。
#　「$false」の場合は空ディレクトリ削除時処理を実行しません。
$script:emptyDownloadBaseDir = $true

# リネームに失敗したファイルの削除
#　ダウンロードしたファイルのリネームに失敗し、ダウンロードディレクトリにエピソードIDのままの名前(例: epXXXXXXXX.mp4)で残ったファイルを、
#　番組のダウンロード後や不要ファイル削除処理時に削除するかを設定します。
#　「$true」の場合は削除します。
#　「$false」の場合は削除せず、残したファイルを警告として表示します。手動でリネームするなどの対応が可能です。
#　　(残したファイルは、次回以降の処理でも毎回警告として表示されます)
$script:deleteUnrenamedFile = $true

# 削除する番組やファイルを、すぐに消さずに残しておく日数
#　不要ファイル削除処理時などに削除するものを、すぐに消さずに、退避用のフォルダ(.tverrec_trash)に移して残しておく日数を設定します。
#　間違って削除の対象になっても、日数が過ぎる前なら、退避用のフォルダから元の場所に戻せます。
#　　退避用のフォルダは、ダウンロードディレクトリ、作業ディレクトリ、保存ディレクトリのそれぞれの中に作ります。中は、退避した日時ごとのフォルダに分かれています。
#　　「.」で始まる名前のため、macOSやLinuxでは、隠しファイルを表示する設定にしないと見えません。
#　対象は、ダウンロード対象外リストに合致した番組のフォルダ、リネームに失敗した番組、番組のない画像と字幕、AIの提案を受けて画面で消した番組です。
#　　ダウンロードの途中のファイルと、整合性検証で壊れていた番組は、これまでどおり、すぐに削除します。
#　日数が過ぎたものは、不要ファイル削除処理時に削除します。それまでの間は、ディスクの容量を使います。
#　「0」の場合は残さずに、すぐに削除します(前に退避したものが残っていれば、それも削除します)。
$script:trashRetentionDays = 0

# 番組移動時に移動先に同名のファイルがある場合の処理
#　ファイル移動処理時に、移動先に同名のファイルが既に存在する場合の処理を設定します。
#　「Overwrite」の場合は上書きします。
#　　ただし、移動先のファイルに字幕があり、移動元のファイルに字幕がない場合は、字幕が失われるため上書きせず、ダウンロードディレクトリにファイルを残します。(字幕の有無の確認にffprobeを使用します)
#　「Skip」の場合は移動せず、ダウンロードディレクトリにファイルを残します。(次回のファイル移動処理でも再度スキップされます)
#　「Rename」の場合は「ファイル名 (1).mp4」のように別名を付けて移動します。
$script:moveConflictAction = 'Overwrite'

# ジャンルごとの移動先
#　同じ番組名のドラマとアニメなどで、移動先に同じ名前のフォルダが複数ある場合に、番組のジャンルで移動先を選ぶための設定です。
#　「ジャンル=フォルダ」の形で指定します。セミコロン区切りで複数指定可能です。同じジャンルに複数のフォルダを指定することもできます。
#　　$script:moveDirByGenre = 'アニメ=Anime;ドラマ=Drama'
#　ジャンルは「ドラマ」「アニメ」「ヒーロー」「バラエティ」「報道」「ドキュメンタリー」「スポーツ」「その他」から指定します。
#　フォルダは、移動先のパスの途中にあるフォルダの名前です。「Video/Anime」や「V:\Anime」のように、続けて指定することもできます。
#　ジャンルに合うフォルダがない場合は、ほかのジャンルに指定したフォルダを除いて選びます。1つに決まらない場合は移動しません。
#　空の場合や、移動先に同じ名前のフォルダが1つしかない場合は、ジャンルに関係なく移動します。
#　ジャンルは、番組をダウンロードするときに記録します。記録がない番組は、TVerで配信中であれば、移動するときに調べます。
$script:moveDirByGenre = ''

# キーワードごとの保存先
#　キーワードごとに番組の保存先を分けるための、保存先の名前とフォルダを設定します。
#　「名前=フォルダ」の形で指定します。セミコロン区切りで複数指定可能です。
#　　$script:namedSaveDir = 'アニメ=X:\アニメ;家族用=V:\家族用'
#　ダウンロード対象キーワードファイルの行の最後に「to:アニメ」のように名前を書くと、そのキーワードで見つかった番組を、番組移動処理時にその保存先へ移動します。
#　ブラウザー版のGUIでは、番組を選ぶ画面で登録して、キーワードごとに選べます。
#　　番組ごとのフォルダがなければ作成します。整合性検証が終わっていない番組と、保存先に接続できない番組は、次回の番組移動処理で移動します。
#　　同じ番組が複数のキーワードに当てはまる場合は、番組を指定したキーワード、タレント、それ以外の順に優先します。
#　名前に、空白と「#」「;」「=」は使えません。フォルダは、ドライブ名や「/」から始まる場所を指定します。
#　ダウンロードディレクトリと同じ場所や、作業ディレクトリと重なる場所は指定できません。
#　空の場合や、保存先を書いていないキーワードの番組は、これまでと同じ場所に保存します。
$script:namedSaveDir = ''

# 移動先に字幕付きのファイルがあり、移動元に字幕がないファイルの削除
#　移動先に同名で字幕付きのファイルがあり、移動元のファイルに字幕がない場合に、移動元のファイルを削除するかを設定します。
#　「$true」の場合は移動元のファイルを削除します。(移動先の字幕付きファイルは残ります)
#　「$false」の場合は削除せず、ダウンロードディレクトリにファイルを残します。(次回のファイル移動処理でも警告が表示されます)
#　　字幕なしで保存済みの番組に字幕が追加された場合に再ダウンロードして移動先へ移動したいときは、
#　　上記の`$script:redownloadWhenSubtitleAdded`も有効にしてください。
$script:deleteSubtitleLessOnMove = $false

# youtube-dlのHTTPヘッダ
#　youtube-dlがHTTPアクセスをする際に追加のHTTPヘッダを指定することができます。
$script:ytdlHttpHeader = 'Accept-Language:ja-JP'

# TVerサイト用youtube-dlの引数
#　TVerサイトからのダウンロード設定です。TVerRecはこの設定が入っていることを前提としているので変更は自己責任でお願いします。
$script:ytdlBaseArgs = ' --verbose --format "(bv*+ba/b)" --force-overwrites --console-title --no-mtime --retries 10 --fragment-retries 10 --abort-on-unavailable-fragment --no-keep-fragments --abort-on-error --no-continue --windows-filenames --no-cache-dir --verbose --no-check-certificates --buffer-size 16K'

# Tverサイト以外youtube-dlの引数
#　TVerサイト以外からのダウンロード設定です。TVerRecはこの設定が入っていることを前提としているので変更は自己責任でお願いします。
$script:nonTVerYtdlBaseArgs = ' --verbose --format "(bv*+ba/b)" --force-overwrites --console-title --no-mtime --retries 10 --fragment-retries 10 --abort-on-unavailable-fragment --no-keep-fragments --abort-on-error --no-continue --windows-filenames --no-cache-dir --verbose --no-check-certificates --buffer-size 16K'


# 進捗情報メッセージの表示
#　キーワード配下の番組一覧取得における進捗情報を表示するかを設定します。
#　処理時間が長く動作停止しているのか処理中なのか判断がつかない場合には、進捗表示をすることで進捗状況をより詳細に出力します。
$script:detailedProgress = $false

# スケジュール設定
#　特定の曜日・時間帯にダウンロード等の処理を停止したい場合に曜日ごとの低時間帯を指定します。（1時間ごと）
#　TVerRecは定期的に停止時間かどうかをチェックし、停止時間では処理を一時停止して待機します。停止時間外になると処理を再開します。
#　仕組み上、処理の停止や再開は厳密には制御できませんので設定されたっ時間は目安としてしてください。
$script:scheduleStop = $false
#　各曜日ごとに停止したい処理を停止したい時間帯をカンマ区切りで24時間指定で指定します。
#　例えば、月曜日の0時〜5:59に停止をしたい場合は、'Mon' = @()の部分を'Mon' = @(0, 1, 2, 3, 4, 5)とします。
$script:stopSchedule = @{
	'Mon' = @()
	'Tue' = @()
	'Wed' = @()
	'Thu' = @()
	'Fri' = @()
	'Sat' = @()
	'Sun' = @()
}

# ほかの端末から、ブラウザー版のGUIを開くための、このPCの名前
#　ふつうは、空のままにしてください。iPadなどのほかの端末から開くには、「番組を見る」の「ほかの端末で開く」で「ほかの端末から開けるようにする」を押します。
#　この設定は、Tailscale(自分の端末どうしを安全につなぐアプリ)の中継を、自分で設定して使う場合のものです。合言葉を付けたURLで開きます。
#　このPCの、Tailscaleでの名前を指定します。例えば $script:guiRemoteHost = 'mac-mini.example.ts.net' と設定します。
#　複数のPCで同じ設定を使う場合は、'mac-mini.example.ts.net;win-pc.example.ts.net' のようにセミコロン区切りで複数指定できます。
#　あわせて、このPCで tailscale serve --bg 8764 を実行してください。TVerRecは、家のLANやインターネットには開きません。
#　開いた端末からは、設定の変更を含めて、GUIのほとんどの操作ができます。自分だけが使う端末で開いてください。
$script:guiRemoteHost = ''

# 言語設定
#　TVerRecはOSの言語設定に基づき自動的に言語を切り替えますが、自動設定がうまくいかない場合は言語設定を強制できます。
#　設定可能な値はresources/lang/mesasges.jsonにエントリがある言語コードで、現時点では｢ja-JP｣と｢en-US｣が設定可能です。
#　何も指定しなければOSの言語設定に基づき自動的に言語が切り替わります。(言語データが無い場合は英語表記となります)
$script:preferredLanguage = ''

# Geo IPチェック回避用Proxy URL
#　TVerではかなり厳しいGeo IPチェックが実施されているため、日本国外から利用することができません。
#　Proxyを使うことがでGeo IPチェックを回避できますが、常にProxyを使用するとダウンロードまで遅くなってしまいます。
#　TVerRecではマニフェスト取得などの本当に必要なときにだけProxyを使用し、動画のダウンロードにはProxyを使用しません。
#　ProxyサーバのURLは「http://123.45.67.89:12345」のフォーマットで指定してください。
#　Proxyを使用しない場合は空白にしておいてください。
$script:proxyUrl = ''


#----------------------------------------------------------------------
#	以下は変更を推奨しない設定。変更の際は自己責任で。
#----------------------------------------------------------------------
# アプリケーション名・バージョン番号
$script:appName = 'TVerRec'
$script:appVersion = Get-Content '../VERSION'

# デバッグレベル
$VerbosePreference = 'SilentlyContinue'						#詳細メッセージなし
$DebugPreference = 'SilentlyContinue'						#デバッグメッセージなし
# * $PSStyleはPowerShell 7.2で追加された。7.0・7.1で参照すると、エラーになり起動できない
if (Test-Path Variable:PSStyle) {
	$PSStyle.Formatting.Error = $PSStyle.Foreground.BrightRed
	$PSStyle.Formatting.Warning = $PSStyle.Foreground.BrightYellow
	$PSStyle.Formatting.Verbose = $PSStyle.Foreground.BrightBlack
	$PSStyle.Formatting.Debug = $PSStyle.Foreground.BrightBlue
}

# ファイルシステムが許容するファイル名の最大長(byte)
$script:fileNameLengthMax = 255

# 各種ディレクトリのパス
$script:tverrecDir = Convert-Path (Join-Path $scriptRoot '..')
$script:binDir = Convert-Path (Join-Path $scriptRoot '../bin')
$script:dbDir = Convert-Path (Join-Path $scriptRoot '../db')
$script:listDir = Convert-Path (Join-Path $scriptRoot '../db')
$script:logDir = Convert-Path (Join-Path $scriptRoot '../log')
$script:unixDir = Convert-Path (Join-Path $scriptRoot '../unix')
$script:winDir = Convert-Path (Join-Path $scriptRoot '../win')
$script:broadcasterDir = Convert-Path (Join-Path $scriptRoot '../resources/broadcaster')
$script:imgDir = Convert-Path (Join-Path $scriptRoot '../resources/img')
$script:libDir = Convert-Path (Join-Path $scriptRoot '../resources/lib')
$script:lockDir = Convert-Path (Join-Path $scriptRoot '../resources/lock')
$script:sampleDir = Convert-Path (Join-Path $scriptRoot '../resources/sample')
$script:geoIPDir = Convert-Path (Join-Path $scriptRoot '../resources/geoip')
$script:containerDir = Join-Path $scriptRoot '../container-data'

# トースト通知用画像のパス
$script:toastAppLogo = Convert-Path (Join-Path $script:imgDir 'TVerRec-Toast.png')

# ウィンドウアイコン用画像のパス
$script:iconPath = Convert-Path (Join-Path $script:imgDir 'TVerRec-Icon.png')
