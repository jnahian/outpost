import ServiceManagement
import SwiftUI

/// The menu bar popover: start and stop projects without opening the window.
struct MenuBarView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @State private var launchesAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                StatusDot(color: store.colimaDot, glows: true)
                Text("Colima \(store.colimaLabel)").fontWeight(.semibold)
                Spacer()
                if let colima = store.colima {
                    Button(colima.running ? "Stop" : "Start") { store.toggleColima() }
                        .buttonStyle(CapButtonStyle(kind: colima.running ? .normal : .primary, compact: true))
                        .disabled(store.colimaBusy)
                        .accessibilityLabel(colima.running ? "Stop Colima" : "Start Colima")
                }
            }

            if store.projects.isEmpty {
                Text("Nothing is running.").foregroundStyle(Theme.secondary)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(store.projects) { project in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            StatusDot(color: store.dot(project), glows: true)
                            Text(project.name).fontWeight(.bold).lineLimit(1)
                        }
                        Text(project.state == .stopped ? "stopped" : project.totalRAM.memoryText)
                            .font(.system(size: 12)).foregroundStyle(Theme.secondary).monospacedDigit()
                        if project.state == .stopped || store.starting.contains(project.id) {
                            StartButton(project: project, fillsWidth: true)
                        } else {
                            StopAllButton(project: project, fillsWidth: true)
                        }
                    }
                    .padding(10)
                    .glass(radius: 14)
                }
            }

            let top = store.projects.flatMap { project in project.processes.map { (process: $0, project: project.name) } }
                .sorted { $0.process.memoryBytes > $1.process.memoryBytes }.prefix(5)
            if !top.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Top consumers").sectionLabel()
                    ForEach(top, id: \.process.id) { entry in
                        HStack(spacing: 8) {
                            Text(entry.process.name).lineLimit(1)
                            Text(entry.project).foregroundStyle(Theme.secondary).lineLimit(1)
                            Spacer()
                            Text(entry.process.memoryBytes.memoryText)
                            Text(entry.process.cpuPercent.cpuText).foregroundStyle(Theme.secondary).frame(width: 48, alignment: .trailing)
                        }
                        .font(.system(size: 12))
                        .monospacedDigit()
                    }
                }
            }

            Toggle("Launch at login", isOn: $launchesAtLogin)
                .toggleStyle(.switch)
                .controlSize(.small)
                .onChange(of: launchesAtLogin) { _, wanted in
                    guard wanted != (SMAppService.mainApp.status == .enabled) else { return }
                    do {
                        if wanted { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        loginError = nil
                    } catch {
                        loginError = error.localizedDescription
                        launchesAtLogin = !wanted
                    }
                }
            if let loginError {
                Text(loginError).font(.system(size: 12)).foregroundStyle(Theme.danger)
            }

            Button {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            } label: {
                Text("Open Outpost").frame(maxWidth: .infinity)
            }
            .buttonStyle(CapButtonStyle(kind: .primary))
        }
        .padding(14)
        .frame(width: 320)
        .font(.system(size: 13))
        .foregroundStyle(Theme.text)
        .background(Color(.sRGB, red: 22 / 255, green: 28 / 255, blue: 40 / 255, opacity: 0.78))
        .preferredColorScheme(.dark)
        .focusEffectDisabled()
    }
}
