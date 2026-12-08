import Foundation

/// Assigns each process to the git repo its working directory sits in, and each container to the repo its
/// Compose project was started from. Only repos inside `codeDirs` count,
/// so /opt/homebrew (a git repo) does not become a project.
enum ProjectMapper {
    /// `other` holds the processes outside any repo that listen on a port. A project is listed while it has a
    /// process or a running container; its stopped containers are listed with it.
    static func map(_ processes: [DevProcess], containers: [Container], codeDirs: [URL]) -> (projects: [Project], other: [DevProcess]) {
        let byPID = Dictionary(uniqueKeysWithValues: processes.map { ($0.id, $0) })
        var known: [String: URL?] = [:]

        // Walks paths as strings, so every process in a repo gets the identical root URL.
        func gitRoot(_ start: URL) -> URL? {
            if let root = known[start.path] { return root }
            var dir = start.path
            var root: URL?
            while true {
                // A worktree has a .git file, a normal repo a .git directory. The innermost wins.
                if codeDirs.contains(where: { dir.hasPrefix($0.path + "/") }),
                   FileManager.default.fileExists(atPath: dir + "/.git") {
                    root = URL(fileURLWithPath: dir, isDirectory: true)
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

        var processesByRoot: [URL: [DevProcess]] = [:]
        var other: [DevProcess] = []
        for process in processes {
            if let root = root(of: process) {
                processesByRoot[root, default: []].append(process)
            } else if !process.ports.isEmpty {
                other.append(process)
            }
        }
        let containersByRoot = Dictionary(grouping: containers.filter { $0.workingDir.flatMap(gitRoot) != nil }) {
            gitRoot($0.workingDir!)!
        }
        // Heaviest first, as the project list shows them.
        let roots = Set(processesByRoot.keys).union(containersByRoot.filter { $0.value.contains(where: \.isRunning) }.keys)
        let projects = roots.map {
            Project(id: $0, branch: branch(of: $0), processes: processesByRoot[$0] ?? [], containers: containersByRoot[$0] ?? [])
        }
        return (projects.sorted { ($0.totalRAM, $0.name) > ($1.totalRAM, $1.name) }, other)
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
