# 分栏文件树默认显示文件并增加悬停反馈

| Field | Value |
| --- | --- |
| Status | Completed (2026-12-15 15:55) |
| Kind | Task |

## Scope

左侧分栏文件树及使用说明，保留中栏范围。

## Plan

- [x] 核对目录和过滤，调整缺省值，添加文件与目录行淡入淡出，离屏验证。

## Execution Log

- 截图目录顶层有五个子目录、README.md 和隐藏的 .gitignore。偏好未设置时原逻辑返回 false。改为缺省显示文件，显式值按 bool 读取。
- swift build 成功。原生 LibraryWindow 离屏示例默认显示 nested、item.xyz、sample.md，隐藏 .hidden。显式 NO 仅显示目录。模拟移入移出后透明度为 1、0，时长 0.12 秒，已选目录保持 0。

## Task Summary

分栏默认显示完整可见文件树，文件和目录使用系统颜色高亮，尊重减少动态效果；同步使用说明。

## Self Assessment

| Dimension | Grade | Basis and evidence | Limitations |
| --- | --- | --- | --- |
| Simplicity | A | 复用目录枚举与选择路径 | 使用自定义行处理透明度动画 |
| Stability | A | 构建通过，离屏验证默认和关闭状态 | 未实机滚动检查复用 |
| Completeness | A | 核对选中行和普通行的透明度与时长 | 未肉眼查看实际动画 |

## Target
- [x] T1: 截图左侧树默认显示可见文件及目录，解释过滤原因，保留显式偏好，行悬停动画不覆盖选中状态。

## Result

- T1: 原缺省仅列目录；原生离屏预览显示普通和 Markdown 文件，显式关闭时只列目录。行透明度移入为 1、移出为 0，选中行保持 0。
- Review gate: Skipped — See Review Assessment for the recorded exemption
## Review Assessment

- Schema: task-review-assessment/v1
- Level: R1
- State: Current
- Reason: 局部呈现偏好和悬停效果
- Snapshot: SHA256 LibrarySidebar 0050dd99d66383c2e849ef121a231a7d848adde9afcdbb7455c1343b7f940c02 LibraryWindow 13d372493bb2aeff68f9253cd5702e95ee06fae87b919d059586e729d0fc1396 usage fda54751bc9ffa23fabe55adda6441ade8dfefb4bb11d806af23a9cdd5bbf335
- Evidence: 执行记录中的离屏控件状态、构建与目录核对
- Result clarity: 目标为截图左栏文件行及悬停反馈
- Bounded impact: 不改变扫描或授权，仅调整显示偏好和行图层
- Low risk: 显示开关可逆，不修改文档
- Sufficient verification: 构建、示例文件列表、显式关闭、选中和悬停动画值均已验证
- Task fingerprint: 4216fe990de0a3317629109fc212a89e14da680842f3c65a1e5f987e9e9f76ad

## Verification

- Passed: 构建通过，离屏原生控件动画时长 0.12 秒，说明文档格式检查通过，未肉眼检查动画。
