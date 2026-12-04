import AppKit
import ApplicationServices
import Foundation
import SwiftUI

enum Paths {
    static let support: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("Menu+", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
}

func formatBytes(_ bytes: Double) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(max(bytes, 0)), countStyle: .file)
}

func formatRate(_ bytesPerSecond: Double) -> String {
    formatBytes(bytesPerSecond) + "/s"
}

/// A short, steady-width rate like "4.2 MB/s" or "312 KB/s" (never "Zero KB/s").
func compactRate(_ bytesPerSecond: Double) -> String {
    var value = max(bytesPerSecond, 0) / 1000
    var unit = "KB"
    for next in ["MB", "GB"] where value >= 999.5 {
        value /= 1000
        unit = next
    }
    let number = value < 9.95 ? String(format: "%.1f", value) : String(format: "%.0f", value)
    return "\(number) \(unit)/s"
}

func percent(_ value: Double) -> String {
    "\(Int((value * 100).rounded()))%"
}

/// Runs a program and returns its standard output. Never call on the main thread for slow commands.
@discardableResult
func runCommand(_ path: String, _ args: [String]) -> (out: String, code: Int32) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = args
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return ("", -1) }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (String(decoding: data, as: UTF8.self), process.terminationStatus)
}

func sysctlInt(_ name: String) -> Int? {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0 else { return nil }
    if size == 4 {
        var value: Int32 = 0
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }
    var value: Int64 = 0
    size = 8
    guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
    return Int(value)
}

func sysctlString(_ name: String) -> String? {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
    var buffer = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
    return String(cString: buffer)
}

enum Access {
    static var trusted: Bool { AXIsProcessTrusted() }

    static func prompt() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openSettings() {
        AccessStatus.shared.check()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Watches whether Accessibility access is granted, so the UI updates the moment you
/// flip the switch in System Settings instead of showing a stale answer.
final class AccessStatus: ObservableObject {
    static let shared = AccessStatus()
    @Published private(set) var trusted = AXIsProcessTrusted()
    private var timer: Timer?

    private init() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.check() }
    }

    func check() {
        let now = AXIsProcessTrusted()
        guard now != trusted else { return }
        trusted = now
        if now { OpenAppsStore.shared.refresh() }
    }
}

/// Remembers the last app that was in front before ours, so window snapping and paste
/// act on that app when they are triggered from our own menu.
final class FrontApp {
    static let shared = FrontApp()
    private(set) var lastOther: NSRunningApplication?
    private let selfPID = ProcessInfo.processInfo.processIdentifier

    private init() {
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != selfPID {
            lastOther = front
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != self.selfPID else { return }
            self.lastOther = app
        }
    }

    var target: NSRunningApplication? {
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != selfPID {
            return front
        }
        return lastOther
    }
}

func copyToClipboard(_ text: String) {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(text, forType: .string)
}

/// Whether the Menu+ window is on screen. Everything expensive pauses while it isn't.
final class MenuVisibility: ObservableObject {
    static let shared = MenuVisibility()
    @Published var isOpen = false
}

/// Put in the background of the menu's content; reports when its window shows or hides.
struct WindowVisibilityReader: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { VisibilityTrackingView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

final class VisibilityTrackingView: NSView {
    private var observers: [NSObjectProtocol] = []

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        guard let window else { report(false); return }
        let names: [Notification.Name] = [
            NSWindow.didChangeOcclusionStateNotification,
            NSWindow.didBecomeKeyNotification,
            NSWindow.didResignKeyNotification,
            NSWindow.willCloseNotification,
        ]
        for name in names {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] note in
                if note.name == NSWindow.willCloseNotification { self?.report(false) } else { self?.update() }
            })
        }
        update()
    }

    private func update() {
        guard let window else { report(false); return }
        report(window.isVisible && window.occlusionState.contains(.visible))
    }

    private func report(_ visible: Bool) {
        if MenuVisibility.shared.isOpen != visible { MenuVisibility.shared.isOpen = visible }
    }

    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }
}
