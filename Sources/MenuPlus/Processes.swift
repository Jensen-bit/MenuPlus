import AppKit
import Foundation

struct ProcGroup: Identifiable {
    let id: String
    let name: String
    let appPath: String?
    let executable: String
    var cpu: Double
    var memory: Double
    var pids: [Int32]
}

/// Lists running processes and folds helpers and child processes into the app they belong to.
final class ProcessMonitor: ObservableObject {
    static let shared = ProcessMonitor()

    @Published var groups: [ProcGroup] = []
    private var timer: Timer?
    private var users = 0
    private static var iconCache: [String: NSImage] = [:]

    func start() {
        users += 1
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            // Views don't always disappear when the menu closes, so check that it's actually showing.
            guard MenuVisibility.shared.isOpen else { return }
            self?.refresh()
        }
        timer?.tolerance = 1
    }

    func stop() {
        users = max(users - 1, 0)
        guard users == 0 else { return }
        timer?.invalidate()
        timer = nil
    }

    private var refreshing = false

    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        DispatchQueue.global(qos: .utility).async {
            let result = Self.snapshot()
            DispatchQueue.main.async {
                self.groups = result
                self.refreshing = false
            }
        }
    }

    private struct Proc {
        let pid: Int32
        let ppid: Int32
        let cpu: Double
        let rss: Double
        let command: String
    }

    private static func outerApp(_ path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        return String(path[..<range.lowerBound]) + ".app"
    }

    private static func snapshot() -> [ProcGroup] {
        let output = runCommand("/bin/ps", ["-axo", "pid=,ppid=,%cpu=,rss=,comm="]).out
        var procs: [Int32: Proc] = [:]
        for line in output.split(separator: "\n") {
            let fields = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard fields.count == 5,
                  let pid = Int32(fields[0]), let ppid = Int32(fields[1]),
                  let cpu = Double(fields[2].replacingOccurrences(of: ",", with: ".")),
                  let rss = Double(fields[3]) else { continue }
            procs[pid] = Proc(pid: pid, ppid: ppid, cpu: cpu, rss: rss * 1024, command: String(fields[4]))
        }

        var groups: [String: ProcGroup] = [:]
        for proc in procs.values {
            var current: Proc? = proc
            var hops = 0
            var appPath: String?
            while let candidate = current, hops < 12 {
                if let app = outerApp(candidate.command) { appPath = app; break }
                if candidate.ppid <= 1 { break }
                current = procs[candidate.ppid]
                hops += 1
            }
            let key: String
            let name: String
            if let appPath {
                key = appPath
                name = ((appPath as NSString).lastPathComponent as NSString).deletingPathExtension
            } else {
                key = "proc:" + proc.command
                name = (proc.command as NSString).lastPathComponent
            }
            if var existing = groups[key] {
                existing.cpu += proc.cpu
                existing.memory += proc.rss
                existing.pids.append(proc.pid)
                groups[key] = existing
            } else {
                groups[key] = ProcGroup(id: key, name: name, appPath: appPath, executable: proc.command,
                                        cpu: proc.cpu, memory: proc.rss, pids: [proc.pid])
            }
        }
        return Array(groups.values)
    }

    static func icon(for group: ProcGroup) -> NSImage {
        let key = group.appPath ?? "__exec__"
        if let cached = iconCache[key] { return cached }
        let image: NSImage
        if let path = group.appPath {
            image = NSWorkspace.shared.icon(forFile: path)
        } else {
            image = NSWorkspace.shared.icon(forFile: "/bin/ls")
        }
        image.size = NSSize(width: 32, height: 32)
        iconCache[key] = image
        return image
    }

    func quit(_ group: ProcGroup, force: Bool) {
        for pid in group.pids {
            if !force, let app = NSRunningApplication(processIdentifier: pid) {
                app.terminate()
            } else {
                kill(pid, force ? SIGKILL : SIGTERM)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.refresh() }
    }
}
