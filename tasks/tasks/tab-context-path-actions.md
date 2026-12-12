# 调整标签页右键菜单

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-08 13:54) |
| Kind | Task |

## Target
- [x] T1: 标签页右键菜单移除关闭标签页，增加复制该标签页文件绝对路径和在 Finder 中显示该文件的菜单项，保留并排阅读。

## Scope

仅调整原生标签页右键菜单；保留关闭按钮、关闭快捷键及并排阅读行为。

## Plan

1. 调整菜单和按标签页 ID 路由的文件操作。
2. 完成构建、类型检查与静态调用链核对。

## Decisions

用户确认目标。两个新操作使用右键所选标签页 ID；空白标签页禁用文件操作。Finder 定位复用既有授权流程，复制路径使用系统字符串剪贴板。

## Execution Log

### 001 — 完成实现及静态核验

移除右键菜单中的关闭项，新增两个文件操作；按 ID 解析标签页文件，避免误用当前激活文档。保留现有关闭和并排阅读路径。npm run build、swift build、npm run check 和 git diff --check 均通过；未运行测试或 GUI 实点验证。

## Task Summary

**原生阅读器**（[macOS](../../macOS)）：替换标签页菜单关闭项，新增系统剪贴板字符串写入及绝对路径校验。

**阅读器动作路由**（[src](../../src)）：按所选标签页 ID 分派路径复制和既有 Finder 定位请求。

## Self Assessment

| 维度 | 等级 | 依据与证据 | 限制 |
| --- | --- | --- | --- |
| Simplicity | S | 三个文件内直接连接菜单、已有 ID 路由和系统 API；没有增加依赖。 | 未发现实质复杂度缺口。 |
| Stability | A | Swift 编译、前端构建、类型检查通过；核对空白和不存在的标签页保护及既有授权流程。 | 未实点 GUI，系统剪贴板与 Finder 的运行效果未现场观察。 |
| Completeness | A | 静态核对菜单替换、所选 ID 到文件路径及保留关闭按钮和并排阅读路径。 | 未运行测试或实点 GUI；不声称运行交互已验收。 |

## Result

- T1: 静态核对菜单已替换为复制绝对路径和在 Finder 中显示；按右键标签页 ID 获取文件路径，空白页禁用，Finder 复用原授权；关闭按钮及并排阅读未改。npm run build、swift build、npm run check、git diff --check 通过。未执行测试或 GUI 实点。
- Review gate: Skipped — See Review Assessment for the recorded exemption
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R1
- State: Current
- Reason: 局部可逆菜单和系统文件操作接线
- Snapshot: ReaderChrome.swift:46578352d58019df2647ae2780dc681348d0f10640cfa234b24f74c388d66a25;ReaderBridge.swift:522e44442f1a1117a7159c8281aab68add9f841c30a3ee642bcb71d569b1fb93;main.ts:da68f5a5a24ffa75d0dd933dc773ec9aa8003528926fc91f25606118e5fbe318
- Evidence: 构建、类型检查及完整差异核对
- Result clarity: 用户确认截图右键菜单目标，两个动作对象均为所选标签页文件
- Bounded impact: 仅三文件菜单与两个新动作分支；其他路由不变
- Low risk: 复制字符串和 Finder 定位均可逆，不写文件；既有消息来源校验和文件授权保持
- Sufficient verification: 核对 ID 查找、文件类型保护、原生字符串写入及既有 Finder 授权链；构建类型检查通过
- Task fingerprint: 45b33c4db03ef7b886b1070f97337c5ece9f5a60a16ce1462679e32d9b213b88

## Verification

- Passed: 最终三文件差异与摘要已核对；构建类型检查通过，无格式错误；未执行测试和 GUI 实点。
