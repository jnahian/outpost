import SwiftUI

/// What the main column shows. Settings is the row at the bottom of the navigation, not one of the sections above it.
enum WindowSection: String, CaseIterable {
    case projects = "Projects"
    case ports = "Ports"
    case docker = "Docker"
    case services = "Services"
    case storage = "Storage"
    case health = "Health"
    case network = "Network"
    case settings = "Settings"

    var icon: String {
        switch self {
        case .projects: "folder"
        case .ports: "network"
        case .docker: "shippingbox"
        case .services: "gearshape.2"
        case .storage: "internaldrive"
        case .health: "heart.text.square"
        case .network: "antenna.radiowaves.left.and.right"
        case .settings: "gearshape"
        }
    }
}

struct MainWindow: View {
    @Environment(AppStore.self) private var store
    @State private var selectedProject: Project.ID?
    @State private var portSearch = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        let totalCPU = store.projects.reduce(0) { $0 + $1.totalCPU }
        let section = store.section
        HStack(alignment: .top, spacing: Space.gap) {
            navigation
            VStack(alignment: .leading, spacing: Space.gap) {
                HStack(alignment: .firstTextBaseline, spacing: Space.gap) {
                    Text(section.rawValue).font(Theme.sectionTitle)
                    Text("\(store.projects.filter { $0.state != .stopped }.count) running, \(store.projects.reduce(0) { $0 + $1.totalRAM }.memoryText), \(totalCPU.formatted(.number.precision(.fractionLength(0))))% CPU")
                        .foregroundStyle(Theme.secondary)
                        .monospacedDigit()
                    Spacer()
                }
                .frame(minHeight: Metric.pill)
                .overlay(alignment: .trailing) {   // an overlay, so the field does not make this row taller than the others
                    if section == .ports {
                        TextField("Port, process or project", text: $portSearch)
                            .textFieldStyle(.plain)
                            .focused($searchFocused)
                            .onExitCommand { portSearch = "" }
                            .pillField()
                            .frame(width: 240)
                    } else if section == .network {
                        @Bindable var store = store
                        TextField("Process, host or address", text: $store.networkSearch)
                            .textFieldStyle(.plain)
                            .onExitCommand { store.networkSearch = "" }
                            .pillField()
                            .frame(width: 240)
                    } else if section == .projects {
                        Button("Add project", systemImage: "plus") { store.editing = ProjectDraft() }.help("Add project").buttonStyle(CapButtonStyle())
                    }
                }
                .padding(.horizontal, Space.group)

                if let problem = store.configError.map({ "projects.yml: \($0). Using the last good config." }) ?? store.startError {
                    ErrorText(problem)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Space.panel)
                        .padding(.vertical, Space.row)
                        .glass(radius: Radius.inset)
                }

                UpdateBanner()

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
                case .services:
                    ServicesView()
                case .storage:
                    StorageView()
                case .health:
                    HealthView()
                case .network:
                    NetworkView()
                case .settings:
                    SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(Space.gap)
        .frame(minWidth: 940, minHeight: 600)
        .font(Theme.body)
        .foregroundStyle(Theme.text)
        .background {
            KeyCommand(shortcut: store.keys.shortcut(.searchPorts)) {
                store.section = .ports
                Task { searchFocused = true }   // after the field is on screen
            }
        }
        .background(Backdrop(load: min(1, totalCPU / 90)))
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .focusEffectDisabled()
        .labelStyle(.titleAndIcon)
        .sheet(item: Binding { store.editing } set: { store.editing = $0 }) { ProjectEditor(draft: $0) }
    }

    private var navigation: some View {
        VStack(alignment: .leading, spacing: Space.stack) {
            ForEach(WindowSection.allCases.filter { $0 != .settings }, id: \.self) { item in
                let key = KeyAction(rawValue: item.rawValue.lowercased())!
                row(item).keyboardShortcut(store.keys.shortcut(key)).help(store.keys.label(key))
            }
            Spacer(minLength: Space.gap)
            Button { store.toggleColima() } label: {
                HStack(spacing: Space.item) {
                    StatusDot(color: store.colimaDot, glows: true)
                    Text("Colima \(store.colimaLabel)")
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 36)
            }
            .buttonStyle(CapButtonStyle())
            .disabled(store.colima == nil || store.colimaBusy)
            row(.settings).help(store.keys.label(.settings))   // its key is on Outpost › Settings…, which works with the window closed
                .padding(.top, Space.control)
        }
        .padding([.horizontal, .bottom], Space.row)
        .padding(.top, Space.gap + Metric.pill)   // the title row and the gap under it: the window buttons sit here, and the rows start level with the body
        .frame(width: Metric.sidebar)
        .frame(maxHeight: .infinity)
        .glass()
        .background(WindowButtons())
    }

    private func row(_ item: WindowSection) -> some View {
        Button { store.section = item } label: {
            HStack {
                Image(systemName: item.icon).foregroundStyle(Theme.secondary).frame(width: Metric.iconColumn)
                Text(item.rawValue)
                Spacer()
                Text(count(item)).font(Theme.detail).foregroundStyle(Theme.secondary).monospacedDigit()
            }
        }
        .buttonStyle(NavRowStyle(selected: store.section == item))
    }

    private func count(_ section: WindowSection) -> String {
        switch section {
        case .projects: String(store.projects.count)
        case .ports: String(store.portRows.count)
        case .docker: String(store.containers.filter(\.isRunning).count)
        case .services: String(store.services.filter(\.running).count)
        case .storage: ""
        case .health: store.checks.isEmpty ? "" : String(store.checks.filter { $0.level == .warning || $0.level == .failing }.count)
        case .network: store.captureInstalled ? String(store.recentFlags) : ""
        case .settings: ""
        }
    }
}

/// Moves the window's close, minimise and zoom buttons into the navigation panel, centred on the title row and
/// in line with the panel's rows. AppKit puts them back whenever the window changes size, and ignores a move made
/// while it does, so they move again once the window has resized. Full screen keeps AppKit's own place.
private struct WindowButtons: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Mover() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Mover: NSView {
        private let left = Space.gap + Space.row   // window padding, then the panel's
        private let middle = Space.gap + Metric.pill / 2   // the middle of the title row

        override func viewDidMoveToWindow() {
            guard let window else { return }
            for name in [NSWindow.didResizeNotification, NSWindow.didExitFullScreenNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(move), name: name, object: window)
            }
            move()
        }

        @objc private func move() {
            guard let window, !window.styleMask.contains(.fullScreen), let frameView = window.contentView?.superview else { return }
            let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap(window.standardWindowButton)
            guard let close = buttons.first, let holder = close.superview,
                  let bar = sequence(first: close as NSView, next: \.superview).first(where: { $0.superview === frameView }) else { return }
            let height = window.frame.height

            // The title bar grows to hold the buttons: the part of a button below its edge would not take clicks.
            bar.frame = NSRect(x: bar.frame.minX, y: height - 2 * middle, width: bar.frame.width, height: 2 * middle)
            let start = close.frame.minX
            for button in buttons {
                let inWindow = NSRect(x: left + button.frame.minX - start, y: height - middle - button.frame.height / 2,
                                      width: button.frame.width, height: button.frame.height)
                button.setFrameOrigin(holder.convert(inWindow, from: nil).origin)
            }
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

/// A download or install under way, or an update waiting for the quit, with a pill that relaunches into it.
/// Shown over the main column and in the menu bar popover; nothing while idle or checking.
struct UpdateBanner: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        if let update = store.update, update != .checking {
            HStack(spacing: Space.gap) {
                Image(systemName: "arrow.down.circle").foregroundStyle(Theme.secondary)
                VStack(alignment: .leading, spacing: Space.control) {
                    Text(title(update)).monospacedDigit().lineLimit(2)
                    switch update {
                    case let .downloading(_, received, total?):
                        ProgressView(value: Double(received), total: Double(max(total, 1)))
                    case .downloading, .installing:
                        ProgressView()   // no size yet, or unpacking: an indeterminate bar
                    default:
                        EmptyView()
                    }
                }
                .progressViewStyle(.linear)
                .tint(Theme.primary)
                if case .ready = update {
                    Spacer(minLength: 0)
                    Button("Relaunch to Update", systemImage: "arrow.clockwise") { store.relaunchToUpdate() }
                        .help("Relaunch to Update")
                        .buttonStyle(CapButtonStyle(kind: .primary, compact: true))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.panel)
            .padding(.vertical, Space.row)
            .glass(radius: Radius.inset)
        }
    }

    private func title(_ update: AppStore.UpdateState) -> String {
        switch update {
        case .checking: ""
        case let .downloading(version, received, total):
            "Downloading Outpost \(version): \(received.formatted(.byteCount(style: .file)))"
                + (total.map { " of \($0.formatted(.byteCount(style: .file))) (\(Int(Double(received) / Double(max($0, 1)) * 100))%)" } ?? "")
        case let .installing(version): "Installing Outpost \(version)…"
        case let .ready(version): "Outpost \(version) installs when Outpost quits."
        }
    }
}
