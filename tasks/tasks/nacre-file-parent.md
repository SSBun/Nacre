# 从单文件浏览所在目录

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-15 13:49) |
| Artifacts | [Artifacts](../artifacts/nacre-file-parent/) |
| Kind | Task |

## Scope

资料库外的单文件显示临时父目录，仅列同级文件，保留已有资料库树及授权流程。

## Plan

- [x] 追踪单文件打开、分类选择与权限，复用原生侧栏和目录枚举，验证打开回调。

## Execution Log

- receive 仅把文件加入标签页。presentDocument 更新侧栏时派生父目录，展开经 allowPath 授权后调用 sidebarEntries。未新增资料库根目录。
- swift build 与两份 plutil 检查通过。离屏使用实际侧栏和两个示例条目，列模式下展开 sample，first.md 选中，点击 second.md 触发 file 回调。

## Task Summary

新增中英文所在文件夹分组。既有目录树保持原有策略，不推断 Git 根目录。

## Self Assessment

| Dimension | Grade | Basis and evidence | Limitations |
| --- | --- | --- | --- |
| Simplicity | A | 复用 NSOutlineView 和现有授权 | 临时节点需独立处理展开 |
| Stability | A | 构建和离屏选择通过，检查取消和代次保护 | 未实际操作授权弹窗 |
| Completeness | A | 核对父目录、同级文件和打开回调 | 未在完整应用中观察文档渲染 |

## Target
- [x] T1: 打开单文件后可从侧栏访问父目录并打开同级文件，保留当前文档和已有目录访问边界。

## Result

- T1: swift build、plutil 通过。离屏示例显示父目录，first.md 保持选中，second.md 触发 file 回调。静态追踪 allowPath 和打开路由，未操作实际授权弹窗。
- Review gate: Passed — 第三轮完整核对四文件，无阻塞项，快照一致。
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R2
- State: Current
- Reason: 异步权限及文件导航
- Snapshot: snapshot:tasks/artifacts/nacre-file-parent/evidence/ff59eb8b79a0e1362632eaffa410a2a233dd5d965994864812ff371225ba0b24.json#ff59eb8b79a0e1362632eaffa410a2a233dd5d965994864812ff371225ba0b24
- Evidence: 构建、离屏回调与权限路由核对
- Task fingerprint: 47871d144c49253c9beeed5b9a481f2d1134d6295256f61a3765172c13be9aa0

## Review Reports

- Schema: task-review-reports/v1

| Round | Report | Snapshot | Outcome | SHA256 |
| --- | --- | --- | --- | --- |
| 01 | [Round 01](../artifacts/nacre-file-parent/reviews/round-01.md) | snapshot:tasks/artifacts/nacre-file-parent/evidence/ff59eb8b79a0e1362632eaffa410a2a233dd5d965994864812ff371225ba0b24.json#ff59eb8b79a0e1362632eaffa410a2a233dd5d965994864812ff371225ba0b24 | incomplete | e6204005f28ea641a20e848975f991b75453565b7260a7632bcfbb3272936634 |
| 02 | [Round 02](../artifacts/nacre-file-parent/reviews/round-02.md) | snapshot:tasks/artifacts/nacre-file-parent/evidence/ff59eb8b79a0e1362632eaffa410a2a233dd5d965994864812ff371225ba0b24.json#ff59eb8b79a0e1362632eaffa410a2a233dd5d965994864812ff371225ba0b24 | incomplete | 7b8233811725135e8f539b614292786f89eaff33430a7183356a1e0b7811dcea |
| 03 | [Round 03](../artifacts/nacre-file-parent/reviews/round-03.md) | snapshot:tasks/artifacts/nacre-file-parent/evidence/ff59eb8b79a0e1362632eaffa410a2a233dd5d965994864812ff371225ba0b24.json#ff59eb8b79a0e1362632eaffa410a2a233dd5d965994864812ff371225ba0b24 | no blocking findings | 09ce1aa77f8c63561ea371455451ff9b1e2097d2b486d9584bff4dfb5ce77fa9 |

## Verification

- Passed: 最终构建及翻译检查通过，离屏取消后重试可展开，选中同级文件触发打开。未实测完整弹窗。
