import SwiftUI
import CoreLocation

struct HomeView: View {
    @EnvironmentObject var monitor: HomeMonitor
    @EnvironmentObject var settings: AppSettings

    private var floorStatusText: String {
        if !settings.barometerEnabled { return "已停用（只靠藍牙）" }
        if !monitor.barometerAvailable { return "氣壓計不可用（只靠藍牙）" }
        return monitor.floorConfirmed ? "已確認（達 \(Int(settings.floorHeightThreshold)) m）" : "未確認（門檻 \(Int(settings.floorHeightThreshold)) m）"
    }

    var body: some View {
        NavigationStack {
            List {
                Section("狀態") {
                    LabeledContent("監測", value: monitor.isMonitoring ? "進行中" : "未啟動")
                    LabeledContent("音響訊號", value: monitor.lastRSSI.map { "\($0) dBm" } ?? "—")
                    LabeledContent("最佳訊號", value: monitor.bestRSSI.map { "\($0) dBm" } ?? "—")
                    LabeledContent("門檻", value: "\(Int(settings.rssiThreshold)) dBm 持續 5 秒")
                    LabeledContent("相對高度上升", value: monitor.altitudeDelta.map { String(format: "%.1f m", $0) } ?? "—")
                    LabeledContent("樓層確認", value: floorStatusText)
                    if let t = monitor.lastTriggeredAt {
                        LabeledContent("上次觸發", value: t.formatted(date: .omitted, time: .standard))
                    }
                    Text(monitor.statusText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section {
                    if monitor.isMonitoring {
                        Button("停止監測", role: .destructive) { monitor.stop() }
                    } else {
                        Button("開始監測") { monitor.start() }
                    }
                    Button("寄測試觸發信") { monitor.testSend() }
                }
                Section("防凍結說明") {
                    Text("iOS 不允許任何 App 保證不被凍結。這個工具使用藍牙與定位兩個系統背景模式：進入住家範圍時系統會喚醒 App，掃描在手機端本地完成，不依賴 Muse App 是否在線。請勿從多工畫面滑掉本 App，否則系統不會再喚醒它。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("到家偵測")
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @State private var passwordField = ""
    @State private var locating = false
    @State private var locateMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("觸發信寄送（iCloud）") {
                    TextField("你的 iCloud 信箱", text: $settings.icloudEmail)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                    SecureField("App 專用密碼", text: $passwordField)
                        .onChange(of: passwordField) { settings.appSpecificPassword = passwordField }
                    Text("到家觸發信會用你的 iCloud 信箱寄出，需要 App 專用密碼：在 appleid.apple.com → 登入與安全性 → App 專用密碼產生。密碼只存在手機 Keychain。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("音響偵測") {
                    TextField("音響名稱關鍵字", text: $settings.speakerNameKeyword)
                    HStack {
                        Text("訊號門檻")
                        Slider(value: $settings.rssiThreshold, in: -90...(-50), step: 1)
                        Text("\(Int(settings.rssiThreshold)) dBm")
                            .monospacedDigit()
                    }
                    TextField("觸發信收件者", text: $settings.triggerEmail)
                        .textInputAutocapitalization(.never)
                    TextField("觸發信主旨", text: $settings.triggerSubject)
                }
                Section("樓層確認（氣壓計）") {
                    Toggle("啟用氣壓計樓層確認", isOn: $settings.barometerEnabled)
                    HStack {
                        Text("上升門檻")
                        Slider(value: $settings.floorHeightThreshold, in: 10...60, step: 1)
                        Text("\(Int(settings.floorHeightThreshold)) m")
                            .monospacedDigit()
                    }
                    Text("進入住家範圍後，相對高度上升達門檻即確認已到樓層（1→13 樓約 36 m，預設 33 m 留誤差）。氣壓計是加分確認：停用或不可用時只靠藍牙；藍牙連續達標滿 60 秒也可觸發，不會卡住。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("住家位置") {
                    LabeledContent("緯度", value: settings.homeLatitude == 0 ? "未設定" : String(format: "%.6f", settings.homeLatitude))
                    LabeledContent("經度", value: settings.homeLongitude == 0 ? "未設定" : String(format: "%.6f", settings.homeLongitude))
                    HStack {
                        Text("範圍半徑")
                        Slider(value: $settings.homeRadius, in: 10...200, step: 5)
                        Text("\(Int(settings.homeRadius)) m").monospacedDigit()
                    }
                    Button(locating ? "定位中…" : "用目前位置設定住家") {
                        locating = true
                        OneShotLocator.shared.locate { coord, error in
                            locating = false
                            if let coord {
                                settings.homeLatitude = coord.latitude
                                settings.homeLongitude = coord.longitude
                                locateMessage = "已設定住家位置"
                            } else {
                                locateMessage = error ?? "定位失敗"
                            }
                        }
                    }
                    if let locateMessage {
                        Text(locateMessage).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("設定")
            .onAppear { passwordField = settings.appSpecificPassword }
        }
    }
}

/// 一次性定位（設定住家位置用）。
final class OneShotLocator: NSObject, CLLocationManagerDelegate {
    static let shared = OneShotLocator()
    private let manager = CLLocationManager()
    private var completion: ((CLLocationCoordinate2D?, String?) -> Void)?

    func locate(completion: @escaping (CLLocationCoordinate2D?, String?) -> Void) {
        self.completion = completion
        manager.delegate = self
        manager.requestWhenInUseAuthorization()
        manager.requestLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        completion?(locations.first?.coordinate, nil)
        completion = nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        completion?(nil, error.localizedDescription)
        completion = nil
    }
}
