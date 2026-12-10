import SwiftUI

/// A sheet over one project's entry in projects.yml: add it, change it or remove it. Nothing is written until Save.
struct ProjectEditor: View {
    @Environment(AppStore.self) private var store
    @State var draft: ProjectDraft
    @State private var pickingFolder = false
    @State private var failure: String?   // the write failed

    var body: some View {
        let problem = draft.problem(among: store.config.projects ?? [:])
        // Started processes live in a tmux session and a log folder named after the project, so a rename waits for them to stop.
        let supervised = store.projects.contains { $0.name == draft.original && $0.processes.contains { $0.window != nil } }
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $draft.name, prompt: Text("shop"))
                        .disabled(supervised)
                        .help(supervised ? "Stop the processes Outpost started to rename it." : "")
                    LabeledContent("Folder") {
                        HStack {
                            TextField("Folder", text: $draft.path, prompt: Text("~/Projects/shop")).labelsHidden().font(Theme.mono)
                            Button("Choose…", systemImage: "folder") { pickingFolder = true }.help("Choose the folder").buttonStyle(CapButtonStyle(compact: true))
                        }
                    }
                } header: {
                    Text(draft.original.map { "Edit \($0)" } ?? "Add project").font(Theme.consoleTitle)
                } footer: {
                    Text("The folder is the project's git root.").foregroundStyle(Theme.secondary)
                }

                Section {
                    ForEach($draft.processes) { $process in
                        HStack(spacing: Space.item) {
                            TextField("Name", text: $process.name, prompt: Text("web")).labelsHidden().frame(width: 110)
                            TextField("Command", text: $process.cmd, prompt: Text("pnpm dev")).labelsHidden()
                            TextField("Folder", text: $process.cwd, prompt: Text("apps/web")).labelsHidden().frame(width: 110)
                            Button("Remove", systemImage: "trash") { draft.processes.removeAll { $0.id == process.id } }.help("Remove this process")
                                .buttonStyle(CapButtonStyle(kind: .danger, compact: true))
                                .accessibilityLabel("Remove the process \(process.name)")
                        }
                        .font(Theme.mono)
                    }
                    Button("Add process", systemImage: "plus") { draft.processes.append(ProjectDraft.Process()) }.help("Add process").buttonStyle(CapButtonStyle(compact: true))
                } header: {
                    Text("Processes")
                } footer: {
                    Text("Name, command, and the folder it runs in when that is not the project's. Start runs each command in your login shell.")
                        .foregroundStyle(Theme.secondary)
                }

                Section("Docker") {
                    LabeledContent("Compose file") {
                        TextField("Compose file", text: $draft.compose, prompt: Text("docker-compose.yml")).labelsHidden().font(Theme.mono)
                    }
                    LabeledContent("Services") {
                        TextField("Services", text: $draft.services, prompt: Text("all, or postgres, redis")).labelsHidden().font(Theme.mono)
                    }
                }

                Section("Environment") {
                    ForEach($draft.env) { $variable in
                        HStack(spacing: Space.item) {
                            TextField("Key", text: $variable.key, prompt: Text("PORT")).labelsHidden().frame(width: 160)
                            TextField("Value", text: $variable.value, prompt: Text("3000")).labelsHidden()
                            Button("Remove", systemImage: "trash") { draft.env.removeAll { $0.id == variable.id } }.help("Remove this variable")
                                .buttonStyle(CapButtonStyle(kind: .danger, compact: true))
                                .accessibilityLabel("Remove the variable \(variable.key)")
                        }
                        .font(Theme.mono)
                    }
                    Button("Add variable", systemImage: "plus") { draft.env.append(ProjectDraft.Variable()) }.help("Add variable").buttonStyle(CapButtonStyle(compact: true))
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            HStack(spacing: Space.gap) {
                if let name = draft.original {
                    Button("Remove from Outpost", systemImage: "trash") { failure = store.remove(project: name) }.help("Remove from Outpost").buttonStyle(CapButtonStyle(kind: .danger))
                }
                Text(failure ?? problem ?? "")
                    .foregroundStyle(failure == nil ? Theme.secondary : Theme.danger)
                    .lineLimit(2)
                Spacer()
                Button("Cancel", systemImage: "xmark") { store.editing = nil }.help("Cancel").buttonStyle(CapButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Save", systemImage: "checkmark") { failure = store.save(draft) }.help("Save")
                    .buttonStyle(CapButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(problem != nil)
            }
            .padding(Space.panel)
            .rowDivider()
        }
        .frame(width: 680, height: 600)
        .labelStyle(.titleAndIcon)
        .font(Theme.body)
        .foregroundStyle(Theme.text)
        .background(Theme.ground)
        .preferredColorScheme(.dark)
        .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
            guard let folder = try? result.get() else { return }
            draft.path = (folder.path as NSString).abbreviatingWithTildeInPath
            if draft.name.isEmpty { draft.name = folder.lastPathComponent }
        }
    }
}
