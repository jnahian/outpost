import SwiftUI

/// The menu bar popover: start and stop projects without opening the window.
struct MenuBarView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: Space.gap) {
            HStack(spacing: Space.item) {
                StatusDot(color: store.colimaDot, glows: true)
                Text("Colima \(store.colimaLabel)").fontWeight(.semibold)
                Spacer()
                if let colima = store.colima {
                    Button(colima.running ? "Stop" : "Start", systemImage: colima.running ? "stop.fill" : "play.fill") { store.toggleColima() }.help(colima.running ? "Stop Colima" : "Start Colima")
                        .buttonStyle(CapButtonStyle(kind: colima.running ? .normal : .primary, compact: true))
                        .disabled(store.colimaBusy)
                        .accessibilityLabel(colima.running ? "Stop Colima" : "Start Colima")
                }
            }

            if store.projects.isEmpty {
                Text("Nothing is running.").foregroundStyle(Theme.secondary)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.item), GridItem(.flexible())], spacing: Space.item) {
                ForEach(store.projects) { project in
                    VStack(alignment: .leading, spacing: Space.control) {
                        HStack(spacing: Space.control) {
                            StatusDot(color: store.dot(project), glows: true)
                            Text(project.name).fontWeight(.bold).lineLimit(1)
                        }
                        Text(project.state == .stopped ? "stopped" : project.totalRAM.memoryText)
                            .font(Theme.detail).foregroundStyle(Theme.secondary).monospacedDigit()
                        if project.state == .stopped || store.starting.contains(project.id) {
                            StartButton(project: project, fillsWidth: true)
                        } else {
                            StopAllButton(project: project, fillsWidth: true)
                        }
                    }
                    .padding(Space.row)
                    .glass(radius: Radius.tile)
                }
            }

            let top = store.projects.flatMap { project in project.processes.map { (process: $0, project: project.name) } }
                .sorted { $0.process.memoryBytes > $1.process.memoryBytes }.prefix(5)
            if !top.isEmpty {
                VStack(alignment: .leading, spacing: Space.control) {
                    Text("Top consumers").sectionLabel()
                    ForEach(top, id: \.process.id) { entry in
                        HStack(spacing: Space.item) {
                            Text(entry.process.name).lineLimit(1)
                            Text(entry.project).foregroundStyle(Theme.secondary).lineLimit(1)
                            Spacer()
                            Text(entry.process.memoryBytes.memoryText)
                            Text(entry.process.cpuPercent.cpuText).foregroundStyle(Theme.secondary).frame(width: 48, alignment: .trailing)
                        }
                        .font(Theme.detail)
                        .monospacedDigit()
                    }
                }
            }

            if let download = store.download {
                ProgressView(download.fraction < 1 ? "Downloading Outpost \(download.version)" : "Installing Outpost \(download.version)",
                             value: download.fraction)
                    .font(Theme.detail)
            }

            HStack(spacing: Space.item) {
                Button {
                    store.section = .settings
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    Label("Settings", systemImage: "gearshape").frame(maxWidth: .infinity)
                }
                .buttonStyle(CapButtonStyle())
                .help("Settings")
                Button {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    Label("Open Outpost", systemImage: "macwindow").frame(maxWidth: .infinity)
                }
                .buttonStyle(CapButtonStyle(kind: .primary))
                .help("Open Outpost")
            }
        }
        .padding(Space.section)
        .frame(width: 320)
        .labelStyle(.titleAndIcon)
        .font(Theme.body)
        .foregroundStyle(Theme.text)
        .background(Theme.popover)
        .preferredColorScheme(.dark)
        .focusEffectDisabled()
    }
}
