# 侧栏分区与固定导航

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-15 17:10) |
| Artifacts | [Artifacts](../artifacts/nacre-organize-navigation/) |
| Kind | Task |
| Parent | nacre-organize |

## Scope

导航、折叠、固定、稍后阅读及根目录排序。磁盘操作和标签由后续阶段负责。

## Plan

- [x] 扩展组织状态，复用侧栏选择、权限和菜单，离屏核对。

## Execution Log

- 使用可选 Codable 字段兼容旧资料库，排序复用根路径存储，加载子目录后继续定位。swift build 通过。隔离目录离屏展开 docs/sub，选中 note.md，重新加载状态保留固定项和 library 折叠值。

- 首轮报告因清单变化失效。核实其菜单状态问题并在保存组织状态后刷新工具栏，保留并行翻译。

## Task Summary

增加分区、稍后阅读、固定、右键菜单、颜色、排序、拖放及自动定位。

## Self Assessment

| Dimension | Grade | Basis and evidence | Limitations |
| --- | --- | --- | --- |
| Simplicity | A | 复用现有状态和菜单 | 树的异步展开需要待定位路径 |
| Stability | A | 构建和离屏恢复成功 | 未手动操作 Finder 拖动 |
| Completeness | A | 核对菜单、排序路径、定位和持久化 | 未肉眼核对图标配色 |

## Target
- [x] T1: 分区折叠持久化，右键管理与固定，根目录排序，自动定位文件。

## Result

- T1: 构建通过，临时目录离屏定位到二级 note.md，重载保留固定项和分区折叠，组织状态写回刷新工具栏。
- Review gate: Passed — 复核 TR-1 保存后重建菜单，独立检查无阻塞。
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R2
- State: Current
- Reason: 跨组件状态及交互变更
- Snapshot: snapshot:tasks/artifacts/nacre-organize-navigation/evidence/b8c355f43ef164e1b283a545044f989410df70eb55dd933879113cc7dd8b5a60.json#b8c355f43ef164e1b283a545044f989410df70eb55dd933879113cc7dd8b5a60
- Evidence: 构建通过，临时目录离屏定位到二级 note.md，重载保留固定项和分区折叠，组织状态写回刷新工具栏。
- Task fingerprint: 98ae05dbc496fcd40fe5e0bddac1f0bc14a3d9a4bb0ee5efa340bb4650af1325
## Review Reports

- Schema: task-review-reports/v1

| Round | Report | Snapshot | Outcome | SHA256 |
| --- | --- | --- | --- | --- |
| 01 | [Round 01](../artifacts/nacre-organize-navigation/reviews/round-01.md) | snapshot:tasks/artifacts/nacre-organize-navigation/evidence/d964f40557da9f030b9b7a49ba7937d1d79010a8fc24f722a70ed7ec501a0bcc.json#d964f40557da9f030b9b7a49ba7937d1d79010a8fc24f722a70ed7ec501a0bcc | incomplete | ef18b99ec74182d3adf4aadde40d71d228688097e6cd69d9f9dfa95cb1e48946 |
| 02 | [Round 02](../artifacts/nacre-organize-navigation/reviews/round-02.md) | snapshot:tasks/artifacts/nacre-organize-navigation/evidence/b8c355f43ef164e1b283a545044f989410df70eb55dd933879113cc7dd8b5a60.json#b8c355f43ef164e1b283a545044f989410df70eb55dd933879113cc7dd8b5a60 | no blocking findings | aee7b05bf87f8b30f26497d63db4ffba27b6224fa00db8c2fc111f109b8aa081 |

## Verification

- Passed: 构建、离屏自动定位与恢复通过，未实测拖动。
