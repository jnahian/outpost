import SwiftUI

@main
struct OutpostApp: App {
    @State private var store = AppStore()

    var body: some Scene {
        Window("Outpost", id: "main") {
            PortsView()
                .environment(store)
                .task { await store.run() }
        }
    }
}
