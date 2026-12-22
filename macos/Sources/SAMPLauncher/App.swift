import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct SAMPLauncherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = Model()

    var body: some Scene {
        Window("SA-MP Launcher", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 600)
                .onOpenURL { url in  // ссылки samp://ip:port
                    model.addFavorite(url.absoluteString)
                    model.tab = .favorites
                }
        }
        Settings { SettingsView().environmentObject(model) }
    }
}
