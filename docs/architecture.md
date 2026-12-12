# 架构说明

Nacre 的应用入口、窗口、资料库、设置和菜单均由 AppKit 构建。文档详情页的外层控件也是 AppKit。PDF 使用 PDFKit；Markdown、静态 HTML、JSON 和图片的正文使用本地 WebKit 内容视图。

| 位置 | 职责 |
| --- | --- |
| `macOS/NacreApp.swift` | 应用启动、系统打开事件、菜单及状态栏入口 |
| `macOS/LibraryWindow.swift` | 原生窗口及工具栏、窗口级浏览和阅读状态、文件授权交互 |
| `macOS/LibrarySidebar.swift` | `NSOutlineView` 文件夹与资料库导航 |
| `macOS/LibraryBrowser.swift` | `NSCollectionView` 图库、`NSTableView` 列表、分组、卡片摘要 |
| `macOS/LibraryStore.swift` | 收藏、最近记录、阅读会话、设置和旧版本兼容读取 |
| `macOS/ReadingPane.swift` | 文档详情外层、前后切换、搜索、目录、PDF 选项 |
| `macOS/DocumentReader.swift` | PDFKit 视图、WebKit 正文、位置与文档链接 |
| `macOS/FileAccess.swift` | 既有文件授权、规范路径、文件和目录只读访问 |
| `src/`、`public/` | 正文处理、资源、语义列表、内容样式；`classic.css` 作用于 Markdown 正文 |
| `scripts/macos.sh` | SwiftPM 构建、静态正文资源和 `.app` 组装 |

## 数据边界

文件夹列表和原有路径授权沿用机器上的既有键和文件。新版状态保存在 `nacre-appkit-library-v1`。第一次读取成功时，通过旧的本地 WebKit 来源只读导入收藏、最近记录、会话及适用的阅读设置。保留原数据以便回看。用户选中文档后，窗口将读取结果交给相应的详情渲染器。图库预览只读取已授权文件中的有限文本。

后台目录扫描遵守路径、深度及单次条目上限。界面对应当前选中范围，较早的读取任务在用户切换文档后不会覆盖当前视图。
