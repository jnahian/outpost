import Foundation

/// Assigns each process to the git repo its working directory sits in. Only repos inside `codeDirs` count,
/// so /opt/homebrew (a git repo) does not become a project.
enum ProjectMapper {
    /// `other` holds the processes outside any repo that listen on a port.
    static func map(_ processes: [DevProcess], codeDirs: [URL]) -> (projects: [Project], other: [DevProcess]) {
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

        var grouped: [URL: [DevProcess]] = [:]
        var other: [DevProcess] = []
        for process in processes {
            if let root = root(of: process) {
                grouped[root, default: []].append(process)
            } else if !process.ports.isEmpty {
                other.append(process)
            }
        }
        let projects = grouped.map { Project(id: $0.key, processes: $0.value) }
        return (projects.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }, other)
    }
}
