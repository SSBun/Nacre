# 03.1 原生三栏阅读工作区

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-15 01:49) |
| Artifacts | [Artifacts](../artifacts/nacre-native-columns/) |
| Kind | Task |

## Target
- [x] T1: 原生可拖拽和记忆栏宽的三栏、工具栏对齐、目录与文档分工、紧凑行、窄窗优先阅读与列表，保留原浏览和阅读编辑。

## Topic

- Schema: task-topic/v1
- Reference: self:nacre-roadmap
- Repository: local
- Revision: b59a49dcdefcf1ec2dc86f1f68c1cd87b6342bd1bc0a6d99ae356f2582c18e40
- Applies: 03
- Mode: implementation

## Plan

- 使用原生分栏和跟随分隔线的工具栏。复用同一个文档列表与阅读会话。
- 对照三个 JSON 文件的场景，验证宽度、缩窗、搜索和模式切换。

## Execution Log

- 将中栏迁入原生内容列表项，增加目录过滤、可选完整树和扫描大小。独立副本发现窄窗互换时窗口被撑宽，改为在正文容器内复用列表。为分栏单独提供搜索框，避免搜索按钮无法展开。
- 拖动后重启并复测 1210、645、560 点窗口。中栏在恢复后回到 323.5 点。按回车和下键从搜索结果切换到 contract_cases.json。

## Task Summary

原生三栏、紧凑行、工具栏和宽度偏好已接入。实测截图见 [验证目录](../artifacts/nacre-native-columns/evidence/)。保留原阅读与编辑链路。

## Self Assessment

| Dimension | Grade | Basis and evidence | Limitations |
| --- | --- | --- | --- |
| Simplicity | A | 复用同一列表及系统分栏，无新依赖 | 极窄窗口需切换列表父容器，维护时需同时检查两种布局 |
| Stability | A | 严格构建、重启、拖动、三档窗口和换文实测通过 | 未覆盖所有 macOS 版本，工具栏溢出行为可能不同 |
| Completeness | A | 三栏、目录过滤、摘要、键盘和视图切换均有实测或代码证据 | 未实际保存 Markdown 或打开 PDF，相关回归判断限于原链路检查 |

## Result

- T1: 隔离副本中 1210 点原生三栏拖动并恢复至 323.5 点，645 点双栏、560 点单栏返回换文不改变窗口大小，JSON 格式及大小、⌘P 搜索及 ⌘1/2/3 切换实测，见 tasks/artifacts/nacre-native-columns/evidence。严格构建、本地化及差异检查通过，未运行测试。
- Review gate: Passed — 复审核对十一项文件及差异无阻塞发现
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R2
- State: Current
- Reason: 原生分栏、焦点及扫描数据跨层变化
- Snapshot: snapshot:tasks/artifacts/nacre-native-columns/evidence/4ea56b24aab3325548a35d5bd1f7888bcf3c517185eff911ae78c8b9e0eba4ef.json#4ea56b24aab3325548a35d5bd1f7888bcf3c517185eff911ae78c8b9e0eba4ef
- Evidence: 构建及隔离 GUI 验证见 T1
- Task fingerprint: d02af4d8903a583f92ba960c2adb25b87ca0e9d01cc4a50a4e75bf5a04ff854c

## Review Reports

- Schema: task-review-reports/v1

| Round | Report | Snapshot | Outcome | SHA256 |
| --- | --- | --- | --- | --- |
| 01 | [Round 01](../artifacts/nacre-native-columns/reviews/round-01.md) | snapshot:tasks/artifacts/nacre-native-columns/evidence/4ea56b24aab3325548a35d5bd1f7888bcf3c517185eff911ae78c8b9e0eba4ef.json#4ea56b24aab3325548a35d5bd1f7888bcf3c517185eff911ae78c8b9e0eba4ef | incomplete | d3a6834ef3d8b129bd04059078d1330b31cef1f1acd8902d9b49694ffb2c11e0 |
| 02 | [Round 02](../artifacts/nacre-native-columns/reviews/round-02.md) | snapshot:tasks/artifacts/nacre-native-columns/evidence/4ea56b24aab3325548a35d5bd1f7888bcf3c517185eff911ae78c8b9e0eba4ef.json#4ea56b24aab3325548a35d5bd1f7888bcf3c517185eff911ae78c8b9e0eba4ef | no blocking findings | 00010dd3e84329b33438690c7119943df991fc3f16b856ded0e601c9e0c3c481 |

## Verification

- Passed: 复审后十一项哈希、主题和证据一致，严格构建及差异检查通过。GUI 观察及限制见 T1。
