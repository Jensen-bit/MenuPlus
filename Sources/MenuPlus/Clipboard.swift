import AppKit
import Carbon.HIToolbox
import SwiftUI

struct ClipItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String?
    var imageFile: String?
    var date = Date()
    var pinned = false
    var source: String?

    var isImage: Bool { imageFile != nil }
}

final class ClipboardStore: ObservableObject {
    static let shared = ClipboardStore()

    @Published var items: [ClipItem] = []
    @Published var paused = false

    static let passwordApps: Set<String> = [
        "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
        "com.apple.Passwords", "com.apple.keychainaccess", "com.lastpass.LastPass",
        "org.keepassxc.keepassxc", "com.dashlane.dashlanephonefinal", "com.nordpass.macos.NordPass",
    ]

    private let file = Paths.support.appendingPathComponent("clipboard.json")
    let imageFolder: URL = {
        let url = Paths.support.appendingPathComponent("Clipboard Images", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    private var lastChange = NSPasteboard.general.changeCount
    private var timer: Timer?
    private var saveWork: DispatchWorkItem?
    private var imageCache: [String: NSImage] = [:]

    private init() {
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([ClipItem].self, from: data) {
            items = saved
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.poll() }
    }

    private func poll() {
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != lastChange else { return }
        lastChange = pasteboard.changeCount
        let settings = AppSettings.shared
        guard settings.clipboardEnabled, !paused else { return }

        let types = pasteboard.types ?? []
        let private_ = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"]
        if types.contains(where: { private_.contains($0.rawValue) }) { return }

        let front = NSWorkspace.shared.frontmostApplication
        if settings.skipPasswordManagers, let bundle = front?.bundleIdentifier, Self.passwordApps.contains(bundle) { return }
        let source = front?.localizedName

        if let string = pasteboard.string(forType: .string),
           !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            add(text: String(string.prefix(200_000)), source: source)
        } else if types.contains(.png) || types.contains(.tiff),
                  let image = NSImage(pasteboard: pasteboard),
                  let tiff = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let png = bitmap.representation(using: .png, properties: [:]),
                  png.count < 20_000_000 {
            let name = UUID().uuidString + ".png"
            do {
                try png.write(to: imageFolder.appendingPathComponent(name))
                items.insert(ClipItem(imageFile: name, source: source), at: 0)
                trim()
                save()
            } catch {}
        }
    }

    private func add(text: String, source: String?) {
        if let index = items.firstIndex(where: { $0.text == text }) {
            var item = items.remove(at: index)
            item.date = Date()
            items.insert(item, at: 0)
        } else {
            items.insert(ClipItem(text: text, source: source), at: 0)
        }
        trim()
        save()
    }

    private func trim() {
        let limit = AppSettings.shared.clipLimit
        var unpinnedSeen = 0
        var kept: [ClipItem] = []
        for item in items {
            if item.pinned { kept.append(item); continue }
            unpinnedSeen += 1
            if unpinnedSeen <= limit { kept.append(item) } else { removeImage(item) }
        }
        items = kept
    }

    private func removeImage(_ item: ClipItem) {
        guard let name = item.imageFile else { return }
        try? FileManager.default.removeItem(at: imageFolder.appendingPathComponent(name))
        imageCache[name] = nil
    }

    private func save() {
        saveWork?.cancel()
        let snapshot = items
        let target = file
        let work = DispatchWorkItem {
            if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: target, options: .atomic) }
        }
        saveWork = work
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func image(for item: ClipItem) -> NSImage? {
        guard let name = item.imageFile else { return nil }
        if let cached = imageCache[name] { return cached }
        let image = NSImage(contentsOf: imageFolder.appendingPathComponent(name))
        imageCache[name] = image
        return image
    }

    func togglePin(_ item: ClipItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].pinned.toggle()
        save()
    }

    func delete(_ item: ClipItem) {
        items.removeAll { $0.id == item.id }
        removeImage(item)
        save()
    }

    func clearUnpinned() {
        for item in items where !item.pinned { removeImage(item) }
        items.removeAll { !$0.pinned }
        save()
    }

    func filtered(_ query: String, pinnedOnly: Bool) -> [ClipItem] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return items.filter { item in
            if pinnedOnly && !item.pinned { return false }
            if q.isEmpty { return true }
            if let text = item.text { return text.lowercased().contains(q) }
            return "image".contains(q) || (item.source?.lowercased().contains(q) ?? false)
        }
    }

    func copy(_ item: ClipItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if let text = item.text {
            pasteboard.setString(text, forType: .string)
        } else if let image = image(for: item) {
            pasteboard.writeObjects([image])
        }
        lastChange = pasteboard.changeCount
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            var moved = items.remove(at: index)
            moved.date = Date()
            items.insert(moved, at: 0)
            save()
        }
    }

    /// Copies the item, switches back to the app that was in front and presses ⌘V there.
    func paste(_ item: ClipItem, into app: NSRunningApplication?) {
        copy(item)
        guard AppSettings.shared.pasteDirectly else { return }
        guard Access.trusted else { Access.prompt(); return }
        app?.activate(options: [])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            let source = CGEventSource(stateID: .combinedSessionState)
            let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
            let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
            down?.flags = .maskCommand
            up?.flags = .maskCommand
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        }
    }
}

// MARK: - Floating clipboard panel (⌘⇧V)

final class ClipPanelState: ObservableObject {
    @Published var query = ""
    @Published var selection = 0
    @Published var pinnedOnly = false
    @Published var focusToken = UUID()
}

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class ClipboardPanel: NSObject, NSWindowDelegate {
    static let shared = ClipboardPanel()
    private var panel: KeyPanel?
    private var target: NSRunningApplication?
    private var monitor: Any?
    let state = ClipPanelState()

    func toggle() {
        if let panel, panel.isVisible { close() } else { show() }
    }

    private func visibleItems() -> [ClipItem] {
        ClipboardStore.shared.filtered(state.query, pinnedOnly: state.pinnedOnly)
    }

    func show() {
        target = FrontApp.shared.target
        let panel = self.panel ?? makePanel()
        self.panel = panel
        state.query = ""
        state.selection = 0
        state.focusToken = UUID()

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        let size = panel.frame.size
        var origin = CGPoint(x: mouse.x - size.width / 2, y: mouse.y - size.height - 12)
        if let area = screen?.visibleFrame {
            origin.x = min(max(origin.x, area.minX + 8), area.maxX - size.width - 8)
            origin.y = min(max(origin.y, area.minY + 8), area.maxY - size.height - 8)
        }
        panel.setFrameOrigin(origin)
        panel.makeKeyAndOrderFront(nil)

        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, panel.isKeyWindow else { return event }
            return self.handle(event) ? nil : event
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        let items = visibleItems()
        switch Int(event.keyCode) {
        case kVK_Escape:
            close(); return true
        case kVK_DownArrow:
            state.selection = min(state.selection + 1, max(items.count - 1, 0)); return true
        case kVK_UpArrow:
            state.selection = max(state.selection - 1, 0); return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if items.indices.contains(state.selection) { pick(items[state.selection]) }
            return true
        default:
            if event.modifierFlags.contains(.command),
               let characters = event.charactersIgnoringModifiers, let number = Int(characters), (1...9).contains(number) {
                if items.indices.contains(number - 1) { pick(items[number - 1]) }
                return true
            }
            return false
        }
    }

    func pick(_ item: ClipItem) {
        let app = target
        close()
        ClipboardStore.shared.paste(item, into: app)
    }

    func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        panel?.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    private func makePanel() -> KeyPanel {
        let panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 480),
                             styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
                             backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.delegate = self
        let root = ClipboardPanelView(state: state, onPick: { [weak self] item in self?.pick(item) })
            .environmentObject(ClipboardStore.shared)
            .environmentObject(AppSettings.shared)
        panel.contentView = NSHostingView(rootView: root)
        return panel
    }
}
