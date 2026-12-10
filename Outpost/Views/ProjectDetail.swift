import AppKit
import SwiftUI

/// The project console: one project's processes and Docker services.
struct ProjectDetail: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL
    let project: Project?
    @State private var logProcess: String?     // the supervised process whose log is open
    @State private var logContainer: String?   // or the container, by id
    @State private var logPid: pid_t?          // or a process Outpost did not start
    @State private var copiedTunnel: Tunnel?

    var body: some View {
        Group {
            if let project {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(project.name).font(.system(size: 18, weight: .semibold))
                            HStack(spacing: 12) {
                                Text(project.id.path).font(Theme.mono).textSelection(.enabled)
                                Text(project.branch ?? "no branch")
                                Text("\(project.totalRAM.memoryText), \(project.totalCPU.formatted(.number.precision(.fractionLength(0))))% CPU").monospacedDigit()
                            }
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                        }
                        Spacer()
                        // An observed project is added to projects.yml, with its name and folder filled in.
                        Button(project.config == nil ? "Add to Outpost" : "Edit", systemImage: project.config == nil ? "plus" : "pencil") {
                            store.editing = ProjectDraft(name: project.name, path: (project.id.path as NSString).abbreviatingWithTildeInPath, config: project.config)
                        }
                        .help(project.config == nil ? "Add to Outpost" : "Edit")
                        .buttonStyle(CapButtonStyle())
                        Button("Open in editor", systemImage: "chevron.left.forwardslash.chevron.right") { store.openInEditor(project) }.buttonStyle(CapButtonStyle())
                            .keyboardShortcut(store.keys.shortcut(.openEditor)).help(store.keys.tip("Open in editor", .openEditor))
                        Button("Open in terminal", systemImage: "terminal") { store.openInTerminal(project) }.buttonStyle(CapButtonStyle())
                            .keyboardShortcut(store.keys.shortcut(.openTerminal)).help(store.keys.tip("Open in terminal", .openTerminal))
                        if project.config != nil, project.state != .running || store.starting.contains(project.id) {
                            StartButton(project: project, shortcut: store.keys.shortcut(.start))
                        }
                        if project.state != .stopped { StopAllButton(project: project, shortcut: store.keys.shortcut(.stopAll)) }
                    }
                    if project.state == .stopped {
                        Text("Stopped. Start runs \(project.config?.processes?.count ?? 0) processes\(project.config?.docker == nil ? "" : " and its Docker services").")
                            .foregroundStyle(Theme.secondary)
                            .frame(maxWidth: .infinity, minHeight: 90)
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                    }
                    HStack(alignment: .top, spacing: 16) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            if !project.processes.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Processes").sectionLabel()
                                    ForEach(project.processes.sorted { ($0.memoryBytes, $0.id) > ($1.memoryBytes, $1.id) }) { process in
                                        row(process)
                                    }
                                }
                            }
                            if !project.containers.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Docker services").sectionLabel()
                                    ContainerRows(containers: project.containers, compact: logOpen, logOf: $logContainer)
                                }
                            }
                            if !project.tunnels.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Tunnels").sectionLabel()
                                    ForEach(project.tunnels, id: \.self) { tunnel($0) }
                                }
                            }
                        }
                    }
                    if let name = logProcess, project.processes.contains(where: { $0.window?.name == name }) {
                        LogView(name: name, command: "tmux -L outpost attach -t \(project.name)",
                                source: .file(Supervisor.logURL(project: project.name, process: name)))
                    } else if let container = project.containers.first(where: { $0.id == logContainer }) {
                        LogView(name: container.service ?? container.name, command: "docker logs -f \(container.name)", source: .container(container.id))
                    } else if let process = project.processes.first(where: { $0.id == logPid }) {
                        ExternalLogView(process: process)
                    }
                    }
                }
                .padding(16)
                .background {
                    if let port = project.ports.first {
                        KeyCommand(shortcut: store.keys.shortcut(.openPort)) { openURL(URL(string: "http://localhost:\(port)")!) }
                    }
                    if logOpen {
                        KeyCommand(shortcut: store.keys.shortcut(.closeLog)) { (logProcess, logContainer, logPid) = (nil, nil, nil) }
                    }
                }
                .onChange(of: logProcess) { _, opened in if opened != nil { (logContainer, logPid) = (nil, nil) } }
                .onChange(of: logContainer) { _, opened in if opened != nil { (logProcess, logPid) = (nil, nil) } }
                .onChange(of: logPid) { _, opened in if opened != nil { (logProcess, logContainer) = (nil, nil) } }
            } else {
                Text("Nothing is running in your code folders.")
                    .foregroundStyle(Theme.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: project == nil ? .center : .topLeading)
        .solidPanel()
    }

    /// The log takes half the console, so rows keep only what fits beside it.
    private var logOpen: Bool { logProcess != nil || logContainer != nil || logPid != nil }

    private func row(_ process: DevProcess) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Group {
                    if let name = process.window?.name {
                        Button(process.name) { logProcess = logProcess == name ? nil : name }
                            .buttonStyle(LinkButtonStyle())
                            .accessibilityLabel("Show the log of \(process.name)")
                    } else {
                        Button(process.name) { logPid = logPid == process.id ? nil : process.id }
                            .buttonStyle(LinkButtonStyle())
                            .accessibilityLabel("Show the log of \(process.name)")
                    }
                }
                .fontWeight(.semibold).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(process.ports.isEmpty ? "-" : process.ports.map { ":\($0)" }.joined(separator: " "))
                    .frame(width: logOpen ? 60 : 110, alignment: .leading)
                Text(process.memoryBytes.memoryText).frame(width: 76, alignment: .leading)
                Group {
                    Text(process.cpuPercent.cpuText).frame(width: 56, alignment: .leading)
                    if !logOpen {
                        Text("pid \(String(process.id))").frame(width: 80, alignment: .leading)
                        Text(process.startedAt, style: .relative).frame(width: 110, alignment: .leading)
                    }
                }
                .foregroundStyle(Theme.secondary)
                if process.window == nil, let project, !store.isAdopted(process, in: project) {
                    Button("Adopt", systemImage: "plus.circle") { store.adopt(process, in: project) }.help("Adopt")
                        .buttonStyle(CapButtonStyle(compact: true))
                        .accessibilityLabel("Add \(process.name) to projects.yml")
                }
                if process.window == nil {
                    Button("Kill", systemImage: "xmark.octagon") { store.kill([process.id]) }.help("Kill")
                        .buttonStyle(CapButtonStyle(kind: .danger, compact: true))
                        .accessibilityLabel("Kill \(process.name)")
                } else {
                    if let project, project.config?.processes?[process.name] != nil {
                        Button("Restart", systemImage: "arrow.clockwise") { store.restart(process, in: project) }.help("Restart")
                            .buttonStyle(CapButtonStyle(compact: true))
                            .accessibilityLabel("Restart \(process.name)")
                    }
                    Button("Stop", systemImage: "stop.fill") { store.stop(process) }.help("Stop")
                        .buttonStyle(CapButtonStyle(kind: .danger, compact: true))
                        .accessibilityLabel("Stop \(process.name)")
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            HStack(spacing: 8) {
                Text(process.command).lineLimit(1).help(process.command)
                if process.window != nil { Text("[supervised]").fixedSize() }
            }
            .font(Theme.mono)
            .foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.white.opacity((process.window != nil && process.window?.name == logProcess) || process.id == logPid ? 0.1 : 0),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func tunnel(_ tunnel: Tunnel) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tunnel.hostname.map { "https://" + $0 } ?? "address not known").font(Theme.mono).foregroundStyle(Theme.code)
                    .textSelection(.enabled)
                Text(tunnel.localPort.map { "forwards to localhost:\(String($0))" } ?? "local port not known").foregroundStyle(Theme.secondary)
            }
            Spacer()
            if let hostname = tunnel.hostname {
                Button(copiedTunnel == tunnel ? "Copied" : "Copy URL", systemImage: copiedTunnel == tunnel ? "checkmark" : "link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("https://" + hostname, forType: .string)
                    copiedTunnel = tunnel
                }
                .help(copiedTunnel == tunnel ? "Copied" : "Copy URL")
                .buttonStyle(CapButtonStyle(compact: true))
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }
}
