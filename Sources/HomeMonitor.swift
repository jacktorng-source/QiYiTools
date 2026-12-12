import Foundation
import UIKit
import CoreBluetooth
import CoreLocation
import CoreMotion
import UserNotifications

/// 到家偵測：住家 geofence 喚醒 App → 背景 BLE 掃描 Harman Kardon →
/// RSSI 達門檻持續 5 秒 → 寄出觸發信（沿用既有郵件自動化）並發本機通知。
///
/// 樓層確認（氣壓計）：進住家範圍時以當下相對高度為基準，CMAltimeter 追蹤
/// 相對高度上升；上升達門檻（預設 33 m，約 1→13 樓）即 floorConfirmed。
/// 觸發條件 = 藍牙名稱比對且 RSSI 達門檻持續 5 秒，並且
/// （floorConfirmed 或氣壓計停用/不可用或藍牙連續達標滿 60 秒）。
/// 氣壓計是加分確認，不會成為卡住觸發的單點故障（例如監測啟動時人已在家、
/// 相對高度不會上升時，靠藍牙連續達標 60 秒仍可觸發）。
///
/// 防凍結說明：iOS 不允許任何 App 保證不被凍結。本工具用兩個系統背景模式
/// （bluetooth-central、location）讓系統在事件發生時喚醒 App，
/// 掃描在手機端本地執行，不依賴 Muse App 的連線通道。
@MainActor
final class HomeMonitor: NSObject, ObservableObject {
    @Published var isMonitoring = false
    @Published var lastRSSI: Int?
    @Published var bestRSSI: Int?
    @Published var statusText = "尚未啟動"
    @Published var lastTriggeredAt: Date?
    /// 目前相對高度（公尺，CMAltimeter 讀數；基準見 baselineAltitude）。
    @Published var relativeAltitude: Double?
    /// 相對高度相對基準的上升量（公尺）。
    @Published var altitudeDelta: Double?
    @Published var floorConfirmed = false
    @Published var barometerAvailable = CMAltimeter.isRelativeAltitudeAvailable()

    private var central: CBCentralManager?
    private var locationManager: CLLocationManager?
    private let altimeter = CMAltimeter()
    private var baselineAltitude: Double?
    private var altimeterRunning = false
    private weak var settings: AppSettings?

    private var aboveThresholdSince: Date?
    private var lastTriggerDate: Date?
    private let triggerCooldown: TimeInterval = 10 * 60

    func configure(settings: AppSettings) {
        self.settings = settings
    }

    func start() {
        guard let settings else { return }
        if central == nil {
            central = CBCentralManager(delegate: self, queue: nil,
                                       options: [CBCentralManagerOptionRestoreIdentifierKey: "com.qiyi.tools.ble"])
        }
        if locationManager == nil {
            let lm = CLLocationManager()
            lm.delegate = self
            lm.allowsBackgroundLocationUpdates = true
            lm.pausesLocationUpdatesAutomatically = false
            locationManager = lm
        }
        locationManager?.requestAlwaysAuthorization()
        startRegionMonitoring(settings: settings)
        startScanning()
        startAltimeter()
        isMonitoring = true
        statusText = "監測中：等待進入住家範圍或掃描到音響"
    }

    func stop() {
        central?.stopScan()
        stopAltimeter()
        if let lm = locationManager {
            for region in lm.monitoredRegions { lm.stopMonitoring(for: region) }
        }
        isMonitoring = false
        statusText = "已停止"
    }

    // MARK: - 氣壓計樓層確認

    private func startAltimeter() {
        guard let settings, settings.barometerEnabled else {
            barometerAvailable = CMAltimeter.isRelativeAltitudeAvailable()
            return
        }
        barometerAvailable = CMAltimeter.isRelativeAltitudeAvailable()
        guard barometerAvailable, !altimeterRunning else { return }
        altimeterRunning = true
        altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
            guard let self, let data else { return }
            Task { @MainActor in
                self.handleAltitude(data.relativeAltitude.doubleValue)
            }
        }
    }

    private func stopAltimeter() {
        altimeter.stopRelativeAltitudeUpdates()
        altimeterRunning = false
    }

    private func handleAltitude(_ altitude: Double) {
        relativeAltitude = altitude
        if baselineAltitude == nil { baselineAltitude = altitude }
        guard let baseline = baselineAltitude, let settings else { return }
        let delta = altitude - baseline
        altitudeDelta = delta
        if settings.barometerEnabled, !floorConfirmed, delta >= settings.floorHeightThreshold {
            floorConfirmed = true
            statusText = "樓層已確認（相對高度上升 \(String(format: "%.1f", delta)) m）"
        }
    }

    /// 進住家範圍時重置基準：以當下相對高度為 1 樓基準，重新累計上升量。
    private func resetAltitudeBaseline() {
        floorConfirmed = false
        baselineAltitude = relativeAltitude
        altitudeDelta = relativeAltitude == nil ? nil : 0
    }

    private func startScanning() {
        guard let central, central.state == .poweredOn else { return }
        // 背景掃描必須指定 service UUID 才能在背景被喚醒；音響廣播不一定帶標準 service，
        // 因此前景掃描全部，背景靠 geofence 喚醒後在短暫背景時間內掃描。
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    private func startRegionMonitoring(settings: AppSettings) {
        guard settings.homeLatitude != 0, settings.homeLongitude != 0 else {
            statusText = "尚未設定住家位置（設定頁可一鍵定位）"
            return
        }
        let center = CLLocationCoordinate2D(latitude: settings.homeLatitude,
                                            longitude: settings.homeLongitude)
        let region = CLCircularRegion(center: center, radius: settings.homeRadius,
                                      identifier: "home")
        region.notifyOnEntry = true
        region.notifyOnExit = true
        locationManager?.startMonitoring(for: region)
        locationManager?.startMonitoringSignificantLocationChanges()
    }

    private func handleRSSI(_ rssi: Int, name: String) {
        guard let settings else { return }
        lastRSSI = rssi
        bestRSSI = max(bestRSSI ?? rssi, rssi)
        if Double(rssi) >= settings.rssiThreshold {
            if aboveThresholdSince == nil { aboveThresholdSince = Date() }
            let sustained = Date().timeIntervalSince(aboveThresholdSince ?? Date())
            // 樓層條件：已確認樓層、氣壓計停用/不可用、或藍牙連續達標滿 60 秒（備援）。
            let floorOK = floorConfirmed || !settings.barometerEnabled || !barometerAvailable || sustained >= 60
            if sustained >= 5, floorOK {
                triggerArrival()
            } else if sustained >= 5 {
                let deltaText = altitudeDelta.map { String(format: "%.1f", $0) } ?? "—"
                statusText = "訊號達標（\(rssi) dBm），等待樓層確認（已上升 \(deltaText) m／門檻 \(Int(settings.floorHeightThreshold)) m，連續達標 60 秒亦可觸發）"
            } else {
                statusText = "訊號達標（\(rssi) dBm），持續確認中…"
            }
        } else {
            aboveThresholdSince = nil
            statusText = "已掃描到 \(name)（\(rssi) dBm），未達門檻 \(Int(settings.rssiThreshold)) dBm"
        }
    }

    func testSend() {
        guard let settings else { return }
        statusText = "正在寄測試觸發信…"
        Task {
            let config = SMTPClient.Config(username: settings.icloudEmail,
                                           password: settings.appSpecificPassword,
                                           from: settings.icloudEmail)
            do {
                try await SMTPClient.send(config: config,
                                          to: settings.triggerEmail,
                                          subject: settings.triggerSubject,
                                          body: "七億小工具測試觸發信。")
                statusText = "測試信已寄出，音響應開始播放"
            } catch {
                statusText = "測試信寄出失敗：\(error.localizedDescription)"
            }
        }
    }

    private func triggerArrival() {
        guard let settings else { return }
        if let last = lastTriggerDate, Date().timeIntervalSince(last) < triggerCooldown { return }
        lastTriggerDate = Date()
        lastTriggeredAt = Date()
        statusText = "已判定回到房間，正在觸發播放…"
        NotificationManager.shared.post(title: "到家了", body: "已偵測到音響訊號，正在觸發播放。")
        Task {
            let config = SMTPClient.Config(username: settings.icloudEmail,
                                           password: settings.appSpecificPassword,
                                           from: settings.icloudEmail)
            do {
                try await SMTPClient.send(config: config,
                                          to: settings.triggerEmail,
                                          subject: settings.triggerSubject,
                                          body: "七億小工具偵測到你已回到房間（音響訊號 \(lastRSSI ?? 0) dBm），觸發播放。")
                statusText = "觸發信已寄出，音響應開始播放"
            } catch {
                statusText = "觸發信寄出失敗：\(error.localizedDescription)"
                NotificationManager.shared.post(title: "觸發失敗", body: error.localizedDescription)
            }
        }
    }
}

extension HomeMonitor: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            if central.state == .poweredOn, self.isMonitoring {
                self.startScanning()
            } else if central.state != .poweredOn {
                self.statusText = "藍牙未開啟或未授權"
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    willRestoreState dict: [String: Any]) {
        Task { @MainActor in
            self.isMonitoring = true
            self.statusText = "已由系統喚醒，恢復掃描"
            self.startAltimeter()
            self.startScanning()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any],
                                    rssi RSSI: NSNumber) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        Task { @MainActor in
            guard let settings = self.settings,
                  name.localizedCaseInsensitiveContains(settings.speakerNameKeyword) else { return }
            self.handleRSSI(RSSI.intValue, name: name)
        }
    }
}

extension HomeMonitor: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        Task { @MainActor in
            self.statusText = "已進入住家範圍，開始掃描音響"
            self.bestRSSI = nil
            self.aboveThresholdSince = nil
            self.startAltimeter()
            self.resetAltitudeBaseline()
            self.startScanning()
            // 背景時間有限，請求延長背景執行
            var taskID: UIBackgroundTaskIdentifier = .invalid
            taskID = UIApplication.shared.beginBackgroundTask(withName: "homeScan") {
                UIApplication.shared.endBackgroundTask(taskID)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) {
                UIApplication.shared.endBackgroundTask(taskID)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        Task { @MainActor in
            self.statusText = "已離開住家範圍"
            self.aboveThresholdSince = nil
            self.lastTriggerDate = nil
            self.floorConfirmed = false
            self.baselineAltitude = nil
            self.altitudeDelta = nil
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if manager.authorizationStatus == .authorizedAlways, let settings = self.settings {
                self.startRegionMonitoring(settings: settings)
            }
        }
    }
}

enum NotificationManager {
    static let shared = NotificationManagerImpl()
}

final class NotificationManagerImpl {
    func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func post(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString,
                                            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
