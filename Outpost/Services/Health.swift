import Darwin
import Foundation
import Yams

/// What the Health section checks: the tools Outpost runs, and the Mac's memory and disk.
enum Health {
    struct Check: Identifiable, Sendable {
        enum Level: Sendable { case ok, off, warning, failing }   // green, grey, amber, red

        let name: String
        let level: Level
        let detail: String
        var fix: String?       // a command that fixes it
        var id: String { name + detail }   // two projects can want the same port
    }

    /// The first line a tool prints about its version, or nil when it is not installed.
    static func version(_ arguments: [String], environment: [String: String] = [:]) async -> String? {
        guard let (code, output) = try? await Tool.run(arguments, environment: environment), code == 0 else { return nil }
        return output.split(separator: "\n").first.map(String.init)
    }

    /// 1 normal, 2 warning, 4 critical, as the kernel reports memory pressure; and the swap in use.
    static func memory() -> (pressure: Int32, swapUsed: UInt64) {
        var pressure: Int32 = 0, swap = xsw_usage()
        var size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &pressure, &size, nil, 0)
        size = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &swap, &size, nil, 0)
        return (pressure, swap.xsu_used)
    }

    static func freeDisk() -> (available: Int64, total: Int64)? {
        let volume = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        guard let available = volume?.volumeAvailableCapacityForImportantUsage, let total = volume?.volumeTotalCapacity else { return nil }
        return (available, Int64(total))
    }

    /// The host ports a Compose file publishes, from the short forms "5434:5432" and "127.0.0.1:5434:5432".
    /// A bare "5432" gets a random host port, and a port written with a variable is unknown, so both are left out.
    static func composePorts(_ yaml: String, services wanted: [String]?) -> [UInt16] {
        guard let file = (try? Yams.load(yaml: yaml)) as? [String: Any], let services = file["services"] as? [String: Any] else { return [] }
        return services.filter { wanted?.contains($0.key) ?? true }.values.flatMap { service -> [UInt16] in
            ((service as? [String: Any])?["ports"] as? [Any] ?? []).compactMap { entry in
                let parts = "\(entry)".split(separator: "/")[0].split(separator: ":")
                return parts.count > 1 ? UInt16(parts[parts.count - 2]) : nil
            }
        }
    }

    /// The ports a project's env names: PORT, API_PORT and the like.
    static func envPorts(_ env: [String: String]?) -> [UInt16] {
        (env ?? [:]).filter { $0.key.uppercased().hasSuffix("PORT") }.compactMap { UInt16($0.value) }
    }
}
