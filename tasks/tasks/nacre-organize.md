# 侧栏文件组织与管理前三阶段

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-15 17:35) |
| Kind | Queue |

## Scope

前三阶段，真实数据只由用户操作。验证使用隔离目录。

## Plan

1. nacre-organize-navigation 建立分区、定位和固定入口。
2. nacre-organize-tags 复用导航，在资料库与检查器接入标签。
3. nacre-organize-files 复用两阶段元数据和菜单，接入磁盘操作与更新通知。

## Target
- [x] T1: 侧栏导航、标签和磁盘操作协同，文件变化后正确刷新，保护未保存内容。

## Execution Log

- 按顺序完成三个子任务。最终使用隔离的原生 LibraryWindow，从右键菜单给样例加标签并固定；在外部改名，两秒后标签路径和固定名称同步更新，侧栏固定区和文件树均显示新名称。最终构建、翻译及说明文档检查通过。

## Task Summary

父任务只做集成核对，没有额外产品文件改动。三个子任务的独立审查和验证记录见下方链接。

## Self Assessment

| Dimension | Grade | Basis and evidence | Limitations |
| --- | --- | --- | --- |
| Simplicity | S | 使用同一原生窗口串联三个阶段，无额外产品实现 | 无已知重复接线 |
| Stability | A | 实际外部改名与通知触发关联更新，最终构建通过 | 未实测跨卷和网络目录 |
| Completeness | A | 菜单、固定、标签、操作和文件树更新联动成功 | 拖放与草稿冲突弹窗未手动操作 |

## Children

1. [侧栏分区与固定导航](nacre-organize-navigation.md)
2. [本地标签管理与筛选](nacre-organize-tags.md)
3. [文件写操作与实时刷新](nacre-organize-files.md)

## Result

- T1: 原生窗口菜单加标签并固定，外部改名后两个入口及标签路径同步更新。各阶段构建和独立复核通过，未手动拖放或操作草稿提示。
- Review gate: Skipped — See Review Assessment for the recorded exemption
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R0
- State: Current
- Reason: 父任务仅核对集成，不另行修改产品。
- Snapshot: 三个已完成子任务集成，第三阶段快照 5e47e433c3d8075ce138453ea8bd5f0f8e4869b9c913bd0884572f2e042b36a4；父任务无产品文件。
- Evidence: 执行记录中原生菜单与外部改名联动观察
- Task fingerprint: d29a9daa74024087bc4570f21045a6511d52d95ea65b31e719a90e81baf254a0

## Verification

- Passed: next 返回 null，构建和翻译检查通过，最终快照已核验，离屏两个入口都显示新名。
