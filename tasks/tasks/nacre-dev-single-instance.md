# 启动开发版前退出旧 Nacre 实例

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-13 00:54) |
| Artifacts | [Artifacts](../artifacts/nacre-dev-single-instance/) |
| Kind | Task |

## Target
- [x] T1: 运行 npm run dev 时，退出所有具有相同应用标识的旧 Nacre 实例，等它们退出后再启动新构建。
- [x] T2: 运行 npm run dev 时，正常退出当前 macOS 用户会话中所有运行中的 Nacre 应用实例，包括不同安装路径、旧应用标识和独立验证标识的副本。全部退出后只启动一个新的开发版。任一实例要求取消退出或无法退出时，保留其未保存内容并停止启动。

## Plan

1. 在开发入口识别当前与旧应用标识，以及保留 Nacre 应用包结构的独立副本。将多个同时进行的开发启动互斥执行。
2. 用当前开发版和隔离样本验证正常退出、拒绝退出、并发启动保护以及纯构建路径。用进程和应用包证据验收。

## Execution Log

### 001 — 修正开发启动范围

启动脚本原来只匹配本仓库调试应用包的可执行路径。改为读取应用标识，通过 AppKit 请求所有匹配实例正常退出，等待退出后再覆盖调试包并启动。等待超过 10 秒时脚本退出并报错。

### 002 — 隔离应用实测

在临时项目以独立应用标识启动两个不同路径的 Nacre 副本。运行 `npm run dev` 后两个旧 PID 均消失，新调试包以单个新 PID 启动。再执行一次命令仍只有一个实例。同名且应用标识不同的副本保持运行。以拒绝退出的最小 AppKit 应用验证了超时会阻止打包和启动。该应用在 `npm run build:mac` 期间保持运行。

### 003 — 扩展到整个 Nacre 应用家族

新版应用标识为 `com.ssbun.nacre`，旧版使用 `com.linguamark.reader`。现在查询当前用户会话中的运行应用，按 Nacre 应用标识及验证标识、应用包中的正文资源或 SwiftPM 可执行路径识别。不同标识又缺少相应 Nacre 特征的同名程序继续运行。使用正常退出请求，每个 PID 在一次启动中只请求一次，10 秒后仍未退出则报告该 PID。跨检出的并发开发命令用一个用户级锁限制为一个。

### 004 — 运行级验证

实际 `npm run build:mac` 保留了五个隔离样本。首次运行 `npm run dev` 退出旧标识、独立标识和从 SwiftPM 路径启动的样本。拒绝退出的样本继续运行，命令 10 秒后报告其 PID，现有调试包的二进制和属性文件 SHA-256 均未变化。第二条并发命令由锁拒绝。恢复样本的退出能力并重新启动已关闭的样本后，再运行 `npm run dev`，所有四个 Nacre 样本退出，启动一个新的开发版。同名无关样本继续运行，验证后单独关闭。再次运行命令，开发版由 PID 40758 换成 PID 43635，会话中只剩后一实例。`bash -n`、签名检查和 `git diff --check` 通过。拒绝退出场景构建仍报出现有 `FileAccess.swift` Swift 6 初始化警告。未运行测试套件。

## Task Summary

**开发启动**（[scripts](../../scripts/)）识别同一用户会话内的 Nacre，包括旧标识、其他路径的验证应用包和 SwiftPM 可执行进程。正常退出确认及会话锁在启动前生效。

**开发说明**（[docs](../../docs/)）说明退出范围、失败时的等待行为和并发启动限制。

## Self Assessment

| 维度 | 等级 | 依据与证据 | 限制 |
| --- | --- | --- | --- |
| 简洁性 | A | 复用 AppKit 正常退出机制和系统锁，识别规则集中在已有开发入口。 | 需要兼容应用标识、应用包和 SwiftPM 三种入口。 |
| 稳定性 | A | 系统进程验证正常退出、拒绝退出、并行保护、重复启动和纯构建行为。 | 运行验证使用本机 macOS，拒绝退出由可控的 AppKit 进程模拟。 |
| 完整性 | S | 两项目标均通过实际 `npm run dev`，最终仅剩一个开发版进程。 | 未运行测试套件。 |

## Result

- T1: 最终 npm run dev 将同应用标识的实际开发版从 PID 40758 替换为 PID 43635，最终只有一个开发版。
- T2: 实际命令退出旧标识、改标识的应用包及 SwiftPM 路径进程。拒绝退出的样本仍在运行，命令超时和退出码验证通过，旧包哈希保持一致；下一次正常退出后只启动一个新开发版。并发命令退出码 75，同名无关进程与纯构建期间的进程均保留。
- Review gate: Skipped — See Review Assessment for the recorded exemption
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R1
- State: Current
- Reason: 局限于开发入口的 Nacre 匹配范围与互斥，所有退出继续走原生正常退出请求。
- Snapshot: snapshot:tasks/artifacts/nacre-dev-single-instance/evidence/65c9ee6d1794de6f7dcea7b4403fc771f22ab6ae0a05bce1727658077b4dbbd7.json#65c9ee6d1794de6f7dcea7b4403fc771f22ab6ae0a05bce1727658077b4dbbd7
- Evidence: 执行记录 003 和 004，使用实际 npm run dev 和 npm run build:mac 验证。
- Result clarity: 退出当前用户会话内的 Nacre，并在全部退出后启动一个开发实例。
- Bounded impact: 现有开发启动脚本、正常退出请求与启动前互斥；打包构建路径无需进程访问。
- Low risk: 匹配已知产品标识、包结构或 SwiftPM 路径。取消或拒绝正常退出时失败退出，用户文档保留在原应用。
- Sufficient verification: 模拟旧应用标识、专用 QA 标识、不同包名、SwiftPM 进程、同名无关应用和拒绝正常退出；实测进程与文件哈希，复查再次运行仅留一个开发版。
- Task fingerprint: a0c6c9b34cf6ffd4b618ac6a2fa834313c132ca2ec568fc618d666c3e8e9b4a3

## Verification

- Passed: bash -n、git diff --check、调试包严格签名及实际 PID 验证通过。重新编译仍出现 FileAccess.swift 的 Swift 6 初始化警告。未运行测试套件。
