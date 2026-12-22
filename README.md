<h1 align="center"><img src="docs/assets/nacre-artifacts.jpg" width="100%" alt="Nacre — A local-first workspace for LLM-generated artifacts on macOS."></h1>

<p align="center"><strong>A local-first workspace for LLM-generated artifacts on macOS.</strong><br>
Point Nacre at the folders where you save reports, specs, research notes, and data files from your AI tools. Find a passage across projects and see what changed in the next draft.</p>

<p align="center">
  <a href="Package.swift"><img src="https://img.shields.io/badge/macOS-14%2B-334155" alt="macOS 14+"></a>
  <a href="Package.swift"><img src="https://img.shields.io/badge/Swift-5.9%2B-C44525" alt="Swift 5.9+"></a>
  <a href="docs/development.md"><img src="https://img.shields.io/badge/Node.js-22%2B-357347" alt="Node.js 22+"></a>
</p>

<p align="center"><a href="#start"><strong>Build from source</strong></a> · <a href="docs/roadmap.md">Roadmap (Chinese)</a> · <a href="docs/usage.md">User guide</a> · <a href="https://github.com/SSBun/Nacre/issues">Report an issue</a></p>

<p align="center"><strong>English</strong> · <a href="docs/i18n/zh-CN/README.md">简体中文</a> · <a href="docs/i18n/zh-TW/README.md">繁體中文</a> · <a href="docs/i18n/ja/README.md">日本語</a> · <a href="docs/i18n/ko/README.md">한국어</a> · <a href="docs/i18n/de/README.md">Deutsch</a> · <a href="docs/i18n/fr/README.md">Français</a> · <a href="docs/i18n/es/README.md">Español</a> · <a href="docs/i18n/pt-BR/README.md">Português (Brasil)</a> · <a href="docs/i18n/ru/README.md">Русский</a></p>

[![Nacre Home with sample coastal field notes, colored tags, document previews, and an illustrated guide to tide pools](docs/assets/artifact-workspace.jpg)](docs/assets/nacre-home.png)

## Features

- **Artifact library** — Organize files across folders with tags, pins, favorites, and Read Later.
- **Inbox & Updates** — Review new files in Inbox and revisit revised documents in Updated.
- **Full-text search** — Press `⇧⌘K` for ranked results with highlighted excerpts. Filter by format, folder, date, or reading progress.
- **Smart Collections** — Save a search once. Open it again to include new files that match.
- **Changes Since Last Read** — Review additions, deletions, and edits. After an external edit, press `⌘R` to reload and `⇧⌘R` to compare. Jump to the current section or page. Choose **Mark All as Read** to use the displayed version for the next comparison.
- **Rich artifact preview** — Read Markdown with code, formulas, and diagrams, expand JSON trees, or open static HTML, PDFs, and images. Press `⌘F` to search the current text.
- **Reading workspace** — Press `⌘K` and type `#` followed by a heading. Use `⇧⌘F` to hide the side panels. Nacre remembers your reading position across sessions.
- **Local storage** — Keep files in place and search them on your Mac without a cloud account or AI subscription.

<a name="start"></a>

## Build and open Nacre

There is no published installer yet. You need macOS 14 or later, Git, the Swift 5.9 or later toolchain with the macOS SDK, Node.js 22 or later, and npm. The commands below build a local release copy and open it.

```sh
git clone https://github.com/SSBun/Nacre.git
cd Nacre
npm ci
npm run check
npm run build:mac
open .build/Nacre.app
```

Press `⇧⌘O` and select the [examples folder](examples/) in your clone. Press `⌘3` to see folders, documents, and the selected page side by side. Use `⌘O` to open a single file.

## Building in public

Nacre is under active development. These are the ideas we’re exploring next. Which would help you most?

- [ ] **Artifact Overview** — See the structure and key points before reading in full.
- [ ] **Highlights & Notes** — Annotate passages without changing the source file.
- [ ] **Artifact Provenance** — Show the model, tool, or session when reliable metadata exists.
- [ ] **Knowledge Connections** — Link related artifacts through topics, references, and backlinks.
- [ ] **Context Builder** — Collect passages with citations for your next LLM conversation.
- [ ] **MCP Integration** — Give agents controlled, read-only access to selected artifacts.

[Roadmap (Chinese)](docs/roadmap.md) · [Suggest a feature](https://github.com/SSBun/Nacre/issues/new)

## What stays on your Mac

When you first read a document, Nacre saves a text snapshot in the local cache. It keeps one snapshot per file path. Clearing the cache removes it. A new path starts a new comparison. Images and scanned pages without text have no text comparison. The file limit is 32 MiB.

Search and comparison need no AI service. Remote images can make network requests. Grant access only to folders you trust. In the Markdown editor, `⌘S` writes to the original file.

The interface supports English and Simplified Chinese. Nacre imports preferences and sessions from `com.linguamark.reader` into `com.ssbun.nacre` and keeps the old data. For development, `npm run dev` asks running Nacre copies to quit before it opens `.build/debug-app/Nacre.app`. Save your work first.

## Documentation in Chinese

[User guide](docs/usage.md) · [Build and debug](docs/development.md) · [Architecture](docs/architecture.md) · [File access](docs/security.md) · [Contribute](docs/contributing.md) · [Licensing and brand rights (no project license yet)](docs/licensing.md)
