# Pastemunk

*Paste + chipmunk：像花栗鼠一樣，先把東西塞進腮幫子存著，要用再拿出來。*

Mac 選單列小工具：截圖自動存檔，按快捷鍵直接貼上；剪貼簿歷史隨時叫出來，選哪個就貼哪個。

*A small native macOS menu bar app: paste your latest screenshot with a hotkey, and pick anything from your clipboard history to paste it straight into the app you're using. The interface is in Traditional Chinese.*

![剪貼簿歷史面板](docs/history.png)

## 功能

| 預設快捷鍵 | 功能 |
|---|---|
| `⌥⇧V` | 貼上最新的截圖 |
| `⌥V` | 叫出剪貼簿歷史 |

- 照常用 `⌘⇧3`、`⌘⇧4` 截圖，存檔後自動收進歷史
- 記錄文字（含格式）、圖片、截圖和檔案，可搜尋、分類、預覽
- 用滑鼠點、方向鍵加 Return，或 `⌘1`–`⌘9` 直接貼上
- 快捷鍵和保留筆數可以自己改
- 用 Swift 寫成，沒有任何第三方套件

## 安裝

需要 macOS 13 以上，Apple 晶片和 Intel 都能用。

1. 到 [Releases](https://github.com/Reyes-Lee/Pastemunk/releases/latest) 下載 `Pastemunk-1.0.zip`，按兩下解壓縮。
2. 把 **Pastemunk** 拖到「應用程式」資料夾，再按兩下打開。

### 第一次開啟會看到安全警告

macOS 會警告無法驗證這個 App。這是因為 Pastemunk 沒有加入 Apple 的付費開發者計畫，所以沒有經過 Apple 公證，也就是 Apple 沒有檢查過它。確定是從這個頁面下載的話，可以這樣放行（只需要做一次）：

1. 關掉警告，不要選「丟到垃圾桶」。
2. 打開「系統設定 → 隱私權與安全性」，往下捲到「安全性」。
3. 在 Pastemunk 旁邊按「強制打開」，再確認一次。

不需要關閉 Mac 的任何安全設定，詳細說明見 [Apple 支援](https://support.apple.com/zh-tw/102445)。不放心的話，也可以[自己編譯](#自己編譯)。

*Not notarized by Apple: on first launch, dismiss the warning, then go to System Settings → Privacy & Security and click "Open Anyway".*

### 第一次設定

第一次開啟時會跳出設定視窗：

1. **截圖存放位置**：選「圖片／Screenshots」或其他資料夾。這會更改 macOS 的截圖設定，可以隨時還原。沒設定的話，截圖不會收進歷史。
2. **截完立刻存檔**：關掉右下角的浮動縮圖。開著縮圖時，macOS 要等約 5 秒才存檔。
3. **輔助使用權限**：用來替你按下 `⌘V`。沒開也能用，只是選完要自己按 `⌘V`。

> 更新或重新編譯後，macOS 會把它當成新的 App。如果自動貼上失效，到「系統設定 → 隱私權與安全性 → 輔助使用」移除 Pastemunk 再重新加入。

## 隱私

- 歷史只存在你的電腦上（`~/Library/Application Support/Pastemunk`），資料夾只有你的帳號能讀，但**沒有加密**。
- 程式不會連線到網路。
- 有標記為機密的內容（多數密碼管理程式會標）不會記錄；從一般文字裡複製的密碼會。
- 選單列可以暫停記錄或清除歷史。清除歷史不會刪除截圖資料夾裡的原始檔。

## 自己編譯

需要 Xcode 或 Command Line Tools（`xcode-select --install`）。

```bash
git clone https://github.com/Reyes-Lee/Pastemunk.git
cd Pastemunk
./build.sh
mkdir -p ~/Applications && cp -R build/Pastemunk.app ~/Applications/
open ~/Applications/Pastemunk.app
```

`./test.sh` 執行測試，`./package.sh` 打包成壓縮檔。

測試使用獨立的剪貼簿和暫存資料夾，不會動到你的資料。目前在 macOS 15.6、Apple 晶片、Swift 5.8 上測試過；Intel 版只透過 Rosetta 測試，還沒在真正的 Intel Mac 上試過。

| 檔案 | 內容 |
|---|---|
| `Sources/ClipStore.swift` | 歷史的儲存與寫回剪貼簿 |
| `Sources/PasteboardMonitor.swift` | 偵測剪貼簿變更 |
| `Sources/Screenshots.swift` | 截圖設定與資料夾監看 |
| `Sources/HistoryPanel.swift` | 歷史面板 |
| `Sources/HotKeys.swift`、`Paster.swift` | 全域快捷鍵與自動貼上 |

## 授權

[MIT](LICENSE)
