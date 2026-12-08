import Foundation

struct Project: Identifiable, Sendable {
    let id: URL                // git root
    var branch: String?
    var processes: [DevProcess]
    var containers: [Container]

    var name: String { id.lastPathComponent }
    var ports: [UInt16] { (processes.flatMap(\.ports) + containers.flatMap(\.ports)).sorted() }
    var totalRAM: UInt64 {
        processes.reduce(0) { $0 + $1.memoryBytes } + containers.reduce(0) { $0 + ($1.memoryBytes ?? 0) }
    }
    var totalCPU: Double {
        processes.reduce(0) { $0 + $1.cpuPercent } + containers.reduce(0) { $0 + ($1.cpuPercent ?? 0) }
    }
}
