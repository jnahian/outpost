import Foundation

struct DevProcess: Identifiable, Sendable {
    let id: pid_t
    var parent: pid_t
    var name: String
    var cwd: URL?              // nil when the kernel will not tell us
    var ports: [UInt16]
    var startedAt: Date
}
