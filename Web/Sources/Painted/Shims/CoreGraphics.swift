// A stand-in for Core Graphics, for games that paint their picture with it. What a game draws is written down as a list, which
// the page draws on a 2D canvas at the end of the frame (painted/render.js). Only what the games call is here.

@_extern(wasm, module: "env", name: "js_draw")
func js_draw(_ list: Int32, _ count: Int32, _: Int32, _: Int32, _: Int32, _: Int32, _: Int32, _: Int32, _ askForFiles: Int32)

public struct CGAffineTransform {}

// MARK: Colours

public struct CGColor: Sendable {
    let r: Float, g: Float, b: Float, a: Float
    public init(srgbRed r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha a: CGFloat) {
        self.r = Float(r); self.g = Float(g); self.b = Float(b); self.a = Float(a)
    }
    public init(gray v: CGFloat, alpha a: CGFloat) { self.init(srgbRed: v, green: v, blue: v, alpha: a) }
    public static let black = CGColor(gray: 0, alpha: 1)
    public static let white = CGColor(gray: 1, alpha: 1)
}

public struct NSColor: Sendable {
    public let cgColor: CGColor
    public init?(cgColor: CGColor) { self.cgColor = cgColor }
    public init(calibratedRed r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha a: CGFloat) {
        cgColor = CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }
    public func withAlphaComponent(_ a: CGFloat) -> NSColor {
        NSColor(calibratedRed: CGFloat(cgColor.r), green: CGFloat(cgColor.g), blue: CGFloat(cgColor.b), alpha: a)
    }
    public static let white = NSColor(calibratedRed: 1, green: 1, blue: 1, alpha: 1)
    public static let black = NSColor(calibratedRed: 0, green: 0, blue: 0, alpha: 1)
}

// MARK: Pictures

public final class CGColorSpace {
    public static let sRGB = "sRGB"
    public init?(name: String) {}
}
/// Pixels as red, green, blue and alpha, not multiplied by it, is the only kind there is.
public enum CGImageAlphaInfo: UInt32 { case last = 3 }
public struct CGBitmapInfo { public init(rawValue: UInt32) {} }
public enum CGColorRenderingIntent { case defaultIntent }
public final class CGDataProvider {
    let data: Bytes
    public init?(data: CFData) { self.data = data }
}

/// A picture's pixels, which the page copies the first time it draws them and forgets when they go.
final class Pixels {
    let id: Int32, count: Int, at: UnsafeMutableRawPointer
    nonisolated(unsafe) static var next: Int32 = 1
    nonisolated(unsafe) static var gone: [Int32] = []
    /// The latest of each size. Games hand over the same picture again and again, and it need only be sent once.
    nonisolated(unsafe) static var latest: [Int: Weak] = [:]
    struct Weak { weak var pixels: Pixels? }

    private init(_ b: [UInt8], _ n: Int) {
        id = Pixels.next
        Pixels.next += 1
        count = n
        at = .allocate(byteCount: n, alignment: 16)
        b.withUnsafeBytes { at.copyMemory(from: $0.baseAddress!, byteCount: n) }
    }
    deinit {
        at.deallocate()
        Pixels.gone.append(id)
    }
    static func of(_ b: [UInt8], _ w: Int, _ h: Int) -> Pixels {
        let n = w * h * 4, key = w << 16 | h
        if let p = latest[key]?.pixels, b.withUnsafeBytes({ memcmp($0.baseAddress!, p.at, n) }) == 0 { return p }
        let p = Pixels(b, n)
        latest[key] = Weak(pixels: p)
        return p
    }
}

public final class CGImage {
    public let width: Int, height: Int
    let pixels: Pixels
    public init?(width w: Int, height h: Int, bitsPerComponent: Int, bitsPerPixel: Int, bytesPerRow: Int, space: CGColorSpace,
                 bitmapInfo: CGBitmapInfo, provider: CGDataProvider, decode: UnsafePointer<CGFloat>?, shouldInterpolate: Bool,
                 intent: CGColorRenderingIntent) {
        guard bitsPerPixel == 32, bytesPerRow == w * 4, provider.data.count >= w * h * 4 else { return nil }
        width = w
        height = h
        pixels = Pixels.of(provider.data.bytes, w, h)
    }
}

// MARK: Shapes

public final class CGPath {
    let rect: CGRect, corner: CGFloat
    public init(roundedRect: CGRect, cornerWidth: CGFloat, cornerHeight: CGFloat, transform: UnsafePointer<CGAffineTransform>?) {
        rect = roundedRect
        corner = cornerWidth
    }
}

public enum CGLineCap: Int32 { case butt, round, square }
public enum CGInterpolationQuality: Int32 { case none, low, medium, high, `default` }

public final class CGContext {
    private var list: [Int32] = []
    /// Pictures drawn this frame, kept until the page has seen them.
    private var kept: [Pixels] = []
    /// Set by the game around each picture it draws, inside saveGState and restoreGState.
    public var interpolationQuality: CGInterpolationQuality = .default { didSet { put(10, interpolationQuality.rawValue) } }

    public init() {}

    // The numbers of the commands are those in painted/render.js.
    private func put(_ command: Int32, _ whole: Int32...) { list.append(command); list += whole }
    private func put(_ command: Int32, _ v: CGFloat...) {
        list.append(command)
        for x in v { list.append(Int32(bitPattern: Float(x).bitPattern)) }
    }
    private func put(_ command: Int32, _ c: CGColor) { put(command, CGFloat(c.r), CGFloat(c.g), CGFloat(c.b), CGFloat(c.a)) }

    /// A new frame, whose points are this many pixels of the canvas.
    public func begin(scaleX: CGFloat, scaleY: CGFloat) {
        list.removeAll(keepingCapacity: true)
        kept.removeAll(keepingCapacity: true)
        for f in WebFonts.all { list += [25] + f.forPage }
        put(0, scaleX, scaleY)
    }
    /// Has the page draw it.
    public func show() {
        for id in Pixels.gone { put(24, id) }
        Pixels.gone = []
        list.withUnsafeBytes { js_draw(wasmAddress($0.baseAddress), Int32(list.count), 0, 0, 0, 0, 0, 0, 0) }
    }

    public func saveGState() { list.append(1) }
    public func restoreGState() { list.append(2) }
    public func translateBy(x: CGFloat, y: CGFloat) { put(3, x, y) }
    public func scaleBy(x: CGFloat, y: CGFloat) { put(4, x, y) }

    public func setFillColor(_ c: CGColor) { put(6, c) }
    public func setStrokeColor(_ c: CGColor) { put(7, c) }
    public func setLineWidth(_ w: CGFloat) { put(8, w) }
    public func setLineCap(_ c: CGLineCap) { put(9, c.rawValue) }

    public func beginPath() { list.append(11) }
    public func move(to p: CGPoint) { put(12, p.x, p.y) }
    public func addLine(to p: CGPoint) { put(13, p.x, p.y) }
    public func addPath(_ p: CGPath) { put(15, p.rect.minX, p.rect.minY, p.rect.width, p.rect.height, p.corner) }
    public func fillPath() { list.append(18) }
    public func strokePath() { list.append(19) }
    public func fill(_ r: CGRect) { put(21, r.minX, r.minY, r.width, r.height) }
    public func clip(to r: CGRect) { put(20, r.minX, r.minY, r.width, r.height) }

    public func draw(_ i: CGImage, in r: CGRect) {
        kept.append(i.pixels)
        put(22, i.pixels.id, wasmAddress(i.pixels.at), Int32(i.width), Int32(i.height))
        for v in [r.minX, r.minY, r.width, r.height] { list.append(Int32(bitPattern: Float(v).bitPattern)) }
    }

    func text(_ s: String, _ font: NSFont, _ c: CGColor, x: CGFloat, baseline: CGFloat, flipped: Bool) {
        put(23, CGFloat(font.pointSize), x, baseline, flipped ? 1 : -1, CGFloat(c.r), CGFloat(c.g), CGFloat(c.b), CGFloat(c.a))
        list += [Int32(font.face.number), Int32(s.unicodeScalars.count)]
        for u in s.unicodeScalars { list.append(Int32(u.value)) }
    }
}

// MARK: Lettering, drawn large on the Mac by Sources/PaintedExporter and made smaller by the page

final class WebFonts {
    nonisolated(unsafe) static var all: [WebFonts] = []
    let number: Int, name: String
    /// As parts of the font's size.
    let advance: CGFloat, ascent: CGFloat, descent: CGFloat
    private let more: [Int32], offset: Int

    static func add(_ f: [String]) { all.append(WebFonts(f)) }
    /// M name advance ascent descent, then the size drawn, the cell's width and height, where in it a letter starts, how many
    /// cells in a row, the first character, how many, and where in the block.
    private init(_ f: [String]) {
        number = WebFonts.all.count
        name = f[1]
        advance = CGFloat(f[2])!
        ascent = CGFloat(f[3])!
        descent = CGFloat(f[4])!
        more = f[5..<13].map { Int32($0)! }
        offset = Int(f[13])!
    }
    var forPage: [Int32] {
        [Int32(number), wasmAddress(WebFiles.block + offset), Int32(bitPattern: Float(advance).bitPattern)] + more
    }
    static func named(_ n: String) -> WebFonts? { all.first { $0.name == n } }
}

public final class NSFont {
    public struct Weight: Sendable { let name: String; public static let regular = Weight(name: "Regular"), bold = Weight(name: "Bold") }
    let face: WebFonts
    public let pointSize: CGFloat
    private init(_ f: WebFonts, _ s: CGFloat) { face = f; pointSize = s }
    public init?(name: String, size: CGFloat) {
        guard let f = WebFonts.named(name) else { return nil }
        face = f
        pointSize = size
    }
    public static func monospacedSystemFont(ofSize s: CGFloat, weight: Weight) -> NSFont {
        guard let f = WebFonts.named("MonospacedSystem-" + weight.name) ?? WebFonts.all.first else { fatalError("no lettering: see FONTS in game.sh") }
        return NSFont(f, s)
    }
}

public final class NSAttributedString {
    public enum Key { case font, foregroundColor }
    public let string: String
    private let font: NSFont, color: NSColor
    public init(string: String, attributes: [Key: Any]) {
        self.string = string
        font = attributes[.font] as? NSFont ?? .monospacedSystemFont(ofSize: 12, weight: .regular)
        color = attributes[.foregroundColor] as? NSColor ?? .black
    }
    // The Mac sets lines a whole number of points high, with the baseline a whole number down.
    private var ascent: CGFloat { (font.face.ascent * font.pointSize).rounded() }
    public func size() -> CGSize {
        CGSize(width: CGFloat(string.count) * font.face.advance * font.pointSize, height: ascent + (font.face.descent * font.pointSize).rounded())
    }
    /// p is the top left corner in a flipped context, and the bottom left in any other.
    public func draw(at p: CGPoint) {
        guard let g = NSGraphicsContext.current else { return }
        let base = g.isFlipped ? p.y + ascent : p.y + size().height - ascent
        g.cgContext.text(string, font, color.cgColor, x: p.x, baseline: base, flipped: g.isFlipped)
    }
}

public final class NSGraphicsContext {
    public nonisolated(unsafe) static var current: NSGraphicsContext?
    private nonisolated(unsafe) static var saved: [NSGraphicsContext?] = []
    public let cgContext: CGContext, isFlipped: Bool
    public init(cgContext: CGContext, flipped: Bool) { self.cgContext = cgContext; isFlipped = flipped }
    public static func saveGraphicsState() { saved.append(current); current?.cgContext.saveGState() }
    public static func restoreGraphicsState() {
        current = saved.popLast() ?? nil
        current?.cgContext.restoreGState()
    }
}

// MARK: The clock

/// The page moves the clock on by each frame's time, so that a test can say how long a frame took.
public enum WebClock { public nonisolated(unsafe) static var now: Double = 1 }
public func CACurrentMediaTime() -> Double { WebClock.now }
