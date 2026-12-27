// Settings and files, kept in the browser's local storage.

public final class UserDefaults {
    public nonisolated(unsafe) static let standard = UserDefaults()
    private func key(_ k: String) -> String { "setting." + k }

    public func object(forKey k: String) -> Any? {
        guard let s = WebStore.load(key(k)), let tag = s.first else { return nil }
        let v = String(s.dropFirst(2))
        switch tag {
        case "i": return Int(v)
        case "d": return Double(v)
        case "b": return v == "1"
        default: return v
        }
    }
    public func string(forKey k: String) -> String? { object(forKey: k) as? String }
    public func integer(forKey k: String) -> Int { object(forKey: k) as? Int ?? 0 }
    public func double(forKey k: String) -> Double { object(forKey: k) as? Double ?? 0 }
    public func bool(forKey k: String) -> Bool { object(forKey: k) as? Bool ?? false }

    public func set(_ v: Int, forKey k: String) { WebStore.save(key(k), "i:\(v)") }
    public func set(_ v: Double, forKey k: String) { WebStore.save(key(k), "d:\(v)") }
    public func set(_ v: Bool, forKey k: String) { WebStore.save(key(k), v ? "b:1" : "b:0") }
    public func set(_ v: String, forKey k: String) { WebStore.save(key(k), "s:" + v) }
}

public struct URL: Equatable, Sendable {
    public let path: String
    public init(fileURLWithPath p: String) { path = p }
    public func appendingPathComponent(_ c: String, isDirectory: Bool = false) -> URL { URL(fileURLWithPath: path + "/" + c) }
    public func deletingLastPathComponent() -> URL {
        URL(fileURLWithPath: path.split(separator: "/").dropLast().map { "/" + $0 }.joined())
    }
}

public final class FileManager {
    public enum Directory { case applicationSupportDirectory }
    public enum Domain { case userDomainMask }
    public nonisolated(unsafe) static let `default` = FileManager()
    public var temporaryDirectory: URL { URL(fileURLWithPath: "/tmp") }
    public func urls(for: Directory, in: Domain) -> [URL] { [URL(fileURLWithPath: "/saves")] }
    public func createDirectory(at: URL, withIntermediateDirectories: Bool) throws {}
}

public struct WebFileError: Error {}

public struct Data {
    public enum WritingOptions { case atomic }
    var text: String
    public init(contentsOf u: URL) throws {
        guard let s = WebStore.load(u.path) else { throw WebFileError() }
        text = s
    }
    init(text: String) { self.text = text }
    public func write(to u: URL, options: WritingOptions = .atomic) throws { WebStore.save(u.path, text) }
}

// MARK: JSON, enough for score tables

indirect enum JSON {
    case null, bool(Bool), int(Int), double(Double), string(String), array([JSON]), object([(String, JSON)])

    var text: String {
        switch self {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .int(let i): return "\(i)"
        case .double(let d): return "\(d)"
        case .string(let s): return JSON.quote(s)
        case .array(let a): return "[" + a.map(\.text).joined(separator: ",") + "]"
        case .object(let o): return "{" + o.map { JSON.quote($0.0) + ":" + $0.1.text }.joined(separator: ",") + "}"
        }
    }

    static func quote(_ s: String) -> String {
        var o = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": o += "\\\""
            case "\\": o += "\\\\"
            case _ where u.value < 32:
                let h = String(u.value, radix: 16)
                o += "\\u" + String(repeating: "0", count: 4 - h.count) + h
            default: o.unicodeScalars.append(u)
            }
        }
        return o + "\""
    }

    static func parse(_ s: String) throws -> JSON {
        var p = Parser(b: Array(s.utf8))
        let v = try p.value()
        p.space()
        guard p.i == p.b.count else { throw WebFileError() }
        return v
    }

    struct Parser {
        let b: [UInt8]
        var i = 0
        mutating func space() { while i < b.count, b[i] == 32 || (9...13).contains(b[i]) { i += 1 } }
        mutating func eat(_ c: Character) -> Bool {
            space()
            if i < b.count, b[i] == c.asciiValue! { i += 1; return true }
            return false
        }
        mutating func word(_ w: String) -> Bool {
            let u = Array(w.utf8)
            guard i + u.count <= b.count, Array(b[i..<i + u.count]) == u else { return false }
            i += u.count
            return true
        }
        mutating func value() throws -> JSON {
            space()
            guard i < b.count else { throw WebFileError() }
            switch Character(UnicodeScalar(b[i])) {
            case "{":
                i += 1
                var o: [(String, JSON)] = []
                if eat("}") { return .object(o) }
                repeat {
                    space()
                    let k = try string()
                    guard eat(":") else { throw WebFileError() }
                    o.append((k, try value()))
                } while eat(",")
                guard eat("}") else { throw WebFileError() }
                return .object(o)
            case "[":
                i += 1
                var a: [JSON] = []
                if eat("]") { return .array(a) }
                repeat { a.append(try value()) } while eat(",")
                guard eat("]") else { throw WebFileError() }
                return .array(a)
            case "\"": return .string(try string())
            case "t" where word("true"): return .bool(true)
            case "f" where word("false"): return .bool(false)
            case "n" where word("null"): return .null
            default:
                let start = i
                while i < b.count, (48...57).contains(b[i]) || [43, 45, 46, 69, 101].contains(b[i]) { i += 1 }
                let t = String(decoding: b[start..<i], as: UTF8.self)
                if let n = Int(t) { return .int(n) }
                if let d = Double(t) { return .double(d) }
                throw WebFileError()
            }
        }
        mutating func string() throws -> String {
            guard i < b.count, b[i] == 34 else { throw WebFileError() }
            i += 1
            var o: [UInt8] = []
            while i < b.count, b[i] != 34 {
                guard b[i] == 92 else { o.append(b[i]); i += 1; continue }
                guard i + 1 < b.count else { throw WebFileError() }
                switch b[i + 1] {
                case 110: o.append(10)
                case 116: o.append(9)
                case 114: o.append(13)
                case 117:
                    guard i + 6 <= b.count, let v = UInt32(String(decoding: b[i + 2..<i + 6], as: UTF8.self), radix: 16),
                          let u = UnicodeScalar(v) else { throw WebFileError() }
                    o += Array(String(Character(u)).utf8)
                    i += 4
                default: o.append(b[i + 1])
                }
                i += 2
            }
            guard i < b.count else { throw WebFileError() }
            i += 1
            return String(decoding: o, as: UTF8.self)
        }
    }
}

public final class JSONEncoder {
    public struct OutputFormatting: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let prettyPrinted = OutputFormatting(rawValue: 1)
        public static let sortedKeys = OutputFormatting(rawValue: 2)
    }
    public var outputFormatting: OutputFormatting = []
    public init() {}
    public func encode<T: Encodable>(_ v: T) throws -> Data { Data(text: try jsonValue(v).text) }
}

private func jsonValue<T: Encodable>(_ v: T) throws -> JSON {
    if let b = v as? Bool { return .bool(b) }
    if let i = v as? Int { return .int(i) }
    if let s = v as? String { return .string(s) }
    if let d = v as? Double { return .double(d) }
    let e = Enc()
    try v.encode(to: e)
    return e.result
}

private final class Enc: Encoder {
    var codingPath: [CodingKey] = []
    var userInfo: [CodingUserInfoKey: Any] = [:]
    var object: [(String, JSON)]?
    var list: [JSON]?
    var single: JSON = .null
    var result: JSON {
        if let object { return .object(object) }
        if let list { return .array(list) }
        return single
    }
    func container<K: CodingKey>(keyedBy: K.Type) -> KeyedEncodingContainer<K> {
        object = object ?? []
        return KeyedEncodingContainer(Keyed<K>(e: self))
    }
    func unkeyedContainer() -> UnkeyedEncodingContainer { list = list ?? []; return List(e: self) }
    func singleValueContainer() -> SingleValueEncodingContainer { One(e: self) }

    struct Keyed<Key: CodingKey>: KeyedEncodingContainerProtocol {
        let e: Enc
        var codingPath: [CodingKey] = []
        mutating func encodeNil(forKey k: Key) throws { e.object!.append((k.stringValue, .null)) }
        mutating func encode<T: Encodable>(_ v: T, forKey k: Key) throws { e.object!.append((k.stringValue, try jsonValue(v))) }
        mutating func nestedContainer<N: CodingKey>(keyedBy: N.Type, forKey: Key) -> KeyedEncodingContainer<N> { fatalError("nested JSON") }
        mutating func nestedUnkeyedContainer(forKey: Key) -> UnkeyedEncodingContainer { fatalError("nested JSON") }
        mutating func superEncoder() -> Encoder { e }
        mutating func superEncoder(forKey: Key) -> Encoder { e }
    }
    struct List: UnkeyedEncodingContainer {
        let e: Enc
        var codingPath: [CodingKey] = []
        var count: Int { e.list!.count }
        mutating func encodeNil() throws { e.list!.append(.null) }
        mutating func encode<T: Encodable>(_ v: T) throws { e.list!.append(try jsonValue(v)) }
        mutating func nestedContainer<N: CodingKey>(keyedBy: N.Type) -> KeyedEncodingContainer<N> { fatalError("nested JSON") }
        mutating func nestedUnkeyedContainer() -> UnkeyedEncodingContainer { fatalError("nested JSON") }
        mutating func superEncoder() -> Encoder { e }
    }
    struct One: SingleValueEncodingContainer {
        let e: Enc
        var codingPath: [CodingKey] = []
        mutating func encodeNil() throws { e.single = .null }
        mutating func encode<T: Encodable>(_ v: T) throws { e.single = try jsonValue(v) }
    }
}

public final class JSONDecoder {
    public init() {}
    public func decode<T: Decodable>(_ t: T.Type, from d: Data) throws -> T { try fromJSON(t, JSON.parse(d.text)) }
}

private func fromJSON<T: Decodable>(_ t: T.Type, _ j: JSON) throws -> T {
    switch j {
    case .bool(let b): if let v = b as? T { return v }
    case .int(let i):
        if let v = i as? T { return v }
        if let v = Double(i) as? T { return v }
    case .double(let d): if let v = d as? T { return v }
    case .string(let s): if let v = s as? T { return v }
    default: break
    }
    return try T(from: Dec(j))
}

private final class Dec: Decoder {
    var codingPath: [CodingKey] = []
    var userInfo: [CodingUserInfoKey: Any] = [:]
    let j: JSON
    init(_ j: JSON) { self.j = j }
    func container<K: CodingKey>(keyedBy: K.Type) throws -> KeyedDecodingContainer<K> {
        guard case .object(let o) = j else { throw WebFileError() }
        return KeyedDecodingContainer(Keyed<K>(o: o))
    }
    func unkeyedContainer() throws -> UnkeyedDecodingContainer {
        guard case .array(let a) = j else { throw WebFileError() }
        return List(a: a)
    }
    func singleValueContainer() throws -> SingleValueDecodingContainer { One(j: j) }

    struct Keyed<Key: CodingKey>: KeyedDecodingContainerProtocol {
        let o: [(String, JSON)]
        var codingPath: [CodingKey] = []
        var allKeys: [Key] { o.compactMap { Key(stringValue: $0.0) } }
        func contains(_ k: Key) -> Bool { o.contains { $0.0 == k.stringValue } }
        func find(_ k: Key) throws -> JSON {
            guard let v = o.first(where: { $0.0 == k.stringValue }) else { throw WebFileError() }
            return v.1
        }
        func decodeNil(forKey k: Key) throws -> Bool { if case .null = try find(k) { return true }; return false }
        func decode<T: Decodable>(_ t: T.Type, forKey k: Key) throws -> T { try fromJSON(t, find(k)) }
        func nestedContainer<N: CodingKey>(keyedBy: N.Type, forKey: Key) throws -> KeyedDecodingContainer<N> { throw WebFileError() }
        func nestedUnkeyedContainer(forKey: Key) throws -> UnkeyedDecodingContainer { throw WebFileError() }
        func superDecoder() throws -> Decoder { throw WebFileError() }
        func superDecoder(forKey: Key) throws -> Decoder { throw WebFileError() }
    }
    struct List: UnkeyedDecodingContainer {
        let a: [JSON]
        var codingPath: [CodingKey] = []
        var count: Int? { a.count }
        var currentIndex = 0
        var isAtEnd: Bool { currentIndex >= a.count }
        init(a: [JSON]) { self.a = a }
        mutating func take() throws -> JSON {
            guard !isAtEnd else { throw WebFileError() }
            currentIndex += 1
            return a[currentIndex - 1]
        }
        mutating func decodeNil() throws -> Bool {
            guard !isAtEnd else { throw WebFileError() }
            if case .null = a[currentIndex] { currentIndex += 1; return true }
            return false
        }
        mutating func decode<T: Decodable>(_ t: T.Type) throws -> T { try fromJSON(t, take()) }
        mutating func nestedContainer<N: CodingKey>(keyedBy: N.Type) throws -> KeyedDecodingContainer<N> { throw WebFileError() }
        mutating func nestedUnkeyedContainer() throws -> UnkeyedDecodingContainer { throw WebFileError() }
        mutating func superDecoder() throws -> Decoder { throw WebFileError() }
    }
    struct One: SingleValueDecodingContainer {
        let j: JSON
        var codingPath: [CodingKey] = []
        func decodeNil() -> Bool { if case .null = j { return true }; return false }
        func decode<T: Decodable>(_ t: T.Type) throws -> T { try fromJSON(t, j) }
    }
}
