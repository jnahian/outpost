import Foundation

/// Homebrew's services, through `brew services`.
enum BrewServices {
    struct Service: Decodable, Sendable, Identifiable {
        let name: String
        let status: String     // started, stopped, none, error, scheduled
        let user: String?      // root for a service that needs sudo
        let pid: pid_t?
        let running: Bool
        let exitCode: Int?

        var id: String { name }
        var needsSudo: Bool { user == "root" }

        var statusText: String {
            let state = running ? "running" : status == "error" ? "exited with \(exitCode ?? 0)" : status == "scheduled" ? "scheduled" : "stopped"
            return needsSudo ? state + " as root" : state
        }
    }

    static func list() async throws -> [Service] {
        try parse(try await Tool.check(["brew", "services", "info", "--all", "--json"]))
    }

    /// Brew's warnings share the output with the JSON, so it is read from the first bracket.
    static func parse(_ output: String) throws -> [Service] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode([Service].self, from: Data(output.drop { $0 != "[" }.utf8))
    }

    static func perform(_ action: ContainerAction, on name: String) async throws {
        try await Tool.check(["brew", "services", action.rawValue, name])
    }
}
