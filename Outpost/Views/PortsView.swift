import SwiftUI

struct PortRow: Identifiable {
    let port: UInt16
    let name: String
    let project: String
    var process: DevProcess?
    var container: Container?
    var id: String { "\(port)-\(process.map { String($0.id) } ?? container?.id ?? "")" }
}

extension AppStore {
    /// Every listening port: process ports and published container ports, lowest first.
    var portRows: [PortRow] {
        var rows: [PortRow] = []
        var published = Set<UInt16>()
        func add(_ containers: [Container], project: String) {
            for container in containers {
                published.formUnion(container.ports)
                rows += container.ports.map { PortRow(port: $0, name: container.service ?? container.name, project: project, container: container) }
            }
        }
        func add(_ processes: [DevProcess], project: String) {
            for process in processes {
                rows += process.ports.map { PortRow(port: $0, name: process.name, project: project, process: process) }
            }
        }
        for project in projects {
            add(project.containers, project: project.name)
            add(project.processes, project: project.name)
        }
        let mapped = Set(projects.flatMap(\.containers).map(\.id))
        add(containers.filter { !mapped.contains($0.id) }, project: "Other")
        // A published container port is held on the host by Colima's forwarder. The container row replaces it.
        add(other.map { process in
            var process = process
            process.ports.removeAll(where: published.contains)
            return process
        }, project: "Other")
        return rows.sorted { ($0.port, $0.id) < ($1.port, $1.id) }
    }
}

struct PortsView: View {
    @Environment(AppStore.self) private var store
    let search: String

    var body: some View {
        let rows = store.portRows.filter { row in
            search.isEmpty || [String(row.port), row.name, row.project, row.process.map { String($0.id) } ?? ""]
                .contains { $0.localizedCaseInsensitiveContains(search) }
        }
        // The header is pinned inside the scroll view so it gets the same width as the rows beside the scroll bar.
        ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    ForEach(rows) { row in
                        columns(
                            port: Text(":\(String(row.port))").font(Theme.mono.weight(.semibold)).foregroundStyle(Theme.link),
                            name: row.name,
                            project: row.project,
                            pid: row.process.map { String($0.id) } ?? "container",
                            uptime: uptime(row),
                            action: action(row)
                        )
                        .frame(minHeight: 38)
                        .rowDivider()
                    }
                    if rows.isEmpty {
                        Text(search.isEmpty ? "Nothing is listening. Start a project to see its ports here." : "No port matches \u{201C}\(search)\u{201D}.")
                            .foregroundStyle(Theme.secondary)
                            .padding(28)
                    }
                } header: {
                    columns(port: Text("Port"), name: "Process", project: "Project", pid: "PID", uptime: Text("Uptime"), action: Text(""))
                        .sectionLabel()
                        .padding(.vertical, 8)
                        .background(Theme.ground)
                }
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .solidPanel()
    }

    private func uptime(_ row: PortRow) -> Text {
        row.process.map { Text($0.startedAt, style: .relative) } ?? Text(row.container?.status ?? "")
    }

    @ViewBuilder private func action(_ row: PortRow) -> some View {
        if let process = row.process {
            Button("Kill", systemImage: "xmark.octagon") { store.kill([process.id]) }.help("Kill")
                .buttonStyle(CapButtonStyle(kind: .danger, compact: true))
                .accessibilityLabel("Kill process on \(String(row.port))")
        } else if let container = row.container {
            Button("Stop", systemImage: "stop.fill") { store.perform(.stop, on: container) }.help("Stop")
                .buttonStyle(CapButtonStyle(kind: .danger, compact: true))
                .accessibilityLabel("Stop container on \(String(row.port))")
        }
    }

    private func columns(port: Text, name: String, project: String, pid: String, uptime: Text, action: some View) -> some View {
        HStack(spacing: 8) {
            port.frame(width: 80, alignment: .leading)
            Text(name).frame(maxWidth: .infinity, alignment: .leading)
            Text(project).frame(maxWidth: .infinity, alignment: .leading)
            Text(pid).foregroundStyle(Theme.secondary).frame(width: 90, alignment: .leading)
            uptime.foregroundStyle(Theme.secondary).frame(width: 130, alignment: .leading)
            action.frame(width: 70, alignment: .trailing)
        }
        .monospacedDigit()
        .lineLimit(1)
        .padding(.horizontal, 16)
    }
}
