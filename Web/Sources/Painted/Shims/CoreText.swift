// Lettering, all made from letters drawn large on the Mac. What is drawn on the page the page makes smaller (FONTS in game.sh). What a
// game draws into its own memory is made smaller here (GLYPHS), in the same way: see painted/render.js.

final class WebFonts {
    nonisolated(unsafe) static var all: [WebFonts] = []
    let number: Int, name: String
    /// As parts of the font's size.
    let advance: CGFloat, ascent: CGFloat, descent: CGFloat
    private let more: [Int32], offset: Int
    /// Characters past the first run, and how wide each is.
    private var others: [(code: UInt32, advance: CGFloat)] = []

    static func add(_ f: [String]) { all.append(WebFonts(f)) }
    /// M name advance ascent descent, then the size drawn, the cell's width and height, where in it a letter starts, how many
    /// cells in a row, the first character, how many, where in the block, and any other characters as code:advance.
    private init(_ f: [String]) {
        number = WebFonts.all.count
        name = f[1]
        advance = CGFloat(f[2])!
        ascent = CGFloat(f[3])!
        descent = CGFloat(f[4])!
        more = f[5..<13].map { Int32($0)! }
        offset = Int(f[13])!
        others = f[14...].map { let p = $0.split(separator: ":"); return (UInt32(p[0])!, CGFloat(String(p[1]))!) }
    }
    /// How much closer or further apart some pairs of letters sit, for a font whose letters have widths of their own.
    private var pairs: [UInt64: CGFloat] = [:]
    /// K name, then the pairs as code-code:distance.
    static func addPairs(_ f: [String]) {
        all.first { $0.name == f[1] }?.pairs = Dictionary(uniqueKeysWithValues: f[2...].map {
            let p = $0.split(separator: ":"), c = p[0].split(separator: "-").map { UInt64($0)! }
            return (c[0] << 21 | c[1], CGFloat(String(p[1]))!)
        })
    }
    /// The parts of a line whose letters are all at their usual distances, and where each starts, as a part of the font's size.
    func parts(_ s: String) -> [(letters: [UInt32], at: CGFloat)] {
        guard !pairs.isEmpty else { return [(s.unicodeScalars.map(\.value), 0)] }
        var out: [(letters: [UInt32], at: CGFloat)] = [], x = 0.0, last: UInt32 = 0
        for u in s.unicodeScalars {
            let closer = pairs[UInt64(last) << 21 | UInt64(u.value)]
            x += closer ?? 0
            if closer != nil || out.isEmpty { out.append(([], x)) }
            out[out.count - 1].letters.append(u.value)
            x += widths[u.value] ?? advance
            last = u.value
        }
        return out
    }
    private lazy var widths = Dictionary(others.map { ($0.code, $0.advance) }, uniquingKeysWith: { a, _ in a })
    var forPage: [Int32] {
        [Int32(number), wasmAddress(WebFiles.block + offset), Int32(bitPattern: Float(advance).bitPattern)] + more + [Int32(others.count)]
            + others.flatMap { [Int32($0.code), Int32(bitPattern: Float($0.advance).bitPattern)] }
    }
    func width(_ s: String) -> CGFloat {
        if !pairs.isEmpty {
            guard let last = parts(s).last else { return 0 }
            return last.letters.reduce(last.at) { $0 + (widths[$1] ?? advance) }
        }
        return others.isEmpty ? CGFloat(s.unicodeScalars.count) * advance : s.unicodeScalars.reduce(0) { t, u in t + (others.first { $0.code == u.value }?.advance ?? advance) }
    }
    static func named(_ n: String) -> WebFonts? { all.first { $0.name == n } }

    private var inked: [UInt32: (CGFloat, CGFloat)?] = [:]
    /// Where one letter's ink starts and ends, as parts of the font's size from where the letter starts. A space has none.
    private func ink(_ u: UInt32) -> (CGFloat, CGFloat)? {
        if let known = inked[u] { return known }
        let em = Int(more[0]), w = Int(more[1]), h = Int(more[2]), left = Int(more[3]), columns = Int(more[5]), first = UInt32(more[6]), usual = UInt32(more[7])
        let n = u >= first && u < first + usual ? Int(u - first) : others.firstIndex { $0.code == u }.map { $0 + Int(usual) } ?? 0
        let p = (WebFiles.block + offset).assumingMemoryBound(to: UInt8.self) + n / columns * h * w * columns + n % columns * w
        let has = (0..<w).filter { x in (0..<h).contains { p[$0 * w * columns + x] > 127 } }
        let found = has.isEmpty ? nil : (CGFloat(has.first! - left) / CGFloat(em), CGFloat(has.last! + 1 - left) / CGFloat(em))
        inked[u] = .some(found)
        return found
    }
    /// The same for a whole line.
    func ink(_ s: String) -> (left: CGFloat, right: CGFloat)? {
        var x = 0.0, l: CGFloat?, r = 0.0
        for u in s.unicodeScalars {
            if let i = ink(u.value) { l = l ?? x + i.0; r = x + i.1 }
            x += width(String(u))
        }
        return l.map { ($0, r) }
    }
}

public final class NSFont {
    public struct Weight: Sendable { let name: String; public static let regular = Weight(name: "Regular"), semibold = Weight(name: "Semibold"), bold = Weight(name: "Bold") }
    let name: String
    public let pointSize: CGFloat
    private let onPage: WebFonts?
    var face: WebFonts { onPage ?? { fatalError("no lettering \(name): see FONTS in game.sh") }() }
    fileprivate init(_ n: String, _ f: WebFonts?, _ s: CGFloat) { name = n; onPage = f; pointSize = s }
    public init?(name: String, size: CGFloat) {
        guard let f = WebFonts.named(name) else { return nil }
        self.name = name
        onPage = f
        pointSize = size
    }
    public static func monospacedSystemFont(ofSize s: CGFloat, weight: Weight) -> NSFont {
        let n = "MonospacedSystem-" + weight.name
        return NSFont(n, WebFonts.named(n) ?? WebFonts.all.first, s)
    }
    /// Letters with widths of their own, which differ from size to size, so each size is a font by itself: see FONTS in game.sh.
    public static func monospacedDigitSystemFont(ofSize s: CGFloat, weight: Weight) -> NSFont {
        let n = "MonospacedDigitSystem-\(weight.name)@\(Int(s))"
        return NSFont(n, WebFonts.named(n), s)
    }
    public static func systemFont(ofSize s: CGFloat, weight: Weight) -> NSFont { monospacedDigitSystemFont(ofSize: s, weight: weight) }
}
public typealias CTFont = NSFont
public func CTFontCreateWithName(_ n: CFString, _ size: CGFloat, _: UnsafePointer<CGAffineTransform>?) -> CTFont { NSFont(n, WebFonts.named(n), size) }

public func CTFontGetAscent(_ f: CTFont) -> CGFloat { f.face.ascent * f.pointSize }
public func CTFontGetDescent(_ f: CTFont) -> CGFloat { f.face.descent * f.pointSize }

public let kCTFontAttributeName: CFString = "NSFont"
public let kCTForegroundColorAttributeName: CFString = "CTForegroundColor"
public let kCTForegroundColorFromContextAttributeName: CFString = "CTForegroundColorFromContext"
public let kCFBooleanTrue: Bool? = true

public enum NSTextAlignment: Sendable { case left, right, center }
public final class NSMutableParagraphStyle { public var alignment = NSTextAlignment.left; public init() {} }

public final class NSAttributedString {
    public struct Key: Hashable, Sendable {
        let name: String
        public init(_ n: String) { name = n }
        public static let font = Key(kCTFontAttributeName), foregroundColor = Key("NSColor"), paragraphStyle = Key("NSParagraphStyle")
    }
    public let string: String
    let font: NSFont, color: CGColor, hasColor: Bool
    private let alignment: NSTextAlignment
    public init(string: String, attributes: [Key: Any]) {
        self.string = string
        font = attributes[.font] as? NSFont ?? .monospacedSystemFont(ofSize: 12, weight: .regular)
        let given = (attributes[.foregroundColor] as? NSColor)?.cgColor ?? attributes[Key(kCTForegroundColorAttributeName)] as? CGColor
        color = given ?? .black
        hasColor = given != nil
        alignment = (attributes[.paragraphStyle] as? NSMutableParagraphStyle)?.alignment ?? .left
    }
    // The Mac sets lines a whole number of points high, with the baseline a whole number down.
    private var ascent: CGFloat { (font.face.ascent * font.pointSize).rounded() + extra }
    private var descent: CGFloat { (font.face.descent * font.pointSize).rounded() }
    /// It puts a fifth more room above a line of Palatino.
    private var extra: CGFloat { font.name.hasPrefix("Palatino") ? (((font.face.ascent * font.pointSize).rounded() + descent) / 5).rounded() : 0 }
    public func size() -> CGSize { CGSize(width: font.face.width(string) * font.pointSize, height: ascent + descent) }
    /// One line, from the top of a box, in a context that isn't flipped.
    public func draw(in r: CGRect) {
        let spare = r.width - size().width
        NSGraphicsContext.current?.cgContext.text(string, font, color, x: r.minX + (alignment == .left ? 0 : alignment == .center ? spare / 2 : spare), baseline: r.maxY - ascent)
    }
    /// p is the top left corner in a flipped context, and the bottom left in any other.
    public func draw(at p: CGPoint) {
        guard let g = NSGraphicsContext.current else { return }
        g.cgContext.text(string, font, color, x: p.x, baseline: g.isFlipped ? p.y + ascent : p.y + size().height - ascent)
    }
}
extension String {
    public func size(withAttributes a: [NSAttributedString.Key: Any]) -> CGSize { NSAttributedString(string: self, attributes: a).size() }
}

public func CFAttributedStringCreate(_: Int?, _ s: CFString, _ a: CFDictionary) -> NSAttributedString? {
    NSAttributedString(string: s, attributes: Dictionary(uniqueKeysWithValues: a.map { (NSAttributedString.Key($0.key), $0.value) }))
}
public typealias CTLine = NSAttributedString
public func CTLineCreateWithAttributedString(_ s: NSAttributedString) -> CTLine { s }
@discardableResult
public func CTLineGetTypographicBounds(_ l: CTLine, _ ascent: UnsafeMutablePointer<CGFloat>?, _ descent: UnsafeMutablePointer<CGFloat>?,
                                       _ leading: UnsafeMutablePointer<CGFloat>?) -> Double {
    let size = l.font.pointSize
    if let g = WebGlyphs.named(l.font.name, size) {
        ascent?.pointee = g.ascent
        descent?.pointee = g.descent
        leading?.pointee = 0
        return g.width(l.string)
    }
    ascent?.pointee = l.font.face.ascent * size
    descent?.pointee = l.font.face.descent * size
    leading?.pointee = 0
    return l.font.face.width(l.string) * size
}
public func CTLineDraw(_ l: CTLine, _ c: CGContext) {
    c.text(l.string, l.font, l.color, x: c.textPosition.x, baseline: c.textPosition.y, own: l.hasColor)
}

/// A font whose letters have widths of their own, for a game's own memory.
final class WebGlyphs {
    nonisolated(unsafe) static var all: [String: WebGlyphs] = [:]
    private let ascent: CGFloat, descent: CGFloat, em: CGFloat, w: Int, h: Int, left: Int, base: Int, columns: Int
    private let cell: [UInt32: Int], advances: [CGFloat], kerns: [Int: CGFloat], cover: UnsafePointer<UInt8>, whole: Int
    /// How much of the thicker letters to mix in, for each size and each of five shades of ink, dark to bright.
    private let mixes: [CGFloat: [Float]]

    static func named(_ n: String, _ size: CGFloat) -> (ascent: CGFloat, descent: CGFloat, width: (String) -> CGFloat)? {
        all[n].map { g in (g.ascent * size, g.descent * size, { g.places($0).width * size }) }
    }
    /// G name ascent descent, the size drawn, the cell's width and height, where in it a letter starts, how many cells in a row, where in
    /// the block, the characters, and the mixes as size:five,numbers. In the block are the advances, how many pairs sit closer or further
    /// apart than those, the pairs, and the letters, plain and then thicker.
    static func add(_ f: [String]) { all[f[1]] = WebGlyphs(f) }
    private init(_ f: [String]) {
        ascent = CGFloat(f[2])!; descent = CGFloat(f[3])!; em = CGFloat(f[4])!
        w = Int(f[5])!; h = Int(f[6])!; left = Int(f[7])!; base = Int(f[8])!; columns = Int(f[9])!
        let p = UnsafeRawPointer(WebFiles.block + Int(f[10])!), codes = f[11].split(separator: ",").map { UInt32($0)! }, n = codes.count
        cell = Dictionary(uniqueKeysWithValues: codes.enumerated().map { ($1, $0) })
        mixes = Dictionary(uniqueKeysWithValues: f[12...].map { let m = $0.split(separator: ":"); return (CGFloat(String(m[0]))!, m[1].split(separator: ",").map { Float($0)! }) })
        let v = p.assumingMemoryBound(to: Double.self), pairs = Int(v[n])
        advances = (0..<n).map { v[$0] }
        kerns = Dictionary(uniqueKeysWithValues: (0..<pairs).map { (Int(v[n + 1 + $0 * 2]), v[n + 2 + $0 * 2]) })
        cover = (p + (n + 1 + pairs * 2) * 8).assumingMemoryBound(to: UInt8.self)
        whole = w * columns * h * ((n + columns - 1) / columns)
    }
    private func places(_ s: String) -> (at: [(Int, CGFloat)], width: CGFloat) {
        var x = 0.0, last = -1, out: [(Int, CGFloat)] = []
        for u in s.unicodeScalars {
            let i = cell[u.value] ?? cell[63] ?? 0
            if last >= 0 { x += kerns[last * advances.count + i] ?? 0 }
            out.append((i, x))
            x += advances[i]
            last = i
        }
        return (out, x)
    }

    /// How much of each of n source pixels goes into each small one: s is the scale, and at is where the source starts.
    private func shares(_ n: Int, _ s: CGFloat, _ at: CGFloat) -> [(Int, [(Int, Float)])] {
        let wide = max(1, 1 / s)
        return (Int(at.rounded(.down))..<Int((at + CGFloat(n) * s).rounded(.up))).map { d in
            let middle = (CGFloat(d) + 0.5 - at) / s, a = middle - wide / 2, b = middle + wide / 2
            let from = max(0, Int(a.rounded(.down))), to = min(n, Int(b.rounded(.up)))
            return (d, from < to ? (from..<to).map { ($0, Float((min(b, CGFloat($0 + 1)) - max(a, CGFloat($0))) / wide)) } : [])
        }
    }

    /// Into premultiplied red, green, blue and alpha, top row first.
    static func draw(_ s: String, _ font: NSFont, _ c: CGColor, into out: UnsafeMutablePointer<UInt8>, _ width: Int, _ height: Int, x: CGFloat, baseline: CGFloat,
                     smooth: Bool) {
        guard let g = all[font.name], let mixes = g.mixes[font.pointSize] else { fatalError("no lettering \(font.name) at \(font.pointSize): see GLYPHS in game.sh") }
        func line(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4) }
        let light = 0.2126 * line(c.r) + 0.7152 * line(c.g) + 0.0722 * line(c.b), more = smooth ? mixes[[0.1, 0.38, 0.55, 0.86].filter { light > $0 }.count] : 0
        let k = font.pointSize / g.em, rows = g.shares(g.h, k, CGFloat(height) - (baseline + 0.01).rounded(.down) - CGFloat(g.base) * k), W = g.w * g.columns
        var total = [Float](repeating: 0, count: width * height), column = [Float](repeating: 0, count: g.h)
        for (i, px) in g.places(s).at where i > 0 {
            let start = ((x + px * font.pointSize) * 4).rounded() / 4, from = i % g.columns * g.w + i / g.columns * g.h * W
            for (d, parts) in g.shares(g.w, k, start - CGFloat(g.left) * k) where d >= 0 && d < width && !parts.isEmpty {
                for y in 0..<g.h {
                    var v: Float = 0
                    for (i, share) in parts { let p = from + y * W + i; v += share * (Float(g.cover[p]) * (1 - more) + Float(g.cover[p + g.whole]) * more) }
                    column[y] = v
                }
                for (r, parts) in rows where r >= 0 && r < height {
                    var v: Float = 0
                    for (i, share) in parts { v += share * column[i] }
                    if v > 0 { total[r * width + d] = min(total[r * width + d] + v, 255) }
                }
            }
        }
        let ink = [c.r, c.g, c.b]
        for (i, v) in total.enumerated() where v >= 0.5 {
            let under = 1 - v / 255        // how much shows of what is there already
            for n in 0..<3 { out[i * 4 + n] = UInt8(min((ink[n] * v + Float(out[i * 4 + n]) * under).rounded(), 255)) }
            out[i * 4 + 3] = UInt8((v + Float(out[i * 4 + 3]) * under).rounded())
        }
    }
}
