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
    static let dangerBorder = Color(hex: 0xF87171).opacity(0.45)
    static let green = Color(hex: 0x4ADE80)
    static let amber = Color(hex: 0xFBBF24)
    static let grey = Color(hex: 0x6B7484)

    static let mono = Font.system(size: 12, design: .monospaced)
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
    func glass(radius: CGFloat = 18, fill: Double = 0.07, border: Double = 0.16) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Color.white.opacity(fill), in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(border)))
            .shadow(color: .black.opacity(0.28), radius: 15, y: 10)
    }

    /// A near-opaque panel for dense content: the project console and the tables.
    func solidPanel() -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return background(Theme.ground.opacity(0.9), in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.1)))
    }

    /// Small uppercase caption over a group or a table column.
    func sectionLabel() -> some View {
        font(.system(size: 11, weight: .semibold)).tracking(0.55).textCase(.uppercase).foregroundStyle(Theme.secondary)
    }

    func rowDivider() -> some View {
        overlay(alignment: .top) { Color.white.opacity(0.07).frame(height: 1) }
    }
}

/// The pill button used for every action. It shows only its icon, and its title as a tooltip, unless it is `titled`.
struct CapButtonStyle: ButtonStyle {
    enum Kind { case normal, primary, danger }
    var kind = Kind.normal
    var compact = false
    var titled = false   // only Stop all on a project tile keeps its title
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Group {
            if titled { configuration.label } else { configuration.label.labelStyle(.iconOnly) }
        }
            .fontWeight(kind == .normal ? .regular : .semibold)
            .foregroundStyle(kind == .danger ? Theme.danger : kind == .primary ? Color.white : Theme.text)
            .padding(.horizontal, compact ? 8 : 12)
            .frame(minHeight: compact ? 26 : 30)
            .background(kind == .primary ? Theme.primary : Color.white.opacity(0.1), in: Capsule())
            .overlay(Capsule().strokeBorder(kind == .danger ? Theme.dangerBorder : Color.white.opacity(0.2)))
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }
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
