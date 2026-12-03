import AppKit
import Combine
import SwiftUI

/// Keeps a live list of the apps you have open (the ones that show in the Dock and ⌘Tab).
final class OpenAppsStore: ObservableObject {
    static let shared = OpenAppsStore()

    struct OpenApp: Identifiable {
        let app: NSRunningApplication
        var windows: Int?
        var id: pid_t { app.processIdentifier }
        var name: String { app.localizedName ?? "App" }
    }

    @Published private(set) var apps: [OpenApp] = []

    private var pending: DispatchWorkItem?
    private var dirty = true
    private var visibility: Any?
    private let countQueue = DispatchQueue(label: "menuplus.windowcount", qos: .utility)

    private init() {
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
        ]
        for name in names {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.scheduleRefresh() }
        }
        visibility = MenuVisibility.shared.$isOpen.removeDuplicates().sink { [weak self] open in
            guard open, let self, self.dirty else { return }
            DispatchQueue.main.async { self.refresh() }
        }
    }

    /// Apps change all the time; only rebuild the list when someone can see it.
    private func scheduleRefresh() {
        dirty = true
        guard MenuVisibility.shared.isOpen else { return }
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func refresh() {
        dirty = false
        let me = ProcessInfo.processInfo.processIdentifier
        let previous = Dictionary(apps.map { ($0.id, $0.windows) }, uniquingKeysWith: { first, _ in first })
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != me && !$0.isTerminated }
        apps = running.map { OpenApp(app: $0, windows: previous[$0.processIdentifier] ?? nil) }

        guard Access.trusted else { return }
        let pids = running.map(\.processIdentifier)
        countQueue.async { [weak self] in
            var counts: [pid_t: Int] = [:]
            for pid in pids {
                let element = AXUIElementCreateApplication(pid)
                // Don't let one frozen app hold things up.
                AXUIElementSetMessagingTimeout(element, 0.25)
                counts[pid] = WindowManager.shared.windows(of: element).count
            }
            DispatchQueue.main.async {
                guard let self else { return }
                for index in self.apps.indices {
                    if let count = counts[self.apps[index].id] { self.apps[index].windows = count }
                }
            }
        }
    }

    /// The app you were using before opening the menu; never quit or hidden by the bulk buttons.
    private var keep: Set<pid_t> {
        var set = Set<pid_t>()
        if let current = FrontApp.shared.lastOther { set.insert(current.processIdentifier) }
        if let finder = apps.first(where: { $0.app.bundleIdentifier == "com.apple.finder" }) { set.insert(finder.id) }
        return set
    }

    var othersCount: Int { apps.filter { !keep.contains($0.id) }.count }

    func switchTo(_ item: OpenApp) {
        if item.app.isHidden { item.app.unhide() }
        item.app.activate(options: [.activateAllWindows])
    }

    func toggleHidden(_ item: OpenApp) {
        if item.app.isHidden { item.app.unhide() } else { item.app.hide() }
        scheduleRefresh()
    }

    func quit(_ item: OpenApp, force: Bool = false) {
        if force { item.app.forceTerminate() } else { item.app.terminate() }
    }

    func hideOthers() {
        for item in apps where !keep.contains(item.id) { item.app.hide() }
        scheduleRefresh()
    }

    func quitOthers() {
        for item in apps where !keep.contains(item.id) { item.app.terminate() }
    }
}

struct AppsView: View {
    enum Sort: Hashable { case name, cpu, memory }

    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: OpenAppsStore
    @EnvironmentObject var processes: ProcessMonitor
    @State private var sort: Sort = .name
    @State private var query = ""
    @State private var confirmQuitAll = false
    @ObservedObject private var access = AccessStatus.shared

    var body: some View {
        let theme = settings.theme
        let usage = Dictionary(processes.groups.compactMap { group in group.appPath.map { ($0, group) } },
                               uniquingKeysWith: { first, _ in first })
        let list = store.apps
            .filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
            .sorted { a, b in
                switch sort {
                case .name: return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
                case .cpu: return cpu(a, usage) > cpu(b, usage)
                case .memory: return memory(a, usage) > memory(b, usage)
                }
            }

        VStack(spacing: 10) {
            HStack {
                Text("\(store.apps.count) apps open").font(.system(size: 15, weight: .semibold))
                Spacer()
                SubtleButton(title: "Hide others", systemImage: "eye.slash", theme: theme) { store.hideOthers() }
                SubtleButton(title: confirmQuitAll ? "Quit \(store.othersCount)?" : "Quit others",
                             systemImage: "xmark.circle", theme: theme) {
                    if confirmQuitAll { store.quitOthers(); confirmQuitAll = false } else { confirmQuitAll = true }
                }
            }
            if confirmQuitAll {
                Text("Quits every app except the one you were using and Finder. Apps with unsaved work will ask first. Press again to confirm.")
                    .font(.system(size: 10)).foregroundColor(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            SearchField(placeholder: "Search open apps", text: $query, theme: theme)
            PillPicker(options: [(.name, "Name"), (.cpu, "CPU"), (.memory, "Memory")], selection: $sort, theme: theme)

            VStack(spacing: 2) {
                if list.isEmpty {
                    Text(query.isEmpty ? "No apps open." : "No open app matches.")
                        .font(.system(size: 12)).foregroundColor(theme.muted).padding(14)
                }
                ForEach(list) { item in
                    row(item, usage: usage, theme: theme)
                }
            }
            .card(theme, padding: 6)

            Text(access.trusted ? "Click an app to switch to it. Right-click for more."
                                : "Click an app to switch to it. Allow Accessibility access to see window counts.")
                .font(.system(size: 10)).foregroundColor(theme.muted)
        }
        .onAppear {
            store.refresh()
            processes.start()
        }
        .onDisappear { processes.stop() }
        .onChange(of: query) { _ in confirmQuitAll = false }
    }

    private func cpu(_ item: OpenAppsStore.OpenApp, _ usage: [String: ProcGroup]) -> Double {
        item.app.bundleURL.flatMap { usage[$0.path]?.cpu } ?? 0
    }

    private func memory(_ item: OpenAppsStore.OpenApp, _ usage: [String: ProcGroup]) -> Double {
        item.app.bundleURL.flatMap { usage[$0.path]?.memory } ?? 0
    }

    private func row(_ item: OpenAppsStore.OpenApp, usage: [String: ProcGroup], theme: Theme) -> some View {
        let app = item.app
        let isCurrent = app.processIdentifier == FrontApp.shared.lastOther?.processIdentifier
        var details: [String] = []
        if let windows = item.windows { details.append(windows == 1 ? "1 window" : "\(windows) windows") }
        if app.isHidden { details.append("Hidden") }
        if isCurrent { details.append("In use") }
        details.append(String(format: "%.1f%% CPU", cpu(item, usage)))
        details.append(formatBytes(memory(item, usage)))

        return HStack(spacing: 10) {
            Image(nsImage: app.icon ?? NSWorkspace.shared.icon(forFile: "/Applications"))
                .resizable()
                .frame(width: 30, height: 30)
                .opacity(app.isHidden ? 0.45 : 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(details.joined(separator: " · "))
                    .font(.system(size: 10)).foregroundColor(theme.muted).lineLimit(1)
            }
            Spacer(minLength: 6)
            Button { store.toggleHidden(item) } label: {
                Image(systemName: app.isHidden ? "eye" : "eye.slash")
            }
            .buttonStyle(.plain)
            .foregroundColor(theme.muted)
            .help(app.isHidden ? "Show" : "Hide")
            Button { store.quit(item) } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.plain)
            .foregroundColor(theme.muted)
            .help("Quit")
        }
        .font(.system(size: 14))
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(isCurrent ? theme.accent.opacity(0.22) : Color.clear))
        .contentShape(Rectangle())
        .onTapGesture { store.switchTo(item) }
        .contextMenu {
            Button("Switch to \(item.name)") { store.switchTo(item) }
            Button(app.isHidden ? "Show" : "Hide") { store.toggleHidden(item) }
            Divider()
            Button("Quit") { store.quit(item) }
            Button("Force quit") { store.quit(item, force: true) }
            if let url = app.bundleURL {
                Divider()
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
        }
    }
}
