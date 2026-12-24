import CoreGraphics
import simd

/// Premultiplied linear RGBA colour matching the Metal `SpriteBatch` convention.
public typealias BBCRGBA = SIMD4<Float>

/// Converts sRGB (0...1) into linear, premultiplied RGBA.
public func bbcLinearColor(_ r: Float, _ g: Float, _ b: Float, _ a: Float = 1, intensity: Float = 1) -> BBCRGBA {
    func lin(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4) }
    return BBCRGBA(lin(r) * intensity * a, lin(g) * intensity * a, lin(b) * intensity * a, a)
}

/// Minimal renderer hook so `KeyStrip`, `BBCTitle`, and `BBCOverlay` draw into any game's `SpriteBatch`
/// without `BBCFrame` knowing about Metal pipelines or glyph atlases.
public protocol BBCFrameDrawer {
    mutating func bbcRect(x: Float, y: Float, w: Float, h: Float, color: BBCRGBA)
    mutating func bbcCenteredText(_ text: String, x: Float, y: Float, size: Float, color: BBCRGBA)
}

/// The BBC-style frame shared across the collection: a fixed 4:3 picture (1024 x 768 points) above
/// the 64-point function-key strip, letterboxed in black as the window is resized.
public struct FrameLayout: Equatable, Sendable {
    public static let logical = CGSize(width: 1024, height: 832)
    public static let pictureSize = CGSize(width: 1024, height: 768)
    public static let stripHeight: CGFloat = 64

    /// The game picture and the strip, in the view's points (y up).
    public var picture: CGRect
    public var strip: CGRect

    public init(picture: CGRect, strip: CGRect) {
        self.picture = picture
        self.strip = strip
    }

    public static func fit(_ size: CGSize) -> FrameLayout {
        let s = max(0.05, min(size.width / logical.width, size.height / logical.height))
        let ox = (size.width - logical.width * s) / 2
        let oy = (size.height - logical.height * s) / 2
        return FrameLayout(
            picture: CGRect(x: ox, y: oy + stripHeight * s, width: pictureSize.width * s, height: pictureSize.height * s),
            strip: CGRect(x: ox, y: oy, width: logical.width * s, height: stripHeight * s)
        )
    }

    /// The picture in a target's pixels, from the top left, as the renderer wants it.
    public func picturePixels(viewSize: CGSize, targetWidth: Int, targetHeight: Int) -> SIMD4<Float> {
        let kx = CGFloat(targetWidth) / max(1, viewSize.width)
        let ky = CGFloat(targetHeight) / max(1, viewSize.height)
        return SIMD4(
            Float((picture.minX * kx).rounded()),
            Float(((viewSize.height - picture.maxY) * ky).rounded()),
            Float((picture.width * kx).rounded()),
            Float((picture.height * ky).rounded())
        )
    }
}

/// One function key on the strip: its key, its title, its setting, and whether it is on or dimmed.
public struct StripKey: Equatable, Sendable {
    public enum State: Equatable, Sendable { case normal, on, dim }

    public var label: String
    public var title: String
    public var status: String
    public var state: State

    public init(label: String, title: String, status: String = "", state: State = .normal) {
        self.label = label
        self.title = title
        self.status = status
        self.state = state
    }

    public static func unused(_ f: Int) -> StripKey {
        StripKey(label: "F\(f)", title: "", state: .dim)
    }

    /// Standard F11 key: unmistakable `END GAME` / `TITLE` during an active or paused run, `TITLE` otherwise.
    public static func endGame(isActiveGame: Bool, state: State) -> StripKey {
        isActiveGame
            ? StripKey(label: "F11", title: "END GAME", status: "TITLE", state: state)
            : StripKey(label: "F11", title: "TITLE", state: state)
    }
}

/// The strip of twelve red bevelled BBC function keys.
public enum KeyStrip {
    public static let fKeyCodes: [UInt16: Int] = [
        122: 1, 120: 2, 99: 3, 118: 4, 96: 5, 97: 6,
        98: 7, 100: 8, 101: 9, 109: 10, 103: 11, 111: 12,
    ]

    public static func buttonRect(_ strip: CGRect, _ i: Int) -> CGRect {
        let s = strip.width / 1024
        let margin = 8 * s
        let gap = 4 * s
        let bw = (strip.width - 2 * margin - 11 * gap) / 12
        return CGRect(x: strip.minX + margin + CGFloat(i) * (bw + gap), y: strip.minY + 6 * s, width: bw, height: strip.height - 12 * s)
    }

    /// Returns the 0-based button index (`0..<12`) under `p`, suitable for `stripHover`.
    public static func hit(_ strip: CGRect, _ p: CGPoint) -> Int? {
        strip.contains(p) ? (0..<12).first { buttonRect(strip, $0).contains(p) } : nil
    }

    /// Returns the 1-based F-key number (`1...12`) under `p`, suitable for `scene.pressKey(_:)`.
    public static func fKeyNumber(at p: CGPoint, in strip: CGRect) -> Int? {
        hit(strip, p).map { $0 + 1 }
    }

    private static func c(_ r: Float, _ g: Float, _ b: Float) -> BBCRGBA {
        bbcLinearColor(r / 255, g / 255, b / 255)
    }

    private static func rounded<D: BBCFrameDrawer>(_ b: inout D, _ x: Float, _ y: Float, _ w: Float, _ h: Float, _ r: Float, _ col: BBCRGBA) {
        b.bbcRect(x: x + r, y: y, w: w - 2 * r, h: h, color: col)
        b.bbcRect(x: x + r * 0.3, y: y + r * 0.3, w: w - r * 0.6, h: h - r * 0.6, color: col)
        b.bbcRect(x: x, y: y + r, w: w, h: h - 2 * r, color: col)
    }

    /// Draws the strip into a drawer whose coordinates are the view's points (y up).
    public static func draw<D: BBCFrameDrawer>(_ keys: [StripKey], into b: inout D, strip: CGRect, hover: Int?) {
        let s = Float(strip.width / 1024)
        let X = Float(strip.minX), Y = Float(strip.minY), W = Float(strip.width), H = Float(strip.height)
        b.bbcRect(x: X, y: Y, w: W, h: H, color: c(28, 26, 24))
        b.bbcRect(x: X, y: Y + H - 2 * s, w: W, h: 2 * s, color: c(110, 98, 82))
        for (i, k) in keys.prefix(12).enumerated() {
            let r = buttonRect(strip, i)
            let x = Float(r.minX), y = Float(r.minY), w = Float(r.width), h = Float(r.height)
            let hovered = hover == i && k.state != .dim
            let base: BBCRGBA, top: BBCRGBA, bottom: BBCRGBA
            switch k.state {
            case .on:
                base = hovered ? c(64, 158, 228) : c(44, 132, 200)
                top = c(110, 195, 255)
                bottom = c(20, 68, 115)
            case .dim:
                base = c(70, 40, 36)
                top = c(92, 56, 50)
                bottom = c(40, 14, 10)
            case .normal:
                base = hovered ? c(218, 52, 34) : c(186, 36, 22)
                top = hovered ? c(248, 108, 86) : c(225, 76, 56)
                bottom = c(112, 16, 10)
            }
            rounded(&b, x - s, y - s, w + 2 * s, h + 2 * s, 5 * s, c(12, 10, 10))
            rounded(&b, x, y, w, h, 4 * s, base)
            b.bbcRect(x: x + 2 * s, y: y + h - 3 * s, w: w - 4 * s, h: 2 * s, color: top)
            b.bbcRect(x: x + 2 * s, y: y + 1 * s, w: w - 4 * s, h: 2 * s, color: bottom)
            let dim = k.state == .dim
            let cx = x + w / 2
            b.bbcCenteredText(k.label, x: cx, y: y + h - 14 * s, size: 11 * s, color: dim ? c(140, 120, 112) : c(255, 240, 185))
            if !k.title.isEmpty {
                b.bbcCenteredText(k.title, x: cx, y: y + h - 28 * s, size: 10 * s, color: dim ? c(140, 120, 112) : c(255, 255, 255))
            }
            if !k.status.isEmpty {
                b.bbcCenteredText(k.status, x: cx, y: y + h - 42 * s, size: 10 * s, color: dim ? c(140, 120, 112) : c(255, 228, 110))
            }
        }
    }
}

/// The dark panels behind the text of a title page, so the scene moving behind it doesn't run through the
/// letters. Pick a `Style`, then a shape: `line` behind one line of text, `rows` behind a short table,
/// `bbcTitle` behind a `BBCTitle`, or `box` anywhere. Draw the panel first, then the text over it.
public enum TitlePanel {
    public struct Style: Equatable, Sendable {
        public var fill: BBCRGBA
        /// Lines along the top and bottom, and down the sides if `sides`; nil for none.
        public var top: BBCRGBA?
        public var bottom: BBCRGBA?
        public var sides: Bool
        public var lineWidth: Float

        public init(fill: BBCRGBA, top: BBCRGBA? = nil, bottom: BBCRGBA? = nil, sides: Bool = false, lineWidth: Float = 2) {
            self.fill = fill
            self.top = top
            self.bottom = bottom
            self.sides = sides
            self.lineWidth = lineWidth
        }

        /// 70% black, for a Hi-Res scene: it dims what is behind without hiding it.
        public static let translucent = Style(fill: BBCRGBA(0, 0, 0, 0.7))
        /// Solid black, for the BBC picture, whose own background is usually black.
        public static let solid = Style(fill: BBCRGBA(0, 0, 0, 1))
        /// `.solid` in the BBC picture and `.translucent` in Hi-Res.
        public static func standard(bbc: Bool) -> Style { bbc ? .solid : .translucent }
        /// A box with a line all round, as for a score table.
        public static func bordered(_ edge: BBCRGBA, fill: BBCRGBA = translucent.fill, lineWidth: Float = 2) -> Style {
            Style(fill: fill, top: edge, bottom: edge, sides: true, lineWidth: lineWidth)
        }
        /// A banner with a line above and one below.
        public static func ruled(top: BBCRGBA, bottom: BBCRGBA, fill: BBCRGBA = translucent.fill, lineWidth: Float = 2) -> Style {
            Style(fill: fill, top: top, bottom: bottom, lineWidth: lineWidth)
        }
    }

    /// A panel of a given size, its lower left corner at (x, y). The lines go inside its edges.
    public static func box<D: BBCFrameDrawer>(into b: inout D, x: Float, y: Float, w: Float, h: Float, scale s: Float = 1, style: Style) {
        b.bbcRect(x: x, y: y, w: w, h: h, color: style.fill)
        let t = style.lineWidth * s
        if let c = style.top { b.bbcRect(x: x, y: y + h - t, w: w, h: t, color: c) }
        if let c = style.bottom { b.bbcRect(x: x, y: y, w: w, h: t, color: c) }
        if style.sides, let c = style.top ?? style.bottom {
            b.bbcRect(x: x, y: y + t, w: t, h: h - 2 * t, color: c)
            b.bbcRect(x: x + w - t, y: y + t, w: t, h: h - 2 * t, color: c)
        }
    }

    /// Behind one line of text centred on `cx` with its baseline at `y`: `width` is the text's own width and
    /// `size` its font size.
    public static func line<D: BBCFrameDrawer>(into b: inout D, cx: Float, y: Float, width: Float, size: Float, scale s: Float = 1, style: Style) {
        box(into: &b, x: cx - width / 2 - 14 * s, y: y - 0.45 * size - 4 * s, w: width + 28 * s, h: size * 1.45 + 8 * s, scale: s, style: style)
    }

    /// Behind rows of 18-point text such as the top three scores, the first baseline at `first` and the last at
    /// `last`: `width` is the panel's own width.
    public static func rows<D: BBCFrameDrawer>(into b: inout D, cx: Float, first: Float, last: Float, width: Float, scale s: Float = 1, style: Style) {
        box(into: &b, x: cx - width / 2, y: last - 12 * s, w: width, h: first - last + 36 * s, scale: s, style: style)
    }

    /// Behind a `BBCTitle` drawn with the same `text`, `cx`, `cy`, `width` and `maxPixel`: the block letters on
    /// their own black, as the BBC drew them.
    public static func bbcTitle<D: BBCFrameDrawer>(_ text: String, into b: inout D, cx: Float, cy: Float, width: Float, maxPixel: Float,
                                                   scale s: Float = 1, style: Style = .solid) {
        guard !text.isEmpty else { return }
        let cells = Float(text.count * 8 - 1), p = min(maxPixel, width / cells)
        box(into: &b, x: cx - cells * p / 2 - 16 * s, y: cy - 5 * p, w: cells * p + 32 * s, h: 10 * p, scale: s, style: style)
    }
}

/// Big blocky 8 x 8 BBC Micro MODE 2 character-cell title banner.
public enum BBCTitle {
    public static let red = BBCRGBA(1, 0, 0, 1)
    public static let green = BBCRGBA(0, 1, 0, 1)
    public static let yellow = BBCRGBA(1, 1, 0, 1)
    public static let blue = BBCRGBA(0, 0, 1, 1)
    public static let magenta = BBCRGBA(1, 0, 1, 1)
    public static let cyan = BBCRGBA(0, 1, 1, 1)
    public static let white = BBCRGBA(1, 1, 1, 1)

    public static let glyphs: [Character: [UInt8]] = [
        "A": [0x7c, 0xc6, 0xc6, 0xfe, 0xc6, 0xc6, 0xc6, 0x00],
        "B": [0xfc, 0xc6, 0xc6, 0xfc, 0xc6, 0xc6, 0xfc, 0x00],
        "C": [0x7c, 0xc6, 0xc0, 0xc0, 0xc0, 0xc6, 0x7c, 0x00],
        "D": [0xf8, 0xcc, 0xc6, 0xc6, 0xc6, 0xcc, 0xf8, 0x00],
        "E": [0xfe, 0xc0, 0xc0, 0xfc, 0xc0, 0xc0, 0xfe, 0x00],
        "F": [0xfe, 0xc0, 0xc0, 0xfc, 0xc0, 0xc0, 0xc0, 0x00],
        "G": [0x7c, 0xc6, 0xc0, 0xde, 0xc6, 0xc6, 0x7c, 0x00],
        "H": [0xc6, 0xc6, 0xc6, 0xfe, 0xc6, 0xc6, 0xc6, 0x00],
        "I": [0xfc, 0x30, 0x30, 0x30, 0x30, 0x30, 0xfc, 0x00],
        "J": [0x3e, 0x0c, 0x0c, 0x0c, 0xcc, 0xcc, 0x78, 0x00],
        "K": [0xc6, 0xcc, 0xd8, 0xf0, 0xd8, 0xcc, 0xc6, 0x00],
        "L": [0xc0, 0xc0, 0xc0, 0xc0, 0xc0, 0xc0, 0xfe, 0x00],
        "M": [0xc6, 0xee, 0xfe, 0xd6, 0xc6, 0xc6, 0xc6, 0x00],
        "N": [0xc6, 0xe6, 0xf6, 0xde, 0xce, 0xc6, 0xc6, 0x00],
        "O": [0x7c, 0xc6, 0xc6, 0xc6, 0xc6, 0xc6, 0x7c, 0x00],
        "P": [0xfc, 0xc6, 0xc6, 0xfc, 0xc0, 0xc0, 0xc0, 0x00],
        "Q": [0x7c, 0xc6, 0xc6, 0xc6, 0xd6, 0xcc, 0x76, 0x00],
        "R": [0xfc, 0xc6, 0xc6, 0xfc, 0xd8, 0xcc, 0xc6, 0x00],
        "S": [0x7c, 0xc6, 0xc0, 0x7c, 0x06, 0xc6, 0x7c, 0x00],
        "T": [0xfc, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30, 0x00],
        "U": [0xc6, 0xc6, 0xc6, 0xc6, 0xc6, 0xc6, 0x7c, 0x00],
        "V": [0xc6, 0xc6, 0xc6, 0xc6, 0x6c, 0x6c, 0x38, 0x00],
        "W": [0xc6, 0xc6, 0xc6, 0xd6, 0xfe, 0xee, 0xc6, 0x00],
        "X": [0xc6, 0x6c, 0x38, 0x38, 0x38, 0x6c, 0xc6, 0x00],
        "Y": [0xcc, 0xcc, 0xcc, 0x78, 0x30, 0x30, 0x30, 0x00],
        "Z": [0xfe, 0x06, 0x0c, 0x18, 0x30, 0x60, 0xfe, 0x00],
        "-": [0x00, 0x00, 0x00, 0x7c, 0x00, 0x00, 0x00, 0x00],
        "+": [0x00, 0x30, 0x30, 0xfc, 0x30, 0x30, 0x00, 0x00],
        "0": [0x7c, 0xc6, 0xce, 0xd6, 0xe6, 0xc6, 0x7c, 0x00],
        "1": [0x30, 0x70, 0x30, 0x30, 0x30, 0x30, 0xfc, 0x00],
        "2": [0x7c, 0xc6, 0x06, 0x1c, 0x70, 0xc0, 0xfe, 0x00],
        "3": [0x7c, 0xc6, 0x06, 0x3c, 0x06, 0xc6, 0x7c, 0x00],
        "4": [0x1c, 0x3c, 0x6c, 0xcc, 0xfe, 0x0c, 0x0c, 0x00],
        "5": [0xfe, 0xc0, 0xfc, 0x06, 0x06, 0xc6, 0x7c, 0x00],
        "6": [0x3c, 0x60, 0xc0, 0xfc, 0xc6, 0xc6, 0x7c, 0x00],
        "7": [0xfe, 0x06, 0x0c, 0x18, 0x30, 0x30, 0x30, 0x00],
        "8": [0x7c, 0xc6, 0xc6, 0x7c, 0xc6, 0xc6, 0x7c, 0x00],
        "9": [0x7c, 0xc6, 0xc6, 0x7e, 0x06, 0x0c, 0x78, 0x00],
    ]

    public static func draw<D: BBCFrameDrawer>(_ text: String, into b: inout D, cx: Float, cy: Float, width: Float, maxPixel: Float, rows: [BBCRGBA]) {
        let chars = Array(text.uppercased())
        guard !chars.isEmpty, rows.count == 8 else { return }
        let p = min(maxPixel, width / Float(chars.count * 8 - 1))
        let left = cx - Float(chars.count * 8 - 1) * p / 2
        let top = cy + 3.5 * p
        for (i, ch) in chars.enumerated() {
            guard let g = glyphs[ch] else { continue }
            for (r, bits) in g.enumerated() where bits != 0 {
                var c = 0
                while c < 8 {
                    guard bits & (0x80 >> UInt8(c)) != 0 else { c += 1; continue }
                    var e = c
                    while e < 8, bits & (0x80 >> UInt8(e)) != 0 { e += 1 }
                    b.bbcRect(x: left + Float(i * 8 + c) * p, y: top - Float(r + 1) * p, w: Float(e - c) * p, h: p, color: rows[r])
                    c = e
                }
            }
        }
    }
}

/// Shared non-blocking status banners drawn inside the 1024 x 768 game picture.
public enum BBCOverlay {
    public static func drawLowBatteryBanner<D: BBCFrameDrawer>(
        percent: Int,
        time: Double,
        picW: Float = 1024,
        y: Float = 656,
        into b: inout D
    ) {
        let pulse: Float = 0.72 + 0.28 * sinf(Float(time) * 8.0)
        let w: Float = 580, h: Float = 56
        let x: Float = (picW - w) * 0.5
        b.bbcRect(x: x - 3, y: y - 3, w: w + 6, h: h + 6, color: bbcLinearColor(1.0, 0.36, 0.16, pulse))
        b.bbcRect(x: x, y: y, w: w, h: h, color: bbcLinearColor(0.08, 0.02, 0.01, 0.94))
        b.bbcCenteredText("LOW CONTROLLER BATTERY: \(percent)%", x: picW * 0.5, y: y + 30, size: 16, color: bbcLinearColor(1.0, 0.42, 0.22))
        b.bbcCenteredText("PLUG IN SOON - GAME AUTO-PAUSES IF IT DIES", x: picW * 0.5, y: y + 10, size: 11, color: BBCRGBA(1, 1, 1, 1))
    }

    /// Viewport-scaled overload for games whose HUD coordinates track the live view points `(W, H)`.
    public static func drawLowBatteryBanner<D: BBCFrameDrawer>(
        percent: Int,
        time: Double,
        viewWidth W: Float,
        viewHeight H: Float,
        into b: inout D
    ) {
        let s = H / 768
        let pulse: Float = 0.72 + 0.28 * sinf(Float(time) * 8.0)
        let w: Float = 580 * s, h: Float = 56 * s
        let x: Float = (W - w) * 0.5
        let y: Float = H - 112 * s
        b.bbcRect(x: x - 3 * s, y: y - 3 * s, w: w + 6 * s, h: h + 6 * s, color: bbcLinearColor(1.0, 0.36, 0.16, pulse))
        b.bbcRect(x: x, y: y, w: w, h: h, color: bbcLinearColor(0.08, 0.02, 0.01, 0.94))
        b.bbcCenteredText("LOW CONTROLLER BATTERY: \(percent)%", x: W * 0.5, y: y + 30 * s, size: 16 * s, color: bbcLinearColor(1.0, 0.42, 0.22))
        b.bbcCenteredText("PLUG IN SOON - GAME AUTO-PAUSES IF IT DIES", x: W * 0.5, y: y + 10 * s, size: 11 * s, color: BBCRGBA(1, 1, 1, 1))
    }
}
