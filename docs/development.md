# 开发指南

## 构建与运行

需要 macOS 14+、Node.js 22+、npm 和 Swift 5.9+。先运行 `npm ci`。

| 命令 | 产物或作用 |
| --- | --- |
| `npm run check` | 正文模块 TypeScript 类型检查 |
| `npm run build` | 生成应用内使用的正文资源 `dist/` |
| `swift build` | 构建 Debug 原生可执行文件 |
| `swift test` | 运行 Markdown 排版与文件保存的单元测试 |
| `npm run dev` | 组装并启动 `.build/debug-app/Nacre.app` |
| `npm run build:mac` | 组装 Release `.build/Nacre.app` |
| `npm run build:icons` | 从 macOS 图标母版生成 `AppIcon.icns` |

`npm run dev` 会在编译完成后请求当前用户会话中的 Nacre 实例正常退出，包括旧应用标识、独立验证标识及其他位置的 Nacre 副本。旧实例全部退出后，脚本才会打包并启动一个开发版。如果有实例取消或未能退出，脚本等待 10 秒后报错。并发的开发启动会由同一把锁阻止。`npm run build:mac` 只构建应用包。

构建产物使用现有应用标识，可能读取本机已有的资料库和授权。验证新界面和迁移逻辑时，可以在临时目录用独立 bundle 标识运行副本，配合合成文件和独立状态检查。正式分发需要单独的签名和公证流程。

## 原生与正文边界

AppKit 承担应用导航、窗口级状态、设置和文件选择。以 `open -n` 打开打包后的应用走正常入口。正文模块在 WebKit 中执行，构建时由 esbuild 处理。PDFKit 直接读取已授权的 PDF 数据。Markdown 源文由原生编辑器维护，保存通过原生文件服务执行。

## macOS 图标

母版为 `macOS/Resources/AppIcon.png`。原始素材在 [品牌源素材](assets/sources/) 内，状态栏模板放在 `macOS/Resources/`。构建使用仓库内已提交的 ICNS。需要重新生成时执行 `npm run build:icons`。
