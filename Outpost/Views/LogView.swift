import AppKit
import SwiftUI

/// A live log: a supervised process's, read from the file tmux pipes its output to, or a container's, from Docker,
/// or a process started elsewhere, from its file or the tmux pane it runs in.
struct LogView: View {
    enum Source: Equatable {
        case file(URL)
        case container(String)
        case pane(socket: String, pane: String)
    }

    @Environment(AppStore.self) private var store
    let name: String
    let command: String   // what gives the same output in a terminal
    let source: Source

    @State private var text = ""
    @State private var offset: UInt64 = 0      // how much of the file has been read
    @State private var since = 0               // a container's log is asked for from this time on
    @State private var paused = false
    @State private var search = ""
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Log: \(name)").sectionLabel()
                Spacer()
                Text(command).font(Theme.mono).foregroundStyle(Theme.secondary).lineLimit(1).textSelection(.enabled)
                Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(command, forType: .string)
                    copied = true
                }
                .help(copied ? "Copied" : "Copy")
                .buttonStyle(CapButtonStyle(compact: true))
                .accessibilityLabel("Copy the command")
            }
            HStack(spacing: 8) {
                TextField("Search the log", text: $search)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Color.white.opacity(0.1), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.2)))
                Button(paused ? "Resume" : "Pause", systemImage: paused ? "play.fill" : "pause.fill") { paused.toggle() }
                    .keyboardShortcut(store.keys.shortcut(.pauseLog)).help(store.keys.tip(paused ? "Resume" : "Pause", .pauseLog))
                if case .pane = source {} else {   // a pane is read whole each time, so there is nothing to clear
                    Button("Clear", systemImage: "eraser") { (text, since) = ("", Int(Date.now.timeIntervalSince1970)) }
                        .keyboardShortcut(store.keys.shortcut(.clearLog)).help(store.keys.tip("Clear", .clearLog))
                }
            }
            .buttonStyle(CapButtonStyle(compact: true))
            .background {
                KeyCommand(shortcut: store.keys.shortcut(.copyLog)) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(String(ANSI.attributed(shown).characters), forType: .string)
                }
            }

            ScrollView {
                Text(ANSI.attributed(shown))
                    .font(Theme.mono)
                    .lineSpacing(7)   // 1.6 line height at 12 pt
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .defaultScrollAnchor(.bottom)
            .background(Theme.logGround, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .task(id: source) {
            (text, offset, since) = ("", 0, 0)
            while !Task.isCancelled {
                switch source {
                case .file(let url):
                    if !paused { readMore(of: url) }
                    try? await Task.sleep(for: .milliseconds(500))
                case .container(let id):
                    // Asked for whole each time: the daemon keeps the lines, and 1,000 of them are a small answer.
                    if !paused, let latest = await store.containerLog(id, since: since) { text = latest.replacingOccurrences(of: "\r\n", with: "\n") }
                    try? await Task.sleep(for: .seconds(1))
                case .pane(let socket, let pane):
                    if !paused, let latest = await store.paneLog(socket: socket, pane: pane) { text = latest }
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        }
    }

    /// The last 1,000 lines, or those of them that match the search.
    private var shown: String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).suffix(1000)
        return (search.isEmpty ? Array(lines) : lines.filter { $0.localizedCaseInsensitiveContains(search) }).joined(separator: "\n")
    }

    private func readMore(of url: URL) {
        guard let file = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? file.close() }
        let size = (try? file.seekToEnd()) ?? 0
        if size < offset { (text, offset) = ("", 0) }   // truncated by a new start or by the 10 MB cap
        if offset == 0, size > 400_000 { offset = size - 400_000 }   // a long log written outside Outpost: only its end
        guard size > offset, (try? file.seek(toOffset: offset)) != nil, let data = try? file.readToEnd() else { return }
        offset = size
        text = String((text + String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")).suffix(400_000))
    }
}

/// The log of a process Outpost did not start, or why there is none.
struct ExternalLogView: View {
    @Environment(AppStore.self) private var store
    let process: DevProcess
    @State private var source: ExternalLog.Source?

    var body: some View {
        Group {
            switch source {
            case .some(.file(let url)):
                LogView(name: process.name, command: ExternalLog.command(for: .file(url)), source: .file(url))
            case .some(.pane(let socket, let pane)):
                LogView(name: process.name, command: ExternalLog.command(for: .pane(socket: socket, pane: pane)), source: .pane(socket: socket, pane: pane))
            case .some(.none(let reason)):
                VStack(alignment: .leading, spacing: 8) {
                    Text("Log: \(process.name)").sectionLabel()
                    Text(reason)
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(12)
                        .background(Theme.logGround, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            case nil:
                Color.clear
            }
        }
        .task(id: process.id) { source = await store.externalLog(process.id) }
    }
}

/// Turns terminal colour codes into coloured text and drops every other escape sequence.
enum ANSI {
    private static let colours: [Color] = [
        Theme.grey, Color(hex: 0xF87171), Theme.green, Theme.amber, Theme.link, Color(hex: 0xD8B4FE), Color(hex: 0x67E8F9), Theme.text,
    ]

    static func attributed(_ text: String) -> AttributedString {
        var result = AttributedString()
        var colour = Theme.code
        var bold = false
        var rest = text[...]
        func append(_ plain: Substring) {
            guard !plain.isEmpty else { return }
            var run = AttributedString(String(plain))
            run.foregroundColor = colour
            if bold { run.inlinePresentationIntent = .stronglyEmphasized }
            result += run
        }
        // CSI sequences (colours, cursor moves) and OSC sequences (window titles).
        while let match = rest.firstMatch(of: /\u{1B}(?:\[([0-9;?]*)([A-Za-z])|\][^\u{07}\u{1B}]*(?:\u{07}|\u{1B}\\))/) {
            append(rest[..<match.range.lowerBound])
            rest = rest[match.range.upperBound...]
            guard match.2 == "m" else { continue }
            var codes = (match.1 ?? "").split(separator: ";", omittingEmptySubsequences: false).map { Int($0) ?? 0 }[...]
            if codes.isEmpty { codes = [0] }
            while let code = codes.popFirst() {
                switch code {
                case 0: (colour, bold) = (Theme.code, false)
                case 1: bold = true
                case 22: bold = false
                case 30...37: colour = colours[code - 30]
                case 90...97: colour = colours[code - 90]
                case 39: colour = Theme.code
                case 38, 48: codes = codes.dropFirst(codes.first == 5 ? 2 : 4)   // 256-colour and RGB: keep the current colour
                default: break
                }
            }
        }
        append(rest)
        return result
    }
}
