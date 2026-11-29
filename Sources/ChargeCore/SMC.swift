import CSMC

/// Read-only access to Apple's System Management Controller (writes need root and are not exposed here).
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
