# 架构说明

默认应用由原生macOS壳和共享文档渲染层组成。

| 位置 | 职责 |
| --- | --- |
| `Package.swift` | SwiftPM可执行应用及最低macOS版本 |
| `macOS/FolioApp.swift` | Nacre应用入口、阅读Window、Settings及菜单栏状态入口 |
| `macOS/ReaderChrome.swift` | 标签、检查器与原生阅读界面 |
| `macOS/WorkspaceSidebar.swift` | 工作区文件树 |
| `macOS/ReaderSettings*.swift` | 标准标签式设置及九项偏好控件 |
| `macOS/ReaderBridge.swift` | WKWebView、原生消息及前端状态回传 |
| `macOS/FileAccess.swift` | 路径授权、目录和文件读取边界 |
| `src/main.ts` | 文档、标签与导航状态及渲染调度 |
| `src/settings.ts` | 偏好归一化、本机存储与订阅 |
| `src/pdf.ts`、`src/images.ts` | PDF及图片加载与显示 |
| `public/` | 正文样式、字体及HTML入口 |
| `scripts/macos.sh` | 前端／Swift构建及原生bundle暂存 |
| `src-tauri/` | 保留的Tauri 2／Rust应用路径与共享图标 |

原生控件将动作交给同一ReaderBridge，前端处理后通过状态消息回传。设置成功写入本机存储后才提交状态及通知，不在原生设置界面另建一份持久偏好。

`npm run build`通过esbuild生成`dist/`，再复制静态样式、字体和PDF.js资源。原生bundle将这些文件放入`Contents/Resources/Reader/`，通过既有WebKit协议加载。

源码目录可以独立移动和构建，但应用身份、桥接名称、存储键及历史包名保持兼容；这些内部名称不代表仍从旧源码目录加载代码。
