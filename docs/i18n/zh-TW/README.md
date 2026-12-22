<h1 align="center"><img src="../../../docs/assets/nacre-artifacts.jpg" width="100%" alt="Nacre — 在 Mac 上管理大型語言模型（LLM）產生的資料。"></h1>

<p align="center"><strong>在 Mac 上管理大型語言模型（LLM）產生的資料。</strong><br>
將存放 AI 報告、規格書、研究筆記和資料檔的資料夾加入 Nacre。跨專案找回原文，收到新版時就能查看變動。</p>

<p align="center">
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/macOS-14%2B-334155" alt="macOS 14+"></a>
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/Swift-5.9%2B-C44525" alt="Swift 5.9+"></a>
  <a href="../../../docs/development.md"><img src="https://img.shields.io/badge/Node.js-22%2B-357347" alt="Node.js 22+"></a>
</p>

<p align="center"><a href="#start"><strong>從原始碼建置</strong></a> · <a href="../../../docs/roadmap.md">開發路線圖（簡體中文）</a> · <a href="../../../docs/usage.md">使用指南</a> · <a href="https://github.com/SSBun/Nacre/issues">回報問題</a></p>

<p align="center"><a href="../../../README.md">English</a> · <a href="../../../docs/i18n/zh-CN/README.md">简体中文</a> · <strong>繁體中文</strong> · <a href="../../../docs/i18n/ja/README.md">日本語</a> · <a href="../../../docs/i18n/ko/README.md">한국어</a> · <a href="../../../docs/i18n/de/README.md">Deutsch</a> · <a href="../../../docs/i18n/fr/README.md">Français</a> · <a href="../../../docs/i18n/es/README.md">Español</a> · <a href="../../../docs/i18n/pt-BR/README.md">Português (Brasil)</a> · <a href="../../../docs/i18n/ru/README.md">Русский</a></p>

[![Nacre 首頁範例資料庫，三欄顯示彩色標籤、海岸筆記摘要與潮池圖文指南](../../../docs/assets/artifact-workspace.jpg)](../../../docs/assets/nacre-home.png)

## 主要功能

- **資料庫** — 用標籤、釘選、喜好項目和稍後閱讀整理不同資料夾的檔案。
- **收件匣與更新** — 在收件匣檢閱新資料，在「已更新」查看修訂過的文件。
- **全文搜尋** — 按 `⇧⌘K` 查看依相關性排列的醒目摘錄，依格式、資料夾、日期或閱讀進度篩選。
- **智慧型選集** — 儲存搜尋條件，再次開啟時自動納入符合條件的新檔案。
- **只看變動** — 其他應用程式修改檔案後，按 `⌘R` 重新載入，再按 `⇧⌘R` 比較，可跳至目前的章節或頁面。選取 **Mark All as Read** 後，下次會與目前顯示的版本比較。
- **對照原文** — 閱讀含程式碼、公式和圖表的 Markdown，展開 JSON 樹狀結構，或開啟靜態 HTML、PDF 和圖片。按 `⌘F` 搜尋目前文件的文字。
- **回到某一章** — 按 `⌘K`，輸入 `#` 和標題。按 `⇧⌘F` 隱藏側邊欄。重新開啟應用程式後可從上次的位置繼續閱讀。
- **本機儲存** — 檔案保留在原處，無須雲端帳號或 AI 訂閱即可在本機搜尋。

<a name="start"></a>

## 建置並開啟 Nacre

目前尚未提供安裝程式。請準備 macOS 14 以上版本、Git、包含 macOS SDK 的 Swift 5.9 以上工具鏈、Node.js 22 以上版本及 npm。以下指令會在本機建置並開啟 Release 版本。

```sh
git clone https://github.com/SSBun/Nacre.git
cd Nacre
npm ci
npm run check
npm run build:mac
open .build/Nacre.app
```

按 `⇧⌘O` 選取剛複製的儲存庫中的[範例資料夾](../../../examples/)。按 `⌘3` 並排顯示資料夾、文件清單與內文。按 `⌘O` 可開啟單一檔案。

## 公開開發

Nacre 正在開發中。以下是正在討論的方向，歡迎告訴我們你最需要哪一項。

- [ ] **資料概覽** — 閱讀全文前先掌握架構與重點。
- [ ] **標示與筆記** — 為段落加上註解，保留原始檔案。
- [ ] **追蹤來源** — 有可靠的中繼資料時，顯示產生內容的模型、工具或工作階段。
- [ ] **知識連結** — 透過主題、引用和反向連結串起相關資料。
- [ ] **建立上下文** — 為下一次 LLM 對話整理附有出處的片段。
- [ ] **MCP 整合** — 讓 AI 代理程式在授權範圍內唯讀存取指定資料。

[開發路線圖（簡體中文）](../../../docs/roadmap.md) · [建議功能](https://github.com/SSBun/Nacre/issues/new)

## 本機資料與限制

首次閱讀時，本機快取會依檔案路徑保留一份文字快照。清除快取會刪除快照，變更路徑後會重新開始比較。圖片與不含文字的掃描頁無法比較。單一檔案上限為 32 MiB。

搜尋與比較不需要 AI 服務。遠端圖片可能會發出網路請求。請只授權信任的資料夾。在 Markdown 編輯器按 `⌘S` 會寫入原始檔案。

介面支援英文與簡體中文。Nacre 會從 `com.linguamark.reader` 將偏好設定與工作階段匯入 `com.ssbun.nacre`，並保留舊資料。開發指令 `npm run dev` 會要求執行中的 Nacre 結束，再開啟 `.build/debug-app/Nacre.app`。請先儲存工作。

## 中文文件

[使用指南](../../../docs/usage.md) · [建置與除錯](../../../docs/development.md) · [架構](../../../docs/architecture.md) · [檔案權限](../../../docs/security.md) · [參與貢獻](../../../docs/contributing.md) · [授權與品牌（尚無專案授權條款）](../../../docs/licensing.md)
