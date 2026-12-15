import SwiftUI

/// What a key can do. The raw value is the action's name in keybindings.json.
enum KeyAction: String, CaseIterable {
    case projects, ports, docker, services, storage, health, network, settings
    case previousProject = "previous_project", nextProject = "next_project", searchPorts = "search_ports"
    case start, stopAll = "stop_all", openEditor = "open_editor", openTerminal = "open_terminal", openPort = "open_port"
    case clearLog = "clear_log", pauseLog = "pause_log", copyLog = "copy_log", closeLog = "close_log"

    var title: String {
        switch self {
        case .projects: "Projects"
        case .ports: "Ports"
        case .docker: "Docker"
        case .services: "Services"
        case .storage: "Storage"
        case .health: "Health"
        case .network: "Network"
        case .settings: "Settings"
        case .previousProject: "Previous project"
        case .nextProject: "Next project"
        case .searchPorts: "Search ports"
        case .start: "Start the project"
        case .stopAll: "Stop all"
        case .openEditor: "Open in editor"
        case .openTerminal: "Open in terminal"
        case .openPort: "Open the first port in the browser"
        case .clearLog: "Clear the log"
        case .pauseLog: "Pause or resume the log"
        case .copyLog: "Copy the whole log"
        case .closeLog: "Close the log"
        }
    }

    var defaultKeys: String {
        switch self {
        case .projects: "cmd+1"
        case .ports: "cmd+2"
        case .docker: "cmd+3"
        case .services: "cmd+4"
        case .storage: "cmd+5"
        case .health: "cmd+6"
        case .network: "cmd+7"
        case .settings: "cmd+,"
        case .previousProject: "left"
        case .nextProject: "right"
        case .searchPorts: "cmd+f"
        case .start: "cmd+r"
        case .stopAll: "cmd+."
        case .openEditor: "cmd+e"
        case .openTerminal: "cmd+t"
        case .openPort: "cmd+o"
        case .clearLog: "cmd+k"
        case .pauseLog: "space"
        case .copyLog: "cmd+shift+c"   // not cmd+c, which has to keep copying the selected text
        case .closeLog: "esc"
        }
    }
}

/// The keys: ~/.config/outpost/keybindings.json over the defaults. An action set to "" has no key.
struct Keybindings: Sendable {
    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/outpost/keybindings.json")

    private static let modifiers: [String: (EventModifiers, String)] = [
        "ctrl": (.control, "⌃"), "control": (.control, "⌃"), "opt": (.option, "⌥"), "option": (.option, "⌥"), "alt": (.option, "⌥"),
        "shift": (.shift, "⇧"), "cmd": (.command, "⌘"), "command": (.command, "⌘"),
    ]
    private static let named: [String: (KeyEquivalent, String)] = [
        "space": (.space, "Space"), "left": (.leftArrow, "←"), "right": (.rightArrow, "→"), "up": (.upArrow, "↑"), "down": (.downArrow, "↓"),
        "esc": (.escape, "Esc"), "escape": (.escape, "Esc"), "return": (.return, "↩"), "enter": (.return, "↩"), "tab": (.tab, "⇥"),
        "delete": (.delete, "⌫"),
    ]

    var custom: [String: String] = [:]

    static func modified() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// The defaults when the file does not exist yet.
    static func load() throws -> Keybindings {
        guard let data = try? Data(contentsOf: url) else { return Keybindings() }
        return Keybindings(custom: try JSONDecoder().decode([String: String].self, from: data))
    }

    /// The file's contents with every action at its default, to start editing from.
    static var template: Data {
        let lines = KeyAction.allCases.map { "  \"\($0.rawValue)\": \"\($0.defaultKeys)\"" }
        return Data(("{\n" + lines.joined(separator: ",\n") + "\n}\n").utf8)
    }

    func shortcut(_ action: KeyAction) -> KeyboardShortcut? {
        Self.parse(custom[action.rawValue] ?? action.defaultKeys)?.shortcut
    }

    /// The key as the menus write it, such as ⇧⌘C, or "none".
    func label(_ action: KeyAction) -> String {
        Self.parse(custom[action.rawValue] ?? action.defaultKeys)?.label ?? "none"
    }

    /// The tooltip of an icon-only button: its title, then its key when it has one.
    func tip(_ title: String, _ action: KeyAction) -> String {
        let key = label(action)
        return key == "none" ? title : "\(title) (\(key))"
    }

    /// The names in the file that are not actions, and the actions whose keys do not parse.
    var problems: [String] {
        custom.keys.filter { KeyAction(rawValue: $0) == nil }.sorted().map { "\($0) is not an action" }
            + KeyAction.allCases.compactMap { action in
                custom[action.rawValue].flatMap { $0.isEmpty || Self.parse($0) != nil ? nil : "\(action.rawValue): \"\($0)\" is not a key" }
            }
    }

    /// "cmd+shift+c": modifiers, then one character or a named key.
    static func parse(_ keys: String) -> (shortcut: KeyboardShortcut, label: String)? {
        var parts = keys.lowercased().split(separator: "+", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let last = parts.popLast(), !last.isEmpty else { return nil }
        var (flags, label) = (EventModifiers(), "")
        for (name, symbol) in [("ctrl", "⌃"), ("opt", "⌥"), ("shift", "⇧"), ("cmd", "⌘")] {   // the order the menus use
            guard let flag = modifiers[name]?.0, parts.contains(where: { modifiers[$0]?.0 == flag }) else { continue }
            flags.insert(flag)
            label += symbol
        }
        guard parts.allSatisfy({ modifiers[$0] != nil }) else { return nil }
        if let key = named[last] { return (KeyboardShortcut(key.0, modifiers: flags), label + key.1) }
        guard last.count == 1 else { return nil }
        return (KeyboardShortcut(KeyEquivalent(Character(last)), modifiers: flags), label + last.uppercased())
    }
}
