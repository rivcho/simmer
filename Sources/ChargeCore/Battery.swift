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
    public var healthPercent: Int?      // raw max capacity / design capacity
    public var temperatureC: Double?
    public var watts: Double?           // positive = into battery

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
