// The files a painted game reads, all in one block that the page loads as the game's artwork, what it reads them with, and what it
// keeps files of its own with.

/// The block, and where each file is in it; and the pictures the page has unpacked.
public enum WebFiles {
    nonisolated(unsafe) static var block = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 16)
    nonisolated(unsafe) static var index: [String: (at: Int, count: Int)] = [:]
    nonisolated(unsafe) static var pictures: [String: CGImage] = [:]
    /// Their numbers start here, clear of the ones a game makes.
    private static let firstPicture: Int32 = 1 << 24

    /// Reads atlas.txt, as Sources/PaintedExporter wrote it, and asks the page for the block.
    public static func open(_ text: String) {
        setenv("HOME", "/saves", 1)
        let lines = text.split(separator: "\n").map { $0.split(separator: " ").map(String.init) }
        guard let s = lines.first(where: { $0[0] == "S" }) else { return }
        let size = Int(s[1])! * Int(s[2])! * 4
        block = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        js_draw(wasmAddress(block), Int32(size), 0, 0, 0, 0, 0, 0, 1)
        for f in lines {
            switch f[0] {
            case "F": index[f[3...].joined(separator: " ")] = (Int(f[1])!, Int(f[2])!)
            case "M": WebFonts.add(f)
            case "K": WebFonts.addPairs(f)
            case "G": WebGlyphs.add(f)
            case "I":
                let w = Int(f[1])!, h = Int(f[2])!
                pictures[f[3...].joined(separator: " ")] = CGImage(nil, id: firstPicture + Int32(pictures.count), whole: (w, h), width: w, height: h)
            default: break
            }
        }
    }
    /// A path as the lists have it: from the game's folder, or from its bundle.
    static func name(_ path: String) -> String { path.hasPrefix(Bundle.folder + "/") ? String(path.dropFirst(Bundle.folder.count + 1)) : path }
}

public final class Bundle {
    public nonisolated(unsafe) static let main = Bundle()
    static let folder = "/bundle"
    public var resourceURL: URL? { URL(fileURLWithPath: Bundle.folder) }
    public var executableURL: URL? { nil }
}
extension URL {
    public func resolvingSymlinksInPath() -> URL { self }
    public var lastPathComponent: String { path.split(separator: "/").last.map(String.init) ?? "" }
    public func deletingPathExtension() -> URL {
        guard let dot = path.lastIndex(of: "."), !path[dot...].contains("/") else { return self }
        return URL(fileURLWithPath: String(path[..<dot]))
    }
    public func appendingPathExtension(_ e: String) -> URL { URL(fileURLWithPath: path + "." + e) }
}

/// Foundation's Data, which web.sh renames in painted games: the Data in Storage.swift is only text.
public struct Bytes: Sequence {
    private(set) var bytes: [UInt8]
    public var count: Int { bytes.count }
    public init() { bytes = [] }
    public init(capacity n: Int) { bytes = []; bytes.reserveCapacity(n) }
    public mutating func append<S: Sequence>(contentsOf s: S) where S.Element == UInt8 { bytes.append(contentsOf: s) }
    /// One of the game's files, or one it has saved, which the browser keeps as text: a mark, then a character for each byte.
    public init(contentsOf u: URL) throws {
        if let f = WebFiles.index[WebFiles.name(u.path)] {
            bytes = [UInt8](UnsafeRawBufferPointer(start: WebFiles.block + f.at, count: f.count))
        } else if let s = WebStore.load(u.path) {
            bytes = s.unicodeScalars.first == "\u{1}" ? s.unicodeScalars.dropFirst().map { UInt8(truncatingIfNeeded: $0.value) } : [UInt8](s.utf8)
        } else { throw WebFileError() }
    }
    public init<S: Sequence>(_ s: S) where S.Element == UInt8 { bytes = [UInt8](s) }
    public init?(base64Encoded s: String) {
        var hold: UInt32 = 0, held = 0
        bytes = []
        bytes.reserveCapacity(s.utf8.count / 4 * 3)
        for c in s.utf8 where c != 61 {        // =
            let six: UInt8
            switch c {
            case 65...90: six = c - 65
            case 97...122: six = c - 71
            case 48...57: six = c + 4
            case 43: six = 62
            case 47: six = 63
            default: return nil
            }
            hold = hold << 6 | UInt32(six)
            held += 6
            if held >= 8 { held -= 8; bytes.append(UInt8(truncatingIfNeeded: hold >> UInt32(held))) }
        }
    }
    public init<T>(buffer: UnsafeBufferPointer<T>) { bytes = [UInt8](UnsafeRawBufferPointer(buffer)) }
    public func makeIterator() -> IndexingIterator<[UInt8]> { bytes.makeIterator() }
    public func prefix(_ n: Int) -> Bytes { Bytes(bytes.prefix(n)) }
    public static func == (a: Bytes, b: Bytes) -> Bool { a.bytes == b.bytes }
    public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R { try bytes.withUnsafeBytes(body) }
    public enum WritingOptions { case atomic }
    public func write(to u: URL, options: WritingOptions = .atomic) throws {
        var s = String.UnicodeScalarView("\u{1}".unicodeScalars)
        for b in bytes { s.append(UnicodeScalar(b)) }
        WebStore.save(u.path, String(s))
    }
}
public typealias CFData = Bytes

extension JSONDecoder {
    public func decode<T: Decodable>(_ t: T.Type, from b: Bytes) throws -> T { try decode(t, from: Data(text: String(decoding: b.bytes, as: UTF8.self))) }
}

public final class NSNumber {
    public let doubleValue: Double
    public var intValue: Int { Int(doubleValue) }
    public var int64Value: Int64 { Int64(doubleValue) }
    public init(value: Double) { doubleValue = value }
    public init(value: Int) { doubleValue = Double(value) }
    convenience init(_ v: Int) { self.init(value: v) }
}
/// Lists, dictionaries, numbers and text from JSON, quickly: a game may read hundreds of thousands of numbers.
public enum JSONSerialization {
    public static func jsonObject(with d: Bytes) throws -> Any {
        try (d.bytes + [0]).withUnsafeBufferPointer { b in
            var i = 0
            func space() { while b[i] == 32 || (9...13).contains(b[i]) { i += 1 } }
            func eat(_ c: UInt8) -> Bool { space(); if b[i] == c { i += 1; return true }; return false }
            func text() throws -> String {
                guard eat(34) else { throw WebFileError() }
                var s: [UInt8] = []
                func four() throws -> UInt32 {
                    var n: UInt32 = 0
                    for _ in 0..<4 {
                        guard let d = Character(UnicodeScalar(b[i])).hexDigitValue else { throw WebFileError() }
                        n = n << 4 | UInt32(d)
                        i += 1
                    }
                    return n
                }
                while b[i] != 34 {
                    if b[i] == 0 { throw WebFileError() }
                    if b[i] != 92 { s.append(b[i]); i += 1; continue }
                    i += 2
                    switch b[i - 1] {
                    case 34, 47, 92: s.append(b[i - 1])
                    case 98: s.append(8)
                    case 102: s.append(12)
                    case 110: s.append(10)
                    case 114: s.append(13)
                    case 116: s.append(9)
                    case 117:
                        var n = try four()
                        if (0xD800..<0xDC00).contains(n), b[i] == 92, b[i + 1] == 117 { i += 2; n = 0x10000 + (n - 0xD800) << 10 + (try four() &- 0xDC00) }
                        s += Array(String(Character(UnicodeScalar(n) ?? "\u{FFFD}")).utf8)
                    default: throw WebFileError()
                    }
                }
                i += 1
                return String(decoding: s, as: UTF8.self)
            }
            func number() throws -> NSNumber {
                let start = i, minus = b[i] == 45
                var whole = 0.0, digits = 0, places = 0, exact = true
                if minus { i += 1 }
                while (48...57).contains(b[i]) { whole = whole * 10 + Double(b[i] - 48); digits += 1; i += 1 }
                if b[i] == 46 { i += 1; while (48...57).contains(b[i]) { whole = whole * 10 + Double(b[i] - 48); digits += 1; places += 1; i += 1 } }
                if b[i] == 69 || b[i] == 101 { exact = false; i += 1; while (48...57).contains(b[i]) || b[i] == 43 || b[i] == 45 { i += 1 } }
                guard digits > 0 else { throw WebFileError() }
                if exact, digits <= 15 {        // both of these are exact, so what is left is rounded once
                    var tens = 1.0
                    for _ in 0..<places { tens *= 10 }
                    return NSNumber(value: (minus ? -whole : whole) / tens)
                }
                return NSNumber(value: Double(String(decoding: b[start..<i], as: UTF8.self)) ?? 0)
            }
            func value() throws -> Any {
                space()
                switch b[i] {
                case 123:
                    i += 1
                    var o: [String: Any] = [:]
                    if eat(125) { return o }
                    repeat { let k = try text(); guard eat(58) else { throw WebFileError() }; o[k] = try value() } while eat(44)
                    guard eat(125) else { throw WebFileError() }
                    return o
                case 91:
                    i += 1
                    var a: [Any] = []
                    if eat(93) { return a }
                    repeat { a.append(try value()) } while eat(44)
                    guard eat(93) else { throw WebFileError() }
                    return a
                case 34: return try text()
                case 116: i += 4; return true
                case 102: i += 5; return false
                case 110: i += 4; return Any?.none as Any
                default: return try number()
                }
            }
            return try value()
        }
    }
}
extension ObjCBool: ExpressibleByBooleanLiteral {
    public init(booleanLiteral: Bool) { self.init() }
    public var boolValue: Bool { false }
}
/// There are files but no folders, and nobody can add any.
extension FileManager {
    public enum FileAttributeKey { case size }
    public func fileExists(atPath p: String) -> Bool {
        let n = WebFiles.name(p)
        return WebFiles.index[n] != nil || WebFiles.pictures[n] != nil || WebStore.load(p) != nil
    }
    public func fileExists(atPath p: String, isDirectory: UnsafeMutablePointer<ObjCBool>?) -> Bool { fileExists(atPath: p) }
    public func contents(atPath p: String) -> Bytes? { try? Bytes(contentsOf: URL(fileURLWithPath: p)) }
    /// The text files saved in a folder: see String's write.
    public func contentsOfDirectory(atPath p: String) throws -> [String] {
        guard let names = WebStore.load(p + "/") else { throw WebFileError() }
        return names.split(separator: "\n").map(String.init)
    }
    public func attributesOfItem(atPath p: String) throws -> [FileAttributeKey: Any] { [.size: NSNumber(contents(atPath: p)?.count ?? 0)] }
    public func copyItem(at: URL, to: URL) throws { throw WebFileError() }
    public var currentDirectoryPath: String { "." }
}
/// Games write a file under another name, then give it its own.
public func rename(_ from: String, _ to: String) -> Int32 {
    guard let s = WebStore.load(from) else { return -1 }
    WebStore.save(to, s)
    WebStore.save(from, "")
    return 0
}

public enum StringEncoding { case ascii, utf8 }
extension String {
    public init?<S: Sequence>(bytes: S, encoding: StringEncoding) where S.Element == UInt8 {
        self.init(decoding: Array(bytes), as: UTF8.self)
    }
    public init?(data: Bytes, encoding: StringEncoding) { self.init(decoding: data.bytes, as: UTF8.self) }
    /// The browser's storage has no folders, so each keeps a list of what is in it, under its own name and a slash.
    public func write(to u: URL, atomically: Bool, encoding: StringEncoding) throws {
        WebStore.save(u.path, self)
        let folder = u.deletingLastPathComponent().path, names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        if !names.contains(u.lastPathComponent) { WebStore.save(folder + "/", (names + [u.lastPathComponent]).joined(separator: "\n")) }
    }
    public enum CompareOptions { case caseInsensitive }
    public func range(of s: String, options: CompareOptions) -> Range<String.Index>? { lowercased().firstRange(of: s.lowercased()) }
    public func trimmingCharacters(in set: WebCharacters) -> String {
        var s = Substring(self)
        while let f = s.first, set.characters.contains(f) { s.removeFirst() }
        while let l = s.last, set.characters.contains(l) { s.removeLast() }
        return String(s)
    }
}
extension Substring {
    public func trimmingCharacters(in set: CharacterSet) -> String { String(self).trimmingCharacters(in: set) }
}
/// What web.sh makes of CharacterSet(charactersIn:); the CharacterSet in Basics.swift has only two kinds of space.
public struct WebCharacters { let characters: String; public init(charactersIn c: String) { characters = c } }

// MARK: Unpacking what zlib packed

public enum compression_algorithm { case zlib }
public let COMPRESSION_ZLIB = compression_algorithm.zlib

/// Unpacks raw DEFLATE, as Apple's does, and returns how many bytes came out, or 0 if it is damaged.
public func compression_decode_buffer(_ out: UnsafeMutablePointer<UInt8>, _ room: Int, _ src: UnsafePointer<UInt8>, _ count: Int,
                                      _ scratch: UnsafeMutableRawPointer?, _: compression_algorithm) -> Int {
    var i = 0, hold: UInt32 = 0, held: UInt32 = 0, n = 0, bad = false

    func bits(_ want: UInt32) -> Int {
        while held < want {
            if i >= count { bad = true; return 0 }
            hold |= UInt32(src[i]) << held
            i += 1
            held += 8
        }
        let v = hold & ((1 << want) - 1)
        hold >>= want
        held -= want
        return Int(v)
    }
    /// How many codes there are of each length, and the symbols in the order of their codes.
    struct Codes {
        var counts = [Int](repeating: 0, count: 16), symbols: [Int]
        init(_ lengths: ArraySlice<Int>) {
            for l in lengths { counts[l] += 1 }
            counts[0] = 0
            var at = [Int](repeating: 0, count: 17)
            for l in 1...15 { at[l + 1] = at[l] + counts[l] }
            symbols = [Int](repeating: 0, count: lengths.count)
            for (s, l) in lengths.enumerated() where l > 0 { symbols[at[l]] = s; at[l] += 1 }
        }
    }
    func symbol(_ c: Codes) -> Int {
        var code = 0, first = 0, at = 0
        for l in 1...15 {
            code |= bits(1)
            let k = c.counts[l]
            if code - k < first { return bad ? 0 : c.symbols[at + code - first] }
            at += k
            first = (first + k) << 1
            code <<= 1
        }
        bad = true
        return 0
    }
    let lengthBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    let lengthMore: [UInt32] = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    let backBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145,
                    8193, 12289, 16385, 24577]
    let backMore: [UInt32] = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

    var last = false
    while !last, !bad {
        last = bits(1) == 1
        let kind = bits(2)
        if kind == 0 {
            hold = 0
            held = 0
            guard i + 4 <= count else { return 0 }
            let len = Int(src[i]) | Int(src[i + 1]) << 8
            i += 4
            guard i + len <= count, n + len <= room else { return 0 }
            (out + n).update(from: src + i, count: len)
            i += len
            n += len
            continue
        }
        let literals: Codes, backs: Codes
        if kind == 1 {
            let l = [Int](repeating: 8, count: 144) + [Int](repeating: 9, count: 112) + [Int](repeating: 7, count: 24) + [Int](repeating: 8, count: 8)
            literals = Codes(l[...])
            backs = Codes([Int](repeating: 5, count: 30)[...])
        } else if kind == 2 {
            let nl = bits(5) + 257, nb = bits(5) + 1, nc = bits(4) + 4
            var l = [Int](repeating: 0, count: 19)
            for k in 0..<nc { l[order[k]] = bits(3) }
            let small = Codes(l[...])
            l = []
            while l.count < nl + nb, !bad {
                let s = symbol(small)
                switch s {
                case 16:
                    guard let p = l.last else { return 0 }
                    l += [Int](repeating: p, count: bits(2) + 3)
                case 17: l += [Int](repeating: 0, count: bits(3) + 3)
                case 18: l += [Int](repeating: 0, count: bits(7) + 11)
                default: l.append(s)
                }
            }
            guard !bad, l.count == nl + nb else { return 0 }
            literals = Codes(l[..<nl])
            backs = Codes(l[nl...])
        } else { return 0 }
        while !bad {
            let s = symbol(literals)
            if s < 256 {
                guard n < room else { return 0 }
                out[n] = UInt8(s)
                n += 1
            } else if s == 256 { break } else {
                guard s < 286 else { return 0 }
                let len = lengthBase[s - 257] + bits(lengthMore[s - 257])
                let b = symbol(backs)
                guard b < 30 else { return 0 }
                let back = backBase[b] + bits(backMore[b])
                guard back <= n, n + len <= room else { return 0 }
                for _ in 0..<len { out[n] = out[n - back]; n += 1 }
            }
        }
    }
    return bad ? 0 : n
}

public func NSHomeDirectory() -> String { "/saves" }
