import Foundation

struct ChatMessage: Identifiable, Codable, Equatable {
    var id = UUID()
    var isMine: Bool
    var text: String
    var date = Date()
    var status: String = ""   // 已送出 / 送出失敗 / 已收到
    var mailUID: Int = 0
}

/// 聊天紀錄與郵件橋接：送出走 SMTP（寄到七億的 Muse Mail 信箱），
/// 回覆走 IMAP（讀你 iCloud 收件匣中來自七億信箱的信）。
@MainActor
final class ChatStore: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var isSending = false
    @Published var isRefreshing = false
    @Published var lastError: String?

    private weak var settings: AppSettings?
    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("chat-history.json")
    }()

    init() { load() }

    func configure(settings: AppSettings) {
        self.settings = settings
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([ChatMessage].self, from: data) else { return }
        messages = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(messages) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    func send(_ text: String) async {
        guard let settings else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var msg = ChatMessage(isMine: true, text: trimmed, status: "寄送中")
        messages.append(msg)
        save()

        guard settings.mailConfigured else {
            update(msg.id, status: "尚未設定信箱")
            lastError = "請先到「設定」填 iCloud 信箱、App 專用密碼與七億的信箱。"
            return
        }
        isSending = true
        defer { isSending = false }
        let config = SMTPClient.Config(username: settings.icloudEmail,
                                       password: settings.appSpecificPassword,
                                       from: settings.icloudEmail)
        do {
            try await SMTPClient.send(config: config,
                                      to: settings.museMailAddress,
                                      subject: "[QiYiChat] 來自七億小工具的訊息",
                                      body: trimmed)
            update(msg.id, status: "已送出")
            // 寄出後稍等再收一次回覆
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            await refresh()
        } catch {
            update(msg.id, status: "送出失敗")
            lastError = error.localizedDescription
        }
    }

    func refresh() async {
        guard let settings, settings.mailConfigured, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let since = messages.map(\.mailUID).max() ?? 0
        let config = IMAPClient.Config(username: settings.icloudEmail,
                                       password: settings.appSpecificPassword)
        do {
            let mails = try await IMAPClient.fetchReplies(config: config,
                                                          fromAddress: settings.museMailAddress,
                                                          sinceUID: since)
            for mail in mails {
                let body = cleanReplyBody(mail.body)
                guard !body.isEmpty else { continue }
                messages.append(ChatMessage(isMine: false, text: body,
                                            date: mail.date, status: "已收到", mailUID: mail.uid))
                NotificationManager.shared.post(title: "七億回覆了", body: String(body.prefix(80)))
            }
            if !mails.isEmpty { save() }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func update(_ id: UUID, status: String) {
        if let idx = messages.firstIndex(where: { $0.id == id }) {
            messages[idx].status = status
            save()
        }
    }

    /// 去掉引用原文與簽名分隔線以下的內容。
    private func cleanReplyBody(_ body: String) -> String {
        var lines: [String] = []
        for line in body.split(separator: "\n", omittingEmptySubsequences: false) {
            let s = String(line)
            if s.hasPrefix(">") || s.hasPrefix("On ") && s.contains("wrote:") || s == "--" { break }
            lines.append(s)
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
