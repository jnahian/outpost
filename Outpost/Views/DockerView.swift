import SwiftUI

struct DockerView: View {
    enum Tab: String, CaseIterable {
        case containers = "Containers", images = "Images", volumes = "Volumes", networks = "Networks", buildCache = "Build cache"
    }

    @Environment(AppStore.self) private var store
    @State private var tab = Tab.containers

    var body: some View {
        VStack(alignment: .leading, spacing: Space.gap) {
            VStack(alignment: .leading, spacing: Space.item) {
                HStack(spacing: Space.gap) {
                    StatusDot(color: store.colimaDot, glows: true)
                    VStack(alignment: .leading, spacing: Space.stack) {
                        Text("Colima \(store.colimaLabel)").fontWeight(.bold)
                        Text(summary).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    if let colima = store.colima {
                        Button(colima.running ? "Stop Colima" : "Start Colima", systemImage: colima.running ? "stop.fill" : "play.fill") { store.toggleColima() }.help(colima.running ? "Stop Colima" : "Start Colima")
                            .buttonStyle(CapButtonStyle(kind: colima.running ? .normal : .primary))
                            .disabled(store.colimaBusy)
                    }
                }
                if let error = store.colimaError {
                    ErrorText(error)
                }
            }
            .card()

            tabs
            if tab == .containers {
                ScrollView {
                    ContainerRows(containers: store.containers, wide: true)
                }
                .tablePanel()
            } else {
                DockerInventoryView(tab: tab)
            }
        }
        .task(id: tab) {
            while tab != .containers, !Task.isCancelled {   // every 10 seconds while one of the other lists shows
                await store.refreshInventory()
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    /// Pills in a track; the selected one is filled like a selected navigation row.
    private var tabs: some View {
        HStack(spacing: Space.stack) {
            ForEach(Tab.allCases, id: \.self) { item in
                Button { tab = item } label: {
                    Text(item.rawValue).padding(.horizontal, Space.gap).frame(height: Metric.compactPill).contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .background(tab == item ? Theme.selection : .clear, in: Capsule())
            }
        }
        .padding(Space.stack)
        .pillTrack()
    }

    private var summary: String {
        guard let colima = store.colima else { return "profile default" }
        let parts = [colima.cpus.map { "\($0) CPU" }, colima.memoryBytes.map { "\($0.memoryText) RAM" },
                     colima.diskBytes.map { "\($0.formatted(.byteCount(style: .file))) disk" }]
        return (["profile \(colima.profile)"] + parts.compactMap { $0 }).joined(separator: ", ")
    }
}

/// Container rows. `wide` is the Docker section's table, with a header and the image and project columns.
struct ContainerRows: View {
    @Environment(AppStore.self) private var store
    let containers: [Container]
    var wide = false
    var compact = false                  // beside an open log: no state column
    var logOf: Binding<String?>?         // set in the project console, where a name opens the container's log

    var body: some View {
        VStack(spacing: 0) {
            if wide {
                columns(name: Text("Container"), image: "Image", project: "Project", ports: "Port", ram: "RAM", cpu: "CPU",
                        state: Text("State"), actions: Text(""))
                    .sectionLabel()
                    .padding(.vertical, Space.item)
            }
            ForEach(containers.sorted { ($0.isRunning ? 0 : 1, $0.name) < ($1.isRunning ? 0 : 1, $1.name) }) { container in
                columns(
                    name: HStack(spacing: Space.item) {
                        StatusDot(color: container.isRunning ? Theme.green : Theme.grey)
                        if let logOf {
                            Button(container.service ?? container.name) { logOf.wrappedValue = logOf.wrappedValue == container.id ? nil : container.id }
                                .buttonStyle(LinkButtonStyle()).fontWeight(.bold).help(container.name)
                                .accessibilityLabel("Show the log of \(container.name)")
                        } else {
                            Text(container.service ?? container.name).fontWeight(.bold).help(container.name)
                        }
                    },
                    image: container.image,
                    project: store.projects.first { $0.containers.contains { $0.id == container.id } }?.name ?? "Other",
                    ports: container.ports.isEmpty ? "-" : container.ports.map { ":\($0)" }.joined(separator: " "),
                    ram: container.memoryBytes?.memoryText ?? "-",
                    cpu: container.cpuPercent?.cpuText ?? "-",
                    state: Text(container.status).foregroundStyle(Theme.secondary),
                    actions: HStack(spacing: Space.control) {
                        if container.isRunning {
                            Button("Stop", systemImage: "stop.fill") { store.perform(.stop, on: container) }.help("Stop")
                            Button("Restart", systemImage: "arrow.clockwise") { store.perform(.restart, on: container) }.help("Restart")
                        } else {
                            Button("Start", systemImage: "play.fill") { store.perform(.start, on: container) }.help("Start")
                        }
                    }
                    .buttonStyle(CapButtonStyle(compact: true))
                )
                .frame(minHeight: wide ? Metric.tableRow : Metric.pill)
                .rowHighlight(logOf?.wrappedValue == container.id)
                .rowDivider()
            }
        }
        .monospacedDigit()
    }

    private func columns(name: some View, image: String, project: String, ports: String, ram: String, cpu: String,
                         state: some View, actions: some View) -> some View {
        HStack(spacing: Space.item) {
            name.frame(maxWidth: .infinity, alignment: .leading)
            if wide {
                Text(image).font(Theme.mono).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity, alignment: .leading)
                Text(project).frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(ports).frame(width: compact ? Metric.portsBesideLog : Metric.portsColumn, alignment: .leading)
            Text(ram).frame(width: Metric.ramColumn, alignment: .leading)
            Text(cpu).foregroundStyle(Theme.secondary).frame(width: Metric.cpuColumn, alignment: .leading)
            if !compact { state.frame(width: 150, alignment: .leading) }
            actions.frame(width: 130, alignment: .trailing)
        }
        .lineLimit(1)
        .padding(.horizontal, wide ? Space.panel : Space.item)
    }
}
