import AppKit
import IOKit.pwr_mgt
import ServiceManagement
import SwiftUI

// MARK: - Prevent sleep

final class AwakeManager: ObservableObject {
    static let shared = AwakeManager()

    @Published private(set) var active = false
    @Published private(set) var until: Date?
    @Published private(set) var now = Date()

    private var assertion: IOPMAssertionID = 0
    private var timer: Timer?

    func start(minutes: Int) {
        stop()
        let type = AppSettings.shared.keepDisplayAwake ? "PreventUserIdleDisplaySleep" : "PreventUserIdleSystemSleep"
        let result = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "Menu+: Prevent Sleep" as CFString, &assertion)
        guard result == kIOReturnSuccess else { return }
        active = true
        until = minutes > 0 ? Date().addingTimeInterval(Double(minutes) * 60) : nil
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.now = Date()
            if let until = self.until, self.now >= until { self.stop() }
        }
    }

    func stop() {
        if active { IOPMAssertionRelease(assertion) }
        timer?.invalidate()
        timer = nil
        active = false
        until = nil
    }

    var status: String {
        guard active else { return "Off" }
        guard let until else { return "On until you turn it off" }
        let seconds = max(Int(until.timeIntervalSince(now)), 0)
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? "On · \(h)h \(m)m left" : "On · \(m)m \(s)s left"
    }
}

// MARK: - Display brightness

struct DisplayInfo: Identifiable {
    enum Method { case builtIn, ddc, software }

    let id: CGDirectDisplayID
    let name: String
    let method: Method
    var value: Double
    var ddcIndex: Int?
}

final class BrightnessManager: ObservableObject {
    static let shared = BrightnessManager()

    @Published var displays: [DisplayInfo] = []
    @Published private(set) var m1ddcPath: String?

    private typealias GetFn = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (UInt32, Float) -> Int32
    private var getBrightness: GetFn?
    private var setBrightness: SetFn?
    private var softwareLevels: [CGDirectDisplayID: Double] = [:]
    private var pending: [CGDirectDisplayID: DispatchWorkItem] = [:]

    var isAppleSilicon: Bool { (sysctlInt("hw.optional.arm64") ?? 0) == 1 }

    private init() {
        if let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW) {
            if let symbol = dlsym(handle, "DisplayServicesGetBrightness") { getBrightness = unsafeBitCast(symbol, to: GetFn.self) }
            if let symbol = dlsym(handle, "DisplayServicesSetBrightness") { setBrightness = unsafeBitCast(symbol, to: SetFn.self) }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        refresh()
    }

    func refresh() {
        m1ddcPath = ["/opt/homebrew/bin/m1ddc", "/usr/local/bin/m1ddc"].first { FileManager.default.isExecutableFile(atPath: $0) }
        let ddcPath = m1ddcPath
        DispatchQueue.global(qos: .utility).async {
            var ddcDisplays: [(index: Int, name: String, value: Double?)] = []
            if let path = ddcPath {
                for line in runCommand(path, ["display", "list"]).out.split(separator: "\n") {
                    let text = String(line)
                    guard text.hasPrefix("["), let close = text.firstIndex(of: "]"),
                          let index = Int(text[text.index(after: text.startIndex)..<close]) else { continue }
                    var name = String(text[text.index(after: close)...]).trimmingCharacters(in: .whitespaces)
                    if let paren = name.range(of: " (", options: .backwards) { name = String(name[..<paren.lowerBound]) }
                    let raw = runCommand(path, ["display", "\(index)", "get", "luminance"]).out
                    ddcDisplays.append((index, name, Double(raw.trimmingCharacters(in: .whitespacesAndNewlines)).map { $0 / 100 }))
                }
            }
            DispatchQueue.main.async { self.build(ddc: ddcDisplays) }
        }
    }

    private func build(ddc: [(index: Int, name: String, value: Double?)]) {
        var result: [DisplayInfo] = []
        let externals = NSScreen.screens.filter {
            guard let id = Self.displayID($0) else { return false }
            return CGDisplayIsBuiltin(id) == 0
        }
        for screen in NSScreen.screens {
            guard let id = Self.displayID(screen) else { continue }
            let name = screen.localizedName
            if CGDisplayIsBuiltin(id) != 0 {
                var level: Float = 0
                if let getBrightness, getBrightness(id, &level) == 0 {
                    result.append(DisplayInfo(id: id, name: name, method: .builtIn, value: Double(level)))
                }
                continue
            }
            let lower = name.lowercased()
            var match = ddc.first { lower.contains($0.name.lowercased()) || $0.name.lowercased().contains(lower) }
            if match == nil, externals.count == 1, ddc.count == 1 { match = ddc.first }
            if let match {
                result.append(DisplayInfo(id: id, name: name, method: .ddc, value: match.value ?? 0.5, ddcIndex: match.index))
            } else {
                result.append(DisplayInfo(id: id, name: name, method: .software, value: softwareLevels[id] ?? 1))
            }
        }
        displays = result
    }

    static func displayID(_ screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    func set(_ display: DisplayInfo, to value: Double) {
        guard let index = displays.firstIndex(where: { $0.id == display.id }) else { return }
        displays[index].value = value
        switch display.method {
        case .builtIn:
            _ = setBrightness?(display.id, Float(value))
        case .software:
            let level = Float(max(value, 0.15))
            softwareLevels[display.id] = Double(level)
            CGSetDisplayTransferByFormula(display.id, 0, level, 1, 0, level, 1, 0, level, 1)
        case .ddc:
            guard let path = m1ddcPath, let ddcIndex = display.ddcIndex else { return }
            pending[display.id]?.cancel()
            let work = DispatchWorkItem {
                runCommand(path, ["display", "\(ddcIndex)", "set", "luminance", "\(Int((value * 100).rounded()))"])
            }
            pending[display.id] = work
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.12, execute: work)
        }
    }

    func resetSoftwareDimming() {
        CGDisplayRestoreColorSyncSettings()
        softwareLevels.removeAll()
    }
}

// MARK: - Keyboard cleaning

private var cleanerTap: CFMachPort?
private var blockedKeyCount = 0

private func keyboardBlocker(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                             refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap = cleanerTap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    if type == .keyDown { blockedKeyCount += 1 }
    return nil
}

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

final class KeyboardCleaner: ObservableObject {
    static let shared = KeyboardCleaner()

    @Published private(set) var active = false
    @Published private(set) var remaining = 0
    @Published private(set) var blocked = 0

    private var source: CFRunLoopSource?
    private var windows: [NSWindow] = []
    private var timer: Timer?

    func start(seconds: Int) {
        guard !active else { return }
        guard Access.trusted else { Access.prompt(); return }
        // keyDown, keyUp, flagsChanged and system-defined events (media, brightness and volume keys).
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue) | (1 << 14)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: keyboardBlocker, userInfo: nil) else {
            Access.prompt()
            return
        }
        cleanerTap = tap
        blockedKeyCount = 0
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        active = true
        remaining = seconds
        blocked = 0
        showOverlays()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.blocked = blockedKeyCount
        }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] countdown in
            guard let self, self.active else { countdown.invalidate(); return }
            self.remaining -= 1
            if self.remaining <= 0 { countdown.invalidate(); self.stop() }
        }
    }

    func stop() {
        guard active else { return }
        if let tap = cleanerTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        cleanerTap = nil
        source = nil
        timer?.invalidate()
        timer = nil
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        active = false
    }

    private func showOverlays() {
        for screen in NSScreen.screens {
            let window = OverlayWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.level = .screenSaver
            window.isReleasedWhenClosed = false
            window.backgroundColor = .clear
            window.isOpaque = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.contentView = NSHostingView(rootView: CleaningOverlay(cleaner: self, settings: AppSettings.shared))
            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            windows.append(window)
        }
        NSApp.activate(ignoringOtherApps: true)
        windows.first?.makeKey()
    }
}

// MARK: - Launch at login

enum LoginItem {
    static var enabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Menu+: login item change failed: \(error)")
        }
    }
}
