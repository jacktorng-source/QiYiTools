import Foundation
import BackgroundTasks

/// 背景重新整理：系統排程喚醒時檢查新回覆（頻率由 iOS 決定，非即時）。
enum BackgroundRefresh {
    static let identifier = "com.qiyi.tools.refresh"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            handle(task: task as! BGAppRefreshTask)
        }
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handle(task: BGAppRefreshTask) {
        schedule()
        let work = Task {
            let settings = AppSettings()
            guard settings.mailConfigured else { task.setTaskCompleted(success: true); return }
            let config = IMAPClient.Config(username: settings.icloudEmail,
                                           password: settings.appSpecificPassword)
            let since = UserDefaults.standard.integer(forKey: "lastMailUID")
            do {
                let mails = try await IMAPClient.fetchReplies(config: config,
                                                              fromAddress: settings.museMailAddress,
                                                              sinceUID: since)
                if let maxUID = mails.map(\.uid).max() {
                    UserDefaults.standard.set(maxUID, forKey: "lastMailUID")
                }
                if let first = mails.first {
                    NotificationManager.shared.post(title: "七億回覆了",
                                                    body: String(first.body.prefix(80)))
                }
                task.setTaskCompleted(success: true)
            } catch {
                task.setTaskCompleted(success: false)
            }
        }
        task.expirationHandler = { work.cancel() }
    }
}
