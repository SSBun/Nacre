# 实现 Nacre 原生阅读空间侧栏

| Field | Value |
| --- | --- |
| Status | Blocked (2026-12-11 15:02) |
| Artifacts | [Artifacts](../artifacts/native-reading-sidebar/) |
| Kind | Task |

## Scope

在当前工作区落实已确认的原生侧栏设计。保留 macOS 14 部署、现有正文引擎、收藏／最近记录持久化和文件授权。开始时 ReaderBridge.swift、ReaderChrome.swift、src/main.ts 已有标签右键菜单相关修改；本任务不移除这些修改，不修改 ReaderChrome.swift。不创建 worktree，不运行测试。

## Plan

1. 已完成：恢复窗口、侧栏、文件访问和正文状态链路。
2. 已完成：实现固定收藏、最近阅读、多根目录、懒加载与文件名筛选，采用系统侧栏样式。
3. 已完成：类型检查、Debug 构建和应用启动，实际观察筛选、打开、收藏、最近阅读及显示全部。
4. 待完成：使用有真实只读隔离能力的新独立 Reviewer 检查固定六文件快照；核实发现并补充多目录并列、旧系统与辅助功能检查后最终验收。

## Decisions

原生侧栏使用 NavigationSplitView 内的 List(.sidebar) 和 DisclosureGroup，理想宽度 280、范围 230–420，交给系统处理材质，不为系统侧栏另加玻璃背景。收藏只展示普通文档，目录收藏与阅读书签仍保留在原快捷打开入口。收藏最多占 128pt 高的固定区域，避免挤走文件树。最近阅读用原生 popover。多根目录沿用现有 workspaceDirectories 存储，增加／移除只影响侧栏列表，不删除文件。

默认不显示点开头项、常见依赖／构建目录及不支持阅读的文件；显示全部后不支持文件仍不可打开。正常浏览逐层加载，搜索时递归扫描文件名并保留父目录；扫描限制为 32 层、20,000 个候选项，支持取消和部分结果提示。递归只在已授权根目录内进行，符号链接跳过；不更改原授权策略。

## Execution Log

### 001 — 链路与实现

确认原应用只显示选中的一个根目录，收藏与最近阅读由 TypeScript 正文引擎持久化。新增 sidebarFavorites／sidebarRecents 状态投影和 favoriteFile 动作，复用现有存储。目录打开接入最近记录，重开收藏／最近文档同样更新顺序。新增 WorkspaceTree.swift，包含目录展示模型、加载状态及行视图；FileAccess 增加有范围／取消／深度／数量限制的目录列表查询。

### 002 — 构建与原生运行修正

npm run check、swift build 和 npm run dev 成功；Debug bundle plist 检查通过。agent-desktop 不在 PATH，使用已安装 cua-driver 0.70.5 对确切 Nacre 窗口做背景观察与操作。初次看到应用目录授权 sheet，未替用户批准；随后刷新观察时 sheet 不再出现，目录可读取。

真实运行发现 WebKit 被原生空状态覆盖时，依赖 requestAnimationFrame 的状态推送停滞；仅将原生 reader_state 合并调度改为 queueMicrotask。重启后确认正文、原生标签和侧栏状态一致。另发现加载 task 附着动态 Group 导致无匹配时持续加载；将加载模型与任务移到稳定的根／目录行。修正后无匹配提示约 561ms 出现，清除筛选后目录约 433ms 恢复。

### 003 — 运行证据与限制

在 macOS 26.5.1 上观察最终 Debug 应用。输入 README 显示匹配文件与多级祖先目录；选中根 README 后正文可读。目录右键 Add to Favorites 后固定收藏与树星标出现，Recent reading 原生 popover 包含该文档；随后通过原有收藏动作撤回验证新增收藏。Show all files 开启后可见 .git、node_modules，关闭后消失并恢复默认过滤。展开 docs 后看到 guide.md、storage.md 和子目录。最终保留阅读窗口，筛选为空、显示全部关闭。

实际操作仅覆盖一个现有根目录；多根并列由 ForEach 与独立展开状态静态核对，未额外加入用户文件夹。未运行 macOS 14、浅色及各系统辅助偏好，未运行单元测试或测试套件。UI 观察和静态版本核对不替代这些未执行项。

### 004 — 独立审查能力缺口

本次跨 SwiftUI、actor 目录扫描、WebKit 状态和持久收藏／最近记录，按 R2 处理。当前工具集合没有新子 Agent 启动工具，也无法提供所需的真实只读隔离；未尝试用 shell 嵌套宿主或同一 Agent 自审冒充独立审查。固定六文件快照已保存，任务不得在独立审查和必要补充检查前标为完成。

### 005 — 文件行收藏入口调整

用户根据截图要求移除文件右键菜单的 Open，并在文件行尾提供收藏图标。已将只在收藏时出现的静态星标替换为始终可操作的无边框按钮：未收藏空心、已收藏实心，使用现有 favoriteFile 动作；保留可访问动作名称和 help，不支持文件不显示收藏按钮。右键菜单去掉 Open，暂保留收藏动作作为替代入口。swift build、git diff --check 与 npm run dev 通过，已重新启动开发版；本轮未单独运行 UI 操作和测试。用户另询问的路径复制、Finder 定位、导出等仅提供建议，未擅自扩展实现。此修改使先前六文件审查快照过期，独立审查要求继续保留。尝试刷新快照被 CLI 以 snapshot requires an active task 拒绝；任务仍为 Blocked，须在恢复独立审查能力并激活任务后重新生成快照。

### 006 — 纯文字文件菜单

用户接受第一版文件菜单并要求不添加菜单图标。新增共用 WorkspaceFileMenu，用于文件树、收藏和最近文档，提供 Open in New Tab、收藏切换、Copy Absolute Path、Copy File Name、Show in Finder，所有菜单项均不传 systemImage。保留文件行尾原有收藏星标，文件夹选项菜单同时去掉 Refresh Folders 图标。未添加导出、分享、删除或重命名。

复制路径和文件名通过 FileAccess.authorize 获得规范路径及真实文件名，Finder 定位复用既有授权链；新标签动作用显式 newTab 参数绕过同文件去重，不覆盖当前页。npm run check、git diff --check、npm run dev（含 Swift 构建和 plist 检查）通过。新菜单及强制新标签本轮尚未运行 UI 操作检查。原六文件快照继续过期，Blocked 的独立审查缺口未解除。

## Task Summary

**原生阅读空间**：[macOS](../../macOS) 重做侧栏结构、新增 WorkspaceTree.swift、调整理想宽度，复用原生列表与系统材质；新增授权范围内的受限文件名扫描和状态投影。

**正文状态桥接**：[src](../../src) 增加文档收藏／最近阅读投影与收藏动作，补齐目录打开和重开文档的最近记录；以微任务推送原生状态，避免被空状态覆盖时停滞。

## Self Assessment

| 维度 | 评级 | 依据与证据 | 限制 |
| --- | --- | --- | --- |
| 简洁性 | A | 复用收藏存储和授权，使用系统 List／DisclosureGroup，未新增依赖 | 异步目录展示需要独立加载模型和行视图 |
| 稳定性 | A | 类型检查、Debug 构建及核心真实交互通过；修正两项运行发现 | 尚未独立审查；macOS 14 与辅助偏好尚未运行检查 |
| 完整性 | A | 约定功能均已接线，正文和既有改动保留，核心路径已观察 | 多目录并列仅静态检查，最终验收待独立审查与补充检查 |

## Block

Reason: 当前会话没有可启动全新只读隔离 Reviewer 的工具，R2 必需独立审查无法进行；多目录并列、macOS 14 与辅助偏好仍有明确运行验证限制。

Unblock when: 在具备全新只读子 Agent 能力的会话中恢复该任务，核对固定六文件快照、执行独立审查并处理发现，同时对可用环境补充验证或取得明确的验证范围决定。

## Target

- [ ] T1: 原生侧栏实现固定文档收藏、最近阅读入口、多文件夹平铺独立展开并共用滚动区、按文件名筛选保留父层级，以及默认阅读优先过滤和显示全部开关
- [ ] T2: 使用现代 macOS 原生侧栏与控件，默认理想宽度 280，兼容 macOS 14、深浅色与系统辅助功能，保留现有阅读和文件授权链路，并完成可用构建与运行检查
- [ ] T3: 文件菜单统一采用纯文字，提供新标签打开、收藏切换、真实绝对路径与文件名复制以及 Finder 定位，保留行尾收藏星标，不添加导出等未确认动作

## Review Assessment

- Schema: task-review-assessment/v1
- Level: R2
- State: Stale
- Reason: 跨 SwiftUI 异步树、授权目录扫描、WebKit 状态及收藏最近持久化的行为修改，需要独立审查
- Snapshot: snapshot:tasks/artifacts/native-reading-sidebar/evidence/87188e43860db1ced8644c20b338d3d8732c0d6895b07b1bcf922ba41c335280.json#87188e43860db1ced8644c20b338d3d8732c0d6895b07b1bcf922ba41c335280
- Evidence: npm run check、swift build、npm run dev 通过；cua-driver 实查父层级筛选、文档打开、收藏增删、最近弹层、隐藏项切换、无匹配和清除、嵌套目录展开；其余限制见 Execution Log
- Task fingerprint: db6bd25138152a21179b2f5eb6e9ffc837308cfcd1cd34d3a1c2015dc042e751
## Result

- Review gate: Required — R2 必须独立只读 Reviewer；当前会话没有相应启动工具，不能以自审代替
