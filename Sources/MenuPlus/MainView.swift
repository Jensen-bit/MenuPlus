import AppKit
import SwiftUI

enum MainTab: String, CaseIterable {
    case home, apps, monitor, clipboard, windows, settings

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

            HStack {
                Button("Preferences") { select(.settings) }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.plain)
            .font(.system(size: 14, weight: .medium))
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .background(Capsule().fill(theme.card))
            .overlay(Capsule().stroke(theme.stroke, lineWidth: 1))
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

struct HomeView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var monitor: SystemMonitor
    @EnvironmentObject var awake: AwakeManager
    @EnvironmentObject var cleaner: KeyboardCleaner
    @EnvironmentObject var brightness: BrightnessManager
    @EnvironmentObject var clipboard: ClipboardStore
    @ObservedObject private var access = AccessStatus.shared

    private let durations: [(Int, String)] = [(15, "15m"), (30, "30m"), (60, "1h"), (120, "2h"), (240, "4h"), (0, "∞")]

    var body: some View {
        let theme = settings.theme
        VStack(spacing: 12) {
            if settings.showRings {
                VStack(spacing: 10) {
                    HStack(spacing: 0) {
                        ringTile(value: monitor.cpu, color: theme.cpu, title: "CPU", detail: percent(monitor.cpu))
                        ringTile(value: monitor.memFraction, color: theme.mem, title: "MEM", detail: percent(monitor.memFraction))
                        ringTile(value: monitor.diskFraction, color: theme.disk, title: "DISK", detail: percent(monitor.diskFraction))
                    }
                    HStack(spacing: 12) {
                        if let battery = monitor.battery {
                            Label("\(battery)%" + (monitor.charging ? " ⚡︎" : ""), systemImage: batteryIcon(battery))
                        }
                        Label(formatRate(monitor.netIn), systemImage: "arrow.down")
                        Label(formatRate(monitor.netOut), systemImage: "arrow.up")
                        if let gpu = monitor.gpu { Label(percent(gpu), systemImage: "cube") }
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(theme.muted)
                    .lineLimit(1)
                }
                .card(theme)
            }

            if !access.trusted && (settings.windowManager || settings.pasteDirectly) {
                AccessibilityBanner(theme: theme, reason: "Window snapping, paste-into-app and keyboard cleaning use it. Turn on Menu+ in the list, then come back.")
            }

            VStack(spacing: 0) {
                ToggleRow(title: "Window Manager", subtitle: settings.windowManager ? "⌃⌥ + arrows, U I J K, D F G, ↩" : "Shortcuts off",
                          isOn: $settings.windowManager, theme: theme)
                Divider().opacity(0.3)
                ToggleRow(title: "Clipboard History", subtitle: settings.clipboardEnabled ? "\(clipboard.items.count) items · ⌘⇧V opens it anywhere" : "Not recording",
                          isOn: $settings.clipboardEnabled, theme: theme)
                Divider().opacity(0.3)
                ToggleRow(title: "Keyboard Cleaning", subtitle: "Locks every key for \(settings.cleanSeconds)s so you can wipe it",
                          isOn: Binding(get: { cleaner.active }, set: { $0 ? cleaner.start(seconds: settings.cleanSeconds) : cleaner.stop() }),
                          theme: theme)
                Divider().opacity(0.3)
                ToggleRow(title: "Prevent Sleep", subtitle: awake.status,
                          isOn: Binding(get: { awake.active }, set: { $0 ? awake.start(minutes: settings.awakeMinutes) : awake.stop() }),
                          theme: theme)
                HStack(spacing: 4) {
                    ForEach(durations, id: \.0) { option in
                        let minutes = option.0
                        let label = option.1
                        let selected = settings.awakeMinutes == minutes
                        Button {
                            settings.awakeMinutes = minutes
                            awake.start(minutes: minutes)
                        } label: {
                            Text(label)
                                .font(.system(size: 11, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(selected ? theme.accent.opacity(awake.active ? 1 : 0.45) : theme.cardStrong))
                                .foregroundColor(selected ? .white : theme.text)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.bottom, 4)
            }
            .card(theme, padding: 14)

            if settings.showBrightness {
                BrightnessCard(theme: theme)
            }
        }
    }

    private func batteryIcon(_ level: Int) -> String {
        if monitor.charging { return "battery.100.bolt" }
        switch level {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }

    private func ringTile(value: Double, color: Color, title: String, detail: String) -> some View {
        ZStack {
            Ring(value: value, color: color, track: settings.theme.track)
                .frame(width: 84, height: 84)
            VStack(spacing: 1) {
                Text(detail).font(.system(size: 17, weight: .bold)).monospacedDigit()
                Text(title).font(.system(size: 9, weight: .semibold)).foregroundColor(settings.theme.muted)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct BrightnessCard: View {
    @EnvironmentObject var brightness: BrightnessManager
    let theme: Theme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Display Brightness")
                .font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: .infinity)
            if brightness.displays.isEmpty {
                Text("No adjustable displays found.").font(.system(size: 12)).foregroundColor(theme.muted)
            }
            ForEach(brightness.displays) { display in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(display.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        Spacer()
                        Text(methodLabel(display.method)).font(.system(size: 10)).foregroundColor(theme.muted)
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "moon.fill").foregroundColor(theme.muted)
                        Slider(value: Binding(get: { display.value }, set: { brightness.set(display, to: $0) }), in: 0...1)
                            .tint(theme.accent)
                        Image(systemName: "sun.max.fill").foregroundColor(theme.muted)
                    }
                }
            }
            if brightness.displays.contains(where: { $0.method == .software }) && brightness.m1ddcPath == nil && brightness.isAppleSilicon {
                HStack(spacing: 8) {
                    Text("For real hardware brightness on external monitors, install m1ddc:")
                        .font(.system(size: 11)).foregroundColor(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    SubtleButton(title: "Copy command", theme: theme) { copyToClipboard("brew install m1ddc") }
                }
            }
        }
        .card(theme, padding: 14)
    }

    private func methodLabel(_ method: DisplayInfo.Method) -> String {
        switch method {
        case .builtIn: return "Built-in"
        case .ddc: return "Hardware (DDC)"
        case .software: return "Software dimming"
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
