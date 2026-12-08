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

    func process(_ pid: pid_t, parent: pid_t = 1, cwd: URL, ports: [UInt16] = []) -> DevProcess {
        DevProcess(id: pid, parent: parent, name: "p\(pid)", cwd: cwd, ports: ports, startedAt: .now)
    }
    let (projects, other) = ProjectMapper.map([
        process(10, cwd: repo.appendingPathComponent("apps/web"), ports: [3000]),  // subdirectory of the repo
        process(11, parent: 10, cwd: outside),                                     // inherits from its parent
        process(12, cwd: nested),                                                  // innermost repo wins
        process(13, cwd: outside, ports: [5432]),                                  // no repo, has a port
        process(14, cwd: outside),                                                 // no repo, no port: dropped
        process(15, cwd: brew, ports: [3306]),                                     // repo outside the code dirs
    ], codeDirs: [base])

    #expect(projects.map(\.id.path) == [nested.path, repo.path])
    #expect(projects[1].processes.map(\.id) == [10, 11])
    #expect(other.map(\.id) == [13, 15])
}
