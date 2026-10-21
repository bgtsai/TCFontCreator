# 作者保留清單加字工具（個人用）

把字加進 [`main/datas/UsedChar_Author.txt`](../../main/datas/UsedChar_Author.txt)（作者維護的保留字清單）的小工具，不用開網頁編輯。Windows 10／11，雙擊執行。

## 檔案

| 檔案 | 用途 |
|---|---|
| `加字.bat` | 雙擊執行 |
| `Add-AuthorChars.ps1` | 工具本體（版本號在檔案開頭，執行時也會顯示） |
| `token.txt` | 放 GitHub token（一開始是空的）。**只存在自己電腦上，不要上傳、不要分享** |
| `新增文字.txt` | 寫要加的字（UTF-8，用記事本打開直接打字） |

整個 `tools/add-author-chars` 資料夾下載到電腦上任一位置，四個檔案放在一起即可。

## 使用步驟

1. 第一次使用：建立 token（見下一節），貼進 `token.txt` 存檔。
2. 用記事本打開 `新增文字.txt`，在說明註解下面寫要加的字：一行一個、或一整串連在一起都可以。存檔。
3. 雙擊 `加字.bat`。
4. 畫面會列出：
   - **已加入**：這次新加進作者清單的字
   - **已在作者清單、略過**：清單裡本來就有
   - **已在常用漢字表／日本常用漢字表／日本人名用漢字表／韓文音節表、略過**：其他保留清單已經保留了，不用重複加
   - **略過非文字**：空白、標點、英數字等
5. 成功後 `新增文字.txt` 會被清空回說明註解；失敗時保留原內容，修正後直接重跑。
6. 有新字加入時，工具會問「要觸發 TC-JetBrainsMapleMono 重新轉換 latest 嗎？」輸入 `y` 就觸發（字型約數十分鐘後更新），直接按 Enter 則不觸發。

## 建立 token（fine-grained personal access token）

GitHub → 右上頭像 → **Settings** → 左下 **Developer settings** → **Personal access tokens** → **Fine-grained tokens** → **Generate new token**：

| 欄位 | 設定 |
|---|---|
| Token name | 例如 `add-author-chars` |
| Expiration | 依需要（到期後重新產生、貼回 `token.txt`） |
| Resource owner | `bgtsai` |
| Repository access | **Only select repositories** → 勾選 `bgtsai/TCFontCreator` 和 `bgtsai/TC-JetBrainsMapleMono` |

**Repository permissions**（其他全部維持 No access）：

| 權限 | 等級 | 用途 |
|---|---|---|
| **Contents** | **Read and write** | 讀取各保留清單、寫回 `UsedChar_Author.txt`（必要） |
| **Actions** | **Read and write** | 觸發 TC-JetBrainsMapleMono 重新轉換（不用這個功能可以不開） |
| Metadata | Read-only | GitHub 自動加上的必要權限，無法取消 |

fine-grained token 的權限會套用到所有選取的 repo（兩個 repo 都會有 Contents 與 Actions 讀寫），這是 GitHub 的設計。如果只想讓 TC-JetBrainsMapleMono 有 Actions 權限，就要分成兩個 token，目前工具只讀一個 token，不支援分開。

## 錯誤訊息

| 訊息 | 原因 |
|---|---|
| token.txt 是空的 | 還沒貼 token |
| (401) | token 打錯、過期或被撤銷 |
| (403)／(404) | token 沒有勾選該 repo，或缺少上表的權限 |
| 檔案剛被別處修改，重新讀取後再合併 | 同一時間有別的修改推上去，工具會自動重抓再合併（最多 3 次） |

網路錯誤會自動重試 5 次（每次逾時 30 秒，間隔 5／15／30／60 秒）。

## 技術備註（給以後修改時參考）

- 走 GitHub REST API（Contents API）：讀檔取得 `sha`，寫回時帶 `sha`，遇到 409／422（檔案已變動）就重讀再合併。
- 字的切分用 .NET 的 text element，Unicode 擴充區的罕用字（UTF-16 佔兩個單位）也算一個字。只收字母類（Unicode 類別 L*：漢字、假名、諺文等），標點、符號、數字、ASCII 都略過。
- 比對的其他清單：`UsedChar.txt`、`UsedChar_JP.txt`、`UsedChar_JP_Jinmei.txt`、`UsedChar_KR.txt`。使用者自訂的 `UsedChar_Custom.txt` 不比對。
- commit 訊息格式：`作者保留清單新增：○○（YYYY-MM-DD HH:mm 台北時間，Add-AuthorChars vX.X）`。
- 觸發重新轉換：`POST /repos/bgtsai/TC-JetBrainsMapleMono/actions/workflows/fuse_tc_font.yaml/dispatches`，`inputs.force = true`。
- 測試：`-DryRun` 只比對不寫入，結果另存 `%TEMP%\add_author_chars_result.json`。`.github/workflows/test_add_author_chars.yml` 在 Windows runner 上用 `-DryRun` 測試。
