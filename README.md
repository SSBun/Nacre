<p align="center">
  <img src="docs/assets/logo.png" width="128" height="128" alt="Nacre 螺旋贝壳标志">
</p>

<h1 align="center">Nacre</h1>

<p align="center"><strong>原生 macOS 本地文档阅读器</strong></p>
<p align="center">在同一个阅读窗口里浏览 Markdown、JSON、HTML、PDF 和图片。</p>

<p align="center">
  <a href="#快速开始"><img alt="支持 macOS 14 及更新版本" src="https://img.shields.io/badge/macOS-14%2B-252A34?logo=apple&logoColor=white"></a>
  <a href="Package.swift"><img alt="Swift 工具版本 5.9 及更新版本" src="https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white"></a>
  <a href="package.json"><img alt="源码版本 0.6.0" src="https://img.shields.io/badge/source-0.6.0-A791DB"></a>
</p>

<p align="center">
  <a href="#快速开始">快速开始</a> ·
  <a href="docs/usage.md">使用指南</a> ·
  <a href="docs/development.md">开发指南</a> ·
  <a href="docs/documentation-status.md">交付状态</a>
</p>
<p align="center">简体中文 · <a href="docs/documentation-status.md#语言版本">语言版本说明</a></p>

<p align="center">
  <img src="docs/assets/reader.png" width="1040" alt="Nacre 实际运行截图：独立文件树、阅读标签、Markdown 正文与右侧目录">
</p>

> 当前为独立仓库的本地源码版本，尚未配置远程仓库或发布 Nacre 安装包。迁移前的 Folio 发布包不代表这里的当前原生实现。项目尚未提供自身的许可证，详见[授权说明](docs/licensing.md)。

## 快速开始

需要 **macOS 14+、Node.js 22+、npm，以及提供 Swift 5.9+ 的 Xcode 或 Command Line Tools**。

在本仓库根目录执行：

```sh
npm ci
npm run check
npm run dev
```

开发命令构建正文资源和原生应用，随后打开 `.build/debug-app/Nacre.app`。窗口出现后，用 `⌘O` 选择文档，或用 `⌘⇧O` 选择阅读目录。示例位于 [examples](examples/)。

开发启动会重启**本仓库路径下**的旧开发实例，不会安装应用、修改全局 PATH 或更改系统默认文件关联。修改源码后重新执行开发命令；当前没有热更新服务器。

只生成可本地打开的原生应用包：

```sh
npm run build:mac
open .build/Nacre.app
```

这会执行 Release 构建。它不等于正式分发、Apple Developer ID 签名或公证。

## 能做什么

| 场景 | 能力 |
| --- | --- |
| 阅读项目资料 | Markdown 标题、代码高亮、任务列表、脚注、公式、Mermaid 与 ZenUML 图表 |
| 检查结构化文件 | JSON 格式化、高亮、折叠与正文检索 |
| 浏览本地内容 | 静态 HTML、PDF 和常见图片；目录中的不支持文件显示为禁用状态 |
| 在资料之间切换 | 文件树、多个阅读标签、并排阅读、前进／后退、收藏与最近项目 |
| 查找当前位置 | 当前文档搜索、标题目录、文件夹检索与反向链接入口 |
| 调整阅读体验 | 原生设置、字体选择、字号与行高输入、阅读宽度、浅色／深色外观 |

应用只读，不提供文档编辑、文件删除、AI 对话或云同步。对重要行为和支持边界的说明见[使用指南](docs/usage.md)及[安全与限制](docs/security.md)。

## 原生设置

使用“Nacre → 设置…”或 `⌘,` 打开标准标签式设置窗口。分类为通用、外观、阅读和关于；界面使用 SwiftUI 的 `Settings → TabView → Form/Section`。

<p align="center">
  <img src="docs/assets/settings.png" width="600" alt="Nacre 原生阅读设置：字体选择、字号和行高数字输入、阅读宽度菜单">
</p>

字体显示当前名称，通过“选择…”菜单切换预设或本机字体；字号范围为 **14–28 px**，行高为 **1.40–2.40 倍**。两项都可直接输入或使用步进按钮。显示偏好即时生效并保存，会话恢复开关在下次启动时生效。

菜单栏使用独立的螺旋模板图标，菜单提供显示阅读窗口和退出入口。当前实现及验证范围见[开发指南](docs/development.md#验证范围)。

## 常用操作

| 操作 | 快捷键／入口 |
| --- | --- |
| 打开文件 | `⌘O` |
| 打开目录 | `⌘⇧O` |
| 新建／关闭阅读标签 | `⌘T`／`⌘W` |
| 搜索当前文档 | `⌘F` |
| 快捷打开 | `⌘P` |
| 重新读取当前文件 | `⌘R` |
| 后退／前进 | `⌘[`／`⌘]` |
| 打开设置 | `⌘,` |

首次读取文件或相邻资源时，应用会按需请求具体路径的只读访问。允许后继续操作，取消不会扩大授权。应用内授权不能绕过 macOS 隐私保护。

## 文档导航

- [使用指南](docs/usage.md)：打开文件、标签、PDF、图片和常用设置。
- [安全与限制](docs/security.md)：路径授权、静态 HTML、外部资源及文件大小限制。
- [架构说明](docs/architecture.md)：SwiftUI／AppKit、WKWebView、TypeScript 与保留的 Tauri 路径。
- [开发指南](docs/development.md)：独立构建、资源生成、演示与验证边界。
- [历史 Tauri 与更新兼容](docs/legacy-tauri.md)：保留的旧更新配置，不适用于原生版的自动升级承诺。
- [贡献与问题反馈](docs/contributing.md)：复现信息、改动范围和检查命令。
- [授权说明](docs/licensing.md)：项目许可证状态与第三方素材。
- [文档交付状态](docs/documentation-status.md)：语言版本、真实截图、分享封面及待配置项。

## 项目状态与兼容

Nacre 从此前的 Folio／LinguaMark Reader 工作区独立复制，保留现有源码和未提交的应用改动。原工作区未移动或删除，新仓库不继承旧 Git 历史与远程地址。

为保持已有用户数据可用，应用标识仍为 `com.linguamark.reader`，内部存储键、桥接名称、部分包名及样式前缀保持原值。**源码仓库独立不等于用户数据隔离**：使用相同身份的正式应用会继续访问已有设置和授权。

默认开发与验证路径是原生 macOS 应用。`src-tauri/`、Rust 源码与锁文件完整保留，Windows／Linux 及 Tauri GUI 目前没有同等运行验证。原生版不承诺具备旧 Tauri Updater 的更新能力。

本仓库没有配置远程发布、CI 或公开反馈地址，因此不显示虚构的下载、CI 通过或许可证徽章。历史变更保留在 [CHANGELOG.md](CHANGELOG.md)，不代表独立 Nacre 仓库已发布相应二进制。
