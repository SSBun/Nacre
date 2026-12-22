<h1 align="center"><img src="../../../docs/assets/nacre-ivory.jpg" width="100%" alt="Nacre — 在 Mac 上靜心閱讀。珍珠白的鸚鵡螺正在翻書。"></h1>

<p align="center"><strong>在 Mac 上閱讀本機文件，從上次停下的地方繼續。</strong><br>
在 AI 生成的報告裡找出記得的句子，收到新版後只讀有變動的段落。</p>

<p align="center">
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/macOS-14%2B-334155" alt="macOS 14+"></a>
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/Swift-5.9%2B-C44525" alt="Swift 5.9+"></a>
  <a href="../../../docs/development.md"><img src="https://img.shields.io/badge/Node.js-22%2B-357347" alt="Node.js 22+"></a>
</p>

<p align="center"><a href="#start"><strong>從原始碼建置</strong></a> · <a href="../../../docs/usage.md">使用指南</a> · <a href="https://github.com/SSBun/Nacre/issues">回報問題</a></p>

<p align="center"><a href="../../../README.md">English</a> · <a href="../../../docs/i18n/zh-CN/README.md">简体中文</a> · <strong>繁體中文</strong> · <a href="../../../docs/i18n/ja/README.md">日本語</a> · <a href="../../../docs/i18n/ko/README.md">한국어</a> · <a href="../../../docs/i18n/de/README.md">Deutsch</a> · <a href="../../../docs/i18n/fr/README.md">Français</a> · <a href="../../../docs/i18n/es/README.md">Español</a> · <a href="../../../docs/i18n/pt-BR/README.md">Português (Brasil)</a> · <a href="../../../docs/i18n/ru/README.md">Русский</a></p>

[![Nacre 首頁範例資料庫，三欄顯示彩色標籤、海岸筆記摘要與潮池圖文指南](../../../docs/assets/nacre-home-promo.jpg)](../../../docs/assets/nacre-home.png)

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

## 分幾次讀完一份報告

- **憑一句話找到原文**。按 `⇧⌘K` 跨文件搜尋，依格式、資料夾、日期或閱讀進度篩選。將搜尋儲存為智慧型選集，之後符合條件的新文件也會出現。
- **回到某一章**。按 `⌘K`，輸入 `#` 和標題。按 `⇧⌘F` 隱藏側邊欄。重新開啟應用程式後可從上次的位置繼續閱讀。
- **只看變動**。其他應用程式修改檔案後，按 `⌘R` 重新載入，再按 `⇧⌘R` 比較，可跳至目前的章節或頁面。選取 **Mark All as Read** 後，下次會與目前顯示的版本比較。
- **對照原文**。閱讀含程式碼、公式和圖表的 Markdown，展開 JSON 樹狀結構，或開啟靜態 HTML、PDF 和圖片。按 `⌘F` 搜尋目前文件的文字。

## 本機資料與限制

首次閱讀時，本機快取會依檔案路徑保留一份文字快照。清除快取會刪除快照，變更路徑後會重新開始比較。圖片與不含文字的掃描頁無法比較。單一檔案上限為 32 MiB。

搜尋與比較不需要 AI 服務。遠端圖片可能會發出網路請求。請只授權信任的資料夾。在 Markdown 編輯器按 `⌘S` 會寫入原始檔案。

介面支援英文與簡體中文。Nacre 會從 `com.linguamark.reader` 將偏好設定與工作階段匯入 `com.ssbun.nacre`，並保留舊資料。開發指令 `npm run dev` 會要求執行中的 Nacre 結束，再開啟 `.build/debug-app/Nacre.app`。請先儲存工作。

## 中文文件

[使用指南](../../../docs/usage.md) · [建置與除錯](../../../docs/development.md) · [架構](../../../docs/architecture.md) · [檔案權限](../../../docs/security.md) · [參與貢獻](../../../docs/contributing.md) · [授權與品牌（尚無專案授權條款）](../../../docs/licensing.md)
