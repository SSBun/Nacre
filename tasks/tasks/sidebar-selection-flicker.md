# 修复侧栏切换文件时选中状态闪回

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-11 23:15) |
| Artifacts | [Artifacts](../artifacts/sidebar-selection-flicker/) |
| Kind | Task |

## Scope

仅修复原生文件列表的选择状态与异步打开结果之间的同步。保留已有目录、收藏、菜单、授权和正文加载行为；当前工作区有多项既有未提交修改，不清理、不提交。本任务不运行测试套件。

## Plan

1. 已完成：追踪 List selection 的 getter/setter 到 WebKit 文件打开和 reader_state 回传。
2. 已完成：点击时即时更新选择，以请求标识保护最后一次操作，打开结束后按实际文件同步。
3. 已完成：类型检查、Debug 构建和应用启动，实际连续切换文件，核对选中行、标签与正文。

## Decisions

侧栏选择使用 view-local 状态；documentPath 仍是已打开文档的权威事实。在文件打开请求期间暂不将旧 documentPath 写回高亮。WebKit 的 workspaceFile 动作返回执行完成时实际文档路径，原生等待该结果；空路径清除选择、桥接异常回到当前已打开文档，并显示原有错误。每次请求使用 UUID，过期回调不得更新选中或错误。

## Execution Log

### 001 — 根因与修复

用户报告点新文件时高亮闪回旧文件。当前 WorkspaceSidebar 的 Binding getter 每次只读取 reader.documentPath，setter 只发送 workspaceFile；openNativeFile 在 await readFile 及渲染之后才更新当前文档，因此异步期间 getter 必然仍提供旧选择。修复前未拍摄逐帧重现，根因依据用户场景和当前完整调用链确认。

改为先写 selectedDocument 并标记请求 UUID。ReaderBridge 增加等待 workspaceFile 完成的专用方法；TypeScript 返回实际文档路径。请求完成前屏蔽旧文档状态；完成／失败分支均检查 UUID，空闲时仍跟随外部标签切换和根目录变化。重叠根目录优先保留点击的根，避免同路径换根导致选择跳动。

### 002 — 验证

npm run check、git diff --check、npm run dev 通过；后者完成资源构建、Swift Debug 构建、plist 验证与应用启动。在 macOS 原生窗口用 cua-driver 连续选择 AGENTS.md、PRINCIPLE.md、CHANGELOG.md，三个动作都读回 AXSelected=true；最终截图显示 CHANGELOG.md 行高亮、CHANGELOG.md 标签激活且正文 Changelog 一致。未做逐帧视频验证，未人为制造文件读取失败或运行测试。异常与过期回调分支通过当前代码静态核对。

## Task Summary

**侧栏状态**：[macOS](../../macOS) 增加即时列表选择和请求标识，桥接等待打开完成，保留空闲时跟随当前文档与根目录的行为。

**打开结果**：[src](../../src) workspaceFile 动作在完成后返回实际当前文件路径，不改变原文件打开与授权流程。

## Self Assessment

| 维度 | 评级 | 依据与证据 | 限制 |
| --- | --- | --- | --- |
| 简洁性 | A | 三处局部修改，复用既有打开动作，未新增依赖或延迟掩盖问题 | 增加一个专用异步桥接方法和局部选择状态 |
| 稳定性 | A | 类型与构建通过，连续切换后选中／标签／正文一致；成功和失败均限制为最新请求 | 未录制逐帧视频；失败分支为静态核对 |
| 完整性 | A | 点击即时更新、异步收敛、旧请求防覆盖及外部文档切换接线均存在 | 未人为制造读取失败，未运行测试套件 |

## Target
- [x] T1: 点击侧栏文件后高亮立即停留在新目标，异步打开期间不闪回旧文件；加载结束或失败时按实际打开结果收敛，快速连续选择不会被旧请求覆盖

## Result

- T1: 选择 setter 即时写入本地高亮；异步打开返回实际路径后收敛，成功和异常均仅允许最新 UUID 更新；空闲时同步外部文档切换。类型与 Debug 构建通过，原生窗口连续点击三文件读回选择成功，最终行、标签和正文一致。异常和竞态分支静态核对，未逐帧录像或运行测试。
- Review gate: Skipped — See Review Assessment for the recorded exemption
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R1
- State: Current
- Reason: 局部选择反馈与已有打开动作的结果回传，不改文件访问、持久化或正文加载策略
- Snapshot: snapshot:tasks/artifacts/sidebar-selection-flicker/evidence/bd1c3a533edb15f4e5dd76cd67a01fb5366fc60c0c927239068d71d2dd0394d4.json#bd1c3a533edb15f4e5dd76cd67a01fb5366fc60c0c927239068d71d2dd0394d4
- Evidence: Execution Log 001-002；npm run check、npm run dev、git diff --check；cua-driver 原生连续选择与最终截图
- Result clarity: 点击高亮即时反馈且与打开结果一致，用户症状与原因明确
- Bounded impact: 仅侧栏局部状态、一个等待桥接及现有动作返回值；旧 send 调用继续忽略返回值
- Low risk: 无权限或文件修改，无新增持久化，旧请求错误也有身份保护
- Sufficient verification: 静态逐分支核对与原生连续切换；最终选中和正文一致，失败注入和逐帧视频未执行
- Task fingerprint: fda18cd0408d69dc9fab2a8b18cfa8a3cf73da860bb625b4e21f89c21b90051d

## Verification

- Passed: 固定三文件快照与当前内容一致；构建后的原生窗口核对最终高亮和活动文档，无额外源改动
