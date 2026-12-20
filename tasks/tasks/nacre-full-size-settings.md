# 用 AppKit 改版 Nacre 设置窗口

| Field | Value |
| --- | --- |
| Status | Blocked (2026-12-13 00:41) |
| Artifacts | [Artifacts](../artifacts/nacre-full-size-settings/) |
| Kind | Task |

## Target
- [x] T1: Nacre 设置窗口采用 AppKit 全尺寸分栏。左侧直接显示分类，右侧显示当前分类名称和分组设置。复核字号和留白，使用系统侧栏尺寸，并以彩色符号区分部分分类。
- [x] T2: 原有偏好均可在对应分类查看和修改，保存与生效行为保持一致。通过设置菜单或快捷键打开并实机截图核对布局。

## Execution Log

### 001 — 实现全尺寸设置窗口

用 AppKit 原生全尺寸窗口和分栏容器实现左侧搜索与分类、右侧分组表单。用 Nacre 的示意样式提供三种外观预览，继续使用原有偏好存储及即时应用回调。并行开发的诊断分类接入同一导航。

### 002 — 集成构建与实机复查

早期构建一度受并行诊断修改影响，随后完整工作区构建通过。当前产物与隔离运行包具有相同的 Mach-O UUID。核对浅色、深色、普通和窄窗口，调整滚动内容与分组卡片约束。实测搜索、无匹配、菜单与快捷键打开、点击切换分类。修改七项原有偏好并读回隔离的应用存储，观察资料库窗口同步外观。保持示例 Markdown 打开时将字号从 21 改为 26，阅读区一级标题的无障碍边界高度从 60 增至 74 点。

### 003 — 按 Apple 指南复核布局

移除设置搜索及其本地化文案。使用 AppKit 原生侧栏行尺寸和单元格，分组标题使用标准系统字号的半粗体，缩减分组上下与两侧留白。外观使用系统紫色，阅读使用系统青色，其他项沿用系统强调色。核对 [Apple 字体指南](https://developer.apple.com/design/human-interface-guidelines/typography)、[布局指南](https://developer.apple.com/design/human-interface-guidelines/layout)和[侧栏指南](https://developer.apple.com/design/human-interface-guidelines/sidebars)。

## Task Summary

**设置窗口**（[macOS](../../macOS/)）使用全高分类侧栏与原生分组控件，提供三种 Nacre 外观预览。

## Self Assessment

| 维度 | 等级 | 依据与证据 | 限制 |
| --- | --- | --- | --- |
| 简洁性 | A | 移除搜索状态与过滤，使用系统侧栏行尺寸、原生单元格和原有偏好接口。 | 外观选项使用本机绘制的小型窗口示意。 |
| 稳定性 | A | 实测菜单、快捷键、点击、方向键、明暗主题、字号保存和 600 点宽窗口。 | 实机覆盖 macOS 26.5.1，未在 macOS 14 运行。 |
| 完整性 | A | 检查英文与简体中文排版，确认分类、选中状态和控件边界。 | 未逐项切换系统侧栏尺寸及增强对比度。 |

## Block

- Reason: 当前 Pi 会话没有可建立新上下文并限制只读工具的独立子代理入口。布局调整与运行验证已完成，独立审阅仍待执行。
- Unblock when: 独立只读子代理可以访问当前快照并返回可登记的审阅结果。

## Result

- T1: 当前包的 AppKit 设置窗口保留全尺寸双栏并移除搜索，使用系统侧栏默认尺寸和标准系统字号。实测点击和方向键切换四类、明暗主题及简体中文 600 点宽窗口中的控件边界。见 [深色外观](../artifacts/nacre-full-size-settings/evidence/layout-appearance-dark.png)、[浅色阅读](../artifacts/nacre-full-size-settings/evidence/layout-reading-light.png)及[中文窄窗口](../artifacts/nacre-full-size-settings/evidence/layout-reading-compact-zh.png)。
- T2: 初版验证七项偏好保存与打开中的正文即时响应。当前包实测菜单打开、关闭后按 ⌘, 重新打开、外观切换及字号 22 的持久化，构建、类型检查、本地化校验和严格签名验证均通过。两份实机包与发布构建的 Mach-O UUID 均为 D93AC519-A7F8-3877-816B-CCC32641761F。未运行测试套件。
- Review gate: Required — 独立检查窗口布局、分类导航、辅助功能及偏好兼容性。
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R2
- State: Stale
- Reason: 当前交付包含完整设置窗口重构及既有偏好事件路径，沿用已有独立审阅要求。
- Snapshot: snapshot:tasks/artifacts/nacre-full-size-settings/evidence/56d1e8ec9adc3412fc5235dc55658163d39a9944519cb15b5a8d0d49e67ae28f.json#56d1e8ec9adc3412fc5235dc55658163d39a9944519cb15b5a8d0d49e67ae28f
- Evidence: T1、T2 的实机操作、构建校验和三张当前截图。
- Task fingerprint: 4e500acdfa6e165985f060c8c5862989823ab46918182acfb475c486bd149488
