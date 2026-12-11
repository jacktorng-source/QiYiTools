# 七億小工具（QiYiTools）

自己用的 iOS 工具 App，兩個功能：

1. **與七億聊天**：不用打開 Muse App，在這個 App 裡直接傳訊息。
   通道是郵件橋接——App 用你的 iCloud 信箱把訊息寄到七億的 Muse Mail 信箱，
   七億回覆後 App 再從你的收件匣讀回來顯示。回覆不是即時的，
   通常在幾分鐘內（背景重新整理由 iOS 排程）。
2. **到家偵測（防凍結）**：住家 geofence 喚醒 App → 本地掃描 Harman Kardon 藍牙訊號 →
   RSSI ≥ 門檻（預設 -75 dBm）持續 5 秒 → 自動寄出「打開音響」觸發信，
   沿用你既有的郵件自動化播放音樂。掃描在手機端執行，不依賴 Muse App 連線通道。

## 防凍結的真相

iOS 不允許任何 App 保證不被凍結或常駐。這個 App 用三個系統背景模式
（bluetooth-central、location、fetch）讓系統在事件發生時喚醒它：
進住家範圍會喚醒、藍牙事件會喚醒、背景重新整理會喚醒。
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

1. 在 Muse App 完成 Muse Mail 設定，取得七億的信箱地址。
2. 到 appleid.apple.com 產生「App 專用密碼」。
3. 打開本 App → 設定：填 iCloud 信箱、App 專用密碼、七億的信箱。
4. 在家時按「用目前位置設定住家」，半徑維持 30 m。
5. 到「到家偵測」按開始監測，允許定位「永遠」、藍牙與通知權限。

## 已知限制

- 聊天回覆延遲：郵件橋接 + iOS 背景排程，延遲約 1–15 分鐘；打開 App 按重新整理可立即收取。
- iCloud SMTP 用 465 隱含 TLS。若寄信失敗，改用支援 STARTTLS 的 SMTP 函式庫連 587。
- IMAP 內文解析為簡化版：複雜的 HTML 信件可能顯示不完整，純文字回覆最可靠。
- 藍牙背景掃描：iOS 背景掃描只認有 service UUID 的廣播；本 App 靠 geofence 喚醒後的短暫背景時間掃描，
  若音響廣播不帶名稱關鍵字，請在設定調整「音響名稱關鍵字」。
