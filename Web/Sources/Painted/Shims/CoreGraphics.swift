// A stand-in for Core Graphics, for games that paint their picture with it. What a game draws is written down as a list, which
// the page draws on a 2D canvas at the end of the frame (painted/render.js). Only what the games call is here.

@_extern(wasm, module: "env", name: "js_draw")
func js_draw(_ list: Int32, _ count: Int32, _: Int32, _: Int32, _: Int32, _: Int32, _: Int32, _: Int32, _ ask: Int32)

public typealias NSRect = CGRect
public typealias NSSize = CGSize
public typealias NSPoint = CGPoint
public typealias CFArray = [Any]
public typealias CFDictionary = [String: Any]
public typealias CFString = String
public typealias CFURL = URL
public typealias NSString = String

public struct CGVector: Equatable, Sendable {
    public var dx: CGFloat, dy: CGFloat
    public init(dx: CGFloat, dy: CGFloat) { self.dx = dx; self.dy = dy }
}

extension CGPoint {
    public init(x: Int, y: Int) { self.init(x: CGFloat(x), y: CGFloat(y)) }
}
extension CGRect {
    public init(x: Int, y: Int, width: Int, height: Int) { self.init(x: CGFloat(x), y: CGFloat(y), width: CGFloat(width), height: CGFloat(height)) }
    public func insetBy(dx: CGFloat, dy: CGFloat) -> CGRect { CGRect(x: minX + dx, y: minY + dy, width: width - 2 * dx, height: height - 2 * dy) }
    public func offsetBy(dx: CGFloat, dy: CGFloat) -> CGRect { CGRect(x: minX + dx, y: minY + dy, width: width, height: height) }
    public func union(_ r: CGRect) -> CGRect {
        let x = min(minX, r.minX), y = min(minY, r.minY)
        return CGRect(x: x, y: y, width: max(maxX, r.maxX) - x, height: max(maxY, r.maxY) - y)
    }
}

/// x' = ax + cy + tx, y' = bx + dy + ty
public struct CGAffineTransform: Equatable, Sendable {
    public var a = 1.0, b = 0.0, c = 0.0, d = 1.0, tx = 0.0, ty = 0.0
    public init() {}
    public init(scaleX: CGFloat, y: CGFloat) { a = scaleX; d = y }
    public static let identity = CGAffineTransform()
    func translated(_ x: CGFloat, _ y: CGFloat) -> CGAffineTransform {
        var t = self
        t.tx += a * x + c * y
        t.ty += b * x + d * y
        return t
    }
    func scaled(_ x: CGFloat, _ y: CGFloat) -> CGAffineTransform {
        var t = self
        t.a *= x; t.b *= x; t.c *= y; t.d *= y
        return t
    }
    func rotated(_ r: CGFloat) -> CGAffineTransform {
        let (s, k) = (sin(r), cos(r))
        var t = self
        t.a = a * k + c * s; t.b = b * k + d * s
        t.c = c * k - a * s; t.d = d * k - b * s
        return t
    }
    func applied(_ p: CGPoint) -> CGPoint { CGPoint(x: a * p.x + c * p.y + tx, y: b * p.x + d * p.y + ty) }
}

// MARK: Colours

public struct CGColor: Equatable, Sendable {
    let r: Float, g: Float, b: Float, a: Float
    public init(srgbRed r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha a: CGFloat) {
        self.r = Float(r); self.g = Float(g); self.b = Float(b); self.a = Float(a)
    }
    /// Apple's Generic RGB, as on a Mac: its gamma is 1.8, and its red, green and blue are not quite sRGB's.
    public init(red r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha a: CGFloat) {
        let (x, y, z) = (pow(r, 1.8), pow(g, 1.8), pow(b, 1.8))
        func s(_ l: CGFloat) -> CGFloat { l <= 0.0031308 ? max(0, l * 12.92) : min(1, 1.055 * pow(l, 1 / 2.4) - 0.055) }
        self.init(srgbRed: s(1.02524 * x - 0.02655 * y + 0.0013 * z), green: s(0.0194 * x + 0.94801 * y + 0.03259 * z),
                  blue: s(1.0032 * z - 0.00176 * x - 0.00143 * y), alpha: a)
    }
    public init(gray v: CGFloat, alpha a: CGFloat) { self.init(red: v, green: v, blue: v, alpha: a) }
    public func copy(alpha: CGFloat) -> CGColor? { CGColor(srgbRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: alpha) }
    public static let black = CGColor(gray: 0, alpha: 1)
    public static let white = CGColor(gray: 1, alpha: 1)
}

public struct NSColor: Equatable, Sendable {
    public let cgColor: CGColor
    public init?(cgColor: CGColor) { self.cgColor = cgColor }
    public init(srgbRed r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha a: CGFloat) { cgColor = CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
    public init(calibratedRed r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha a: CGFloat) { cgColor = CGColor(red: r, green: g, blue: b, alpha: a) }
    public init(red r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha a: CGFloat) { self.init(srgbRed: r, green: g, blue: b, alpha: a) }
    public init(calibratedWhite w: CGFloat, alpha a: CGFloat) { cgColor = CGColor(gray: w, alpha: a) }
    public init(white w: CGFloat, alpha a: CGFloat) { self.init(srgbRed: w, green: w, blue: w, alpha: a) }
    public func withAlphaComponent(_ a: CGFloat) -> NSColor {
        NSColor(srgbRed: CGFloat(cgColor.r), green: CGFloat(cgColor.g), blue: CGFloat(cgColor.b), alpha: a)
    }
    public func blended(withFraction f: CGFloat, of o: NSColor) -> NSColor? {
        func mix(_ x: Float, _ y: Float) -> CGFloat { CGFloat(x) * (1 - f) + CGFloat(y) * f }
        let (p, q) = (cgColor, o.cgColor)
        return NSColor(srgbRed: mix(p.r, q.r), green: mix(p.g, q.g), blue: mix(p.b, q.b), alpha: mix(p.a, q.a))
    }
    public static let white = NSColor(white: 1, alpha: 1)
    public static let black = NSColor(white: 0, alpha: 1)
    public static let clear = NSColor(white: 0, alpha: 0)
    public static let systemOrange = NSColor(srgbRed: 1, green: 0.624, blue: 0.039, alpha: 1)
    public static let systemYellow = NSColor(srgbRed: 1, green: 0.839, blue: 0.039, alpha: 1)
    public static let systemGray = NSColor(srgbRed: 0.596, green: 0.596, blue: 0.616, alpha: 1)
    public static let systemGreen = NSColor(srgbRed: 0.188, green: 0.820, blue: 0.345, alpha: 1)
}

public struct CGGradient {
    /// Where, and red, green, blue and alpha.
    let stops: [CGFloat]
    public init?(colorsSpace: CGColorSpace?, colors: CFArray, locations: [CGFloat]) {
        stops = zip(locations, colors.compactMap { $0 as? CGColor }).flatMap { [$0, CGFloat($1.r), CGFloat($1.g), CGFloat($1.b), CGFloat($1.a)] }
    }
}
public struct CGGradientDrawingOptions: OptionSet, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let drawsBeforeStartLocation = CGGradientDrawingOptions(rawValue: 1)
    public static let drawsAfterEndLocation = CGGradientDrawingOptions(rawValue: 2)
}

// MARK: Pictures

public final class CGColorSpace {
    public static let sRGB = "sRGB"
    public init?(name: String) {}
}
public func CGColorSpaceCreateDeviceRGB() -> CGColorSpace { CGColorSpace(name: CGColorSpace.sRGB)! }
public enum CGImageAlphaInfo: UInt32 { case none, premultipliedLast, premultipliedFirst, last, first, noneSkipLast, noneSkipFirst }
public struct CGBitmapInfo: Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let byteOrder32Little = CGBitmapInfo(rawValue: 2 << 12)
    var alpha: CGImageAlphaInfo { CGImageAlphaInfo(rawValue: rawValue & 31) ?? .last }
    var little: Bool { rawValue & 0x7000 == CGBitmapInfo.byteOrder32Little.rawValue }
}
public enum CGColorRenderingIntent { case defaultIntent }
public final class CGDataProvider {
    let data: Bytes
    /// A picture the page already has, for one that came from Metal: its number, and what keeps it.
    let held: (id: Int32, by: Held)?
    public init?(data: CFData) { self.data = data; held = nil }
    init(_ id: Int32, heldBy h: Held) { data = Bytes(); held = (id, h) }
}

/// Something the page keeps for the game, and forgets when it goes.
public class Held {
    let id: Int32
    nonisolated(unsafe) static var next: Int32 = 1
    nonisolated(unsafe) static var gone: [Int32] = []
    init() {
        id = Held.next
        Held.next += 1
    }
    deinit { Held.gone.append(id) }
}

/// A picture's pixels, as red, green, blue and alpha, which the page copies the first time it draws them.
final class Pixels: Held {
    let at: UnsafeMutableRawPointer
    /// The latest of each size. Games hand over the same picture again and again, and it need only be sent once.
    nonisolated(unsafe) static var latest: [Int: Weak] = [:]
    struct Weak { weak var pixels: Pixels? }

    private init(_ p: UnsafeMutableRawPointer) { at = p }
    deinit { at.deallocate() }

    /// Whether n pixels are the same: many at a time, as the web's own memcmp goes byte by byte.
    private static func same(_ a: UnsafeMutableRawPointer, _ b: UnsafeMutableRawPointer, _ n: Int) -> Bool {
        let p = a.assumingMemoryBound(to: UInt32.self), q = b.assumingMemoryBound(to: UInt32.self)
        var i = 0
        while i < n {
            let end = min(i + 1024, n)
            var differs: UInt32 = 0
            while i < end { differs |= p[i] ^ q[i]; i += 1 }
            if differs != 0 { return false }
        }
        return true
    }

    static func of(_ b: [UInt8], _ w: Int, _ h: Int, _ info: CGBitmapInfo) -> Pixels {
        let n = w * h, key = w << 16 | h
        let new = UnsafeMutableRawPointer.allocate(byteCount: n * 4, alignment: 16), out = new.bindMemory(to: UInt32.self, capacity: n)
        b.withUnsafeBytes { raw in
            let p = raw.baseAddress!.assumingMemoryBound(to: UInt32.self)
            switch (info.alpha, info.little) {
            case (.noneSkipFirst, true): for i in 0..<n { let v = p[i]; out[i] = 0xFF00_0000 | v & 0xFF00 | (v & 0xFF) << 16 | (v >> 16) & 0xFF }
            case (.noneSkipLast, false): for i in 0..<n { out[i] = p[i] | 0xFF00_0000 }
            case (.premultipliedLast, false):        // the page wants colours that have not been multiplied by alpha
                for i in 0..<n {
                    let v = p[i], a = v >> 24
                    if a == 255 || a == 0 { out[i] = v; continue }
                    func whole(_ c: UInt32) -> UInt32 { min((c * 255 + a / 2) / a, 255) }
                    out[i] = a << 24 | whole(v >> 16 & 0xFF) << 16 | whole(v >> 8 & 0xFF) << 8 | whole(v & 0xFF)
                }
            case (.last, false): new.copyMemory(from: raw.baseAddress!, byteCount: n * 4)
            default: fatalError("no such pixels")
            }
        }
        if let p = latest[key]?.pixels, same(new, p.at, n) {
            new.deallocate()
            return p
        }
        let p = Pixels(new)
        latest[key] = Weak(pixels: p)
        return p
    }
}

public final class CGImage {
    public let width: Int, height: Int
    /// The whole picture this is some or all of: what keeps it, its number, where its pixels are, its size, and where in it this is.
    let held: Held?, id: Int32, at: Int32, whole: (w: Int, h: Int), corner: (x: Int, y: Int)

    init(_ held: Held?, id: Int32, at: Int32 = 0, whole: (w: Int, h: Int), corner: (x: Int, y: Int) = (0, 0), width: Int, height: Int) {
        self.held = held; self.id = id; self.at = at; self.whole = whole; self.corner = corner
        self.width = width; self.height = height
    }
    public convenience init?(width w: Int, height h: Int, bitsPerComponent: Int, bitsPerPixel: Int, bytesPerRow: Int, space: CGColorSpace,
                             bitmapInfo: CGBitmapInfo, provider: CGDataProvider, decode: UnsafePointer<CGFloat>?, shouldInterpolate: Bool,
                             intent: CGColorRenderingIntent) {
        if let p = provider.held {
            self.init(p.by, id: p.id, whole: (w, h), width: w, height: h)
            return
        }
        guard bitsPerPixel == 32, bytesPerRow == w * 4, provider.data.count >= w * h * 4 else { return nil }
        let p = Pixels.of(provider.data.bytes, w, h, bitmapInfo)
        self.init(p, id: p.id, at: wasmAddress(p.at), whole: (w, h), width: w, height: h)
    }
    public var colorSpace: CGColorSpace? { CGColorSpace(name: CGColorSpace.sRGB) }
    public func cropping(to r: CGRect) -> CGImage? {
        CGImage(held, id: id, at: at, whole: whole, corner: (corner.x + Int(r.minX), corner.y + Int(r.minY)), width: Int(r.width), height: Int(r.height))
    }
}

/// The pictures the page has already unpacked: those in PICTURES in game.sh, and those its Export.swift made.
public final class CGImageSource { let image: CGImage; init(_ i: CGImage) { image = i } }
public let kCGImageSourceShouldCacheImmediately = "cache"
public func CGImageSourceCreateWithURL(_ u: CFURL, _: CFDictionary?) -> CGImageSource? { WebFiles.pictures[WebFiles.name(u.path)].map(CGImageSource.init) }
public func CGImageSourceCreateImageAtIndex(_ s: CGImageSource, _: Int, _: CFDictionary?) -> CGImage? { s.image }
public final class NSImage {
    private let image: CGImage
    public init?(contentsOf u: URL) {
        guard let i = WebFiles.pictures[WebFiles.name(u.path)] else { return nil }
        image = i
    }
    public func cgImage(forProposedRect: UnsafeMutablePointer<CGRect>?, context: NSGraphicsContext?, hints: [String: Any]?) -> CGImage? { image }
}

// MARK: Shapes

public class CGPath {
    /// The commands that draw it.
    var list: [Int32] = []
    init() {}
    public init(rect r: CGRect, transform: UnsafePointer<CGAffineTransform>?) { put(14, r.minX, r.minY, r.width, r.height) }
    public init(ellipseIn r: CGRect, transform: UnsafePointer<CGAffineTransform>?) { put(16, r.minX, r.minY, r.width, r.height) }
    public init(roundedRect r: CGRect, cornerWidth: CGFloat, cornerHeight: CGFloat, transform: UnsafePointer<CGAffineTransform>?) {
        put(15, r.minX, r.minY, r.width, r.height, cornerWidth)
    }
    func put(_ command: Int32, _ v: CGFloat...) {
        list.append(command)
        for x in v { list.append(Int32(bitPattern: Float(x).bitPattern)) }
    }
}
public final class CGMutablePath: CGPath {
    public override init() { super.init() }
    public func move(to p: CGPoint) { put(12, p.x, p.y) }
    public func addLine(to p: CGPoint) { put(13, p.x, p.y) }
    public func addLines(between p: [CGPoint]) { for (i, q) in p.enumerated() { if i == 0 { move(to: q) } else { addLine(to: q) } } }
    public func closeSubpath() { list.append(17) }
}

public enum CGLineCap: Int32, Sendable { case butt, round, square }
public enum CGLineJoin: Int32, Sendable { case miter, round, bevel }
public enum CGInterpolationQuality: Int32, Sendable { case none, low, medium, high, `default` }
public enum CGBlendMode: Sendable { case normal, copy }
public enum CGPathDrawingMode: Sendable { case fill, stroke, fillStroke }

public final class CGContext {
    /// There are three kinds. The page's own; a sheet of its own size, which becomes a picture; and the game's own memory, which can only
    /// be given a picture's pixels, a line of lettering or a box with round corners.
    enum Kind { case page, sheet(clear: Bool), memory(UnsafeMutablePointer<UInt8>) }
    let kind: Kind
    public let width: Int, height: Int

    private var list: [Int32] = []
    /// Pictures drawn, kept until the page has seen them.
    private var kept: [Held] = []
    /// Sheets finished since the page last drew, which it draws first, and what Metal has drawn, in turn.
    nonisolated(unsafe) static var sheets: [Int32] = [], sheetsKept: [Held] = []

    /// Set by the game around each picture it draws, inside saveGState and restoreGState.
    public var interpolationQuality: CGInterpolationQuality = .default { didSet { put(10, interpolationQuality.rawValue) } }
    public var textMatrix = CGAffineTransform.identity
    public var textPosition = CGPoint.zero
    public private(set) var ctm = CGAffineTransform.identity
    private var smooths = true, fill = CGColor.black, stroke = CGColor.black, lineWidth = 1.0, thickens = true
    private var saved: [(CGAffineTransform, Bool, CGColor)] = []

    public init() { kind = .page; width = 0; height = 0 }
    public init?(data: UnsafeMutableRawPointer?, width w: Int, height h: Int, bitsPerComponent: Int, bytesPerRow: Int, space: CGColorSpace,
                 bitmapInfo: UInt32) {
        guard w > 0, h > 0 else { return nil }
        width = w
        height = h
        if let data { kind = .memory(data.assumingMemoryBound(to: UInt8.self)) } else {
            kind = .sheet(clear: [.premultipliedLast, .premultipliedFirst].contains(CGBitmapInfo(rawValue: bitmapInfo).alpha))
        }
    }

    // The numbers of the commands are those in painted/render.js.
    private func put(_ command: Int32, _ whole: Int32...) { list.append(command); list += whole }
    private func put(_ command: Int32, _ v: CGFloat...) { list.append(command); add(v) }
    private func add(_ v: [CGFloat]) { for x in v { list.append(Int32(bitPattern: Float(x).bitPattern)) } }
    private func put(_ command: Int32, _ c: CGColor) { put(command, CGFloat(c.r), CGFloat(c.g), CGFloat(c.b), CGFloat(c.a)) }

    /// A new frame, whose points are this many pixels of the canvas.
    public func begin(scaleX: CGFloat, scaleY: CGFloat, shadows: CGFloat? = nil) {
        self.shadows = shadows ?? scaleX
        list.removeAll(keepingCapacity: true)
        kept.removeAll(keepingCapacity: true)
        ctm = CGAffineTransform().scaled(scaleX, scaleY)
        saved = []
        put(0, scaleX, scaleY)
    }
    /// Has the page draw it.
    public func show() {
        var all: [Int32] = []
        for f in WebFonts.all { all += [25] + f.forPage }
        for id in Held.gone { all += [24, id] }
        Held.gone = []
        all += CGContext.sheets
        all += list
        all.withUnsafeBytes { js_draw(wasmAddress($0.baseAddress), Int32(all.count), 0, 0, 0, 0, 0, 0, 0) }
        CGContext.sheets.removeAll(keepingCapacity: true)
        CGContext.sheetsKept = []
    }

    public func makeImage() -> CGImage? { makeImage(tent: 0) }
    public func webImage(tent: Int) -> CGImage? { makeImage(tent: Int32(tent)) }
    /// What has been drawn on a sheet, blurred by a tent this many pixels wide.
    func makeImage(tent: Int32) -> CGImage? {
        guard case .sheet(let clear) = kind else { return nil }
        let sheet = Held()
        CGContext.sheets += [26, sheet.id, Int32(width), Int32(height), clear ? 1 : 0] + list + [27, sheet.id, tent, clear ? 1 : 0]
        CGContext.sheetsKept += kept + [sheet]
        return CGImage(sheet, id: sheet.id, whole: (width, height), width: width, height: height)
    }

    public func saveGState() { list.append(1); saved.append((ctm, smooths, fill)) }
    public func restoreGState() { list.append(2); if let s = saved.popLast() { (ctm, smooths, fill) = s } }
    public func translateBy(x: CGFloat, y: CGFloat) { put(3, x, y); ctm = ctm.translated(x, y) }
    public func scaleBy(x: CGFloat, y: CGFloat) { put(4, x, y); ctm = ctm.scaled(x, y) }
    public func rotate(by r: CGFloat) { put(5, r); ctm = ctm.rotated(r) }
    public var userSpaceToDeviceSpaceTransform: CGAffineTransform { ctm }
    public func convertToDeviceSpace(_ p: CGPoint) -> CGPoint { ctm.applied(p) }
    public func convertToDeviceSpace(_ s: CGSize) -> CGSize { CGSize(width: ctm.a * s.width + ctm.c * s.height, height: ctm.b * s.width + ctm.d * s.height) }
    public func convertToDeviceSpace(_ r: CGRect) -> CGRect {
        let p = ctm.applied(r.origin), q = ctm.applied(CGPoint(x: r.maxX, y: r.maxY))
        return CGRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(q.x - p.x), height: abs(q.y - p.y))
    }

    public func setFillColor(_ c: CGColor) { fill = c; put(6, c) }
    public func setFillColor(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) { setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)) }
    public func setStrokeColor(_ c: CGColor) { stroke = c; put(7, c) }
    public func setStrokeColor(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) { setStrokeColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)) }
    public func setLineWidth(_ w: CGFloat) { lineWidth = w; put(8, w) }
    public func setLineCap(_ c: CGLineCap) { put(9, c.rawValue) }
    public func setLineJoin(_ j: CGLineJoin) { put(31, j.rawValue) }
    public func setAlpha(_ a: CGFloat) { put(32, a) }
    /// How many of the canvas's dots there are to a point, on the page's own: a shadow is measured in points there, whatever the game has scaled.
    private var shadows = 1.0
    /// y goes up.
    public func setShadow(offset o: CGSize, blur: CGFloat, color c: CGColor) {
        put(35, o.width * shadows, o.height * shadows, blur * shadows, CGFloat(c.r), CGFloat(c.g), CGFloat(c.b), CGFloat(c.a))
    }
    /// A sheet starts clear and is only copied to once, so copying is no different.
    public func setBlendMode(_: CGBlendMode) {}
    public func setAllowsFontSmoothing(_ on: Bool) { smooths = on }
    /// Only in the game's own memory: on the page, setAllowsFontSmoothing says.
    public func setShouldSmoothFonts(_ on: Bool) { thickens = on }
    public func setShouldAntialias(_: Bool) {}
    public func setAllowsAntialiasing(_: Bool) {}

    public func beginPath() { list.append(11) }
    public func move(to p: CGPoint) { put(12, p.x, p.y) }
    public func addLine(to p: CGPoint) { put(13, p.x, p.y) }
    public func addRect(_ r: CGRect) { put(14, r.minX, r.minY, r.width, r.height) }
    public func addEllipse(in r: CGRect) { put(16, r.minX, r.minY, r.width, r.height) }
    public func addArc(center c: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat, clockwise: Bool) {
        put(36, c.x, c.y, radius, startAngle, endAngle)
        list.append(clockwise ? 1 : 0)
    }
    public func closePath() { list.append(17) }
    public func addPath(_ p: CGPath) { if case .memory = kind { box = p.list } else { list += p.list } }
    public func addLines(between p: [CGPoint]) { for (i, q) in p.enumerated() { if i == 0 { move(to: q) } else { addLine(to: q) } } }
    public func strokeLineSegments(between p: [CGPoint]) {
        beginPath()
        for i in stride(from: 0, to: p.count - 1, by: 2) { move(to: p[i]); addLine(to: p[i + 1]) }
        strokePath()
    }
    public func fillPath() { if case .memory(let to) = kind { paintBox(to, fill, line: nil) } else { list.append(18) } }
    public func strokePath() { if case .memory(let to) = kind { paintBox(to, stroke, line: lineWidth) } else { list.append(19) } }

    private var box: [Int32] = []
    /// The box last added, filled or drawn round, over what is in the game's memory: how much of each pixel it covers is worked out from how
    /// far the pixel's middle is from the edge.
    private func paintBox(_ to: UnsafeMutablePointer<UInt8>, _ c: CGColor, line: CGFloat?) {
        guard box.count == 6, box[0] == 15 else { fatalError("can't draw that there") }
        let v = box[1...].map { CGFloat(Float(bitPattern: UInt32(bitPattern: $0))) }
        let p = ctm.applied(CGPoint(x: v[0], y: v[1])), q = ctm.applied(CGPoint(x: v[0] + v[2], y: v[1] + v[3])), r = v[4]
        let (cx, cy, across, up) = ((p.x + q.x) / 2, (p.y + q.y) / 2, abs(q.x - p.x) / 2 - r, abs(q.y - p.y) / 2 - r), out = r + (line ?? 0) + 1
        for y in max(0, Int(cy - up - out))..<min(height, Int(cy + up + out) + 1) {
            for x in max(0, Int(cx - across - out))..<min(width, Int(cx + across + out) + 1) {
                let dx = abs(CGFloat(x) + 0.5 - cx) - across, dy = abs(CGFloat(y) + 0.5 - cy) - up
                let far = min(max(dx, dy), 0) + (max(dx, 0) * max(dx, 0) + max(dy, 0) * max(dy, 0)).squareRoot() - r
                let covers = Float(min(max(0.5 - (line.map { abs(far) - $0 / 2 } ?? far), 0), 1)) * c.a
                if covers <= 0 { continue }
                let i = ((height - 1 - y) * width + x) * 4
                for (n, ink) in [c.r, c.g, c.b, 1].enumerated() { to[i + n] = UInt8(min((ink * covers * 255 + Float(to[i + n]) * (1 - covers)).rounded(), 255)) }
            }
        }
        box = []
    }
    public func drawPath(using m: CGPathDrawingMode) { list.append(m == .fill ? 18 : m == .stroke ? 19 : 34) }
    public func fill(_ r: CGRect) { put(21, r.minX, r.minY, r.width, r.height) }
    public func stroke(_ r: CGRect) { beginPath(); addRect(r); strokePath() }
    public func fillEllipse(in r: CGRect) { beginPath(); addEllipse(in: r); fillPath() }
    public func strokeEllipse(in r: CGRect) { beginPath(); addEllipse(in: r); strokePath() }
    public func clip(to r: CGRect) { put(20, r.minX, r.minY, r.width, r.height) }
    public func clip() { list.append(30) }

    public func drawRadialGradient(_ g: CGGradient, startCenter s: CGPoint, startRadius: CGFloat, endCenter e: CGPoint, endRadius: CGFloat,
                                   options o: CGGradientDrawingOptions) {
        put(28, s.x, s.y, startRadius, e.x, e.y, endRadius)
        list += [Int32(o.rawValue), Int32(g.stops.count)]
        add(g.stops)
    }
    public func drawLinearGradient(_ g: CGGradient, start s: CGPoint, end e: CGPoint, options o: CGGradientDrawingOptions) {
        put(29, s.x, s.y, e.x, e.y)
        list += [Int32(o.rawValue), Int32(g.stops.count)]
        add(g.stops)
    }

    public func draw(_ i: CGImage, in r: CGRect) {
        if case .memory(let to) = kind {
            guard i.width == width, i.height == height, r == CGRect(x: 0, y: 0, width: width, height: height), i.at == 0 else { fatalError("can't copy that") }
            js_draw(wasmAddress(to), Int32(width * height * 4), i.id, 0, 0, 0, 0, 0, 2)
            return
        }
        if let h = i.held { kept.append(h) }
        list += [22, i.id, i.at, Int32(i.whole.w), Int32(i.whole.h)]
        add([r.minX, r.minY, r.width, r.height])
        list += [Int32(i.corner.x), Int32(i.corner.y), Int32(i.width), Int32(i.height)]
    }

    /// own: whether the colour is the lettering's own. In the game's memory, one without is drawn in the fill colour.
    /// nearest: SpriteKit's lettering sits on the nearest whole pixel; Core Graphics' on the next one down the page.
    func text(_ s: String, _ font: NSFont, _ c: CGColor, x: CGFloat, baseline: CGFloat, own: Bool = true, nearest: Bool = false) {
        if case .memory(let to) = kind {
            let p = ctm.applied(CGPoint(x: x, y: baseline))
            WebGlyphs.draw(s, font, own ? c : fill, into: to, width, height, x: p.x, baseline: p.y, smooth: thickens)
            return
        }
        for (letters, at) in font.face.parts(s) {
            put(23, CGFloat(font.pointSize), x + at * font.pointSize, baseline, (smooths ? 1 : 0) + (nearest ? 2 : 0), CGFloat(c.r), CGFloat(c.g), CGFloat(c.b), CGFloat(c.a))
            list += [Int32(font.face.number), Int32(letters.count)]
            for u in letters { list.append(Int32(u)) }
        }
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
public enum WebClock {
    public nonisolated(unsafe) static var now: Double = 1
    private nonisolated(unsafe) static var waiting: [(at: Double, does: () -> Void)] = []
    static func after(_ s: Double, _ does: @escaping () -> Void) { waiting.append((now + s, does)) }
    public static func move(_ dt: Double) {
        now += dt
        let due = waiting.filter { $0.at <= now }
        waiting.removeAll { $0.at <= now }
        for d in due { d.does() }
    }
}
public func CACurrentMediaTime() -> Double { WebClock.now }
