import Foundation
import Testing
@testable import Outpost

@Test func readsTunnelsFromACloudflaredConfig() {
    let tunnels = TunnelFinder.ingress("""
    tunnel: shop-dev
    ingress:
      - hostname: shop.example.com
        service: http://localhost:3000
      - hostname: api.example.com
        service: http://localhost:8080
      - service: http_status:404
    """)
    #expect(tunnels == [Tunnel(hostname: "shop.example.com", localPort: 3000), Tunnel(hostname: "api.example.com", localPort: 8080)])
}

@Test func readsAQuickTunnelFromItsLog() throws {
    let log = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: log) }
    try "INF |  https://calm-river-demo.trycloudflare.com  |\n".write(to: log, atomically: true, encoding: .utf8)
    #expect(TunnelFinder.tunnels(command: "cloudflared tunnel --url http://localhost:5173", log: log)
        == [Tunnel(hostname: "calm-river-demo.trycloudflare.com", localPort: 5173)])
    #expect(TunnelFinder.tunnels(command: "cloudflared tunnel --url=http://localhost:5173", log: nil) == [Tunnel(localPort: 5173)])
}

@Test func coloursAnsiTextAndDropsOtherSequences() {
    let text = ANSI.attributed("plain \u{1B}[32mgreen\u{1B}[0m \u{1B}[2K\u{1B}]0;title\u{07}end")
    #expect(String(text.characters) == "plain green end")
    #expect(text.runs.map(\.foregroundColor) == [Theme.code, Theme.green, Theme.code])
}

@Test func adoptAddsAProcessAndKeepsTheRest() throws {
    let yaml = "settings:\n  code_dirs: [~/code]\nprojects:\n  shop:\n    path: ~/code/shop\n    processes:\n      web: pnpm dev\n"
    var updated = try ConfigStore.adding(process: "web", cmd: "pnpm worker", cwd: "apps/worker", to: "shop", at: "~/code/shop", in: yaml)
    updated = try ConfigStore.adding(process: "node", cmd: "node server.js", cwd: nil, to: "blog", at: "~/code/blog", in: updated)
    let config = try ConfigStore.parse(updated)
    #expect(config.settings?.codeDirs == ["~/code"])
    #expect(config.projects?["shop"]?.processes?["web"]?.cmd == "pnpm dev")
    #expect(config.projects?["shop"]?.processes?["web-2"]?.cwd == "apps/worker")
    #expect(config.projects?["blog"]?.path == "~/code/blog")
    #expect(config.projects?["blog"]?.processes?["node"]?.cmd == "node server.js")
    #expect(try ConfigStore.parse(ConfigStore.adding(process: "a", cmd: "b", cwd: nil, to: "p", at: "/p", in: "")).projects?["p"]?.path == "/p")
}

@Test func readsFramedAndPlainDockerLogs() {
    let framed: [UInt8] = [1, 0, 0, 0, 0, 0, 0, 3] + Array("ok\n".utf8) + [2, 0, 0, 0, 0, 0, 0, 4] + Array("err\n".utf8)
    #expect(DockerClient.logText(framed) == "ok\nerr\n")
    #expect(DockerClient.logText(Array("from a tty\n".utf8)) == "from a tty\n")
    #expect(DockerClient.logText([]) == "")
}

@Test func capsALogAtItsLastFiveMegabytes() throws {
    let window = Supervisor.Window(session: "outpost-test", sessionID: "$0", name: "big", id: "@0", panePID: 0)
    let log = Supervisor.logURL(project: window.session, process: window.name)
    try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: log.deletingLastPathComponent()) }
    try (Data(repeating: 65, count: 6 << 20) + Data(repeating: 66, count: 5 << 20)).write(to: log)
    Supervisor().trimLogs(of: [window], cap: 10 << 20)
    #expect(try Data(contentsOf: log) == Data(repeating: 66, count: 5 << 20))
}

@Test func findsTheFileAProcessStartedElsewhereWritesTo() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let output = directory.appendingPathComponent("out.txt"), log = directory.appendingPathComponent("app.log")
    FileManager.default.createFile(atPath: output.path, contents: nil)

    func run(_ script: String, stdout: FileHandle) throws -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script]
        process.standardOutput = stdout
        try process.run()
        return process
    }
    let redirected = try run("sleep 5", stdout: try FileHandle(forWritingTo: output))
    let logging = try run("exec 3>>'\(log.path)'; sleep 5", stdout: FileHandle.nullDevice)
    defer { redirected.terminate(); logging.terminate() }
    try await Task.sleep(for: .milliseconds(300))

    guard case .file(let found) = await ExternalLog.find(redirected.processIdentifier) else { Issue.record("no file"); return }
    #expect(found.resolvingSymlinksInPath() == output.resolvingSymlinksInPath())
    guard case .file(let foundLog) = await ExternalLog.find(logging.processIdentifier) else { Issue.record("no log"); return }
    #expect(foundLog.resolvingSymlinksInPath() == log.resolvingSymlinksInPath())
}

@Test func matchesATerminalToItsTmuxPane() {
    let output = "/dev/ttys003\t%0\n/dev/ttys007\t%4\n"
    #expect(ExternalLog.paneID(of: "/dev/ttys007", in: output) == "%4")
    #expect(ExternalLog.paneID(of: "/dev/ttys001", in: output) == nil)
}
