import SwiftUI

/// The project console: one project's processes and Docker services.
struct ProjectDetail: View {
    @Environment(AppStore.self) private var store
    let project: Project?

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
                        StopAllButton(project: project)
                    }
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
                                    ContainerRows(containers: project.containers)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            } else {
                Text("Nothing is running in your code folders.")
                    .foregroundStyle(Theme.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: project == nil ? .center : .topLeading)
        .solidPanel()
    }

    private func row(_ process: DevProcess) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(process.name).fontWeight(.semibold).foregroundStyle(Theme.link).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(process.ports.isEmpty ? "-" : process.ports.map { ":\($0)" }.joined(separator: " "))
                    .frame(width: 110, alignment: .leading)
                Text(process.memoryBytes.memoryText).frame(width: 76, alignment: .leading)
                Group {
                    Text(process.cpuPercent.cpuText).frame(width: 56, alignment: .leading)
                    Text("pid \(String(process.id))").frame(width: 80, alignment: .leading)
                    Text(process.startedAt, style: .relative).frame(width: 110, alignment: .leading)
                }
                .foregroundStyle(Theme.secondary)
                Button("Kill") { store.kill([process.id]) }
                    .buttonStyle(CapButtonStyle(kind: .danger, compact: true))
                    .accessibilityLabel("Kill \(process.name)")
            }
            .monospacedDigit()
            .lineLimit(1)
            Text(process.command).font(Theme.mono).foregroundStyle(Theme.secondary).lineLimit(1).help(process.command)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }
}
