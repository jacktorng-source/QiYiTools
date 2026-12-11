import Foundation
import Security

/// App 設定。密碼類資料只存 Keychain，不進 UserDefaults。
final class AppSettings: ObservableObject {
    @Published var icloudEmail: String {
        didSet { UserDefaults.standard.set(icloudEmail, forKey: "icloudEmail") }
    }
    @Published var speakerNameKeyword: String {
        didSet { UserDefaults.standard.set(speakerNameKeyword, forKey: "speakerNameKeyword") }
    }
    @Published var rssiThreshold: Double {
        didSet { UserDefaults.standard.set(rssiThreshold, forKey: "rssiThreshold") }
    }
    @Published var homeLatitude: Double {
        didSet { UserDefaults.standard.set(homeLatitude, forKey: "homeLatitude") }
    }
    @Published var homeLongitude: Double {
        didSet { UserDefaults.standard.set(homeLongitude, forKey: "homeLongitude") }
    }
    @Published var homeRadius: Double {
        didSet { UserDefaults.standard.set(homeRadius, forKey: "homeRadius") }
    }
    /// 達標後寄出的觸發信收件者（沿用既有郵件自動化）
    @Published var triggerEmail: String {
        didSet { UserDefaults.standard.set(triggerEmail, forKey: "triggerEmail") }
    }
    @Published var triggerSubject: String {
        didSet { UserDefaults.standard.set(triggerSubject, forKey: "triggerSubject") }
    }
    /// 是否啟用氣壓計樓層確認（加分確認，可停用）。
    @Published var barometerEnabled: Bool {
        didSet { UserDefaults.standard.set(barometerEnabled, forKey: "barometerEnabled") }
    }
    /// 樓層確認門檻：相對高度上升達此公尺數視為已到 13 樓（1→13 樓約 36 m，預設 33 留誤差）。
    @Published var floorHeightThreshold: Double {
        didSet { UserDefaults.standard.set(floorHeightThreshold, forKey: "floorHeightThreshold") }
    }

    init() {
        let d = UserDefaults.standard
        icloudEmail = d.string(forKey: "icloudEmail") ?? ""
        speakerNameKeyword = d.string(forKey: "speakerNameKeyword") ?? "Harman"
        rssiThreshold = d.object(forKey: "rssiThreshold") as? Double ?? -75
        homeLatitude = d.object(forKey: "homeLatitude") as? Double ?? 0
        homeLongitude = d.object(forKey: "homeLongitude") as? Double ?? 0
        homeRadius = d.object(forKey: "homeRadius") as? Double ?? 15
        triggerEmail = d.string(forKey: "triggerEmail") ?? "jacktorng@icloud.com"
        triggerSubject = d.string(forKey: "triggerSubject") ?? "打開音響"
        barometerEnabled = d.object(forKey: "barometerEnabled") as? Bool ?? true
        floorHeightThreshold = d.object(forKey: "floorHeightThreshold") as? Double ?? 33
    }

    var appSpecificPassword: String {
        get { Keychain.read(account: "icloudAppPassword") ?? "" }
        set { Keychain.write(account: "icloudAppPassword", value: newValue) }
    }
}

enum Keychain {
    private static let service = "com.qiyi.tools"

    static func write(account: String, value: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attrs as CFDictionary, nil)
    }

    static func read(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
