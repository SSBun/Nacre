<h1 align="center"><img src="../../../docs/assets/nacre-artifacts.jpg" width="100%" alt="Nacre — LLM が生成したファイルを Mac 上で管理するワークスペース。"></h1>

<p align="center"><strong>LLM が生成したファイルを Mac 上で管理するワークスペース。</strong><br>
AI で作ったレポート、仕様書、研究ノート、データを保存したフォルダを Nacre に追加。プロジェクトをまたいで一節を探し、次の版での変更点を確認できます。</p>

<p align="center">
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/macOS-14%2B-334155" alt="macOS 14+"></a>
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/Swift-5.9%2B-C44525" alt="Swift 5.9+"></a>
  <a href="../../../docs/development.md"><img src="https://img.shields.io/badge/Node.js-22%2B-357347" alt="Node.js 22+"></a>
</p>

<p align="center"><a href="#start"><strong>ソースからビルド</strong></a> · <a href="../../../docs/roadmap.md">ロードマップ（中国語）</a> · <a href="../../../docs/usage.md">使い方</a> · <a href="https://github.com/SSBun/Nacre/issues">問題を報告</a></p>

<p align="center"><a href="../../../README.md">English</a> · <a href="../../../docs/i18n/zh-CN/README.md">简体中文</a> · <a href="../../../docs/i18n/zh-TW/README.md">繁體中文</a> · <strong>日本語</strong> · <a href="../../../docs/i18n/ko/README.md">한국어</a> · <a href="../../../docs/i18n/de/README.md">Deutsch</a> · <a href="../../../docs/i18n/fr/README.md">Français</a> · <a href="../../../docs/i18n/es/README.md">Español</a> · <a href="../../../docs/i18n/pt-BR/README.md">Português (Brasil)</a> · <a href="../../../docs/i18n/ru/README.md">Русский</a></p>

[![Nacre のホーム画面。色付きタグ、海岸の観察ノートの要約、潮だまりの図解を並べたサンプル](../../../docs/assets/artifact-workspace.jpg)](../../../docs/assets/nacre-home.png)

## 主な機能

- **ライブラリ** — 別々のフォルダにある資料をタグ、ピン留め、お気に入り、あとで読むで整理できます。
- **受信箱と更新** — Inbox で新着資料を、Updated で改訂された文書を確認できます。
- **全文検索** — `⇧⌘K` で一致箇所を強調した抜粋を関連度順に表示し、形式、フォルダ、日付、読書の進捗で絞り込めます。
- **スマートコレクション** — 保存した検索を開くたびに、条件に合う新しいファイルも表示されます。
- **変更箇所だけ読む** — 外部で編集した後は `⌘R` で再読み込みし、`⇧⌘R` で比較します。該当する章やページに移動できます。**Mark All as Read** を選ぶと表示中の版が次回の比較基準になります。
- **原文を確認する** — コード、数式、図を含む Markdown、展開できる JSON ツリー、静的 HTML、PDF、画像を開けます。本文は `⌘F` で検索できます。
- **章に戻る** — `⌘K` を押し、`#` の後に見出しを入力します。`⇧⌘F` でサイドパネルを隠せます。次回も前の位置から読み始められます。
- **ローカル保存** — ファイルを移動せず、クラウドアカウントや AI の契約なしで Mac 上を検索できます。

<a name="start"></a>

## ビルドして起動する

インストーラはまだ公開していません。macOS 14 以降、Git、macOS SDK を含む Swift 5.9 以降のツールチェーン、Node.js 22 以降、npm が必要です。次のコマンドでリリース版を手元でビルドして起動します。

```sh
git clone https://github.com/SSBun/Nacre.git
cd Nacre
npm ci
npm run check
npm run build:mac
open .build/Nacre.app
```

`⇧⌘O` でクローンしたリポジトリの[サンプルフォルダ](../../../examples/)を選びます。`⌘3` でフォルダ、文書一覧、本文が横に並びます。ファイルを一つ開くには `⌘O` を押します。

## 開発状況を公開中

Nacre は開発中です。次に検討している機能のうち、どれが役に立ちそうですか？

- [ ] **資料の概要** — 全文を読む前に構成と要点を確認。
- [ ] **ハイライトとメモ** — 元のファイルを変更せずに段落に注釈を追加。
- [ ] **生成元の記録** — 信頼できるメタデータがある場合にモデル、ツール、セッションを表示。
- [ ] **資料の関連付け** — トピック、参照、バックリンクで資料を接続。
- [ ] **コンテキスト作成** — 次の LLM との対話用に出典付きの抜粋を収集。
- [ ] **MCP 連携** — 選んだ資料に限りエージェントに読み取り専用アクセスを許可。

[ロードマップ（中国語）](../../../docs/roadmap.md) · [機能を提案](https://github.com/SSBun/Nacre/issues/new)

## Mac に残るデータと制限

初回の閲覧時にパスごとにテキストのスナップショットを一つキャッシュします。キャッシュを消すと失われ、パスが変わると比較をやり直します。画像や文字情報のないスキャンページは比較できません。上限は 1 ファイル 32 MiB です。

検索や比較に AI サービスは不要です。外部画像の読み込みで通信が発生する場合があります。信頼できるフォルダだけにアクセスを許可してください。Markdown エディタで `⌘S` を押すと元のファイルに書き込みます。

画面は英語と簡体字中国語に対応します。設定とセッションは `com.linguamark.reader` から `com.ssbun.nacre` に移行し、旧データも残ります。開発用の `npm run dev` は起動中の Nacre に終了を求めてから `.build/debug-app/Nacre.app` を開きます。先に作業を保存してください。

## 中国語のドキュメント

[使い方](../../../docs/usage.md) · [ビルドとデバッグ](../../../docs/development.md) · [設計](../../../docs/architecture.md) · [ファイルアクセス](../../../docs/security.md) · [貢献方法](../../../docs/contributing.md) · [ライセンスとブランド（プロジェクトのライセンスは未設定）](../../../docs/licensing.md)
