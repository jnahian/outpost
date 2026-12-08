import Foundation

struct Container: Identifiable, Sendable {
    let id: String
    var name: String
    var service: String?           // Compose service name
    var image: String
    var state: String              // running, exited, ...
    var status: String             // "Up 9 days"
    var ports: [UInt16]            // published host ports
    var workingDir: URL?           // where its Compose project was started
    var memoryBytes: UInt64?
    var cpuPercent: Double?

    var isRunning: Bool { state == "running" }
}

enum ContainerAction: String, Sendable {
    case start, stop, restart
}

struct ColimaStatus: Sendable {
    var profile: String
    var running: Bool
    var cpus: Int?
    var memoryBytes: UInt64?
    var diskBytes: UInt64?
}
