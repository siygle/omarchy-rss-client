# Omarchy RSS Client（繁體中文說明）

> **語言：** [English](../README.md) | 繁體中文

專為 [Omarchy](https://omarchy.org) 狀態列打造的鍵盤友善 RSS 2.0 / Atom 1.0 閱讀器。Zen 模式依原文排版呈現文章，可用分類整理訂閱並匯入／匯出 OPML，也能透過本機的 `claude` 或 `opencode` CLI 產生 AI 摘要。

![閱讀器主畫面](screenshots/reader.png)

## 功能介紹

### 閱讀與訂閱探索
- **RSS 2.0 & Atom 1.0 支援**：完整解析 `<content:encoded>`、作者欄位（`<author>` / `<dc:creator>`），並支援輸入部落格網址自動探索 feed。
- **狀態列未讀數**：滑鼠移到狀態列圖示上，提示會顯示目前未讀文章數。
- **分類、搜尋與篩選**：側滑分類抽屜顯示各分類未讀數，支援即時搜尋（`/`）、僅看未讀切換與分頁瀏覽；文章依時間由新到舊排列，同一時間的文章順序固定。
- **背景自動更新**：每 5、15、30 或 60 分鐘自動更新，也可隨時按 `R` 手動更新。
- **全部標為已讀**：兩段式確認機制（按 `A` 或點擊按鈕兩次），避免誤觸清空未讀清單。

<details>
<summary>更多閱讀器截圖（分類、快速新增、全部已讀確認）</summary>

![分類抽屜](screenshots/categories.png)
![快速新增訂閱](screenshots/quick-add-feed.png)
![全部標為已讀確認](screenshots/mark-all-read-confirm.png)

</details>

### Zen 專注閱讀模式與全文擷取
- **依原文排版呈現**：文章保留原文的結構，包括標題、項目與編號清單、引言、程式碼區塊、分隔線與圖片說明。feed 本身附帶的內容和按 `F` 抓回的全文都適用。所有內容都以純文字呈現，不會載入網頁中的任何東西（圖片、程式碼、追蹤器）。
- **擷取全文（`F`）**：feed 只附摘要時，可從原文網頁抓回完整文章。
- **Zen 閱讀模式（`Z`）**：展開為全尺寸置中適讀版面，附帶頂部閱讀進度條、滑鼠移開自動淡出的工具列，以及快速切換上／下一篇未讀文章（`P` / `N`）。
- **即時排版微調**：閱讀中隨時調整文章字體大小（`A-` / `A+` 或 `-` / `+`）與行距（`1.0–2.0×`）。

<details>
<summary>Zen 閱讀模式截圖</summary>

![Zen 閱讀模式](screenshots/reading-mode.png)

</details>

### 獨立的 Plugin 介面與文章字體大小
- 在 **Settings → Appearance** 中可分別調整 **Plugin font size**（`10–22px`）與 **Article font size**（`12–24px`）。
- 調整外掛字體時，清單列高、標籤、搜尋框與選單皆會自動依字體高度撐開不裁切；文章閱讀頁與 AI 摘要內文則跟隨文章字體設定。

### 閱讀偏好設定
在 **Settings → Reading** 中可調整：
- **Refresh interval**：自動更新頻率，`5`、`15`（預設）、`30` 或 `60` 分鐘。
- **Articles per feed**：每個訂閱源保留最新的 `10`（預設）、`20`、`30` 或 `50` 篇。
- **Items per page**：文章列表每頁顯示 `10`、`20` 或 `50` 篇。
- **Feed retention time**：超過 `1–3650` 天（預設 `30` 天）的文章會自動移除。
- **Unread-only default**：開啟閱讀器時預設只顯示未讀文章。

### AI 文章摘要（本機 CLI）
- **大面板閱讀體驗**：點選頂部 `󰚩` 圖示或按 `S` 開啟，預設直接以 Zen 大面板置中呈現摘要。
- **三種目標文章篩選**：
  - **Unread**：摘要全部未讀文章，或限定目前分類的未讀文章。
  - **Feed / Author**：依 **單一訂閱源** 或 **同一作者（跨 feed 聚合）** 篩選，並可疊加 `Unread only`。
  - **Date range**：支援 `Today`、`3d`、`7d`、`30d` 快速區間，以及自訂 `YYYY-MM-DD` 起訖日期，並可疊加 `Unread only`。
- **本機 AI CLI 後端**：直接呼叫本機安裝的 `claude` 或 `opencode` CLI（可於 **Settings → AI Summary** 選擇 CLI、摘要語言 `Auto` / `繁體中文` / `English` 與選填模型名稱）。
- **不給 AI 任何工具**：feed 內容不可信任，所以 CLI 執行時沒有任何檔案、指令、網路或 MCP 工具：`claude` 以 restricted 模式且不開放任何工具執行，`opencode` 則使用全部拒絕的權限設定，並且不讀取你的全域 opencode 設定。
- **摘要後標記已讀**：可在摘要頁按 **Mark N read (`M`)** 一次把已摘要文章標為已讀，或開啟 **`Auto-mark read`** 讓每次摘要完成後自動標記。
- **文末原文連結清單**：摘要結尾會列出 `[1]..[N]` 所有對應原文，點擊即可直接於瀏覽器開啟該篇文章並標為已讀（且不關閉摘要面板，方便連續查看多篇原文）。

### 訂閱管理與 OPML 匯入／匯出
- **快速新增與編輯**：可從主畫面右上角直接新增訂閱，或在 **Settings → Manage feeds** 修改網址、名稱與分類。
- **OPML 匯入與匯出**：透過桌面原生檔案對話框匯入或匯出 OPML，完整保留分類層級。

<details>
<summary>設定與 OPML 截圖</summary>

![設定畫面](screenshots/settings.png)
![OPML 匯入與匯出](screenshots/opml.png)

</details>

## 鍵盤快捷鍵

| 畫面 | 按鍵 | 功能 |
| --- | --- | --- |
| **文章列表** | `J` / `K` 或 `↑` / `↓` | 選擇下／上一篇文章 |
| | `Enter` | 開啟選取的文章 |
| | `M` | 切換已讀／未讀 |
| | `A` | 全部標為已讀（按兩次確認） |
| | `R` | 重新整理訂閱 |
| | `/` | 聚焦搜尋框 |
| | `C` | 開關分類抽屜 |
| | `S` | 開啟 AI 摘要 |
| **文章閱讀頁** | `Z` | 切換 Zen 閱讀模式 |
| | `F` | 擷取完整文章內文 |
| | `O` | 於瀏覽器開啟原文 |
| | `M` | 切換已讀／未讀 |
| | `+`（或 `=`）/ `-` | 放大／縮小文章字體 |
| | `N` / `P` | 下／上一篇未讀文章（Zen 模式） |
| | `J` / `K`、`Space` / `Shift+Space`、`PgUp`/`PgDn`、`Home`/`End` | 捲動文章 |
| **AI 摘要頁** | `M` | 將已摘要文章全部標為已讀 |
| | `Z` | 切換大面板／精簡寬度 |
| | `J` / `K`、`Space` / `Shift+Space`、`PgUp`/`PgDn`、`Home`/`End` | 捲動摘要 |
| **通用** | `Esc` | 關閉選單／返回上一頁／關閉面板 |

## 支援的訂閱格式

僅支援公開的 HTTPS 訂閱網址（`https://...`）。

- **只連線到公開位址**：訂閱網址、自動探索到的 feed、重新導向與全文擷取都必須連到公開的網際網路位址。私有、loopback、link-local 與內部主機（`192.168.x.x`、`localhost`、`*.local`、`*.internal` 等）一律拒絕，網域名稱解析到這類位址也一樣，而且每一次重新導向都會重新檢查。因此無法訂閱家中網路或公司內網上的 feed。
- **網址中不要放密鑰**：請勿加入將私密 token 嵌在路徑中的私有 feed（例如 `/feed/<token>.xml`）。系統會自動攔截含帳號密碼或密鑰參數的網址，但無法偵測路徑型 token。

## 系統需求

執行環境相依套件（Omarchy / Arch 通常已內建）：

- `curl` — 抓取訂閱與文章全文
- `getent`（`glibc`）與 `timeout`（`coreutils`）— 抓取前先解析並檢查每個主機位址
- `python3`（`python` 套件）— OPML 輔助與本機 AI CLI 執行腳本
- `python-gobject` — PyGObject（`gi` / Gio / GLib），供 XDG FileChooser 匯出對話框使用
- `xdg-desktop-portal` — 檔案選擇對話框後端
- `omarchy-file-select` — OPML 匯入檔案選擇器（Omarchy 內建）
- AI 摘要選配：於 `PATH` 中安裝任一本機 AI CLI（`claude` 或 `opencode`）

## 安裝

```bash
omarchy plugin add https://github.com/siygle/omarchy-rss-client.git --enable
omarchy-restart-shell
```

## 更新

```bash
omarchy plugin update io.github.siygle.omarchy-rss-client
omarchy-restart-shell
```

## 移除

```bash
omarchy plugin remove io.github.siygle.omarchy-rss-client
omarchy-restart-shell
```

選用清理本機快取資料：

```bash
rm -rf ~/.local/share/omarchy-rss-client
```

## 相關文件

- [English README](../README.md)
- [Troubleshooting（疑難排解）](TROUBLESHOOTING.md)
- [Development & Architecture（開發與架構）](DEVELOPMENT.md)
- [Architecture Decision Records (ADRs)](adr/)

## 來源與授權

本專案分叉自 [`sanjyay/rss-reeder`](https://github.com/sanjyay/rss-reeder)（原始作者鏈：[`rafaelvzago/omarchy-rss-plugin`](https://github.com/rafaelvzago/omarchy-rss-plugin) → [`sanjyay/rss-reeder`](https://github.com/sanjyay/rss-reeder) → 本倉庫）。

採用 MIT 授權條款，詳見 [LICENSE](../LICENSE)。
