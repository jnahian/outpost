import SwiftUI

enum NetworkTab: String, CaseIterable {
    case connections = "Connections", processes = "Processes", hosts = "Hosts", flags = "Flags"
}

enum NetworkRange: String, CaseIterable {
    case day = "24 hours", week = "7 days", all = "90 days"

    var seconds: TimeInterval {
        switch self {
        case .day: 86_400
        case .week: 7 * 86_400
        case .all: NetworkLog.retention
        }
    }
}

/// Every connection on the Mac from the capture helper: by connection, by process and by host, and the flags.
struct NetworkView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: Space.gap) {
            VStack(alignment: .leading, spacing: Space.item) {
                HStack(spacing: Space.gap) {
                    StatusDot(color: store.capturing ? Theme.green : store.captureInstalled ? Theme.amber : Theme.grey, glows: true)
                    VStack(alignment: .leading, spacing: Space.stack) {
                        Text(title).fontWeight(.bold)
                        Text("Process, host, address and bytes of each connection, kept 90 days. No payload is stored.").foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    let label = store.captureInstalled ? "Remove capture helper" : "Install capture helper"
                    Button(label, systemImage: store.captureInstalled ? "trash" : "lock.shield") { store.toggleCaptureHelper() }.help(label)
                        .buttonStyle(CapButtonStyle(kind: store.captureInstalled ? .danger : .primary))
                        .disabled(store.captureBusy)
                }
                if let error = store.networkError {
                    ErrorText(error)
                }
            }
            .card()

            HStack {
                switcher(NetworkTab.allCases, selection: $store.networkTab)
                Spacer()
                switcher(NetworkRange.allCases, selection: $store.networkRange)
            }

            switch store.networkTab {
            case .connections: connectionTable
            case .processes: summaryTable(store.networkProcesses, name: "Process", others: "Hosts", detail: "Signature")
            case .hosts: summaryTable(store.networkHosts, name: "Host", others: "Processes", detail: nil)
            case .flags: flagTable
            }
        }
        .task(id: "\(store.networkTab) \(store.networkRange) \(store.networkSearch)") { await store.refreshNetwork() }
    }

    private var title: String {
        if store.capturing { return "Recording every connection" }
        return store.captureInstalled ? "Capture helper installed, waiting for its first file" : "Capture helper not installed"
    }

    private var emptyText: String {
        store.captureInstalled ? (store.networkSearch.isEmpty ? "Nothing recorded in this range yet." : "Nothing matches \u{201C}\(store.networkSearch)\u{201D}.")
            : "Install the capture helper to record connections. macOS asks for your password once."
    }

    // MARK: Tables

    private var connectionTable: some View {
        DataTable {
            ForEach(store.connections) { connection in
                connectionColumns(
                    time: Text(connection.start, format: .dateTime.month(.abbreviated).day().hour().minute().second()),
                    process: Text(connection.process).fontWeight(.bold) + Text(connection.via.map { " via \($0)" } ?? "").foregroundStyle(Theme.secondary),
                    direction: connection.outbound ? "out" : "in",
                    remote: Text("\(connection.remote):\(String(connection.remotePort))"),
                    transport: connection.transport == "udp" ? "QUIC" : "TCP",
                    sent: bytes(connection.bytesOut, open: connection.end == nil),
                    received: bytes(connection.bytesIn, open: connection.end == nil)
                )
                .tableRow()
            }
            if store.connections.isEmpty { EmptyMessage(emptyText) }
        } header: {
            connectionColumns(time: Text("Time"), process: Text("Process"), direction: "Dir", remote: Text("Host"), transport: "Proto", sent: "Sent", received: "Received")
        }
    }

    private func connectionColumns(time: Text, process: Text, direction: String, remote: Text, transport: String, sent: String, received: String) -> some View {
        HStack(spacing: Space.item) {
            time.foregroundStyle(Theme.secondary).frame(width: 130, alignment: .leading)
            process.frame(width: 200, alignment: .leading)
            Text(direction).foregroundStyle(Theme.secondary).frame(width: 30, alignment: .leading)
            remote.font(Theme.mono).foregroundStyle(Theme.code).frame(maxWidth: .infinity, alignment: .leading)
            Text(transport).foregroundStyle(Theme.secondary).frame(width: 50, alignment: .leading)
            Text(sent).frame(width: 80, alignment: .trailing)
            Text(received).frame(width: 80, alignment: .trailing)
        }
        .monospacedDigit()
        .lineLimit(1)
        .truncationMode(.middle)
        .padding(.horizontal, Space.panel)
    }

    private func summaryTable(_ rows: [NetworkLog.Summary], name: String, others: String, detail: String?) -> some View {
        DataTable {
            ForEach(rows) { row in
                summaryColumns(name: Text(row.name).fontWeight(.bold), connections: String(row.connections), others: String(row.others),
                               sent: bytes(row.bytesOut, open: false), received: bytes(row.bytesIn, open: false),
                               firstSeen: row.firstSeen == .distantPast ? Text("-") : Text(row.firstSeen, format: .relative(presentation: .named)),
                               detail: detail == nil ? nil : row.detail ?? "-")
                    .tableRow()
            }
            if rows.isEmpty { EmptyMessage(emptyText) }
        } header: {
            summaryColumns(name: Text(name), connections: "Connections", others: others, sent: "Sent", received: "Received", firstSeen: Text("First seen"), detail: detail)
        }
    }

    private func summaryColumns(name: Text, connections: String, others: String, sent: String, received: String, firstSeen: Text, detail: String?) -> some View {
        HStack(spacing: Space.item) {
            name.frame(maxWidth: .infinity, alignment: .leading)
            if let detail { Text(detail).foregroundStyle(Theme.secondary).frame(width: 90, alignment: .leading) }
            Text(connections).frame(width: 90, alignment: .trailing)
            Text(others).frame(width: 80, alignment: .trailing)
            Text(sent).frame(width: 80, alignment: .trailing)
            Text(received).frame(width: 80, alignment: .trailing)
            firstSeen.foregroundStyle(Theme.secondary).frame(width: 130, alignment: .leading).padding(.leading, Space.item)
        }
        .monospacedDigit()
        .lineLimit(1)
        .truncationMode(.middle)
        .padding(.horizontal, Space.panel)
    }

    private var flagTable: some View {
        DataTable {
            ForEach(store.networkFlags) { flag in
                flagColumns(time: Text(flag.time, format: .dateTime.month(.abbreviated).day().hour().minute()),
                            kind: Text(flag.kind).fontWeight(.bold).foregroundStyle(Theme.amber), process: flag.process, detail: flag.detail)
                    .tableRow()
            }
            if store.networkFlags.isEmpty {
                EmptyMessage(store.captureInstalled && store.networkSearch.isEmpty
                             ? "No flags. A process gets a flag for a host new to it after its first day, an upload over 50 MB, or a missing signature."
                             : emptyText)
            }
        } header: {
            flagColumns(time: Text("Time"), kind: Text("Flag"), process: "Process", detail: "What happened")
        }
    }

    private func flagColumns(time: Text, kind: Text, process: String, detail: String) -> some View {
        HStack(spacing: Space.item) {
            time.foregroundStyle(Theme.secondary).frame(width: 110, alignment: .leading)
            kind.frame(width: 130, alignment: .leading)
            Text(process).frame(width: 160, alignment: .leading)
            Text(detail).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
        }
        .monospacedDigit()
        .lineLimit(1)
        .truncationMode(.middle)
        .padding(.horizontal, Space.panel)
    }

    /// A byte count, "open" for a connection that has not closed, "-" when the capture missed its start.
    private func bytes(_ count: Int64?, open: Bool) -> String {
        open ? "open" : count.map { $0.formatted(.byteCount(style: .file)) } ?? "-"
    }

    /// Pills in a track, as Docker's lists switch.
    private func switcher<Item: RawRepresentable<String> & Hashable>(_ items: [Item], selection: Binding<Item>) -> some View {
        HStack(spacing: Space.stack) {
            ForEach(items, id: \.self) { item in
                Button { selection.wrappedValue = item } label: {
                    Text(item.rawValue).padding(.horizontal, Space.gap).frame(height: Metric.compactPill).contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .background(selection.wrappedValue == item ? Theme.selection : .clear, in: Capsule())
            }
        }
        .padding(Space.stack)
        .pillTrack()
    }
}
