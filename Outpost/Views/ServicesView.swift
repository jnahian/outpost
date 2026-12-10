import SwiftUI

/// Homebrew's services, with the ports, RAM and CPU of each one's processes.
struct ServicesView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: Space.item) {
            if let error = store.servicesError {
                ErrorText(error).padding(.horizontal, Space.group)
            }
            DataTable {
                ForEach(store.services) { service in
                    row(service).tableRow()
                }
                if store.services.isEmpty, store.servicesError == nil {
                    EmptyMessage("Homebrew has no services. A formula with one, such as mysql or redis, adds it here.")
                }
            } header: {
                columns(name: Text("Service"), ports: "Port", ram: "RAM", cpu: "CPU", status: "Status", actions: Text(""))
            }
            Text("Start also starts a service at every login, and Stop ends that.")
                .font(Theme.detail)
                .foregroundStyle(Theme.secondary)
                .padding(.horizontal, Space.group)
        }
    }

    private func row(_ service: BrewServices.Service) -> some View {
        let busy = store.servicesBusy.contains(service.name)
        let tree = service.pid.map(store.processTree) ?? []
        let ports = Set(tree.flatMap(\.ports)).sorted()
        return columns(
            name: HStack(spacing: Space.item) {
                StatusDot(color: busy ? Theme.amber : service.running ? Theme.green : Theme.grey)
                Text(service.name).fontWeight(.bold)
            },
            ports: ports.isEmpty ? "-" : ports.map { ":\($0)" }.joined(separator: " "),
            ram: tree.isEmpty ? "-" : tree.reduce(0) { $0 + $1.memoryBytes }.memoryText,
            cpu: tree.isEmpty ? "-" : tree.reduce(0) { $0 + $1.cpuPercent }.cpuText,
            status: service.statusText,
            actions: HStack(spacing: Space.control) {
                if !service.needsSudo {
                    if service.running || service.status == "started" {
                        Button("Stop", systemImage: "stop.fill") { store.perform(.stop, on: service) }.help("Stop")
                        Button("Restart", systemImage: "arrow.clockwise") { store.perform(.restart, on: service) }.help("Restart")
                    } else {
                        Button("Start", systemImage: "play.fill") { store.perform(.start, on: service) }.help("Start")
                    }
                }
            }
            .buttonStyle(CapButtonStyle(compact: true))
            .disabled(busy)
        )
    }

    private func columns(name: some View, ports: String, ram: String, cpu: String, status: String, actions: some View) -> some View {
        HStack(spacing: Space.item) {
            name.frame(maxWidth: .infinity, alignment: .leading)
            Text(ports).frame(width: Metric.portsColumn, alignment: .leading)
            Text(ram).frame(width: Metric.ramColumn, alignment: .leading)
            Text(cpu).foregroundStyle(Theme.secondary).frame(width: Metric.cpuColumn, alignment: .leading)
            Text(status).foregroundStyle(Theme.secondary).frame(width: 150, alignment: .leading)
            actions.frame(width: 130, alignment: .trailing)
        }
        .monospacedDigit()
        .lineLimit(1)
        .padding(.horizontal, Space.panel)
    }
}
