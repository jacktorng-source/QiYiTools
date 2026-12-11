# 七億小工具（QiYiTools）

自己用的 iOS 工具 App，功能是到家偵測：

**到家偵測（防凍結）**：住家 geofence 喚醒 App → 本地掃描 Harman Kardon 藍牙訊號 →
RSSI ≥ 門檻（預設 -75 dBm）持續 5 秒 → 自動寄出「打開音響」觸發信，
沿用你既有的郵件自動化播放音樂。掃描在手機端執行，不依賴 Muse App 連線通道，
手機鎖定時也能被系統喚醒執行。觸發信由你的 iCloud 信箱寄出，
因此仍需要在設定頁填 iCloud 信箱與 App 專用密碼（只存手機 Keychain）。

（v1.1 起移除聊天功能：聊天改回 Muse App。）

## 氣壓計樓層確認

GPS 海拔誤差（±10–30 m）分不出樓層，改用 iPhone 氣壓計的相對高度（精度約 ±1 m）：
進入住家範圍時以當下相對高度為基準，之後相對高度上升達門檻（預設 33 m，
1→13 樓約 36 m 留誤差，設定頁可調 10–60 m）即確認已到樓層。
觸發條件 = 藍牙名稱比對 Harman kardon 且 RSSI 達門檻持續 5 秒，並且
（樓層已確認 或 氣壓計停用/不可用 或 藍牙連續達標滿 60 秒）。
氣壓計是加分確認、不是單點故障：若監測啟動時人已在家（相對高度不會上升），
藍牙連續達標 60 秒仍可觸發。設定頁可停用氣壓計確認，改為只靠藍牙。
限制：相對高度是相對值而非絕對海拔，基準以進入住家範圍當下為準；
天氣氣壓變化會造成數公尺漂移，門檻已留誤差。

## 防凍結的真相

iOS 不允許任何 App 保證不被凍結或常駐。這個 App 用兩個系統背景模式
（bluetooth-central、location）讓系統在事件發生時喚醒它：
進住家範圍會喚醒、藍牙事件會喚醒。
實務上這能解決「Muse App 被凍結導致掃描失敗」的問題，因為掃描改在本 App 本地跑。
注意：從多工畫面滑掉 App 後，系統不會再喚醒它，請不要滑掉。

## 打包與安裝（側載，不上架）

需要：GitHub 帳號（免費，用雲端 Mac 編譯）、AltStore 或 SideStore、你的 Apple ID。

1. 把這個資料夾推到你的 GitHub repo（或在 repo 頁面手動觸發 Actions）。
2. Actions → 「Build unsigned IPA」跑完後下載 `QiYiTools-ipa` 產物，解壓得到 `QiYiTools.ipa`。
3. 電腦裝 AltServer、手機裝 AltStore（altstore.io），用你的 Apple ID 登入。
4. AltStore → My Apps → + → 選 `QiYiTools.ipa` 安裝。
5. 免費 Apple ID 簽名有效期 7 天，AltStore 會在背景自動續簽（手機與電腦需在同一 Wi-Fi 或用 SideStore 的 VPN 續簽）。

有 Mac 的話也可以：`brew install xcodegen && xcodegen generate` 後用 Xcode 開啟專案直接執行。

## 首次設定

1. 到 appleid.apple.com 產生「App 專用密碼」。
2. 打開本 App → 設定：填 iCloud 信箱與 App 專用密碼（觸發信寄送用）。
3. 在家時按「用目前位置設定住家」，範圍半徑預設 15 m（可在設定頁調整）。
4. 到「到家偵測」按開始監測，允許定位「永遠」、藍牙與通知權限。

## 已知限制

- iCloud SMTP 用 465 隱含 TLS。若寄信失敗，改用支援 STARTTLS 的 SMTP 函式庫連 587。
- 藍牙背景掃描：iOS 背景掃描只認有 service UUID 的廣播；本 App 靠 geofence 喚醒後的短暫背景時間掃描，
  若音響廣播不帶名稱關鍵字，請在設定調整「音響名稱關鍵字」。
- 住家半徑太小（例如 15 m）時，GPS 誤差可能使觸發變晚或漏觸發；若常漏觸發，可把半徑調大。
