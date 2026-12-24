import CoreGraphics
import CoreText
import Foundation

/// The standard title page, as words: a title over a live or painted picture of the game, how to start, and a short
/// table of the best scores. `PagePainter.draw` sets it out. Everything needed to play goes on an `InfoPage`.
public struct TitlePage {
    public struct Row {
        public var label: String
        public var value: String
        public init(_ label: String, _ value: String) { self.label = label; self.value = value }
    }

    public var title: String
    /// The eight rows of the BBC lettering, from the top.
    public var titleRows: [BBCRGBA]
    /// Who made the original, small at the top; empty for none.
    public var credit: String
    public var tagline: String
    public var prompt: String
    /// Up to three lines under the prompt, with 1. 2. 3. in front of them if `numbered`.
    public var rows: [Row]
    public var numbered: Bool
    /// The keys for the other pages, at the foot.
    public var hint: String

    public init(title: String, titleRows: [BBCRGBA], credit: String = "", tagline: String, prompt: String = "PRESS SPACE OR F1 TO PLAY",
                rows: [Row], numbered: Bool = true, hint: String) {
        self.title = title
        self.titleRows = titleRows
        self.credit = credit
        self.tagline = tagline
        self.prompt = prompt
        self.rows = rows
        self.numbered = numbered
        self.hint = hint
    }
}

/// A page of controls, rules or enemies, one press away from the title page.
public struct InfoPage {
    public struct Section {
        public var heading: String
        public var text: [String]
        public var rows: [TitlePage.Row]
        public init(_ heading: String = "", text: [String] = [], rows: [TitlePage.Row] = []) {
            self.heading = heading
            self.text = text
            self.rows = rows
        }
    }

    public var heading: String
    public var sections: [Section]
    public var foot: String

    public init(_ heading: String, sections: [Section], foot: String) {
        self.heading = heading
        self.sections = sections
        self.foot = foot
    }
}

/// Draws the shared panels, lettering and pages with Core Graphics, for the games that have no `SpriteBatch`.
/// Its coordinates are the 1024 x 768 picture, y up.
public struct PagePainter: BBCFrameDrawer {
    public enum Align { case left, centre, right }

    public let ctx: CGContext
    public let hires: Bool
    /// The colour of a green or amber screen, on which every colour is a brightness; nil in full colour.
    public let phosphor: BBCRGBA?

    public let white = BBCRGBA(1, 1, 1, 1)
    public var yellow: BBCRGBA { hires ? BBCRGBA(1.0, 0.74, 0.12, 1) : BBCTitle.yellow }
    public var green: BBCRGBA { hires ? BBCRGBA(0.25, 0.85, 0.42, 1) : BBCTitle.green }

    /// Draws over the game's picture, which fills `picture` in `ctx`; `flipped` if y runs down there.
    public static func draw(in ctx: CGContext, picture: CGRect, flipped: Bool, hires: Bool, phosphor: BBCRGBA? = nil,
                            _ body: (inout PagePainter) -> Void) {
        ctx.saveGState()
        ctx.translateBy(x: picture.minX, y: flipped ? picture.maxY : picture.minY)
        ctx.scaleBy(x: picture.width / 1024, y: picture.height / 768 * (flipped ? -1 : 1))
        ctx.textMatrix = .identity
        var p = PagePainter(ctx: ctx, hires: hires, phosphor: phosphor)
        body(&p)
        ctx.restoreGState()
    }

    /// The library's colours are linear light; the picture is sRGB.
    private func cg(_ c: BBCRGBA) -> CGColor {
        func srgb(_ v: Float) -> CGFloat { CGFloat(v <= 0.0031308 ? v * 12.92 : 1.055 * powf(v, 1 / 2.4) - 0.055) }
        var c = c
        if let phosphor {
            let light = 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
            c = BBCRGBA(phosphor.x * light, phosphor.y * light, phosphor.z * light, c.w)
        }
        return CGColor(srgbRed: srgb(c.x), green: srgb(c.y), blue: srgb(c.z), alpha: CGFloat(c.w))
    }

    private func line(_ s: String, _ size: Float, _ color: BBCRGBA?) -> CTLine {
        let font = CTFontCreateWithName("Menlo-Bold" as CFString, CGFloat(size), nil)
        var attributes: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font]
        if let color { attributes[NSAttributedString.Key(kCTForegroundColorAttributeName as String)] = cg(color) }
        return CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attributes))
    }

    public func bbcRect(x: Float, y: Float, w: Float, h: Float, color: BBCRGBA) {
        ctx.setFillColor(cg(color))
        ctx.fill(CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(w), height: CGFloat(h)))
    }

    public func bbcCenteredText(_ s: String, x: Float, y: Float, size: Float, color: BBCRGBA) {
        text(s, x: x, y: y, size: size, color: color, align: .centre)
    }

    public func text(_ s: String, x: Float, y: Float, size: Float, color: BBCRGBA, align: Align = .left) {
        var c = color
        c.w = 1
        let l = line(s, size, c), w = CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil))
        ctx.textPosition = CGPoint(x: CGFloat(x) - (align == .left ? 0 : align == .right ? w : w / 2), y: CGFloat(y))
        CTLineDraw(l, ctx)
    }

    /// A centred line of text on its panel.
    public mutating func backed(_ s: String, y: Float, size: Float, color: BBCRGBA) {
        let w = Float(CTLineGetTypographicBounds(line(s, size, nil), nil, nil, nil))
        TitlePanel.line(into: &self, cx: 512, y: y, width: w, size: size, style: .standard(bbc: !hires))
        text(s, x: 512, y: y, size: size, color: color, align: .centre)
    }

    /// The title page over the picture already there. `logo` is the Hi-Res lettering, from `TitleLogo`, and `bright`
    /// is the prompt's blink.
    public mutating func draw(_ page: TitlePage, logo: CGImage?, bright: Bool, dim: Float = TitleBackdrop.fade) {
        if hires {
            if dim > 0 { bbcRect(x: 0, y: 0, w: 1024, h: 768, color: BBCRGBA(0, 0, 0, dim)) }
            if let logo {
                let shape = CGFloat(logo.width) / CGFloat(logo.height), w = min(860, 185 * shape), h = w / shape
                ctx.interpolationQuality = .high
                ctx.draw(logo, in: CGRect(x: 512 - w / 2, y: 560 - h / 2, width: w, height: h))
            }
        } else {
            TitlePanel.bbcTitle(page.title, into: &self, cx: 512, cy: 560, width: 860, maxPixel: 13)
            BBCTitle.draw(page.title, into: &self, cx: 512, cy: 560, width: 860, maxPixel: 13, rows: page.titleRows)
        }
        if !page.credit.isEmpty { backed(page.credit, y: 686, size: 13, color: white) }
        if !page.tagline.isEmpty { backed(page.tagline, y: 466, size: 17, color: green) }
        backed(page.prompt, y: 253, size: 22, color: bright ? yellow : yellow * 0.4)
        let first: Float = 176, half: Float = page.numbered ? 170 : 210
        if !page.rows.isEmpty {
            TitlePanel.rows(into: &self, cx: 512, first: first, last: first - Float(page.rows.count - 1) * 25, width: half * 2,
                            style: .standard(bbc: !hires))
        }
        for (i, row) in page.rows.enumerated() {
            let y = first - Float(i) * 25, left = 512 - half + 20
            if page.numbered { text("\(i + 1).", x: left, y: y, size: 18, color: green) }
            text(row.label, x: page.numbered ? left + 40 : left, y: y, size: 18, color: page.numbered ? white : green)
            text(row.value, x: 512 + half - 20, y: y, size: 18, color: white, align: .right)
        }
        backed(page.hint, y: 58, size: 13, color: white)
    }

    /// A page of information over the darkened picture, its lines closed up if there are a lot of them.
    public mutating func draw(_ page: InfoPage) {
        bbcRect(x: 0, y: 0, w: 1024, h: 768, color: BBCRGBA(0, 0, 0, hires ? 0.86 : 1))
        text(page.heading, x: 512, y: 690, size: 32, color: yellow, align: .centre)
        let lines = page.sections.reduce(Float(0)) { $0 + Float($1.text.count + $1.rows.count) + ($1.heading.isEmpty ? 0 : 1.2) }
        let gaps = Float(max(page.sections.count - 1, 0)) * 0.6
        let step = min(30, (640 - 96) / max(lines + gaps, 1)), size = min(17, step * 0.62)
        var y: Float = 640
        for section in page.sections {
            if !section.heading.isEmpty {
                text(section.heading, x: 512, y: y, size: size + 1, color: green, align: .centre)
                y -= step * 1.2
            }
            for s in section.text {
                text(s, x: 512, y: y, size: size, color: white, align: .centre)
                y -= step
            }
            for row in section.rows {
                text(row.label, x: 152, y: y, size: size, color: white)
                text(row.value, x: 872, y: y, size: size, color: yellow, align: .right)
                y -= step
            }
            y -= step * 0.6
        }
        text(page.foot, x: 512, y: 58, size: 14, color: white, align: .centre)
    }
}
