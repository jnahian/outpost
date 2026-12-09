import Foundation
import Yams

/// Works out what a cloudflared process exposes.
enum TunnelFinder {
    /// `log` is the process's Outpost log: a quick tunnel prints its address there and nowhere else.
    static func tunnels(command: String, log: URL?) -> [Tunnel] {
        let arguments = command.split(separator: " ").map(String.init)
        func value(of flag: String) -> String? {
            if let inline = arguments.first(where: { $0.hasPrefix(flag + "=") }) { return String(inline.dropFirst(flag.count + 1)) }
            return arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        if let target = value(of: "--url") {
            // The address is printed in the first lines of the log.
            let head = log.flatMap { try? FileHandle(forReadingFrom: $0) }.flatMap { try? $0.read(upToCount: 65_536) }
            return [Tunnel(hostname: head.flatMap { quickHostname(in: String(decoding: $0, as: UTF8.self)) }, localPort: port(of: target))]
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cloudflared")
        let candidates = value(of: "--config").map { [URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)] }
            ?? [home.appendingPathComponent("config.yml"), home.appendingPathComponent("config.yaml")]
        let rules = candidates.lazy.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.first.map(ingress) ?? []
        return rules.isEmpty ? [Tunnel()] : rules
    }

    /// The hostname rules of a cloudflared config file. The catch-all rule has no hostname and is left out.
    static func ingress(_ yaml: String) -> [Tunnel] {
        struct File: Decodable {
            struct Rule: Decodable {
                var hostname: String?
                var service: String?
            }
            var ingress: [Rule]?
        }
        let rules = (try? YAMLDecoder().decode(File.self, from: yaml))?.ingress ?? []
        return rules.filter { $0.hostname != nil }.map { Tunnel(hostname: $0.hostname, localPort: $0.service.flatMap(port)) }
    }

    static func quickHostname(in log: String) -> String? {
        log.firstMatch(of: /https:\/\/([a-z0-9-]+\.trycloudflare\.com)/).map { String($0.1) }
    }

    private static func port(of service: String) -> UInt16? {
        URLComponents(string: service)?.port.flatMap(UInt16.init(exactly:))
    }
}
