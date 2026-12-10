import SwiftUI

/// One of Docker's images, volumes, networks or build cache, largest first, in a solid panel.
struct DockerInventoryView: View {
    @Environment(AppStore.self) private var store
    let tab: DockerView.Tab
    @State private var flipped: Set<String> = []   // volumes ticked or unticked against `prunedByDefault`

    var body: some View {
        VStack(alignment: .leading, spacing: Space.gap) {
            if let error = store.inventoryError {
                ErrorText(error).padding(.horizontal, Space.group)
            }
            if tab == .volumes, let inventory = store.inventory, inventory.volumes.contains(where: \.users.isEmpty) {
                pruneCard(inventory.volumes)
            }
            DataTable {
                if let inventory = store.inventory {
                    rows(inventory)
                } else {
                    EmptyMessage("Asking Docker…")
                }
            } header: {
                header
            }
        }
    }

    @ViewBuilder private var header: some View {
        switch tab {
        case .images: columns(Text("Image"), Text("Project"), Text("Used by"), Text("Size"), Text("Created"), Text(""))
        case .volumes: columns(HStack(spacing: Space.item) { tickAll; Text("Volume") }, Text("Project"), Text("Used by"), Text("Size"), Text("Created"), Text(""))
        case .networks: columns(Text("Network"), Text("Project"), Text("Used by"), Text("Driver"), Text("Created"), Text(""))
        default: columns(Text("Build cache"), Text("Type"), Text("In use"), Text("Size"), Text("Last used"), Text(""))
        }
    }

    @ViewBuilder private func rows(_ inventory: DockerInventory) -> some View {
        switch tab {
        case .images:
            ForEach(inventory.images) { image in
                columns(image.tag.map { Text($0).fontWeight(.bold) }
                            ?? Text("untagged ").foregroundStyle(Theme.secondary) + Text(image.id.dropFirst(7).prefix(12)).font(Theme.mono),
                        Text(image.project ?? "-"), Text(users(image.users)), size(image.size), date(image.created),
                        remove(image.id, users: image.users) { store.remove(image) })
                    .tableRow()
            }
            empty(inventory.images.isEmpty)
        case .volumes:
            ForEach(inventory.volumes) { volume in
                columns(HStack(spacing: Space.item) {
                            Toggle("Prune \(volume.name)", isOn: Binding { picked(volume) } set: { pick(volume, $0) })
                                .toggleStyle(.checkbox).labelsHidden()
                                .disabled(!volume.users.isEmpty)
                            (volume.anonymous ? Text(volume.name.prefix(12)).font(Theme.mono) + Text(" anonymous").foregroundStyle(Theme.secondary)
                                              : Text(volume.name).fontWeight(.bold)).help(volume.name)
                        },
                        Text(volume.project ?? "-"), Text(users(volume.users)), volume.size.map(size) ?? Text("-"), date(volume.created),
                        remove(volume.name, users: volume.users) { store.remove(volume) })
                    .tableRow()
            }
            empty(inventory.volumes.isEmpty)
        case .networks:
            ForEach(inventory.networks) { network in
                columns(Text(network.name).fontWeight(.bold), Text(network.project ?? "-"), Text(users(network.users)),
                        Text(network.driver), date(network.created), Text(""))
                    .tableRow()
            }
            empty(inventory.networks.isEmpty)
        default:
            ForEach(inventory.buildCache) { entry in
                columns(Text(entry.description).font(Theme.mono).foregroundStyle(Theme.code).help(entry.description),
                        Text(entry.type), Text(entry.inUse ? "in use" : "-"), size(entry.size), date(entry.lastUsed), Text(""))
                    .tableRow()
            }
            empty(inventory.buildCache.isEmpty)
        }
    }

    /// How many unused volumes are ticked and what they free, with the one Prune for them.
    private func pruneCard(_ volumes: [DockerInventory.Volume]) -> some View {
        let picked = volumes.filter(picked)
        let bytes = picked.compactMap(\.size).reduce(0, +)
        return HStack(spacing: Space.gap) {
            VStack(alignment: .leading, spacing: Space.stack) {
                Text("\(picked.count) of \(volumes.filter(\.users.isEmpty).count) unused volumes ticked, \(bytes.formatted(.byteCount(style: .file)))")
                    .fontWeight(.bold)
                Text("Anonymous volumes start ticked. Untick one to keep it, or tick a named one to prune it too.")
                    .foregroundStyle(Theme.secondary)
            }
            Spacer()
            Button("Prune ticked volumes", systemImage: "scissors") { store.prune(picked) }.help("Prune ticked volumes")
                .buttonStyle(CapButtonStyle(kind: .danger))
                .disabled(picked.isEmpty || picked.contains { store.removing.contains($0.name) })
        }
        .monospacedDigit()
        .card()
    }

    /// Ticks or unticks every unused volume.
    @ViewBuilder private var tickAll: some View {
        let unused = store.inventory?.volumes.filter(\.users.isEmpty) ?? []
        Toggle("Tick every unused volume", isOn: Binding { !unused.isEmpty && unused.allSatisfy(picked) } set: { on in unused.forEach { pick($0, on) } })
            .toggleStyle(.checkbox).labelsHidden()
            .disabled(unused.isEmpty)
            .help("Tick every unused volume")
    }

    private func picked(_ volume: DockerInventory.Volume) -> Bool {
        volume.users.isEmpty && volume.prunedByDefault != flipped.contains(volume.name)
    }

    private func pick(_ volume: DockerInventory.Volume, _ on: Bool) {
        if on == volume.prunedByDefault { flipped.remove(volume.name) } else { flipped.insert(volume.name) }
    }

    @ViewBuilder private func empty(_ isEmpty: Bool) -> some View {
        if isEmpty { EmptyMessage("Docker has no \(tab.rawValue.lowercased()).") }
    }

    /// Off while a container uses it: Docker refuses, even when that container is stopped.
    private func remove(_ id: String, users: [DockerInventory.User], action: @escaping () -> Void) -> some View {
        Button("Remove", systemImage: "trash", action: action)
            .buttonStyle(CapButtonStyle(kind: .danger, compact: true))
            .disabled(!users.isEmpty || store.removing.contains(id))
            .help(users.isEmpty ? "Remove \(id)" : "Used by \(self.users(users))")
    }

    private func users(_ users: [DockerInventory.User]) -> String {
        users.isEmpty ? "-" : users.map { $0.running ? $0.name : "\($0.name) (stopped)" }.joined(separator: ", ")
    }

    private func size(_ bytes: Int64) -> Text { Text(bytes.formatted(.byteCount(style: .file))) }

    private func date(_ date: Date?) -> Text { date.map { Text($0, format: .relative(presentation: .named)) } ?? Text("-") }

    private func columns(_ name: some View, _ project: Text, _ users: Text, _ size: Text, _ date: Text, _ action: some View) -> some View {
        HStack(spacing: Space.item) {
            name.frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)
            project.frame(width: 120, alignment: .leading)
            users.foregroundStyle(Theme.secondary).frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
            size.frame(width: 80, alignment: .leading)
            date.foregroundStyle(Theme.secondary).frame(width: 100, alignment: .leading)
            action.frame(width: 90, alignment: .trailing)
        }
        .monospacedDigit()
        .lineLimit(1)
        .truncationMode(.middle)
        .padding(.horizontal, Space.panel)
    }
}
