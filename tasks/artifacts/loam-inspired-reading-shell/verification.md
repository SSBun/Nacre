# Loam 风格阅读界面验证记录

## 检查对象

本工作区最新 npm run dev 构建，2026-12-12，Nacre Debug，原生进程2213、窗口15592。这是当前工作树的构建，未提交。使用 cua-driver 命名会话 nacre-loam-design 操作窗口并从新快照读取结果。

## 已观察结果

- 侧栏为搜索、All Documents、Recent Reading、FAVORITES、FOLDERS、底部 Reading Space，无侧栏顶部 New。既有标签栏加号和菜单新标签保留。
- 最新聚合页显示519 documents。最终快照 s000001d0，截图 [全部文档](all-documents.png)。目录树同时可见。
- 输入 CHANGELOG 后显示1 document；单击唯一结果后出现 CHANGELOG.md 标签、AXWebArea 标题 Changelog 与正文。快照 s000001cb，截图 [打开正文](open-document.png)。目录行 CHANGELOG.md 同时为选中状态，页面筛选框退出可访问树。PRINCIPLE 的同一路径在上一轮构建也成功打开。
- Recent Reading 显示5项，切换时筛选内容重置，快照 s000001c5，截图 [最近阅读](recent-reading.png)。
- 前一构建观察到 FOLDERS 分区可折叠并恢复；底部菜单有 Add Folder、Refresh Folders、Show all files；既有加号可以新建标签并退出阅读库页面，关闭后回到原有标签。最新构建中关闭本次创建的 CHANGELOG 和 PRINCIPLE 标签后再进 All Documents，519项与目录树仍可见。
- 初版对整个 NavigationSplitView 的导航状态施加隐式动画，曾在从聚合页返回正文后观察到文件树空白。已移除导航动作的全局 withAnimation，将页面淡入淡出限制在正文 ZStack，原生 List 在 library.destination 改变时不继承动画。最新构建的打开正文及返回聚合页均显示文件树，没有重现该现象。

## 构建与静态边界

npm run dev 成功执行网页资源构建、swift build、Info.plist 校验并启动当前 Debug 包。npm run check 和 git diff --check 通过。按用户约束未运行单元测试或项目测试套件。

追踪 FileAccess.workspaceDirectory → workspaceEntries 的递归入口：聚合页只增加 recursive 标志，仍在既有 authorize 内，跳过符号链接，保留目录包含关系验证、取消检查、32层与20,000候选上限。ReadingLibraryModel 通过 requestAccess:false 请求聚合目录，不添加授权。按规范路径去重，最多保留5,000文档；根目录在进入索引后不复制文件。实际安全边界由既有 FileAccess 执行，本轮没有扩大持久化授权。

动画读取 accessibilityReduceMotion；导航与文件选中使用系统 selectedContentBackgroundColor / alternateSelectedControlTextColor；标签使用系统 regularMaterial。没有切换全局辅助功能设置，也没有改系统授权配置。

## 环境等待与限制

两次重新编译后的初次目录读取曾等待数分钟。采样显示工作线程停在 Foundation contentsOfDirectory → 内核 open；TCC 日志记录 Nacre 对 Desktop / Documents 的 AUTHREQ_PROMPTING。随后权限等待解除，最新构建重新执行聚合与打开成功。本轮没有自动批准系统授权，也没有改签名脚本或 TCC 数据；调试包仍为现有 ad hoc 签名。后续重新编译可能再次出现系统权限提示。

本轮运行证据覆盖当前 macOS 26 主机、深色原生外壳与既有浅色文档主题。没有在真实 macOS 14 主机、全局浅色模式、减少动态效果或增强对比度开关下逐项运行；这些分支有静态检查，不能称为运行验证。没有新增第二个根目录来实测跨根目录去重；相关去重、最具体根优先与范围检查来自源码追踪。

## 审查交接

实际变更涉及原生窗口、SwiftUI / WebKit 导航同步、递归目录读取和共享根目录持久化，应使用 R2 独立只读审查。当前会话工具集合没有 fresh read-only 子 Agent 启动入口，不能把主 Agent 自检当成独立审查。任务保留 Blocked / Review Required，尚不宣告全部验收完成。审查需关注聚合扫描取消与上限、根目录撤出与重叠、文件选择竞态、原生 List 动画和辅助功能表现。
