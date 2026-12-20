# 支持拖动调整 Nacre 侧栏宽度

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-12 22:30) |
| Kind | Task |

## Target
- [x] T1: 在 Nacre 主窗口向左或向右拖动侧栏与内容区之间的分隔处，可以缩窄或加宽侧栏，内容区随之调整。

## Plan

1. 用隔离的 Nacre 窗口确认鼠标可拖动的位置和现有宽度限制。
2. 在原生分栏内修正拖动交互，构建后验证双向调整和侧栏开关。

## Execution Log

### 001 — 复现侧栏边缘拖动无效

复用了与当前 SwiftPM Debug 构建 UUID 一致的应用包，通过独立应用标识启动。在 macOS 26.5.1 的 1110 点宽窗口，从左侧栏可见边缘向右拖动后，侧栏仍为 193 点，内容区位置不变。原生分栏记录的两栏边界相接，未留可见分隔线。

### 002 — 区分拖动区域与宽度保持优先级

仅扩大 AppKit 分隔线命中区域后，重试拖动仍为 193 点。降低侧栏的宽度保持优先级至 251 后，相同方向的拖动将侧栏从 195 点增至 296.5 点。AppKit SDK 将不能调整窗口尺寸的分隔线拖动优先级定义为 490，并说明分栏的保持优先级应低于该值。

### 003 — 仅调整优先级并验证

移除分隔线命中区域的试验改动，最终仅将侧栏保持优先级设在内容区默认值之上、拖动优先级之下。macOS 26.5.1 隔离窗口内，向左拖动使侧栏从 296.5 点减到 212 点，向右增至 340.5 点。内容区宽度相应变化。用工具栏按钮隐藏并重新显示，恢复至 340.5 点。窗口缩至 900 点时侧栏保持宽度，达到 560 点时 AppKit 将侧栏调整为 206 点，内容区为 354 点。

## Task Summary

**macOS 主窗口**（[macOS](../../macOS/)）调整侧栏的 AppKit 保持优先级，使分隔线可以双向拖动，并保留窗口宽度充足时侧栏优先保持宽度的行为。

## Self Assessment

| 维度 | 等级 | 依据与证据 | 限制 |
| --- | --- | --- | --- |
| 简洁性 | S | 只调整现有原生分栏的一处优先级，沿用 AppKit 拖动、宽度限制和保存机制。 | 未发现影响本次改动的限制。 |
| 稳定性 | A | 对比原构建与最终构建，验证工具栏开关、常规窗口缩放和最窄窗口两栏布局。 | 运行验证使用 macOS 26.5.1。macOS 14 兼容性由现有 API 与部署目标核对。 |
| 完整性 | S | 在最终构建真实窗口从分隔处向两个方向拖动，侧栏与内容区均随之调整。 | 未运行项目测试套件。 |

## Result

- T1: macOS 26.5.1 的 1110 点宽隔离窗口中，从侧栏与内容区交界向左拖动使侧栏从 296.5 点缩至 212 点，向右拖动至 340.5 点。AppKit 保存的分栏位置与三次截图一致，内容区同步调整，主窗口尺寸保持 1110×722。
- Review gate: Skipped — See Review Assessment for the recorded exemption
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R1
- State: Current
- Reason: 仅调整既有 AppKit 分栏的保持优先级。
- Snapshot: f017ff2+macOS/LibraryWindow.swift:sha256:8565548cab471a35008f8150a43b055b33e4b88b4e9b83c1067d31d2893f8e19
- Evidence: 执行记录 003。实际运行二进制与 SwiftPM 构建 UUID 均为 ABBA77F0-13AE-3452-AD45-E77ECE6EB9CF。
- Result clarity: 在主窗口通过分隔处双向调整侧栏宽度，内容区同步重排。
- Bounded impact: 单一分栏优先级属性，复用现有宽度边界、开关与分栏保存。
- Low risk: 界面尺寸调整可立即反向拖回，无业务状态和存储结构改动。
- Sufficient verification: 隔离包有前后对照、左右拖动、工具栏收起恢复和 900／560 点窗口验证。
- Task fingerprint: 59642f7afbaa20f2693b0ad843232365f4b1a40cb494eb49eb12141c8e5473f4

## Verification

- Passed: 最终 SwiftPM Debug 构建及应用包签名通过，产物 UUID 核对一致，git diff --check 和 swiftc -parse 通过。未运行项目测试套件。
