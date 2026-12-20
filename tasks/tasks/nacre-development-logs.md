# 设计可开关的本地开发诊断日志

| Field | Value |
| --- | --- |
| Status | Blocked (2026-12-13 00:29) |
| Artifacts | [Artifacts](../artifacts/nacre-development-logs/) |
| Kind | Plan |

## Target
- [x] T1: 用户可在 Nacre 设置中开启或停止本地诊断记录，在 Finder 中找到本次会话的日志文件。
- [x] T2: 日志能关联 Markdown 编辑、即时排版、预览和保存事件，足以区分当前实现已知的故障路径。
- [x] T3: 关闭后停止采集，记录留在本机并有容量上限。诊断日志不包含文档正文或本地文件路径。

## Scope

设计并实现本地开发诊断日志。首批埋点覆盖本次截图涉及的 Markdown 编辑器，并串联现有阅读预览、保存和关窗流程。设置和文件机制适用于常规开发版和打包版，默认关闭。

## Decisions

### 设置和文件生命周期

- 在 `NacreSettings` 增加 `Development` 区域，包含 `Record Diagnostic Logs` 开关、录制状态、`Show Log in Finder` 和 `Mark Issue`。开关即时生效，开启后跨重启保留，关闭后停止接收事件。每次开启或应用启动恢复录制时创建新会话。日志首条记录构建标识、macOS 版本、当前模式和粗粒度状态，以便在已经打开的编辑器里开始录制。问题标记只写时间与当前会话标识。
- 诊断开关单独存入 `UserDefaults`。由 `ApplicationDelegate` 创建并持有同一个记录器，传给设置、窗口和文件服务。日志路径为 `~/Library/Logs/Nacre/<bundle-id>/session-<time>-<id>.jsonl`，临时验证包按 bundle ID 隔离。目录权限建议 `0700`，文件权限建议 `0600`。
- 使用串行后台写入器和有界队列。编辑和光标变化按短窗口聚合，模式切换、保存和错误事件优先。磁盘失败时在设置显示失败状态，以 `Logger` 记录一条已清理错误。开启失败或写入中断都不影响编辑和保存。关闭时停止采集并排空已接受的事件。异常退出后可读取已落盘的完整行，读取器可忽略末尾残缺行。
- 建议每个应用标识全量上限 20 MiB、单文件 5 MiB，最多保留七天。按会话轮换，优先清理最旧的已关闭文件。多进程共用标识时同步管理总量，跳过仍打开的文件。无法为下一条记录腾出空间时显示已暂停，避免突破总量。

### 事件与字段

每行是一个 JSON 对象。公共字段为 `schemaVersion`、`timestamp`、进程内递增的 `seq`、`level`、`component`、`event`、`sessionID`。和文档操作有关的事件附加本次录制内随机的 `documentID` 和 `operationID`，使同一文档切换标签后仍可关联。底层文件服务沿用调用方传入的关联标识，不持有编辑器状态。

| 事件 | 产生位置 | 字段与诊断用途 |
| --- | --- | --- |
| `editor.mode` | `LibraryWindow` 切换模式；`ReadingPane` 挂载视图后回报 | 请求与最终模式、挂载结果、编辑器焦点是否成功、草稿是否存在。区分工具栏已触发和视图已切换。 |
| `editor.presentation` | `MarkdownEditor` 处理选区、文本改动和布局更新 | 触发类别、光标所在块类型、选区范围和文档长度使用 UTF-16、输入法组字状态、按语法类别计数、实际隐藏或替换的标记数、耗时，以及 `applied`、`unchanged`、`markedText`、`unsupportedSyntax` 等受控结果。行内代码和链接只记录是否检测到对应结构。字形回调只累计计数，避免在热路径逐字写入。 |
| `preview.render` | `DocumentReader.show` 和 WebKit 生命周期回调 | 记录开始和成功、过期取消或失败，注明来自草稿还是磁盘、渲染耗时及安全的错误分类。 |
| `markdown.save` | `LibraryWindow.saveMarkdownDraft` 和 `FileAccess.saveMarkdown` | 记录接受保存、目标检查、原子替换和草稿状态更新。阶段结果区分文件身份变化、外部版本冲突、权限不足和 I/O 失败。 |
| `draft.transition` | `LibraryWindow` 的标签切换、重载、关闭及退出 | 草稿是否存在、是否有未保存改动，以及保存、放弃或取消。 |
| `capture.marker` / `capture.dropped` | 用户点击问题标记或缓冲区溢出 | 前者用来定位复现点，后者记录省略的事件数量和类别。 |

字段由事件类型明确列出。正文、文件名、路径、URL、具体输入键、剪贴板和未经清理的错误描述都不进入文件。系统错误仅映射为有限类别及经过审查的数字码。文档标识在录制结束后失效。WebKit 需要额外诊断字段时，只接收与当前文档渲染任务匹配的受控事件。日志文件只保存在本机。

### 现场排查

打开 `Development` 录制，在 Markdown 编辑器里点击有格式的标题、把光标移开并复现现象，然后点击 `Mark Issue` 和 `Show Log in Finder`。读取 JSONL，先按 `sessionID` 和 `seq` 找到标记，再按 `documentID` 核对前后的 `editor.presentation`。如果结果为 `unsupportedSyntax`，可以判断当前编辑器没有对应排版规则。如果显示 `applied` 且已产生隐藏标记，可结合截图继续查字形呈现；如果结果是 `markedText`，则查看结束组字后是否补做排版。保存问题沿同一个 `operationID` 查看冲突发生在文件检查、替换还是状态更新。

## Plan

1. 实现原生记录器和结构化事件类型，接通设置、会话开始／停止、Finder 定位和问题标记。验证存储上限、禁用状态及 I/O 错误反馈。
2. 按事件表接入真实代码入口。优先实现编辑器状态和排版事件，再接入预览、保存与草稿生命周期。逐条检查字段来源及隐私。
3. 在实际应用中验证开关、日志字段、顺序、容量、过期清理和写入状态。用含行内代码、链接、标题及外部保存冲突的合成文档复现并从日志独立还原操作顺序。检查文件没有样本文本或路径，关闭录制后确认文件不再增长。

## Execution Log

### 001 — 核对截图和实际链路

截图可见光标所在行带 `##`，以及上方的行内代码和链接标记以源文显示。`MarkdownLine` 只识别标题、列表和引用。`MarkdownEditor` 根据选区和输入法状态决定排版。当前记录的唯一相关 `NSLog` 位于旧阅读状态导入失败分支，编辑和保存目前没有可关联的本地诊断事件。截图可以用于判断已显示的界面状态，无法单独确认故障发生时的选区和布局过程。

### 002 — 拟定设置、事件和保留边界

现有 `NacreSettings` 管理原生设置，`ApplicationDelegate` 已持有窗口和 `FileAccess`，适合提供单一日志会话。首批事件可在现有回调获取必要诊断值。使用受控 JSONL 文件记录会话，保留结构化主线，并用系统日志报告少量写入失败。未执行部署、运行验证或编辑器修复。

### 003 — 接入现有设置与记录器

用户确认实施。工作区同时引入了带分类的设置窗口，开发录制直接用其现有导航和分组，复用同一进程的 `DiagnosticLog`。应用启动恢复选项，退出排空队列。问题标记以实际落盘成功为准。文件写入串行，跨实例的轮换与清理使用目录锁、文件锁和总容量检查。排版状态与实际传给 AppKit 的字形变更分别记录，保存的 UI 与文件阶段共用一个操作标识。

### 004 — 隔离端到端和生产入口检查

macOS 26.5.1 的隔离应用首次启动无日志目录。录制后目录权限为 `0700`，文件为 `0600`。开启并退出后，用同标识重新启动自动建立新会话。预置八天旧文件和逼近 20 MiB 的合成日志，实测清除过期文件并使总量低于上限。每文件 5 MiB 分段规则已核对，未在 GUI 把单个录制文件写满。

在真实编辑器中复现行内代码／链接未排版、标题源码切换、字形更新、预览、原文件保存和外部冲突。最终日志含 32 条可解析且顺序一致的事件，保存成功及冲突按 `operationID` 可分别还原。标记后状态显示写入时间，Finder 选中本次文件。关闭后继续编辑，文件的 SHA-256 未变。检查原始 JSONL 未包含测试正文、名字、路径、链接或输入文本。[日志样本](../artifacts/nacre-development-logs/evidence/diagnostic-session.jsonl)

Debug 和 Release 均构建成功，`npm run check`、字符串表检查、签名验证和 `git diff --check` 均通过。未运行项目测试套件。运行 `npm run dev` 重启实际开发版，验证其二进制 UUID 与隔离版一致，当前设置已经停在 Development 页，录制关闭。[设置截图](../artifacts/nacre-development-logs/evidence/settings.png)

## Task Summary

**开发日志**（[macOS](../../macOS/)）新增本地结构化录制、问题标记、Finder 定位、轮换和保留清理，采集模式、即时排版、预览、保存和草稿迁移事件。

**开发说明**（[docs](../../docs/)）记录使用方法、事件关联、保留期和字段范围。

## Self Assessment

| 维度 | 等级 | 依据与证据 | 限制 |
| --- | --- | --- | --- |
| 简洁性 | A | 复用设置菜单、分类和现有编辑／保存入口，以一个记录器收集受控事件。 | 本地总容量与多个实例共用目录需要额外的文件锁。 |
| 稳定性 | A | 验证重启恢复、默认不建文件、路径和内容隔离、旧文件清理、容量约束、关闭后不继续记录。 | 运行环境为 macOS 26.5.1，5 MiB 分段通过代码核对。未运行项目测试套件。 |
| 完整性 | S | 已用实际设置启动与关闭录制，核对标记、Finder 定位和 32 条关联事件。 | 独立复核仍待可用的只读审查工具。 |

## Block

Reason: 持久化诊断记录涉及隐私字段和日志轮换。当前会话未提供可新建并限制为只读的独立审查工具，R2 审查未完成。

Unblock when: 可用的独立只读 Reviewer 针对记录的源码与证据快照完成复核，主会话处理发现并完成最终验证。

## Result

- T1: 实际 npm run dev 开发版已打开设置的 Development，显示 Record Diagnostic Logs 且初始关闭。隔离构建验证开启、实时显示标记写入时间、Finder 选中本次 JSONL，并在应用重启后为已启用的设置创建新会话。
- T2: macOS 26.5.1 实际应用产生的 32 条 JSONL 记录按 seq 排序。用同一 documentID 验证模式、标题字形、行内语法暂不支持、草稿预览和问题标记。两次保存用各自 operationID 区分成功写入和外部版本冲突。
- T3: 首次禁用不创建日志目录。关闭录制后继续编辑，日志 SHA-256 不变。隔离目录权限 0700，日志 0600，八天旧日志自动删除，预置日志超过容量时清理至 20 MiB 内。JSONL 正则与字节核对未发现样本正文、文件名、路径、URL 或输入。
- Review gate: Required — 新增诊断持久化、文件清理和隐私字段。当前工具目录无具备真实只读隔离的独立 Reviewer。
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R2
- State: Current
- Reason: 新增跨实例协调的本地诊断持久化、保留清理和运行时隐私字段。
- Snapshot: snapshot:tasks/artifacts/nacre-development-logs/evidence/8034981774c75271257ff3db09f036e346e8df57e63d27b3c831c3516dea4c20.json#8034981774c75271257ff3db09f036e346e8df57e63d27b3c831c3516dea4c20
- Evidence: 目标结果、实际设置截图、32 条隔离 JSONL、Debug／Release 构建、TypeScript 检查和现行 npm run dev 验证。
- Task fingerprint: 3afa026a407d262ba56d8eae02bfcf53998bc88f316b99ac4517ea63df0df14c
