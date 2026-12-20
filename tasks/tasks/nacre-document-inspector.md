# 添加文档右侧栏

| Field | Value |
| --- | --- |
| Status | Blocked (2026-12-13 11:50) |
| Artifacts | [Artifacts](../artifacts/nacre-document-inspector/) |
| Kind | Task |

## Target
- [x] T1: 阅读窗口可以通过菜单或工具栏的右侧栏开关显示或收起右侧栏。
- [x] T2: 右侧栏顶部的目录和文件信息页签可以相互切换，目录列出当前文档的标题，点击标题可跳转。
- [x] T3: 文件信息页签显示当前文件的名称、路径、类型、大小和修改时间，切换文件后内容随之更新。
- [x] T4: 浏览组和阅读组随当前视图切换，操作图标与右侧栏开关位于中间内容区顶部。文档大纲按钮从工具栏移除，右侧栏顶部只显示目录和文件信息页签，实机截图可核对位置。

## Plan

1. 在现有 AppKit 分栏窗口接入右侧栏、显示菜单和工具栏右侧栏开关。
2. 接入当前文档目录和已授权文件的元数据，覆盖切换文件、返回资料库、加载失败和空目录。
3. 使用独立开发实例核对菜单、页签、目录跳转、文件信息切换与窄窗口。

## Execution Log

### 001 — 确认侧栏范围

用户确认截图所示的文档大纲作为目录页签，另有文件信息页签和开关菜单。当前窗口、工具栏和菜单均由 AppKit 管理。右侧栏延用同一个分栏控制器，目录复用原有阅读入口，文件信息在现有文件授权下读取。

### 002 — 原生窗口验证

在 macOS 26.5.1 上启动了隔离签名构建。通过显示菜单关闭后恢复侧栏，工具栏按钮从文件信息切回目录。单击 Markdown 子标题后正文滚至目标标题，单击第二个 PDF 书签后第二页进入可见区，方向键可跳回第一页。快速切换文件后，只显示最终文件的目录和文件信息。没有标题的源码显示空状态。大文件显示磁盘大小，同时正文仍执行 32 MiB 预览限制。符号链接的文件信息显示拒绝原因。关闭侧栏后窗口可缩至原来的 560 点宽，重新打开时 AppKit 为三栏增加窗口宽度。已检查浅色、深色和非活动窗口中的布局。见[目录](../artifacts/nacre-document-inspector/evidence/contents.png)、[文件信息](../artifacts/nacre-document-inspector/evidence/file-info.png)和[PDF 书签](../artifacts/nacre-document-inspector/evidence/pdf-outline.png)。

发布配置和开发配置均构建成功。Swift 语法检查、TypeScript 类型检查、字符串表检查、应用签名和 `git diff --check` 通过。当前开发实例已重启，在恢复的资料库窗口中看到了两个页签和显示菜单入口。构建仍有既有的 Swift 6 文件授权初始化警告。未运行项目测试套件，未实机验证 macOS 14。

### 003 — 确认顶部操作归属

用户确认两组操作随资料库浏览与文档阅读自动切换，显示在中间栏顶部，并增加右侧栏开关。右侧栏继续以目录和文件信息页签切换。

### 004 — 调整工具栏并实机核对

在 AppKit 工具栏末端加入原生的检查器分隔项，让浏览和阅读操作组随中间栏宽度定位。两个视图共用右侧栏开关，与原有显示菜单调用同一路径。检查 1110 点与 820 点窗口，右栏顶部只有页签。窄窗口保持开关可用，其余操作进入系统溢出菜单。实测从 560 点宽的资料库重新打开右栏、保留文件信息页签、切换文件更新信息，并从目录跳至 Markdown 第三节。

### 005 — 移除阅读工具栏的文档大纲按钮

按截图移除中间栏的文档大纲按钮及专用动作。通过右侧栏开关打开「目录」，切换到「文件信息」并关闭、重开右栏后，文件信息仍保持选中。确认可切回显示标题的目录表格。见[实机截图](../artifacts/nacre-document-inspector/evidence/toolbar-without-outline.png)。

## Task Summary

**文档侧栏**（[macOS](../../macOS/)）添加原生右侧分栏以及目录和文件信息页签。浏览和阅读操作组位于中间栏顶部，并提供右侧栏开关。

**本地化和说明**（[资源](../../macOS/Resources/)、[使用说明](../../docs/usage.md)）增加中英文标签、空状态和使用方式。

## Self Assessment

| 维度 | 等级 | 依据与证据 | 限制 |
| --- | --- | --- | --- |
| 简洁性 | A | 复用 AppKit 的分栏、工具栏分隔和溢出菜单，侧栏开关与显示菜单共享动作。 | PDF 书签和网页标题有各自的跳转入口。 |
| 稳定性 | A | 实测窄窗、侧栏往返、返回资料库、切换文件和目录跳转。初版另有超限文件与符号链接证据。 | 当前实机运行于 macOS 26.5.1，未实机运行 macOS 14。 |
| 完整性 | S | 两组操作与右栏页签的位置有实机图，文件切换和页签保持有操作验证。 | 独立代码审阅待完成。 |

## Block

Reason: 当前 Pi 会话没有独立只读子代理入口。已实机确认移除工具栏目录按钮，既有文档侧栏审阅待执行。

Unblock when: 独立只读子代理可以检查当前快照并返回可登记的审阅结果。

## Result

- T3: 选中文件信息后把 01 Toolbar.md 切换到 02 Metadata.md，右栏出现新名称、类型、大小、修改日期和路径，见 [820 点窗口](../artifacts/nacre-document-inspector/evidence/toolbar-narrow.png)。超限文件和符号链接另有初版验证。
- T1: 当前隔离包通过中间栏按钮开关右栏，重开后仍选中文件信息。上轮隔离包已实测系统菜单及 560 点窄窗入口。
- T2: 当前隔离包在右栏顶部切换目录和文件信息，目录表格展示文档标题。上一轮验证目录跳至 Section 3，初版验证 PDF 书签跳转。
- T4: 当前签名构建 A98C3443-24A0-383D-864D-02B25D7637CF 的 [阅读窗口](../artifacts/nacre-document-inspector/evidence/toolbar-without-outline.png)和无障碍树确认工具栏目录按钮已移除，右栏仍有两个页签。上轮截图验证了两组操作的位置及窄窗溢出。构建、类型检查和签名校验通过。未运行测试套件。
- Review gate: Required — 独立核对文档侧栏、文件属性读取边界和工具栏操作。
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R2
- State: Stale
- Reason: 保留文档侧栏与异步文件属性读取的既有审阅要求，当前版本移除了重复目录入口。
- Snapshot: snapshot:tasks/artifacts/nacre-document-inspector/evidence/b3c3cb27be6f71863327cf3ac7e8efc9ab88ca0c8773ac46e3d6d804ce44dde8.json#b3c3cb27be6f71863327cf3ac7e8efc9ab88ca0c8773ac46e3d6d804ce44dde8
- Evidence: 任务记录的四项目标、不同构建的边界说明和当前实机截图。
- Task fingerprint: f3424c0d0d43224b7a2a3fd8ae1fdf74fa60f5e16ce4851ae2fecb0de0fee010
