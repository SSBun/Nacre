# 设置窗口改用原生副标题

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-15 02:03) |
| Kind | Task |

## Scope

仅修改设置窗口副标题和侧栏布局。

## Plan

- [x] 恢复列表顶部约束，设置原生副标题，核对分类标题更新及构建。

## Execution Log

- 删除顶部栈，恢复安全区下方 8 pt 的列表约束。showCategory 继续按分类设置主标题。swift build 成功，离屏 NSWindow 切换四个主标题时副标题保持不变。

## Task Summary

应用身份移至原生窗口副标题，分类和详情逻辑保持不变。

## Self Assessment

| Dimension | Grade | Basis and evidence | Limitations |
| --- | --- | --- | --- |
| Simplicity | S | 原生属性取代自定义栈 | 无已知冗余 |
| Stability | A | 构建及离屏标题切换通过 | 未操作完整窗口 |
| Completeness | A | 核对原布局约束和四个标题值 | 未检查实际整窗视觉效果 |

## Target
- [x] T1: 移除侧栏标识并恢复原布局，窗口主标题随分类变化，原生副标题固定为 Nacre Settings。

## Result

- T1: 侧栏恢复安全区下方 8pt，移除标识，分类仍更新主标题，离屏 NSWindow 四次切换均保留 Nacre Settings。
- Review gate: Skipped — See Review Assessment for the recorded exemption
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R1
- State: Current
- Reason: 原生标题属性替换静态标识
- Snapshot: NacreSettings.swift sha256 36615d25f3a4e3d5db3a6a630e834db5617abb3d10e014e414e531ef83d45852
- Evidence: 执行记录的构建和离屏结果
- Result clarity: 按方案 D 固定副标题
- Bounded impact: 只涉及设置窗口布局
- Low risk: 无数据变更，可逆
- Sufficient verification: 构建通过，核对分类回调与离屏标题
- Task fingerprint: 24937b1150e73bb65da9030237cc208a9531429060b6ccd7f937b256059fb6a3

## Verification

- Passed: 哈希一致，列表约束恢复，离屏副标题固定，未检查整窗渲染。
