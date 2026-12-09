import SwiftUI

/// Docker's disk use and the build folders in the code folders, with what can be removed.
struct StorageView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(free).fontWeight(.bold)
                    Text(summary).foregroundStyle(Theme.secondary)
                }
                Spacer()
                Button(store.measuring ? "Measuring…" : "Measure again") { store.measureBuildFolders() }
                    .buttonStyle(CapButtonStyle())
                    .disabled(store.measuring)
            }
            .monospacedDigit()
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .glass()

            if let error = store.storageError {
                Text(error).font(Theme.mono).foregroundStyle(Theme.danger).textSelection(.enabled)
                    .padding(.horizontal, 4)
            }

            VStack(spacing: 0) {
                dockerColumns(type: "Docker", count: "Count", size: "Size", reclaimable: "Reclaimable", action: Text(""))
                    .sectionLabel()
                    .padding(.vertical, 8)
                ForEach(store.dockerDisk) { line in
                    dockerColumns(type: line.type, count: line.active == line.totalCount ? line.totalCount : "\(line.totalCount), \(line.active) in use",
                                  size: line.size, reclaimable: line.reclaimable,
                                  action: Button("Prune") { store.prune(line) }
                                      .buttonStyle(CapButtonStyle(kind: .danger, compact: true))
                                      .disabled(store.pruning.contains(line.type)))
                        .frame(minHeight: 38)
                        .rowDivider()
                }
            }
            .padding(.vertical, 6)
            .solidPanel()

            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Section {
                        ForEach(store.buildFolders.sorted { ($0.bytes ?? 0) > ($1.bytes ?? 0) }) { folder in
                            folderRow(folder)
                                .frame(minHeight: 38)
                                .rowDivider()
                        }
                        if store.buildFolders.isEmpty {
                            Text(store.measuring ? "Looking for build folders in your code folders…" : "No build folders: none of your repositories has an ignored node_modules, dist, build or the like.")
                                .foregroundStyle(Theme.secondary)
                                .padding(28)
                        }
                    } header: {
                        folderColumns(project: Text("Build folder"), folder: Text(""), size: "Size", changed: Text("Changed"), action: Text(""))
                            .sectionLabel()
                            .padding(.vertical, 8)
                            .background(Theme.ground)
                    }
                }
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .solidPanel()
        }
        .task { await store.refreshStorage() }
    }

    private var free: String {
        let volume = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        guard let available = volume?.volumeAvailableCapacityForImportantUsage, let total = volume?.volumeTotalCapacity else { return "Disk" }
        return "\(available.formatted(.byteCount(style: .file))) free of \(Int64(total).formatted(.byteCount(style: .file)))"
    }

    private var summary: String {
        let folders = store.buildFolders.compactMap(\.bytes).reduce(0, +)
        let measured = "Build folders take \(Int64(folders).formatted(.byteCount(style: .file)))"
        return "\(store.measuring ? measured + " so far" : measured), in \(store.buildFolders.count) folders across your repositories."
    }

    private func folderRow(_ folder: DiskUsage.Folder) -> some View {
        let running = store.projects.contains { $0.id.path == folder.repository.standardizedFileURL.path && $0.state != .stopped }
        let path = String(folder.url.path.dropFirst(folder.repository.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return folderColumns(
            project: Text(folder.repository.lastPathComponent).fontWeight(.bold),
            folder: Text(path).font(Theme.mono).foregroundStyle(Theme.code),
            size: folder.bytes.map { Int64($0).formatted(.byteCount(style: .file)) } ?? "measuring",
            changed: folder.modified.map { Text($0, format: .relative(presentation: .named)) } ?? Text("-"),
            action: Button("Move to Trash") { store.moveToTrash(folder) }
                .buttonStyle(CapButtonStyle(kind: .danger, compact: true))
                .disabled(running)
                .help(running ? "\(folder.repository.lastPathComponent) is running" : folder.url.path)
        )
    }

    private func dockerColumns(type: String, count: String, size: String, reclaimable: String, action: some View) -> some View {
        HStack(spacing: 8) {
            Text(type).frame(maxWidth: .infinity, alignment: .leading)
            Text(count).foregroundStyle(Theme.secondary).frame(width: 140, alignment: .leading)
            Text(size).frame(width: 90, alignment: .leading)
            Text(reclaimable).frame(width: 130, alignment: .leading)
            action.frame(width: 130, alignment: .trailing)
        }
        .monospacedDigit()
        .lineLimit(1)
        .padding(.horizontal, 16)
    }

    private func folderColumns(project: Text, folder: Text, size: String, changed: Text, action: some View) -> some View {
        HStack(spacing: 8) {
            project.frame(width: 170, alignment: .leading)
            folder.frame(maxWidth: .infinity, alignment: .leading)
            Text(size).frame(width: 90, alignment: .leading)
            changed.foregroundStyle(Theme.secondary).frame(width: 130, alignment: .leading)
            action.frame(width: 130, alignment: .trailing)
        }
        .monospacedDigit()
        .lineLimit(1)
        .truncationMode(.middle)
        .padding(.horizontal, 16)
    }
}
