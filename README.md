<h1 align="center"><img src="docs/assets/nacre-ivory.jpg" width="100%" alt="Nacre — A quiet place to read on your Mac. A pearl-white nautilus turns a page."></h1>

<p align="center"><strong>A native macOS reader for local documents.</strong><br>
Find a passage in an AI-generated report, pick up where you left off, and see what changed in the next draft.</p>

<p align="center">
  <a href="Package.swift"><img src="https://img.shields.io/badge/macOS-14%2B-334155" alt="macOS 14+"></a>
  <a href="Package.swift"><img src="https://img.shields.io/badge/Swift-5.9%2B-C44525" alt="Swift 5.9+"></a>
  <a href="docs/development.md"><img src="https://img.shields.io/badge/Node.js-22%2B-357347" alt="Node.js 22+"></a>
</p>

<p align="center"><a href="#start"><strong>Build from source</strong></a> · <a href="docs/usage.md">User guide</a> · <a href="https://github.com/SSBun/Nacre/issues">Report an issue</a></p>

<p align="center"><strong>English</strong> · <a href="docs/i18n/zh-CN/README.md">简体中文</a> · <a href="docs/i18n/zh-TW/README.md">繁體中文</a> · <a href="docs/i18n/ja/README.md">日本語</a> · <a href="docs/i18n/ko/README.md">한국어</a> · <a href="docs/i18n/de/README.md">Deutsch</a> · <a href="docs/i18n/fr/README.md">Français</a> · <a href="docs/i18n/es/README.md">Español</a> · <a href="docs/i18n/pt-BR/README.md">Português (Brasil)</a> · <a href="docs/i18n/ru/README.md">Русский</a></p>

[![Nacre Home with sample coastal field notes, colored tags, document previews, and an illustrated guide to tide pools](docs/assets/nacre-home-promo.jpg)](docs/assets/nacre-home.png)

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

## Read a report in stages

- **Find the passage you remember**. Press `⇧⌘K` to search across documents. Filter by format, folder, date, or reading progress. Save the search as a Smart Collection to include new matches later.
- **Return to a chapter**. Press `⌘K` and type `#` followed by a heading. Use `⇧⌘F` to hide the side panels. Nacre remembers your reading position across sessions.
- **Read only the changes**. After an external edit, press `⌘R` to reload and `⇧⌘R` to compare. Jump to the current section or page. Choose **Mark All as Read** to use the displayed version for the next comparison.
- **Read different formats**. Read Markdown with code, formulas, and diagrams, expand JSON trees, or open static HTML, PDFs, and images. Press `⌘F` to search the current text.

## What stays on your Mac

When you first read a document, Nacre saves a text snapshot in the local cache. It keeps one snapshot per file path. Clearing the cache removes it. A new path starts a new comparison. Images and scanned pages without text have no text comparison. The file limit is 32 MiB.

Search and comparison need no AI service. Remote images can make network requests. Grant access only to folders you trust. In the Markdown editor, `⌘S` writes to the original file.

The interface supports English and Simplified Chinese. Nacre imports preferences and sessions from `com.linguamark.reader` into `com.ssbun.nacre` and keeps the old data. For development, `npm run dev` asks running Nacre copies to quit before it opens `.build/debug-app/Nacre.app`. Save your work first.

## Documentation in Chinese

[User guide](docs/usage.md) · [Build and debug](docs/development.md) · [Architecture](docs/architecture.md) · [File access](docs/security.md) · [Contribute](docs/contributing.md) · [Licensing and brand rights (no project license yet)](docs/licensing.md)
