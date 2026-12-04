import AppKit
import Combine
import SwiftUI

@main
struct MenuPlusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var settings = AppSettings.shared
    @StateObject private var monitor = SystemMonitor.shared

    var body: some Scene {
        MenuBarExtra {
            MainView()
                .environmentObject(settings)
                .environmentObject(monitor)
                .environmentObject(ClipboardStore.shared)
                .environmentObject(AwakeManager.shared)
                .environmentObject(KeyboardCleaner.shared)
                .environmentObject(LayoutStore.shared)
                .environmentObject(ProcessMonitor.shared)
                .environmentObject(OpenAppsStore.shared)
        } label: {
            MenuBarLabel(settings: settings, monitor: monitor, awake: AwakeManager.shared)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuBarLabel: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var awake: AwakeManager

    var body: some View {
        let icon = awake.active ? "cup.and.saucer.fill" : "square.grid.2x2.fill"
        if settings.showCPUInMenuBar {
            let cpu = min(max(Int((monitor.cpu * 100).rounded()), 0), 100)
            // Just the number, in the menu bar's own font, like the clock and battery percentage.
            // The cup only appears while Prevent Sleep is on.
            if awake.active {
                Text("\(Image(systemName: "cup.and.saucer.fill")) \(cpu)%").monospacedDigit()
            } else {
                Text("\(cpu)%").monospacedDigit()
            }
        } else {
            Image(systemName: icon)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        _ = FrontApp.shared
        _ = ClipboardStore.shared
        _ = AccessStatus.shared

        let settings = AppSettings.shared
        HotKeyCenter.configure()
        Publishers.Merge(settings.$windowManager.dropFirst(), settings.$clipboardEnabled.dropFirst())
            .receive(on: DispatchQueue.main)
            .sink { _ in DispatchQueue.main.async { HotKeyCenter.configure() } }
            .store(in: &cancellables)

        if !Access.trusted {
            // Asks once at first launch; the app works without it, minus snapping, pasting and key blocking.
            Access.prompt()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        AwakeManager.shared.stop()
        KeyboardCleaner.shared.stop()
    }
}
