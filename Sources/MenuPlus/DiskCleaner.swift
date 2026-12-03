import AppKit
import Foundation

struct CleanTarget: Identifiable {
    enum Mode { case contents, trashItem }

    let id = UUID()
    let category: String
    let name: String
    let url: URL
    let mode: Mode
    var size: Int64 = 0
    var selected: Bool
}

/// Finds caches, logs, developer junk and large files, and removes the ones the person picks.
final class DiskCleaner: ObservableObject {
    static let shared = DiskCleaner()

    enum Phase: Equatable {
        case idle
        case scanning(String)
        case ready
        case confirming
        case cleaning
        case done(Int64)
    }

    static let categoryOrder = ["System", "Browsers", "Development", "Applications", "Storage"]

    @Published var phase: Phase = .idle
    @Published var targets: [CleanTarget] = []
    @Published var lastScan: Date? = UserDefaults.standard.object(forKey: "lastDiskScan") as? Date
    @Published var expanded: Set<String> = []

    private let fm = FileManager.default
    private var home: URL { fm.homeDirectoryForCurrentUser }

    private static let browserCaches = [
        "Google", "com.google.Chrome", "Firefox", "Mozilla", "BraveSoftware", "com.brave.Browser",
        "com.microsoft.edgemac", "Microsoft Edge", "company.thebrowser.Browser", "Arc",
        "com.operasoftware.Opera", "com.vivaldi.Vivaldi", "com.apple.Safari", "com.kagi.kagimacOS",
    ]
    private static let devCaches = [
        "Homebrew", "pip", "Yarn", "CocoaPods", "com.apple.dt.Xcode", "org.swift.swiftpm", "go-build",
        "pnpm", "node-gyp", "JetBrains", "deno", "com.github.xcode-actions", "Carthage", "typescript",
    ]

    var selectedSize: Int64 { targets.filter(\.selected).reduce(0) { $0 + $1.size } }

    func targets(in category: String) -> [CleanTarget] { targets.filter { $0.category == category } }

    func size(of category: String) -> Int64 { targets(in: category).reduce(0) { $0 + $1.size } }

    func selectedSize(of category: String) -> Int64 {
        targets(in: category).filter(\.selected).reduce(0) { $0 + $1.size }
    }

    func setCategory(_ category: String, selected: Bool) {
        for index in targets.indices where targets[index].category == category {
            targets[index].selected = selected
        }
    }

    func toggle(_ id: UUID) {
        if let index = targets.firstIndex(where: { $0.id == id }) { targets[index].selected.toggle() }
    }

    func reset() { phase = .idle; targets = [] }

    /// What a scan will look at, for the "Ready to Clean" summary. Filled in the background by preparePlan().
    @Published var planned: [PlannedCount] = []

    struct PlannedCount: Identifiable {
        let category: String
        let count: Int
        var id: String { category }
    }

    func preparePlan() {
        guard planned.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async {
            let candidates = self.buildCandidates()
            let counts = Self.categoryOrder.map { category in
                // Storage also includes the large-file search in Downloads, Desktop, Movies and Documents.
                PlannedCount(category: category,
                             count: candidates.filter { $0.category == category }.count + (category == "Storage" ? 4 : 0))
            }
            DispatchQueue.main.async { self.planned = counts }
        }
    }

    private func buildCandidates() -> [CleanTarget] {
        var list: [CleanTarget] = []
        func add(_ category: String, _ name: String, _ path: String, _ mode: CleanTarget.Mode = .contents, selected: Bool = true) {
            let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : home.appendingPathComponent(path)
            guard fm.fileExists(atPath: url.path) else { return }
            list.append(CleanTarget(category: category, name: name, url: url, mode: mode, selected: selected))
        }

        add("System", "User logs", "Library/Logs")
        add("System", "Saved application state", "Library/Saved Application State")

        let caches = home.appendingPathComponent("Library/Caches")
        let cacheFolders = (try? fm.contentsOfDirectory(at: caches, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        for folder in cacheFolders {
            let name = folder.lastPathComponent
            let category: String
            if Self.browserCaches.contains(where: { name.hasPrefix($0) }) {
                category = "Browsers"
            } else if Self.devCaches.contains(where: { name.hasPrefix($0) }) {
                category = "Development"
            } else if name.hasPrefix("com.apple.") {
                category = "System"
            } else {
                category = "Applications"
            }
            list.append(CleanTarget(category: category, name: prettyName(name), url: folder, mode: .contents, selected: true))
        }

        add("Development", "Xcode DerivedData", "Library/Developer/Xcode/DerivedData")
        add("Development", "Xcode device support", "Library/Developer/Xcode/iOS DeviceSupport", selected: false)
        add("Development", "Simulator caches", "Library/Developer/CoreSimulator/Caches")
        add("Development", "npm cache", ".npm/_cacache")
        add("Development", "Gradle caches", ".gradle/caches")
        add("Development", "Cargo download cache", ".cargo/registry/cache")
        add("Development", "pip cache", ".cache/pip")

        add("Storage", "Trash", ".Trash")
        return list
    }

    private func prettyName(_ folder: String) -> String {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: folder) {
            return (app.lastPathComponent as NSString).deletingPathExtension
        }
        return folder
    }

    func scan() {
        phase = .scanning("Preparing…")
        DispatchQueue.global(qos: .userInitiated).async {
            var found = self.buildCandidates()
            for index in found.indices {
                let label = found[index].name
                DispatchQueue.main.async { self.phase = .scanning(label) }
                found[index].size = Self.allocatedSize(of: found[index].url)
            }
            found = found.filter { $0.size > 64 * 1024 }

            DispatchQueue.main.async { self.phase = .scanning("Looking for large files…") }
            for folder in ["Downloads", "Desktop", "Movies", "Documents"] {
                for file in self.largeFiles(in: self.home.appendingPathComponent(folder)) {
                    found.append(CleanTarget(category: "Storage", name: "\(folder)/\(file.0.lastPathComponent)",
                                             url: file.0, mode: .trashItem, size: file.1, selected: false))
                }
            }
            found.sort { $0.size > $1.size }

            DispatchQueue.main.async {
                self.targets = found
                self.lastScan = Date()
                UserDefaults.standard.set(self.lastScan, forKey: "lastDiskScan")
                self.phase = .ready
            }
        }
    }

    private func largeFiles(in folder: URL, minimum: Int64 = 500 * 1024 * 1024) -> [(URL, Int64)] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey]
        guard let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: keys,
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                             errorHandler: { _, _ in true }) else { return [] }
        var results: [(URL, Int64)] = []
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            let size = Int64(values.totalFileAllocatedSize ?? 0)
            if size >= minimum { results.append((url, size)) }
        }
        return results
    }

    static func allocatedSize(of url: URL) -> Int64 {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return 0 }
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey]
        if !isDirectory.boolValue {
            return Int64((try? url.resourceValues(forKeys: Set(keys)))?.totalFileAllocatedSize ?? 0)
        }
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: keys, options: [],
                                             errorHandler: { _, _ in true }) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            if let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true {
                total += Int64(values.totalFileAllocatedSize ?? 0)
            }
        }
        return total
    }

    func clean() {
        let chosen = targets.filter(\.selected)
        guard !chosen.isEmpty else { return }
        phase = .cleaning
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            var freed: Int64 = 0
            for target in chosen {
                switch target.mode {
                case .contents:
                    let children = (try? fm.contentsOfDirectory(at: target.url, includingPropertiesForKeys: nil)) ?? []
                    for child in children { try? fm.removeItem(at: child) }
                    freed += max(target.size - Self.allocatedSize(of: target.url), 0)
                case .trashItem:
                    // Moved to the Trash: space comes back once the Trash is emptied, so it is not counted here.
                    _ = try? fm.trashItem(at: target.url, resultingItemURL: nil)
                }
            }
            DispatchQueue.main.async {
                self.targets = []
                self.phase = .done(freed)
            }
        }
    }
}
