import Foundation
import Network

/// 極簡 SMTP 寄信（iCloud: smtp.mail.me.com:465 隱含 TLS, AUTH LOGIN）。
/// 密碼請用 Apple ID 的「App 專用密碼」，不要用主密碼。
/// 註：iCloud 官方文件列 587 STARTTLS；465 隱含 TLS 在主流郵件用戶端均可連通。
/// 若 465 連不上，把 port 改回 587 並改用支援 STARTTLS 的函式庫（見 README）。
enum SMTPClient {
    struct Config {
        var host = "smtp.mail.me.com"
        var port: UInt16 = 465
        var username: String
        var password: String
        var from: String
    }

    enum SMTPError: Error, LocalizedError {
        case connectionFailed(String)
        case serverRejected(String)
        var errorDescription: String? {
            switch self {
            case .connectionFailed(let s): return "連線失敗：\(s)"
            case .serverRejected(let s): return "伺服器拒絕：\(s)"
            }
        }
    }

    static func send(config: Config, to: String, subject: String, body: String) async throws {
        let conn = LineConnection(host: config.host, port: config.port, useTLS: true)
        try await conn.connect()
        defer { conn.cancel() }

        try await expect(conn, codes: [220])
        try await command(conn, "EHLO qiyitools", codes: [250])
        try await command(conn, "AUTH LOGIN", codes: [334])
        try await command(conn, Data(config.username.utf8).base64EncodedString(), codes: [334])
        try await command(conn, Data(config.password.utf8).base64EncodedString(), codes: [235])
        try await command(conn, "MAIL FROM:<\(config.from)>", codes: [250])
        try await command(conn, "RCPT TO:<\(to)>", codes: [250, 251])
        try await command(conn, "DATA", codes: [354])

        let date = ISO8601DateFormatter().string(from: Date())
        let encodedSubject = "=?UTF-8?B?\(Data(subject.utf8).base64EncodedString())?="
        let message = """
        From: \(config.from)\r
        To: \(to)\r
        Subject: \(encodedSubject)\r
        Date: \(date)\r
        MIME-Version: 1.0\r
        Content-Type: text/plain; charset=UTF-8\r
        Content-Transfer-Encoding: base64\r
        X-QiYiChat: 1\r
        \r
        \(Data(body.utf8).base64EncodedString(options: [.lineLength76Characters, .endLineWithLineFeed]))\r
        .\r
        """
        try await command(conn, message, codes: [250])
        _ = try? await command(conn, "QUIT", codes: [221])
    }

    private static func command(_ conn: LineConnection, _ text: String, codes: [Int]) async throws {
        try await conn.send(text + "\r\n")
        try await expect(conn, codes: codes)
    }

    private static func expect(_ conn: LineConnection, codes: [Int]) async throws {
        let line = try await conn.readReply()
        let code = Int(line.prefix(3)) ?? -1
        guard codes.contains(code) else { throw SMTPError.serverRejected(line) }
    }
}

/// 以行為單位的 TCP/TLS 連線。
final class LineConnection {
    private var connection: NWConnection
    private let queue = DispatchQueue(label: "qiyi.lineconnection")
    private var buffer = Data()
    private var dataWaiters: [CheckedContinuation<Void, Error>] = []

    init(host: String, port: UInt16, useTLS: Bool) {
        let params: NWParameters = useTLS ? .tls : .tcp
        connection = NWConnection(host: NWEndpoint.Host(host),
                                  port: NWEndpoint.Port(rawValue: port)!,
                                  using: params)
    }

    func connect() async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            var resumed = false
            connection.stateUpdateHandler = { state in
                guard !resumed else { return }
                switch state {
                case .ready:
                    resumed = true; cont.resume()
                case .failed(let err):
                    resumed = true; cont.resume(throwing: SMTPClient.SMTPError.connectionFailed("\(err)"))
                case .cancelled:
                    resumed = true; cont.resume(throwing: SMTPClient.SMTPError.connectionFailed("cancelled"))
                default: break
                }
            }
            connection.start(queue: queue)
        }
        startReceiving()
    }

    func send(_ text: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            connection.send(content: Data(text.utf8), completion: .contentProcessed { err in
                if let err { cont.resume(throwing: err) } else { cont.resume() }
            })
        }
    }

    /// 讀取一行 SMTP 回覆（含多行 250- 續行，讀到空白結尾行為止）。
    func readReply() async throws -> String {
        var last = ""
        while true {
            last = try await readLine()
            if last.count >= 4, last[last.index(last.startIndex, offsetBy: 3)] == "-" {
                continue
            }
            return last
        }
    }

    func readLine() async throws -> String {
        while true {
            if let line = popLine() { return line }
            try await waitForData()
        }
    }

    /// 讀取指定位元組數（IMAP literal 用）。
    func readBytes(_ count: Int) async throws -> Data {
        while buffer.count < count {
            try await waitForData()
        }
        let out = Data(buffer.prefix(count))
        buffer.removeFirst(count)
        return out
    }

    private func waitForData() async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            dataWaiters.append(cont)
        }
    }

    private func startReceiving() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data { self.buffer.append(data) }
            let waiters = self.dataWaiters
            self.dataWaiters.removeAll()
            if let error {
                waiters.forEach { $0.resume(throwing: error) }
            } else if isComplete && data == nil {
                waiters.forEach { $0.resume(throwing: SMTPClient.SMTPError.connectionFailed("連線被關閉")) }
            } else {
                waiters.forEach { $0.resume() }
                self.startReceiving()
            }
        }
    }

    private func popLine() -> String? {
        guard let range = buffer.range(of: Data("\r\n".utf8)) else { return nil }
        let lineData = buffer[..<range.lowerBound]
        buffer.removeSubrange(..<range.upperBound)
        return String(data: lineData, encoding: .utf8) ?? ""
    }

    func cancel() { connection.cancel() }
}
