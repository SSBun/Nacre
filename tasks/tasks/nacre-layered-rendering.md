# Nacre 分层架构、目录重组与渲染协议重构

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-14 23:54) |
| Artifacts | [Artifacts](../artifacts/nacre-layered-rendering/) |
| Kind | Task |

## Target
- [x] T1: 作为 Nacre 功能演进首项实施，按职责分层并重组代码目录，以面向协议的设计解耦内容渲染引擎，保持现有功能。

## Plan

1. 先提取领域模型、资料库索引与阅读历史，按层迁移现有源码。
2. 将引擎选择放入应用入口，拆分渲染协议、宿主、PDF 和网页适配器。
3. 验证分层编译、替代实现与现有构建，复核异步失效、书签、编辑和旧数据迁移路径。

## Execution Log

### 001 — 建立边界

保留已有暂存区与 SwiftPM 单一可执行目标。将文件类型判断移入领域模型，提取索引快照和历史游标。首轮构建发现授权初始化器捕获自身的兼容性警告，改用相同路径的局部常量。

### 002 — 替换渲染依赖

应用入口注入渲染器选择和旧版数据读取。引擎以关联类型提供视图，按协议提供搜索、目录、书签、偏好和分页。Swift Debug 构建成功。当前已有 Nacre 进程，避免运行会退出该进程的启动脚本。

### 003 — 可替换性与构建

临时编译副本只改应用装配，以仅实现基础协议的 NSTextView 渲染器接管所有正文，排除 PDFRenderer，保留 WebRenderer 用于迁移。窗口和阅读源码未变，类型检查通过。独立目录完整 Debug 构建与本地 Debug 构建均成功。未运行应用或测试。

## Task Summary

**[领域与应用](../../macOS/)** 提取文档、资料库与阅读值类型、索引、历史、渲染请求及可选能力。

**[呈现层](../../macOS/Presentation/)** 窗口使用渲染宿主及能力信息，宿主管理视图、请求序号与回调。

**[基础设施](../../macOS/Infrastructure/)** 分离 PDFKit 和 WebKit，迁移文件读写、存储及诊断实现，保留文件授权数据来源。

**[装配](../../macOS/App/)** 入口选择引擎并独立传入迁移读取方法。

**[架构文档](../../docs/)** 记录边界、加载流程与替换方式。

## Self Assessment

| Dimension | Grade | Basis and evidence | Limitations |
| --- | --- | --- | --- |
| Simplicity | A | 保留单目标，用闭包装配与能力协议 | 窗口仍协调多种交互 |
| Stability | B | 独立完整构建、九个迁移文件字节比对、请求序号与授权路径核查 | 未做运行时交互验证 |
| Completeness | A | 两个真实适配器及临时替代编译，领域与应用单独类型检查 | 单目标不强制依赖方向 |

## Topic

- Schema: task-topic/v1
- Reference: self:nacre-roadmap
- Repository: local
- Revision: b59a49dcdefcf1ec2dc86f1f68c1cd87b6342bd1bc0a6d99ae356f2582c18e40
- Applies: 跨功能设计与技术基础：职责分层与渲染抽象
- Mode: implementation

## Result

- T1: 当前 macOS 源码在 Swift 6.2.3 下通过独立目录及本地 swift build，内层独立类型检查、临时单协议渲染器替换类型检查、npm run check、swiftc -parse 和空白检查通过。静态核对加载、查找、位置、编辑和授权，九个移动文件与暂存内容一致。未启动应用或运行测试。
- Review gate: Skipped — [no-subagent] 本会话没有 csl_review_spawn 或等效隔离只读审查工具，通用分析工具不能执行独立审查。
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R2
- State: Current
- Reason: 跨层迁移影响渲染器生命周期、异步回调与窗口交互
- Snapshot: snapshot:tasks/artifacts/nacre-layered-rendering/evidence/6b91d6c89609a80f404eff2e466a091517a5cda91a42156bcd4176872595ff4e.json#6b91d6c89609a80f404eff2e466a091517a5cda91a42156bcd4176872595ff4e
- Evidence: T1 构建和替换验证、静态调用链及迁移比对，界面未实测
- Task fingerprint: 1c6f20f31ad0273906d92d766917c718f3839cf4e095d220378a5b82fa1a2cd2

## Verification

- Passed: 快照检查、主题版本核验、最终 swift build 与 git diff --check 均通过。替换编译未修改窗口或阅读宿主。未启动新构建或执行测试。
