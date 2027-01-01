# TVerRecへの参加の手引き / Contributing

TVerRecに関心を持っていただき、ありがとうございます。不具合の報告も、要望も、プルリクエスト(PR)も歓迎します。English is also welcome.

## 質問・不具合・要望

| やりたいこと | 窓口 |
| --- | --- |
| 使い方を聞く、不具合かどうか相談する | [Discussions (Q&A)](https://github.com/dongaba/TVerRec/discussions/categories/q-a) |
| 機能を要望する | [Discussions (Ideas)](https://github.com/dongaba/TVerRec/discussions/categories/ideas)(要望は1件ずつ投稿してください) |
| 不具合を報告する | [Issues](https://github.com/dongaba/TVerRec/issues/new/choose) |
| 脆弱性を知らせる | [非公開の報告フォーム](https://github.com/dongaba/TVerRec/security/advisories/new)([方針](https://github.com/dongaba/TVerRec/security/policy)) |

うまく動かないときは、先に[Wikiの「うまく動かないとき」](https://github.com/dongaba/TVerRec/wiki/%E3%81%86%E3%81%BE%E3%81%8F%E5%8B%95%E3%81%8B%E3%81%AA%E3%81%84%E3%81%A8%E3%81%8D)を確かめてください。

**TVerのID、トークン、パスワードは、どこにも書かないでください。**

## プルリクエスト

**PRは `master` ではなく `dev` ブランチに向けて送ってください。** PRの作成画面では、最初は送り先が `master` になっているので、`dev` に変えてください。

1. リポジトリをforkします。作成画面の「Copy the `master` branch only」のチェックは外してください。
2. `dev` から作業用のブランチを作ります。
3. 変更して、テストを実行します。
4. `dev` 宛てにPRを作り、何を変えたか、なぜ変えたか、どのOSで確かめたかを書いてください。

大きな変更は、作り始める前に[Ideas](https://github.com/dongaba/TVerRec/discussions/categories/ideas)かIssueで相談してください。方針が合わないと、取り込めないことがあります。

送ってもらった変更は、TVerRecと同じ[MITライセンス](https://github.com/dongaba/TVerRec/blob/master/LICENSE)で公開します。

## テスト

Windows、macOS、Linuxで動くようにしてください。PowerShell 7以降が必要です。

PowerShellのテストには、Pester 6以降を使います。

```powershell
Install-Module Pester -MinimumVersion 6.0 -Force -Scope CurrentUser -SkipPublisherCheck
./test/run_coverage.ps1                                        # すべてのテスト
Invoke-Pester ./test/functions/coding_style.Tests.ps1          # 1つだけ
```

ブラウザー版GUIの画面(`resources/web`)やChrome拡張機能(`resources/crx`)を変えたときは、次も実行してください。Node.jsが必要です。

```sh
cd test/web
npm install
npx playwright install chromium
npm test
```

## 書き方

- インデントはタブです。PowerShellの整形と確認の設定は、`.vscode/` にあります。
- 改行コードはLFです。Windows用の `.cmd` などはCRLFのままにしてください(`.gitattributes`)。

## English

- Ask questions in [Q&A](https://github.com/dongaba/TVerRec/discussions/categories/q-a). Request features in [Ideas](https://github.com/dongaba/TVerRec/discussions/categories/ideas), one per post. Report bugs in [Issues](https://github.com/dongaba/TVerRec/issues/new/choose). Report vulnerabilities [privately](https://github.com/dongaba/TVerRec/security/advisories/new).
- **Send pull requests to the `dev` branch, not `master`.** When you fork, uncheck "Copy the `master` branch only".
- Please start a discussion in Ideas or open an issue before starting a large change.
- Run `./test/run_coverage.ps1` (PowerShell 7+, Pester 6+). For changes to the web GUI or the Chrome extension, also run `npm test` in `test/web`.
- Indent with tabs. Use LF line endings, except for Windows batch files.
- Contributions are released under the MIT License.
- Never include your TVer ID, tokens or passwords.
