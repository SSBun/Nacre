# 开发指南

## 环境与命令

默认原生路径需要macOS14+、Node.js22+、npm和Swift5.9+工具链。首次执行`npm ci`安装本仓库锁定依赖，不需要旧工作区的node_modules或Swift缓存。

| 命令 | 结果 |
| --- | --- |
| `npm run check` | TypeScript类型检查 |
| `npm run build` | 静态正文资源到dist |
| `swift build` | Debug原生可执行文件 |
| `npm run dev` | 打包并启动本仓库的原生开发应用 |
| `npm run build:mac` | Release应用包到.build/Nacre.app |
| `npm run build:icons` | 从PNG母版重新导出ICNS和ICO |

开发命令会重启本仓库路径中的旧开发实例。不要同时用多个任务写入相同构建输出；需要并行验证时使用独立输出和bundle。项目不会自动安装到“应用程序”，也不会为你注册全局终端命令。

## 图标与分享封面

已确认的母版为`src-tauri/icons/icon.png`。原始高分辨率素材保存在[品牌源素材](assets/sources/)，状态模板位于`macOS/Resources/`。

```sh
bash scripts/process-icons.sh   docs/assets/sources/app-original.png   docs/assets/sources/status-original.png   /tmp/nacre-icon-candidates
```

该处理需要ImageMagick，并仅适配这两张原图。它输出候选，不覆盖原件。ICNS／ICO再生成需要macOS自带的sips与iconutil；正常构建使用仓库中的现有图标，不要求安装ImageMagick。

分享封面的可编辑源文件为[SVG](assets/social-preview.svg)，导出图为[1280×640 PNG](assets/social-preview.png)。使用librsvg的`rsvg-convert`重新导出：

```sh
rsvg-convert -w 1280 -h 640 docs/assets/social-preview.svg   -o docs/assets/social-preview.png
```

## 验证范围

迁移后已在独立目录安装依赖，执行TypeScript检查、前端构建和Swift Debug编译。README中的阅读器与设置截图来自独立演示配置的真实应用；演示配置只用于截图，不改变生产源码中的应用标识。

此前图标验证包含尺寸／alpha、完整ICNS槽位、原生模板加载，以及菜单栏、About和Finder实际显示。状态菜单辅助显示／退出的完整操作链未取得同等运行证据。

未运行单元测试或项目测试套件；未验证Tauri GUI、Windows／Linux界面、真实跨版本升级、发行签名或Apple公证。这里只报告实际执行的检查，不使用虚构CI通过徽章。

## 保留的Tauri路径

Rust源码、Cargo.lock和Tauri配置完整保留。`npm run dev:tauri`、`npm run build:desktop`与`npm run build:mac:tauri`需要另外准备兼容的Rust／Tauri2环境。现有依赖的完整构建要求以锁定版本为准，不能只根据Cargo.toml最低版本推断可用工具链。

旧发布与更新配置见[历史兼容说明](legacy-tauri.md)。
