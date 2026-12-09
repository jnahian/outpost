import Foundation

struct DevProcess: Identifiable, Sendable {
    let id: pid_t
    var parent: pid_t
    var name: String
    var command: String
    var cwd: URL?              // nil when the kernel will not tell us
    var ports: [UInt16]
    var memoryBytes: UInt64    // physical footprint, the figure Activity Monitor shows as Memory
    var cpuPercent: Double     // percent of one core since the previous scan
    var startedAt: Date
    var tunnels: [Tunnel] = []   // set for cloudflared
    var window: Supervisor.Window?   // set when Outpost runs it in tmux; nil for a process it only observes
}

/// A Cloudflare Tunnel. Either part is nil until it is known.
struct Tunnel: Sendable, Hashable {
    var hostname: String?
    var localPort: UInt16?
}
