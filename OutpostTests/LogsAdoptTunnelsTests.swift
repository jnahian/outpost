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
