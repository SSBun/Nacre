# 查找 Liquid Glass 预览对应的原生组件

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-11 11:35) |
| Kind | Task |

## Scope

只读查询并在聊天交付组件对照，不改应用和预览。

## Plan

1. 核对项目部署版本与窗口入口。
2. 查阅 Apple 官方 API 和更新记录，并核对本机 SDK。
3. 交付按界面区域和 Glisse 控件分类的原生组件映射。

## Decisions

优先系统 SwiftUI 容器与控件；需要复杂树和桌面行为时使用最小 AppKit 桥接。Liquid Glass 新 API 使用 macOS 26 availability 分支，保留 macOS 14 降级。文档标签栏不能等同应用导航 TabView 或分段选择器。

## Execution Log

### 001 — 资料和项目核对

Package.swift 确认部署 macOS 14，本机 xcrun 确认 SDK 26.2。FolioApp.swift 的 ReaderWindow 已使用 NavigationSplitView、toolbar、inspector、sheet 与 ReaderWebView；WorkspaceSidebar 当前只渲染选中根目录，使用 List sidebar 和 DisclosureGroup；ReaderTabs 是横向 ScrollView 与按钮组合。ReaderBridge 拥有页面状态，UI 通过 send 路由动作。

官方文档及 SDK NSGlassEffectView.h 核对 NSGlassEffectView、NSGlassEffectContainerView 为 macOS 26.0；官方文档确认 glassEffect、glass 按钮、backgroundExtensionEffect、scrollEdgeEffectStyle。AppKit NSScrollEdgeEffectStyle 单独标注 macOS 26.1，不能统一标为 26.0。查阅 Apple AppKit 更新页至 June 2026。未修改应用，未编译运行，未运行测试。

## Task Summary

本任务未修改交付组件文件；结果为聊天中的原生组件对照与来源。

## Self Assessment

| 维度 | 评级 | 依据与证据 | 限制 |
| --- | --- | --- | --- |
| 简洁性 | S | 直接按预览和 Glisse 分类映射已有系统能力 | 无组件实现或依赖安装 |
| 稳定性 | A | 官方 API、更新页、本机头文件和当前源码交叉核对 | 未编译样例或实测原生玻璃外观 |
| 完整性 | A | 涵盖窗口、材质、导航、表单、浮层、内容和辅助功能 | 为相近能力对照，不承诺各组件视觉完全一致 |

## Target
- [x] T1: 为当前 Nacre Liquid Glass 预览及 Glisse 相关组件提供有官方来源的 SwiftUI 与 AppKit 对照，说明版本限制、原生材质方式及需自定义组合的部分

## Result

- T1: 已完成 SwiftUI/AppKit 原生组件映射，官方来源覆盖玻璃 API、侧栏工具栏与辅助功能，本机 SDK 和源码确认版本及当前入口；聊天交付明确系统组件、需组合部分和 macOS 14 降级。
- Review gate: Skipped — See Review Assessment for the recorded exemption
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R0
- State: Current
- Reason: 只读资料查询及聊天分析，无交付文件修改
- Snapshot: no-deliverable-changes; Package.swift macOS14; local SDK26.2; Apple AppKit/SwiftUI documentation retrieved this turn
- Evidence: 官方 API 和更新页、SDK NSGlassEffectView.h、FolioApp.swift/WorkspaceSidebar.swift/ReaderChrome.swift 静态核对
- Task fingerprint: faff832062f5c88c29d3502a23f453fd922d2fee725619c91d25892031afa6df

## Verification

- Passed: 对照预览区域及 Glisse 控件目录核对覆盖范围，版本区分 26.0 与 AppKit scroll edge 26.1；未编译运行或测试
