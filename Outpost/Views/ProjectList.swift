import SwiftUI

/// The project tiles in one row that scrolls sideways.
struct ProjectList: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Binding var selection: Project.ID?
    let current: Project.ID?

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(store.projects) { project in
                        tile(project).frame(width: 220).id(project.id)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: current) { _, id in if let id { withAnimation { scroller.scrollTo(id) } } }
        }
        .background {
            KeyCommand(shortcut: store.keys.shortcut(.previousProject)) { step(-1) }
            KeyCommand(shortcut: store.keys.shortcut(.nextProject)) { step(1) }
        }
    }

    private func step(_ by: Int) {
        guard let index = store.projects.firstIndex(where: { $0.id == current }) else { return }
        selection = store.projects[min(max(index + by, 0), store.projects.count - 1)].id
    }

    private func tile(_ project: Project) -> some View {
        let selected = project.id == current
        return VStack(alignment: .leading, spacing: 10) {
            Button { selection = project.id } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        StatusDot(color: store.dot(project), glows: true)
                        Text(project.name).font(.system(size: 14, weight: .bold)).lineLimit(1)
                    }
                    Text(project.branch ?? "no branch").font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(project.name)")

            // Each port opens localhost in the browser.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if project.ports.isEmpty { Text("no ports") }
                    ForEach(project.ports, id: \.self) { port in
                        Button(":\(String(port))") { openURL(URL(string: "http://localhost:\(port)")!) }
                            .buttonStyle(.plain)
                    }
                    ForEach(project.tunnels.compactMap(\.hostname), id: \.self) { Text($0) }
                }
                .font(Theme.mono)
                .foregroundStyle(Theme.code)
            }

            VStack(spacing: 5) {
                HStack {
                    Text(project.totalRAM.memoryText)
                    Spacer()
                    Text("\(project.totalCPU.formatted(.number.precision(.fractionLength(0))))% CPU").foregroundStyle(Theme.secondary)
                }
                .font(.system(size: 12))
                .monospacedDigit()
                // Full at 40% of one core.
                Capsule().fill(Color.white.opacity(0.14)).frame(height: 4).overlay(alignment: .leading) {
                    GeometryReader { bar in
                        Capsule().fill(Theme.green).frame(width: bar.size.width * min(1, project.totalCPU / 40))
                    }
                }
            }

            if project.state == .stopped || store.starting.contains(project.id) {
                StartButton(project: project, fillsWidth: true)
            } else {
                StopAllButton(project: project, fillsWidth: true)
            }
        }
        .padding(12)
        .glass(fill: selected ? 0.15 : 0.06, border: selected ? 0.5 : 0.16)
    }
}
