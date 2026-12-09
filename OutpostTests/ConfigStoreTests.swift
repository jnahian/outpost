import Foundation
import Testing
@testable import Outpost

@Test func parsesBothProcessForms() throws {
    let config = try ConfigStore.parse("""
    settings:
      code_dirs: [~/code]
      colima_profile: work
      terminal: iTerm
    projects:
      shop:
        path: /tmp/shop/
        processes:
          web: pnpm dev
          worker: { cmd: pnpm worker, cwd: apps/worker }
        docker:
          compose: docker-compose.yml
          services: [postgres]
        env:
          PORT: 3000
    """)
    let shop = try #require(config.projects?["shop"])
    #expect(config.settings?.codeDirs == ["~/code"])
    #expect(config.settings?.colimaProfile == "work")
    #expect(config.settings?.terminal == "iTerm")
    #expect(shop.root.path == "/tmp/shop")
    #expect(shop.processes?["web"]?.cmd == "pnpm dev")
    #expect(shop.processes?["worker"]?.cwd == "apps/worker")
    #expect(shop.docker?.services == ["postgres"])
    #expect(shop.env == ["PORT": "3000"])
}

@Test func reportsTheLineOfASyntaxError() {
    do {
        _ = try ConfigStore.parse("projects:\n  shop: [")
        Issue.record("a broken file parsed")
    } catch {
        #expect(ConfigStore.describe(error).hasPrefix("3:1:"))
    }
}

@Test func startsListsAndStopsATmuxWindow() async throws {
    let supervisor = Supervisor(socket: "outpost-test")
    try await supervisor.start("web", command: "sleep 60", in: URL(fileURLWithPath: "/tmp"), environment: ["A": "b"], project: "outpost-test")
    try await supervisor.start("worker", command: "sleep 60", in: URL(fileURLWithPath: "/tmp"), environment: [:], project: "outpost-test")
    let windows = await supervisor.windows()
    #expect(windows.map(\.name) == ["web", "worker"])
    #expect(Set(windows.map(\.session)) == ["outpost-test"])
    for window in windows { await supervisor.stop(window) }
    #expect(await supervisor.windows().isEmpty)
}
