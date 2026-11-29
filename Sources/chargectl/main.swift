import ChargeCore
import Foundation

func usage() -> Never {
    print("""
    usage: chargectl status            battery + charge limit status
           chargectl limit <80-100>    set charge limit (5% steps)
           chargectl limit off         disable charge limit
           chargectl full              charge to 100% once
           chargectl smc [keys...]     read SMC keys (default: charge-control keys)
           chargectl smc-dump          read every SMC key
           chargectl smc-write KEY HEX write an SMC key (root)
    """)
    exit(2)
}

func fail(_ msg: Any) -> Never { FileHandle.standardError.write("error: \(msg)\n".data(using: .utf8)!); exit(1) }

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "status", nil:
    let b = BatteryStatus.current()
    print("Battery:   \(b.percent)%  \(b.isCharging ? "charging" : b.isPluggedIn ? "plugged in, not charging" : "on battery")")
    if let m = b.minutesRemaining { print("Time:      \(m / 60)h \(m % 60)m \(b.isCharging ? "to full" : "remaining")") }
    if let w = b.watts { print(String(format: "Power:     %+.1f W", w)) }
    if let h = BatteryHealth.systemMaximumCapacity() ?? b.healthPercent { print("Health:    \(h)% (maximum capacity)") }
    if let c = b.cycleCount { print("Cycles:    \(c)") }
    if let t = b.temperatureC { print(String(format: "Temp:      %.1f °C", t)) }
    do {
        let n = try NativeChargeLimit()
        print("Limit:     \(try n.activeLimit().map { "\($0)%" } ?? "off")  (native, supported=\(n.isSupported))")
    } catch { print("Limit:     unavailable (\(error))") }
case "limit":
    guard args.count == 2 else { usage() }
    let value: Int? = args[1] == "off" ? nil : Int(args[1])
    if args[1] != "off" && (value == nil || !(50...100).contains(value!)) { usage() }
    do {
        let n = try NativeChargeLimit()
        try n.setLimit(value)
        print("Limit:     \(try n.activeLimit().map { "\($0)%" } ?? "off")")
    } catch { fail(error) }
case "full":
    do { try NativeChargeLimit().chargeToFullOnce(); print("Charging to 100% once") } catch { fail(error) }
case "smc":
    let keys = args.count > 1 ? Array(args.dropFirst()) : SMC.chargeKeys.keys.sorted()
    for k in keys { print(SMC.read(k).map { "\(k)  \($0.type)  \($0.hex)" } ?? "\(k)  missing") }
case "smc-dump":
    for k in SMC.allKeys() { if let v = SMC.read(k) { print("\(k)  \(v.type)  \(v.hex)") } }
case "smc-write":
    guard args.count == 3, let bytes = SMC.bytes(fromHex: args[2]) else { usage() }
    guard getuid() == 0 else { fail("smc-write must run as root (sudo)") }
    let r = SMC.write(args[1], bytes)
    guard r == 0 else { fail("write \(args[1]) failed: \(r)") }
    print(SMC.read(args[1]).map { "\(args[1])  \($0.type)  \($0.hex)" } ?? "\(args[1]) unreadable")
default:
    usage()
}
