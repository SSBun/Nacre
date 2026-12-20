# 分栏文档列表与 Markdown 摘要优化

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-15 02:02) |
| Artifacts | [Artifacts](../artifacts/nacre-reading-list-polish/) |
| Kind | Task |

## Target
- [x] T1: 分栏目录默认自然排序且不分组，保留可选日期分组与最近顺序，去掉行横线，提供轻量悬停和选中效果，优先显示描述或正文摘要。

## Topic

- Schema: task-topic/v1
- Reference: self:nacre-roadmap
- Repository: local
- Revision: b59a49dcdefcf1ec2dc86f1f68c1cd87b6342bd1bc0a6d99ae356f2582c18e40
- Applies: 03
- Mode: implementation

## Plan

分离分栏排序偏好，调整文档行和 Markdown 短摘要，用同名示例文件验证。

## Execution Log

在独立副本中重现六月和十二月的两份文件。验证默认名称顺序、日期分组、切回名称排序、方向键选择和两种摘要来源。

## Task Summary

保留原生栏间分隔线及最近阅读顺序。分栏行去除横线，增加悬停和选中背景。摘要继续使用原有的授权读取上限。

## Self Assessment

| Dimension | Grade | Basis and evidence | Limitations |
| --- | --- | --- | --- |
| Simplicity | A | 复用原查询排序与预览读取 | 对常见元数据使用轻量解析，不支持完整 YAML 语法 |
| Stability | A | 严格构建、两种顺序和选择实测 | 后台操作无法独立确认真实指针悬停表现 |
| Completeness | A | 默认无分组、无行线、描述和正文摘要截图见验证目录 | 未改变阅读器正文中的元数据展示，复杂文档可能回退到目录 |

## Result

- T1: 独立应用实测跨月同名示例文件无横线，默认名称顺序、按日期分组、切回名称、描述和正文摘要、方向键选择。见 evidence/clean.png、grouped.png、byname.png。悬停为静态核对，未运行测试。
- Review gate: Passed — 已复核七项哈希，独立审查无阻塞发现
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R2
- State: Current
- Reason: 持久化偏好、摘要与原生行交互
- Snapshot: snapshot:tasks/artifacts/nacre-reading-list-polish/evidence/86b120919700557f1facdfd049b31ca62fbc8d2e519e83b80552166b0e953288.json#86b120919700557f1facdfd049b31ca62fbc8d2e519e83b80552166b0e953288
- Evidence: 严格构建、隔离应用实测
- Task fingerprint: 5d8e1a4cbd3139e04ff16112a230be856997215e425d00401f5cbadcfd179229

## Review Reports

- Schema: task-review-reports/v1

| Round | Report | Snapshot | Outcome | SHA256 |
| --- | --- | --- | --- | --- |
| 01 | [Round 01](../artifacts/nacre-reading-list-polish/reviews/round-01.md) | snapshot:tasks/artifacts/nacre-reading-list-polish/evidence/86b120919700557f1facdfd049b31ca62fbc8d2e519e83b80552166b0e953288.json#86b120919700557f1facdfd049b31ca62fbc8d2e519e83b80552166b0e953288 | no blocking findings | deed6939ac6e3e6e665f0ac89fbe8c4b0b0ede3717b7cb5be79b709b3e759e21 |

## Verification

- Passed: 七项哈希、审查报告、严格构建、差异检查通过，实测与限制见 T1。
