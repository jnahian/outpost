import SwiftUI

@main
struct OutpostApp: App {
    @State private var store: AppStore

    init() {
        // Started here, not by the window, so the menu bar stays live while the window is closed.
        let store = AppStore()
        _store = State(initialValue: store)
        // macOS brings back the windows of the last run, so a quit with the window closed would launch without one.
        UserDefaults.standard.set(store.config.settings?.openWindowAtLaunch ?? true, forKey: "ApplePersistenceIgnoreState")
        Task { await store.run() }
    }

    var body: some Scene {
        Window("Outpost", id: "main") {
            MainWindow()
                .environment(store)
                .onAppear { store.windowVisible = true }
                .onDisappear { store.windowVisible = false }
        }
        .windowStyle(.hiddenTitleBar)   // the backdrop runs under the title bar
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(after: .appInfo) {
                if case let .ready(version) = store.update {
                    Button("Relaunch to Update to \(version)") { store.relaunchToUpdate() }
                } else {
                    Button("Check for Updates…") { store.checkForUpdates() }
                        .disabled(store.updating)
                }
            }
            CommandGroup(replacing: .appSettings) {
                SettingsMenuItem(store: store)
            }
        }

        MenuBarExtra {
            MenuBarView().environment(store)
        } label: {
            Image("MenuBarIcon")
            Text(String(store.projects.filter { $0.state != .stopped }.count))
        }
        .menuBarExtraStyle(.window)
    }
}

/// Outpost › Settings…: Settings is a section of the main window, which this opens when it is closed.
private struct SettingsMenuItem: View {
    @Environment(\.openWindow) private var openWindow
    let store: AppStore

    var body: some View {
        Button("Settings…") {
            store.section = .settings
            openWindow(id: "main")
        }
        .keyboardShortcut(store.keys.shortcut(.settings))
    }
}
