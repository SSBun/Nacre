# 设置窗口多语言与品牌导航

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-15 17:08) |
| Artifacts | [Artifacts](../artifacts/nacre-settings-language/) |
| Kind | Task |

## Target
- [x] T1: 设置可选系统、英文和简体中文，左栏显示 Nacre 图标、用途与分类图标，给出后续标签页规划。

## Plan

复用应用图标、分类表和本地化资源。通用页写入应用域语言，分类使用彩色图标。后续规划单独记录。

## Execution Log

首次截图发现通用页为空和说明过窄，显式挂载首页并约束说明宽度。隔离应用切换中英文，重启检查窗口与菜单语言选择值。切回系统后确认应用域覆盖键不存在。

## Task Summary

见[双语界面](../artifacts/nacre-settings-language/evidence/)和[分类规划](../../docs/settings-plan.md)。

## Self Assessment

| Dimension | Grade | Basis and evidence | Limitations |
| --- | --- | --- | --- |
| Simplicity | A | 复用系统语言机制和原生分类控件 | 下次启动生效 |
| Stability | A | 双向切换及恢复系统偏好均实测 | 未覆盖其他系统版本 |
| Completeness | A | 中英文各243键，截图和规划已核对 | 未逐条检查每个界面 |

## Result

- T1: 通用页支持三种选择，左栏品牌和四类图标生效，已记录两阶段新增页规划。
- Review gate: Skipped — See Review Assessment for the recorded exemption
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R1
- State: Current
- Reason: 现有本地化资源与系统应用域偏好直接连接，改动集中在设置窗口
- Snapshot: snapshot:tasks/artifacts/nacre-settings-language/evidence/4400d75b61a5e8a6e1959b74412917749e678ce61d7ad38db50243637678b019.json#4400d75b61a5e8a6e1959b74412917749e678ce61d7ad38db50243637678b019
- Evidence: 中英文和系统默认实测，检查 App Language 及主窗口标题，英文中文各243键。
- Result clarity: 截图清楚标明品牌位置及语言选择
- Bounded impact: 单个设置窗口、语言资源、说明文档，仅读写本应用语言覆盖项
- Low risk: 可恢复跟随系统，不改全局语言、资料库或文档，不自动退出
- Sufficient verification: 隔离应用实际切换系统至中文至英文再清除覆盖，键盘切换外观页成功
- Task fingerprint: ce875659d7cf4c5aa34b14b1a592ba91094c204a65f26c3fcd078eb4abfc180b

## Verification

- Passed: 严格构建、资源校验和差异检查通过，复核两种语言截图与分类规划。
