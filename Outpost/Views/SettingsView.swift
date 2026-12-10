import ServiceManagement
import SwiftUI

/// A form over `settings` in projects.yml. Every change is written to the file at once.
struct SettingsView: View {
    private static let terminals = ["Terminal", "iTerm", "Ghostty", "Warp", "kitty", "Alacritty", "WezTerm", "Next Term"]

    private static func isInstalled(_ app: String) -> Bool {
        ["/Applications", NSHomeDirectory() + "/Applications", "/System/Applications/Utilities"]
            .contains { FileManager.default.fileExists(atPath: "\($0)/\(app).app") }
    }

    /// The groups listed on the left; the form on the right shows one at a time.
    enum Page: String, CaseIterable {
        case general = "General", codeFolders = "Code folders", tools = "Tools", docker = "Docker", stopping = "Stopping",
             logs = "Logs", updates = "Updates", keys = "Keyboard shortcuts"

        var icon: String {
            switch self {
            case .general: "slider.horizontal.3"
            case .codeFolders: "folder"
            case .tools: "wrench.and.screwdriver"
            case .docker: "shippingbox"
            case .stopping: "stop.circle"
            case .logs: "doc.text"
            case .updates: "arrow.down.circle"
            case .keys: "keyboard"
            }
        }
    }

    @Environment(AppStore.self) private var store
    @State private var launchesAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var pickingFolder = false

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            pages
            Theme.divider.frame(width: 1)
            form
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .solidPanel()
    }

    private var pages: some View {
        VStack(alignment: .leading, spacing: Space.stack) {
            ForEach(Page.allCases, id: \.self) { item in
                Button { store.settingsPage = item } label: { Label(item.rawValue, systemImage: item.icon) }
                    .buttonStyle(NavRowStyle(selected: store.settingsPage == item))
            }
        }
        .padding(Space.row)
        .frame(width: Metric.sidebar)
    }

    @ViewBuilder private var form: some View {
        let settings = store.config.settings ?? Config.Settings()
        let codeDirs = settings.codeDirs ?? []
        let terminal = settings.terminal ?? "Terminal"
        Form {
            if let error = store.configError {
                Text("projects.yml does not parse, so settings cannot be changed here. \(error)").foregroundStyle(.red)
            }

            switch store.settingsPage {
            case .general:
                Section("General") {
                    Toggle("Launch at login", isOn: $launchesAtLogin)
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
                        Text(loginError).foregroundStyle(.red)
                    }
                    Toggle("Open the window at launch", isOn: Binding { settings.openWindowAtLaunch ?? true } set: { store.set("open_window_at_launch", to: $0) })
                }
            case .codeFolders:
                Section {
                    if codeDirs.isEmpty {
                        Text("Any repository in your home folder").foregroundStyle(.secondary)
                    }
                    ForEach(codeDirs, id: \.self) { directory in
                        HStack {
                            Text(directory)
                            Spacer()
                            Button("Remove", systemImage: "trash") {
                                let rest = codeDirs.filter { $0 != directory }
                                store.set("code_dirs", to: rest.isEmpty ? nil : rest)
                            }
                        }
                    }
                    HStack {
                        Button("Add Folder…", systemImage: "folder.badge.plus") { pickingFolder = true }
                        Spacer()
                        Button("Open projects.yml", systemImage: "doc.text") { NSWorkspace.shared.open(ConfigStore.url) }
                    }
                } header: {
                    Text("Code folders")
                } footer: {
                    Text("Outpost shows the repositories in these folders that have something running.")
                }
            case .tools:
                Section("Tools") {
                    TextField("Editor command", text: Binding { settings.editor ?? "" } set: { store.set("editor", to: $0.isEmpty ? nil : $0) }, prompt: Text("code"))
                    Picker("Terminal", selection: Binding { terminal } set: { store.set("terminal", to: $0) }) {
                        ForEach(Self.terminals.filter { $0 == terminal || Self.isInstalled($0) } + (Self.terminals.contains(terminal) ? [] : [terminal]), id: \.self) {
                            Text($0)
                        }
                    }
                }
            case .docker:
                Section {
                    TextField("Colima profile", text: Binding { settings.colimaProfile ?? "" } set: { store.set("colima_profile", to: $0.isEmpty ? nil : $0) }, prompt: Text("default"))
                    Toggle("Ask before stopping Colima", isOn: Binding { settings.confirmColimaStop ?? true } set: { store.set("confirm_colima_stop", to: $0) })
                } header: {
                    Text("Docker")
                } footer: {
                    Text("A new profile is used the next time Outpost opens.")
                }
            case .stopping:
                Section {
                    Picker("Stop All stops", selection: Binding { settings.stopAll ?? "everything" } set: { store.set("stop_all", to: $0) }) {
                        Text("Every process in the project").tag("everything")
                        Text("Only what Outpost started").tag("supervised")
                    }
                    Toggle("Ask before Stop All", isOn: Binding { settings.confirmStopAll ?? true } set: { store.set("confirm_stop_all", to: $0) })
                } header: {
                    Text("Stopping")
                } footer: {
                    Text("\"Every process\" includes shells, editors and agent sessions opened in the project folder. The project's containers stop either way.")
                }
            case .logs:
                Section("Logs") {
                    Stepper("Keep each log under \(settings.logCapMB ?? 10) MB",
                            value: Binding { settings.logCapMB ?? 10 } set: { store.set("log_cap_mb", to: $0) }, in: 5...500, step: 5)
                }
            case .updates:
                Section {
                    Toggle("Update automatically", isOn: Binding { settings.autoUpdate ?? true } set: { store.set("auto_update", to: $0) })
                    LabeledContent("Version \(Updater.currentVersion)") {
                        Button(store.updating ? "Checking…" : "Check for Updates", systemImage: "arrow.down.circle") { store.checkForUpdates() }
                            .disabled(store.updating || store.updateReady != nil)
                    }
                    if let download = store.download {
                        if download.fraction < 1 {
                            ProgressView("Downloading Outpost \(download.version)", value: download.fraction)
                        } else {
                            ProgressView("Installing Outpost \(download.version)")
                        }
                    }
                    if let version = store.updateReady {
                        LabeledContent("Outpost \(version) is installed and runs from the next launch.") {
                            Button("Relaunch Now", systemImage: "arrow.clockwise") { store.relaunchForUpdate() }
                        }
                    }
                    if let error = store.updateError {
                        Text(error).foregroundStyle(.red)
                    }
                } header: {
                    Text("Updates")
                } footer: {
                    Text("Every 6 hours Outpost looks for a newer release on GitHub, installs it and relaunches. Started projects keep running. Check for Updates asks whether to relaunch now or at the next launch.")
                }
            case .keys:
                Section {
                    ForEach(KeyAction.allCases, id: \.self) { action in
                        LabeledContent(action.title) { Text(store.keys.label(action)).monospaced() }
                    }
                    ForEach(store.keysError.map { [$0] } ?? store.keys.problems, id: \.self) {
                        Text("keybindings.json: \($0)").foregroundStyle(.red)
                    }
                    Button("Edit keybindings.json", systemImage: "keyboard") { store.editKeys() }
                } header: {
                    Text("Keyboard shortcuts")
                } footer: {
                    Text("A key is written like cmd+shift+c, space or left. Set an action to \"\" to give it no key. Saving the file applies it.")
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .disabled(store.configError != nil)
        .frame(maxWidth: 680)
        .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
            guard let folder = try? result.get() else { return }
            let path = (folder.path as NSString).abbreviatingWithTildeInPath
            if !codeDirs.contains(path) { store.set("code_dirs", to: codeDirs + [path]) }
        }
    }
}
