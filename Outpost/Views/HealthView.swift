import SwiftUI

/// A checklist of what Outpost needs and how the Mac is doing, each line with how to fix it.
struct HealthView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let problems = store.checks.filter { $0.level == .warning || $0.level == .failing }.count
        VStack(alignment: .leading, spacing: Space.gap) {
            HStack(spacing: Space.gap) {
                VStack(alignment: .leading, spacing: Space.stack) {
                    Text(store.checks.isEmpty ? "Checking…" : problems == 0 ? "All \(store.checks.count) checks pass"
                         : "\(problems) of \(store.checks.count) checks need attention").fontWeight(.bold)
                    Text("Checked every 30 seconds while this window is open.").foregroundStyle(Theme.secondary)
                }
                Spacer()
                Button("Check again", systemImage: "arrow.clockwise") { Task { await store.refreshHealth() } }.help("Check again")
                    .buttonStyle(CapButtonStyle())
            }
            .card()

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(store.checks) { check in
                        HStack(alignment: .firstTextBaseline, spacing: Space.gap) {
                            StatusDot(color: color(check.level))
                            Text(check.name).fontWeight(.bold).frame(width: 140, alignment: .leading)
                            VStack(alignment: .leading, spacing: Space.group) {
                                Text(check.detail).foregroundStyle(check.level == .ok ? Theme.text : Theme.secondary)
                                if let fix = check.fix {
                                    Text(fix).font(Theme.mono).foregroundStyle(Theme.code).textSelection(.enabled)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, Space.panel)
                        .padding(.vertical, Space.row)
                        .tableRow()
                    }
                }
                .monospacedDigit()
            }
            .tablePanel()
        }
    }

    private func color(_ level: Health.Check.Level) -> Color {
        switch level {
        case .ok: Theme.green
        case .off: Theme.grey
        case .warning: Theme.amber
        case .failing: Theme.danger
        }
    }
}
