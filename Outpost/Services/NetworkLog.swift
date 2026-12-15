import Darwin
import Foundation
import Security
import SQLite3

/// Every connection the capture helper saw, kept 90 days in SQLite, with the flags raised along the way.
/// Rows hold addresses, names, processes and byte counts; no payload is ever stored.
actor NetworkLog {
    struct Connection: Identifiable, Sendable {
        let id: Int64
        let start: Date
        let end: Date?
        let outbound: Bool
        let transport: String
        let remote: String     // the host's name, or its address when no name was seen
        let remotePort: Int
        let process: String
        let via: String?
        let bytesOut: Int64?
        let bytesIn: Int64?
    }

    struct Summary: Identifiable, Sendable {
        let name: String       // a process, or a host
        let connections: Int
        let others: Int        // hosts of a process, or processes of a host
        let bytesOut: Int64
        let bytesIn: Int64
        let firstSeen: Date
        let detail: String?    // a process's signature
        var id: String { name }
    }

    struct Flag: Identifiable, Sendable {
        let id: Int64
        let time: Date
        let kind: String
        let process: String
        let host: String?
        let detail: String
    }

    /// What a process's code signature says, as stored.
    enum Signature: String { case signed, adHoc = "ad-hoc", unsigned, invalid }

    static let retention: TimeInterval = 90 * 86_400
    static let largeUpload: Int64 = 50_000_000
    /// A process is learned for a day before a host new to it is flagged; until then every host is new.
    static let learning: TimeInterval = 86_400
    static let unknown = "unknown"
    /// Browsers reach a new domain with every site visited, so they raise no new-destination flag. Safari's
    /// traffic leaves through WebKit's networking process.
    static let browsers = ["Google Chrome", "Safari", "com.apple.WebKit", "firefox", "Firefox", "Arc", "Brave Browser",
                           "Microsoft Edge", "Opera", "Vivaldi", "Orion", "Zen"]

    nonisolated(unsafe) private var db: OpaquePointer?   // read by deinit, which runs once nothing else holds the log
    private var tracker = ConnectionTracker()
    private var pruned = Date.distantPast
    private var signatures: [String: Signature] = [:]

    init(path: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Outpost/network.sqlite")) {
        try? FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        var handle: OpaquePointer?
        guard sqlite3_open(path.path, &handle) == SQLITE_OK else { return }
        sqlite3_exec(handle, """
            PRAGMA journal_mode = WAL;
            CREATE TABLE IF NOT EXISTS connections (id INTEGER PRIMARY KEY, start REAL NOT NULL, end REAL, transport TEXT NOT NULL,
                outbound INTEGER NOT NULL, local_address TEXT NOT NULL, local_port INTEGER NOT NULL, remote_address TEXT NOT NULL,
                remote_port INTEGER NOT NULL, host TEXT, pid INTEGER, process TEXT, via TEXT, path TEXT, bytes_out INTEGER, bytes_in INTEGER);
            CREATE INDEX IF NOT EXISTS connections_start ON connections (start);
            CREATE TABLE IF NOT EXISTS processes (name TEXT NOT NULL, path TEXT NOT NULL, first_seen REAL NOT NULL, signature TEXT,
                PRIMARY KEY (name, path));
            CREATE TABLE IF NOT EXISTS destinations (process TEXT NOT NULL, host TEXT NOT NULL, first_seen REAL NOT NULL,
                last_seen REAL NOT NULL, PRIMARY KEY (process, host));
            CREATE TABLE IF NOT EXISTS flags (id INTEGER PRIMARY KEY, time REAL NOT NULL, kind TEXT NOT NULL, process TEXT NOT NULL,
                host TEXT, detail TEXT NOT NULL);
            CREATE INDEX IF NOT EXISTS flags_time ON flags (time);
            """, nil, nil, nil)
        db = handle
    }

    deinit { sqlite3_close(db) }

    /// Reads the files the helper has finished, stores what they hold, and deletes them. The newest file is still
    /// being written.
    func ingest(from directory: URL = CaptureHelper.directory) {
        let files = ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "pcapng" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .dropLast()
        guard !files.isEmpty else { return }
        let local = Self.localAddresses()
        // One file at a time, deleted once its connections are stored, so a quit loses none.
        for file in files {
            if let data = try? Data(contentsOf: file) {
                for packet in Packets.read([UInt8](data)) { tracker.add(packet, local: local) }
            }
            store(tracker.takeChanges(now: .now))
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Writes the tracker's changes, raising flags for what is new, in one transaction.
    func store(_ changes: [(key: String, connection: ConnectionTracker.Connection)]) {
        guard !changes.isEmpty else { return }
        run("BEGIN")
        for (key, var connection) in changes {
            if let id = connection.id {
                // A stored process stays (its full name came from its path then), unless it was only a guess from DNS.
                run("""
                    UPDATE connections SET end = ?, host = ?, pid = COALESCE(pid, ?),
                        process = CASE WHEN process IS NULL OR via IS 'DNS lookup' THEN ? ELSE process END,
                        via = CASE WHEN process IS NULL OR via IS 'DNS lookup' THEN ? ELSE via END,
                        bytes_out = ?, bytes_in = ? WHERE id = ?
                    """,
                    connection.end, connection.host, connection.pid, connection.process, connection.via, connection.bytesOut, connection.bytesIn, id)
            } else {
                let path = connection.pid.flatMap(Self.path)
                // pktap cuts a name at 16 characters ("Google Chrome He"): the executable's name is whole, and so is
                // the name of a process seen earlier while it still ran.
                if let name = connection.process, name.count >= 15 {
                    if let path, let file = path.split(separator: "/").last, file.hasPrefix(name) {
                        connection.process = String(file)
                    } else if let full = query("SELECT name FROM processes WHERE length(name) > ? AND substr(name, 1, ?) = ? ORDER BY name LIMIT 1",
                                               name.count, name.count, name, read: { Self.text($0, 0) }).first ?? nil {
                        connection.process = full
                    }
                }
                run("""
                    INSERT INTO connections (start, end, transport, outbound, local_address, local_port, remote_address, remote_port,
                        host, pid, process, via, path, bytes_out, bytes_in) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, connection.start, connection.end, connection.transport == .tcp ? "tcp" : "udp", connection.outbound,
                    connection.localAddress, Int(connection.localPort), connection.remoteAddress, Int(connection.remotePort),
                    connection.host, connection.pid, connection.process, connection.via, path, connection.bytesOut, connection.bytesIn)
                let id = sqlite3_last_insert_rowid(db)
                if connection.end == nil { tracker.stored(key, as: id) }
                noteProcess(connection.process ?? Self.unknown, path: path, at: connection.start)
                if connection.outbound { noteDestination(connection) }
            }
            if let sent = connection.bytesOut, sent >= Self.largeUpload {
                flag("Large upload", connection, "Sent \(sent.formatted(.byteCount(style: .file))) to \(connection.host ?? connection.remoteAddress) in one connection.")
            }
        }
        run("COMMIT")
        if pruned.timeIntervalSinceNow < -3600 { prune(before: .now.addingTimeInterval(-Self.retention)) }
    }

    func prune(before cutoff: Date) {
        run("BEGIN")
        run("DELETE FROM connections WHERE start < ?", cutoff)
        run("DELETE FROM flags WHERE time < ?", cutoff)
        run("DELETE FROM destinations WHERE last_seen < ?", cutoff)
        run("COMMIT")
        pruned = .now
    }

    /// A process seen for the first time is stored with its signature, and flagged when it has none or a broken one.
    private func noteProcess(_ name: String, path: String?, at time: Date) {
        guard query("SELECT 1 FROM processes WHERE name = ? AND path = ?", name, path ?? "", read: { _ in true }).isEmpty else { return }
        let signature = path.map(signature)
        run("INSERT INTO processes (name, path, first_seen, signature) VALUES (?, ?, ?, ?)", name, path ?? "", time, signature?.rawValue)
        // The first whole name longer than pktap's 16 characters replaces the cut one in what is already stored.
        if name.count > 16 {
            let cut = String(name.prefix(16))
            run("UPDATE connections SET process = ? WHERE process = ?", name, cut)
            run("UPDATE destinations SET process = ? WHERE process = ? AND host NOT IN (SELECT host FROM destinations WHERE process = ?)", name, cut, name)
            run("DELETE FROM destinations WHERE process = ?", cut)
            run("UPDATE flags SET process = ? WHERE process = ?", name, cut)
            run("UPDATE OR IGNORE processes SET name = ? WHERE name = ?", name, cut)
        }
        if let path, signature == .unsigned || signature == .invalid {
            run("INSERT INTO flags (time, kind, process, detail) VALUES (?, ?, ?, ?)", time, "Unsigned binary", name,
                 signature == .unsigned ? "\(path) has no code signature." : "\(path) has a signature that does not verify.")
        }
    }

    /// A domain a process has not reached before is flagged once the process is past its learning day.
    private func noteDestination(_ connection: ConnectionTracker.Connection) {
        let process = connection.process ?? Self.unknown
        let host = connection.host.map(Self.domain) ?? connection.remoteAddress
        let known = !query("SELECT 1 FROM destinations WHERE process = ? AND host = ?", process, host, read: { _ in true }).isEmpty
        if known {
            run("UPDATE destinations SET last_seen = ? WHERE process = ? AND host = ?", connection.start, process, host)
            return
        }
        run("INSERT INTO destinations (process, host, first_seen, last_seen) VALUES (?, ?, ?, ?)", process, host, connection.start, connection.start)
        let since = query("SELECT MIN(first_seen) FROM processes WHERE name = ?", process) { sqlite3_column_type($0, 0) == SQLITE_NULL ? nil : sqlite3_column_double($0, 0) }.first ?? nil
        if process != Self.unknown, !Self.browsers.contains(where: process.hasPrefix), !Self.isPrivate(connection.remoteAddress), let since, connection.start.timeIntervalSince1970 - since > Self.learning {
            flag("New destination", connection, "\(process) reached \(host) for the first time: \(connection.host ?? connection.remoteAddress), port \(connection.remotePort).")
        }
    }

    private func flag(_ kind: String, _ connection: ConnectionTracker.Connection, _ detail: String) {
        run("INSERT INTO flags (time, kind, process, host, detail) VALUES (?, ?, ?, ?, ?)",
            connection.end ?? connection.start, kind, connection.process ?? Self.unknown, connection.host ?? connection.remoteAddress, detail)
    }

    // MARK: Reading

    func connections(since: Date, matching search: String) -> [Connection] {
        query("""
            SELECT id, start, end, outbound, transport, COALESCE(host, remote_address), remote_port, COALESCE(process, ?), via, bytes_out, bytes_in
            FROM connections WHERE start >= ? AND (? = '' OR host LIKE ? OR remote_address LIKE ? OR process LIKE ?)
            ORDER BY start DESC LIMIT 1000
            """, Self.unknown, since, search, "%\(search)%", "%\(search)%", "%\(search)%") { row in
            Connection(id: sqlite3_column_int64(row, 0), start: Self.date(row, 1), end: Self.optionalDate(row, 2),
                       outbound: sqlite3_column_int(row, 3) != 0, transport: Self.text(row, 4) ?? "", remote: Self.text(row, 5) ?? "",
                       remotePort: Int(sqlite3_column_int(row, 6)), process: Self.text(row, 7) ?? Self.unknown, via: Self.text(row, 8),
                       bytesOut: Self.optionalInt(row, 9), bytesIn: Self.optionalInt(row, 10))
        }
    }

    func processes(since: Date, matching search: String) -> [Summary] {
        summaries("""
            SELECT COALESCE(c.process, ?) AS name, COUNT(*), COUNT(DISTINCT COALESCE(c.host, c.remote_address)), SUM(c.bytes_out), SUM(c.bytes_in),
                (SELECT MIN(first_seen) FROM processes p WHERE p.name = COALESCE(c.process, ?)),
                (SELECT group_concat(DISTINCT signature) FROM processes p WHERE p.name = COALESCE(c.process, ?))
            FROM connections c WHERE c.start >= ? AND (? = '' OR name LIKE ?) GROUP BY name
            """, Self.unknown, Self.unknown, Self.unknown, since, search, "%\(search)%")
    }

    func hosts(since: Date, matching search: String) -> [Summary] {
        summaries("""
            SELECT COALESCE(c.host, c.remote_address) AS name, COUNT(*), COUNT(DISTINCT c.process), SUM(c.bytes_out), SUM(c.bytes_in),
                (SELECT MIN(first_seen) FROM destinations d WHERE d.host = COALESCE(c.host, c.remote_address)), NULL
            FROM connections c WHERE c.start >= ? AND c.outbound = 1 AND (? = '' OR name LIKE ?) GROUP BY name
            """, since, search, "%\(search)%")
    }

    func flags(since: Date, matching search: String) -> [Flag] {
        query("""
            SELECT id, time, kind, process, host, detail FROM flags
            WHERE time >= ? AND (? = '' OR process LIKE ? OR host LIKE ? OR kind LIKE ?) ORDER BY time DESC LIMIT 1000
            """, since, search, "%\(search)%", "%\(search)%", "%\(search)%") { row in
            Flag(id: sqlite3_column_int64(row, 0), time: Self.date(row, 1), kind: Self.text(row, 2) ?? "", process: Self.text(row, 3) ?? "",
                 host: Self.text(row, 4), detail: Self.text(row, 5) ?? "")
        }
    }

    private func summaries(_ sql: String, _ values: (any Sendable)?...) -> [Summary] {
        query(sql, values: values) { row in
            Summary(name: Self.text(row, 0) ?? Self.unknown, connections: Int(sqlite3_column_int(row, 1)), others: Int(sqlite3_column_int(row, 2)),
                    bytesOut: sqlite3_column_int64(row, 3), bytesIn: sqlite3_column_int64(row, 4),
                    firstSeen: Self.optionalDate(row, 5) ?? .distantPast, detail: Self.text(row, 6))
        }
        .sorted { ($0.bytesOut, $0.connections) > ($1.bytesOut, $1.connections) }
    }

    // MARK: SQLite

    private func run(_ sql: String, _ values: (any Sendable)?...) { run(sql, values: values) }

    private func run(_ sql: String, values: [(any Sendable)?]) {
        _ = query(sql, values: values) { _ in () }
    }

    private func query<T>(_ sql: String, _ values: (any Sendable)?..., read: (OpaquePointer) -> T) -> [T] {
        query(sql, values: values, read: read)
    }

    private func query<T>(_ sql: String, values: [(any Sendable)?], read: (OpaquePointer) -> T) -> [T] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in values.enumerated() {
            let position = Int32(index + 1)
            switch value {
            case let value as String: sqlite3_bind_text(statement, position, value, -1, transient)
            case let value as Date: sqlite3_bind_double(statement, position, value.timeIntervalSince1970)
            case let value as Bool: sqlite3_bind_int(statement, position, value ? 1 : 0)
            case let value as Int: sqlite3_bind_int64(statement, position, Int64(value))
            case let value as Int32: sqlite3_bind_int64(statement, position, Int64(value))
            case let value as Int64: sqlite3_bind_int64(statement, position, value)
            default: sqlite3_bind_null(statement, position)
            }
        }
        var rows: [T] = []
        while sqlite3_step(statement) == SQLITE_ROW { rows.append(read(statement)) }
        return rows
    }

    private static func text(_ row: OpaquePointer, _ column: Int32) -> String? {
        sqlite3_column_text(row, column).map { String(cString: $0) }
    }

    private static func date(_ row: OpaquePointer, _ column: Int32) -> Date {
        Date(timeIntervalSince1970: sqlite3_column_double(row, column))
    }

    private static func optionalDate(_ row: OpaquePointer, _ column: Int32) -> Date? {
        sqlite3_column_type(row, column) == SQLITE_NULL ? nil : date(row, column)
    }

    private static func optionalInt(_ row: OpaquePointer, _ column: Int32) -> Int64? {
        sqlite3_column_type(row, column) == SQLITE_NULL ? nil : sqlite3_column_int64(row, column)
    }

    /// The registrable part of a host name, so a CDN's endless subdomains are one destination: `example.com` from
    /// `a.b.example.com`, and `example.co.uk` where the second label is a short one under a country code.
    static func domain(_ host: String) -> String {
        let labels = host.split(separator: ".")
        guard labels.count > 2 else { return host }
        let short = labels[labels.count - 2].count <= 3 && labels[labels.count - 1].count == 2
        return labels.suffix(short ? 3 : 2).joined(separator: ".")
    }

    /// An address that cannot leave this network: the LAN, link-local, a paired device's ULA, or CGNAT (Tailscale).
    /// A leak goes out to the internet, so these raise no new-destination flag.
    static func isPrivate(_ address: String) -> Bool {
        let parts = address.split(separator: ".").compactMap { Int($0) }
        if parts.count == 4 {
            return parts[0] == 10 || (parts[0] == 172 && (16...31).contains(parts[1])) || (parts[0] == 192 && parts[1] == 168)
                || (parts[0] == 169 && parts[1] == 254) || (parts[0] == 100 && (64...127).contains(parts[1]))
        }
        let lower = address.lowercased()
        return lower.hasPrefix("fe8") || lower.hasPrefix("fe9") || lower.hasPrefix("fea") || lower.hasPrefix("feb")
            || lower.hasPrefix("fc") || lower.hasPrefix("fd")
    }

    // MARK: The Mac

    /// This Mac's addresses, to tell what it sent from what it received.
    static func localAddresses() -> Set<String> {
        var found: Set<String> = []
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return found }
        defer { freeifaddrs(list) }
        for entry in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let address = entry?.pointee.ifa_addr else { continue }
            switch Int32(address.pointee.sa_family) {
            case AF_INET:
                address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                    var value = $0.pointee.sin_addr
                    found.insert(withUnsafeBytes(of: &value) { Packets.address(ArraySlice($0)) })
                }
            case AF_INET6:
                address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                    var value = $0.pointee.sin6_addr
                    found.insert(withUnsafeBytes(of: &value) { Packets.address(ArraySlice($0)) })
                }
            default:
                break
            }
        }
        return found
    }

    /// The executable of a process that is still running; a short-lived one is gone by the time its file is read.
    static func path(_ pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private func signature(_ path: String) -> Signature {
        if let known = signatures[path] { return known }
        var code: SecStaticCode?
        var result = Signature.invalid
        if SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code {
            switch SecStaticCodeCheckValidity(code, [], nil) {
            case errSecSuccess:
                var info: CFDictionary?
                SecCodeCopySigningInformation(code, SecCSFlags(rawValue: UInt32(kSecCSSigningInformation)), &info)
                let flags = ((info as? [String: Any])?[kSecCodeInfoFlags as String] as? UInt32) ?? 0
                result = flags & SecCodeSignatureFlags.adhoc.rawValue != 0 ? .adHoc : .signed
            case errSecCSUnsigned:
                result = .unsigned
            default:
                result = .invalid
            }
        }
        signatures[path] = result
        return result
    }
}
