import SwiftUI

@main
struct QiYiToolsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var settings = AppSettings()
    @StateObject private var chatStore = ChatStore()
    @StateObject private var homeMonitor = HomeMonitor()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(settings)
                .environmentObject(chatStore)
                .environmentObject(homeMonitor)
                .onAppear {
                    homeMonitor.configure(settings: settings)
                    chatStore.configure(settings: settings)
                }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        NotificationManager.shared.requestAuthorization()
        BackgroundRefresh.register()
        return true
    }
}

struct ContentView: View {
    var body: some View {
        TabView {
            ChatView()
                .tabItem { Label("聊天", systemImage: "bubble.left.and.bubble.right") }
            HomeView()
                .tabItem { Label("到家偵測", systemImage: "house.and.flag") }
            SettingsView()
                .tabItem { Label("設定", systemImage: "gearshape") }
        }
    }
}
