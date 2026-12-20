我看了 Nacre 当前的源码、架构文档，以及之前开发过程中保存的界面截图。

我的第一印象是，**Nacre 已经具备一个不错的本地文档阅读器的技术基础，但产品层面还停留在文件浏览和文档阅读阶段。**

如果让我继续设计这个产品，我会把它往 **Personal Reading Workspace（个人阅读工作台）** 的方向发展，同时保留现在简洁、原生、轻量的 macOS 体验。

---

# 一、当前的产品架构

目前 Nacre 已经覆盖了三个主要使用场景。

| 场景 | 已有能力 |
|---|---|
| 管理文档 | 文件夹、文件树、图库、列表、收藏、最近阅读、排序、分组 |
| 阅读文档 | Markdown、PDF、HTML、JSON、图片、目录、搜索、书签、多标签页 |
| 编辑文档 | Markdown 原生编辑、即时排版、预览、草稿与保存 |

从技术能力来看，它已经超过了一个简单的 Markdown Viewer。

## 1. 技术架构

```text
                        Nacre
                          │
                     NacreApp
                          │
                   LibraryWindow
                          │
        ┌─────────────────┼──────────────────┐
        │                 │                  │
   LibrarySidebar   LibraryBrowser      ReadingPane
        │                 │                  │
     文件树            图库 / 列表       ┌────┼────────┐
                                      │    │        │
                                   Reader Editor Inspector
                                      │
                              ┌───────┴───────┐
                              │               │
                           PDFKit          WebKit
                                              │
                                      TypeScript / CSS

        ─────────────────────────────────────────────

             LibraryStore              FileAccess
             应用状态与持久化            文件权限与读写
```

当前采用的是 **AppKit 原生应用外壳 + 多种文档渲染引擎** 的混合架构。

| 模块 | 技术 | 职责 |
|---|---|---|
| [NacreApp.swift](file:///Users/caishilin/Desktop/personal/Nacre/macOS/NacreApp.swift) | AppKit | 应用生命周期、菜单、系统事件 |
| [LibraryWindow.swift](file:///Users/caishilin/Desktop/personal/Nacre/macOS/LibraryWindow.swift) | AppKit | 窗口、导航、标签页、阅读状态协调 |
| [LibrarySidebar.swift](file:///Users/caishilin/Desktop/personal/Nacre/macOS/LibrarySidebar.swift) | NSOutlineView | 文件树和资料库导航 |
| [LibraryBrowser.swift](file:///Users/caishilin/Desktop/personal/Nacre/macOS/LibraryBrowser.swift) | NSCollectionView / NSTableView | 图库和列表 |
| [DocumentReader.swift](file:///Users/caishilin/Desktop/personal/Nacre/macOS/DocumentReader.swift) | PDFKit / WKWebView | 文档内容渲染 |
| [MarkdownEditor.swift](file:///Users/caishilin/Desktop/personal/Nacre/macOS/MarkdownEditor.swift) | AppKit | Markdown 编辑 |
| [DocumentInspector.swift](file:///Users/caishilin/Desktop/personal/Nacre/macOS/DocumentInspector.swift) | AppKit | 文档目录和文件信息 |
| [LibraryStore.swift](file:///Users/caishilin/Desktop/personal/Nacre/macOS/LibraryStore.swift) | Codable | 收藏、历史记录、会话、偏好设置 |
| [FileAccess.swift](file:///Users/caishilin/Desktop/personal/Nacre/macOS/FileAccess.swift) | Foundation | 文件访问、授权和保存 |
| [src](file:///Users/caishilin/Desktop/personal/Nacre/src) | TypeScript | 正文渲染、标题提取、阅读位置交互 |

### 我认为值得保留的设计

- **原生 AppKit 外壳**。适合 macOS 桌面应用，可以持续利用系统菜单、快捷键、分栏和窗口能力。
- **独立的正文渲染层**。Markdown 的排版和主题可以独立演进。
- **本地文件优先**。用户可以继续使用自己的文件夹、Git 仓库以及其他编辑器。
- **多格式支持**。为跨文档阅读和资料管理提供了基础。
- **异步读取保护**。切换文档时会取消旧任务，并通过序号检查避免过期结果覆盖当前内容。

我会继续沿用这套技术选型。

## 2. 当前架构值得改善的地方

最明显的是 `LibraryWindow` 承担了太多职责。

当前整个 macOS 目录约有 5,385 行 Swift 代码，其中 `LibraryWindow.swift` 占了 1,332 行，接近四分之一。

它同时管理了以下工作。

- 文件夹扫描和索引
- 浏览器数据组织
- 导航历史
- 标签页与阅读会话
- Markdown 草稿
- 文件授权
- 文档搜索
- 收藏与书签
- 工具栏和菜单
- Inspector 状态

随着功能增加，这里很容易成为维护瓶颈。尤其是未来加入全文搜索、批注和工作区之后。

我会在下文介绍如何逐步拆分它。

---

# 二、当前的布局设计

这是项目中已有的两张界面截图。

### Library — 资料库

[查看原始截图](file:///Users/caishilin/Desktop/personal/Nacre/tasks/artifacts/nacre-document-inspector/evidence/toolbar-browse.png)

![Nacre Library](file:///Users/caishilin/Desktop/personal/Nacre/tasks/artifacts/nacre-document-inspector/evidence/toolbar-browse.png)

### Reader — 阅读器

[查看原始截图](file:///Users/caishilin/Desktop/personal/Nacre/tasks/artifacts/nacre-document-inspector/evidence/contents.png)

![Nacre Reader](file:///Users/caishilin/Desktop/personal/Nacre/tasks/artifacts/nacre-document-inspector/evidence/contents.png)

当前整体结构是典型的 macOS 三栏布局。

```text
┌───────────────┬──────────────────────────────┬──────────────┐
│               │           Toolbar            │              │
│   Sidebar     ├──────────────────────────────┤  Inspector   │
│               │                              │              │
│   Library     │                              │   Contents   │
│   Favorites   │       Library Browser        │              │
│   Recent      │                              │   File Info  │
│               │              or              │              │
│   Folders     │                              │              │
│     ├─ docs   │       Document Reader        │              │
│     └─ src    │                              │              │
│               │                              │              │
└───────────────┴──────────────────────────────┴──────────────┘
```

这个布局本身很合理。我建议保留三栏结构，重点提升每个区域的信息价值，以及不同使用场景之间的切换体验。

## 当前体验的几个问题

| 区域 | 当前表现 | 改进机会 |
|---|---|---|
| Sidebar | 以文件系统为核心 | 增加阅读任务和个人组织方式 |
| Gallery | 文件名和简短摘要 | 展示文档内容特征和阅读状态 |
| Reader | 正文阅读 | 增加摘录、批注、关联文档 |
| Inspector | 目录和文件信息 | 承载与当前文档有关的操作 |
| Search | 资料库按标题匹配 | 正文搜索、章节搜索、跨文档定位 |
| Favorites | 文件收藏与阅读书签共用 | 分离文档收藏和具体位置标记 |
| Navigation | 浏览与阅读切换 | 支持连续阅读、快速预览和对照阅读 |

从已有截图也能看到，浏览模式下即使没有文档目录，右侧 Inspector 仍可能占据较大的空间。

这里有一个很明确的改进方向。

**让界面根据用户当前在做什么，决定显示哪些信息。**

---

# 三、我对 Nacre 的产品设想

我希望 Nacre 最终能够覆盖一个完整的阅读过程。

```text
     Discover           Read             Capture
      发现资料           阅读内容           保留重点
         │                 │                 │
         ▼                 ▼                 ▼
     ┌────────┐       ┌────────┐       ┌────────┐
     │Library │ ────▶ │ Reader │ ────▶ │ Marks  │
     └────────┘       └────────┘       └────────┘
         ▲                                   │
         │                                   ▼
     ┌────────┐                        ┌────────┐
     │ Search │ ◀───────────────────── │ Review │
     └────────┘                        └────────┘
       再次找到                            回顾整理
```

用户可以把 Nacre 当作自己的本地阅读空间。

例如，我正在研究一个新的开源项目，其中有 README、架构设计文档、API Reference、PDF 论文以及一些 HTML 报告。

我希望能够：

1. 直接添加这个项目的文件夹。
2. 快速找到应该优先阅读的文档。
3. 在多个文档之间跳转。
4. 对重要段落做标记和记录。
5. 第二天继续昨天的阅读进度。
6. 一周后通过搜索重新找到某个技术细节。
7. 将阅读过程中积累的内容导出为 Markdown。

这会让 Nacre 拥有更明确的产品价值。

---

# 四、我的界面设计构想

以下是我建议的概念布局，均为未来设计提案。

## Idea 01 — Home 阅读首页

**优先级 P0**

我会为 Nacre 增加一个 Home 页面，作为用户重新打开应用时的可选入口。

```text
┌─────────────────────────────────────────────────────────────────────┐
│ ● ● ●    ▥       ‹  ›          Home                   ⌕ Search     │
├────────────────┬────────────────────────────────────────────────────┤
│                │                                                    │
│  NACRE         │  Continue Reading                                  │
│                │                                                    │
│  ⌂ Home        │  ┌────────────────┐ ┌──────────────┐ ┌───────────┐ │
│  ▤ All Files   │  │ MD             │ │ PDF          │ │ MD        │ │
│  ☆ Favorites   │  │ Architecture   │ │ Swift Design │ │ API Guide │ │
│  ◷ Recent      │  │                │ │              │ │           │ │
│  ⚑ Read Later  │  │ ██████░░  75%  │ │ ███░░░  42%  │ │ ██░░  25% │ │
│  ❝ Highlights  │  └────────────────┘ └──────────────┘ └───────────┘ │
│                │                                                    │
│  COLLECTIONS   │  Pinned                                            │
│                │                                                    │
│  ◇ Swift       │  ☆  Nacre Architecture.md                Today    │
│  ◇ Design      │  ☆  Swift API Guidelines.pdf            Yesterday │
│  ◇ Research    │                                                    │
│                │  Recently Updated                                  │
│  FOLDERS       │                                                    │
│                │  MD   Library Design.md                  10:32     │
│  ▾ Nacre       │  PDF  Engineering Handbook.pdf           09:20     │
│    › docs      │  MD   Development.md                     Yesterday │
│    › examples  │                                                    │
│                │                                                    │
└────────────────┴────────────────────────────────────────────────────┘
```

首页主要解决三个问题。

- **Continue Reading** — 上次读到哪里了？
- **Pinned** — 哪些资料需要经常访问？
- **Recently Updated** — 哪些文档最近发生了变化？

可以进一步展示：

- 当前阅读章节
- PDF 页码
- 上次阅读时间
- 未读更新
- 阅读进度
- 用户添加的标记数量

首页应保持轻量。没有数据的区块直接隐藏，也允许用户选择启动后恢复上次会话。

现有 `LibraryStore` 已经拥有最近阅读和会话数据，可以作为第一版的基础。后续再补充独立于标签页的文档阅读进度记录。

---

## Idea 02 — 更有内容感的 Gallery

**优先级 P0**

现在 Gallery 的卡片主要展示文件名和摘要。我希望它更接近一张文档预览。

```text
┌──────────────────────┐  ┌──────────────────────┐
│                      │  │ ┌──────────────────┐ │
│  # Architecture      │  │ │                  │ │
│                      │  │ │   Swift API      │ │
│  Nacre uses AppKit   │  │ │   Design         │ │
│  for its native...   │  │ │   Guidelines     │ │
│                      │  │ │                  │ │
│  ─────────────────   │  │ └──────────────────┘ │
│  ▪ Application       │  │                      │
│  ▪ Document Reader   │  │                      │
├──────────────────────┤  ├──────────────────────┤
│ Architecture.md    ☆ │  │ Swift Design.pdf   ☆ │
│ Markdown · 8 min     │  │ PDF · 128 pages      │
│ █████████░░░    72%  │  │ ████░░░░░░░░    31%  │
└──────────────────────┘  └──────────────────────┘
```

根据文档类型生成不同的预览。

| 格式 | 卡片预览 |
|---|---|
| Markdown | 一级标题、正文、列表或图片 |
| PDF | 首页缩略图或最近阅读页 |
| HTML | 本地静态页面缩略图 |
| JSON | 格式化的结构预览 |
| Image | 图片缩略图 |
| Folder | 内部文档数量和代表性内容 |

我还会增加原生 macOS 风格的交互。

- `Space` 快速预览
- `Return` 打开阅读
- `⌘ + Return` 新标签页打开
- 卡片尺寸调整
- 多选与批量操作
- 支持拖入 Collection
- 鼠标悬停时显示快捷操作

技术上建议使用后台生成、磁盘缓存、按需加载的方式。不要为每张 Markdown 卡片创建一个长期驻留的 WKWebView。

---

## Idea 03 — 新增连续阅读布局

**优先级 P0**

这是我最想为 Nacre 增加的一种布局。

目前主要有 Gallery 和 List。我会再增加一种 **Column View**，类似 Apple Notes 和 Mail 的使用方式。

```text
┌──────────────────────────────────────────────────────────────────────┐
│ ● ● ●   ▥      ‹ ›      [ Gallery | List | Columns ]        ⌕   ⓘ  │
├──────────────┬───────────────────┬───────────────────────────────────┤
│              │                   │                                   │
│  Library     │  12 Documents     │  Architecture                     │
│              │                   │                                   │
│  Home        │ ┌───────────────┐ │  Updated today · 8 min read       │
│  All Files   │ │ Architecture  │ │                                   │
│  Favorites   │ │ Nacre uses... │ │  Overview                         │
│  Recent      │ └───────────────┘ │                                   │
│              │                   │  Nacre is a native macOS reader   │
│  Folders     │  Development      │  designed for local documents.    │
│              │  Build and run... │                                   │
│  ▾ Nacre     │                   │  Application Structure            │
│    ▾ docs    │  Security         │                                   │
│              │  File access...   │  The application consists of...   │
│              │                   │                                   │
│              │  Usage            │  ┌─────────────────────────────┐  │
│              │  Open folders...  │  │ let reader = Reader()       │  │
│              │                   │  └─────────────────────────────┘  │
│              │                   │                                   │
└──────────────┴───────────────────┴───────────────────────────────────┘
```

这种布局特别适合：

- 阅读 GitHub 项目文档
- 浏览技术博客集合
- 查阅 API 文档
- 阅读按章节拆分的 Markdown 书籍
- 连续查看大量短文档

用户用上下方向键切换文档，右侧立即更新正文，无需频繁返回资料库。

### 三种浏览模式

| 模式 | 使用场景 | 建议快捷键 |
|---|---|---|
| List | 文件管理、大量资料 | `⌘1` |
| Gallery | 视觉浏览、发现文档 | `⌘2` |
| Columns | 连续阅读、快速查阅 | `⌘3` |

前两个快捷键已经存在，第三个可以自然加入。

在较窄的窗口中，可以自动折叠最左侧导航。打开 Inspector 时，也应优先保证正文具有合适的阅读宽度。

---

## Idea 04 — 沉浸式阅读模式

**优先级 P1**

Nacre 需要一个非常安静的阅读空间。

```text
┌────────────────────────────────────────────────────────────────────┐
│ ● ● ●      ‹             Architecture.md                  Aa   ··· │
│ ────────────────────────────────────────░░░░░░░░░░░░░░░░░░░░░░░░ │
│                                                                    │
│                                                                    │
│                 Architecture                                       │
│                                                                    │
│                 8 min read · 2,410 words                            │
│                                                                    │
│                 Overview                                           │
│                                                                    │
│                 Nacre is a native macOS application                 │
│                 designed to provide a beautiful and                 │
│                 lightweight reading experience.                     │
│                                                                    │
│                 Application Structure                              │
│                                                                    │
│                 The main application is built around                │
│                 a collection of native components...                │
│                                                                    │
│                                                                    │
│                         62%  ·  3 min left                          │
└────────────────────────────────────────────────────────────────────┘
```

建议增加一个独立的 **Focus Mode**。

- 隐藏左右侧栏。
- 自动隐藏非必要工具栏控件。
- 正文居中，限制最大行宽。
- 顶部细线显示阅读进度。
- 鼠标接近边缘时临时显示目录。
- 支持阅读主题、字体、字号、行距、段距。
- 退出时恢复进入前的布局。

### 阅读主题

| Theme | 风格 |
|---|---|
| Paper | 温暖纸张色，适合长文 |
| Classic | 当前经典正文排版 |
| System | 跟随 macOS 系统外观 |
| Midnight | 深色低亮度阅读 |
| Code | 面向技术文档，突出代码与表格 |

正文区域可以形成 Nacre 自己的视觉语言。外围控件继续使用系统原生设计。

---

# 五、让 Nacre 真正有竞争力的功能

## Idea 05 — Highlights & Notes

**优先级 P1 · 核心差异化能力**

我认为这是继多格式阅读之后，Nacre 最值得发展的能力。

当用户选择一段文字时，在附近显示一个轻量的浮动操作栏。

```text
                ┌──────────────────────────────┐
                │  ●  ●  ●  ●   │  ✎  ❝  ⧉   │
                └──────────────┬───────────────┘
                               ▽

   Nacre uses AppKit for its native application shell.

   The document rendering engine is independent from
   the application window and navigation structure.
```

用户可以执行：

- Highlight
- Add Note
- Copy Quote
- Copy Markdown
- Copy Link to Selection

同时扩展右侧 Inspector。

```text
┌──────────────────────────────┐
│ Contents   Marks   Info      │
├──────────────────────────────┤
│                              │
│  4 Highlights       ⌕        │
│                              │
│  ▌The document rendering     │
│  ▌engine is independent...   │
│                              │
│    可以将渲染层进一步抽象。     │
│                              │
│    Architecture · § 2.1      │
│  ──────────────────────────  │
│                              │
│  ▌File access is limited     │
│  ▌to authorized paths...     │
│                              │
│    Security · § 4            │
│                              │
│  ──────────────────────────  │
│                              │
│  ⚑ Bookmark                  │
│    Rendering Pipeline        │
│                              │
│                              │
│        Export as Markdown    │
└──────────────────────────────┘
```

### 一个重要的设计决定

**批注默认独立保存在 Nacre 的本地数据库中，保持原始文档内容不变。**

这对开发者尤其重要。阅读 Git 仓库中的 Markdown 文件时，不应该因为添加一条批注就产生 Git Diff。

定位方式可以根据文档类型设计。

| 格式 | 定位依据 |
|---|---|
| Markdown | 章节路径、选中文本、前后文、文本偏移 |
| HTML | 文本引用、DOM 范围及前后文 |
| PDF | 页码、选区坐标、文本引用 |
| Image | 归一化矩形坐标 |

当原始文件发生变化时，优先通过引用文本和上下文重新寻找位置。无法可靠定位的批注应保留，并明确提示用户重新关联。

这部分能力将成为后续知识管理的基础。

---

## Idea 06 — Universal Search

**优先级 P0 · 高频效率功能**

当前资料库搜索在 [LibraryWindow.swift](file:///Users/caishilin/Desktop/personal/Nacre/macOS/LibraryWindow.swift) 第 252 行开始的 `updateBrowser()` 中，最终通过 `item.title.localizedStandardContains(query)` 过滤文档。

这意味着当前资料库搜索主要依赖标题。

我建议把现有 `⌘P` 升级为统一搜索入口。

```text
       ┌─────────────────────────────────────────────────────┐
       │  ⌕  rendering pipeline                         esc │
       ├─────────────────────────────────────────────────────┤
       │  All    Files    Headings    Contents    Marks      │
       ├─────────────────────────────────────────────────────┤
       │                                                     │
       │  FILES                                              │
       │  MD   Rendering Pipeline.md                         │
       │       Nacre / docs                                  │
       │                                                     │
       │  HEADINGS                                           │
       │  #    Rendering Pipeline                            │
       │       Architecture.md › Document Reader             │
       │                                                     │
       │  CONTENTS                                           │
       │  ¶    The rendering pipeline converts Markdown...    │
       │       Development.md · Line 128                     │
       │                                                     │
       │  HIGHLIGHTS                                         │
       │  ❝    A rendering pipeline should be isolated...     │
       │       Research.pdf · Page 32                        │
       │                                                     │
       ├─────────────────────────────────────────────────────┤
       │  ↑↓ Navigate       ↵ Open       ⌘↵ Open in New Tab  │
       └─────────────────────────────────────────────────────┘
```

进一步支持轻量的搜索语法。

| 输入 | 结果 |
|---|---|
| `architecture` | 跨文档搜索 |
| `#rendering` | 搜索章节标题 |
| `type:pdf swift` | 搜索 PDF |
| `in:docs security` | 限定目录 |
| `is:unread` | 查找未读文档 |
| `is:marked` | 查找存在阅读标记的文档 |
| `>focus` | 执行应用命令 |

技术上可以采用 SQLite FTS5，在本地建立全文索引。

第一阶段优先支持 Markdown 和纯文本，再扩展 PDF 文本与静态 HTML。中文检索需要单独验证分词策略，扫描版 PDF 则需要额外的 OCR 能力。

---

## Idea 07 — Collections 虚拟文档集合

**优先级 P1**

当前侧边栏更接近实际文件系统。

但用户往往需要按照自己的研究主题组织文档。

```text
LIBRARY

  ⌂  Home
  ▤  All Documents
  ☆  Favorites
  ◷  Recent
  ⚑  Read Later
  ❝  Highlights

COLLECTIONS                         ＋

  ◇  Swift Development             24
  ◇  App Design                    18
  ◇  AI Research                   36
  ◇  Reading List                   9

SMART COLLECTIONS

  ◈  Recently Updated
  ◈  Unread PDFs
  ◈  With Notes

FOLDERS                             ＋

  ▾  Projects
     ›  Nacre
     ›  Seahorse
  ›  Documents
  ›  Downloads
```

Collections 允许用户将散落在不同文件夹中的资料放在一起，无需移动文件。

一个文档可以同时出现在多个 Collection 中。

例如：

```text
                    Swift Design.pdf
                           │
             ┌─────────────┼────────────┐
             ▼             ▼            ▼
           Swift       App Design    Read Later
```

Smart Collections 则可以通过动态规则组织文档。

我会让这些分组支持折叠，默认只展示少量常用入口，避免侧边栏越来越复杂。

---

## Idea 08 — Split Reading 对照阅读

**优先级 P2 · 面向开发者和研究用户**

```text
┌──────────────────────────────────────────────────────────────────┐
│ ● ● ●      ▥        Architecture.md       │     API Guide.pdf   │
├─────────────┬─────────────────────────────┬──────────────────────┤
│             │                             │                      │
│  Library    │  Architecture               │  API Reference       │
│             │                             │                      │
│  Favorites  │  Document Reader            │  DocumentReader      │
│  Recent     │                             │                      │
│             │  The reader handles         │  func show(...)      │
│  Folders    │  different document         │                      │
│             │  formats through...         │  Parameters          │
│  ▾ docs     │                             │                      │
│    API      │  Rendering                  │  Returns             │
│    Guide    │                             │                      │
│             │  ...                        │  ...                 │
│             │                             │                      │
└─────────────┴─────────────────────────────┴──────────────────────┘
```

适合以下场景。

- 左边阅读架构文档，右边查 API。
- 左边阅读论文，右边记录 Markdown 笔记。
- 左边查看英文文档，右边查看翻译。
- 左边编辑 Markdown，右边实时预览。
- 同时查看同一份文档的两个章节。

每个阅读窗格独立维护导航、缩放、滚动位置和标签状态。

这个功能对现有架构的影响相对较大，因此我会放在后续版本。

---

## Idea 09 — Document Intelligence

**优先级 P2**

在基础阅读体验足够成熟之后，可以考虑引入 AI。

我会优先考虑与文档直接相关的能力。

| 功能 | 场景 |
|---|---|
| Summarize | 生成当前文档概要 |
| Explain Selection | 解释选中的段落或代码 |
| Translate | 翻译当前选区 |
| Ask Document | 基于当前文档回答问题 |
| Compare Documents | 比较多份文档 |
| Generate Outline | 为缺少结构的文档生成目录 |
| Related Documents | 推荐资料库中的关联文档 |
| Reading Notes | 整理用户已有的摘录和批注 |

AI 可以作为 Inspector 的可选标签页。

```text
┌──────────────────────────────┐
│ Contents  Marks  Ask  Info   │
├──────────────────────────────┤
│                              │
│  Ask this document           │
│                              │
│  Summarize                   │
│  Explain key concepts        │
│  Extract action items        │
│                              │
│  ─────────────────────────   │
│                              │
│  How does rendering work?    │
│                              │
│  The application uses two    │
│  rendering engines...        │
│                              │
│  Sources                     │
│  ↗ Architecture § 2.1        │
│  ↗ Rendering § 3.2           │
│                              │
│  ┌────────────────────────┐  │
│  │ Ask a question...    ↑ │  │
│  └────────────────────────┘  │
└──────────────────────────────┘
```

考虑到 Nacre 的本地文件属性，我建议默认关闭外部 AI 服务，明确展示发送范围，并优先支持可选的本地模型。回答应提供能够跳回原文的引用。

---

# 六、建议的下一代架构

要支持上述功能，我建议逐步将当前以窗口控制器为中心的架构，演进为职责更明确的模块化架构。

```text
┌────────────────────────────────────────────────────────────────┐
│                         Presentation                           │
│                                                                │
│  Sidebar     Home     Browser     Reader     Inspector     HUD │
└──────────────────────────────┬─────────────────────────────────┘
                               │
┌──────────────────────────────┴─────────────────────────────────┐
│                         Application                            │
│                                                                │
│   Workspace          Navigation          ReadingSession        │
│   Coordinator        Coordinator         Controller            │
│                                                                │
│   Library            Search              Editor                │
│   Controller         Controller          Controller            │
└──────────────────────────────┬─────────────────────────────────┘
                               │
┌──────────────────────────────┴─────────────────────────────────┐
│                           Domain                               │
│                                                                │
│  Document    Collection    ReadingProgress    Annotation        │
│  Bookmark    Workspace     DocumentLocation   SearchResult      │
└──────────────────────────────┬─────────────────────────────────┘
                               │
┌──────────────────────────────┴─────────────────────────────────┐
│                        Infrastructure                          │
│                                                                │
│  FileAccess    SQLite     FTS5      Thumbnail     FileWatcher   │
│                                                                │
│  PDFKit        WebKit     Markdown Editor         Quick Look    │
└────────────────────────────────────────────────────────────────┘
```

这里面有四个关键的架构演进。

## 1. 拆分 LibraryWindow 的职责

建议逐步形成以下结构。

```text
macOS/
├── App/
│   ├── NacreApp.swift
│   └── AppCommands.swift
│
├── Workspace/
│   ├── LibraryWindow.swift
│   ├── WorkspaceCoordinator.swift
│   ├── NavigationController.swift
│   └── TabController.swift
│
├── Library/
│   ├── LibrarySidebar.swift
│   ├── LibraryBrowser.swift
│   ├── LibraryIndex.swift
│   ├── HomeViewController.swift
│   └── CollectionStore.swift
│
├── Reader/
│   ├── ReadingPane.swift
│   ├── ReadingSession.swift
│   ├── DocumentRenderer.swift
│   ├── PDFRenderer.swift
│   ├── WebRenderer.swift
│   └── DocumentInspector.swift
│
├── Editor/
│   ├── MarkdownEditor.swift
│   ├── MarkdownLine.swift
│   └── DraftController.swift
│
├── Annotations/
│   ├── Annotation.swift
│   ├── DocumentAnchor.swift
│   └── AnnotationStore.swift
│
├── Search/
│   ├── SearchIndex.swift
│   ├── SearchService.swift
│   └── SearchPanel.swift
│
└── Infrastructure/
    ├── FileAccess.swift
    ├── FileWatcher.swift
    ├── Database.swift
    └── ThumbnailCache.swift
```

这是目标结构示意。实际开发时可以跟随功能逐步提取，无需进行一次大规模重构。

## 2. 建立统一的 Document 模型

现在阅读位置、文件收藏和书签已经有对应的数据结构。

未来可以引入更稳定的文档身份，以及统一的文档位置模型。

```swift
struct Document {
    let id: DocumentID
    var url: URL
    var title: String
    var format: DocumentFormat
    var metadata: DocumentMetadata
}

enum DocumentLocation {
    case heading(String)
    case page(Int)
    case text(TextAnchor)
    case scroll(Double)
}

struct ReadingProgress {
    let documentID: DocumentID
    var location: DocumentLocation
    var fraction: Double
    var updatedAt: Date
}
```

统一的位置模型可以服务于：

- 继续阅读
- 书签
- 全文搜索结果跳转
- Highlights
- AI 引用
- 导航历史
- 文档内部链接

这里还需要解决文件重命名、移动以及同路径文件被替换时的身份识别问题，否则很容易丢失历史记录或错误关联批注。

## 3. 抽象文档渲染器

当前 `DocumentReader` 同时处理 PDFKit 和 WebKit。

可以逐渐提取一个统一接口。

```swift
@MainActor
protocol DocumentRenderer: AnyObject {
    var view: NSView { get }

    func load(_ document: DocumentData) async throws

    func navigate(to location: DocumentLocation) async

    func currentLocation() async -> DocumentLocation?

    func find(_ query: String) async

    func selection() async -> DocumentSelection?
}
```

然后分别实现不同的渲染器。

```text
                  DocumentRenderer
                          │
          ┌───────────────┼───────────────┐
          │               │               │
      WebRenderer     PDFRenderer    ImageRenderer
          │
    ┌─────┼─────┐
    │     │     │
   MD    HTML  JSON
```

后续如果要扩展 EPUB、纯文本、CSV 或其他格式，可以更独立地实现。

不同格式的能力存在差异，还可以通过可选能力接口区分文本选择、目录、批注与编辑支持。

## 4. 引入本地数据库

随着文档数量和阅读数据增加，建议采用 SQLite 管理结构化数据。

| 数据 | 建议存储 |
|---|---|
| 外观、字号、窗口偏好 | UserDefaults |
| 文件授权 | 沿用现有文件授权机制 |
| 原始文档 | 用户文件系统 |
| 文档元数据 | SQLite |
| 阅读进度 | SQLite |
| Collections | SQLite |
| Highlights / Notes | SQLite |
| 全文索引 | SQLite FTS5 |
| 缩略图 | 本地缓存目录 |
| 临时渲染结果 | 内存缓存 |

需要明确区分用户创建的数据与可重新生成的缓存。

例如，全文索引和缩略图可以删除后重建。用户的批注、阅读记录和 Collection 则需要迁移、备份和导出能力。

---

# 七、视觉设计方向

我建议 Nacre 保持一种 **Quiet, Native, Content-first** 的视觉风格。

它属于你的海洋应用家族，Nacre 本身又有珍珠母、贝壳内层的含义，非常适合克制的视觉设计。

### 建议的视觉语言

| 元素 | 设计方向 |
|---|---|
| 主色 | 保留现有青绿色，适当降低饱和度 |
| 辅助色 | 珍珠白、浅海蓝、柔和灰紫 |
| Sidebar | 系统原生材质，清晰的分组层级 |
| Toolbar | 使用 SF Symbols，减少常驻操作 |
| Gallery | 内容预览、更细的边界、更少装饰 |
| Reader | 强调排版、行宽和阅读舒适度 |
| Inspector | 紧凑、上下文相关、随时可隐藏 |
| 动画 | 轻量淡入淡出、原生分栏过渡 |
| Status | 仅在有意义时显示进度和状态 |

我会让 Nacre 的品牌感主要来自三个地方。

1. 优秀的正文排版。
2. 一致的文档缩略图设计。
3. 克制的珍珠色与青绿色点缀。

尤其不建议在阅读区域大量使用玻璃效果、渐变背景和装饰性卡片。阅读本身需要足够稳定的视觉环境。

---

# 八、建议的产品路线图

如果由我负责接下来的版本规划，我会这样安排。

| 阶段 | 主题 | 功能 | 优先级 | 工作量 |
|---|---|---|---|---|
| Phase 1 | 阅读效率 | Columns View | P0 | 中 |
| Phase 1 | 阅读效率 | Continue Reading | P0 | 小～中 |
| Phase 1 | 阅读效率 | 更丰富的 Gallery 预览 | P0 | 中 |
| Phase 1 | 阅读效率 | Quick Open / 章节搜索 | P0 | 中 |
| Phase 2 | 阅读体验 | Focus Mode | P1 | 小～中 |
| Phase 2 | 阅读体验 | 阅读主题与排版 | P1 | 中 |
| Phase 2 | 阅读体验 | Home | P1 | 中 |
| Phase 2 | 数据基础 | SQLite、全文索引 | P0 | 大 |
| Phase 3 | 知识积累 | Highlights & Notes | P1 | 大 |
| Phase 3 | 知识积累 | Collections | P1 | 中 |
| Phase 3 | 知识积累 | Markdown 摘录导出 | P1 | 中 |
| Phase 4 | 专业阅读 | Split Reading | P2 | 大 |
| Phase 4 | 专业阅读 | Workspace 会话 | P2 | 中～大 |
| Phase 4 | 专业阅读 | EPUB 等更多格式 | P2 | 大 |
| Phase 5 | 智能阅读 | AI、关联文档、语义搜索 | P2 | 大 |

工作量是基于当前代码结构的相对估计。

---

# 九、如果现在只做三个功能

我会非常明确地选择下面三个。

### ① Columns View

**让 Nacre 更适合连续浏览和阅读。**

它会直接改变应用的使用方式，而且可以复用当前的文件树、列表以及阅读器组件。

### ② Universal Search

**让用户快速找到自己需要的内容。**

从文件名、章节标题开始，再逐步扩展到正文和批注。这是一个随着资料库规模增长而越来越有价值的功能。

### ③ Highlights & Notes

**让用户在 Nacre 中形成自己的阅读积累。**

当用户拥有数百条个人摘录、批注和阅读位置之后，Nacre 就会成为一个具有长期使用价值的个人工具。

---

我心目中 Nacre 的最终产品定位可以用一句话概括。

> **Nacre — A beautiful home for your local documents.**
>
> 一个让本地文档更易阅读、查找和积累的个人空间。

它可以吸收 Apple Notes 的组织方式、Preview 的原生阅读体验、Bear 的排版以及 Raycast 的搜索效率，同时保持自身轻量、本地优先的特点。

**我最推荐先探索 Columns View + 全新的 Gallery + Contextual Inspector 这一组布局设计。** 这三个改动可以保留现有界面的大部分结构，同时明显提升产品的完整度。

---

*本次分析基于当前工作区源码、已有架构文档和项目保存的历史界面截图，包括尚未提交的代码。没有修改应用代码，没有启动应用或运行测试。以上概念布局和架构演进均为设计建议，尚未实现。*