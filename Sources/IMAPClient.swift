import Foundation

/// 極簡 IMAP 收信（iCloud: imap.mail.me.com:993 TLS）。
/// 只做：LOGIN → SELECT INBOX → SEARCH FROM <七億信箱> → FETCH 內文 → LOGOUT。
enum IMAPClient {
    struct Config {
        var host = "imap.mail.me.com"
        var port: UInt16 = 993
        var username: String
        var password: String
    }

    struct FetchedMail {
        var uid: Int
        var subject: String
        var body: String
        var date: Date
    }

    enum IMAPError: Error, LocalizedError {
        case failed(String)
        var errorDescription: String? {
            switch self { case .failed(let s): return "IMAP 失敗：\(s)" }
        }
    }

    static func fetchReplies(config: Config, fromAddress: String, sinceUID: Int) async throws -> [FetchedMail] {
        let conn = LineConnection(host: config.host, port: config.port, useTLS: true)
        try await conn.connect()
        defer { conn.cancel() }

        var tag = 0
        func nextTag() -> String { tag += 1; return "A\(tag)" }

        // greeting
        _ = try await conn.readLine()

        func command(_ text: String) async throws -> [String] {
            let t = nextTag()
            try await conn.send("\(t) \(text)\r\n")
            var lines: [String] = []
            while true {
                let line = try await conn.readLine()
                if line.hasPrefix("\(t) OK") { return lines }
                if line.hasPrefix("\(t) NO") || line.hasPrefix("\(t) BAD") {
                    throw IMAPError.failed(line)
                }
                // literal {n}
                if let brace = line.range(of: "{", options: .backwards),
                   line.hasSuffix("}"),
                   let count = Int(line[brace.upperBound..<line.index(before: line.endIndex)]) {
                    let data = try await conn.readBytes(count)
                    lines.append(line)
                    lines.append(String(data: data, encoding: .utf8) ?? "")
                    continue
                }
                lines.append(line)
            }
        }

        let user = config.username.replacingOccurrences(of: "\"", with: "\\\"")
        let pass = config.password.replacingOccurrences(of: "\"", with: "\\\"")
        _ = try await command("LOGIN \"\(user)\" \"\(pass)\"")
        _ = try await command("SELECT INBOX")

        let searchLines = try await command("UID SEARCH FROM \"\(fromAddress)\"")
        var uids: [Int] = []
        for line in searchLines where line.contains("* SEARCH") {
            uids = line.split(separator: " ").compactMap { Int($0) }
        }
        uids = uids.filter { $0 > sinceUID }.sorted()

        var results: [FetchedMail] = []
        for uid in uids {
            let lines = try await command("UID FETCH \(uid) (BODY.PEEK[HEADER.FIELDS (SUBJECT DATE)] BODY.PEEK[TEXT])")
            let joined = lines.joined(separator: "\n")
            results.append(FetchedMail(uid: uid,
                                       subject: extractHeader(joined, name: "Subject"),
                                       body: extractBody(joined),
                                       date: Date()))
        }
        _ = try? await command("LOGOUT")
        return results
    }

    private static func extractHeader(_ text: String, name: String) -> String {
        for line in text.split(separator: "\n") {
            if line.lowercased().hasPrefix(name.lowercased() + ":") {
                return decodeEncodedWords(String(line.dropFirst(name.count + 1)).trimmingCharacters(in: .whitespaces))
            }
        }
        return ""
    }

    private static func extractBody(_ text: String) -> String {
        // 粗略取最後一段 literal 內容並嘗試 base64 / quoted-printable 解碼
        let parts = text.components(separatedBy: "\n")
        let candidate = parts.last(where: { $0.count > 20 }) ?? ""
        if let data = Data(base64Encoded: candidate.filter { !$0.isWhitespace }),
           let s = String(data: data, encoding: .utf8), !s.isEmpty {
            return s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return decodeQuotedPrintable(candidate).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeEncodedWords(_ s: String) -> String {
        // =?UTF-8?B?...?= / =?UTF-8?Q?...?=
        var result = s
        while let start = result.range(of: "=?"),
              let end = result.range(of: "?=", range: start.upperBound..<result.endIndex) {
            let token = String(result[start.lowerBound..<end.upperBound])
            let inner = token.dropFirst(2).dropLast(2).split(separator: "?", maxSplits: 2)
            var decoded = token
            if inner.count == 3 {
                let encoding = inner[1].uppercased()
                let payload = String(inner[2])
                if encoding == "B", let d = Data(base64Encoded: payload) {
                    decoded = String(data: d, encoding: .utf8) ?? token
                } else if encoding == "Q" {
                    decoded = decodeQuotedPrintable(payload.replacingOccurrences(of: "_", with: " "))
                }
            }
            result.replaceSubrange(start.lowerBound..<end.upperBound, with: decoded)
        }
        return result
    }

    private static func decodeQuotedPrintable(_ s: String) -> String {
        var bytes: [UInt8] = []
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            if chars[i] == "=", i + 2 < chars.count,
               let v = UInt8(String(chars[i+1...i+2]), radix: 16) {
                bytes.append(v); i += 3
            } else if chars[i] == "=", i + 1 < chars.count, chars[i+1] == "\n" {
                i += 2
            } else {
                bytes.append(contentsOf: String(chars[i]).utf8); i += 1
            }
        }
        return String(bytes: bytes, encoding: .utf8) ?? s
    }
}
