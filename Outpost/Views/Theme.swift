import SwiftUI

/// The Glass design. DESIGN.md explains each token and where it is used.
enum Theme {
    static let ground = Color(hex: 0x0B0F16)
    static let logGround = Color(hex: 0x05070B)
    static let text = Color(hex: 0xF2F4F8)
    static let secondary = Color(hex: 0xAAB2C0)
    static let code = Color(hex: 0xDFE5EE)
    static let link = Color(hex: 0x9CC4FF)
    static let primary = Color(hex: 0x1B66D9)
    static let danger = Color(hex: 0xFFB4AB)
    static let red = Color(hex: 0xF87171)
    static let dangerBorder = red.opacity(0.45)
    static let green = Color(hex: 0x4ADE80)
    static let amber = Color(hex: 0xFBBF24)
    static let grey = Color(hex: 0x6B7484)
    static let purple = Color(hex: 0xD8B4FE)   // log text only
    static let cyan = Color(hex: 0x67E8F9)     // log text only
    static let popover = Color(.sRGB, red: 22 / 255, green: 28 / 255, blue: 40 / 255, opacity: 0.78)

    // Lines and fills over the ground: white at a low opacity, lightest first.
    static let divider = Color.white.opacity(0.07)
    static let fill = Color.white.opacity(0.1)
    static let track = Color.white.opacity(0.14)
    static let selection = Color.white.opacity(0.16)
    static let stroke = Color.white.opacity(0.2)

    static let sectionTitle = Font.system(size: 22, weight: .semibold)
    static let consoleTitle = Font.system(size: 18, weight: .semibold)
    static let tileName = Font.system(size: 14, weight: .bold)
    static let body = Font.system(size: 13)
    static let detail = Font.system(size: 12)
    static let label = Font.system(size: 11, weight: .semibold)
    static let mono = Font.system(size: 12, design: .monospaced)
}

/// Spacing, smallest first. Stacks and padding use these, never a bare number.
enum Space {
    static let stack: CGFloat = 2      // a line over its detail, navigation rows, tab pills in their track
    static let group: CGFloat = 4      // a group label over its rows, a caption's inset beside a panel
    static let control: CGFloat = 6    // pills side by side, a panel's inset above and below its rows
    static let item: CGFloat = 8       // items in a row, a table header's padding
    static let row: CGFloat = 10       // inside a navigation row and the navigation panel, a menu bar tile
    static let gap: CGFloat = 12       // between panels, the window's padding, inside a tile
    static let section: CGFloat = 14   // between console groups, a card's height padding, the popover's padding
    static let panel: CGFloat = 16     // inside the console, the side padding of a card and a table row
    static let empty: CGFloat = 28     // around the message in an empty table
}

enum Radius {
    static let panel: CGFloat = 18   // glass and solid panels
    static let tile: CGFloat = 14    // menu bar tiles
    static let inset: CGFloat = 12   // the log, the problem banner, the stopped message
    static let row: CGFloat = 10     // a navigation row, a highlighted table row
}

/// Fixed heights and widths that recur. A column width used by one table stays in that table.
enum Metric {
    static let pill: CGFloat = 30
    static let compactPill: CGFloat = 26
    static let navRow: CGFloat = 34
    static let tableRow: CGFloat = 38
    static let sidebar: CGFloat = 190       // the navigation panel and the Settings page list
    static let iconColumn: CGFloat = 18     // a navigation row's symbol, so the names line up
    static let ramColumn: CGFloat = 76
    static let cpuColumn: CGFloat = 56
    static let portsColumn: CGFloat = 110
    static let portsBesideLog: CGFloat = 60
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// The window ground: two soft glows. The top-left one drifts from teal to orange as total CPU load rises.
struct Backdrop: View {
    let load: Double   // 0 to 1

    var body: some View {
        func mix(_ idle: Double, _ busy: Double) -> Double { (idle + (busy - idle) * load) / 255 }
        return ZStack {
            Theme.ground
            RadialGradient(colors: [Color(.sRGB, red: mix(45, 251), green: mix(212, 146), blue: mix(191, 60), opacity: 0.34), .clear],
                           center: UnitPoint(x: 0.18, y: 0), startRadius: 0, endRadius: 560)
            RadialGradient(colors: [Color(.sRGB, red: 84 / 255, green: 120 / 255, blue: 1, opacity: 0.3), .clear],
                           center: UnitPoint(x: 0.92, y: 1), startRadius: 0, endRadius: 480)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 1), value: load)
    }
}

extension View {
    /// A translucent panel that lets the backdrop through: navigation, project tiles, the Colima card.
    func glass(radius: CGFloat = Radius.panel, fill: Double = 0.07, border: Double = 0.16) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Color.white.opacity(fill), in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(border)))
            .shadow(color: .black.opacity(0.28), radius: 15, y: 10)
    }

    /// A near-opaque panel for dense content: the project console and the tables.
    func solidPanel() -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
        return background(Theme.ground.opacity(0.9), in: shape)
            .overlay(shape.strokeBorder(Theme.fill))
    }

    /// A glass card at the top of a section: Colima, Storage, Health.
    func card() -> some View {
        padding(.horizontal, Space.panel).padding(.vertical, Space.section).glass()
    }

    /// A solid panel that fills the rest of the column, with its rows inset from its top and bottom edges.
    func tablePanel() -> some View {
        padding(.vertical, Space.control).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).solidPanel()
    }

    /// A table row: at least 38 pt tall, with a line above it.
    func tableRow() -> some View {
        frame(minHeight: Metric.tableRow).rowDivider()
    }

    /// Tints the row whose log is open.
    func rowHighlight(_ on: Bool) -> some View {
        background(on ? Theme.fill : .clear, in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
    }

    /// The pill shape of a text field or a tab track: white 10% fill, white 20% border.
    func pillTrack() -> some View {
        background(Theme.fill, in: Capsule()).overlay(Capsule().strokeBorder(Theme.stroke))
    }

    /// A text field in a pill, 30 pt tall, or 26 pt beside compact buttons.
    func pillField(compact: Bool = false) -> some View {
        padding(.horizontal, compact ? Space.row : Space.gap).frame(height: compact ? Metric.compactPill : Metric.pill).pillTrack()
    }

    /// The ground of the log pane.
    func logWell() -> some View {
        background(Theme.logGround, in: RoundedRectangle(cornerRadius: Radius.inset, style: .continuous))
    }

    /// Small uppercase caption over a group or a table column.
    func sectionLabel() -> some View {
        font(Theme.label).tracking(0.55).textCase(.uppercase).foregroundStyle(Theme.secondary)
    }

    func rowDivider() -> some View {
        overlay(alignment: .top) { Theme.divider.frame(height: 1) }
    }
}

/// A solid panel with a column header pinned above scrolling rows. The header is pinned inside the scroll
/// view so it gets the same width as the rows beside the scroll bar.
struct DataTable<Header: View, Rows: View>: View {
    @ViewBuilder let rows: Rows
    @ViewBuilder let header: Header

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    rows
                } header: {
                    header.sectionLabel().padding(.vertical, Space.item).background(Theme.ground)
                }
            }
        }
        .tablePanel()
    }
}

/// What an empty table says, in its middle.
struct EmptyMessage: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View { Text(text).foregroundStyle(Theme.secondary).padding(Space.empty) }
}

/// An error from a command, shown as it came: monospaced, in `danger`, selectable.
struct ErrorText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View { Text(text).font(Theme.mono).foregroundStyle(Theme.danger).textSelection(.enabled) }
}

/// A row in the navigation panel or the Settings page list: filled white 16% while selected.
struct NavRowStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, Space.row)
            .frame(maxWidth: .infinity, minHeight: Metric.navRow, alignment: .leading)
            .background(selected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// The pill button used for every action. It shows only its icon, and its title as a tooltip, unless it is `titled`.
struct CapButtonStyle: ButtonStyle {
    enum Kind { case normal, primary, danger }
    var kind = Kind.normal
    var compact = false
    var titled = false   // only Stop all on a project tile keeps its title
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.pillTitles) private var pillTitles

    func makeBody(configuration: Configuration) -> some View {
        Group {
            if titled || pillTitles { configuration.label } else { configuration.label.labelStyle(.iconOnly) }
        }
            .fontWeight(kind == .normal ? .regular : .semibold)
            .foregroundStyle(kind == .danger ? Theme.danger : kind == .primary ? Color.white : Theme.text)
            .padding(.horizontal, compact ? Space.item : Space.gap)
            .frame(minHeight: compact ? Metric.compactPill : Metric.pill)
            .background(kind == .primary ? Theme.primary : Theme.fill, in: Capsule())
            .overlay(Capsule().strokeBorder(kind == .danger ? Theme.dangerBorder : Theme.stroke))
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }
}

extension EnvironmentValues {
    /// Pills show their title beside the icon: set by the menu bar popover.
    @Entry var pillTitles = false
}

/// A name that opens something, such as a log: `link` colour, underlined under the pointer.
struct LinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { LinkLabel(configuration: configuration) }

    private struct LinkLabel: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            let label = configuration.label
                .foregroundStyle(Theme.link)
                .underline(hovering)
                .opacity(configuration.isPressed ? 0.7 : 1)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
            if #available(macOS 15, *) { label.pointerStyle(.link) } else { label }
        }
    }
}

struct StatusDot: View {
    let color: Color
    var glows = false

    var body: some View {
        Circle().fill(color).frame(width: 8, height: 8).shadow(color: glows ? color : .clear, radius: 5)
    }
}

extension UInt64 {
    var memoryText: String { formatted(.byteCount(style: .memory)) }
}

extension Double {
    var cpuText: String { formatted(.number.precision(.fractionLength(1))) + "%" }
}

extension AppStore {
    func dot(_ project: Project) -> Color {
        if starting.contains(project.id) { return Theme.amber }
        switch project.state {
        case .running: return Theme.green
        case .partial: return Theme.amber
        case .stopped: return Theme.grey
        }
    }
}

/// A key with no button to put it on. Used in a `.background`.
struct KeyCommand: View {
    let shortcut: KeyboardShortcut?
    let action: () -> Void

    var body: some View {
        Button("", action: action).keyboardShortcut(shortcut).opacity(0).accessibilityHidden(true)
    }
}

struct StartButton: View {
    @Environment(AppStore.self) private var store
    let project: Project
    var fillsWidth = false
    var shortcut: KeyboardShortcut?   // only the console's button has one: there is a button per tile

    var body: some View {
        let starting = store.starting.contains(project.id)
        let title = starting ? "Starting" : "Start"
        Button { store.start(project) } label: {
            Label(title, systemImage: "play.fill").frame(maxWidth: fillsWidth ? .infinity : nil)
        }
        .buttonStyle(CapButtonStyle(kind: .primary))
        .keyboardShortcut(shortcut)
        .help(shortcut == nil ? title : store.keys.tip(title, .start))
        .disabled(starting)
    }
}

/// Asks first unless settings.confirm_stop_all is false, because by default this stops every process whose
/// working directory is in the repo, shells included, and the containers of its Compose project.
struct StopAllButton: View {
    @Environment(AppStore.self) private var store
    let project: Project
    var fillsWidth = false
    var shortcut: KeyboardShortcut?
    @State private var confirming = false

    var body: some View {
        Button {
            if store.config.settings?.confirmStopAll ?? true { confirming = true } else { store.stopAll(project) }
        } label: {
            Label("Stop all", systemImage: "stop.fill").fontWeight(.semibold).frame(maxWidth: fillsWidth ? .infinity : nil)
        }
        .buttonStyle(CapButtonStyle(titled: fillsWidth))
        .keyboardShortcut(shortcut)
        .help(shortcut == nil ? "Stop all" : store.keys.tip("Stop all", .stopAll))
        .confirmationDialog(question, isPresented: $confirming) {
            Button("Stop All", role: .destructive) { store.stopAll(project) }
        }
    }

    private var question: String {
        let running = store.stoppableContainers(of: project).count
        let containers = running == 0 ? "" : " and \(running) containers"
        return "Stop \(store.stoppableProcesses(of: project).count) processes\(containers) in \(project.name)?"
    }
}
