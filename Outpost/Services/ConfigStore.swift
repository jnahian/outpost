import Foundation
import Yams

/// Reads projects.yml. AppStore polls `modified()` to reload on save.
enum ConfigStore {
    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/outpost/projects.yml")

    static func modified() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// An empty config when the file does not exist yet.
    static func load() throws -> Config {
        guard let yaml = try? String(contentsOf: url, encoding: .utf8) else { return Config() }
        return try parse(yaml)
    }

    static func parse(_ yaml: String) throws -> Config {
        if yaml.allSatisfy(\.isWhitespace) { return Config() }
        return try YAMLDecoder().decode(Config.self, from: yaml)
    }

    /// The file with one more process under a project, which is added when it is new.
    /// The file is rewritten by Yams, so comments in it are lost.
    static func adding(process: String, cmd: String, cwd: String?, to project: String, at path: String, in yaml: String) throws -> String {
        func map(_ node: Node?) -> Node { node?.mapping == nil ? Node([(Node, Node)]()) : node! }
        var root = map(try Yams.compose(yaml: yaml))
        var projects = map(root["projects"])
        var entry = projects[project] ?? Node([(Node("path"), Node(path))])
        var processes = map(entry["processes"])
        var name = process
        var copy = 2
        while processes[name] != nil { (name, copy) = ("\(process)-\(copy)", copy + 1) }
        processes[name] = cwd.map { Node([(Node("cmd"), Node(cmd)), (Node("cwd"), Node($0))], .implicit, .flow) } ?? Node(cmd)
        entry["processes"] = processes
        projects[project] = entry
        root["projects"] = projects
        return try Yams.serialize(node: root)
    }

    /// The file with one setting changed, or removed when the value is nil. Rewritten by Yams, like `adding`.
    static func setting(_ key: String, to value: Node?, in yaml: String) throws -> String {
        var root = try Yams.compose(yaml: yaml)?.mapping ?? Node.Mapping([])
        var settings = root["settings"]?.mapping ?? Node.Mapping([])
        settings[key] = value
        root["settings"] = settings.isEmpty ? nil : .mapping(settings)
        return try Yams.serialize(node: .mapping(root))
    }

    /// The file with one project's entry set, or removed when the entry is nil. `old` is the name it had before a
    /// rename. Rewritten by Yams, like `adding`.
    static func project(_ name: String, to entry: Node?, renaming old: String? = nil, in yaml: String) throws -> String {
        var root = try Yams.compose(yaml: yaml)?.mapping ?? Node.Mapping([])
        var projects = root["projects"]?.mapping ?? Node.Mapping([])
        if let old { projects[old] = nil }
        projects[name] = entry
        root["projects"] = projects.isEmpty ? nil : .mapping(projects)
        return try Yams.serialize(node: .mapping(root))
    }

    /// One line for the banner. Yams puts the line number in its syntax errors.
    static func describe(_ error: Error) -> String {
        if case DecodingError.keyNotFound(let key, let context) = error {
            return "\(context.codingPath.map(\.stringValue).joined(separator: ".")): \(key.stringValue) is missing"
        }
        if case DecodingError.typeMismatch(_, let context) = error {
            return "\(context.codingPath.map(\.stringValue).joined(separator: ".")): \(context.debugDescription)"
        }
        // Yams wraps a syntax error, which starts with "line:column:".
        if case DecodingError.dataCorrupted(let context) = error, let syntax = context.underlyingError {
            return String(describing: syntax).split(separator: "\n").first.map(String.init) ?? "not valid YAML"
        }
        return String(describing: error).split(separator: "\n").first.map(String.init) ?? "unreadable"
    }
}
