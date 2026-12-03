import AppKit
import ApplicationServices
import Carbon.HIToolbox

enum SnapAction: String, CaseIterable, Identifiable {
    case left, right, top, bottom
    case topLeft, topRight, bottomLeft, bottomRight
    case leftThird, centerThird, rightThird, leftTwoThirds, rightTwoThirds
    case maximize, almostMaximize, center, nextDisplay, restore

    var id: String { rawValue }

    var title: String {
        switch self {
        case .left: return "Left half"
        case .right: return "Right half"
        case .top: return "Top half"
        case .bottom: return "Bottom half"
        case .topLeft: return "Top left"
        case .topRight: return "Top right"
        case .bottomLeft: return "Bottom left"
        case .bottomRight: return "Bottom right"
        case .leftThird: return "Left third"
        case .centerThird: return "Center third"
        case .rightThird: return "Right third"
        case .leftTwoThirds: return "Left two thirds"
        case .rightTwoThirds: return "Right two thirds"
        case .maximize: return "Fill screen"
        case .almostMaximize: return "Almost maximize"
        case .center: return "Center"
        case .nextDisplay: return "Next display"
        case .restore: return "Restore"
        }
    }

    /// Position in unit coordinates (0…1, origin top left).
    var unit: CGRect? {
        let third = 1.0 / 3.0
        switch self {
        case .left: return CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .right: return CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .top: return CGRect(x: 0, y: 0, width: 1, height: 0.5)
        case .bottom: return CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        case .topLeft: return CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRight: return CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft: return CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRight: return CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        case .leftThird: return CGRect(x: 0, y: 0, width: third, height: 1)
        case .centerThird: return CGRect(x: third, y: 0, width: third, height: 1)
        case .rightThird: return CGRect(x: 2 * third, y: 0, width: third, height: 1)
        case .leftTwoThirds: return CGRect(x: 0, y: 0, width: 2 * third, height: 1)
        case .rightTwoThirds: return CGRect(x: third, y: 0, width: 2 * third, height: 1)
        case .maximize: return CGRect(x: 0, y: 0, width: 1, height: 1)
        case .almostMaximize: return CGRect(x: 0.05, y: 0.05, width: 0.9, height: 0.9)
        case .center: return CGRect(x: 0.2, y: 0.15, width: 0.6, height: 0.7)
        case .nextDisplay, .restore: return nil
        }
    }

    /// Key code for the ⌃⌥ shortcut, and how to show it.
    var shortcut: (code: Int, label: String)? {
        switch self {
        case .left: return (kVK_LeftArrow, "←")
        case .right: return (kVK_RightArrow, "→")
        case .top: return (kVK_UpArrow, "↑")
        case .bottom: return (kVK_DownArrow, "↓")
        case .topLeft: return (kVK_ANSI_U, "U")
        case .topRight: return (kVK_ANSI_I, "I")
        case .bottomLeft: return (kVK_ANSI_J, "J")
        case .bottomRight: return (kVK_ANSI_K, "K")
        case .leftThird: return (kVK_ANSI_D, "D")
        case .centerThird: return (kVK_ANSI_F, "F")
        case .rightThird: return (kVK_ANSI_G, "G")
        case .leftTwoThirds: return (kVK_ANSI_E, "E")
        case .rightTwoThirds: return (kVK_ANSI_T, "T")
        case .maximize: return (kVK_Return, "↩")
        case .almostMaximize: return (kVK_ANSI_M, "M")
        case .center: return (kVK_ANSI_C, "C")
        case .nextDisplay: return (kVK_ANSI_N, "N")
        case .restore: return (kVK_Delete, "⌫")
        }
    }
}

final class WindowManager {
    static let shared = WindowManager()
    private var previousFrames: [pid_t: CGRect] = [:]

    @discardableResult
    func perform(_ action: SnapAction) -> Bool {
        guard Access.trusted else { Access.prompt(); return false }
        guard let app = FrontApp.shared.target else { return false }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        guard let window = focusedWindow(of: axApp), let frame = frame(of: window) else { return false }

        let screens = NSScreen.screens
        guard let primary = screens.first else { return false }
        func flipped(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        }
        let centerPoint = CGPoint(x: frame.midX, y: frame.midY)
        let index = screens.firstIndex { flipped($0.frame).contains(centerPoint) } ?? 0
        let visible = flipped(screens[index].visibleFrame)
        let gap = CGFloat(AppSettings.shared.gap)

        var target: CGRect
        switch action {
        case .restore:
            guard let saved = previousFrames[app.processIdentifier] else { return false }
            target = saved
        case .center:
            let width = min(frame.width, visible.width), height = min(frame.height, visible.height)
            target = CGRect(x: visible.midX - width / 2, y: visible.midY - height / 2, width: width, height: height)
        case .nextDisplay:
            guard screens.count > 1 else { return false }
            let next = flipped(screens[(index + 1) % screens.count].visibleFrame)
            let rx = (frame.minX - visible.minX) / visible.width
            let ry = (frame.minY - visible.minY) / visible.height
            let rw = min(frame.width / visible.width, 1)
            let rh = min(frame.height / visible.height, 1)
            target = CGRect(x: next.minX + rx * next.width, y: next.minY + ry * next.height,
                            width: rw * next.width, height: rh * next.height)
        default:
            guard let unit = action.unit else { return false }
            let half = gap / 2
            let area = visible.insetBy(dx: half, dy: half)
            target = CGRect(x: area.minX + unit.minX * area.width, y: area.minY + unit.minY * area.height,
                            width: unit.width * area.width, height: unit.height * area.height).insetBy(dx: half, dy: half)
        }
        // Fill screen works as a toggle: if the window already fills the screen, put it back.
        if action == .maximize, let saved = previousFrames[app.processIdentifier], Self.close(frame, target.integral) {
            setFrame(window, saved)
            previousFrames[app.processIdentifier] = nil
            return true
        }
        if action != .restore { previousFrames[app.processIdentifier] = frame }
        setFrame(window, target.integral)
        return true
    }

    private static func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 12 && abs(a.minY - b.minY) < 12 && abs(a.width - b.width) < 24 && abs(a.height - b.height) < 24
    }

    func focusedWindow(of app: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success,
           let value, CFGetTypeID(value) == AXUIElementGetTypeID() {
            return (value as! AXUIElement)
        }
        return windows(of: app).first
    }

    func windows(of app: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list
    }

    func frame(of window: AXUIElement) -> CGRect? {
        var positionRef: CFTypeRef?, sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let positionRef, let sizeRef,
              CFGetTypeID(positionRef) == AXValueGetTypeID(), CFGetTypeID(sizeRef) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(positionRef as! AXValue, .cgPoint, &point)
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
        return CGRect(origin: point, size: size)
    }

    func title(of window: AXUIElement) -> String {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &value) == .success else { return "" }
        return value as? String ?? ""
    }

    func setFrame(_ window: AXUIElement, _ rect: CGRect) {
        var point = rect.origin
        var size = rect.size
        if let position = AXValueCreate(.cgPoint, &point) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
        }
        if let sizeValue = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        }
        // Some apps clamp position until the size is applied, so set it again.
        if let position = AXValueCreate(.cgPoint, &point) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
        }
    }
}

// MARK: - Saved layouts

struct SavedWindow: Codable {
    let bundle: String
    let title: String
    let index: Int
    let x: Double, y: Double, width: Double, height: Double
}

struct WindowLayout: Codable, Identifiable {
    var id = UUID()
    var name: String
    var date = Date()
    var windows: [SavedWindow]
}

final class LayoutStore: ObservableObject {
    static let shared = LayoutStore()
    @Published var layouts: [WindowLayout] = []
    private let file = Paths.support.appendingPathComponent("layouts.json")

    private init() {
        if let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([WindowLayout].self, from: data) {
            layouts = saved
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(layouts) { try? data.write(to: file, options: .atomic) }
    }

    func saveCurrent(named name: String) -> Bool {
        guard Access.trusted else { Access.prompt(); return false }
        let wm = WindowManager.shared
        var saved: [SavedWindow] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let bundle = app.bundleIdentifier, app.processIdentifier != getpid() else { continue }
            let axApp = AXUIElementCreateApplication(app.processIdentifier)
            for (index, window) in wm.windows(of: axApp).enumerated() {
                guard let frame = wm.frame(of: window), frame.width > 50, frame.height > 50 else { continue }
                saved.append(SavedWindow(bundle: bundle, title: wm.title(of: window), index: index,
                                         x: frame.minX, y: frame.minY, width: frame.width, height: frame.height))
            }
        }
        guard !saved.isEmpty else { return false }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        layouts.insert(WindowLayout(name: trimmed.isEmpty ? "Layout \(layouts.count + 1)" : trimmed, windows: saved), at: 0)
        persist()
        return true
    }

    func restore(_ layout: WindowLayout) {
        guard Access.trusted else { Access.prompt(); return }
        let wm = WindowManager.shared
        let byBundle = Dictionary(grouping: layout.windows, by: \.bundle)
        for app in NSWorkspace.shared.runningApplications {
            guard let bundle = app.bundleIdentifier, let entries = byBundle[bundle] else { continue }
            let live = wm.windows(of: AXUIElementCreateApplication(app.processIdentifier))
            var used = Set<Int>()
            for entry in entries {
                var match = live.indices.first { !used.contains($0) && !entry.title.isEmpty && wm.title(of: live[$0]) == entry.title }
                if match == nil, entry.index < live.count, !used.contains(entry.index) { match = entry.index }
                guard let found = match else { continue }
                used.insert(found)
                wm.setFrame(live[found], CGRect(x: entry.x, y: entry.y, width: entry.width, height: entry.height))
            }
        }
    }

    func delete(_ layout: WindowLayout) {
        layouts.removeAll { $0.id == layout.id }
        persist()
    }
}

// MARK: - Global hot keys (Carbon)

final class HotKeyCenter {
    static let shared = HotKeyCenter()
    private var refs: [UInt32: EventHotKeyRef] = [:]
    fileprivate var handlers: [UInt32: () -> Void] = [:]

    private init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKey = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
            let id = hotKey.id
            DispatchQueue.main.async { HotKeyCenter.shared.handlers[id]?() }
            return OSStatus(noErr)
        }, 1, &spec, nil, nil)
    }

    func register(id: UInt32, keyCode: Int, modifiers: Int, handler: @escaping () -> Void) {
        unregister(id: id)
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4F4D_504C), id: id)
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if status == OSStatus(noErr), let ref {
            refs[id] = ref
            handlers[id] = handler
        }
    }

    func unregister(id: UInt32) {
        if let ref = refs[id] { UnregisterEventHotKey(ref) }
        refs[id] = nil
        handlers[id] = nil
    }

    func unregisterAll() {
        for id in Array(refs.keys) { unregister(id: id) }
    }

    /// Registers every shortcut the current settings call for.
    static func configure() {
        let center = HotKeyCenter.shared
        center.unregisterAll()
        let settings = AppSettings.shared
        if settings.windowManager {
            for (offset, action) in SnapAction.allCases.enumerated() {
                guard let shortcut = action.shortcut else { continue }
                center.register(id: UInt32(offset + 1), keyCode: shortcut.code, modifiers: controlKey | optionKey) {
                    WindowManager.shared.perform(action)
                }
            }
        }
        if settings.clipboardEnabled {
            center.register(id: 100, keyCode: kVK_ANSI_V, modifiers: cmdKey | shiftKey) {
                ClipboardPanel.shared.toggle()
            }
        }
    }
}
