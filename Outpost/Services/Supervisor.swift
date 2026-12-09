import Foundation

/// Runs configured processes in tmux on its own socket, so they outlive the app and
/// `tmux -L outpost attach -t <project>` gives a real terminal on them.
/// One session per project, one window per process.
struct Supervisor: Sendable {
    var socket = "outpost"

    struct Window: Sendable, Equatable {
        var session: String        // the project's name in projects.yml
        var sessionID: String
        var name: String           // the process's name in projects.yml
        var id: String
        var panePID: pid_t
    }

    /// Every supervised process. Rebuilt from tmux each time, so nothing has to be saved between launches.
    func windows() async -> [Window] {
        let format = ["#{session_name}", "#{session_id}", "#{window_name}", "#{window_id}", "#{pane_pid}"].joined(separator: "\t")
        guard let listed = try? await tmux(["list-windows", "-a", "-F", format]) else { return [] }   // no server: nothing runs
        return listed.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 5, let pid = pid_t(fields[4]) else { return nil }
            return Window(session: fields[0], sessionID: fields[1], name: fields[2], id: fields[3], panePID: pid)
        }
    }

    static func logURL(project: String, process: String) -> URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Outpost/\(project)/\(process).log")
    }

    func start(_ name: String, command: String, in directory: URL, environment: [String: String], project: String) async throws {
        let log = Self.logURL(project: project, process: name)
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: log)   // each start begins a fresh log

        // A login, interactive shell, so version managers and PATH behave as they do in a terminal.
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let options = ["-d", "-n", name, "-c", directory.path] + environment.flatMap { ["-e", "\($0)=\($1)"] }
            + ["-P", "-F", "#{window_id}", shell, "-lic", command]
        let session = await windows().first { $0.session == project }?.sessionID
        let window = try await tmux(session.map { ["new-window", "-t", $0 + ":"] + options } ?? ["new-session", "-s", project] + options)
        try await tmux(["pipe-pane", "-t", window, "-o", "cat >> '\(log.path.replacingOccurrences(of: "'", with: "'\\''"))'"])
    }

    /// Keeps each log under the cap by dropping all but its last half cap. tmux appends, so it carries on after the cut.
    func trimLogs(of windows: [Window], cap: UInt64) {
        for window in windows {
            let log = Self.logURL(project: window.session, process: window.name)
            guard let size = (try? FileManager.default.attributesOfItem(atPath: log.path))?[.size] as? UInt64, size > cap,
                  let file = try? FileHandle(forUpdating: log) else { continue }
            defer { try? file.close() }
            guard (try? file.seek(toOffset: size - cap / 2)) != nil, let tail = try? file.readToEnd() else { continue }
            try? file.truncate(atOffset: 0)
            try? file.write(contentsOf: tail)
        }
    }

    /// Ctrl-C, then the window is killed if the process is still there 5 seconds later.
    func stop(_ window: Window) async {
        _ = try? await tmux(["send-keys", "-t", window.id, "C-c"])
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(500))
            if await !windows().contains(window) { return }
        }
        _ = try? await tmux(["kill-window", "-t", window.id])
    }

    @discardableResult
    private func tmux(_ arguments: [String]) async throws -> String {
        // An app has no locale. Without a UTF-8 one tmux prints "_" for the tabs in the format and runs panes as ASCII.
        try await Tool.check(["tmux", "-L", socket] + arguments, environment: ["LC_CTYPE": "en_US.UTF-8"])
    }
}
