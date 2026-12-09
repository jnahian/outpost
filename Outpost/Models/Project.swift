import Foundation

struct Project: Identifiable, Sendable {
    enum RunState: Sendable { case running, partial, stopped }

    let id: URL                // git root
    var name: String           // its key in projects.yml, else the folder name
    var branch: String?
    var config: ProjectConfig? // nil = observed only, no Start button
    var processes: [DevProcess]
    var containers: [Container]

    /// Partial means something runs, but a configured process is not up under tmux, so Start is offered.
    var state: RunState {
        if processes.isEmpty && !containers.contains(where: \.isRunning) { return .stopped }
        let expected = (config?.processes ?? [:]).keys
        let up = Set(processes.compactMap(\.window?.name))
        return expected.allSatisfy(up.contains) ? .running : .partial
    }
    var ports: [UInt16] { (processes.flatMap(\.ports) + containers.flatMap(\.ports)).sorted() }
    var tunnels: [Tunnel] { processes.flatMap(\.tunnels) }
    var totalRAM: UInt64 {
        processes.reduce(0) { $0 + $1.memoryBytes } + containers.reduce(0) { $0 + ($1.memoryBytes ?? 0) }
    }
    var totalCPU: Double {
        processes.reduce(0) { $0 + $1.cpuPercent } + containers.reduce(0) { $0 + ($1.cpuPercent ?? 0) }
    }
}
