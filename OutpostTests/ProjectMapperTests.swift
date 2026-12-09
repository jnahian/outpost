import Foundation
import Testing
@testable import Outpost

@Test func mapsProcessesToTheNearestGitRoot() throws {
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    defer { try? fm.removeItem(at: base) }
    let repo = base.appendingPathComponent("shop")
    let nested = repo.appendingPathComponent("vendor/lib")
    let outside = base.appendingPathComponent("elsewhere")
    let brew = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    defer { try? fm.removeItem(at: brew) }
    for dir in [repo.appendingPathComponent(".git"), repo.appendingPathComponent("apps/web"),
                nested.appendingPathComponent(".git"), outside, brew.appendingPathComponent(".git")] {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    try "ref: refs/heads/feature/login\n".write(to: repo.appendingPathComponent(".git/HEAD"), atomically: true, encoding: .utf8)

    func process(_ pid: pid_t, parent: pid_t = 1, cwd: URL, ports: [UInt16] = []) -> DevProcess {
        DevProcess(id: pid, parent: parent, name: "p\(pid)", command: "p\(pid)", cwd: cwd, ports: ports,
                   memoryBytes: UInt64(pid), cpuPercent: 0, startedAt: .now)
    }
    func container(_ id: String, in dir: URL?, state: String) -> Container {
        Container(id: id, name: id, image: "postgres", state: state, status: state, ports: [], workingDir: dir, memoryBytes: 1000)
    }
    let services = base.appendingPathComponent("services")   // a repo with no processes, only containers
    let idle = base.appendingPathComponent("idle")
    for dir in [services, idle] {
        try fm.createDirectory(at: dir.appendingPathComponent(".git"), withIntermediateDirectories: true)
    }
    let configured = base.appendingPathComponent("api")   // in projects.yml, not a git repo, one of two processes up
    let config = try ConfigStore.parse("projects: { api: { path: \(configured.path), processes: { web: x, worker: y } } }").projects ?? [:]
    let (projects, other) = ProjectMapper.map([
        process(10, cwd: repo.appendingPathComponent("apps/web"), ports: [3000]),  // subdirectory of the repo
        process(11, parent: 10, cwd: outside),                                     // inherits from its parent
        process(12, cwd: nested),                                                  // innermost repo wins
        process(13, cwd: outside, ports: [5432]),                                  // no repo, has a port
        process(14, cwd: outside),                                                 // no repo, no port: dropped
        process(15, cwd: brew, ports: [3306]),                                     // repo outside the code dirs
        process(20, cwd: outside),                                                 // a tmux pane shell...
        process(21, parent: 20, cwd: outside, ports: [5173]),                      // ...and the command under it
    ], containers: [
        container("db", in: repo.appendingPathComponent("apps/web"), state: "running"),
        container("cache", in: services, state: "running"),
        container("old", in: services, state: "exited"),       // listed with its running project
        container("gone", in: idle, state: "exited"),          // nothing running: no project
        container("loose", in: nil, state: "running"),         // no Compose label
    ], codeDirs: [base], config: config,
       windows: [Supervisor.Window(session: "api", sessionID: "$0", name: "web", id: "@0", panePID: 20)])

    #expect(projects.map(\.id.path) == [services.path, repo.path, configured.path, nested.path])   // heaviest first
    #expect(projects[2].name == "api")
    #expect(projects[2].state == .partial)
    #expect(projects[2].processes.map(\.name) == ["web"])       // folded into one, named after the window
    #expect(projects[2].processes[0].ports == [5173])
    #expect(projects[2].processes[0].memoryBytes == 41)
    #expect(projects[0].containers.map(\.id) == ["cache", "old"])
    #expect(projects[1].processes.map(\.id) == [10, 11])
    #expect(projects[1].containers.map(\.id) == ["db"])
    #expect(projects[1].branch == "feature/login")
    #expect(projects[1].totalRAM == 1021)
    #expect(other.map(\.id) == [13, 15])
}

@Test func aConfiguredProjectWithOnlyItsEditorRunningCanStart() throws {
    let root = URL(fileURLWithPath: "/tmp/api")
    let config = try ConfigStore.parse("projects: { api: { path: /tmp/api, processes: { web: x } } }").projects?["api"]
    let editor = DevProcess(id: 1, parent: 1, name: "Code Helper", command: "code", cwd: root, ports: [],
                            memoryBytes: 1, cpuPercent: 0, startedAt: .now)
    #expect(Project(id: root, name: "api", config: config, processes: [editor], containers: []).state == .partial)
    #expect(Project(id: root, name: "api", config: nil, processes: [editor], containers: []).state == .running)
}
