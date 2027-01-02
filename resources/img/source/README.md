# ロゴの元データ

ロゴを直すときは、このフォルダのSVGを編集してから、PNGを書き出し直す。Inkscape、Illustrator、Figma、Affinityなどで開ける。

| ファイル | 内容 |
| --- | --- |
| `TVerRec-Icon.svg` | アイコン |
| `TVerRec-Logo.svg` | アイコンと文字(明るい背景用)。文字は図形に変換済み |
| `TVerRec-Logo-Dark.svg` | アイコンと文字(暗い背景用)。文字は図形に変換済み |
| `TVerRec-Logo-Readme.svg` | READMEとWikiのロゴ。明るい背景でも暗い背景でも読める。文字は図形に変換済み |
| `TVerRec-Logo-Text.svg` | 文字を打ち直せる版。[Lexend](https://fonts.google.com/specimen/Lexend)のBold(700)のインストールが必要 |

## 色

| 場所 | 色 |
| --- | --- |
| 地 | `#383838` |
| テレビの縁(進んだ分)と台 | `#ffffff` |
| テレビの縁(残り) | `#777777` |
| 録画の丸 | `#d9453d` |
| 文字(明るい背景用、暗い背景用) | `#1d2127`、`#f4f5f6` |

## 書き出すPNG

| 元のSVG | 書き出し先 | 大きさ(px) |
| --- | --- | --- |
| `TVerRec-Icon.svg` | `resources/img/TVerRec-Icon.png` | 128x128 |
| 〃 | `resources/img/TVerRec-Icon.ico`(Windowsの起動用アイコン) | 16、24、32、48、64、128、256 |
| 〃 | `resources/img/TVerRec-Icon.icns`(Macの起動用アイコン) | 16〜1024 |
| 〃 | `resources/img/TVerRec-Toast.png` | 512x512 |
| 〃 | `resources/img/TVerRec-Toast-Large.png` | 1793x1793 |
| 〃 | `resources/crx/TVerRecAssistant/icon/TVerRec-Icon-*.png` | 16、32、48、64、128 |
| `TVerRec-Logo.svg` | `resources/img/TVerRec-Logo.png` | 1928x512 |
| 〃 | `resources/img/TVerRec-Logo-Small.png` | 482x128 |
| 〃 | `resources/img/TVerRec-Logo-Social.png`(白い背景の中央に、高さ240で配置) | 1280x720 |
| `TVerRec-Logo-Dark.svg` | `resources/img/TVerRec-Logo-Dark.png` | 1928x512 |
| 〃 | `resources/img/TVerRec-Logo-Small-Dark.png` | 482x128 |
| `TVerRec-Logo-Readme.svg` | `resources/img/TVerRec-Logo-Readme.png` | 横はSVGの6倍 |

コマンドで実行したときに表示するロゴは、`src/functions/initialize.ps1`の`$script:logoLines`にある。
