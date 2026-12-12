# 评估 Nacre 使用 NSH 的跨平台可行性

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-12 11:46) |
| Kind | Task |

## Target
- [x] T1: 基于 Nacre 当前实现和 NSH 官方材料说明跨平台可行性、可复用部分、平台相关工作，以及现有跨平台入口对选型的影响。

## Scope

评估 Nacre 迁移到 NSH 的技术可行性，以 macOS、Windows 和 Linux 为主要比较范围，并交代移动端和 Web 的文件访问边界。

## Plan

1. 从 Nacre 默认构建入口追踪原生界面、文件访问、消息桥和阅读器。
2. 核对 NSH 的平台、WebView 和文件 API 文档，并比较仓库现有的 Tauri 入口。

## Execution Log

### 001 — 核对现有应用与复用边界

当前工作区基于 `2b15745`，另有原生界面和前端在改。默认入口经 `scripts/macos.sh` 构建 Swift 应用与 `dist/` 资产。`FolioApp.swift` 启动原生阅读窗口，`ReaderBridge.swift` 加载 WKWebView 并桥接 `FileAccess` 与 `src/main.ts`。Markdown、静态 HTML、Mermaid 和 PDF 现有实现依赖浏览器 DOM、Canvas 或 Worker，候选复用路径为保留 WebView 中的阅读器。NSH 外壳需要接入资源加载、受限消息和持久化授权。`package.json`、`native-bridge.ts`、`src-tauri/src/main.rs` 和 Tauri 配置确认现有 Tauri 窗口及文件命令可走同一 `dist/` 前端，Windows 和 Linux 现有功能覆盖仍待运行验证。

### 002 — 核对 NSH 支持与限制

NSH 的平台与 WebView 文档列出桌面三端后端，分别使用 WKWebView、WebView2 和 WebKitGTK。官方 WebView 指南指出 Windows 的子窗口会盖住 NSH 绘制的弹层。Rust 可提供自定义资源协议，消息桥仍需重新对接。标准模块文档说明拖放文件授权仅在本次运行有效，浏览器文件 API 使用应用私有存储。移动端的文件选择和桌面布局迁移需要独立适配。结论基于源码和文档核对，未运行移植原型。

## Task Summary

本次评估仅提供对话结论，未修改应用组件。

## Self Assessment

| 维度 | 等级 | 依据和证据 | 局限 |
| --- | --- | --- | --- |
| 简洁性 | S | 用原生入口、共享 WebView 与 Tauri 入口支撑两条路径的比较。 | 无已知影响本次裁定的冗余。 |
| 稳定性 | A | 核对三端 WebView、资源协议、授权边界与 Windows 弹层差异。 | 未移植或运行，因此仅能确认技术路线和已知风险。 |
| 完整性 | S | 已覆盖可行性、复用、平台工作、现有 Tauri 入口、目标系统与证据边界。 | 本次只要求可行性判断。 |

## Result

- T1: 核对基于 2b15745 的当前工作区及 NSH 平台、WebView、文件 API 文档。NSH 可支撑桌面三端外壳，现有 DOM、Canvas 和 Worker 阅读器适合继续在 WebView 中运行。资源协议、桥接、授权以及 Windows 弹层需适配。Tauri 入口已接到同一前端，可作为先行验证的独立路线。移动端与 Web 的授权和布局另需适配。未构建或运行移植。
- Review gate: Skipped — See Review Assessment for the recorded exemption
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R0
- State: Current
- Reason: 交付基于源码和官方文档的对话分析，无应用文件改动。
- Snapshot: no-deliverable-file-changes;2b15745+working-tree;ReaderBridge.swift:f5b2b0472d252b6edd68142ef43a0916a6283160cea64a423780ec35821d255d;src/main.ts:7003d67be1f8fd1ded5c3fe48a40f85bc77c33770a14779eca6a1bdfc956da7e;src-tauri/src/main.rs:10aec683a34e7f12802bf2ff2df45dca1ee1088eee47c7a56cdb733c92e65bc1
- Evidence: Execution Log 001–002、README、项目入口、共享渲染与 NSH 平台和 WebView 官方文档。
- Task fingerprint: e0d21973ca848481d3aadb9df34b952005b73dd0edf7ca0854d0e9c54b33861d

## Verification

- Passed: 复查核心文件 SHA-256 与本次已读工作区一致，核对 NSH 平台后端、WebView 资源与弹层、Tauri 实际窗口和命令路由。分析不包含运行或测试结论。
