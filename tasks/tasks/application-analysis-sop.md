# 记录全局应用分析方法 SOP

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-12 15:22) |
| Kind | Task |

## Target
- [x] T1: 在用户级 SOP 中记录前次应用分析的可复用方法，覆盖目标界定、静态与运行取证、证据对照、组件和行为分析、可操作爆炸图、报告及验收，并验证 SOP 可发现且核对同步状态。

## Plan

1. 核对既有应用分析报告和用户级 SOP 的覆盖范围。
2. 写入跨项目可用的应用分析流程，保留代表性案例与证据界限。
3. 核对本机发现、内容和来源，执行现有配置的同步并记录结果。

## Decisions

使用 `application-analysis` 作为用户级流程名。备忘录图库作为示例，方法覆盖 macOS、移动端、Web 及只有截图的情况。按目标问题决定静态和运行取证深度。

## Execution Log

### 001 — 写入与发现

新增用户级文件 `sops/application-analysis.md`。SOP 含八个步骤和六项验收，覆盖截图测量、运行语义、交互、包和资源、REA/Craft Anything 取证、证据链和 Reveal 式交互图。发现脚本和三项路由查询有效，四个公开来源均返回 HTTP 200。本机报告中的备忘录结论与 SOP 示例一致，用户样本内容未复制。

### 002 — 核对同步状态

以现有 Restore CLI 2.0.0 对已配置镜像执行非交互干跑、备份及状态检查。干跑列出新增 SOP。三次写入均报 `SOURCE_CHANGED`，分别发生在读取、同步复核和复制；`status` 仍列出该文件的差异，镜像里未找到同名副本。六秒观察期间 Guard 运行数据发生写入。现有同步来源配置未调整。

## Task Summary

**全局应用分析流程**：[application-analysis.md](/Users/caishilin/.csl-agent-kit/sops/application-analysis.md) 新增从应用样本到可复核分析报告的用户级 SOP。

## Self Assessment

| 维度 | 评级 | 依据与证据 | 限制 |
| --- | --- | --- | --- |
| 简洁性 | S | 单个流程文档复用此前案例和既有工具，未引入运行依赖。 | 无已知影响文档使用的缺口。 |
| 稳定性 | A | 核对前置字段、实际发现、三项路由查询、公开参考和内容边界。 | 同步来源发生并发改动，等效镜像副本尚未落盘。 |
| 完整性 | A | 所需方法、异常处理及验收均在用户级文件中，本机发现可用。 | 镜像同步失败及尚待同步文件已明确记录。 |

## Result

- T1: 新增用户级 application-analysis.md，涵盖八步流程、REA 和 Craft Anything 取证、证据界限、备忘录图库案例、可操作爆炸图、报告及验收。本机可发现，四个公开引用有效。已核对并记录 SOURCE_CHANGED 造成镜像未同步。
- Review gate: Skipped — See Review Assessment for the recorded exemption
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R1
- State: Current
- Reason: 单个独立领域流程文档，不涉及工具实现、授权或应用代码
- Snapshot: /Users/caishilin/.csl-agent-kit/sops/application-analysis.md:sha256:3c3a78ef649876ccca7c78184f0530afb68f6c80387617d702754efcb6389fa7
- Evidence: Execution Log 001–002；发现脚本的 user 作用域与三条路由查询；官方链接与 Restore CLI 结果
- Result clarity: 跨项目全流程 SOP，包含原案例经验和可观察验收条件
- Bounded impact: 用户级新 SOP 仅对匹配的应用分析请求提供流程参考
- Low risk: 本地可编辑文档，样例限公开组件和合成内容
- Sufficient verification: 内容、路由、可发现性、公开链接和同步差异均实际检查
- Task fingerprint: 5374ec05ed508c2b1e18e85c9eb3ba8342632c0e1f01fcabdcb5161d22f5c23e

## Verification

- Passed: 最终 SOP 哈希已确认，本机可发现。备份预览包含该文件，实际写入报 SOURCE_CHANGED，status 仍显示差异，未同步。未运行项目测试。
