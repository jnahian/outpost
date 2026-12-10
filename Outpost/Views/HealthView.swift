import SwiftUI

/// A checklist of what Outpost needs and how the Mac is doing, each line with how to fix it.
struct HealthView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let problems = store.checks.filter { $0.level == .warning || $0.level == .failing }.count
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.checks.isEmpty ? "Checking…" : problems == 0 ? "All \(store.checks.count) checks pass"
                         : "\(problems) of \(store.checks.count) checks need attention").fontWeight(.bold)
                    Text("Checked every 30 seconds while this window is open.").foregroundStyle(Theme.secondary)
                }
                Spacer()
                Button("Check again", systemImage: "arrow.clockwise") { Task { await store.refreshHealth() } }.help("Check again")
                    .buttonStyle(CapButtonStyle())
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .glass()

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(store.checks) { check in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            StatusDot(color: color(check.level))
                            Text(check.name).fontWeight(.bold).frame(width: 140, alignment: .leading)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(check.detail).foregroundStyle(check.level == .ok ? Theme.text : Theme.secondary)
                                if let fix = check.fix {
                                    Text(fix).font(Theme.mono).foregroundStyle(Theme.code).textSelection(.enabled)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(minHeight: 38)
                        .rowDivider()
                    }
                }
                .monospacedDigit()
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .solidPanel()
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
