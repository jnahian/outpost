import Foundation
import Testing
@testable import Outpost

/// An IPv4 TCP packet behind BSD loopback's 4-byte address family.
private func tcp(from: [UInt8], _ fromPort: UInt16, to: [UInt8], _ toPort: UInt16, flags: UInt8, sequence: UInt32, payload: [UInt8] = []) -> [UInt8] {
    var ip: [UInt8] = [0x45, 0, 0, 0, 0, 0, 0x40, 0, 64, 6, 0, 0] + from + to
    let total = 20 + 20 + payload.count
    ip[2] = UInt8(total >> 8); ip[3] = UInt8(total & 0xFF)
    let segment: [UInt8] = [UInt8(fromPort >> 8), UInt8(fromPort & 0xFF), UInt8(toPort >> 8), UInt8(toPort & 0xFF),
                            UInt8(sequence >> 24), UInt8(sequence >> 16 & 0xFF), UInt8(sequence >> 8 & 0xFF), UInt8(sequence & 0xFF),
                            0, 0, 0, 0, 0x50, flags, 0xFF, 0xFF, 0, 0, 0, 0]
    return [2, 0, 0, 0] + ip + segment + payload
}

private func udp(from: [UInt8], _ fromPort: UInt16, to: [UInt8], _ toPort: UInt16, payload: [UInt8]) -> [UInt8] {
    let ip: [UInt8] = [0x45, 0, 0, 0, 0, 0, 0x40, 0, 64, 17, 0, 0] + from + to
    let length = 8 + payload.count
    return [2, 0, 0, 0] + ip + [UInt8(fromPort >> 8), UInt8(fromPort & 0xFF), UInt8(toPort >> 8), UInt8(toPort & 0xFF),
                                UInt8(length >> 8), UInt8(length & 0xFF), 0, 0] + payload
}

private func be16(_ value: Int) -> [UInt8] { [UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)] }

/// A TLS record holding a ClientHello whose only extension is server_name.
private func clientHello(_ name: String) -> [UInt8] {
    let host = Array(name.utf8)
    let sni = be16(host.count + 3) + [0] + be16(host.count) + host
    let extensions = be16(0) + be16(sni.count) + sni
    let body: [UInt8] = [3, 3] + [UInt8](repeating: 7, count: 32) + [0] + be16(2) + [0x13, 0x01] + [1, 0] + be16(extensions.count) + extensions
    let handshake = [1, 0] + be16(body.count) + body
    return [0x16, 3, 1] + be16(handshake.count) + handshake
}

/// A DNS response to `name` with a CNAME and then an A record for `address`.
private func dnsResponse(_ name: String, cname: String, address: [UInt8]) -> [UInt8] {
    func encode(_ name: String) -> [UInt8] { name.split(separator: ".").flatMap { [UInt8($0.utf8.count)] + Array($0.utf8) } + [0] }
    let target = encode(cname)
    var message: [UInt8] = [0x12, 0x34, 0x81, 0x80] + be16(1) + be16(2) + be16(0) + be16(0)
    message += encode(name) + be16(1) + be16(1)
    message += [0xC0, 12] + be16(5) + be16(1) + [0, 0, 0, 60] + be16(target.count) + target
    message += [0xC0, 12 + UInt8(encode(name).count) + 4 + 12] + be16(1) + be16(1) + [0, 0, 0, 60] + be16(4) + address
    return message
}

private let mac: [UInt8] = [192, 168, 1, 20]
private let server: [UInt8] = [93, 184, 216, 34]

@Test func readsServerName() {
    #expect(Packets.serverName(clientHello("API.example.com")[...]) == "api.example.com")
    #expect(Packets.serverName(Array(clientHello("api.example.com").prefix(50))[...]) == nil)
}

@Test func readsDNSAnswersThroughACNAME() {
    let answers = Packets.dnsAnswers(dnsResponse("example.com", cname: "edge.cdn.net", address: server)[...])
    #expect(answers.map(\.address) == ["93.184.216.34"])
    #expect(answers.map(\.name) == ["example.com"])
}

@Test func readsPcapNGWithProcesses() {
    func block(_ type: UInt32, _ body: [UInt8]) -> [UInt8] {
        let length = UInt32(12 + body.count)
        return withUnsafeBytes(of: type.littleEndian, Array.init) + withUnsafeBytes(of: length.littleEndian, Array.init) + body + withUnsafeBytes(of: length.littleEndian, Array.init)
    }
    func le32(_ value: UInt32) -> [UInt8] { withUnsafeBytes(of: value.littleEndian, Array.init) }
    let packet = tcp(from: mac, 50000, to: server, 443, flags: 0x02, sequence: 1)
    let padded = packet + [UInt8](repeating: 0, count: (4 - packet.count % 4) % 4)
    let name = Array("curl".utf8)
    var file = block(0x0A0D_0D0A, le32(0x1A2B_3C4D) + [1, 0, 0, 0] + [UInt8](repeating: 0xFF, count: 8))
    file += block(1, [0, 0, 0, 0] + le32(65535))
    file += block(0x8000_0001, le32(4242) + [2, 0, 4, 0] + name + [0, 0, 0, 0])
    file += block(6, le32(0) + le32(0) + le32(1_000_000) + le32(UInt32(packet.count)) + le32(UInt32(packet.count)) + padded
                  + [0x01, 0x80, 4, 0] + le32(0) + [0, 0, 0, 0])

    let packets = Packets.read(file)
    #expect(packets.count == 1)
    #expect(packets.first?.process?.pid == 4242)
    #expect(packets.first?.process?.name == "curl")
    #expect(packets.first?.time == Date(timeIntervalSince1970: 1))
    let segment = packets.first.flatMap(Packets.segment)
    #expect(segment?.destination == "93.184.216.34")
    #expect(segment?.destinationPort == 443)
    #expect(segment?.syn == true)
}

@Test func countsBytesFromSequenceNumbers() throws {
    var tracker = ConnectionTracker()
    let local: Set = ["192.168.1.20"]
    func add(_ data: [UInt8], _ second: Double) {
        tracker.add(Packets.Captured(time: Date(timeIntervalSince1970: second), linkType: 0, data: data, process: (77, "node")), local: local)
    }
    add(udp(from: [192, 168, 1, 1], 53, to: mac, 5353, payload: dnsResponse("example.com", cname: "edge.cdn.net", address: server)), 0)
    add(tcp(from: mac, 50000, to: server, 443, flags: 0x02, sequence: 1000), 1)
    add(tcp(from: server, 443, to: mac, 50000, flags: 0x12, sequence: UInt32.max - 10), 1)
    add(tcp(from: mac, 50000, to: server, 443, flags: 0x11, sequence: 1000 + 1 + 300), 2)
    add(tcp(from: server, 443, to: mac, 50000, flags: 0x11, sequence: (UInt32.max - 10) &+ 1 &+ 7000), 3)

    let changes = tracker.takeChanges(now: Date(timeIntervalSince1970: 4))
    let connection = try #require(changes.first?.connection)
    #expect(changes.count == 1)
    #expect(connection.outbound)
    #expect(connection.host == "example.com")
    #expect(connection.process == "node")
    #expect(connection.bytesOut == 300)
    #expect(connection.bytesIn == 7000)   // across the wrap of the sequence number
    #expect(connection.end == Date(timeIntervalSince1970: 3))
    #expect(tracker.connections.isEmpty)
}

@Test func flagsNewHostsAndLargeUploads() async {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("outpost-network-\(UUID().uuidString).sqlite")
    // Within the 90 days, or the store's own pruning would delete the rows.
    let base = Date.now.addingTimeInterval(-10 * 86_400)
    func connection(_ host: String, at second: TimeInterval, sent: Int64, process: String = "node") -> (key: String, connection: ConnectionTracker.Connection) {
        var connection = ConnectionTracker.Connection(start: base + second, transport: .tcp, outbound: true,
                                                      localAddress: "192.168.1.20", localPort: 50000, remoteAddress: "93.184.216.34", remotePort: 443)
        connection.host = host
        connection.process = process
        connection.end = base + second + 1
        connection.bytesOut = sent
        connection.bytesIn = 10
        return ("k\(second)", connection)
    }
    // In its own scope, so the database is closed before its file is deleted.
    func check() async {
        let log = NetworkLog(path: path)
        let day: TimeInterval = 86_400
        await log.store([connection("a.example.com", at: 1000, sent: 10), connection("b.example.com", at: 2000, sent: 10),
                         connection("a.example.com", at: 1000, sent: 10, process: "Google Chrome Helper")])
        await log.store([connection("a.example.com", at: 1000 + 2 * day, sent: 60_000_000), connection("c.example.org", at: 1000 + 2 * day, sent: 10),
                         connection("d.example.com", at: 1000 + 2 * day, sent: 10),
                         connection("e.example.net", at: 1000 + 2 * day, sent: 10, process: "Google Chrome Helper")])

        let flags = await log.flags(since: .distantPast, matching: "")
        #expect(Set(flags.map(\.kind)) == ["Large upload", "New destination"])
        #expect(flags.filter { $0.kind == "New destination" }.map(\.host) == ["c.example.org"])
        let hosts = await log.hosts(since: .distantPast, matching: "example")
        #expect(hosts.count == 5)
        #expect(hosts.first?.name == "a.example.com")

        await log.prune(before: base + 1500)
        #expect(await log.connections(since: .distantPast, matching: "").count == 5)
    }
    await check()
    for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path.path + suffix) }
}

@Test func takesTheEffectiveProcessOfAKernelPacket() {
    var tracker = ConnectionTracker()
    let packet = Packets.Captured(time: .now, linkType: 0, data: tcp(from: server, 443, to: mac, 50000, flags: 0x02, sequence: 1),
                                  process: (0, "kernel_task"), effective: (70644, "curl"))
    tracker.add(packet, local: ["192.168.1.20"])
    let connection = tracker.connections.values.first
    #expect(connection?.process == "curl")
    #expect(connection?.via == nil)
    #expect(connection?.outbound == false)
}

@Test func groupsHostsByDomain() {
    #expect(NetworkLog.domain("a.b.example.com") == "example.com")
    #expect(NetworkLog.domain("cdn.example.co.uk") == "example.co.uk")
    #expect(NetworkLog.domain("example.com") == "example.com")
}

@Test func countsNoBytesFromAReset() throws {
    var tracker = ConnectionTracker()
    func add(_ data: [UInt8]) { tracker.add(Packets.Captured(time: .now, linkType: 0, data: data, process: (9, "gh")), local: ["192.168.1.20"]) }
    add(tcp(from: mac, 50001, to: server, 443, flags: 0x02, sequence: 100))
    add(tcp(from: mac, 50001, to: server, 443, flags: 0x04, sequence: 2_000_000_000))
    let connection = try #require(tracker.takeChanges(now: .now).first?.connection)
    #expect(connection.end != nil)
    #expect(connection.bytesOut == nil)
}

@Test func knowsPrivateAddresses() {
    #expect(NetworkLog.isPrivate("192.168.0.12"))
    #expect(NetworkLog.isPrivate("100.101.2.3"))
    #expect(NetworkLog.isPrivate("fd68:3ca2:db59::1"))
    #expect(NetworkLog.isPrivate("fe80::4904:1"))
    #expect(!NetworkLog.isPrivate("93.184.216.34"))
    #expect(!NetworkLog.isPrivate("2606:4700::6810:84e5"))
}
