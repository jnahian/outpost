import Foundation

/// Assigns each process to the git repo its working directory sits in, and each container to the repo its
/// Compose project was started from. Only repos inside `codeDirs` and the configured project paths count,
/// so /opt/homebrew (a git repo) does not become a project.
enum ProjectMapper {
    /// `other` holds the processes outside any repo that listen on a port. A project is listed while it has a
    /// config entry, a process or a running container; its stopped containers are listed with it.
    /// Everything under one tmux window is folded into a single process that carries the configured name.
    static func map(_ processes: [DevProcess], containers: [Container], codeDirs: [URL],
                    config: [String: ProjectConfig] = [:], windows: [Supervisor.Window] = []) -> (projects: [Project], other: [DevProcess]) {
        let byPID = Dictionary(uniqueKeysWithValues: processes.map { ($0.id, $0) })
        let configured = Dictionary(config.map { ($0.value.root, $0.key) }) { first, _ in first }
        let panes = Dictionary(windows.map { ($0.panePID, $0) }) { first, _ in first }
        var known: [String: URL?] = [:]

        // Walks paths as strings, so every process in a repo gets the identical root URL.
        func gitRoot(_ start: URL) -> URL? {
            if let root = known[start.path] { return root }
            var dir = start.path
            var root: URL?
            while true {
                // A worktree has a .git file, a normal repo a .git directory. The innermost wins.
                let here = URL(fileURLWithPath: dir, isDirectory: true)
                if configured[here] != nil || codeDirs.contains(where: { dir.hasPrefix($0.path + "/") })
                    && FileManager.default.fileExists(atPath: dir + "/.git") {
                    root = here
                    break
                }
                if dir == "/" { break }
                dir = (dir as NSString).deletingLastPathComponent
            }
            known[start.path] = root
            return root
        }

        // A process outside any repo takes the project of its nearest ancestor that is in one.
        func root(of process: DevProcess) -> URL? {
            var current: DevProcess? = process
            var seen = Set<pid_t>()
            while let candidate = current, seen.insert(candidate.id).inserted {
                if let cwd = candidate.cwd, let root = gitRoot(cwd) { return root }
                current = byPID[candidate.parent]
            }
            return nil
        }

        // The tmux pane is a shell and the real command is somewhere below it.
        func window(of process: DevProcess) -> Supervisor.Window? {
            var current: DevProcess? = process
            var seen = Set<pid_t>()
            while let candidate = current, seen.insert(candidate.id).inserted {
                if let window = panes[candidate.id] { return window }
                current = byPID[candidate.parent]
            }
            return nil
        }

        var processesByRoot: [URL: [DevProcess]] = [:]
        var supervised: [pid_t: [DevProcess]] = [:]
        var other: [DevProcess] = []
        for var process in processes {
            let window = window(of: process)
            if process.name == "cloudflared" {
                process.tunnels = TunnelFinder.tunnels(command: process.command,
                                                       log: window.map { Supervisor.logURL(project: $0.session, process: $0.name) })
            }
            if let window {
                supervised[window.panePID, default: []].append(process)
            } else if let root = root(of: process) {
                processesByRoot[root, default: []].append(process)
            } else if !process.ports.isEmpty {
                other.append(process)
            }
        }
        for (pane, tree) in supervised {
            guard let window = panes[pane], var folded = byPID[pane],
                  let root = config[window.session]?.root ?? root(of: folded) else { continue }
            folded.name = window.name
            folded.window = window
            folded.tunnels = tree.flatMap(\.tunnels)
            folded.ports = tree.flatMap(\.ports).sorted()
            folded.memoryBytes = tree.reduce(0) { $0 + $1.memoryBytes }
            folded.cpuPercent = tree.reduce(0) { $0 + $1.cpuPercent }
            processesByRoot[root, default: []].append(folded)
        }
        let containersByRoot = Dictionary(grouping: containers.filter { $0.workingDir.flatMap(gitRoot) != nil }) {
            gitRoot($0.workingDir!)!
        }
        let roots = Set(processesByRoot.keys).union(containersByRoot.filter { $0.value.contains(where: \.isRunning) }.keys)
            .union(configured.keys)
        let projects = roots.map { root in
            Project(id: root, name: configured[root] ?? root.lastPathComponent, branch: branch(of: root),
                    config: configured[root].flatMap { config[$0] },
                    processes: (processesByRoot[root] ?? []).sorted { $0.id < $1.id }, containers: containersByRoot[root] ?? [])
        }
        // Running first, then heaviest, as the project list shows them.
        return (projects.sorted { ($0.state == .stopped ? 0 : 1, $0.totalRAM, $0.name) > ($1.state == .stopped ? 0 : 1, $1.totalRAM, $1.name) }, other)
    }

    /// The checked-out branch, or a short commit hash when HEAD is detached.
    private static func branch(of root: URL) -> String? {
        var gitDir = root.appendingPathComponent(".git")
        // In a worktree .git is a file that points at the real git directory.
        if let pointer = try? String(contentsOf: gitDir, encoding: .utf8), pointer.hasPrefix("gitdir: ") {
            let path = pointer.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines)
            gitDir = URL(fileURLWithPath: path, relativeTo: root)
        }
        guard let head = try? String(contentsOf: gitDir.appendingPathComponent("HEAD"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return head.hasPrefix("ref: refs/heads/") ? String(head.dropFirst(16)) : String(head.prefix(7))
    }
}
