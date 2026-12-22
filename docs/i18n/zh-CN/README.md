<h1 align="center"><img src="../../../docs/assets/nacre-ivory.jpg" width="100%" alt="Nacre — 在 Mac 上安静阅读。珍珠白的鹦鹉螺正在翻书。"></h1>

<p align="center"><strong>在 Mac 上阅读本地文档，找回上次读到的地方。</strong><br>
从 AI 生成的报告里搜出一句话，下一稿到手后，只读有变化的段落。</p>

<p align="center">
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/macOS-14%2B-334155" alt="macOS 14+"></a>
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/Swift-5.9%2B-C44525" alt="Swift 5.9+"></a>
  <a href="../../../docs/development.md"><img src="https://img.shields.io/badge/Node.js-22%2B-357347" alt="Node.js 22+"></a>
</p>

<p align="center"><a href="#start"><strong>从源码构建</strong></a> · <a href="../../../docs/usage.md">使用指南</a> · <a href="https://github.com/SSBun/Nacre/issues">反馈问题</a></p>

<p align="center"><a href="../../../README.md">English</a> · <strong>简体中文</strong> · <a href="../../../docs/i18n/zh-TW/README.md">繁體中文</a> · <a href="../../../docs/i18n/ja/README.md">日本語</a> · <a href="../../../docs/i18n/ko/README.md">한국어</a> · <a href="../../../docs/i18n/de/README.md">Deutsch</a> · <a href="../../../docs/i18n/fr/README.md">Français</a> · <a href="../../../docs/i18n/es/README.md">Español</a> · <a href="../../../docs/i18n/pt-BR/README.md">Português (Brasil)</a> · <a href="../../../docs/i18n/ru/README.md">Русский</a></p>

[![Nacre 首页示例资料库，三栏展示彩色标签、海岸笔记摘要和潮池图文指南](../../../docs/assets/nacre-home-promo.jpg)](../../../docs/assets/nacre-home.png)

<a name="start"></a>

## 构建并打开 Nacre

目前尚未发布安装包。请准备 macOS 14 或更高版本、Git、带 macOS SDK 的 Swift 5.9 或更新工具链、Node.js 22 或更高版本及 npm。以下命令会构建并打开本机的 Release 版本。

```sh
git clone https://github.com/SSBun/Nacre.git
cd Nacre
npm ci
npm run check
npm run build:mac
open .build/Nacre.app
```

按 `⇧⌘O` 选择刚克隆的仓库中的[示例文件夹](../../../examples/)。按 `⌘3` 并排查看目录、文档列表和正文。只打开一个文件时按 `⌘O`。

## 分几次读完一份报告

- **凭一句话找到原文**。按 `⇧⌘K` 搜索多篇文档，按格式、目录、日期或阅读进度筛选。把搜索保存为智能集合，之后新增的匹配文档也会出现。
- **回到某一章**。按 `⌘K`，输入 `#` 和标题。按 `⇧⌘F` 隐藏侧栏。重新打开应用后仍能接着上次的位置阅读。
- **只看改动**。其他应用改写文件后，按 `⌘R` 重新加载，再按 `⇧⌘R` 对比，可跳到当前章节或页面。选择「将全部变化标为已读」后，下次会与当前显示的版本比较。
- **对照原文**。阅读含代码、公式和图表的 Markdown，展开 JSON 树，或打开静态 HTML、PDF 和图片。按 `⌘F` 查找当前文档中的文字。

## 本机数据与使用限制

首次阅读时，本地缓存按文件路径保存一份文本快照。清除缓存会删除快照，换路径后会重新开始比较。图片和没有文本的扫描页无法比较。单个文件上限为 32 MiB。

搜索和对比无需 AI 服务。远程图片可能发出网络请求。请只授权可信目录。在 Markdown 编辑器中按 `⌘S` 会写入原文件。

界面支持英语和简体中文。Nacre 将偏好与会话从 `com.linguamark.reader` 导入 `com.ssbun.nacre`，保留旧数据。开发命令 `npm run dev` 会请求退出正在运行的 Nacre 实例，再打开 `.build/debug-app/Nacre.app`。请先保存工作。

## 中文文档

[使用指南](../../../docs/usage.md) · [构建与调试](../../../docs/development.md) · [架构](../../../docs/architecture.md) · [文件授权](../../../docs/security.md) · [参与贡献](../../../docs/contributing.md) · [授权与品牌说明（尚无项目许可证）](../../../docs/licensing.md)
