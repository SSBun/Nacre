# Nacre 功能演进

- Schema: topic/v1
- Id: nacre-roadmap
- State: Active
- Revision: b59a49dcdefcf1ec2dc86f1f68c1cd87b6342bd1bc0a6d99ae356f2582c18e40

## Scope

维护 Nacre 本地阅读工作台的功能建议、界面方向与技术演进路线，供后续逐项选择。

## Spec Context

### 功能索引

编号沿用原文，后续可直接按编号选择功能。优先级为原建议，阶段表示建议的交付顺序。

| 编号 | 功能 | 优先级 | 体验与范围 |
|---|---|---|---|
| 01 | 阅读首页 Home | P0，完整首页列在第二阶段 P1 | 可选启动首页或恢复会话。继续阅读、置顶、最近更新按需显示。记录独立于标签页的章节、页码、进度、阅读时间、未读更新与标记数。 |
| 02 | 图库 Gallery | P0 | Markdown 排版、PDF 首页或上次阅读页、静态 HTML、JSON、图片与文件夹预览。显示阅读时长、页数和进度。支持空格预览、回车打开、⌘回车新标签、卡片缩放、多选、批量操作、拖入集合与悬停操作。后台按需生成并缓存。 |
| 03 | 分栏连续阅读 Columns | P0 | 保留列表和图库，增加 ⌘3。导航、文档列表与正文并排，方向键换文，窄窗口优先保证正文宽度。检查器随浏览、阅读和选择状态变化，避免空栏。 |
| 04 | 专注阅读 Focus Mode | P1 | 收起侧栏与非必要控件，居中限宽、进度线、预计剩余时间、边缘临时目录，退出恢复布局。调节字体、字号、行距、段距，提供 Paper、Classic、System、Midnight、Code 主题。 |
| 05 | 高亮与笔记 | P1 | 选区浮栏支持多色高亮、笔记、引用、复制 Markdown 与选区链接。区分整篇收藏和位置书签。检查器可搜索标记、回到原文、导出 Markdown。批注独立保存，按章节、文本上下文、DOM、PDF 页与坐标、图片区域定位。文件变更后尝试重定位，保留失联标记供手动关联。 |
| 06 | 统一搜索 | P0 | ⌘P 快速打开文件、章节、正文、摘录和命令。支持格式、目录、未读、标记过滤，方向键选择、原位或新标签跳转。先做文件与章节，再为 Markdown、纯文本、PDF 与静态 HTML 建本地全文索引，评估中文分词与扫描件 OCR。 |
| 07 | 虚拟集合 | P1 | 稍后读、摘录入口、自定义集合和动态规则。文档可跨目录加入多个集合，保留原位置。支持最近更新、未读 PDF、有笔记等规则与可折叠分组。 |
| 08 | 对照阅读与工作区 | P2 | 并排阅读文档、论文与笔记、译文、同文不同章节，或编辑与实时预览。窗格独立维护导航、缩放、滚动与标签，支持工作区会话。 |
| 09 | 文档智能 | P2 | 可选检查器提供摘要、选区解释和翻译、问答、文档比较、生成目录、关联推荐、整理阅读笔记。外部服务默认关闭，明确发送范围，优先考虑本地模型，引用可跳回原文。 |

### 五阶段路线

1. 阅读效率。03 分栏、01 续读、02 图库、06 快速打开与章节搜索。
2. 阅读体验与数据。04 专注和主题、01 完整首页、06 SQLite 与全文索引（P0）。
3. 知识积累。05 高亮、笔记和 Markdown 摘录导出，07 集合。
4. 专业阅读。08 分屏与工作区会话，扩展 EPUB 等格式，评估纯文本和 CSV 渲染。
5. 智能阅读。09 文档智能、关联文档与语义搜索。

原文建议优先考虑 03、06、05。界面探索组合为 03、02 和上下文检查器。这两组建议保留各自用途。

### 跨功能设计与技术基础

- 界面延续原生分栏、系统材质与 SF Symbols。以青绿、珍珠白、浅海蓝和灰紫为点缀，保持正文对比度，减少常驻按钮，按需展示进度和状态。
- 按功能逐步从窗口拆出工作区、导航、标签、资料库索引、阅读会话、搜索与草稿管理。统一文档身份和位置，处理重命名、移动与同路径替换。
- 抽象文档渲染与选区、目录、编辑等可选能力。保留 AppKit、PDFKit、WebKit 和原生 Markdown 编辑。考虑文件变化监听、缩略图缓存和快速预览。
- 原件保留在文件系统，沿用授权机制。偏好与用户数据分开，文档元数据、进度、集合、批注考虑 SQLite，全文索引考虑 FTS5。用户数据支持迁移、备份与导出，缓存可重建。

## Decisions

本次仅记录提案。各项在后续选定时分别确认范围与验收条件。原始回复作为历史参考保留。

## Dependencies



## Resources

| Resource | Kind | Purpose | SHA-256 |
| --- | --- | --- | --- |
| [架构分析与功能演进原文](<nacre-roadmap/resources/original-reply.md>) | reference | 完整保留原回复、界面草图与路线图，供历史查阅 | - |

## Tasks

| Task | Relation | Reference | Purpose | Repository |
| --- | --- | --- | --- | --- |
| [建立 Nacre 功能演进主题并归档原文](<../tasks/nacre-roadmap-topic.md>) | member | self:nacre-roadmap-topic | 建立主题并核验逐字归档 | local |
| [Nacre 分层架构、目录重组与渲染协议重构](<../tasks/nacre-layered-rendering.md>) | member | self:nacre-layered-rendering | 首项实施：分层重构与可替换渲染引擎 | local |
| [Nacre 第二阶段应用层职责拆分](<../tasks/nacre-application-coordination.md>) | member | self:nacre-application-coordination | 提取会话、标签、草稿与工作区协调 | local |
| [Nacre 第三、四阶段资料库解耦与编译边界](<../tasks/nacre-library-modules.md>) | member | self:nacre-library-modules | 架构分层与资料库解耦 nacre-library-modules | local |
| [Phase 3 资料库浏览流程与服务协议](<../tasks/nacre-library-flow.md>) | member | self:nacre-library-flow | 架构分层与资料库解耦 nacre-library-flow | local |
| [Phase 4 SwiftPM 分层模块与依赖验证](<../tasks/nacre-swiftpm-boundaries.md>) | member | self:nacre-swiftpm-boundaries | 架构分层与资料库解耦 nacre-swiftpm-boundaries | local |
| [Nacre 资料库分栏与连续阅读体验优化](<../tasks/nacre-columns-reading.md>) | member | self:nacre-columns-reading | 分栏连续阅读 | local |
| [03.1 原生三栏阅读工作区](<../tasks/nacre-native-columns.md>) | member | self:nacre-native-columns | 原生三栏工作区 | local |
| [分栏文档列表与 Markdown 摘要优化](<../tasks/nacre-reading-list-polish.md>) | member | self:nacre-reading-list-polish | 文档目录优化 | local |
| [Markdown 章节进度导航条](<../tasks/nacre-chapter-rail.md>) | member | self:nacre-chapter-rail | Markdown章节进度与边缘导航 | local |
