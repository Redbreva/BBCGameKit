@_exported import WASILibc

// Small stand-ins for the parts of Apple's frameworks that the BBC games use, so their source
// compiles for the web unchanged. Only what the games call is here.

public typealias CGFloat = Double
public typealias TimeInterval = Double
public typealias OSStatus = Int32
public let noErr: OSStatus = 0

// MARK: Calls out to the web page

@_extern(wasm, module: "env", name: "js_log") func js_log(_ p: Int32, _ n: Int32)
@_extern(wasm, module: "env", name: "js_store") func js_store(_ kp: Int32, _ kn: Int32, _ vp: Int32, _ vn: Int32)
/// Returns the value's length in bytes, or -1; js_loaded then copies it in.
@_extern(wasm, module: "env", name: "js_load") func js_load(_ kp: Int32, _ kn: Int32) -> Int32
@_extern(wasm, module: "env", name: "js_loaded") func js_loaded(_ p: Int32)
@_extern(wasm, module: "env", name: "js_rumble") func js_rumble(_ strong: Float, _ weak: Float, _ ms: Float)

public func wasmAddress(_ p: UnsafeRawPointer?) -> Int32 { Int32(truncatingIfNeeded: Int(bitPattern: p)) }

func withUTF8<R>(_ s: String, _ body: (Int32, Int32) -> R) -> R {
    let b = Array(s.utf8)
    return b.withUnsafeBytes { body(wasmAddress($0.baseAddress), Int32($0.count)) }
}

public func NSLog(_ s: String) { withUTF8(s) { js_log($0, $1) } }

/// Text kept in the browser's local storage.
public enum WebStore {
    public static func save(_ key: String, _ value: String) {
        withUTF8(key) { kp, kn in withUTF8(value) { vp, vn in js_store(kp, kn, vp, vn) } }
    }
    public static func load(_ key: String) -> String? {
        let n = withUTF8(key) { js_load($0, $1) }
        guard n >= 0 else { return nil }
        if n == 0 { return "" }
        var bytes = [UInt8](repeating: 0, count: Int(n))
        bytes.withUnsafeMutableBytes { js_loaded(wasmAddress($0.baseAddress)) }
        return String(decoding: bytes, as: UTF8.self)
    }
}

public struct Date: Sendable {
    public let timeIntervalSince1970: TimeInterval
    /// Now, to the second.
    public init() { timeIntervalSince1970 = TimeInterval(time(nil)) }
}

extension Int {
    /// 12,000: with commas wherever the player is, though the Mac follows its own region's style.
    public func formatted() -> String {
        var text = String(magnitude), i = text.count - 3
        while i > 0 { text.insert(",", at: text.index(text.startIndex, offsetBy: i)); i -= 3 }
        return (self < 0 ? "-" : "") + text
    }
}

// MARK: Geometry

public struct CGPoint: Equatable, Hashable, Sendable {
    public var x: CGFloat, y: CGFloat
    public init(x: CGFloat, y: CGFloat) { self.x = x; self.y = y }
    public static let zero = CGPoint(x: 0, y: 0)
}

public struct CGSize: Equatable, Hashable, Sendable {
    public var width: CGFloat, height: CGFloat
    public init(width: CGFloat, height: CGFloat) { self.width = width; self.height = height }
    public init(width: Int, height: Int) { self.width = CGFloat(width); self.height = CGFloat(height) }
    public static let zero = CGSize(width: 0.0, height: 0.0)
}

public struct CGRect: Equatable, Hashable, Sendable {
    public var origin: CGPoint, size: CGSize
    public init(origin: CGPoint, size: CGSize) { self.origin = origin; self.size = size }
    public init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        origin = CGPoint(x: x, y: y)
        size = CGSize(width: width, height: height)
    }
    public static let zero = CGRect(x: 0, y: 0, width: 0, height: 0)
    public var width: CGFloat { size.width }
    public var height: CGFloat { size.height }
    public var minX: CGFloat { origin.x }
    public var minY: CGFloat { origin.y }
    public var midX: CGFloat { origin.x + size.width / 2 }
    public var midY: CGFloat { origin.y + size.height / 2 }
    public var maxX: CGFloat { origin.x + size.width }
    public var maxY: CGFloat { origin.y + size.height }
    public func contains(_ p: CGPoint) -> Bool { p.x >= minX && p.x < maxX && p.y >= minY && p.y < maxY }
}

public func simd_length(_ v: SIMD2<Float>) -> Float { (v.x * v.x + v.y * v.y).squareRoot() }
public func simd_length(_ v: SIMD3<Float>) -> Float { (v.x * v.x + v.y * v.y + v.z * v.z).squareRoot() }
public func simd_distance(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { simd_length(a - b) }
public func simd_distance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { simd_length(a - b) }
public func simd_normalize(_ v: SIMD2<Float>) -> SIMD2<Float> { v / simd_length(v) }
public func simd_dot(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { (a * b).sum() }

public enum NSEvent {
    public struct ModifierFlags: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let shift = ModifierFlags(rawValue: 1)
        public static let control = ModifierFlags(rawValue: 2)
        public static let option = ModifierFlags(rawValue: 4)
        public static let command = ModifierFlags(rawValue: 8)
        public static let capsLock = ModifierFlags(rawValue: 16)
    }
}

/// Named by some games' frames, where the page clears to black itself. A painted game's own 3D scene is cleared to it.
public struct MTLClearColor {
    public let red: Double, green: Double, blue: Double, alpha: Double
    public init(red: Double, green: Double, blue: Double, alpha: Double) { self.red = red; self.green = green; self.blue = blue; self.alpha = alpha }
}

// MARK: Strings

public enum CharacterSet { case whitespaces, whitespacesAndNewlines }

extension String {
    /// %d, %@, %x, %X and %f, with a width, leading zeros and a number of decimal places.
    public init(format: String, _ arguments: Any...) {
        var out = "", next = 0
        var it = format.makeIterator()
        while let c = it.next() {
            guard c == "%" else { out.append(c); continue }
            var spec = ""
            while let d = it.next() {
                if d.isNumber || d == "." { spec.append(d); continue }
                if d == "%" { out.append("%"); break }
                let value: Any? = next < arguments.count ? arguments[next] : nil
                next += 1
                let parts = spec.split(separator: ".", omittingEmptySubsequences: false)
                let width = parts.first.flatMap { Int($0) } ?? 0, zeros = spec.hasPrefix("0")
                var text = value.map { "\($0)" } ?? ""
                if d == "f" {
                    let v = value as? Double ?? Double(value as? Float ?? 0)
                    text = String.decimal(v, places: parts.count > 1 ? Int(parts[1]) ?? 0 : 6)
                } else if d == "x" || d == "X", let v = value as? any BinaryInteger {
                    text = String(v, radix: 16, uppercase: d == "X")
                }
                let pad = String(repeating: zeros ? "0" : " ", count: Swift.max(0, width - text.count))
                out += text.hasPrefix("-") && zeros ? "-" + pad + text.dropFirst() : pad + text
                break
            }
        }
        self = out
    }

    private static func decimal(_ v: Double, places: Int) -> String {
        guard v.isFinite, abs(v) < 1e15 else { return "\(v)" }
        var scale = 1.0
        for _ in 0..<places { scale *= 10 }
        let n = Int64((abs(v) * scale).rounded(.toNearestOrEven)), unit = Int64(scale)
        let whole = (v.sign == .minus ? "-" : "") + String(n / unit)
        guard places > 0 else { return whole }
        let rest = String(n % unit)
        return whole + "." + String(repeating: "0", count: places - rest.count) + rest
    }

    public func trimmingCharacters(in set: CharacterSet) -> String {
        var s = Substring(self)
        while let f = s.first, f.isWhitespace { s.removeFirst() }
        while let l = s.last, l.isWhitespace { s.removeLast() }
        return String(s)
    }

    public func replacingOccurrences(of old: String, with new: String) -> String { replacing(old, with: new) }

    public func padding(toLength n: Int, withPad pad: String, startingAt: Int) -> String {
        var s = String(prefix(n))
        let p = Array(pad)
        var i = startingAt
        while s.count < n, !p.isEmpty { s.append(p[i % p.count]); i += 1 }
        return s
    }
}

// MARK: Objects, notifications, locks

public protocol NSObjectProtocol: AnyObject {}
open class NSObject: NSObjectProtocol { public init() {} }

public struct Notification {
    public struct Name: Hashable, Sendable {
        let raw: String
        public init(_ raw: String) { self.raw = raw }
    }
    public let name: Name
    public var object: Any?
}

public final class OperationQueue { public nonisolated(unsafe) static let main = OperationQueue() }

public final class NotificationCenter {
    public nonisolated(unsafe) static let `default` = NotificationCenter()
    private final class Token: NSObject {
        let name: Notification.Name
        let block: (Notification) -> Void
        init(_ n: Notification.Name, _ b: @escaping (Notification) -> Void) { name = n; block = b }
    }
    private var tokens: [Token] = []
    @discardableResult
    public func addObserver(forName name: Notification.Name, object: Any?, queue: OperationQueue?,
                            using block: @escaping (Notification) -> Void) -> NSObjectProtocol {
        let t = Token(name, block)
        tokens.append(t)
        return t
    }
    public func removeObserver(_ o: NSObjectProtocol) { tokens.removeAll { $0 === o } }
    public func post(name: Notification.Name) {
        for t in tokens where t.name == name { t.block(Notification(name: name)) }
    }
}

/// The page runs the game on one thread, so there is nothing to lock.
public final class NSLock: @unchecked Sendable {
    public init() {}
    public func lock() {}
    public func unlock() {}
}

public final class OSAllocatedUnfairLock {
    public init() {}
    public func withLock<R>(_ body: () throws -> R) rethrows -> R { try body() }
}
