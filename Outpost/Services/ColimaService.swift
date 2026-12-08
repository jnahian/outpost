import Foundation

/// Colima has no API, so this runs its CLI.
struct ColimaService: Sendable {
    let profile: String

    struct Failure: LocalizedError {
        let output: String
        var errorDescription: String? { output }
    }

    func status() async throws -> ColimaStatus {
        // Every field optional: the JSON changes between Colima releases.
        struct Output: Decodable {
            let cpu: Int?
            let memory: UInt64?
            let disk: UInt64?
        }
        let (code, output) = try await run(["status", "--profile", profile, "--json"])
        if code != 0 {
            guard output.contains("not running") else { throw Failure(output: output) }
            return ColimaStatus(profile: profile, running: false)
        }
        guard let decoded = try? JSONDecoder().decode(Output.self, from: Data(output.utf8)) else { throw Failure(output: output) }
        return ColimaStatus(profile: profile, running: true, cpus: decoded.cpu, memoryBytes: decoded.memory, diskBytes: decoded.disk)
    }

    func start() async throws { try await check(["start", "--profile", profile]) }
    func stop() async throws { try await check(["stop", "--profile", profile]) }

    private func check(_ arguments: [String]) async throws {
        let (code, output) = try await run(arguments)
        if code != 0 { throw Failure(output: output) }
    }

    private func run(_ arguments: [String]) async throws -> (code: Int32, output: String) {
        try await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["colima"] + arguments
            // An app started from Finder or Xcode does not get the shell's PATH, and colima needs limactl too.
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin")
            process.environment = environment
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            try process.run()
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            return (process.terminationStatus, output.trimmingCharacters(in: .whitespacesAndNewlines))
        }.value
    }
}
