import Foundation

struct Project: Identifiable, Sendable {
    let id: URL                // git root
    var processes: [DevProcess]

    var name: String { id.lastPathComponent }
}
