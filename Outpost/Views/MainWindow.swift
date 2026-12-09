import SwiftUI

struct MainWindow: View {
    private enum Section: String, CaseIterable {
        case projects = "Projects"
        case ports = "Ports"
        case docker = "Docker"
    }

    @Environment(AppStore.self) private var store
    @State private var section = Section.projects
    @State private var selectedProject: Project.ID?
    @State private var portSearch = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        let totalCPU = store.projects.reduce(0) { $0 + $1.totalCPU }
        HStack(alignment: .top, spacing: 12) {
            navigation
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(section.rawValue).font(.system(size: 22, weight: .semibold))
                    Text("\(store.projects.filter { $0.state != .stopped }.count) running, \(store.projects.reduce(0) { $0 + $1.totalRAM }.memoryText), \(totalCPU.formatted(.number.precision(.fractionLength(0))))% CPU")
                        .foregroundStyle(Theme.secondary)
                        .monospacedDigit()
                    Spacer()
                    if section == .ports {
                        TextField("Port, process or project", text: $portSearch)
                            .textFieldStyle(.plain)
                            .focused($searchFocused)
                            .onExitCommand { portSearch = "" }
                            .padding(.horizontal, 12)
                            .frame(width: 240, height: 30)
                            .background(Color.white.opacity(0.1), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.2)))
                    }
                }
                .frame(minHeight: 30)
                .padding(.horizontal, 4)

                if let problem = store.configError.map({ "projects.yml: \($0). Using the last good config." }) ?? store.startError {
                    Text(problem)
                        .font(Theme.mono)
                        .foregroundStyle(Theme.danger)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .glass(radius: 12)
                }

                switch section {
                case .projects:
                    // With nothing picked, the heaviest project is shown.
                    let current = store.projects.first { $0.id == selectedProject } ?? store.projects.first
                    ProjectList(selection: $selectedProject, current: current?.id)
                    ProjectDetail(project: current)
                case .ports:
                    PortsView(search: portSearch)
                case .docker:
                    DockerView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(12)
        .frame(minWidth: 940, minHeight: 600)
        .font(.system(size: 13))
        .foregroundStyle(Theme.text)
        .background {
            KeyCommand(shortcut: store.keys.shortcut(.searchPorts)) {
                section = .ports
                Task { searchFocused = true }   // after the field is on screen
            }
        }
        .background(Backdrop(load: min(1, totalCPU / 90)))
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .focusEffectDisabled()
    }

    private var navigation: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Section.allCases, id: \.self) { item in
                let key = KeyAction(rawValue: item.rawValue.lowercased())!
                Button { section = item } label: {
                    HStack {
                        Text(item.rawValue)
                        Spacer()
                        Text(String(count(item))).font(.system(size: 12)).foregroundStyle(Theme.secondary).monospacedDigit()
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: 34)
                    .background(Color.white.opacity(section == item ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(store.keys.shortcut(key))
                .help(store.keys.label(key))
            }
            ForEach(["Services", "Storage", "Health"], id: \.self) { later in
                HStack {
                    Text(later)
                    Spacer()
                    Text("v2").font(.system(size: 11))
                }
                .foregroundStyle(Theme.secondary)
                .padding(.horizontal, 10)
                .frame(minHeight: 34)
            }
            Spacer(minLength: 12)
            Button { store.toggleColima() } label: {
                HStack(spacing: 8) {
                    StatusDot(color: store.colimaDot, glows: true)
                    Text("Colima \(store.colimaLabel)")
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 36)
            }
            .buttonStyle(CapButtonStyle())
            .disabled(store.colima == nil || store.colimaBusy)
        }
        .padding(10)
        .frame(width: 190)
        .frame(maxHeight: .infinity)
        .glass()
        .padding(.top, 24)   // the panel starts below the window's close, minimise and zoom buttons
    }

    private func count(_ section: Section) -> Int {
        switch section {
        case .projects: store.projects.count
        case .ports: store.portRows.count
        case .docker: store.containers.filter(\.isRunning).count
        }
    }
}

extension AppStore {
    var colimaLabel: String {
        if colimaBusy { return colima?.running == true ? "stopping" : "starting" }
        guard let colima else { return "checking" }
        return colima.running ? "running" : "stopped"
    }

    var colimaDot: Color {
        colimaBusy ? Theme.amber : colima?.running == true ? Theme.green : Theme.grey
    }
}
