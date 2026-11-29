import CSMC

/// Access to Apple's System Management Controller. Reads work as any user; writes need root.
public enum SMC {
    public struct Value {
        public let key: String
        public let type: String
        public let bytes: [UInt8]
        public var hex: String { bytes.map { String(format: "%02x", $0) }.joined() }
    }

    public static func read(_ key: String) -> Value? {
        var buf = [UInt8](repeating: 0, count: 32)
        var size: UInt32 = 0, type: UInt32 = 0
        guard smc_read_key(key, &buf, &size, &type) == 0 else { return nil }
        let t = String(bytes: [24, 16, 8, 0].map { UInt8((type >> $0) & 0xff) }, encoding: .ascii) ?? "?"
        return Value(key: key, type: t, bytes: Array(buf[0..<Int(size)]))
    }

    /// Writes raw bytes (must match the key's size). Returns 0 on success, else an IOKit/SMC error code.
    @discardableResult
    public static func write(_ key: String, _ bytes: [UInt8]) -> Int32 {
        smc_write_key(key, bytes, UInt32(bytes.count))
    }

    public static func bytes(fromHex hex: String) -> [UInt8]? {
        let chars = Array(hex)
        guard chars.count % 2 == 0, !chars.isEmpty else { return nil }
        return stride(from: 0, to: chars.count, by: 2).map { UInt8(String(chars[$0...$0 + 1]), radix: 16) }
            .reduce(into: [UInt8]?([])) { acc, b in if let b { acc?.append(b) } else { acc = nil } }
    }

    public static func allKeys() -> [String] {
        guard let count = read("#KEY")?.bytes, count.count >= 4 else { return [] }
        let n = count[0..<4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        var name = [CChar](repeating: 0, count: 5)
        return (0..<n).compactMap { smc_key_at_index($0, &name) == 0 ? String(cString: name) : nil }
    }

    /// Which charge-control mechanism this machine's firmware exposes.
    public static var chargeKeys: [String: Bool] {
        Dictionary(uniqueKeysWithValues: ["CHTE", "CH0B", "CH0C", "CHIE", "CH0I"].map { ($0, read($0) != nil) })
    }
}

extension SMC {
    /// Little-endian float keys (`flt `), e.g. battery temperature TB0T.
    public static func float(_ key: String) -> Double? {
        guard let v = read(key), v.type == "flt ", v.bytes.count == 4 else { return nil }
        let bits = v.bytes.enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << (8 * $1.offset) }
        return Double(Float(bitPattern: bits))
    }

    /// Average battery temperature in °C.
    public static var batteryTemperature: Double? {
        let temps = ["TB0T", "TB1T", "TB2T"].compactMap(float).filter { $0 > 0 && $0 < 100 }
        return temps.isEmpty ? nil : temps.reduce(0, +) / Double(temps.count)
    }
}

extension SMC {
    /// Whether a charger is physically connected. Unlike IOKit's ExternalConnected, this stays true
    /// while the adapter is disabled via CHIE. AC-W is the adapter's power tier, -1 (0xff) when none.
    public static var adapterConnected: Bool? {
        if let w = read("AC-W")?.bytes.first { return Int8(bitPattern: w) > 0 }
        if let f = read("ACFP")?.bytes.first { return f != 0 }
        return nil
    }
}
