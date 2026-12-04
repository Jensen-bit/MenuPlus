import AppKit
import SwiftUI

enum MainTab: String, CaseIterable {
    case home, monitor, apps, clipboard, windows, settings

    var icon: String {
        switch self {
        case .home: return "square.grid.2x2"
        case .apps: return "square.stack.3d.up"
        case .monitor: return "waveform.path.ecg"
        case .clipboard: return "doc.on.clipboard"
        case .windows: return "rectangle.split.2x1"
        case .settings: return "gearshape"
        }
    }

    var title: String {
        switch self {
        case .home: return "Home"
        case .apps: return "Apps"
        case .monitor: return "Monitor"
        case .clipboard: return "Clipboard"
        case .windows: return "Windows"
        case .settings: return "Settings"
        }
    }
}

struct MainView: View {
    @EnvironmentObject var settings: AppSettings
    @State private var tab: MainTab = .home
    @State private var direction: CGFloat = 1
    @Namespace private var tabHighlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func select(_ item: MainTab) {
        guard item != tab else { return }
        let all = MainTab.allCases
        direction = (all.firstIndex(of: item) ?? 0) > (all.firstIndex(of: tab) ?? 0) ? 1 : -1
        withAnimation(reduceMotion ? .easeInOut(duration: 0.1) : .spring(response: 0.24, dampingFraction: 0.9)) {
            tab = item
        }
    }

    private var pageTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .offset(x: 18 * direction).combined(with: .opacity),
            removal: .opacity
        )
    }

    var body: some View {
        let theme = settings.theme
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(MainTab.allCases, id: \.self) { item in
                    Button {
                        select(item)
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: item.icon).font(.system(size: 14, weight: .semibold))
                            Text(item.title).font(.system(size: 9, weight: .medium))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .foregroundColor(tab == item ? .white : theme.muted)
                        .background {
                            if tab == item {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(theme.accent)
                                    .matchedGeometryEffect(id: "highlight", in: tabHighlight)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 6)

            ZStack {
                ScrollView(.vertical, showsIndicators: false) {
                    Group {
                        switch tab {
                        case .home: HomeView()
                        case .apps: AppsView()
                        case .monitor: MonitorView()
                        case .clipboard: ClipboardMenuView()
                        case .windows: WindowsView()
                        case .settings: SettingsView()
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
                // A fresh page per tab, so each one starts at the top and can animate in.
                .id(tab)
                .transition(pageTransition)
            }
            .frame(maxHeight: .infinity)
            .clipped()

            QuitButton(theme: theme)
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
        }
        .frame(width: 380, height: 660)
        .background(ThemeBackground(settings: settings))
        .foregroundColor(theme.text)
        .environment(\.colorScheme, theme.isDark ? .dark : .light)
        .background(WindowVisibilityReader())
    }
}

struct QuitButton: View {
    let theme: Theme
    @State private var hovering = false

    private let quitRed = Color(hex: 0xFF453A)

    var body: some View {
        Button {
            NSApp.terminate(nil)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "power")
                    .font(.system(size: 13, weight: .bold))
                Text("Quit Menu+")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("⌘Q")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(hovering ? .white.opacity(0.8) : theme.muted)
            }
            .foregroundColor(hovering ? .white : theme.text)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(hovering ? quitRed : theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(hovering ? quitRed : theme.stroke, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .keyboardShortcut("q", modifiers: .command)
        .onHover { over in
            withAnimation(.easeOut(duration: 0.15)) { hovering = over }
        }
    }
}

struct ControlTile<Accessory: View>: View {
    let title: String
    let status: String
    let icon: String
    let isOn: Bool
    let theme: Theme
    let action: () -> Void
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 10) {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(isOn ? .white : theme.text)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(isOn ? theme.accent : (theme.isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.08))))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.system(size: 12, weight: .semibold))
                        Text(status)
                            .font(.system(size: 11))
                            .foregroundColor(theme.muted)
                            .monospacedDigit()
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(isOn ? "On, \(status)" : "Off")
            accessory()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(theme.stroke, lineWidth: 1))
        .animation(.easeOut(duration: 0.15), value: isOn)
    }
}

extension ControlTile where Accessory == EmptyView {
    init(title: String, status: String, icon: String, isOn: Bool, theme: Theme, action: @escaping () -> Void) {
        self.init(title: title, status: status, icon: icon, isOn: isOn, theme: theme, action: action) { EmptyView() }
    }
}

struct HomeView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var monitor: SystemMonitor
    @EnvironmentObject var awake: AwakeManager
    @EnvironmentObject var cleaner: KeyboardCleaner
    @EnvironmentObject var clipboard: ClipboardStore
    @ObservedObject private var access = AccessStatus.shared
    @State private var hoveredRing: RingKind?

    enum RingKind { case cpu, mem, disk }

    private let durations: [(minutes: Int, short: String, long: String)] = [
        (15, "15m", "15 minutes"), (30, "30m", "30 minutes"), (60, "1h", "1 hour"),
        (120, "2h", "2 hours"), (240, "4h", "4 hours"), (0, "∞", "Until turned off"),
    ]

    var body: some View {
        let theme = settings.theme
        VStack(spacing: 12) {
            if settings.showRings {
                VStack(spacing: 10) {
                    HStack(spacing: 0) {
                        ringTile(.cpu, value: monitor.cpu, color: theme.cpu, title: "CPU", detail: percent(monitor.cpu))
                        ringTile(.mem, value: monitor.memFraction, color: theme.mem, title: "MEM", detail: percent(monitor.memFraction))
                        ringTile(.disk, value: monitor.diskFraction, color: theme.disk, title: "DISK", detail: percent(monitor.diskFraction))
                    }
                    Divider().opacity(0.3)
                    // Both rows share one slot so hovering swaps them in place without changing the card's height.
                    ZStack {
                        detailRow(for: hoveredRing ?? .cpu)
                            .opacity(hoveredRing == nil ? 0 : 1)
                        HStack(spacing: 0) {
                            statTile(icon: "arrow.down", title: "DOWN", value: compactRate(monitor.netIn), color: theme.net)
                            statTile(icon: "arrow.up", title: "UP", value: compactRate(monitor.netOut), color: theme.net)
                            statTile(icon: "cube", title: "GPU", value: monitor.gpu.map(percent) ?? "–", color: theme.cpu)
                        }
                        .opacity(hoveredRing == nil ? 1 : 0)
                    }
                }
                .card(theme)
            }

            if !access.trusted && (settings.windowManager || settings.pasteDirectly) {
                AccessibilityBanner(theme: theme, reason: "Window snapping, paste-into-app and keyboard cleaning use it. Turn on Menu+ in the list, then come back.")
            }

            // Control Center-style buttons: the round icon fills with the accent colour when on.
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ControlTile(title: "Windows", status: settings.windowManager ? "On" : "Off",
                            icon: "rectangle.split.2x1", isOn: settings.windowManager, theme: theme) {
                    settings.windowManager.toggle()
                }
                ControlTile(title: "Clipboard", status: settings.clipboardEnabled ? "\(clipboard.items.count) items" : "Off",
                            icon: "doc.on.clipboard", isOn: settings.clipboardEnabled, theme: theme) {
                    settings.clipboardEnabled.toggle()
                }
                ControlTile(title: "Clean Keys", status: cleaner.active ? "\(cleaner.remaining)s left" : "\(settings.cleanSeconds) s lock",
                            icon: "keyboard", isOn: cleaner.active, theme: theme) {
                    cleaner.active ? cleaner.stop() : cleaner.start(seconds: settings.cleanSeconds)
                }
                ControlTile(title: "Stay Awake", status: awakeStatus,
                            icon: "cup.and.saucer", isOn: awake.active, theme: theme,
                            action: { awake.active ? awake.stop() : awake.start(minutes: settings.awakeMinutes) }) {
                    // Picking a time also starts Stay Awake for that long.
                    Menu {
                        ForEach(durations, id: \.minutes) { option in
                            Button {
                                settings.awakeMinutes = option.minutes
                                awake.start(minutes: option.minutes)
                            } label: {
                                if settings.awakeMinutes == option.minutes {
                                    Label(option.long, systemImage: "checkmark")
                                } else {
                                    Text(option.long)
                                }
                            }
                        }
                    } label: {
                        Text(durations.first { $0.minutes == settings.awakeMinutes }?.short ?? "∞")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.visible)
                    .fixedSize()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.black.opacity(theme.isDark ? 0.28 : 0.06)))
                    .help("How long to stay awake")
                }
            }

        }
    }

    /// Short Prevent Sleep status that fits a tile: "Off", "On" or "12m left".
    private var awakeStatus: String {
        guard awake.active else { return "Off" }
        guard let until = awake.until else { return "On" }
        let seconds = max(Int(until.timeIntervalSince(awake.now)), 0)
        let h = seconds / 3600, m = (seconds % 3600) / 60
        if h > 0 { return "\(h)h \(m)m left" }
        return m > 0 ? "\(m)m left" : "\(seconds)s left"
    }

    private func statTile(icon: String, title: String, value: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            HStack(spacing: 3) {
                Image(systemName: icon).foregroundColor(color)
                Text(title).foregroundColor(settings.theme.muted)
            }
            .font(.system(size: 9, weight: .semibold))
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func detailRow(for ring: RingKind) -> some View {
        let theme = settings.theme
        HStack(spacing: 0) {
            switch ring {
            case .cpu:
                statTile(icon: "person.fill", title: "USER", value: percent(monitor.cpuUser), color: theme.cpu)
                statTile(icon: "gearshape.fill", title: "SYSTEM", value: percent(monitor.cpuSys), color: theme.cpu)
                statTile(icon: "moon.fill", title: "IDLE", value: percent(max(1 - monitor.cpu, 0)), color: theme.muted)
            case .mem:
                statTile(icon: "memorychip.fill", title: "USED", value: formatBytes(monitor.memUsed), color: theme.mem)
                statTile(icon: "circle.dashed", title: "FREE", value: formatBytes(max(monitor.memTotal - monitor.memUsed, 0)), color: theme.muted)
                statTile(icon: "sum", title: "TOTAL", value: formatBytes(monitor.memTotal), color: theme.muted)
            case .disk:
                statTile(icon: "internaldrive.fill", title: "USED", value: formatBytes(monitor.diskUsed), color: theme.disk)
                statTile(icon: "circle.dashed", title: "AVAILABLE", value: formatBytes(monitor.diskFree), color: theme.muted)
                statTile(icon: "sum", title: "TOTAL", value: formatBytes(monitor.diskTotal), color: theme.muted)
            }
        }
    }

    private func ringTile(_ kind: RingKind, value: Double, color: Color, title: String, detail: String) -> some View {
        let dimmed = hoveredRing != nil && hoveredRing != kind
        return ZStack {
            Ring(value: value, color: color, track: settings.theme.track)
                .frame(width: 84, height: 84)
            VStack(spacing: 1) {
                Text(detail).font(.system(size: 17, weight: .bold)).monospacedDigit()
                Text(title).font(.system(size: 9, weight: .semibold)).foregroundColor(settings.theme.muted)
            }
        }
        .scaleEffect(hoveredRing == kind ? 1.06 : 1)
        .opacity(dimmed ? 0.45 : 1)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onHover { over in
            withAnimation(.easeOut(duration: 0.18)) {
                if over { hoveredRing = kind } else if hoveredRing == kind { hoveredRing = nil }
            }
        }
    }
}

struct CleaningOverlay: View {
    @ObservedObject var cleaner: KeyboardCleaner
    @ObservedObject var settings: AppSettings
    @State private var holding = false

    var body: some View {
        let theme = settings.theme
        ZStack {
            Color.black.opacity(0.72)
            VStack(spacing: 18) {
                Image(systemName: "keyboard")
                    .font(.system(size: 72, weight: .light))
                Text("Keyboard locked")
                    .font(.system(size: 34, weight: .bold))
                Text("Wipe away. Keys, media keys and shortcuts are blocked.")
                    .font(.system(size: 16))
                    .foregroundColor(.white.opacity(0.75))
                Text("\(cleaner.remaining)s")
                    .font(.system(size: 56, weight: .heavy))
                    .monospacedDigit()
                Text("\(cleaner.blocked) key presses blocked")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.6))
                Text(holding ? "Keep holding…" : "Hold to unlock")
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 28)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(holding ? theme.hot : theme.accent))
                    .onLongPressGesture(minimumDuration: 1.2, pressing: { holding = $0 }) {
                        cleaner.stop()
                    }
            }
            .foregroundColor(.white)
        }
        .ignoresSafeArea()
    }
}
