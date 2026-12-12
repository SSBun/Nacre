# 启动开发版前退出旧 Nacre 实例

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-12 16:52) |
| Artifacts | [Artifacts](../artifacts/nacre-dev-single-instance/) |
| Kind | Task |

## Target
- [x] T1: 运行 npm run dev 时，退出所有具有相同应用标识的旧 Nacre 实例，等它们退出后再启动新构建。

## Execution Log

### 001 — 修正开发启动范围

启动脚本原来只匹配本仓库调试应用包的可执行路径。改为读取应用标识，通过 AppKit 请求所有匹配实例正常退出，等待退出后再覆盖调试包并启动。等待超过 10 秒时脚本退出并报错。

### 002 — 隔离应用实测

在临时项目以独立应用标识启动两个不同路径的 Nacre 副本。运行 `npm run dev` 后两个旧 PID 均消失，新调试包以单个新 PID 启动。再执行一次命令仍只有一个实例。同名且应用标识不同的副本保持运行。以拒绝退出的最小 AppKit 应用验证了超时会阻止打包和启动。该应用在 `npm run build:mac` 期间保持运行。

## Task Summary

**开发启动**（[scripts](../../scripts/)）在组装调试包前按应用标识正常退出旧实例，并等待退出确认。

**开发说明**（[docs](../../docs/)）说明从其他路径启动的同标识副本也会退出。

## Self Assessment

| 维度 | 等级 | 依据与证据 | 限制 |
| --- | --- | --- | --- |
| 简洁性 | S | 在既有开发入口使用系统应用标识和 AppKit 进程查询，复用原有构建与启动方式。 | 未发现影响此改动的限制。 |
| 稳定性 | A | 隔离运行验证了多实例、重复启动、退出超时和 Release 构建路径。 | 运行验证使用本机 macOS 和独立应用标识。 |
| 完整性 | S | 围绕实际 `npm run dev` 命令验证旧进程退出和单个新进程启动。 | 验证仅观察进程和应用包，无需检查窗口内容。 |

## Result

- T1: 隔离项目中运行实际 npm run dev，两个不同路径的同标识旧实例均退出，调试包仅启动一个新 PID，重复运行也只留下单个新 PID。不同应用标识的同名应用保持运行。拒绝退出时在 10 秒后报错，未覆盖旧包或启动新包。
- Review gate: Skipped — See Review Assessment for the recorded exemption
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R1
- State: Current
- Reason: 在现有开发入口用应用标识替换路径匹配，并保留构建和打包流程。
- Snapshot: snapshot:tasks/artifacts/nacre-dev-single-instance/evidence/d345bfab8a9fb420b2ce852fd0d8b0d99dea3172378a841627d4bdbecf2d359a.json#d345bfab8a9fb420b2ce852fd0d8b0d99dea3172378a841627d4bdbecf2d359a
- Evidence: 任务执行日志和隔离包实测。
- Result clarity: 同一应用标识的旧实例正常退出后才启动新构建。
- Bounded impact: 只在开发运行路径发出退出请求，发布构建路径保留原有行为。
- Low risk: 使用系统正常退出请求，旧应用拒绝退出时可恢复，脚本保留旧包并停止。
- Sufficient verification: 隔离包验证空启动、不同路径的多实例、重复运行、不同标识、拒绝退出和纯构建。
- Task fingerprint: 2fd8359098da12905d72e32491a05ada3851af060c58a97cb93b68ea51d89f34

## Verification

- Passed: 实测脚本与工作区脚本逐字节一致，bash -n 和 git diff --check 通过。未运行测试套件。
