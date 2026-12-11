import Foundation
import Security

/// App 設定。密碼類資料只存 Keychain，不進 UserDefaults。
final class AppSettings: ObservableObject {
    @Published var icloudEmail: String {
        didSet { UserDefaults.standard.set(icloudEmail, forKey: "icloudEmail") }
    }
    /// 七億的 Muse Mail 信箱（完成 Muse Mail 設定後填入）
    @Published var museMailAddress: String {
        didSet { UserDefaults.standard.set(museMailAddress, forKey: "museMailAddress") }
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

    init() {
        let d = UserDefaults.standard
        icloudEmail = d.string(forKey: "icloudEmail") ?? ""
        museMailAddress = d.string(forKey: "museMailAddress") ?? "muse-700000000@muse.ai"
        speakerNameKeyword = d.string(forKey: "speakerNameKeyword") ?? "Harman"
        rssiThreshold = d.object(forKey: "rssiThreshold") as? Double ?? -75
        homeLatitude = d.object(forKey: "homeLatitude") as? Double ?? 0
        homeLongitude = d.object(forKey: "homeLongitude") as? Double ?? 0
        homeRadius = d.object(forKey: "homeRadius") as? Double ?? 30
        triggerEmail = d.string(forKey: "triggerEmail") ?? "jacktorng@icloud.com"
        triggerSubject = d.string(forKey: "triggerSubject") ?? "打開音響"
    }

    var appSpecificPassword: String {
        get { Keychain.read(account: "icloudAppPassword") ?? "" }
        set { Keychain.write(account: "icloudAppPassword", value: newValue) }
    }

    var mailConfigured: Bool {
        !icloudEmail.isEmpty && !appSpecificPassword.isEmpty && !museMailAddress.isEmpty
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
