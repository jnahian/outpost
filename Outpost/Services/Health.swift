import Darwin
import Foundation
import Yams

/// What the Health section checks: the tools Outpost runs, the Mac's memory and disk, and each project's Node and .env.
enum Health {
    struct Check: Identifiable, Sendable {
        enum Level: Sendable { case ok, off, warning, failing }   // green, grey, amber, red

        let name: String
        let level: Level
        let detail: String
        var fix: String?       // a command that fixes it
        var id: String { name + detail }   // two projects can want the same port
    }

    /// The first line a tool prints about its version, or nil when it is not installed.
    static func version(_ arguments: [String], environment: [String: String] = [:]) async -> String? {
        guard let (code, output) = try? await Tool.run(arguments, environment: environment), code == 0 else { return nil }
        return output.split(separator: "\n").first.map(String.init)
    }

    /// 1 normal, 2 warning, 4 critical, as the kernel reports memory pressure; and the swap in use.
    static func memory() -> (pressure: Int32, swapUsed: UInt64) {
        var pressure: Int32 = 0, swap = xsw_usage()
        var size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &pressure, &size, nil, 0)
        size = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &swap, &size, nil, 0)
        return (pressure, swap.xsu_used)
    }

    static func freeDisk() -> (available: Int64, total: Int64)? {
        let volume = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        guard let available = volume?.volumeAvailableCapacityForImportantUsage, let total = volume?.volumeTotalCapacity else { return nil }
        return (available, Int64(total))
    }

    /// The host ports a Compose file publishes, from the short forms "5434:5432" and "127.0.0.1:5434:5432".
    /// A bare "5432" gets a random host port, and a port written with a variable is unknown, so both are left out.
    static func composePorts(_ yaml: String, services wanted: [String]?) -> [UInt16] {
        guard let file = (try? Yams.load(yaml: yaml)) as? [String: Any], let services = file["services"] as? [String: Any] else { return [] }
        return services.filter { wanted?.contains($0.key) ?? true }.values.flatMap { service -> [UInt16] in
            ((service as? [String: Any])?["ports"] as? [Any] ?? []).compactMap { entry in
                let parts = "\(entry)".split(separator: "/")[0].split(separator: ":")
                return parts.count > 1 ? UInt16(parts[parts.count - 2]) : nil
            }
        }
    }

    /// The ports a project's env names: PORT, API_PORT and the like.
    static func envPorts(_ env: [String: String]?) -> [UInt16] {
        (env ?? [:]).filter { $0.key.uppercased().hasSuffix("PORT") }.compactMap { UInt16($0.value) }
    }

    /// The formulae and casks with a newer version, by name; nil when brew does not run. Homebrew's index is read
    /// as the last brew command left it: updating it would go to the network and change it.
    static func outdated() async -> [String]? {
        // Homebrew prints tap deprecation warnings on stderr, which would break the JSON.
        let run = try? await Tool.run(["sh", "-c", "brew outdated --json=v2 2>/dev/null"], environment: ["HOMEBREW_NO_AUTO_UPDATE": "1"])
        guard let run, run.code == 0 else { return nil }
        return try? outdated(run.output)
    }

    static func outdated(_ json: String) throws -> [String] {
        struct Package: Decodable { let name: String }
        struct Outdated: Decodable { let formulae: [Package], casks: [Package] }
        let list = try JSONDecoder().decode(Outdated.self, from: Data(json.utf8))
        return (list.formulae + list.casks).map(\.name)
    }

    /// The Node versions a folder's files ask for: .nvmrc, .node-version, .tool-versions and engines in package.json.
    static func nodeWanted(in folder: URL) -> [(file: String, range: String)] {
        func lines(_ name: String) -> [String] {
            let text = (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? ""
            return text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("#") }
        }
        var wanted: [(file: String, range: String)] = []
        for name in [".nvmrc", ".node-version"] {
            if let line = lines(name).first { wanted.append((name, line)) }
        }
        if let line = lines(".tool-versions").map({ $0.split(separator: " ") }).first(where: { ["nodejs", "node"].contains($0[0]) }), line.count > 1 {
            wanted.append((".tool-versions", String(line[1])))
        }
        let package = try? JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("package.json"))) as? [String: Any]
        if let node = (package?["engines"] as? [String: Any])?["node"] as? String { wanted.append(("package.json", node)) }
        return wanted
    }

    /// The Node a login shell finds in each folder, as Start's processes get it. A folder with none is left out.
    static func nodes(in folders: [URL]) async -> [URL: [Int]] {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        return await withTaskGroup(of: (URL, [Int]?).self) { group in
            for folder in folders {
                group.addTask {
                    let output = (try? await Tool.run([shell, "-lic", "node --version"], in: folder))?.output ?? ""
                    // Shell startup files can print too: the version is the last line that looks like one.
                    let match = output.split(whereSeparator: \.isNewline).last { $0.wholeMatch(of: /v\d+\.\d+\.\d+/) != nil }
                    return (folder, match?.dropFirst().split(separator: ".").compactMap { Int($0) })
                }
            }
            var found: [URL: [Int]] = [:]
            for await (folder, node) in group { found[folder] = node }
            return found
        }
    }

    /// Whether a version satisfies an npm range such as ">=20.19 <22 || >=22.12", or a version file's "22" or
    /// "v24.8.0". Nil when the range has a part this does not read: an alias such as lts/iron, a prerelease, a hyphen range.
    static func satisfies(_ version: [Int], _ range: String) -> Bool? {
        var any = false
        for alternative in range.components(separatedBy: "||") {
            var all = true
            for comparator in alternative.split(separator: " ") {
                guard let matches = satisfies(version, comparator: comparator) else { return nil }
                all = all && matches
            }
            any = any || all
        }
        return any
    }

    private static func satisfies(_ version: [Int], comparator: Substring) -> Bool? {
        let op = String(comparator.prefix { "<>=^~".contains($0) })
        guard ["", "=", ">=", ">", "<", "<=", "^", "~"].contains(op) else { return nil }
        var given: [Int] = []   // "22.x" gives [22]
        for part in comparator.dropFirst(op.count).drop(while: { $0 == "v" }).split(separator: ".", omittingEmptySubsequences: false) {
            if ["x", "X", "*"].contains(part) { break }
            guard given.count < 3, let number = Int(part), number >= 0 else { return nil }
            given.append(number)
        }
        if given.isEmpty { return op != "<" && op != ">" }   // "*" is any version
        let low = given + Array(repeating: 0, count: 3 - given.count)
        // The first version past what the given places cover: 22.1 bumped at place 1 is 22.2.0.
        func bump(_ place: Int) -> [Int] { Array(low.prefix(place)) + [low[place] + 1] + Array(repeating: 0, count: 2 - place) }
        let below = { (a: [Int], b: [Int]) in a.lexicographicallyPrecedes(b) }
        let partial = given.count < 3
        switch op {
        case "", "=": return partial ? !below(version, low) && below(version, bump(given.count - 1)) : version == low
        case ">=": return !below(version, low)
        case ">": return partial ? !below(version, bump(given.count - 1)) : below(low, version)
        case "<": return below(version, low)
        case "<=": return partial ? below(version, bump(given.count - 1)) : !below(low, version)
        case "~": return !below(version, low) && below(version, bump(min(given.count, 2) - 1))
        default: return !below(version, low) && below(version, bump(given.firstIndex { $0 != 0 } ?? given.count - 1))   // ^
        }
    }

    /// The names a .env file sets. Values are skipped, and so are the lines inside a quoted value that spans several.
    static func envKeys(_ text: String) -> Set<String> {
        var keys = Set<String>(), open: Character?
        for line in text.split(whereSeparator: \.isNewline) {
            if let quote = open {
                if line.contains(quote) { open = nil }
                continue
            }
            guard let match = line.wholeMatch(of: /\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)/) else { continue }
            keys.insert(String(match.1))
            if let quote = match.2.first, quote == "\"" || quote == "'", !match.2.dropFirst().contains(quote) { open = quote }
        }
        return keys
    }
}
