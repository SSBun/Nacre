# Nacre 架构

Nacre 使用 AppKit 管理窗口、菜单和原生编辑器。应用入口选择文档渲染器，阅读界面只依赖渲染协议。现有 PDF 由 PDFKit 显示，Markdown、静态 HTML、JSON 和图片由本地 WebKit 页面显示。

## 代码分层

[Package.swift](../Package.swift) 声明五个生产目标。`Nacre` 是唯一的可执行目标。其余四个目标独立编译，跨模块接口使用 Swift 的 `package` 可见性，包外不提供公共库。

| 目标 | 允许直接依赖的项目模块 |
| --- | --- |
| `NacreDomain` | 无 |
| `NacreApplication` | `NacreDomain` |
| `NacreInfrastructure` | `NacreDomain`、`NacreApplication` |
| `NacrePresentation` | `NacreDomain`、`NacreApplication` |
| `Nacre` | 上述四个模块 |

[macOS 构建脚本](../scripts/macos.sh) 使用 `swift build --explicit-target-dependency-import-check error` 拒绝未声明的跨目标导入。直接调用 SwiftPM 时也要带上该参数，避免已缓存的同级模块掩盖越界引用。该检查约束包内模块导入，不限制系统框架。呈现与基础设施互不导入，入口向窗口注入存储、文件访问、诊断服务和渲染器。

| 目录 | 职责与依赖 |
| --- | --- |
| [Domain](../macOS/Domain/) | 文档内容和格式判断、目录条目、资料库条目、阅读位置与偏好、Markdown 行模型。独立于窗口、文件授权、持久化和渲染引擎。 |
| [Application](../macOS/Application/) | 构建资料库索引，管理工作区、标签、阅读会话和草稿，定义文件、存储、诊断、界面与渲染协议。与领域层一起独立编译。 |
| [Presentation](../macOS/Presentation/) | `LibraryWindow` 处理窗口、文件授权弹窗、菜单、焦点和原生视图切换。`LibrarySidebar`、`LibraryBrowser` 管理文件树、图库和列表。`ReadingPane` 在原生编辑器与阅读宿主之间切换，`DocumentInspector` 展示目录与文件信息。 |
| [Infrastructure](../macOS/Infrastructure/) | 文件授权与保存、资料库持久化、诊断日志、PDFKit 和 WebKit 适配器。适配器实现应用层的协议。 |
| [App](../macOS/App/NacreApp.swift) | 启动应用，创建每个窗口使用的服务和渲染器，装配路由、旧版数据读取、系统事件与菜单。 |

[src](../src/) 和 [public](../public/) 是网页适配器的正文资源。`classic.css` 影响 Markdown 正文。[构建脚本](../scripts/macos.sh) 组装 `.app`，资源路径和语言文件保持原位。

## 资料库浏览

[LibraryCoordinator](../macOS/Application/Library/LibraryCoordinator.swift) 持有当前扫描任务和索引。刷新时先剔除已移除的根目录，保留其余目录的上次结果。新扫描按根目录顺序共享 30,000 项预算，只允许最新一轮扫描发布结果。目录读取、卡片摘要和资料库状态分别使用 [DirectoryScanning、DocumentPreviewProviding 和 LibraryRepository](../macOS/Application/Library/LibraryServices.swift)。

[LibraryQuery](../macOS/Application/Library/LibraryQuery.swift) 根据位置和搜索文本生成 `LibraryResult`。文件夹默认只显示直属文档，输入搜索词后匹配该目录树内的文档标题。最近阅读保留访问顺序。按修改时间排序时可以按日期分组。图库直接使用结果中的分区，列表从同一组分区生成行。分栏模式的 [ReadingList](../macOS/Presentation/Library/ReadingList.swift) 也使用这些分区，按需异步加载摘要。窗口通过 `WorkspaceCoordinator` 打开选中的文档，程序恢复选中行时不触发打开操作。`NSSplitViewController` 管理目录、内容列表、正文和可选检查器。中栏使用 `contentList`，工具栏分隔线跟随第二条分隔线。窗口缩窄时优先收起目录，空间不足以并排时将同一个列表移入正文容器，打开文档时再移回。文件大小来自资料库扫描，列表单元格无需重新读取文件。`LibraryState.columns` 是可选字段，旧资料库沿用原有图库或列表设置。

## 每个窗口的状态归属

| 组件 | 管理的状态和操作 |
| --- | --- |
| [WorkspaceCoordinator](../macOS/Application/Workspace/WorkspaceCoordinator.swift) | 协调资料库、阅读与编辑切换。通过 `ReadingStore` 保存标签快照、活动索引和最近记录。 |
| [TabController](../macOS/Application/Reading/TabController.swift) | 按标签 ID 管理选择、位置、前进后退和关闭时的相邻标签。 |
| [ReadingSession](../macOS/Application/Reading/ReadingSession.swift) | 持有当前打开任务、请求序号和渲染状态，恢复位置，并在授权、读取与渲染后核对请求。 |
| [DraftController](../macOS/Application/Editing/DraftController.swift) | 按文件路径共享草稿和进行中的保存任务。通过 `DraftBuffer` 读取实时文本，通过 `MarkdownStorage` 读写授权文件。 |

[服务协议](../macOS/Application/Workspace/WorkspaceServices.swift) 将原生窗口、文件访问和持久化留在应用层之外。编辑器保留实时文本，草稿保留上一次读取或保存的文件快照。写入完成后用实时文本和新快照比较，保存期间新增的编辑仍会标为未保存。

关闭同一路径的最后一个标签、重新载入、关闭窗口和退出应用时，草稿控制器决定是否询问。窗口负责展示保存、放弃和取消选项。用户选择保存时，若写入失败或仍有未保存的修改，流程中止。

## 打开与切换文档

1. `WorkspaceCoordinator` 选择目标标签。`ReadingSession.begin` 取消上一次打开任务并生成新序号，窗口将序号和标签位置传给 `DocumentReader.begin`。宿主重置旧渲染器并清空目录。
2. 编辑中的 Markdown 草稿直接进入原生编辑器。预览优先使用草稿内容，其他文档通过 `DocumentReading` 读取。恢复已有滚动位置或 PDF 页码时不再应用起始书签。
3. [DocumentReader](../macOS/Presentation/Reading/DocumentReader.swift) 调用入口注入的选择函数，将渲染器视图装入正文区域，完成布局，再传入 `RenderRequest`。请求包含授权后的内容、位置、书签、偏好和本次加载的回调。
4. 引擎返回目录。宿主只接受当前请求的结果。位置变更经工作区核对序号后写回当前标签，链接和图片请求交回窗口处理。网页适配器还校验主框架、来源和请求序号。
5. [PDFRenderer](../macOS/Infrastructure/Rendering/PDFRenderer.swift) 管理页码、缩放、目录目的地及搜索选区。[WebRenderer](../macOS/Infrastructure/Rendering/WebRenderer.swift) 管理本地资源、脚本通信、滚动位置与网页进程错误。两者都不持有窗口。

## 替换渲染引擎

以替换 Markdown 的显示方式为例，先实现 [DocumentRenderer](../macOS/Application/Reading/DocumentRenderer.swift)，将 `view` 声明为 `NSView`。每次 `render` 使用请求中的文档内容，返回目录或空数组。`reset` 需释放本次请求并使未完成的操作失效。每次异步等待后，应在改变视图前复核请求序号，避免同一实例显示过期内容。

随后在 `NacreApp` 的 `DocumentReader` 选择闭包中增加 `markdown` 分支，返回该窗口拥有的实现。其余格式继续走原有分支。引擎可根据实际支持的交互选用下列协议。要保持同类文档的功能一致，需要覆盖原有能力与位置恢复行为。

| 协议 | 使用场景 |
| --- | --- |
| `OutlineNavigating` | 使用本次渲染返回的目录标识跳转。 |
| `ChapterProgressProviding` | 扩展目录跳转，按目录索引报告当前章节及滚动进度，排版变化时附带标题在全文中的相对位置。 |
| `DocumentSearching` | 在当前正文中正向或反向查找。原生编辑器保留自己的查找入口。 |
| `ReadingBookmarkProviding` | 返回可保存的章节或页码书签。当前位置不能生成书签时返回 `nil`。 |
| `ReaderPreferenceApplying` | 不重新打开文档即可更新正文偏好。 |
| `PageControlling` | 处理 `PageCommand` 指定的翻页、缩放和页面布局操作。 |

旧版资料库读取在应用入口单独注入。替换网页正文引擎时保留原有迁移读取器，避免影响尚未导入旧数据的用户。增加全新文件格式还需检查领域层格式判断、文件选择与访问策略。

## 阅读工作区联动

`FocusMode` 临时控制窗口工具栏、边缘列表和状态提示。`LibraryWindow` 复用分栏布局判断，保留用户的侧栏偏好。`ReadingAppearance` 将排版选项写入 `ReaderPreferences`，通过可选的 `ReaderPreferenceApplying` 即时应用。PDF 上报页码和总页数换算的进度，章节短线仅挂载于 Markdown。

`ReadingJournal` 仅在成功渲染后登记当前文档，在窗口失焦或切换文档时写回 `LibraryState.records`。记录按文件路径区分，窗口内的 `ReadingTab` 仍独立持有位置。WebKit 按当前可滚动距离报告比例，恢复时按新布局计算像素位置，避免从窄栏切到专注模式时越过文末。旧记录仍能读取。

`QuickOpenIndex` 在面板打开时合并索引、最近阅读、收藏和标签，使用原有 `WorkspaceCoordinator.open` 加载文档。章节结果使用当前文档的渲染票据，切换后丢弃旧跳转。查询不读取文件内容。

## 数据边界

文件夹列表和路径授权沿用机器上的既有键和文件。新版状态保存在 `nacre-appkit-library-v1`。首次成功导入时，通过旧的本地 WebKit 来源只读取得收藏、最近记录、会话及适用的阅读设置，保留原数据。图库预览只读取已授权文件中的有限文本。

后台扫描遵守路径、深度及单次条目上限。`LibraryIndex` 按根目录顺序建立快照，保留文件夹直属文档、跨目录去重结果和修改时间。`TabController` 使用 `ReadingHistory` 管理访问顺序。
