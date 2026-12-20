# 设置侧栏显示 Nacre 图标与名称

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-15 01:55) |
| Kind | Task |

## Scope

仅修改设置窗口侧栏顶部，保留分类选择和详情标题。

## Plan

- [x] 在分类列表上方组合应用图标和名称，构建并核对侧栏宽度上下限。

## Execution Log

- 从应用菜单追踪到 NacreSettings.makeSidebar，复用 NSApp 图标。swift build 成功。离屏加载 AppIcon.icns 和侧栏布局，宽 190、230 pt 时标识均为 63 × 20 pt，布局无歧义。

## Task Summary

设置侧栏新增固定标识，列表下移 20 pt，保留原有导航和详情区域。

## Self Assessment

| Dimension | Grade | Basis and evidence | Limitations |
| --- | --- | --- | --- |
| Simplicity | S | 使用原生栈和现有应用图标 | 未发现多余依赖 |
| Stability | A | 构建通过，侧栏两端宽度离屏布局均无歧义 | 未实机操作完整窗口，无法确认主题观感 |
| Completeness | A | 已核对字号、间距、居中约束和静态控件 | 未观察整窗实际渲染 |

## Target
- [x] T1: 红绿灯与 General 之间居中显示 20pt 应用图标和 13pt Medium Nacre，间距 6pt，无交互或装饰，保留详情标题。

## Result

- T1: makeSidebar 在安全区顶部居中排列 20pt 图标和 13pt Medium Nacre，栈间距 6pt，无动作，详情不变。离屏宽 190 和 230pt 均无布局歧义。
- Review gate: Skipped — See Review Assessment for the recorded exemption
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R1
- State: Current
- Reason: 局部静态布局
- Snapshot: NacreSettings.swift sha256 76efdf83d8880b8a3f8acd81f5768fe15744b63639102dc30b5c60037a6544e6
- Evidence: 执行记录中的 swift build 和 AppKit 离屏布局
- Result clarity: 尺寸和位置明确
- Bounded impact: 只影响设置分类列表顶部
- Low risk: 无状态写入，布局可逆
- Sufficient verification: 构建成功，离屏核对最窄和最宽侧栏
- Task fingerprint: 257e9f0ed3b877e2155d699cec40dc7bdb48071707224651c81902682e1cdf10

## Verification

- Passed: 文件哈希一致，图标为 20 × 20 pt，标识随侧栏居中，未观察完整窗口。
