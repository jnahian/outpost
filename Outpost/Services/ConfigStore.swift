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
