import AppKit
import SwiftUI

enum MonitorTab: Hashable { case cpu, mem, net, disk, stats }

struct MonitorView: View {
    @EnvironmentObject var settings: AppSettings
    @State private var tab: MonitorTab = .cpu

    var body: some View {
        let theme = settings.theme
        VStack(spacing: 12) {
            PillPicker(options: [(.cpu, "CPU"), (.mem, "Mem"), (.net, "Net"), (.disk, "Disk"), (.stats, "Stats")],
                       selection: $tab, theme: theme)
            Group {
                switch tab {
                case .cpu: CPUPage()
                case .mem: MemoryPage()
                case .net: NetworkPage()
                case .disk: DiskPage()
                case .stats: StatsPage()
                }
            }
            .id(tab)
            .transition(.asymmetric(insertion: .offset(y: 5).combined(with: .opacity), removal: .opacity))
        }
    }
}

// MARK: - CPU

struct ChartWithGrid: View {
    let values: [Double]
    let color: Color
    let theme: Theme
    let format: (Double) -> String

    var body: some View {
        let top = niceTop(values.max() ?? 0)
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { row in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(theme.stroke).frame(height: 1)
                        Text(format(top * Double(4 - row) / 4))
                            .font(.system(size: 9, weight: .medium))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(theme.cardStrong))
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
            }
            BarHistory(values: values, color: color, maxValue: top)
        }
        .frame(height: 130)
    }

    private func niceTop(_ value: Double) -> Double {
        guard value > 0 else { return 1 }
        let steps: [Double] = [0.05, 0.1, 0.25, 0.5, 0.75, 1]
        if value <= 1 { return steps.first { $0 >= value } ?? 1 }
        var magnitude = 1.0
        while magnitude * 10 < value { magnitude *= 10 }
        for multiple in [1.0, 2, 2.5, 5, 10] where multiple * magnitude >= value { return multiple * magnitude }
        return value
    }
}

struct CPUPage: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var monitor: SystemMonitor

    var body: some View {
        let theme = settings.theme
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("CPU \(percent(monitor.cpu))").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Text("Sys \(percent(monitor.cpuSys))  ·  Usr \(percent(monitor.cpuUser))")
                        .font(.system(size: 11)).foregroundColor(theme.muted)
                }
                ChartWithGrid(values: monitor.cpuHistory, color: theme.accent, theme: theme) { percent($0) }
            }
            .card(theme)
            ProcessListView(sortByMemory: false)
        }
    }
}

// MARK: - Processes

struct ProcessListView: View {
    let sortByMemory: Bool
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var processes: ProcessMonitor
    @State private var query = ""
    @State private var showAll = false

    var body: some View {
        let theme = settings.theme
        let filtered = processes.groups
            .filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
            .sorted { sortByMemory ? $0.memory > $1.memory : $0.cpu > $1.cpu }
        let shown = showAll ? filtered : Array(filtered.prefix(40))
        VStack(spacing: 10) {
            SearchField(placeholder: "Search process", text: $query, theme: theme)
            VStack(spacing: 0) {
                if processes.groups.isEmpty {
                    Text("Reading processes…").font(.system(size: 12)).foregroundColor(theme.muted).padding(12)
                }
                ForEach(shown) { group in
                    HStack(spacing: 10) {
                        Image(nsImage: ProcessMonitor.icon(for: group))
                            .resizable()
                            .frame(width: 20, height: 20)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(group.name).font(.system(size: 13)).lineLimit(1)
                            if group.pids.count > 1 {
                                Text("\(group.pids.count) processes").font(.system(size: 10)).foregroundColor(theme.muted)
                            }
                        }
                        Spacer()
                        Text(sortByMemory ? formatBytes(group.memory) : String(format: "%.1f %%", group.cpu))
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                    }
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button("Quit \(group.name)") { processes.quit(group, force: false) }
                        Button("Force quit \(group.name)") { processes.quit(group, force: true) }
                        if let path = group.appPath {
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
                        }
                    }
                }
                if !showAll && filtered.count > shown.count {
                    Button("Show all \(filtered.count)") { showAll = true }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(theme.accent)
                        .padding(.top, 6)
                }
            }
            .card(theme)
            Text("Helpers and child processes are counted under their app. Right-click a row to quit it.")
                .font(.system(size: 10)).foregroundColor(theme.muted)
        }
        .onAppear { processes.start() }
        .onDisappear { processes.stop() }
    }
}

// MARK: - Memory

struct MemoryPage: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var monitor: SystemMonitor

    var body: some View {
        let theme = settings.theme
        VStack(spacing: 12) {
            HStack(spacing: 16) {
                ZStack {
                    Ring(value: monitor.memFraction, color: theme.mem, track: theme.track, lineWidth: 12)
                        .frame(width: 110, height: 110)
                    Text(percent(monitor.memFraction)).font(.system(size: 22, weight: .semibold)).monospacedDigit()
                }
                VStack(alignment: .leading, spacing: 5) {
                    StatLine(label: "Used", value: formatBytes(monitor.memUsed), theme: theme)
                    StatLine(label: "Total", value: formatBytes(monitor.memTotal), theme: theme)
                    StatLine(label: "App", value: formatBytes(monitor.memApp), theme: theme, dot: theme.mem)
                    StatLine(label: "Wired", value: formatBytes(monitor.memWired), theme: theme, dot: theme.accent)
                    StatLine(label: "Compressed", value: formatBytes(monitor.memCompressed), theme: theme, dot: theme.disk)
                    StatLine(label: "Cached files", value: formatBytes(monitor.memCached), theme: theme, dot: theme.muted)
                    StatLine(label: "Swap", value: formatBytes(monitor.swapUsed), theme: theme, dot: theme.hot)
                }
            }
            .card(theme)
            VStack(alignment: .leading, spacing: 6) {
                Text("Memory pressure over time").font(.system(size: 12, weight: .semibold))
                BarHistory(values: monitor.memHistory, color: theme.mem, maxValue: 1).frame(height: 60)
            }
            .card(theme)
            ProcessListView(sortByMemory: true)
        }
    }
}

// MARK: - Network

struct NetworkPage: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var monitor: SystemMonitor

    var body: some View {
        let theme = settings.theme
        let top = max(monitor.netInHistory.max() ?? 0, monitor.netOutHistory.max() ?? 0, 1024)
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                rate(title: "Download", value: monitor.netIn, icon: "arrow.down.circle.fill", color: theme.cpu, theme: theme)
                rate(title: "Upload", value: monitor.netOut, icon: "arrow.up.circle.fill", color: theme.net, theme: theme)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Download").font(.system(size: 11, weight: .semibold)).foregroundColor(theme.muted)
                BarHistory(values: monitor.netInHistory, color: theme.cpu, maxValue: top).frame(height: 60)
                Text("Upload").font(.system(size: 11, weight: .semibold)).foregroundColor(theme.muted)
                BarHistory(values: monitor.netOutHistory, color: theme.net, maxValue: top).frame(height: 60)
                Text("Scale: \(formatRate(top))").font(.system(size: 10)).foregroundColor(theme.muted)
            }
            .card(theme)
            VStack(spacing: 5) {
                StatLine(label: "Downloaded since opening", value: formatBytes(monitor.netSessionIn), theme: theme)
                StatLine(label: "Uploaded since opening", value: formatBytes(monitor.netSessionOut), theme: theme)
            }
            .card(theme)
        }
    }

    private func rate(title: String, value: Double, icon: String, color: Color, theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon).font(.system(size: 11, weight: .semibold)).foregroundColor(color)
            Text(formatRate(value)).font(.system(size: 18, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .card(theme)
    }
}

// MARK: - Disk + cleaner

struct DiskPage: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var monitor: SystemMonitor
    @EnvironmentObject var cleaner: DiskCleaner

    var body: some View {
        let theme = settings.theme
        VStack(spacing: 12) {
            HStack(spacing: 18) {
                ZStack {
                    Ring(value: monitor.diskFraction, color: theme.hot, track: theme.track, lineWidth: 12)
                        .frame(width: 110, height: 110)
                    Text(percent(monitor.diskFraction)).font(.system(size: 22, weight: .regular)).monospacedDigit()
                }
                VStack(alignment: .leading, spacing: 6) {
                    capacity("Total capacity", monitor.diskTotal, theme)
                    capacity("Used space", monitor.diskUsed, theme)
                    capacity("Free space", monitor.diskFree, theme)
                }
            }
            .card(theme)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Read").font(.system(size: 10, weight: .semibold)).foregroundColor(theme.muted)
                    Text(formatRate(monitor.diskRead)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    BarHistory(values: monitor.diskReadHistory, color: theme.cpu).frame(height: 28)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Write").font(.system(size: 10, weight: .semibold)).foregroundColor(theme.muted)
                    Text(formatRate(monitor.diskWrite)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    BarHistory(values: monitor.diskWriteHistory, color: theme.disk).frame(height: 28)
                }
            }
            .card(theme)

            Text(cleaner.lastScan.map { "Last scan: \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Not scanned yet")
                .font(.system(size: 12))
                .foregroundColor(theme.muted)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Capsule().fill(theme.card))

            DiskCleanCard()
        }
    }

    private func capacity(_ label: String, _ value: Double, _ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.system(size: 11)).foregroundColor(theme.muted)
            Text(formatBytes(value)).font(.system(size: 13, weight: .bold)).monospacedDigit()
        }
    }
}

struct DiskCleanCard: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var cleaner: DiskCleaner

    var body: some View {
        let theme = settings.theme
        VStack(spacing: 12) {
            switch cleaner.phase {
            case .idle:
                Image(systemName: "internaldrive").font(.system(size: 34)).foregroundColor(theme.muted)
                Text("Ready to Clean").font(.system(size: 15, weight: .bold))
                Text("Scans caches, logs, developer leftovers and large files you may not need. Nothing is removed until you review it.")
                    .font(.system(size: 11)).foregroundColor(theme.muted).multilineTextAlignment(.center)
                VStack(spacing: 4) {
                    Text("What will be scanned:").font(.system(size: 11, weight: .semibold)).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(cleaner.planned) { item in
                        StatLine(label: item.category, value: "\(item.count) targets", theme: theme)
                    }
                }
                AccentButton(title: "Scan Now", systemImage: "magnifyingglass", theme: theme) { cleaner.scan() }

            case .scanning(let label):
                ProgressView().controlSize(.small)
                Text("Scanning…").font(.system(size: 14, weight: .semibold))
                Text(label).font(.system(size: 11)).foregroundColor(theme.muted).lineLimit(1)

            case .ready, .confirming:
                results(theme)

            case .cleaning:
                ProgressView().controlSize(.small)
                Text("Cleaning…").font(.system(size: 14, weight: .semibold))

            case .done(let freed):
                Image(systemName: "checkmark.seal.fill").font(.system(size: 34)).foregroundColor(theme.mem)
                Text("Freed \(formatBytes(Double(freed)))").font(.system(size: 16, weight: .bold))
                Text("Large files you picked are in the Trash. Some apps rebuild their caches as you use them.")
                    .font(.system(size: 11)).foregroundColor(theme.muted).multilineTextAlignment(.center)
                SubtleButton(title: "Done", theme: theme) { cleaner.reset() }
            }
        }
        .frame(maxWidth: .infinity)
        .card(theme, padding: 16)
        .onAppear { cleaner.preparePlan() }
    }

    @ViewBuilder
    private func results(_ theme: Theme) -> some View {
        Text("Found \(formatBytes(Double(cleaner.targets.reduce(0) { $0 + $1.size })))")
            .font(.system(size: 15, weight: .bold))
        VStack(spacing: 6) {
            ForEach(DiskCleaner.categoryOrder, id: \.self) { category in
                let items = cleaner.targets(in: category)
                if !items.isEmpty {
                    let allOn = items.allSatisfy(\.selected)
                    VStack(spacing: 4) {
                        HStack(spacing: 8) {
                            Toggle("", isOn: Binding(get: { allOn }, set: { cleaner.setCategory(category, selected: $0) }))
                                .labelsHidden().toggleStyle(.checkbox)
                            Button {
                                if cleaner.expanded.contains(category) { cleaner.expanded.remove(category) }
                                else { cleaner.expanded.insert(category) }
                            } label: {
                                HStack {
                                    Text(category).font(.system(size: 12, weight: .semibold))
                                    Image(systemName: cleaner.expanded.contains(category) ? "chevron.down" : "chevron.right")
                                        .font(.system(size: 9)).foregroundColor(theme.muted)
                                    Spacer()
                                    Text(formatBytes(Double(cleaner.selectedSize(of: category))))
                                        .font(.system(size: 12)).monospacedDigit()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        if cleaner.expanded.contains(category) {
                            ForEach(items) { item in
                                HStack(spacing: 8) {
                                    Toggle("", isOn: Binding(get: { item.selected }, set: { _ in cleaner.toggle(item.id) }))
                                        .labelsHidden().toggleStyle(.checkbox)
                                    Text(item.name).font(.system(size: 11)).lineLimit(1).truncationMode(.middle)
                                    Spacer()
                                    Text(formatBytes(Double(item.size))).font(.system(size: 11)).foregroundColor(theme.muted).monospacedDigit()
                                }
                                .padding(.leading, 18)
                            }
                        }
                    }
                }
            }
        }
        if cleaner.phase == .confirming {
            VStack(spacing: 8) {
                Text("Caches, logs and the Trash you selected will be deleted for good. Large files go to the Trash.")
                    .font(.system(size: 11)).foregroundColor(theme.muted).multilineTextAlignment(.center)
                HStack {
                    SubtleButton(title: "Cancel", theme: theme) { cleaner.phase = .ready }
                    AccentButton(title: "Clean \(formatBytes(Double(cleaner.selectedSize)))", systemImage: "trash", theme: theme) { cleaner.clean() }
                }
            }
        } else {
            HStack {
                SubtleButton(title: "Rescan", systemImage: "arrow.clockwise", theme: theme) { cleaner.scan() }
                AccentButton(title: "Clean \(formatBytes(Double(cleaner.selectedSize)))", systemImage: "sparkles", theme: theme) {
                    if cleaner.selectedSize > 0 { cleaner.phase = .confirming }
                }
            }
        }
    }
}

// MARK: - Stats (per-core, temperatures, GPU)

struct StatsPage: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var monitor: SystemMonitor

    var body: some View {
        let theme = settings.theme
        let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
        VStack(alignment: .leading, spacing: 10) {
            Label(monitor.chipName.replacingOccurrences(of: "Apple ", with: ""), systemImage: "cpu")
                .font(.system(size: 20, weight: .medium))

            miniCard(title: "Usage", icon: "speedometer",
                     detail: "Sys: \(percent(monitor.cpuSys))  |  Usr: \(percent(monitor.cpuUser))",
                     values: monitor.cpuHistory, color: theme.accent, maxValue: 1, theme: theme)

            if monitor.temps.available, let avg = monitor.temps.cpu.average {
                miniCard(title: "Temperature", icon: "thermometer.medium",
                         detail: String(format: "Avg: %.1f°C  |  Max: %.1f°C", avg, monitor.temps.cpu.maximum ?? avg),
                         values: monitor.cpuTempHistory, color: theme.temp, maxValue: 105, theme: theme)
            } else {
                Text("Temperature sensors aren't readable on this Mac.")
                    .font(.system(size: 11)).foregroundColor(theme.muted)
            }

            if monitor.tiers.count > 1 {
                HStack(spacing: 12) {
                    ForEach(monitor.tiers.reversed()) { tier in
                        Label("\(tier.name) cores: \(tier.count)", systemImage: "circle.fill")
                            .foregroundColor(theme.coreColor(tier.name))
                    }
                }
                .font(.system(size: 10, weight: .medium))
                .labelStyle(DotLabelStyle())
            }

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(monitor.cores) { core in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(core.label).font(.system(size: 11, weight: .semibold))
                            Spacer()
                            Text(percent(core.usage)).font(.system(size: 11)).monospacedDigit()
                        }
                        BarHistory(values: core.history, color: theme.coreColor(core.tier), maxValue: 1, slots: 30)
                            .frame(height: 34)
                    }
                    .card(theme, padding: 8)
                }
            }

            Label("GPU", systemImage: "cube").font(.system(size: 20, weight: .medium)).padding(.top, 6)
            if let gpu = monitor.gpu {
                miniCard(title: "Usage", icon: "speedometer", detail: percent(gpu),
                         values: monitor.gpuHistory, color: theme.net, maxValue: 1, theme: theme)
            }
            if let avg = monitor.temps.gpu.average {
                miniCard(title: "Temperature", icon: "thermometer.medium",
                         detail: String(format: "Avg: %.1f°C  |  Max: %.1f°C", avg, monitor.temps.gpu.maximum ?? avg),
                         values: monitor.gpuTempHistory, color: theme.temp, maxValue: 105, theme: theme)
            }
            if monitor.temps.battery.average != nil || monitor.temps.ssd.average != nil {
                VStack(spacing: 5) {
                    if let battery = monitor.temps.battery.average {
                        StatLine(label: "Battery", value: String(format: "%.1f°C", battery), theme: theme)
                    }
                    if let ssd = monitor.temps.ssd.average {
                        StatLine(label: "SSD", value: String(format: "%.1f°C", ssd), theme: theme)
                    }
                }
                .card(theme)
            }
        }
    }

    private func miniCard(title: String, icon: String, detail: String, values: [Double], color: Color,
                          maxValue: Double, theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(title, systemImage: icon).font(.system(size: 11, weight: .semibold))
                Spacer()
                Text(detail).font(.system(size: 10)).foregroundColor(theme.muted).monospacedDigit()
            }
            BarHistory(values: values, color: color, maxValue: maxValue).frame(height: 44)
        }
        .card(theme, padding: 10)
    }
}

struct DotLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.font(.system(size: 6))
            configuration.title.foregroundColor(.secondary)
        }
    }
}
