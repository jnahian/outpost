import Darwin
import Foundation

/// Reads the pcap-ng files the capture helper writes, and the few things Outpost takes from a packet: its
/// addresses and ports, the TCP flags and sequence number, a TLS server name, and DNS answers. Never a payload.
enum Packets {
    /// A packet with the process the kernel tied it to. `effective` is the app a daemon sent it for.
    struct Captured {
        let time: Date
        let linkType: UInt16
        let data: [UInt8]
        var process: (pid: Int32, name: String)?
        var effective: (pid: Int32, name: String)?
    }

    /// Every packet of a pcap-ng file. Apple's process information blocks (type 0x80000001) are numbered in the
    /// order they appear in a section, and an enhanced packet block points at one with option 0x8001, and at the
    /// effective one with 0x8003.
    static func read(_ bytes: [UInt8]) -> [Captured] {
        var packets: [Captured] = []
        var big = false
        var interfaces: [(linkType: UInt16, unit: Double)] = []
        var processes: [(pid: Int32, name: String)] = []
        var offset = 0

        func u16(_ at: Int) -> UInt16 {
            big ? UInt16(bytes[at]) << 8 | UInt16(bytes[at + 1]) : UInt16(bytes[at + 1]) << 8 | UInt16(bytes[at])
        }
        func u32(_ at: Int) -> UInt32 {
            let value = UInt32(bytes[at]) | UInt32(bytes[at + 1]) << 8 | UInt32(bytes[at + 2]) << 16 | UInt32(bytes[at + 3]) << 24
            return big ? value.byteSwapped : value
        }
        // Options run from `start` to the block's trailing length: code, length, value padded to 4 bytes.
        func options(_ start: Int, _ end: Int) -> [(code: UInt16, value: ArraySlice<UInt8>)] {
            var found: [(UInt16, ArraySlice<UInt8>)] = []
            var at = start
            while at + 4 <= end {
                let code = u16(at), length = Int(u16(at + 2))
                if code == 0 || at + 4 + length > end { break }
                found.append((code, bytes[(at + 4)..<(at + 4 + length)]))
                at += 4 + (length + 3) & ~3
            }
            return found
        }

        while offset + 12 <= bytes.count {
            let type = u32(offset)
            if type == 0x0A0D_0D0A {   // section header: its byte-order magic decides how the rest is read
                big = bytes[offset + 8] == 0x1A
                interfaces = []
                processes = []
            }
            let length = Int(u32(offset + 4))
            guard length >= 12, length % 4 == 0, offset + length <= bytes.count else { break }
            let body = offset + 8, end = offset + length - 4

            switch type {
            case 1 where end - body >= 8:   // interface description
                var unit = 1e-6
                for option in options(body + 8, end) where option.code == 9 {
                    let resolution = option.value.first ?? 6
                    unit = resolution & 0x80 == 0 ? pow(10, -Double(resolution)) : pow(2, -Double(resolution & 0x7F))
                }
                interfaces.append((u16(body), unit))
            case 0x8000_0001 where end - body >= 4:   // Apple's process information
                let name = options(body + 4, end).first { $0.code == 2 }.map { String(decoding: $0.value.prefix { $0 != 0 }, as: UTF8.self) }
                processes.append((Int32(bitPattern: u32(body)), name ?? ""))
            case 6 where end - body >= 20:   // enhanced packet
                let interface = Int(u32(body))
                let captured = Int(u32(body + 12))
                guard interface < interfaces.count, body + 20 + captured <= end else { break }
                let ticks = Double(UInt64(u32(body + 4)) << 32 | UInt64(u32(body + 8)))
                var packet = Captured(time: Date(timeIntervalSince1970: ticks * interfaces[interface].unit),
                                      linkType: interfaces[interface].linkType,
                                      data: Array(bytes[(body + 20)..<(body + 20 + captured)]))
                for option in options(body + 20 + (captured + 3) & ~3, end) where option.value.count == 4 {
                    let index = Int(u32(option.value.startIndex))
                    guard index < processes.count else { continue }
                    if option.code == 0x8001 { packet.process = processes[index] }
                    if option.code == 0x8003 { packet.effective = processes[index] }
                }
                packets.append(packet)
            default:
                break
            }
            offset += length
        }
        return packets
    }

    enum Transport { case tcp, udp }

    /// The parts of an IP packet Outpost reads.
    struct Segment {
        let transport: Transport
        let source: String
        let destination: String
        let sourcePort: UInt16
        let destinationPort: UInt16
        var flags: UInt8 = 0   // TCP: FIN 0x01, SYN 0x02, RST 0x04, ACK 0x10
        var sequence: UInt32 = 0
        let payload: ArraySlice<UInt8>

        var syn: Bool { flags & 0x02 != 0 }
        var ack: Bool { flags & 0x10 != 0 }
        var fin: Bool { flags & 0x01 != 0 }
        var rst: Bool { flags & 0x04 != 0 }
    }

    /// Ethernet, BSD loopback (4-byte address family) and raw IP, the link types pktap hands over.
    static func segment(_ packet: Captured) -> Segment? {
        let data = packet.data
        var ip: Int
        switch packet.linkType {
        case 1:   // Ethernet, past one VLAN tag if there is one
            guard data.count >= 14 else { return nil }
            ip = data[12] == 0x81 && data[13] == 0x00 ? 18 : 14
        case 0: ip = 4
        case 12, 101, 228, 229: ip = 0
        default: return nil
        }
        guard data.count > ip else { return nil }

        let proto: UInt8, source: String, destination: String, transportStart: Int
        switch data[ip] >> 4 {
        case 4:
            let headerLength = Int(data[ip] & 0x0F) * 4
            guard data.count >= ip + 20, headerLength >= 20 else { return nil }
            guard data[ip + 6] & 0x1F == 0, data[ip + 7] == 0 else { return nil }   // a later fragment has no ports
            proto = data[ip + 9]
            source = address(data[(ip + 12)..<(ip + 16)])
            destination = address(data[(ip + 16)..<(ip + 20)])
            transportStart = ip + headerLength
        case 6:
            guard data.count >= ip + 40 else { return nil }
            proto = data[ip + 6]   // extension headers are rare enough to skip
            source = address(data[(ip + 8)..<(ip + 24)])
            destination = address(data[(ip + 24)..<(ip + 40)])
            transportStart = ip + 40
        default:
            return nil
        }

        let t = transportStart
        func port(_ at: Int) -> UInt16 { UInt16(data[at]) << 8 | UInt16(data[at + 1]) }
        switch proto {
        case 6 where data.count >= t + 20:
            let headerLength = Int(data[t + 12] >> 4) * 4
            let sequence = UInt32(data[t + 4]) << 24 | UInt32(data[t + 5]) << 16 | UInt32(data[t + 6]) << 8 | UInt32(data[t + 7])
            return Segment(transport: .tcp, source: source, destination: destination, sourcePort: port(t), destinationPort: port(t + 2),
                           flags: data[t + 13], sequence: sequence, payload: data[min(data.count, t + headerLength)...])
        case 17 where data.count >= t + 8:
            return Segment(transport: .udp, source: source, destination: destination, sourcePort: port(t), destinationPort: port(t + 2),
                           payload: data[(t + 8)...])
        default:
            return nil
        }
    }

    static func address(_ bytes: ArraySlice<UInt8>) -> String {
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        Array(bytes).withUnsafeBytes { _ = inet_ntop(bytes.count == 4 ? AF_INET : AF_INET6, $0.baseAddress, &buffer, socklen_t(buffer.count)) }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// The server name in a TLS ClientHello, when the hello starts in this segment and the name falls inside it.
    static func serverName(_ payload: ArraySlice<UInt8>) -> String? {
        let p = Array(payload)
        // Record header (5), handshake type 1 and length (4), version (2), random (32).
        guard p.count > 43, p[0] == 0x16, p[5] == 0x01 else { return nil }
        var at = 43
        func skip(_ lengthBytes: Int) -> Bool {
            guard at + lengthBytes <= p.count else { return false }
            let length = p[at..<(at + lengthBytes)].reduce(0) { $0 << 8 | Int($1) }
            at += lengthBytes + length
            return at <= p.count
        }
        guard skip(1), skip(2), skip(1), at + 2 <= p.count else { return nil }   // session id, cipher suites, compression
        let end = min(p.count, at + 2 + (Int(p[at]) << 8 | Int(p[at + 1])))
        at += 2
        while at + 4 <= end {
            let type = Int(p[at]) << 8 | Int(p[at + 1]), length = Int(p[at + 2]) << 8 | Int(p[at + 3])
            at += 4
            if type == 0 {   // server_name: list length (2), name type (1), name length (2), name
                guard at + 5 <= end, p[at + 2] == 0 else { return nil }
                let nameLength = Int(p[at + 3]) << 8 | Int(p[at + 4])
                guard at + 5 + nameLength <= end else { return nil }
                return String(decoding: p[(at + 5)..<(at + 5 + nameLength)], as: UTF8.self).lowercased()
            }
            at += length
        }
        return nil
    }

    /// The addresses a DNS response gives for the name that was asked, as (address, name) pairs. A CNAME chain
    /// still maps each address to the name the app looked up.
    static func dnsAnswers(_ payload: ArraySlice<UInt8>) -> [(address: String, name: String)] {
        let p = Array(payload)
        guard p.count >= 12, p[2] & 0x80 != 0, p[4] == 0, p[5] == 1 else { return [] }   // a response with one question
        let answers = Int(p[6]) << 8 | Int(p[7])

        // A name, following compression pointers; returns the name and where the record continues.
        func name(at start: Int) -> (String, Int)? {
            var labels: [String] = [], at = start, next: Int?, jumps = 0
            while at < p.count {
                let length = Int(p[at])
                if length == 0 { return (labels.joined(separator: "."), next ?? at + 1) }
                if length & 0xC0 == 0xC0 {
                    guard at + 1 < p.count, jumps < 16 else { return nil }
                    next = next ?? at + 2
                    at = (length & 0x3F) << 8 | Int(p[at + 1])
                    jumps += 1
                    continue
                }
                guard at + 1 + length <= p.count else { return nil }
                labels.append(String(decoding: p[(at + 1)...(at + length)], as: UTF8.self))
                at += 1 + length
            }
            return nil
        }

        guard let (asked, afterName) = name(at: 12) else { return [] }
        var at = afterName + 4   // type and class
        var found: [(String, String)] = []
        for _ in 0..<answers {
            guard let (_, afterOwner) = name(at: at), afterOwner + 10 <= p.count else { break }
            let type = Int(p[afterOwner]) << 8 | Int(p[afterOwner + 1])
            let length = Int(p[afterOwner + 8]) << 8 | Int(p[afterOwner + 9])
            let data = afterOwner + 10
            guard data + length <= p.count else { break }
            if (type == 1 && length == 4) || (type == 28 && length == 16) {
                found.append((address(p[data..<(data + length)]), asked.lowercased()))
            }
            at = data + length
        }
        return found
    }
}
