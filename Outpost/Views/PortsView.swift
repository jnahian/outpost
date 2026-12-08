import SwiftUI

struct PortsView: View {
    @Environment(AppStore.self) private var store
    @State private var search = ""

    private struct Row: Identifiable {
        let port: UInt16
        let process: DevProcess
        let project: String
        var id: String { "\(port)-\(process.id)" }
    }

    private var rows: [Row] {
        let mapped = store.projects.flatMap { project in
            project.processes.map { ($0, project.name) }
        } + store.other.map { ($0, "Other") }
        return mapped
            .flatMap { process, project in
                process.ports.map { Row(port: $0, process: process, project: project) }
            }
            .filter { row in
                search.isEmpty || [String(row.port), row.process.name, row.project, String(row.process.id)]
                    .contains { $0.localizedCaseInsensitiveContains(search) }
            }
            .sorted { ($0.port, $0.process.id) < ($1.port, $1.process.id) }
    }

    var body: some View {
        Table(rows) {
            TableColumn("Port") { Text(String($0.port)).monospacedDigit() }
            TableColumn("Process", value: \.process.name)
            TableColumn("Project", value: \.project)
            TableColumn("PID") { Text(String($0.process.id)).monospacedDigit() }
            TableColumn("Uptime") { Text($0.process.startedAt, style: .relative) }
            TableColumn("") { row in
                Button("Kill", role: .destructive) { store.kill(row.process.id) }
            }
        }
        .searchable(text: $search, prompt: "Port, process or project")
    }
}
