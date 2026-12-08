# 历史 Tauri 与更新兼容

Nacre前身为Folio／LinguaMark Reader。当前独立仓库保留原生macOS路径与旧Tauri2／Rust路径，二者不是相同的设置界面或发布流程。

原生版使用SwiftUI／AppKit和WKWebView，不因为仓库包含`src/updater.ts`就自动具备Tauri Updater。默认原生设置关于页没有承诺旧版的自动升级流程。

## 保留的身份

- 应用标识：`com.linguamark.reader`。
- 本机存储键、WebKit源、桥接命名及部分内部包名保持原值。
- Tauri更新公钥及端点继续沿用历史配置，未指向假设存在的Nacre远程仓库。
- 历史端点位于SSBun/LinguaMarkReader的GitHub Releases，那里已有的包不代表本仓库当前实现。

## 构建与发布边界

`scripts/build-update.mjs`保留原有签名更新产物流程，命令为`npm run build:mac:update`。它仍使用历史仓库的下载地址；在独立Nacre远程发布方案明确前，不要把该输出当成新仓库发布就绪。

该流程可能从`~/.config/LinguaMarkReader/updater.key`或`TAURI_SIGNING_PRIVATE_KEY`读取已有私钥。私钥不在本仓库，迁移没有复制它，也没有更换公钥。不得提交私钥、密码或含这些内容的日志。

更改更新端点、签名身份、版本与架构清单，以及上传、公开发布或替换安装应用，都应作为独立发布工作核对。更新签名不等于Apple Developer ID签名或公证。
