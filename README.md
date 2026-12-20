<p align="center"><img src="docs/assets/logo.png" width="128" height="128" alt="Nacre 螺旋贝壳标志"></p>

<h1 align="center">Nacre</h1>

<p align="center">macOS 原生本地文档阅读器</p>

Nacre 用 AppKit 浏览本地目录、按日期分组并筛选文档。打开文档后，仍可通过侧栏切换目录，或返回刚才的浏览位置。Markdown 正文使用经典配色。

## 快速开始

需要 macOS 14+、Node.js 22+、npm 和 Swift 5.9+ 工具链。在仓库根目录执行：

```sh
npm ci
npm run check
npm run dev
```

开发入口构建正文资源和原生应用，然后启动 `.build/debug-app/Nacre.app`。使用 `⌘O` 打开文档，使用 `⌘⇧O` 将文件夹加入资料库。[示例文档](examples/)可以用于浏览和渲染验证。

`npm run build:mac` 会在 `.build/Nacre.app` 生成可本地打开的 Release 应用包。

## 浏览与阅读

| 界面 | 能力 |
| --- | --- |
| 资料库 | 文件夹大纲、收藏、最近阅读、图库和列表、排序与日期分组 |
| 查找 | `⌘P` 搜索文件名，文件夹内的查询覆盖其子目录。`⌘F` 搜索当前文档 |
| Markdown | 即时排版编辑、原文件保存、代码高亮、任务列表、脚注、公式、Mermaid、ZenUML、图片、目录与本地链接 |
| 其他文档 | JSON 树、静态 HTML、PDFKit 阅读、常见图片 |
| 阅读位置 | 多个文档标签、前进与后退、标题／PDF 页书签和会话恢复 |
| 设置 | 外观、字体、字号、行高、阅读宽度、会话恢复及不透明侧栏 |

浏览文档时，Nacre 以只读方式访问文件。在 Markdown 编辑器中可按 `⌘S` 保存原文件。应用内确认和系统文件权限各自生效。读取相邻文件时按实际路径核对授权。 [安全与限制](docs/security.md)

## 文档

- [使用指南](docs/usage.md)
- [架构说明](docs/architecture.md)
- [开发指南](docs/development.md)
- [本机状态与授权](docs/security.md)
- [贡献与问题反馈](docs/contributing.md)
- [授权说明](docs/licensing.md)

应用标识为 `com.ssbun.nacre`。首次启动会从旧标识 `com.linguamark.reader` 导入已有设置、收藏、最近记录与会话；新授权文件不存在时兼容读取旧路径授权，后续写入新标识的目录。旧数据保留。 [架构说明](docs/architecture.md)
