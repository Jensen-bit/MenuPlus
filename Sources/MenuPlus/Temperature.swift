import Foundation

/// Reads Apple silicon temperature sensors through the IOHID event system.
/// These functions are not public API, so everything is looked up at runtime and
/// the reader simply returns nothing if they are unavailable (for example on Intel Macs).
final class TempReader {
    private typealias CreateFn = @convention(c) (CFAllocator?) -> UnsafeMutableRawPointer?
    private typealias SetMatchingFn = @convention(c) (UnsafeMutableRawPointer?, CFDictionary) -> Int32
    private typealias CopyServicesFn = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    private typealias CopyPropertyFn = @convention(c) (UnsafeRawPointer?, CFString) -> UnsafeMutableRawPointer?
    private typealias CopyEventFn = @convention(c) (UnsafeRawPointer?, Int64, Int32, Int64) -> UnsafeMutableRawPointer?
    private typealias GetFloatFn = @convention(c) (UnsafeRawPointer?, Int32) -> Double

    private var client: UnsafeMutableRawPointer?
    private var copyServices: CopyServicesFn?
    private var copyProperty: CopyPropertyFn?
    private var copyEvent: CopyEventFn?
    private var getFloat: GetFloatFn?

    private let temperatureEventType: Int64 = 15
    private var temperatureField: Int32 { Int32(15 << 16) }

    init() {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW),
              let create = dlsym(handle, "IOHIDEventSystemClientCreate"),
              let setMatching = dlsym(handle, "IOHIDEventSystemClientSetMatching"),
              let services = dlsym(handle, "IOHIDEventSystemClientCopyServices"),
              let property = dlsym(handle, "IOHIDServiceClientCopyProperty"),
              let event = dlsym(handle, "IOHIDServiceClientCopyEvent"),
              let float = dlsym(handle, "IOHIDEventGetFloatValue")
        else { return }

        let createFn = unsafeBitCast(create, to: CreateFn.self)
        guard let newClient = createFn(kCFAllocatorDefault) else { return }
        let matching = ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5] as CFDictionary
        _ = unsafeBitCast(setMatching, to: SetMatchingFn.self)(newClient, matching)

        client = newClient
        copyServices = unsafeBitCast(services, to: CopyServicesFn.self)
        copyProperty = unsafeBitCast(property, to: CopyPropertyFn.self)
        copyEvent = unsafeBitCast(event, to: CopyEventFn.self)
        getFloat = unsafeBitCast(float, to: GetFloatFn.self)
    }

    /// Returns (sensor name, degrees Celsius) pairs.
    func read() -> [(String, Double)] {
        guard let client, let copyServices, let copyProperty, let copyEvent, let getFloat,
              let arrayPointer = copyServices(client) else { return [] }
        let services = Unmanaged<CFArray>.fromOpaque(arrayPointer).takeRetainedValue()
        var results: [(String, Double)] = []
        for index in 0..<CFArrayGetCount(services) {
            guard let service = CFArrayGetValueAtIndex(services, index) else { continue }
            var name = "Sensor"
            if let namePointer = copyProperty(service, "Product" as CFString) {
                let value = Unmanaged<AnyObject>.fromOpaque(namePointer).takeRetainedValue()
                if let string = value as? String { name = string }
            }
            guard let eventPointer = copyEvent(service, temperatureEventType, 0, 0) else { continue }
            let celsius = getFloat(eventPointer, temperatureField)
            Unmanaged<AnyObject>.fromOpaque(eventPointer).release()
            if celsius > 1, celsius < 130 { results.append((name, celsius)) }
        }
        return results
    }
}

struct TempGroup {
    var average: Double?
    var maximum: Double?

    init(_ values: [Double]) {
        if values.isEmpty { return }
        average = values.reduce(0, +) / Double(values.count)
        maximum = values.max()
    }

    init() {}
}

struct TempSummary {
    var cpu = TempGroup()
    var gpu = TempGroup()
    var battery = TempGroup()
    var ssd = TempGroup()
    var available = false

    init() {}

    init(readings: [(String, Double)]) {
        guard !readings.isEmpty else { return }
        available = true
        func pick(_ test: (String) -> Bool) -> [Double] {
            readings.filter { test($0.0.lowercased()) }.map { $0.1 }
        }
        var cpuValues = pick { $0.contains("tdie") || $0.contains("pacc") || $0.contains("eacc") || $0.contains("cpu") }
        if cpuValues.isEmpty { cpuValues = pick { $0.contains("tdev") || $0.contains("pmu") } }
        cpu = TempGroup(cpuValues)
        gpu = TempGroup(pick { $0.contains("gpu") })
        battery = TempGroup(pick { $0.contains("battery") || $0.contains("gas gauge") })
        ssd = TempGroup(pick { $0.contains("nand") })
    }
}
