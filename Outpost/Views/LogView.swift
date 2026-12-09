import AppKit
import SwiftUI

/// The live log of one supervised process, read from the file tmux pipes its output to.
struct LogView: View {
    let project: String
    let process: String

    @State private var text = ""
    @State private var offset: UInt64 = 0
    @State private var paused = false
    @State private var search = ""
    @State private var copied = false

    private var attach: String { "tmux -L outpost attach -t \(project)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Log: \(process)").sectionLabel()
                Spacer()
                Text(attach).font(Theme.mono).foregroundStyle(Theme.secondary).lineLimit(1).textSelection(.enabled)
                Button(copied ? "Copied" : "Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(attach, forType: .string)
                    copied = true
                }
                .buttonStyle(CapButtonStyle(compact: true))
                .accessibilityLabel("Copy the tmux attach command")
            }
            HStack(spacing: 8) {
                TextField("Search the log", text: $search)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Color.white.opacity(0.1), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.2)))
                Button(paused ? "Resume" : "Pause") { paused.toggle() }
                Button("Clear") { text = "" }
            }
            .buttonStyle(CapButtonStyle(compact: true))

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
        .task(id: project + "/" + process) {
            (text, offset) = ("", 0)
            while !Task.isCancelled {
                if !paused { readMore() }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    /// The last 1,000 lines, or those of them that match the search.
    private var shown: String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).suffix(1000)
        return (search.isEmpty ? Array(lines) : lines.filter { $0.localizedCaseInsensitiveContains(search) }).joined(separator: "\n")
    }

    private func readMore() {
        guard let file = try? FileHandle(forReadingFrom: Supervisor.logURL(project: project, process: process)) else { return }
        defer { try? file.close() }
        let size = (try? file.seekToEnd()) ?? 0
        if size < offset { (text, offset) = ("", 0) }   // truncated by a new start
        guard size > offset, (try? file.seek(toOffset: offset)) != nil, let data = try? file.readToEnd() else { return }
        offset = size
        text = String((text + String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")).suffix(400_000))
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
