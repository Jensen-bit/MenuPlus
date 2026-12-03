import Combine
import Darwin
import Foundation
import IOKit
import IOKit.ps

struct CoreLoad: Identifiable {
    let id: Int
    var label: String
    var usage: Double
    var tier: String
    var history: [Double]
}

/// One kind of CPU core, e.g. M6: 6 Efficiency, 4 Performance, 2 Super.
struct CoreTier: Identifiable {
    let name: String
    let count: Int
    var id: String { name }
    var prefix: String { String(name.prefix(1)).uppercased() }
}

private struct Snapshot {
    var cpu = 0.0, cpuUser = 0.0, cpuSys = 0.0
    var cores: [Double] = []
    var memUsed = 0.0, memApp = 0.0, memWired = 0.0, memCompressed = 0.0, memCached = 0.0, swapUsed = 0.0
    var diskTotal = 0.0, diskFree = 0.0, diskRead = 0.0, diskWrite = 0.0
    var netIn = 0.0, netOut = 0.0
    var battery: Int?
    var charging = false
    var onPower = false
    var gpu: Double?
    var temps = TempSummary()
    /// Only CPU was read (menu closed): the rest of the snapshot is empty.
    var light = false
}

final class SystemMonitor: ObservableObject {
    static let shared = SystemMonitor()
    static let historyLength = 60

    @Published var cpu = 0.0
    @Published var cpuUser = 0.0
    @Published var cpuSys = 0.0
    @Published var cpuHistory: [Double] = []
    @Published var cores: [CoreLoad] = []

    @Published var memTotal = Double(ProcessInfo.processInfo.physicalMemory)
    @Published var memUsed = 0.0
    @Published var memApp = 0.0
    @Published var memWired = 0.0
    @Published var memCompressed = 0.0
    @Published var memCached = 0.0
    @Published var swapUsed = 0.0
    @Published var memHistory: [Double] = []

    @Published var diskTotal = 0.0
    @Published var diskFree = 0.0
    @Published var diskRead = 0.0
    @Published var diskWrite = 0.0
    @Published var diskReadHistory: [Double] = []
    @Published var diskWriteHistory: [Double] = []

    @Published var netIn = 0.0
    @Published var netOut = 0.0
    @Published var netInHistory: [Double] = []
    @Published var netOutHistory: [Double] = []
    @Published var netSessionIn = 0.0
    @Published var netSessionOut = 0.0

    @Published var battery: Int?
    @Published var charging = false
    @Published var onPower = false

    @Published var gpu: Double?
    @Published var gpuHistory: [Double] = []

    @Published var temps = TempSummary()
    @Published var cpuTempHistory: [Double] = []
    @Published var gpuTempHistory: [Double] = []

    let chipName: String
    /// Core types in the order macOS numbers the CPUs (slowest cluster first).
    let tiers: [CoreTier]

    var memFraction: Double { memTotal > 0 ? memUsed / memTotal : 0 }
    var diskUsed: Double { max(diskTotal - diskFree, 0) }
    var diskFraction: Double { diskTotal > 0 ? diskUsed / diskTotal : 0 }

    private let queue = DispatchQueue(label: "menuplus.monitor", qos: .utility)
    private var timer: Timer?
    private var lastTicks: [[UInt32]] = []
    private var lastNet: [String: (UInt32, UInt32)] = [:]
    private var lastDisk: (UInt64, UInt64)?
    private var lastSample = Date()
    private let tempReader = TempReader()
    private var tickCount = 0
    private var busy = false
    private var visibility: AnyCancellable?

    private init() {
        chipName = sysctlString("machdep.cpu.brand_string") ?? "Mac"
        // Apple silicon reports one "perflevel" per core type, fastest first: two on M1–M5
        // (Performance/Super + Efficiency), three on M6 (Super, Performance, Efficiency).
        let levels = sysctlInt("hw.nperflevels") ?? 1
        var found: [CoreTier] = []
        if levels >= 2 {
            for level in 0..<levels {
                let count = sysctlInt("hw.perflevel\(level).logicalcpu") ?? 0
                let fallback = level == levels - 1 ? "Efficiency" : (level == 0 ? "Super" : "Performance")
                let name = sysctlString("hw.perflevel\(level).name") ?? fallback
                if count > 0 { found.append(CoreTier(name: name, count: count)) }
            }
        }
        if found.isEmpty {
            found = [CoreTier(name: "Core", count: sysctlInt("hw.logicalcpu") ?? ProcessInfo.processInfo.activeProcessorCount)]
        }
        // CPUs are numbered starting with the efficiency cluster, so list the slowest type first.
        tiers = found.reversed()
        tick(force: true)
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.tick() }
        timer?.tolerance = 0.5
        // Refresh straight away when the menu opens, so it never shows stale numbers.
        visibility = MenuVisibility.shared.$isOpen.removeDuplicates().sink { [weak self] open in
            if open { DispatchQueue.main.async { self?.tick(force: true) } }
        }
    }

    /// Full stats every 1.5 s while the menu is open. While it's closed, only CPU for the
    /// menu bar label every 3 s, or nothing at all if the label doesn't show CPU.
    private func tick(force: Bool = false) {
        let open = MenuVisibility.shared.isOpen || force
        tickCount += 1
        if !open {
            guard AppSettings.shared.showCPUInMenuBar, tickCount % 2 == 0 else { return }
        }
        guard !busy else { return }
        busy = true
        queue.async { [weak self] in
            guard let self else { return }
            let snapshot = self.sample(detailed: open)
            DispatchQueue.main.async {
                self.busy = false
                self.apply(snapshot)
            }
        }
    }

    private func push(_ array: inout [Double], _ value: Double) {
        array.append(value)
        if array.count > Self.historyLength { array.removeFirst(array.count - Self.historyLength) }
    }

    private func apply(_ s: Snapshot) {
        cpu = s.cpu
        cpuUser = s.cpuUser
        cpuSys = s.cpuSys
        push(&cpuHistory, s.cpu)
        if s.light { return }

        if cores.count != s.cores.count {
            var built: [CoreLoad] = []
            var index = 0
            for tier in tiers {
                for number in 1...max(tier.count, 1) where index < s.cores.count {
                    built.append(CoreLoad(id: index, label: "\(tier.prefix)\(number)", usage: s.cores[index],
                                          tier: tier.name, history: [s.cores[index]]))
                    index += 1
                }
            }
            while index < s.cores.count {
                built.append(CoreLoad(id: index, label: "C\(index + 1)", usage: s.cores[index], tier: "Core", history: [s.cores[index]]))
                index += 1
            }
            cores = built
        } else {
            for index in cores.indices {
                cores[index].usage = s.cores[index]
                push(&cores[index].history, s.cores[index])
            }
        }

        memUsed = s.memUsed
        memApp = s.memApp
        memWired = s.memWired
        memCompressed = s.memCompressed
        memCached = s.memCached
        swapUsed = s.swapUsed
        push(&memHistory, memFraction)

        diskTotal = s.diskTotal
        diskFree = s.diskFree
        diskRead = s.diskRead
        diskWrite = s.diskWrite
        push(&diskReadHistory, s.diskRead)
        push(&diskWriteHistory, s.diskWrite)

        netIn = s.netIn
        netOut = s.netOut
        push(&netInHistory, s.netIn)
        push(&netOutHistory, s.netOut)

        battery = s.battery
        charging = s.charging
        onPower = s.onPower

        gpu = s.gpu
        if let g = s.gpu { push(&gpuHistory, g) }

        temps = s.temps
        if let t = s.temps.cpu.average { push(&cpuTempHistory, t) }
        if let t = s.temps.gpu.average { push(&gpuTempHistory, t) }
    }

    // MARK: - Sampling (runs on the background queue)

    private func sample(detailed: Bool) -> Snapshot {
        var s = Snapshot()
        let now = Date()
        let elapsed = max(now.timeIntervalSince(lastSample), 0.5)
        lastSample = now

        sampleCPU(&s)
        guard detailed else {
            s.light = true
            // Start network and disk rates fresh next time instead of averaging over the closed period.
            lastNet = [:]
            lastDisk = nil
            return s
        }
        sampleMemory(&s)
        sampleDisk(&s, elapsed: elapsed)
        sampleNetwork(&s, elapsed: elapsed)
        sampleBattery(&s)
        s.gpu = Self.readGPU()
        s.temps = TempSummary(readings: tempReader.read())
        return s
    }

    private func readTicks() -> [[UInt32]] {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        var result: [[UInt32]] = []
        for core in 0..<Int(cpuCount) {
            let base = Int(CPU_STATE_MAX) * core
            result.append([
                UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]),
                UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]),
                UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]),
                UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]),
            ])
        }
        return result
    }

    private func sampleCPU(_ s: inout Snapshot) {
        let ticks = readTicks()
        defer { lastTicks = ticks }
        guard ticks.count == lastTicks.count, !ticks.isEmpty else {
            s.cores = ticks.map { _ in 0 }
            return
        }
        var totalUser = 0.0, totalSys = 0.0, totalAll = 0.0
        for index in ticks.indices {
            let now = ticks[index], before = lastTicks[index]
            let user = Double(now[0] &- before[0]) + Double(now[3] &- before[3])
            let system = Double(now[1] &- before[1])
            let idle = Double(now[2] &- before[2])
            let total = user + system + idle
            let usage = total > 0 ? (user + system) / total : 0
            s.cores.append(usage)
            totalUser += user
            totalSys += system
            totalAll += total
        }
        if totalAll > 0 {
            s.cpuUser = totalUser / totalAll
            s.cpuSys = totalSys / totalAll
            s.cpu = s.cpuUser + s.cpuSys
        }
    }

    private func sampleMemory(_ s: inout Snapshot) {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        if result == KERN_SUCCESS {
            let page = Double(vm_kernel_page_size)
            let app = Double(stats.internal_page_count) - Double(stats.purgeable_count)
            s.memApp = max(app, 0) * page
            s.memWired = Double(stats.wire_count) * page
            s.memCompressed = Double(stats.compressor_page_count) * page
            s.memCached = (Double(stats.external_page_count) + Double(stats.purgeable_count)) * page
            s.memUsed = s.memApp + s.memWired + s.memCompressed
        }
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 {
            s.swapUsed = Double(swap.xsu_used)
        }
    }

    private func sampleDisk(_ s: inout Snapshot, elapsed: Double) {
        let root = URL(fileURLWithPath: "/")
        if let values = try? root.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
            s.diskTotal = Double(values.volumeTotalCapacity ?? 0)
            s.diskFree = Double(values.volumeAvailableCapacityForImportantUsage ?? 0)
        }
        var read: UInt64 = 0, written: UInt64 = 0
        var iterator: io_iterator_t = 0
        if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS {
            var service = IOIteratorNext(iterator)
            while service != 0 {
                var props: Unmanaged<CFMutableDictionary>?
                if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                   let dict = props?.takeRetainedValue() as? [String: Any],
                   let stats = dict["Statistics"] as? [String: Any] {
                    read += (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
                    written += (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
                }
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            IOObjectRelease(iterator)
        }
        if let last = lastDisk, read >= last.0, written >= last.1 {
            s.diskRead = Double(read - last.0) / elapsed
            s.diskWrite = Double(written - last.1) / elapsed
        }
        lastDisk = (read, written)
    }

    private func sampleNetwork(_ s: inout Snapshot, elapsed: Double) {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return }
        defer { freeifaddrs(addresses) }
        var current: [String: (UInt32, UInt32)] = [:]
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = pointer {
            let ifa = entry.pointee
            if let address = ifa.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK), let data = ifa.ifa_data {
                let name = String(cString: ifa.ifa_name)
                if !name.hasPrefix("lo") && !name.hasPrefix("utun") && !name.hasPrefix("awdl") && !name.hasPrefix("llw") {
                    let ifData = data.assumingMemoryBound(to: if_data.self).pointee
                    current[name] = (ifData.ifi_ibytes, ifData.ifi_obytes)
                }
            }
            pointer = ifa.ifa_next
        }
        var inBytes = 0.0, outBytes = 0.0
        for (name, value) in current {
            if let before = lastNet[name] {
                inBytes += Double(value.0 &- before.0)
                outBytes += Double(value.1 &- before.1)
            }
        }
        if !lastNet.isEmpty {
            s.netIn = inBytes / elapsed
            s.netOut = outBytes / elapsed
            let sessionIn = inBytes, sessionOut = outBytes
            DispatchQueue.main.async {
                self.netSessionIn += sessionIn
                self.netSessionOut += sessionOut
            }
        }
        lastNet = current
    }

    private func sampleBattery(_ s: inout Snapshot) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for source in list {
            guard let description = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any] else { continue }
            if let capacity = description["Current Capacity"] as? Int, let maximum = description["Max Capacity"] as? Int, maximum > 0 {
                s.battery = Int((Double(capacity) / Double(maximum) * 100).rounded())
            }
            s.charging = description["Is Charging"] as? Bool ?? false
            s.onPower = (description["Power Source State"] as? String) == "AC Power"
        }
    }

    static func readGPU() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var best: Double?
        var service = IOIteratorNext(iterator)
        while service != 0 {
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = props?.takeRetainedValue() as? [String: Any],
               let perf = dict["PerformanceStatistics"] as? [String: Any],
               let utilization = (perf["Device Utilization %"] as? NSNumber)?.doubleValue {
                best = max(best ?? 0, utilization / 100)
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return best
    }
}
