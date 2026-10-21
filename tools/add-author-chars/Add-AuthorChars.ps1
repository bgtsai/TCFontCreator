# 作者保留清單加字工具
# 版本：v1.0
# 作用：把「新增文字.txt」裡的字加進 GitHub 上 bgtsai/TCFontCreator 的 main/datas/UsedChar_Author.txt
# 用法：雙擊「加字.bat」。參數：-DryRun 只比對不寫入（測試用）；-NoPause 結束不暫停
# 說明：見同資料夾 README.md

param(
    [switch]$DryRun,
    [switch]$NoPause
)

$ErrorActionPreference = 'Stop'
$Version = 'v1.0'
$Repo = 'bgtsai/TCFontCreator'
$AuthorPath = 'main/datas/UsedChar_Author.txt'
# 只拿來比對、不會修改的其他保留清單（使用者自己的 UsedChar_Custom.txt 不比對）
$OtherLists = [ordered]@{
    'main/datas/UsedChar.txt'           = '常用漢字表'
    'main/datas/UsedChar_JP.txt'        = '日本常用漢字表'
    'main/datas/UsedChar_JP_Jinmei.txt' = '日本人名用漢字表'
    'main/datas/UsedChar_KR.txt'        = '韓文音節表'
}
$FontRepo = 'bgtsai/TC-JetBrainsMapleMono'
$FontWorkflow = 'fuse_tc_font.yaml'
$TokenFile = Join-Path $PSScriptRoot 'token.txt'
$InputFile = Join-Path $PSScriptRoot '新增文字.txt'
$InputTemplate = @'
# 把要加進作者保留清單的字寫在下面（# 開頭的行是註解）。
# 一行一個字、或一整串連在一起都可以；空白、標點、英數字會自動略過。
# 加入成功後，這個檔案會被清空回這段說明。

'@

function Finish([int]$code) {
    if (-not $NoPause) { Write-Host ''; Read-Host '按 Enter 關閉' | Out-Null }
    exit $code
}

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ProgressPreference = 'SilentlyContinue'

# 通用重試：逾時 30 秒，遞增退避 5/15/30/60 秒，共 5 次；401/403/404/409/422 重試沒用，直接丟出
function Invoke-Retry([string]$desc, [scriptblock]$action) {
    $delays = @(5, 15, 30, 60)
    for ($i = 1; $i -le 5; $i++) {
        try { return & $action }
        catch {
            if ($_.Exception.Message -match '\((401|403|404|409|422)\)') { throw }
            if ($i -eq 5) { throw "$desc 失敗（重試 5 次）：$($_.Exception.Message)" }
            $d = $delays[$i - 1]
            Write-Host "  ⚠ $desc 第 $i 次失敗，$d 秒後重試：$($_.Exception.Message)" -ForegroundColor Yellow
            Start-Sleep -Seconds $d
        }
    }
}

# 把文字拆成「字」：用 text element，罕用字（擴充區，UTF-16 佔兩格）也算一個字
function Get-Chars([string]$text) {
    $list = New-Object System.Collections.Generic.List[string]
    $e = [System.Globalization.StringInfo]::GetTextElementEnumerator($text)
    while ($e.MoveNext()) { $list.Add([string]$e.Current) }
    return , $list
}

# 讀保留清單內容：每行去掉 # 之後的註解，留下的字放進集合
function Get-ListSet([string]$text) {
    $set = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($line in ($text -split "`r?`n")) {
        $s = ($line -split '#', 2)[0].Trim()
        if ($s) { [void]$set.Add($s) }
    }
    return , $set
}

try {
    Write-Host "== 作者保留清單加字工具 $Version ==" -ForegroundColor Cyan
    if ($DryRun) { Write-Host '（測試模式：只比對，不寫入 GitHub）' -ForegroundColor Yellow }

    # 1. 讀 token 與新增文字
    if (-not (Test-Path $TokenFile)) { throw "找不到 token.txt（應放在 $PSScriptRoot）" }
    $token = ((Get-Content $TokenFile -Raw -Encoding UTF8) -replace '\s', '')
    if (-not $token -and $env:GITHUB_TOKEN) { $token = $env:GITHUB_TOKEN }  # 測試用
    if (-not $token) { throw 'token.txt 是空的，請先貼上 GitHub token（權限見 README.md）' }
    if (-not (Test-Path $InputFile)) { throw "找不到 新增文字.txt（應放在 $PSScriptRoot）" }

    $want = New-Object System.Collections.Generic.List[string]
    $skippedOther = New-Object System.Collections.Generic.List[string]
    foreach ($line in (Get-Content $InputFile -Encoding UTF8)) {
        if ($line.TrimStart().StartsWith('#')) { continue }
        foreach ($ch in (Get-Chars $line)) {
            if ($ch -match '^\s+$') { continue }
            # 只收文字（字母類 L*，含漢字、假名、諺文）；標點、符號、數字、英文略過
            $cat = [System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch, 0)
            $isLetter = $cat -in @('UppercaseLetter', 'LowercaseLetter', 'TitlecaseLetter', 'ModifierLetter', 'OtherLetter')
            if (-not $isLetter -or [int][char]$ch[0] -lt 0x80) { if (-not $skippedOther.Contains($ch)) { $skippedOther.Add($ch) }; continue }
            if (-not $want.Contains($ch)) { $want.Add($ch) }
        }
    }
    if ($skippedOther.Count) { Write-Host "  略過非文字：$($skippedOther -join ' ')" -ForegroundColor DarkGray }
    if ($want.Count -eq 0) { Write-Host '新增文字.txt 裡沒有要加的字。' -ForegroundColor Yellow; Finish 0 }
    Write-Host "  要加的字（$($want.Count)）：$($want -join '')"

    $headers = @{ 'User-Agent' = 'AddAuthorChars'; 'Authorization' = "Bearer $token"; 'Accept' = 'application/vnd.github+json' }
    $api = "https://api.github.com/repos/$Repo/contents"
    $rawHeaders = $headers.Clone(); $rawHeaders['Accept'] = 'application/vnd.github.raw'

    # 2. 讀其他保留清單（只比對）
    Write-Host '[1/3] 讀取其他保留清單...'
    $inOther = [ordered]@{}
    foreach ($p in $OtherLists.Keys) {
        $raw = Invoke-Retry "讀取 $p" {
            Invoke-RestMethod -Uri "$api/$p`?ref=main" -TimeoutSec 30 -Headers $rawHeaders
        }
        $set = Get-ListSet ([string]$raw)
        foreach ($ch in $want) { if (-not $inOther.Contains($ch) -and $set.Contains($ch)) { $inOther[$ch] = $OtherLists[$p] } }
    }

    # 3. 讀作者清單 → 合併 → 寫回（遇到推送衝突就重抓再合併，最多 3 次）
    $added = @(); $inAuthor = @()
    for ($round = 1; $round -le 3; $round++) {
        Write-Host '[2/3] 讀取作者保留清單...'
        $f = Invoke-Retry '讀取作者清單' { Invoke-RestMethod -Uri "$api/$AuthorPath`?ref=main" -TimeoutSec 30 -Headers $headers }
        $text = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($f.content -replace '\s', '')))
        $authorSet = Get-ListSet $text
        $added = @($want | Where-Object { -not $authorSet.Contains($_) -and -not $inOther.Contains($_) })
        $inAuthor = @($want | Where-Object { $authorSet.Contains($_) })

        if ($added.Count -eq 0) { break }
        if ($DryRun) { break }

        Write-Host '[3/3] 寫回 GitHub...'
        $newText = $text
        if ($newText -and -not $newText.EndsWith("`n")) { $newText += "`n" }
        $newText += ($added -join "`n") + "`n"
        $stamp = [TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([DateTime]::UtcNow, 'Taipei Standard Time').ToString('yyyy-MM-dd HH:mm')
        $body = @{
            message = "作者保留清單新增：$($added -join '')（$stamp 台北時間，Add-AuthorChars $Version）"
            content = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($newText))
            sha     = $f.sha
            branch  = 'main'
        } | ConvertTo-Json -Compress
        try {
            $res = Invoke-Retry '寫回作者清單' {
                Invoke-RestMethod -Method Put -Uri "$api/$AuthorPath" -TimeoutSec 30 -Headers $headers -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body))
            }
            Write-Host "  ✓ 已推送，commit $($res.commit.sha.Substring(0, 7))" -ForegroundColor Green
            break
        } catch {
            if ($_.Exception.Message -match '\((409|422)\)' -and $round -lt 3) {
                Write-Host "  ⚠ 檔案剛被別處修改，重新讀取後再合併（第 $round 次）" -ForegroundColor Yellow
                continue
            }
            throw
        }
    }

    # 4. 結果
    Write-Host ''
    if ($added.Count) { Write-Host ("{0}：{1}" -f $(if ($DryRun) { '會加入' } else { '已加入' }), ($added -join '')) -ForegroundColor Green }
    if ($inAuthor.Count) { Write-Host "已在作者清單、略過：$($inAuthor -join '')" }
    foreach ($k in $inOther.Keys) { Write-Host "已在$($inOther[$k])、略過：$k" }
    # 測試用：結果寫成 JSON，方便自動驗證（不比對中文輸出）
    @{ added = $added; inAuthor = $inAuthor; inOther = @($inOther.Keys); skipped = @($skippedOther) } | ConvertTo-Json | Set-Content (Join-Path $env:TEMP 'add_author_chars_result.json') -Encoding UTF8

    if ($DryRun) { Finish 0 }
    # 全部處理完（加入或確認已存在）才清空輸入檔
    Set-Content -Path $InputFile -Value $InputTemplate -Encoding UTF8 -NoNewline
    Write-Host '新增文字.txt 已清空。'

    # 5. 詢問是否觸發字型重新轉換
    if ($added.Count -and -not $NoPause) {
        Write-Host ''
        $ans = Read-Host '要觸發 TC-JetBrainsMapleMono 重新轉換 latest，讓字型立刻帶上新字嗎？(y/N)'
        if ($ans -match '^[yY]') {
            $dispatch = @{ ref = 'main'; inputs = @{ force = 'true' } } | ConvertTo-Json -Compress
            Invoke-Retry '觸發重新轉換' {
                Invoke-RestMethod -Method Post -Uri "https://api.github.com/repos/$FontRepo/actions/workflows/$FontWorkflow/dispatches" -TimeoutSec 30 -Headers $headers -ContentType 'application/json' -Body $dispatch
            } | Out-Null
            Write-Host "  ✓ 已觸發。進度：https://github.com/$FontRepo/actions" -ForegroundColor Green
        }
    }
    Finish 0
} catch {
    Write-Host ''
    $msg = $_.Exception.Message
    if ($msg -match '\(401\)') { $msg += '（token 無效或已過期）' }
    elseif ($msg -match '\((403|404)\)') { $msg += '（token 權限不足，或沒有授權這個 repo；權限清單見 README.md）' }
    Write-Host "錯誤：$msg" -ForegroundColor Red
    Write-Host '新增文字.txt 沒有被清空，修正後可以直接重跑。'
    Finish 1
}
