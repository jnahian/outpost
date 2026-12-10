import Foundation
import Yams

/// A project's entry in projects.yml as the project editor shows it: every field a string, blanks left out on save.
struct ProjectDraft: Identifiable {
    struct Process: Identifiable {
        let id = UUID()
        var name = ""
        var cmd = ""
        var cwd = ""
    }

    struct Variable: Identifiable {
        let id = UUID()
        var key = ""
        var value = ""
    }

    let id = UUID()
    let original: String?   // the name it has in projects.yml; nil while it is new
    var name: String
    var path: String
    var processes: [Process]
    var compose: String
    var services: String    // comma separated; blank means all
    var env: [Variable]

    init(name: String = "", path: String = "", config: ProjectConfig? = nil) {
        original = config == nil ? nil : name
        self.name = name
        self.path = path
        processes = (config?.processes ?? [:]).sorted { $0.key < $1.key }.map { Process(name: $0.key, cmd: $0.value.cmd, cwd: $0.value.cwd ?? "") }
        if processes.isEmpty { processes = [Process()] }
        compose = config?.docker?.compose ?? ""
        services = config?.docker?.services?.joined(separator: ", ") ?? ""
        env = (config?.env ?? [:]).sorted { $0.key < $1.key }.map { Variable(key: $0.key, value: $0.value) }
    }

    /// Why it cannot be saved over `projects`, or nil.
    func problem(among projects: [String: ProjectConfig]) -> String? {
        let name = name.trimmed, path = path.trimmed
        if name.isEmpty { return "Give the project a name." }
        if name != original, projects[name] != nil { return "Another project is called \(name)." }
        if path.isEmpty { return "Choose the project's folder." }
        var folder: ObjCBool = false
        let root = ProjectConfig(path: path).root
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &folder), folder.boolValue else { return "\(path) is not a folder." }
        if let other = projects.first(where: { $0.key != original && $0.value.root == root }) { return "\(other.key) already has this folder." }
        let names = processes.map(\.name.trimmed).filter { !$0.isEmpty }
        if Set(names).count < names.count { return "Two processes have the same name." }
        if processes.contains(where: { $0.name.trimmed.isEmpty != $0.cmd.trimmed.isEmpty }) { return "A process needs both a name and a command." }
        return nil
    }

    /// The entry under `projects.<name>`.
    var node: Node {
        var entry: [(Node, Node)] = [(Node("path"), Node(path.trimmed))]
        let processes = processes.filter { !$0.name.trimmed.isEmpty }.map { process in
            (Node(process.name.trimmed), process.cwd.trimmed.isEmpty ? Node(process.cmd.trimmed)
                : Node([(Node("cmd"), Node(process.cmd.trimmed)), (Node("cwd"), Node(process.cwd.trimmed))], .implicit, .flow))
        }
        if !processes.isEmpty { entry.append((Node("processes"), Node(processes))) }
        if !compose.trimmed.isEmpty {
            var docker = [(Node("compose"), Node(compose.trimmed))]
            let services = services.split(separator: ",").map { String($0).trimmed }.filter { !$0.isEmpty }
            if !services.isEmpty { docker.append((Node("services"), Node(services.map { Node($0) }, .implicit, .flow))) }
            entry.append((Node("docker"), Node(docker)))
        }
        // Quoted, so a value such as 3000 or true stays a string.
        let env = env.filter { !$0.key.trimmed.isEmpty }.map { (Node($0.key.trimmed), Node($0.value, .implicit, .doubleQuoted)) }
        if !env.isEmpty { entry.append((Node("env"), Node(env))) }
        return Node(entry)
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespaces) }
}
