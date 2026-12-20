# Markdown 章节进度导航条

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-15 10:35) |
| Artifacts | [Artifacts](../artifacts/nacre-chapter-rail/) |
| Kind | Task |

## Target
- [x] T1: Markdown 阅读区右侧呈现分级短线、实时位置高亮、悬停标题与位置、点击跳转，适配长短文和其他阅读状态并保持渲染引擎解耦。

## Topic

- Schema: task-topic/v1
- Reference: self:nacre-roadmap
- Repository: local
- Revision: b59a49dcdefcf1ec2dc86f1f68c1cd87b6342bd1bc0a6d99ae356f2582c18e40
- Applies: 04
- Mode: implementation

## Plan

复用目录 ID 和跳转接口，渲染端按排版计算标题位置，原生阅读区提供可选章节导航。用独立应用和临时文件验证。

## Execution Log

- 增加章节进度能力。实测窗口被遮挡时 WebKit 暂停动画帧，改用 32 毫秒合并更新。移除临时诊断后重新构建。
- 在 10 个标题的长文中滚动、点击和悬停。另查 90 标题、无标题、无需滚动、JSON、编辑器和检查器。悬停实测使用独立副本窗口，完成后恢复指针并退出副本。

## Task Summary

首版提供右侧标记、章节高亮、预览和跳转，保留原阅读位置保存通道。延迟展开和拖动不在本次范围内。见[实测记录](../artifacts/nacre-chapter-rail/evidence/)。

## Self Assessment

| Dimension | Grade | Basis and evidence | Limitations |
| --- | --- | --- | --- |
| Simplicity | A | 原生覆盖层复用现有标题和跳转协议，未引入依赖 | 网页与原生侧需保持标题顺序一致 |
| Stability | A | 严格构建、网页构建和隔离窗口实测过滚动、切换和隐藏 | 未逐一验证自定义样式及动态图片加载后的排版 |
| Completeness | A | 章节点击、悬停标题和百分比、连续进度均有截图 | 精简目录不同时展示所有标题，完整列表仍在检查器 |

## Result

- T1: 独立应用实测滚动高亮、点击 The return、悬停 The headland 50%、无标题进度、短文与编辑及目录隐藏。见 evidence 的 clicked、hover-proof、compare、scan、contents 和 editing。严格 Swift 构建、npm run check 和网页构建通过，未运行测试。
- Review gate: Passed — 独立审查无阻塞发现，11项哈希重算通过
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R2
- State: Current
- Reason: 涉及跨层回调、滚动和可见性
- Snapshot: snapshot:tasks/artifacts/nacre-chapter-rail/evidence/f7d7ac5fc2fa64f8dbf812079c6be25acddf9646b0620b62d757cdb2985e9e69.json#f7d7ac5fc2fa64f8dbf812079c6be25acddf9646b0620b62d757cdb2985e9e69
- Evidence: 构建和交互证据见 T1
- Task fingerprint: fc7ee901758de17e6ddf9aa5ce98ac2db03eb2e152fd7339a9826784bf0e6ff8

## Review Reports

- Schema: task-review-reports/v1

| Round | Report | Snapshot | Outcome | SHA256 |
| --- | --- | --- | --- | --- |
| 01 | [Round 01](../artifacts/nacre-chapter-rail/reviews/round-01.md) | snapshot:tasks/artifacts/nacre-chapter-rail/evidence/f7d7ac5fc2fa64f8dbf812079c6be25acddf9646b0620b62d757cdb2985e9e69.json#f7d7ac5fc2fa64f8dbf812079c6be25acddf9646b0620b62d757cdb2985e9e69 | incomplete | 6469ef1e7916c351a45e383ed59e7ec9c39aa94cceb4d951a5a4694f513ea3fb |
| 02 | [Round 02](../artifacts/nacre-chapter-rail/reviews/round-02.md) | snapshot:tasks/artifacts/nacre-chapter-rail/evidence/f7d7ac5fc2fa64f8dbf812079c6be25acddf9646b0620b62d757cdb2985e9e69.json#f7d7ac5fc2fa64f8dbf812079c6be25acddf9646b0620b62d757cdb2985e9e69 | no blocking findings | 1df3cfdec0992951347cff1bb5831bca1c2fa74352a17a1629ac4d5d8bf32b4f |

## Verification

- Passed: 11项文件哈希、复审报告、严格构建、TypeScript检查及差异检查通过，隔离 GUI 实测见 T1。
