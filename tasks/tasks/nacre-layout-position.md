# 固定布局切换控件位置

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-15 14:14) |
| Kind | Task |

## Scope

资料库工具栏布局切换和切换导致的窗口宽度变化。

## Plan

- [x] 统一使用右端三段控件，实测不同宽度下的位置和选中状态。

## Execution Log

- 移除分栏独立菜单，保留搜索入口。发现最小宽度切回画廊时 AppKit 自动加宽 220 pt，在布局切换时恢复原窗口尺寸。
- swift build 通过。离屏使用 LibraryWindow 和示例文件夹，通过控件动作依次切换 0、1、2、0，1110、760、560 pt 下横坐标分别固定 990.5、640.5、440.5，纵坐标 556，选中值一致。

## Task Summary

三种浏览布局共用工具栏右端按钮，窄窗口不再因切换而变宽。

## Self Assessment

| Dimension | Grade | Basis and evidence | Limitations |
| --- | --- | --- | --- |
| Simplicity | S | 删除重复菜单并复用原生控件 | 无已知多余依赖 |
| Stability | A | 三种窗口宽度实际动作和坐标一致 | 示例预览出现文档集合布局宽度警告，未观察到对工具栏坐标的影响 |
| Completeness | A | 12 次控件动作后选中值和坐标符合预期 | 未检查完整阅读器的工具栏溢出 |

## Target
- [x] T1: 同一窗口宽度切换画廊、列表、分栏时布局按钮保持固定位置并正确反映选择。

## Result

- T1: 原生窗口 560、760、1110 pt 三档，画廊列表分栏往返时按钮右边距均为 9 pt，选择同步。
- Review gate: Skipped — See Review Assessment for the recorded exemption
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R1
- State: Current
- Reason: 局部工具栏排序和窗口尺寸保持
- Snapshot: LibraryWindow.swift sha256 15b6d3b4098908bdcfff2bda30920ba0b5bb4caec00362e4bd68d69abdb55bb3
- Evidence: 执行记录的实际控件动作及坐标
- Result clarity: 切换时相同坐标和正确高亮
- Bounded impact: 只影响布局切换和控件位置
- Low risk: 可逆窗口布局，不修改文档
- Sufficient verification: 原生窗口离屏 12 次动作检查通过
- Task fingerprint: 1a81513571d6e087bea366e97076448c69c7f76d11d876cf82de8be53376dada

## Verification

- Passed: 构建通过，哈希一致，三档窗口宽度不变，文档集合宽度警告未影响工具栏坐标。
