import AppKit
import Combine
import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

enum Theme: String, CaseIterable, Identifiable {
    case black, white

    var id: String { rawValue }
    var name: String { rawValue.capitalized }
    var isDark: Bool { self == .black }

    var top: Color { isDark ? Color(hex: 0x1C1C1E) : Color(hex: 0xFFFFFF) }
    var bottom: Color { isDark ? Color(hex: 0x0B0B0C) : Color(hex: 0xECEDF1) }

    var card: Color { isDark ? Color.white.opacity(0.075) : Color.white.opacity(0.85) }
    var cardStrong: Color { isDark ? Color.white.opacity(0.13) : Color.black.opacity(0.06) }
    var stroke: Color { isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.07) }
    var text: Color { isDark ? Color(hex: 0xF3F6FF) : Color(hex: 0x111827) }
    var muted: Color { isDark ? Color.white.opacity(0.62) : Color(hex: 0x6B7280) }
    var track: Color { isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.08) }

    var accent: Color { isDark ? Color(hex: 0x0A84FF) : Color(hex: 0x007AFF) }

    var cpu: Color { Color(hex: 0x38BDF8) }
    var mem: Color { Color(hex: 0x4ADE80) }
    var disk: Color { Color(hex: 0xFB923C) }
    var net: Color { Color(hex: 0xA78BFA) }
    var hot: Color { Color(hex: 0xFF3B7F) }
    /// Colour for a core type name reported by macOS ("Efficiency", "Performance", "Super").
    func coreColor(_ tier: String) -> Color {
        let name = tier.lowercased()
        if name.hasPrefix("e") { return Color(hex: 0x2DD4BF) }
        if name.hasPrefix("s") { return Color(hex: 0xF472B6) }
        return Color(hex: 0x7C5CFF)
    }
    var temp: Color { Color(hex: 0xF97316) }
}

final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let defaults = UserDefaults.standard

    @Published var theme: Theme { didSet { defaults.set(theme.rawValue, forKey: "theme") } }
    @Published var showCPUInMenuBar: Bool { didSet { defaults.set(showCPUInMenuBar, forKey: "showCPUInMenuBar") } }
    @Published var windowManager: Bool { didSet { defaults.set(windowManager, forKey: "windowManager") } }
    @Published var clipboardEnabled: Bool { didSet { defaults.set(clipboardEnabled, forKey: "clipboardEnabled") } }
    @Published var pasteDirectly: Bool { didSet { defaults.set(pasteDirectly, forKey: "pasteDirectly") } }
    @Published var skipPasswordManagers: Bool { didSet { defaults.set(skipPasswordManagers, forKey: "skipPasswordManagers") } }
    @Published var clipLimit: Int { didSet { defaults.set(clipLimit, forKey: "clipLimit") } }
    @Published var cleanSeconds: Int { didSet { defaults.set(cleanSeconds, forKey: "cleanSeconds") } }
    @Published var gap: Double { didSet { defaults.set(gap, forKey: "gap") } }
    @Published var keepDisplayAwake: Bool { didSet { defaults.set(keepDisplayAwake, forKey: "keepDisplayAwake") } }
    @Published var awakeMinutes: Int { didSet { defaults.set(awakeMinutes, forKey: "awakeMinutes") } }
    @Published var showRings: Bool { didSet { defaults.set(showRings, forKey: "showRings") } }
    @Published var showBrightness: Bool { didSet { defaults.set(showBrightness, forKey: "showBrightness") } }
    @Published var glass: Bool { didSet { defaults.set(glass, forKey: "glass") } }
    /// How much colour sits over the blur when glass is on (0 = clearest, 0.8 = nearly solid).
    @Published var glassTint: Double { didSet { defaults.set(glassTint, forKey: "glassTint") } }

    private init() {
        func bool(_ key: String, _ fallback: Bool) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? fallback }
        func int(_ key: String, _ fallback: Int) -> Int { UserDefaults.standard.object(forKey: key) as? Int ?? fallback }
        theme = Theme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .black
        showCPUInMenuBar = bool("showCPUInMenuBar", true)
        windowManager = bool("windowManager", true)
        clipboardEnabled = bool("clipboardEnabled", true)
        pasteDirectly = bool("pasteDirectly", true)
        skipPasswordManagers = bool("skipPasswordManagers", true)
        clipLimit = int("clipLimit", 200)
        cleanSeconds = int("cleanSeconds", 60)
        gap = UserDefaults.standard.object(forKey: "gap") as? Double ?? 0
        keepDisplayAwake = bool("keepDisplayAwake", true)
        awakeMinutes = int("awakeMinutes", 0)
        showRings = bool("showRings", true)
        showBrightness = bool("showBrightness", true)
        glass = bool("glass", false)
        glassTint = UserDefaults.standard.object(forKey: "glassTint") as? Double ?? 0.3
    }
}

/// The see-through, blurred material macOS uses for sidebars and Control Center.
struct VisualEffectBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        view.material = material
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}

/// Window background: a solid gradient, or frosted glass when the Glass setting is on.
struct ThemeBackground: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        let theme = settings.theme
        if settings.glass {
            ZStack {
                VisualEffectBlur(material: theme.isDark ? .hudWindow : .popover)
                (theme.isDark ? Color.black : Color.white).opacity(settings.glassTint)
            }
        } else {
            LinearGradient(colors: [theme.top, theme.bottom], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}
