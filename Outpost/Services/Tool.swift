import Foundation

/// Runs a command-line tool and collects what it printed.
enum Tool {
    struct Failure: LocalizedError {
        let output: String
        var errorDescription: String? { output }
    }

    static func run(_ arguments: [String], in directory: URL? = nil, environment extra: [String: String] = [:]) async throws -> (code: Int32, output: String) {
        try await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = arguments
            process.currentDirectoryURL = directory
            // An app started from Finder or Xcode does not get the shell's PATH.
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin")
            process.environment = environment.merging(extra) { $1 }
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            try process.run()
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            return (process.terminationStatus, output.trimmingCharacters(in: .whitespacesAndNewlines))
        }.value
    }

    /// Throws what the tool printed when it exits with an error.
    @discardableResult
    static func check(_ arguments: [String], in directory: URL? = nil, environment: [String: String] = [:]) async throws -> String {
        let (code, output) = try await run(arguments, in: directory, environment: environment)
        if code != 0 { throw Failure(output: output.isEmpty ? "\(arguments[0]) failed with status \(code)" : output) }
        return output
    }
}
