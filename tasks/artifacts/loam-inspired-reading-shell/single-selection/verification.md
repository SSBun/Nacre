# 侧栏重复选中修正

## 问题与原因

用户截图显示同一 package.json 在文件树和 RECENT 中同时高亮。原实现有两套选中判断：树行读取 WorkspaceSelection，收藏／最近行判断 reader.documentPath == item.path。同一路径满足两处条件，不能表达用户点的是哪一个入口。

本轮使用分区＋条目ID＋路径保存收藏／最近的选中身份。存在库条目选择时，树的 readingSelection 为 nil；点树行则清除库选择。视觉样式和可访问性选中状态使用同一个条件。库条目沿用 libraryItem 打开语义，异步返回实际文档路径，复用请求UUID；失败、条目移除和外部文档切换时恢复到真实文档。

## 邻接问题

第一版修正通过了树／最近／收藏互斥，但实测从最近打开 doc-sync.md 后切回 package.json 标签时，正文已换而旧最近行仍高亮。证据保存在 [中间版本的残留](tab-return-before-epoch-fix.png)。不是完成后重新发现的问题，本轮已继续修正并复验。

原因之一是 selectTab 使用 void activateTab，目录／库等桥接动作完成后也没有明确发送最终文档状态，之前的标签DOM变更可能先发送旧路径。现对 selectTab 等已触及入口 await 完成再 sync；workspaceFile、libraryItem 在返回结果前也 sync。ReaderBridge 增加原生导航版本号，旧侧栏打开请求同时检查UUID和导航版本，标签等新导航立即取消旧选中身份，避免迟到确认覆盖新导航。

## 最终版本验证

进程32389，窗口2259。Swift build、npm run check、npm run build、git diff --check均通过。只后台正常退出本工作区旧调试进程，刷新二进制与网页资源，然后通过cua-driver launch_app启动；工具返回self_activation_suppressed:true，没有前台或桌面鼠标模式。

为同时看到三个分区，临时把1800×1130窗口加高到1800×1300，截图1366×987。以下检查在当前蓝色强调色下进行：统计侧栏x=8…203、y≥90中颜色满足B−R>0.24、B−G>0.04且每横行至少80像素的连续蓝色带。它是实测截图的辅助计数，不是跨主题通用测试，也没有取代对行标签和正文的核对。

| 动作／状态 | 选中蓝色带y范围 | 条数 | 证据 |
| --- | --- | --- | --- |
| 文件树中的package.json | 671…697 | 1 | [树行](tree.png)，s00000028 |
| RECENT中的同一package.json | 809…834 | 1 | [最近行](recent.png)，s00000029 |
| FAVORITES中的同一package.json，同时三处均存在 | 154…179 | 1 | [收藏行](favorite.png)，s00000032 |
| 移除本次临时收藏，回退树选择 | 671…697 | 1 | [恢复状态](restored.png)，s00000034 |
| RECENT切换到另一文件doc-sync.md | 834…860 | 1 | [其他文件](other-file.png)，s0000002c；AXWebArea为Documentation Update & Synchronization |
| 从doc-sync.md通过标签返回package.json | 671…697 | 1 | [标签返回](tab-return.png)，s0000002e；已等到AXWebArea package.json出现，旧最近行不再残留 |

收藏临时改动已撤回；没有修改文档内容，没有新增或关闭既有文档标签。最终留在原package.json。核对后恢复原窗口尺寸。新运行版本也包含上一轮13pt侧栏文字和16pt图标绘制字号的调整。

按用户约束未运行单元测试或项目测试套件。打开失败、极快速跨多入口操作等分支有代码保护，但未人为制造文件损坏或取消授权验证；不把它们称为运行通过。整个Loam像素任务的其它差异、真实hover／按下和独立审查缺口仍未因此完成。
