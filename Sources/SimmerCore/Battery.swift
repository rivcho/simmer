import Foundation
import IOKit
import IOKit.ps

public struct BatteryStatus: Equatable, Sendable {
    public var percent: Int
    public var isCharging: Bool
    public var isPluggedIn: Bool
    public var isFullyCharged: Bool
    public var minutesRemaining: Int?   // to full when charging, to empty when discharging
    public var cycleCount: Int?
    public var healthPercent: Int?      // nominal capacity / design capacity (see BatteryHealth for macOS's figure)
    public var temperatureC: Double?
    public var watts: Double?           // positive = into battery
    public var nominalCapacity: Int?    // mAh the battery can hold today
    public var designCapacity: Int?     // mAh when new

    public static func current() -> BatteryStatus {
        var s = BatteryStatus(percent: 0, isCharging: false, isPluggedIn: false, isFullyCharged: false)

        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                      d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
                let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0
                let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
                s.percent = max > 0 ? cur * 100 / max : cur
                s.isCharging = d[kIOPSIsChargingKey] as? Bool ?? false
                s.isPluggedIn = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
                s.isFullyCharged = d[kIOPSIsChargedKey] as? Bool ?? false
                let key = s.isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
                if let m = d[key] as? Int, m > 0 { s.minutesRemaining = m }
            }
        }

        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if svc != 0 {
            defer { IOObjectRelease(svc) }
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(svc, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let p = props?.takeRetainedValue() as? [String: Any] {
                s.cycleCount = p["CycleCount"] as? Int
                let data = p["BatteryData"] as? [String: Any] ?? [:]
                let design = (p["DesignCapacity"] ?? data["DesignCapacity"]) as? Int
                let full = (p["AppleRawMaxCapacity"] ?? p["NominalChargeCapacity"] ?? data["NominalChargeCapacity"]) as? Int
                if let full, let design, design > 0 { s.healthPercent = min(100, full * 100 / design) }
                s.nominalCapacity = full
                s.designCapacity = design
                if let t = p["Temperature"] as? Int { s.temperatureC = Double(t) / 100 }
                if let mv = p["Voltage"] as? Int, let ma = p["InstantAmperage"] as? Int {
                    s.watts = Double(mv) * Double(Int16(truncatingIfNeeded: ma)) / 1_000_000
                }
            }
        }
        return s
    }

    /// Calls `handler` on the main run loop whenever power source info changes.
    public static func observe(_ handler: @escaping () -> Void) -> CFRunLoopSource? {
        let box = Unmanaged.passRetained(HandlerBox(handler)).toOpaque()
        guard let src = IOPSNotificationCreateRunLoopSource({ ctx in
            Unmanaged<HandlerBox>.fromOpaque(ctx!).takeUnretainedValue().fn()
        }, box)?.takeRetainedValue() else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
        return src
    }
}

private final class HandlerBox {
    let fn: () -> Void
    init(_ fn: @escaping () -> Void) { self.fn = fn }
}

public enum BatteryHealth {
    /// "Maximum Capacity" exactly as System Settings shows it. macOS computes it privately, so this reads
    /// it from system_profiler (~0.15s). Call off the main thread.
    public static func systemMaximumCapacity() -> Int? {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPPowerDataType", "-json"]
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["SPPowerDataType"] as? [[String: Any]] else { return nil }
        for item in items {
            if let health = item["sppower_battery_health_info"] as? [String: Any],
               let s = health["sppower_battery_health_maximum_capacity"] as? String {
                return Int(s.trimmingCharacters(in: CharacterSet(charactersIn: "% ")))
            }
        }
        return nil
    }
}
