import Foundation
import ObjectiveC

/// macOS 26+ built-in "Manual Charge Limit" (MCL), driven through the private PowerUI framework.
/// No root needed. The OS only accepts limits in 5% steps from 80 to 100.
public final class NativeChargeLimit {
    public enum Failure: Error, CustomStringConvertible {
        case unavailable, call(String, Error?)
        public var description: String {
            switch self {
            case .unavailable: "PowerUI charge limit API is unavailable on this macOS"
            case let .call(sel, e): "\(sel) failed\(e.map { ": \($0.localizedDescription)" } ?? "")"
            }
        }
    }

    private let cls: NSObject.Type
    private let client: NSObject

    public init() throws {
        dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI", RTLD_NOW)
        guard let cls = NSClassFromString("PowerUISmartChargeClient") as? NSObject.Type,
              let alloc = cls.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject,
              let client = alloc.perform(NSSelectorFromString("initWithClientName:"), with: "ChargeManager")?
                .takeUnretainedValue() as? NSObject
        else { throw Failure.unavailable }
        self.cls = cls
        self.client = client
    }

    private typealias BoolFn = @convention(c) (AnyObject, Selector) -> Bool
    private typealias ErrFn<R> = (AnyObject, Selector, UnsafeMutablePointer<NSError?>) -> R

    private func fn<T>(_ name: String, _: T.Type) throws -> (T, Selector) {
        let sel = NSSelectorFromString(name)
        guard client.responds(to: sel), let imp = class_getMethodImplementation(cls, sel) else {
            throw Failure.unavailable
        }
        return (unsafeBitCast(imp, to: T.self), sel)
    }

    public var isSupported: Bool {
        guard let (f, s) = try? fn("isMCLSupported", BoolFn.self) else { return false }
        return f(client, s)
    }

    public static let allowedLimits = [80, 85, 90, 95, 100]

    /// Current limit if MCL is enabled and below 100, otherwise nil.
    public func activeLimit() throws -> Int? {
        typealias Q = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>) -> UInt64
        typealias C = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>) -> UInt8
        var e: NSError?
        let (en, s1) = try fn("isMCLCurrentlyEnabled:", Q.self)
        let enabled = en(client, s1, &e)
        if let e { throw Failure.call("isMCLCurrentlyEnabled", e) }
        guard enabled != 0 else { return nil }
        let (get, s2) = try fn("getMCLLimitWithError:", C.self)
        let limit = Int(get(client, s2, &e))
        if let e { throw Failure.call("getMCLLimit", e) }
        return limit >= 100 ? nil : limit
    }

    /// Sets the limit (snapped to the nearest allowed step). Pass nil or 100 to turn limiting off.
    public func setLimit(_ percent: Int?) throws {
        typealias Set = @convention(c) (AnyObject, Selector, UInt8, UnsafeMutablePointer<NSError?>) -> Bool
        typealias Act = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>) -> Bool
        let target = percent.map(Self.snap) ?? 100
        var e: NSError?
        if target < 100 {
            let (enable, s) = try fn("enableMCL:", Act.self)
            _ = enable(client, s, &e)   // returns false if already enabled; harmless
            e = nil
        }
        let (set, s) = try fn("setMCLLimit:error:", Set.self)
        guard set(client, s, UInt8(target), &e) else { throw Failure.call("setMCLLimit", e) }
    }

    /// One-off charge to 100%; macOS re-applies the limit afterwards.
    public func chargeToFullOnce() throws {
        typealias Act = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>) -> Bool
        var e: NSError?
        let (f, s) = try fn("temporarilyDisableMCL:", Act.self)
        guard f(client, s, &e) else { throw Failure.call("temporarilyDisableMCL", e) }
    }

    public static func snap(_ p: Int) -> Int {
        allowedLimits.min { abs($0 - p) < abs($1 - p) }!
    }
}
