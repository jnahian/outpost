import Foundation

/// The contents of ~/.config/outpost/projects.yml.
struct Config: Decodable, Sendable {
    struct Settings: Decodable, Sendable {
        var codeDirs: [String]?
        var editor: String?            // a command, such as code
        var terminal: String?          // an app name, such as iTerm
        var colimaProfile: String?
        var openWindowAtLaunch: Bool?  // default true
        var confirmColimaStop: Bool?   // default true
        var confirmStopAll: Bool?      // default true
        var stopAll: String?           // supervised spares what Outpost did not start; default everything
        var logCapMB: Int?             // default 10
        var autoUpdate: Bool?          // default true

        enum CodingKeys: String, CodingKey {
            case codeDirs = "code_dirs", editor, terminal, colimaProfile = "colima_profile"
            case openWindowAtLaunch = "open_window_at_launch", confirmColimaStop = "confirm_colima_stop"
            case confirmStopAll = "confirm_stop_all", stopAll = "stop_all", logCapMB = "log_cap_mb"
            case autoUpdate = "auto_update"
        }
    }

    var settings: Settings?
    var projects: [String: ProjectConfig]?
}

struct ProjectConfig: Decodable, Sendable {
    var path: String
    var processes: [String: ProcessSpec]?
    var docker: DockerSpec?
    var env: [String: String]?

    /// The project root, which must be the git root the mapper finds.
    var root: URL { URL(fileURLWithPath: URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.path, isDirectory: true) }
}

/// `web: pnpm dev`, or `web: { cmd: pnpm dev, cwd: apps/web }` to run from a subdirectory.
struct ProcessSpec: Decodable, Sendable {
    var cmd: String
    var cwd: String?

    enum CodingKeys: CodingKey { case cmd, cwd }

    init(from decoder: Decoder) throws {
        if let short = try? decoder.singleValueContainer().decode(String.self) {
            cmd = short
        } else {
            let long = try decoder.container(keyedBy: CodingKeys.self)
            cmd = try long.decode(String.self, forKey: .cmd)
            cwd = try long.decodeIfPresent(String.self, forKey: .cwd)
        }
    }
}

struct DockerSpec: Decodable, Sendable {
    var compose: String            // relative to the project path
    var services: [String]?        // nil means all
}
