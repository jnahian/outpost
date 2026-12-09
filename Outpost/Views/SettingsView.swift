import ServiceManagement
import SwiftUI

/// A form over `settings` in projects.yml. Every change is written to the file at once.
struct SettingsView: View {
    private static let terminals = ["Terminal", "iTerm", "Ghostty", "Warp", "kitty", "Alacritty", "WezTerm", "Next Term"]

    private static func isInstalled(_ app: String) -> Bool {
        ["/Applications", NSHomeDirectory() + "/Applications", "/System/Applications/Utilities"]
            .contains { FileManager.default.fileExists(atPath: "\($0)/\(app).app") }
    }

    @Environment(AppStore.self) private var store
    @State private var launchesAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var pickingFolder = false

    var body: some View {
        let settings = store.config.settings ?? Config.Settings()
        let codeDirs = settings.codeDirs ?? []
        let terminal = settings.terminal ?? "Terminal"
        Form {
            if let error = store.configError {
                Text("projects.yml does not parse, so settings cannot be changed here. \(error)").foregroundStyle(.red)
            }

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

            Section {
                if codeDirs.isEmpty {
                    Text("Any repository in your home folder").foregroundStyle(.secondary)
                }
                ForEach(codeDirs, id: \.self) { directory in
                    HStack {
                        Text(directory)
                        Spacer()
                        Button("Remove") {
                            let rest = codeDirs.filter { $0 != directory }
                            store.set("code_dirs", to: rest.isEmpty ? nil : rest)
                        }
                    }
                }
                HStack {
                    Button("Add Folder…") { pickingFolder = true }
                    Spacer()
                    Button("Open projects.yml") { NSWorkspace.shared.open(ConfigStore.url) }
                }
            } header: {
                Text("Code folders")
            } footer: {
                Text("Outpost shows the repositories in these folders that have something running.")
            }

            Section("Tools") {
                TextField("Editor command", text: Binding { settings.editor ?? "" } set: { store.set("editor", to: $0.isEmpty ? nil : $0) }, prompt: Text("code"))
                Picker("Terminal", selection: Binding { terminal } set: { store.set("terminal", to: $0) }) {
                    ForEach(Self.terminals.filter { $0 == terminal || Self.isInstalled($0) } + (Self.terminals.contains(terminal) ? [] : [terminal]), id: \.self) {
                        Text($0)
                    }
                }
            }

            Section {
                TextField("Colima profile", text: Binding { settings.colimaProfile ?? "" } set: { store.set("colima_profile", to: $0.isEmpty ? nil : $0) }, prompt: Text("default"))
                Toggle("Ask before stopping Colima", isOn: Binding { settings.confirmColimaStop ?? true } set: { store.set("confirm_colima_stop", to: $0) })
            } header: {
                Text("Docker")
            } footer: {
                Text("A new profile is used the next time Outpost opens.")
            }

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

            Section("Logs") {
                Stepper("Keep each log under \(settings.logCapMB ?? 10) MB",
                        value: Binding { settings.logCapMB ?? 10 } set: { store.set("log_cap_mb", to: $0) }, in: 5...500, step: 5)
            }

            Section {
                Toggle("Update automatically", isOn: Binding { settings.autoUpdate ?? true } set: { store.set("auto_update", to: $0) })
                LabeledContent("Version \(Updater.currentVersion)") {
                    Button(store.updating ? "Checking…" : "Check for Updates") { store.checkForUpdates() }
                        .disabled(store.updating)
                }
                if let error = store.updateError {
                    Text(error).foregroundStyle(.red)
                }
            } header: {
                Text("Updates")
            } footer: {
                Text("Every 6 hours Outpost looks for a newer release on GitHub, installs it and relaunches. Started projects keep running.")
            }

            Section {
                ForEach(KeyAction.allCases, id: \.self) { action in
                    LabeledContent(action.title) { Text(store.keys.label(action)).monospaced() }
                }
                ForEach(store.keysError.map { [$0] } ?? store.keys.problems, id: \.self) {
                    Text("keybindings.json: \($0)").foregroundStyle(.red)
                }
                Button("Edit keybindings.json") { store.editKeys() }
            } header: {
                Text("Keyboard shortcuts")
            } footer: {
                Text("A key is written like cmd+shift+c, space or left. Set an action to \"\" to give it no key. Saving the file applies it.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .disabled(store.configError != nil)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .solidPanel()
        .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
            guard let folder = try? result.get() else { return }
            let path = (folder.path as NSString).abbreviatingWithTildeInPath
            if !codeDirs.contains(path) { store.set("code_dirs", to: codeDirs + [path]) }
        }
    }
}
