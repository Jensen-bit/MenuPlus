import AppKit
import SwiftUI

struct WindowsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var layouts: LayoutStore
    @State private var layoutName = ""
    @State private var message: String?
    @ObservedObject private var access = AccessStatus.shared

    private let groups: [(String, [SnapAction])] = [
        ("Halves", [.left, .right, .top, .bottom]),
        ("Quarters", [.topLeft, .topRight, .bottomLeft, .bottomRight]),
        ("Thirds", [.leftThird, .centerThird, .rightThird, .leftTwoThirds, .rightTwoThirds]),
        ("More", [.maximize, .almostMaximize, .center, .nextDisplay, .restore]),
    ]

    var body: some View {
        let theme = settings.theme
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)
        VStack(alignment: .leading, spacing: 12) {
            if !access.trusted {
                AccessibilityBanner(theme: theme, reason: "macOS only lets apps move other apps' windows with Accessibility access.")
            }
            HStack {
                Text("Moves").foregroundColor(theme.muted)
                Text(FrontApp.shared.lastOther?.localizedName ?? "the front app").fontWeight(.semibold)
                Spacer()
                Text("⌃⌥ + key").foregroundColor(theme.muted)
            }
            .font(.system(size: 12))

            Button {
                if !WindowManager.shared.perform(.maximize) { message = "Couldn't move a window. Check Accessibility access." }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 18, weight: .semibold))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Fill screen").font(.system(size: 14, weight: .semibold))
                        Text("Fills the screen without full-screen mode. Press again to restore. ⌃⌥↩")
                            .font(.system(size: 11)).opacity(0.85)
                    }
                    Spacer()
                }
                .foregroundColor(.white)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.accent))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            ForEach(groups, id: \.0) { group in
                VStack(alignment: .leading, spacing: 6) {
                    Text(group.0).font(.system(size: 11, weight: .semibold)).foregroundColor(theme.muted)
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(group.1) { action in
                            Button {
                                if !WindowManager.shared.perform(action) { message = "Couldn't move a window. Check Accessibility access." }
                            } label: {
                                VStack(spacing: 4) {
                                    SnapDiagram(action: action, theme: theme).frame(width: 44, height: 28)
                                    Text(action.shortcut?.label ?? "").font(.system(size: 10, weight: .bold)).foregroundColor(theme.muted)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.card))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(action.title)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Gap between windows").font(.system(size: 12))
                    Spacer()
                    Text("\(Int(settings.gap)) pt").font(.system(size: 12)).monospacedDigit().foregroundColor(theme.muted)
                }
                Slider(value: $settings.gap, in: 0...24, step: 2).tint(theme.accent)
            }
            .card(theme)

            VStack(alignment: .leading, spacing: 8) {
                Text("Saved layouts").font(.system(size: 13, weight: .semibold))
                Text("Saves where every open window is, so you can put them all back later.")
                    .font(.system(size: 11)).foregroundColor(theme.muted)
                HStack {
                    TextField("Layout name", text: $layoutName)
                        .textFieldStyle(.roundedBorder)
                    SubtleButton(title: "Save", systemImage: "square.and.arrow.down", theme: theme) {
                        message = layouts.saveCurrent(named: layoutName) ? "Saved." : "No windows could be read. Check Accessibility access."
                        layoutName = ""
                    }
                }
                ForEach(layouts.layouts) { layout in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(layout.name).font(.system(size: 12, weight: .medium))
                            Text("\(layout.windows.count) windows · \(layout.date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.system(size: 10)).foregroundColor(theme.muted)
                        }
                        Spacer()
                        SubtleButton(title: "Restore", theme: theme) { layouts.restore(layout) }
                        Button { layouts.delete(layout) } label: { Image(systemName: "trash").foregroundColor(theme.muted) }
                            .buttonStyle(.plain)
                    }
                }
            }
            .card(theme)

            if let message {
                Text(message).font(.system(size: 11)).foregroundColor(theme.muted)
            }
        }
    }
}

struct SnapDiagram: View {
    let action: SnapAction
    let theme: Theme

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 4).stroke(theme.muted, lineWidth: 1.2)
                if let unit = action.unit {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(theme.accent)
                        .frame(width: max(unit.width * geo.size.width - 4, 2), height: max(unit.height * geo.size.height - 4, 2))
                        .offset(x: unit.minX * geo.size.width + 2, y: unit.minY * geo.size.height + 2)
                } else {
                    Image(systemName: action == .nextDisplay ? "arrow.right.to.line" : "arrow.uturn.backward")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(theme.accent)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var brightness: BrightnessManager
    @State private var launchAtLogin = LoginItem.enabled
    @ObservedObject private var access = AccessStatus.shared

    var body: some View {
        let theme = settings.theme
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Appearance").font(.system(size: 13, weight: .semibold))
                PillPicker(options: Theme.allCases.map { ($0, $0.name) }, selection: $settings.theme, theme: theme)
                ToggleRow(title: "Glass", subtitle: "See-through and blurred, like macOS sidebars", isOn: $settings.glass, theme: theme)
                if settings.glass {
                    HStack(spacing: 8) {
                        Text("Clear").font(.system(size: 11)).foregroundColor(theme.muted)
                        Slider(value: $settings.glassTint, in: 0...0.8).tint(theme.accent)
                        Text("Solid").font(.system(size: 11)).foregroundColor(theme.muted)
                    }
                }
            }
            .card(theme)

            VStack(spacing: 0) {
                ToggleRow(title: "CPU % in menu bar", subtitle: "Shows live CPU next to the icon", isOn: $settings.showCPUInMenuBar, theme: theme)
                ToggleRow(title: "Show usage rings", subtitle: "CPU, memory and disk on Home", isOn: $settings.showRings, theme: theme)
                ToggleRow(title: "Show brightness", subtitle: "Display sliders on Home", isOn: $settings.showBrightness, theme: theme)
                ToggleRow(title: "Launch at login", subtitle: "Start Menu+ when you log in",
                          isOn: Binding(get: { launchAtLogin }, set: { LoginItem.set($0); launchAtLogin = LoginItem.enabled }), theme: theme)
            }
            .card(theme, padding: 14)

            VStack(spacing: 0) {
                ToggleRow(title: "Paste into the app", subtitle: "Picking an item pastes it, not just copies", isOn: $settings.pasteDirectly, theme: theme)
                ToggleRow(title: "Skip password managers", subtitle: "Never records from 1Password, Bitwarden, Passwords…", isOn: $settings.skipPasswordManagers, theme: theme)
                HStack {
                    Text("History size").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Picker("", selection: $settings.clipLimit) {
                        ForEach([50, 100, 200, 500, 1000], id: \.self) { Text("\($0) items").tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 120)
                }
                .padding(.vertical, 6)
            }
            .card(theme, padding: 14)

            VStack(spacing: 0) {
                ToggleRow(title: "Keep the display on", subtitle: "Prevent Sleep also stops the screen dimming", isOn: $settings.keepDisplayAwake, theme: theme)
                HStack {
                    Text("Keyboard cleaning time").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Picker("", selection: $settings.cleanSeconds) {
                        ForEach([30, 60, 120, 300], id: \.self) { Text($0 < 120 ? "\($0) s" : "\($0 / 60) min").tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 120)
                }
                .padding(.vertical, 6)
            }
            .card(theme, padding: 14)

            VStack(alignment: .leading, spacing: 8) {
                Text("Shortcuts").font(.system(size: 13, weight: .semibold))
                Group {
                    StatLine(label: "Clipboard anywhere", value: "⌘⇧V", theme: theme)
                    StatLine(label: "Halves", value: "⌃⌥ ← → ↑ ↓", theme: theme)
                    StatLine(label: "Quarters", value: "⌃⌥ U I J K", theme: theme)
                    StatLine(label: "Thirds / two thirds", value: "⌃⌥ D F G / E T", theme: theme)
                    StatLine(label: "Fill screen (toggle) / almost / center", value: "⌃⌥ ↩ / M / C", theme: theme)
                    StatLine(label: "Next display / restore", value: "⌃⌥ N / ⌫", theme: theme)
                }
            }
            .card(theme)

            VStack(alignment: .leading, spacing: 8) {
                Text("Permissions").font(.system(size: 13, weight: .semibold))
                StatLine(label: "Accessibility", value: access.trusted ? "Allowed" : "Not allowed", theme: theme)
                HStack {
                    SubtleButton(title: "Open Accessibility settings", theme: theme) { Access.prompt(); Access.openSettings() }
                    SubtleButton(title: "Reset dimming", theme: theme) { brightness.resetSoftwareDimming(); brightness.refresh() }
                }
            }
            .card(theme)

            Text("Menu+ 1.0 · Data stays on this Mac in ~/Library/Application Support/Menu+")
                .font(.system(size: 10)).foregroundColor(theme.muted)
        }
    }
}
