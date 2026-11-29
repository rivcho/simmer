// Root LaunchDaemon: enforces HelperConfig by toggling the power adapter (SMC CHIE), the MagSafe LED
// (ACLC) and Low Power Mode. It touches nothing else.
import ChargeCore
import Foundation
import IOKit
import IOKit.pwr_mgt

setvbuf(stdout, nil, _IOLBF, 0)
func log(_ s: String) { print("\(ISO8601DateFormatter().string(from: Date())) \(s)") }

guard getuid() == 0 else { log("must run as root"); exit(1) }

final class Helper {
    var config = HelperConfig.load()
    var policy = ChargePolicy()
    var status = HelperStatus()
    var sleeping = false
    var adapterOff = false
    var assertion: IOPMAssertionID = 0
    var lowPowerSetByUs = false
    var lastLED: UInt8?
    let history = HealthRecorder(directory: HealthHistory.directory)
    var systemMaxCapacity: Int?
    var systemMaxCapacityAt = Date.distantPast

    init() {
        // Resume a calibration in progress (and keep its history) across restarts.
        if let previous = HelperStatus.load() {
            status.calibration = previous.calibration
            status.lastCalibrated = previous.lastCalibrated
        }
        setAdapter(off: false, force: true)   // known baseline
    }

    // MARK: hardware

    func setAdapter(off: Bool, force: Bool = false) {
        let current = SMC.read("CHIE")?.bytes.first.map { $0 != 0 }
        guard force || current != off else { adapterOff = off; return }
        let r = SMC.write("CHIE", [off ? 0x08 : 0x00])
        if r == 0 { adapterOff = off; log("adapter \(off ? "disabled" : "enabled")") }
        else { status.lastError = "CHIE write failed (\(r))"; log(status.lastError!) }
    }

    func setLED(_ v: UInt8) {
        guard lastLED != v else { return }
        let r = SMC.write("ACLC", [v])
        if r == 0 { lastLED = v } else { status.lastError = "ACLC write failed (\(r))" }
    }

    func readLowPowerMode() -> Bool? {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); p.arguments = ["-g"]; p.standardOutput = pipe
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard let line = out.split(separator: "\n").first(where: { $0.contains("lowpowermode") }) else { return nil }
        return line.split(separator: " ").last == "1"
    }

    func setLowPowerMode(_ on: Bool) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); p.arguments = ["-a", "lowpowermode", on ? "1" : "0"]
        try? p.run(); p.waitUntilExit()
        log("low power mode \(on ? "on" : "off")")
    }

    func keepAwake(_ on: Bool) {
        if on, assertion == 0 {
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                        "ChargeManager is discharging to the charge limit" as CFString, &assertion)
        } else if !on, assertion != 0 {
            IOPMAssertionRelease(assertion); assertion = 0
        }
    }

    var lidClosed: Bool {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(svc) }
        return IORegistryEntryCreateCFProperty(svc, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool ?? false
    }

    // MARK: control loop

    func evaluate() {
        config = HelperConfig.load()
        status.lastError = nil
        let b = BatteryStatus.current()
        let temp = SMC.batteryTemperature
        let lid = lidClosed
        let plugged = SMC.adapterConnected ?? b.isPluggedIn

        let before = status.calibration?.phase
        status.calibration = CalibrationState.advance(status.calibration, config: config,
                                                      percent: b.percent, pluggedIn: plugged)
        if let phase = status.calibration?.phase, phase != before {
            log("calibration: \(phase.rawValue)")
            if phase == .done { status.lastCalibrated = Date() }
        }

        let d = policy.decide(config, .init(percent: b.percent, pluggedIn: plugged, temperatureC: temp,
                                            lidClosed: lid, sleeping: sleeping,
                                            calibration: status.calibration?.phase))
        // Unplugged: always hand the adapter back so the next plug-in charges normally.
        setAdapter(off: d.adapterOff && plugged)
        keepAwake(d.keepAwake && !sleeping)

        if d.clearDischargeNow || d.clearTopUp {
            if d.clearDischargeNow { config.dischargeNow = false }
            if d.clearTopUp { config.topUp = false }
            try? config.save()
        }

        if config.controlMagSafeLED, plugged {
            setLED(b.isCharging ? 0x04 : 0x03)   // amber while charging, green when holding/discharging
        } else if lastLED != nil {
            setLED(0x00); lastLED = nil          // hand back to the system
        }

        let lpm = readLowPowerMode()
        switch config.lowPowerMode {
        case .unmanaged:
            if lowPowerSetByUs, lpm == true { setLowPowerMode(false) }
            lowPowerSetByUs = false
        case .onBattery, .belowThreshold:
            let want = config.lowPowerMode == .onBattery ? (!plugged || adapterOff)
                                                         : b.percent <= config.lowPowerThreshold
            if let lpm, lpm != want { setLowPowerMode(want); lowPowerSetByUs = want }
        }

        // Battery health history. macOS's Maximum Capacity is refreshed hourly (it changes slowly).
        if -systemMaxCapacityAt.timeIntervalSinceNow > 3600 {
            systemMaxCapacityAt = Date()
            systemMaxCapacity = BatteryHealth.systemMaximumCapacity() ?? systemMaxCapacity
        }
        history.record(.init(percent: b.percent, temperatureC: temp, plugged: plugged,
                             charging: b.isCharging && !adapterOff, cycleCount: b.cycleCount,
                             nominalCapacity: b.nominalCapacity, designCapacity: b.designCapacity,
                             maxCapacityPercent: systemMaxCapacity))

        status.updated = Date()
        status.adapterDisabled = adapterOff
        status.reason = d.reason?.rawValue
        status.temperatureC = temp
        status.lidClosed = lid
        status.lowPowerMode = readLowPowerMode()
        do { try status.save(); chmod(HelperPaths.status, 0o644) } catch { log("status write failed: \(error)") }
    }

    func shutdown() {
        log("shutting down, restoring adapter")
        history.saveToday()
        setAdapter(off: false, force: true)
        if lastLED != nil { setLED(0x00) }
        keepAwake(false)
        status.adapterDisabled = false; status.reason = nil; status.updated = Date()
        try? status.save()
    }
}

let helper = Helper()
try? FileManager.default.createDirectory(atPath: HelperPaths.directory, withIntermediateDirectories: true)
log("started (CHIE \(SMC.read("CHIE") != nil ? "present" : "MISSING"))")
helper.evaluate()

// Re-evaluate on power-source changes, config edits and a 10s timer.
let powerSource = BatteryStatus.observe { helper.evaluate() }
Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in helper.evaluate() }

let dirFD = open(HelperPaths.directory, O_EVTONLY)
let dirWatch = DispatchSource.makeFileSystemObjectSource(fileDescriptor: dirFD, eventMask: [.write, .rename], queue: .main)
var lastConfig = helper.config
dirWatch.setEventHandler {
    let c = HelperConfig.load()
    if c != lastConfig { lastConfig = c; helper.evaluate() }
}
dirWatch.resume()

// Sleep/wake.
let kWillSleep: UInt32 = 0xE000_0280, kCanSleep: UInt32 = 0xE000_0270, kHasPoweredOn: UInt32 = 0xE000_0300
var rootPort: io_connect_t = 0
var notifyPort: IONotificationPortRef?
var notifier: io_object_t = 0
rootPort = IORegisterForSystemPower(nil, &notifyPort, { _, _, type, arg in
    switch type {
    case kWillSleep:
        helper.sleeping = true; helper.evaluate()
        IOAllowPowerChange(rootPort, Int(bitPattern: arg))
    case kCanSleep:
        IOAllowPowerChange(rootPort, Int(bitPattern: arg))
    case kHasPoweredOn:
        helper.sleeping = false; helper.evaluate()
    default: break
    }
}, &notifier)
if let notifyPort {
    CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(notifyPort).takeUnretainedValue(), .commonModes)
}

// Always give the adapter back on exit.
var signalSources: [DispatchSourceSignal] = []
for sig in [SIGTERM, SIGINT, SIGHUP] {
    signal(sig, SIG_IGN)
    let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    s.setEventHandler { helper.shutdown(); exit(0) }
    s.resume()
    signalSources.append(s)
}

RunLoop.main.run()
