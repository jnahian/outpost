import Foundation

/// Turns captured packets into connections. The helper captures only TCP's SYN, FIN and RST, TLS handshakes,
/// QUIC's first packets and DNS answers, so bytes come from sequence numbers: a side's FIN carries its first
/// sequence number plus one plus every byte it sent.
struct ConnectionTracker {
    struct Connection {
        var id: Int64?   // the row, once stored
        let start: Date
        var end: Date?
        let transport: Packets.Transport
        let outbound: Bool
        let localAddress: String
        let localPort: UInt16
        let remoteAddress: String
        let remotePort: UInt16
        var host: String?
        var pid: Int32?
        var process: String?
        var via: String?   // the daemon that sent it for `process`, such as nsurlsessiond
        var bytesOut: Int64?
        var bytesIn: Int64?
        var localStart: UInt32?
        var remoteStart: UInt32?
        var localFinal: UInt32?
        var remoteFinal: UInt32?
        var changed = true
    }

    private(set) var connections: [String: Connection] = [:]
    private var names: [String: (name: String, asker: String?)] = [:]   // address to the name DNS gave it, and the app that asked

    mutating func add(_ packet: Packets.Captured, local: Set<String>) {
        guard let segment = Packets.segment(packet) else { return }
        if segment.transport == .udp, segment.sourcePort == 53 {
            // mDNSResponder receives every answer; the app it looked the name up for is the effective process.
            let asker = packet.effective.flatMap { $0.pid > 0 && !$0.name.isEmpty ? $0.name : nil }
            for answer in Packets.dnsAnswers(segment.payload) { names[answer.address] = (answer.name, asker) }
            if names.count > 50_000 { names.removeAll() }   // a bound; it refills from the next lookups
            return
        }
        // Traffic between two other addresses (a VM behind a bridge) counts as sent by its source.
        let fromHere = local.contains(segment.source) || !local.contains(segment.destination)
        let key = [segment.transport == .tcp ? "tcp" : "udp",
                   fromHere ? segment.source : segment.destination, String(fromHere ? segment.sourcePort : segment.destinationPort),
                   fromHere ? segment.destination : segment.source, String(fromHere ? segment.destinationPort : segment.sourcePort)].joined(separator: " ")
        let hello = segment.transport == .tcp ? Packets.serverName(segment.payload) : nil

        var connection: Connection
        if let existing = connections[key], existing.end == nil || !(segment.syn && !segment.ack) {   // a new SYN reuses a closed pair
            connection = existing
        } else {
            // A connection opened before the capture started shows up with a FIN alone: there is no start to count from.
            guard segment.transport == .udp || (segment.syn && !segment.ack) || hello != nil else { return }
            connection = Connection(start: packet.time, transport: segment.transport, outbound: fromHere,
                                    localAddress: fromHere ? segment.source : segment.destination,
                                    localPort: fromHere ? segment.sourcePort : segment.destinationPort,
                                    remoteAddress: fromHere ? segment.destination : segment.source,
                                    remotePort: fromHere ? segment.destinationPort : segment.sourcePort)
        }

        // An inbound packet is often the kernel's (pid 0) with the socket's owner as the effective process.
        let sender = packet.process.flatMap { $0.pid > 0 && !$0.name.isEmpty ? $0 : nil }
        if connection.pid == nil, let owner = packet.effective.flatMap({ $0.pid > 0 && !$0.name.isEmpty ? $0 : nil }) ?? sender {
            connection.pid = owner.pid
            connection.process = owner.name
            connection.via = sender.flatMap { $0.pid != owner.pid ? $0.name : nil }
            connection.changed = true
        }
        if let hello, connection.host != hello {
            connection.host = hello
            connection.changed = true
        } else if connection.host == nil, let name = names[connection.remoteAddress] {
            connection.host = name.name
            connection.changed = true
        }
        // A packet with no process (the app had exited, or the kernel sent it) falls back to the app that looked the host up.
        if connection.process == nil, let asker = names[connection.remoteAddress]?.asker {
            connection.process = asker
            connection.via = "DNS lookup"
            connection.changed = true
        }

        if segment.transport == .tcp, connection.end == nil {
            if segment.syn {
                if fromHere { connection.localStart = segment.sequence } else { connection.remoteStart = segment.sequence }
            }
            if segment.fin || segment.rst {
                // Only a FIN carries a count: a reset's sequence number can be anything the other side would accept.
                if segment.fin {
                    if fromHere { connection.localFinal = segment.sequence } else { connection.remoteFinal = segment.sequence }
                }
                if segment.rst || (connection.localFinal != nil && connection.remoteFinal != nil) {
                    connection.end = packet.time
                    connection.bytesOut = Self.sent(from: connection.localStart, to: connection.localFinal)
                    connection.bytesIn = Self.sent(from: connection.remoteStart, to: connection.remoteFinal)
                }
                connection.changed = true
            }
        }
        connections[key] = connection
    }

    /// Bytes between a side's SYN and its FIN. A gap past 2 GB is not a count.
    static func sent(from start: UInt32?, to final: UInt32?) -> Int64? {
        guard let start, let final else { return nil }
        let bytes = final &- start &- 1
        return bytes < 1 << 31 ? Int64(bytes) : nil
    }

    /// The connections that changed since the last call. Closed ones are forgotten; so is anything open for a day.
    mutating func takeChanges(now: Date) -> [(key: String, connection: Connection)] {
        let changed = connections.filter(\.value.changed).map { ($0.key, $0.value) }
        for (key, _) in changed { connections[key]?.changed = false }
        connections = connections.filter { $0.value.end == nil && now.timeIntervalSince($0.value.start) < 86_400 }
        return changed
    }

    /// The stored row of a connection that is still open.
    mutating func stored(_ key: String, as id: Int64) {
        connections[key]?.id = id
    }
}
