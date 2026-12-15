import Foundation

/// The one part of network tracking that runs as root: a launchd daemon that runs Apple's own tcpdump on every
/// interface through pktap, which tags each packet with the process that sent or received it. tcpdump drops to
/// the user once the capture is open, and writes a file every 30 seconds that Outpost reads and deletes.
///
/// The filter keeps only what names a connection: TCP's SYN, FIN and RST, the first record of a TLS handshake
/// (the ClientHello, with the server's name), QUIC's long-header packets, and DNS answers. Loopback is left
/// out. Payloads stay in the packets only as far as the 1600-byte cut, and only until the file is read.
enum CaptureHelper {
    static let label = "local.outpost.capture"
    static let plist = URL(fileURLWithPath: "/Library/LaunchDaemons/\(label).plist")
    static let directory = URL(fileURLWithPath: "/Library/Application Support/Outpost/capture")

    // tcp[] and udp[] only match IPv4, so IPv6 reads its fixed header: next header at 6, ports at 40, TCP flags at 53.
    static let filter = """
        not (net 127.0.0.0/8 or ip6 host ::1) and (udp src port 53 \
        or tcp[tcpflags] & (tcp-syn|tcp-fin|tcp-rst) != 0 \
        or (tcp dst port 443 and tcp[((tcp[12] & 0xf0) >> 2)] = 0x16) \
        or (udp dst port 443 and udp[8] & 0x80 != 0) \
        or (ip6[6] = 6 and (ip6[53] & 7 != 0 or (ip6[42:2] = 443 and ip6[40 + ((ip6[52] & 0xf0) >> 2)] = 0x16))) \
        or (ip6[6] = 17 and ip6[42:2] = 443 and ip6[48] & 0x80 != 0))
        """

    static var installed: Bool { FileManager.default.fileExists(atPath: plist.path) }

    /// The helper is writing when a capture file changed in the last minute.
    static var capturing: Bool {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.contains { ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSinceNow ?? -.infinity) > -60 }
    }

    static func daemon(user: String) -> String {
        let arguments = ["/usr/sbin/tcpdump", "-i", "pktap,all", "-n", "-s", "1600", "-Z", user, "-G", "30",
                         "-w", directory.path + "/%s.pcapng", filter]
        func escape(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        return """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
              <key>Label</key><string>\(label)</string>
              <key>ProgramArguments</key>
              <array>
            \(arguments.map { "    <string>\(escape($0))</string>" }.joined(separator: "\n"))
              </array>
              <key>RunAtLoad</key><true/>
              <key>KeepAlive</key><true/>
              <key>StandardErrorPath</key><string>/Library/Application Support/Outpost/capture.log</string>
            </dict>
            </plist>
            """
    }

    /// The shell script that installs the daemon, run once as root.
    static func installScript(user: String) -> String {
        """
        set -e
        mkdir -p '\(directory.path)'
        chown '\(user)':staff '\(directory.path)'
        chmod 700 '\(directory.path)'
        cat > '\(plist.path)' <<'PLIST'
        \(daemon(user: user))
        PLIST
        chown root:wheel '\(plist.path)'
        chmod 644 '\(plist.path)'
        launchctl bootout system/\(label) 2>/dev/null || true
        launchctl bootstrap system '\(plist.path)'
        """
    }

    static let removeScript = """
        launchctl bootout system/\(label) 2>/dev/null || true
        rm -f '\(plist.path)'
        rm -rf '\(directory.path)' '/Library/Application Support/Outpost/capture.log'
        """

    static func install() async throws { try await asAdministrator(installScript(user: NSUserName())) }
    static func remove() async throws { try await asAdministrator(removeScript) }

    /// Runs a script as root after macOS asks for an administrator's password.
    private static func asAdministrator(_ script: String) async throws {
        let quoted = script.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        try await Tool.check(["osascript", "-e", "do shell script \"\(quoted)\" with administrator privileges"])
    }
}
