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
