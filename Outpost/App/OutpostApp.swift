import SwiftUI

@main
struct OutpostApp: App {
    @State private var store: AppStore

    init() {
        // Started here, not by the window, so the menu bar stays live while the window is closed.
        let store = AppStore()
        _store = State(initialValue: store)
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

        MenuBarExtra {
            MenuBarView().environment(store)
        } label: {
            Image("MenuBarIcon")
            Text(String(store.projects.filter { $0.state != .stopped }.count))
        }
        .menuBarExtraStyle(.window)
    }
}
