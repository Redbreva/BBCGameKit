// The files a painted game reads, all in one block that the page loads as the game's artwork, and what it reads them with.

/// The block, and where each file is in it.
public enum WebFiles {
    nonisolated(unsafe) static var block = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 16)
    nonisolated(unsafe) static var index: [String: (at: Int, count: Int)] = [:]

    /// Reads atlas.txt, as Sources/PaintedExporter wrote it, and asks the page for the block.
    public static func open(_ text: String) {
        var size = 0
        for line in text.split(separator: "\n") {
            let f = line.split(separator: " ", maxSplits: 3).map(String.init)
            switch f[0] {
            case "S": size = Int(f[1])! * Int(f[2])! * 4
            case "F": index[f[3]] = (Int(f[1])!, Int(f[2])!)
            case "M": WebFonts.add(line.split(separator: " ").map(String.init))
            default: break
            }
        }
        block = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        js_draw(wasmAddress(block), Int32(size), 0, 0, 0, 0, 0, 0, 1)
    }
}

/// Foundation's Data, which web.sh renames in painted games: the Data in Storage.swift is only text.
public struct Bytes: Sequence {
    let bytes: [UInt8]
    public var count: Int { bytes.count }
    public init(contentsOf u: URL) throws {
        guard let f = WebFiles.index[u.path] else { throw WebFileError() }
        bytes = [UInt8](UnsafeRawBufferPointer(start: WebFiles.block + f.at, count: f.count))
    }
    public init<S: Sequence>(_ s: S) where S.Element == UInt8 { bytes = [UInt8](s) }
    public func makeIterator() -> IndexingIterator<[UInt8]> { bytes.makeIterator() }
}
public typealias CFData = Bytes

extension FileManager {
    public func fileExists(atPath p: String) -> Bool { WebFiles.index[p] != nil }
}

public enum StringEncoding { case ascii, utf8 }
extension String {
    public init?<S: Sequence>(bytes: S, encoding: StringEncoding) where S.Element == UInt8 {
        self.init(decoding: Array(bytes), as: UTF8.self)
    }
}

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
