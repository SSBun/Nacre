# 用 AppKit 重写 Nacre 阅读器

| Field | Value |
| --- | --- |
| Status | Blocked (2026-12-12 16:27) |
| Artifacts | [Artifacts](../artifacts/nacre-appkit-rewrite/) |
| Kind | Task |

## Target
- [x] T1: Nacre 成为仅支持 macOS 的原生 AppKit 应用。窗口、文件夹侧栏、图库与列表、搜索、浏览导航及文档详情外层采用全新的独立视觉设计，布局和交互借鉴备忘录分析。
- [x] T2: 现有经典配色仅用于文档详情中的 Markdown 正文。保留已支持的文档格式、文档渲染能力、本地只读访问及已有文档和数据的可用性。
- [x] T3: 移除被替代的旧界面代码、设计与 Tauri／Windows／Linux 构建路径，原生应用可构建并验证关键浏览及阅读流程。

## Plan

1. 保留已验证的文件授权边界并迁移本机收藏、会话、文档位置和阅读偏好。
2. 用 AppKit 交付新的窗口、侧栏、分组图库、列表、搜索与阅读导航。将文档模块和 Markdown 经典色彩限制在详情正文。
3. 清理旧实现、设计和桌面构建路径，核对真实构建及原生窗口。
4. 对实际改动开展独立只读复核。当前工具目录未发现独立子代理入口，需在交付关卡重新核对。

## Execution Log

### 001 — 用户确认与源码边界

用户确认 macOS 专用、全新 AppKit 界面，以及仅 Markdown 正文保留经典配色。旧窗口与浏览状态跨 SwiftUI、AppKit 和 WebKit。目录授权保存在既有 grants.json，目录列表用旧 UserDefaults JSON，阅读偏好、收藏及会话位于应用原 WebKit origin。新入口需保留这些数据路径的兼容读取。

### 002 — 原生界面与文档渲染

AppKit 接管应用入口、窗口、资料库、阅读控件和设置。PDF 切换到 PDFKit，Markdown、JSON、静态 HTML 和图片通过正文 WebKit 渲染。沿用旧版应用标识、目录列表和路径授权，并增加旧阅读状态导入。

### 003 — 构建与实机验证

修复最终应用包签名、正文渲染器就绪和窄窗口图库排版。macOS 26.5.1 实测图库、列表、文件名搜索、文档内查找、相对文档链接和返回图库。用隔离应用标识验证五类文件打开，并以旧版本存储键写入样本，验证收藏、书签、最近记录、阅读设置、已打开文档和滚动位置恢复。

### 004 — 修正全高侧栏与图库顶部

用户提供对照截图，核实备忘录的侧栏背景延伸到标准窗口按钮，图库标题、计数、操作和搜索位于右侧同一高度。Nacre 改用全高内容视图和透明标题栏，移除横向分隔线，把图库标题和计数放到分栏分界右侧。macOS 26.5.1 实测普通与 560×420 窗口、侧栏开关、列表切换、文件名搜索、打开文档与返回图库。修正后的分析报告保留在[备忘录图库报告](../artifacts/macos-notes-ui-analysis/reports/macos-notes-gallery.html)。

### 005 — 密集图库截图复查

用户截图显示滚动时卡片在顶部出现突兀的裁切，且标题位于图库左缘之外。使用 57 个合成及仓库示例文档在实际窗口重现。对齐标题和图库左缘，为滚动中的内容加入顶部淡出。截图也发现窄窗中标题与计数被工具栏收起，改为在右侧内容顶部显示紧凑标题，并保持搜索入口。最终构建截图复查了普通和 560×420 窗口、图库和列表滚动、返回顶部、Markdown 正文及返回图库。仅在隔离副本操作和保存示例截图。

### 006 — 侧栏箭头与文件夹状态图标

用户截图显示侧栏展开箭头高于同一行的文件夹图标。调整 AppKit 原生展开控件的绘制区域，给文件夹行增加闭合与打开两种轮廓，图标跟随实际展开状态更新。macOS 26.5.1 在隔离样本中截图确认已展开和已折叠的根目录、子目录在多层缩进下对齐。通过原生展开控件和左右方向键打开、关闭子目录。

### 007 — 统一浏览与阅读工具栏

用户要求去掉标题底框与阅读区第二条工具栏。改用窗口原生标题和副标题，按图库、列表与阅读状态更换主工具栏条目。阅读区铺满主工具栏下方，文档内查找只在需要时弹出。实测标准与 560×420 窗口、图库与列表、Markdown、PDF、目录按钮、文档内查找命中、标签菜单及返回图库。截图复查发现列表切换时第一条记录会被表头遮挡，按 AppKit 实际滚动内边距复位后复拍确认四条记录均可见。

### 008 — 文档查找面板布局

用户截图显示查找浮窗超出主窗口右缘，焦点描边紧贴浮窗边界。将面板改为阅读区内右上角的浮层，限制宽度，给搜索框和三个操作按钮留出内边距并垂直对齐。没有查询反馈时收起状态行。在 1110 点和 560 点宽的隔离窗口截图核对边界及对齐，实测工具栏、⌘F、匹配和无匹配、关闭按钮、Escape 与点击面板外关闭。

### 009 — 清除旧 Tauri 构建残留

清除仓库中旧 Rust 编译和 Tauri schema 目录，删除本地 npm 安装残留的 Tauri CLI、插件和命令链接，合计约 1.7 GiB。移除两条旧 Tauri 生成目录的忽略规则。再次运行 TypeScript 检查和现行 macOS 构建，应用包通过严格签名校验。

## Task Summary

**macOS 应用**（[macOS](../../macOS/)）加入 AppKit 窗口、全高侧栏、图库、列表、搜索和阅读导航。主工具栏随浏览与阅读状态切换，标题采用原生窗口文字。保留本机授权与阅读状态迁移。

**正文渲染**（[src](../../src/)、[public](../../public/)）复用 Markdown、代码高亮、公式、图表和 JSON 正文处理，限制经典配色到 Markdown 正文，原生 PDF 由 PDFKit 呈现。

**构建与使用文档**（[scripts](../../scripts/)、[docs](../../docs/)）产出可本地打开的 macOS 应用包，更新开发入口和使用说明，清理旧界面、设计稿、Tauri 源码和对应资源。

## Self Assessment

| 维度 | 等级 | 依据与证据 | 限制 |
| --- | --- | --- | --- |
| 简洁性 | A | 原生控件承载界面和 PDF 阅读，复用现有授权与正文渲染。见 T1、T2 和 T3。 | 保留旧 WebKit 存储 origin 以读取历史状态。 |
| 稳定性 | A | 发布构建签名校验通过。以隔离身份走系统打开文档和历史数据导入路径。见 T2 和 T3。 | 实机验证覆盖 macOS 26.5.1。最低支持版本和用户实际的旧数据未做实机检查。 |
| 完整性 | A | 图库、列表、搜索和五类文档均经过运行验证，活动构建和依赖路径已清理。见 T1、T2 和 T3。 | 图表和其他正文功能复用既有实现，实机操作覆盖代表性示例，未逐项遍历所有格式变体。 |

## Block

- Reason: 当前 Pi 会话未提供可建立新上下文并限制为只读的独立审阅子代理入口。全高侧栏与密集图库滚动修正已实测，整体重写仍待 R2 独立审阅。
- Unblock when: 当前工作区可由独立的只读 Reviewer 访问，且该 Reviewer 可以针对当前快照运行、返回并登记一轮审阅结果。

## Result

- T2: 最新包打开 Markdown、JSON、静态 HTML、PDF 和 PNG 样本。实测 Markdown 相对链接与文档内查找。经典配色样式限定于 Markdown 正文，见[阅读截图](../artifacts/nacre-appkit-rewrite/evidence/markdown.png)。保留只读文件打开和路径授权入口。隔离旧存储样本恢复目录、收藏书签、最近记录、字号、行高、外观、活动文档及滚动位置。
- T1: macOS 26.5.1 实测全高侧栏、多层目录、图库、列表、文件名搜索、阅读与返回。原生标题无底框，主工具栏按浏览和文档切换，正文铺满剩余空间。[图库](../artifacts/nacre-appkit-rewrite/evidence/toolbar-gallery.png)、[列表](../artifacts/nacre-appkit-rewrite/evidence/toolbar-list.png)、[Markdown](../artifacts/nacre-appkit-rewrite/evidence/toolbar-markdown.png)、[PDF](../artifacts/nacre-appkit-rewrite/evidence/toolbar-pdf.png)。文档查找面板在宽窄窗口中保持在阅读区右上角，控件居中对齐，匹配反馈按需显示。[普通窗口](../artifacts/nacre-appkit-rewrite/evidence/find-layout.png)、[匹配结果](../artifacts/nacre-appkit-rewrite/evidence/find-layout-match.png)、[窄窗](../artifacts/nacre-appkit-rewrite/evidence/find-layout-narrow.png)。已核对正文查找命中和无匹配、关闭按钮、Escape、点击外面和 ⌘F。最新构建二进制 SHA256 为 65553eca4c5ea3a064e8b50a81576ef58dca5b1a8d14930a62182d9191b62788。
- T3: 截至基线 991f3d5 的工作区改动已移除旧界面、设计稿、Tauri 源码及构建依赖。清除本地 src-tauri/target、src-tauri/gen 及遗留 Tauri npm 工具和插件，约 1.7 GiB。清理后再次运行 npm run check、npm run build:mac、git diff --check 和 codesign --verify --strict，通过。最新应用二进制 SHA256 为 65553eca4c5ea3a064e8b50a81576ef58dca5b1a8d14930a62182d9191b62788。未执行测试套件。
- Review gate: Required — R2 要求以同一快照启动新的独立只读审阅。
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R2
- State: Stale
- Reason: 应用入口、完整界面、混合渲染控制、数据迁移和构建路径大范围改写。
- Snapshot: snapshot:tasks/artifacts/nacre-appkit-rewrite/evidence/081d8d62f5d80713bcb754602e0b25701812dbe22da4b5e262e5f3f8c478db13.json#081d8d62f5d80713bcb754602e0b25701812dbe22da4b5e262e5f3f8c478db13
- Evidence: 三条目标结果、原生窗口截图与旧状态迁移的隔离运行记录。
- Task fingerprint: c43be54bb30d3a6c25572820d7becef2b21d7423724584e6a1d06aed3611f9d7
