import AsyncHTTPClient
import Foundation

/// The Docker Engine API over Colima's Unix socket.
struct DockerClient: Sendable {
    let socketPath: String

    struct Failure: Error {
        let status: UInt
    }

    func containers() async throws -> [Container] {
        struct Listed: Decodable {
            let Id: String
            let Names: [String]
            let Image: String
            let State: String
            let Status: String
            let Labels: [String: String]?
            let Ports: [Port]?

            struct Port: Decodable {
                let PublicPort: UInt16?
            }
        }
        let body = try await send("/containers/json?all=true").body.collect(upTo: 1 << 24)
        return try JSONDecoder().decode([Listed].self, from: Data(body.readableBytesView)).map { listed in
            let labels = listed.Labels ?? [:]
            return Container(
                id: listed.Id,
                name: String((listed.Names.first ?? listed.Id).drop { $0 == "/" }),
                service: labels["com.docker.compose.service"],
                image: listed.Image,
                state: listed.State,
                status: listed.Status,
                ports: Set((listed.Ports ?? []).compactMap(\.PublicPort)).sorted(),   // IPv4 and IPv6 bindings repeat
                workingDir: labels["com.docker.compose.project.working_dir"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            )
        }
    }

    /// Images, volumes, networks and build cache. `/system/df` also measures each volume.
    func inventory() async throws -> DockerInventory {
        let df = try await send("/system/df").body.collect(upTo: 1 << 24)
        let networks = try await send("/networks").body.collect(upTo: 1 << 22)
        return try DockerInventory.parse(df: Data(df.readableBytesView), networks: Data(networks.readableBytesView))
    }

    /// Calls `onChange` each time any container changes state, until the daemon closes the stream.
    func watch(onChange: @Sendable () async -> Void) async throws {
        let filters = #"{"type":["container"]}"#.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        for try await _ in try await send("/events?filters=\(filters)", timeoutSeconds: 365 * 86_400).body {
            await onChange()
        }
    }

    /// One sample. The daemon takes about a second to answer, because it measures CPU over that second.
    func stats(_ id: String) async throws -> (memoryBytes: UInt64, cpuPercent: Double) {
        struct Stats: Decodable {
            let cpu_stats: CPU
            let precpu_stats: CPU
            let memory_stats: Memory

            struct CPU: Decodable {
                let cpu_usage: Usage
                let system_cpu_usage: UInt64?
                let online_cpus: Int?

                struct Usage: Decodable {
                    let total_usage: UInt64
                }
            }

            struct Memory: Decodable {
                let usage: UInt64?
                let stats: [String: UInt64]?
            }
        }
        let body = try await send("/containers/\(id)/stats?stream=false").body.collect(upTo: 1 << 20)
        let stats = try JSONDecoder().decode(Stats.self, from: Data(body.readableBytesView))

        // The same sums `docker stats` does: page cache is not counted, CPU is percent of one core.
        let memory = (stats.memory_stats.usage ?? 0) &- (stats.memory_stats.stats?["inactive_file"] ?? 0)
        var cpu = 0.0
        if let system = stats.cpu_stats.system_cpu_usage, let earlier = stats.precpu_stats.system_cpu_usage, system > earlier,
           stats.cpu_stats.cpu_usage.total_usage >= stats.precpu_stats.cpu_usage.total_usage {
            let used = Double(stats.cpu_stats.cpu_usage.total_usage - stats.precpu_stats.cpu_usage.total_usage)
            cpu = used / Double(system - earlier) * Double(stats.cpu_stats.online_cpus ?? 1) * 100
        }
        return (memory, cpu)
    }

    /// The last 1,000 lines a container printed at or after `since` (Unix seconds), stdout and stderr together.
    func logs(_ id: String, since: Int) async throws -> String {
        let body = try await send("/containers/\(id)/logs?stdout=1&stderr=1&tail=1000&since=\(since)").body.collect(upTo: 16 << 20)
        return Self.logText(Array(body.readableBytesView))
    }

    /// Without a TTY the daemon sends frames: stream (1 byte), three zero bytes, payload length (4 bytes), payload.
    /// With a TTY it sends the text as is.
    static func logText(_ bytes: [UInt8]) -> String {
        var text = [UInt8]()
        var index = 0
        while index + 8 <= bytes.count, bytes[index] <= 2, bytes[index + 1...index + 3].allSatisfy({ $0 == 0 }) {
            let length = bytes[index + 4..<index + 8].reduce(0) { $0 << 8 | Int($1) }
            text += bytes[index + 8..<min(index + 8 + length, bytes.count)]
            index += 8 + length
        }
        return String(decoding: index >= bytes.count ? text : bytes, as: UTF8.self)
    }

    func perform(_ action: ContainerAction, on id: String) async throws {
        _ = try await send("/containers/\(id)/\(action.rawValue)", post: true)
    }

    private func send(_ path: String, post: Bool = false, timeoutSeconds: Int64 = 30) async throws -> HTTPClientResponse {
        // http+unix://<percent-encoded socket path><request path>
        let socket = socketPath.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        var request = HTTPClientRequest(url: "http+unix://\(socket)\(path)")
        request.headers.add(name: "Host", value: "localhost")   // the default, the socket path, is rejected as malformed
        if post { request.method = .POST }
        let response = try await HTTPClient.shared.execute(request, timeout: .seconds(timeoutSeconds))
        // 304 is "already started" or "already stopped".
        guard (200..<300).contains(response.status.code) || response.status.code == 304 else {
            throw Failure(status: response.status.code)
        }
        return response
    }
}
