import Darwin
import Testing
@testable import Outpost

@Test func reportsThisProcess() async throws {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    defer { close(fd) }
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    let bound = withUnsafeMutablePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { pointer in
            bind(fd, pointer, length) == 0 && listen(fd, 1) == 0 && getsockname(fd, pointer, &length) == 0
        }
    }
    try #require(bound)
    let port = UInt16(bigEndian: address.sin_port)

    let me = try #require(await ProcessScanner().scan().first { $0.id == getpid() })
    #expect(me.ports.contains(port))
    #expect(me.cwd != nil)
    #expect(me.memoryBytes > 0)
    #expect(me.command.contains("Outpost"))
}
