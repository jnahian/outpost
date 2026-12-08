import Foundation

/// Colima has no API, so this runs its CLI.
struct ColimaService: Sendable {
    let profile: String

    func status() async throws -> ColimaStatus {
        // Every field optional: the JSON changes between Colima releases.
        struct Output: Decodable {
            let cpu: Int?
            let memory: UInt64?
            let disk: UInt64?
        }
        let (code, output) = try await run(["status", "--profile", profile, "--json"])
        if code != 0 {
            guard output.contains("not running") else { throw Tool.Failure(output: output) }
            return ColimaStatus(profile: profile, running: false)
        }
        guard let decoded = try? JSONDecoder().decode(Output.self, from: Data(output.utf8)) else { throw Tool.Failure(output: output) }
        return ColimaStatus(profile: profile, running: true, cpus: decoded.cpu, memoryBytes: decoded.memory, diskBytes: decoded.disk)
    }

    func start() async throws { try await check(["start", "--profile", profile]) }
    func stop() async throws { try await check(["stop", "--profile", profile]) }

    private func check(_ arguments: [String]) async throws {
        try await Tool.check(["colima"] + arguments)   // colima needs limactl on the PATH too
    }

    private func run(_ arguments: [String]) async throws -> (code: Int32, output: String) {
        try await Tool.run(["colima"] + arguments)
    }
}
