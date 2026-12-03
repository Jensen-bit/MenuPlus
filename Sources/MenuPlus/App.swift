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
                .environmentObject(BrightnessManager.shared)
                .environmentObject(KeyboardCleaner.shared)
                .environmentObject(LayoutStore.shared)
                .environmentObject(DiskCleaner.shared)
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
            Text("\(Image(systemName: icon)) \(Int((monitor.cpu * 100).rounded()))%")
                .monospacedDigit()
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
        _ = BrightnessManager.shared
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
        CGDisplayRestoreColorSyncSettings()
    }
}
