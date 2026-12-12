# 参考 Loam 改版 Nacre 阅读界面

| Field | Value |
| --- | --- |
| Status | Blocked (2026-12-12 11:34) |
| Artifacts | [Artifacts](../artifacts/loam-inspired-reading-shell/) |
| Kind | Task |

## Recent Section Removal

用户要求移除recent分区。已删除WorkspaceSidebar中的RECENT渲染、对应视图、折叠／悬停状态、动画和最近行选中清理监听。保留历史数据与底部Recent Reading入口，收藏和文件树选择逻辑保留。swift build和git diff --check通过，未运行单元或项目测试。本次未重启当前运行应用，运行界面尚未刷新；整体像素任务与独立审查状态不变。

## Single Selection Fix

用户截图指出同一package.json在文件树和RECENT同时高亮。已把库行选中身份改为分区＋条目ID＋路径，让树选择绑定与库选择互斥；库打开回传实际路径，沿用请求UUID，并增加原生导航版本保护。额外复现到标签切换后的旧行残留，已对selectTab等待activateTab完成后再sync，workspaceFile／libraryItem亦在完成后同步。

最新32389／2259已后台运行并验证六个状态，每张截图侧栏均只有一条蓝色带：树、最近、收藏、移除临时收藏回退、最近打开另一文档、通过标签返回。后台启动返回self_activation_suppressed:true，没有前台输入、真实鼠标接管或新授权。临时收藏已撤回，窗口恢复1800×1130，原package.json仍打开。13pt／16pt调整也已随此次刷新运行。

证据见 [单选修正验证](../artifacts/loam-inspired-reading-shell/single-selection/verification.md)。本次文件树与package.json、doc-sync.md正文读取均已成功，旧进程的目录阻塞不再作为当前事实；整套卡片／像素与hover等未重新宣告通过。未运行单元／项目测试，未提交Git，R2独立审查仍不可用。

## Typography Feedback

用户指出文件图标和面板字体过大，并询问是否使用Lucide。当前真实入口使用SwiftUI Image(systemName:)，即SF Symbols，没有Lucide依赖。按本轮反馈把侧栏文字14→13pt、普通字重medium→regular、选中bold→semibold；文件／文件夹／收藏和导航图标的绘制字号20→16pt，保留20pt对齐槽位及原行高、层级布局。搜索与底部文字随侧栏统一。此项是用户后续视觉修正，优先于先前14／20的对照参数。

当时swift build、npm run check、git diff --check通过，未运行测试；只修改源码和编译，没有重启应用。该历史限制已由上面的Single Selection Fix更新：本次后台刷新已运行13pt／16pt调整。像素、真实前台状态与独立审查缺口继续保留。

## Pixel Alignment Revision

用户本轮明确要求：除了颜色，像素仿真 Loam 的 UI，逐项核对选中、按下／点击与布局结构。此前“原生组件风格近似”不能作为本轮验收。保留顶部 New 与红圈功能排除，继续保留本地只读、权限边界、无图标右键菜单及已有新标签入口。

已从实际 Loam 窗口观察 Board／All Notes：All Notes 为居中瀑布流预览卡片，不是上一轮的全宽列表；标题栏与标签同一横带；目录展开箭头在右侧，层级步进30pt；选中含渐变、细描边、点纹及投影。测量基准按应用点坐标，不比较不同截图缩放后的像素。SDK 常数用于交叉核对尺寸，不复制源码或产品资源。

本轮计划：建立状态／尺寸差异表；统一34pt行高、14pt文字、20pt图标、12pt行内外边距；调整标题栏／标签与主内容结构；改为预览卡片布局；改正目录箭头位置与缩进；保存同状态截图与尚未达到项。上一轮截图和 Review Assessment 仅代表旧实现，不能作为本轮像素验收。

## Scope

用户明确排除 Tasks、Projects、Calendar、Habits 和整个 Tools 分区，并补充不要顶部 New 按钮。参考 Loam 的层次、侧栏组织和动画，不复制其源码、插件系统、笔记编辑、图谱、画布或纹理资源。保留 Nacre 的本地只读文档、现有打开／标签／收藏／权限能力及菜单纯文字约定。Git 提交仍未获得额外范围确认，不执行提交。

## Plan

1. 已完成：实测 Loam 的 All Notes／目录分区，并核对随包 SDK 的尺寸、绘制、点击和动画规则。
2. 已完成：改为可控三栏外壳、46pt顶部横带、预览卡片、整行选中、30pt层级与行尾展开箭头；保留授权和只读边界。
3. 已完成：编译／类型／差异检查，后台核对导航选中、后退／前进启用状态、分区折叠、检查器和底部菜单。
4. 阻塞：后台输入不能产生 Loam 的真实 hover；前台操作尚未获授权，R2审查无fresh Reviewer工具。最新双选修正已正常读取树与两个正文，旧目录等待不再作为当前阻塞。
5. 待继续：验证真实卡片、深层展开与剩余图形差异；获准前台后检查 hover／按下／释放／焦点；修正状态表列出的差异，再做独立审查。

## Decisions

本轮用受控 HStack／原生窗口按钮替换系统三栏容器：实际观察到 toolbar／inspector 安全区引入多余顶部偏移，不能满足像素目标。三栏、顶部横带、分隔宽度由同一窗口状态控制；沿用 ReadingLibraryModel 的根目录和原动作桥接。空收藏区隐藏，导航／收藏／文件夹／最近记录共用滚动区域，底部空间管理固定。已有 New 菜单和⌘T保留，不显示 New 按钮。

All Documents 递归聚合授权目录中的可读文件，只读取目录信息，不复制文档。复用原目录授权、符号链接跳过、32 层与20,000候选上限，聚合最多5,000文档；未授权目录仅提示错误，不由聚合入口弹出新授权。文档按真实路径去重，最具体根目录优先。菜单、收藏和打开动作复用现有实现。

按参照规则核对动画与绘制：46pt顶部横带，6pt软圆角，34pt行高；行内外12pt，图标20pt，层级30pt。确定性点阵采用半点网格与缓存几何，不复制纹理位图。减少动态效果时不做位移／弹簧，减少透明度时隐藏点阵。真实悬停和按下尚未验收，不能用参数相同代替运行证据。

## Execution Log

### 001 — 首版接线与运行

新增 ReadingLibrary.swift／ReadingLibraryView.swift，集中根目录、聚合索引及内容页。调整 WorkspaceSidebar、WorkspaceTree、ReaderChrome、FolioApp 与现有 FileAccess／ReaderBridge。新页面开闭跟随既有导航动作；保留选中闪回修复的即时状态和请求标识。Swift 初次编译发现 listRowSpacing 不支持 macOS、listRowBackground 不接 builder，已采用适用 API；随后 swift build、npm run check 与 git diff --check 通过。

npm run dev 成功启动 Debug 应用。cua-driver 观察确认侧栏有 All Documents、Recent Reading、FAVORITES、FOLDERS 和 Reading Space，没有顶部 New。点击 All Documents 后实际聚合519文档，输入 PRINCIPLE 后缩小到1项。接下来继续检查打开和返回行为。尚未进行独立审查。

## Task Summary

已按本轮像素目标修改真实窗口：三栏与顶部布局、窗口按钮、标签、卡片、文件树缩进／整行选中、点阵、阴影及悬停规则。已有同尺寸截图和 [逐项状态表](../artifacts/loam-inspired-reading-shell/pixel-audit.md)。**尚未全部像素一致**：完整预览／瀑布流、插画、部分字形与交互仍有差异；真实 hover／按下未获前台操作授权；本次树与双选运行检查已通过，完整卡片仍待复核。未提交 Git，不以旧版本成功行为替代本轮验收。

## Result

T1：上一轮版本曾从聚合页打开 CHANGELOG.md，正文和文件树选中一致，详见 [上一轮验证](../artifacts/loam-inspired-reading-shell/verification.md)。本轮保留只读、文件授权和功能排除，但窗口／行／卡片均已改动，旧截图不代表新版本全部验收。
T2：上一轮曾显示519项并完成筛选和打开。本轮不显示New按钮，管理入口、分区折叠、原生库后退／前进和检查器已有当前证据；卡片实际内容和减少动态效果分支未完成运行验收。
T3：同尺寸窗口下完成部分布局和后台状态观察；真实hover／按下／焦点受前台授权限制，完整预览与部分图形仍有差异。参见 [像素对照记录](../artifacts/loam-inspired-reading-shell/pixel-audit.md)，不宣告像素级全部通过。
T4：已由当前32389／2259验证同文件三个分区互斥、移除临时收藏、另文件切换及标签返回，六张截图每张侧栏只有一条蓝色选中带。参见 [单选修正验证](../artifacts/loam-inspired-reading-shell/single-selection/verification.md)。此结论不等于整体像素任务完成。
- T4: 当前32389／2259六个状态均只有一条侧栏蓝色选中带；树、RECENT、收藏、移除收藏、另一文件、标签返回均核对。证据tasks/artifacts/loam-inspired-reading-shell/single-selection/verification.md；临时收藏与尺寸已恢复，编译／类型通过，未运行单元测试。
- Review gate: Required — 先完成剩余UI与自检；当前无fresh read-only Reviewer启动能力，未进行独立审查
## Self Assessment

| 维度 | 评级 | 依据及证据 | 限制 |
| --- | --- | --- | --- |
| 简洁性 | A | 复用 ReaderBridge／FileAccess；仅在系统容器实测引入额外顶部偏移后采用受控布局；没有新依赖。点阵与预览解析有缓存。 | 三栏、标签和预览涉及新增 UI 类型，需要独立审查。 |
| 稳定性 | B | 最新构建、类型与差异检查通过；树／RECENT／收藏互斥、移除收藏、跨文件和标签返回均有当前进程及截图证据。 | 整体像素、真实hover／按下／焦点仍未验收；未人为破坏文件验证失败分支。 |
| 完整性 | B | 已实现真实结构并保留同尺寸截图和状态表。 | T3 未满足；完整块预览、瀑布流高度分配、部分图形等未完全匹配，且独立审查未完成。 |

## Execution Continuation

上一轮（像素对照前）的运行证据为进程2213／窗口15592，快照 s000001cb（正文）、s000001c5（最近阅读）、s000001d0（519项聚合）。两次启动初期的等待已定位到系统 TCC 提示与 Foundation open，而非把忙碌状态直接认定为扫描循环；等待解除后最新构建的筛选与打开成功。没有修改系统授权或签名。导航动画曾影响 List，已把动画限制在正文 ZStack、按钮自身与标签视图，并对 List 的目的地改变关闭继承动画。最新 npm run dev、npm run check、git diff --check 通过；未运行单元测试或项目测试套件。完整记录见验证文档。

### 002 — 按实际窗口进行像素对照

本轮提高验收精度。新增 ReadingSurfaces、ReadingDocumentCard、ReadingTabItem、ReadingHalftone，并调整外壳、目录和导航模型。采用确定性点阵和缓存；选中背景跨整行，仅内容缩进。库页面后退只退出库页，前进恢复，避免额外跳过底层文档历史。

最新运行46484／15918：s000001ec进入库，s000001ee后退后Forward启用，s000001f1前进恢复且Forward禁用，s000001f5折叠目录，s000001f7打开底部菜单，s000001fc恢复文件夹并留在库页。Loam已恢复原Board页面、原2180×1379窗口和展开状态；没有接管真实鼠标。

后台hover尝试明确返回真实指针未移动且应用看不到hover，未把成功移动Agent光标记为hover通过。当前进程采样确认 WorkspaceRootRow→FileAccess.workspaceDirectory→Foundation目录枚举→内核open等待；先前构建有TCC Desktop提示，但当前PID未检索到相同提示，具体原因仍待前台核对。完整状态、限制与差异见 [像素对照记录](../artifacts/loam-inspired-reading-shell/pixel-audit.md)。

最新npm run dev、npm run check、git diff --check通过，未跑单元或项目测试；没有伪造目录、前台或独立审查通过。

## Block

本轮T4双选及标签残留修正已做当前版本运行验证。整体T3仍有未匹配项，真实hover／按下／焦点尚未获前台授权，R2独立审查无fresh Reviewer启动工具。目录树和两个正文已成功读取，不再要求处理旧目录等待。下一步按pixel-audit.md继续剩余卡片／布局差异与完整状态验收，再独立审查；本次不宣告整体像素任务完成。

## Target

- [ ] T1: 参考 Loam 改版 Nacre 原生侧栏布局、内容导航组织和过渡动画，排除截图红圈中的任务、项目、日历、习惯和 Tools 功能，保留本地只读阅读定位、既有文档能力和文件授权边界
- [ ] T2: 不显示顶部 New 按钮，提供统一的 All Documents／最近阅读／收藏／文件夹导航和底部阅读空间管理，聚合结果可筛选和打开，动画响应减少动态效果
- [ ] T3: 除颜色和明确排除的功能外，按 Loam 实际窗口仿真布局与视觉效果，逐项核对默认、悬停、选中、按下、展开／收起及标签状态，图标和面板字号按最新用户反馈缩小，保留可追溯差异与截图，不将近似或未检查状态宣称为像素一致
- [x] T4: 同一文档在文件树、收藏、最近记录中互斥选中，跨文件和标签切换后不残留旧高亮

## Review Assessment

- Schema: task-review-assessment/v1
- Level: R2
- State: Stale
- Reason: 本轮改动真实窗口布局、原生控件状态、目录树、卡片预览和跨原生/WebKit导航，需完成状态验收后做独立只读审查
- Snapshot: snapshot:tasks/artifacts/loam-inspired-reading-shell/evidence/3f77224b11cf2899c472a4634908cb2f3a2ca0ae38bedfef4969ea6cffa8238d.json#3f77224b11cf2899c472a4634908cb2f3a2ca0ae38bedfef4969ea6cffa8238d
- Evidence: tasks/artifacts/loam-inspired-reading-shell/pixel-audit.md及single-selection/verification.md：最新双选与标签返回已运行检查；整体真实hover/按下、已知图形差异及独立审查仍未完成
- Task fingerprint: a92a36a1c2a672fe0b442eef445b69216d253e9e60b7e00b314608dec7c791d7

## Verification

- Failed: 本轮T4六态运行验证通过；整体T3像素匹配、真实hover／按下／焦点和R2独立审查仍未完成，不把局部修正记为整项通过。
