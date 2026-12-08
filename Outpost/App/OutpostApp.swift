import SwiftUI

@main
struct OutpostApp: App {
    @State private var store = AppStore()

    var body: some Scene {
        Window("Outpost", id: "main") {
            MainWindow()
                .environment(store)
                .task { await store.run() }
        }
        .windowStyle(.hiddenTitleBar)   // the backdrop runs under the title bar
        .defaultSize(width: 1280, height: 800)
    }
}
