# Nacre 第二阶段应用层职责拆分

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-15 00:29) |
| Artifacts | [Artifacts](../artifacts/nacre-application-coordination/) |
| Kind | Task |

## Target
- [x] T1: 延续分层重构，从 LibraryWindow 提取阅读会话、标签页、Markdown 草稿和工作区协调职责，保留现有交互和数据行为并验证构建。

## Plan

1. 提取文件快照和应用层服务协议，分离阅读会话、标签与草稿。
2. 接入工作区协调器与窗口，核查导航、授权、草稿确认和迁移。
3. 独立编译内部两层，核对原有读写实现与全量构建。

## Execution Log

### 001 — 核对原始职责

保存本轮前的 macOS 工作区副本用于对照。确认阅读位置按标签保存，草稿按路径共享，最后一个标签关闭时才询问未保存修改。

### 002 — 分层接入

工作区协调阅读和编辑，窗口提供原生控件与确认框。读取与重新加载在异步恢复时核对请求序号。保存后重新比较实时编辑文本和文件快照。服务通过协议传入。

### 003 — 核对与限制

Swift 6 严格编译内部模块及独立目录 Debug 构建成功。原有文件授权与写入主体、诊断实现、编辑器和存储逻辑经本轮副本比对。已有进程未重启，未执行测试和运行时交互。

## Task Summary

**[应用层](../../macOS/Application/)** 增加阅读会话、标签控制器、草稿控制器、工作区协调器与服务协议。

**[领域层](../../macOS/Domain/)** 接收 Markdown 文件快照。

**[基础设施](../../macOS/Infrastructure/)** 为文件、存储和日志适配应用层协议。

**[呈现层](../../macOS/Presentation/)** 窗口转交状态与流程，编辑器提供实时文本接口。

**[文档](../../docs/)** 更新架构说明和状态归属。

## Self Assessment

| Dimension | Grade | Basis and evidence | Limitations |
| --- | --- | --- | --- |
| Simplicity | A | 移除窗口重复的标签、会话与草稿状态 | 资料库界面仍由窗口组织 |
| Stability | B | 比对既有授权读写与存储实现，检查异步失效路径 | 未实测交互 |
| Completeness | A | 四个组件已接入，独立模块和应用构建通过 | 未运行测试 |

## Topic

- Schema: task-topic/v1
- Reference: self:nacre-roadmap
- Repository: local
- Revision: b59a49dcdefcf1ec2dc86f1f68c1cd87b6342bd1bc0a6d99ae356f2582c18e40
- Applies: 跨功能设计与技术基础：应用层职责拆分
- Mode: implementation

## Result

- T1: 本轮 macOS 工作区已连接四个应用层组件，Swift 6 -warnings-as-errors 独立生成 NacreCore.swiftmodule，独立目录和本地 Swift Debug 构建成功。静态复核位置、切换、权限、保存和关闭路径，读写主体与本轮前副本一致。未重启应用或运行测试。
- Review gate: Skipped — [no-subagent] 本会话未提供 csl_review_spawn 或等效独立只读审查工具，通用分析工具不支持该审查。
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R2
- State: Current
- Reason: 跨层重构涉及并发和未保存修改保护
- Snapshot: snapshot:tasks/artifacts/nacre-application-coordination/evidence/c44879878321faa51b49c6fe540b4002cacde53897f1ee64425b8ce2796e4c56.json#c44879878321faa51b49c6fe540b4002cacde53897f1ee64425b8ce2796e4c56
- Evidence: T1 记录构建和静态路径核对，未实测窗口
- Task fingerprint: 1de6e9d687d674fd1df80e4a5c89fab53388c9d9b3827f92d793bf1933f42163

## Verification

- Passed: 源码快照与 Topic 版本有效，独立内层编译、完整构建、源码比对、文档链接和空白检查通过；未实测界面。
