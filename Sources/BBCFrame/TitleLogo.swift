import CoreGraphics
import CoreText
import Foundation

/// The Hi-Res title lettering shared across the collection: heavy condensed letters with a colour fade, a dark
/// edge, a soft glow and a thin highlight. Draw it once into an atlas or a texture. The BBC display has
/// `BBCTitle` instead.
public enum TitleLogo {
    public struct Style {
        /// The colours of the fade, from the top of the letters (0) to the bottom (1).
        public var fade: [(at: CGFloat, color: CGColor)]
        public var glow: CGColor
        public var edge: CGColor
        public var fontName: String
        /// Extra space between letters, as a fraction of the font size.
        public var spacing: CGFloat

        public init(fade: [(at: CGFloat, color: CGColor)], glow: CGColor, edge: CGColor = CGColor(srgbRed: 0.03, green: 0.03, blue: 0.05, alpha: 1),
                    fontName: String = "AvenirNextCondensed-Heavy", spacing: CGFloat = 0.05) {
            self.fade = fade
            self.glow = glow
            self.edge = edge
            self.fontName = fontName
            self.spacing = spacing
        }
    }

    /// Draws `text` as large as fits in `rect`, centred, with room for the glow (y up, as in any CGContext).
    public static func draw(_ text: String, in ctx: CGContext, rect: CGRect, style: Style) {
        func line(_ size: CGFloat) -> (line: CTLine, bounds: CGRect) {
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(style.fontName as CFString, size, nil),
                NSAttributedString.Key(kCTKernAttributeName as String): size * style.spacing,
                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
            ]
            let l = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
            return (l, CTLineGetBoundsWithOptions(l, .useGlyphPathBounds))
        }
        // The outlines grow with the letters, so measure once and scale.
        let test = line(100)
        guard test.bounds.width > 0, test.bounds.height > 0, rect.width > 0, rect.height > 0 else { return }
        let margin: CGFloat = 0.13 // each side, for the edge and the glow, as a fraction of the font size
        let size = min(rect.width / (test.bounds.width / 100 + 2 * margin), rect.height / (test.bounds.height / 100 + 2 * margin))
        let (letters, bounds) = line(size)
        let origin = CGPoint(x: rect.midX - bounds.midX, y: rect.midY - bounds.midY)

        func pass(_ mode: CGTextDrawingMode, width: CGFloat = 0, color: CGColor? = nil, then: (() -> Void)? = nil) {
            ctx.saveGState()
            ctx.textMatrix = .identity
            ctx.setLineJoin(.round)
            ctx.setTextDrawingMode(mode)
            ctx.setLineWidth(width)
            if let color { ctx.setStrokeColor(color); ctx.setFillColor(color) }
            ctx.textPosition = origin
            CTLineDraw(letters, ctx)
            then?()
            ctx.restoreGState()
        }
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: size * 0.10, color: style.glow)
        pass(.stroke, width: size * 0.10, color: style.glow.copy(alpha: 0.35))
        ctx.restoreGState()
        pass(.stroke, width: size * 0.062, color: style.edge)

        let top = origin.y + bounds.maxY, bottom = origin.y + bounds.minY
        pass(.clip) {
            let space = CGColorSpace(name: CGColorSpace.sRGB)
            if let g = CGGradient(colorsSpace: space, colors: style.fade.map(\.color) as CFArray, locations: style.fade.map(\.at)) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
        }
        pass(.stroke, width: size * 0.010, color: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.75))
    }

    /// The lettering on a clear background, `width` x `height` pixels.
    public static func image(_ text: String, width: Int, height: Int, style: Style) -> CGImage? {
        context(text, width: width, height: height, style: style)?.makeImage()
    }

    /// The same picture as premultiplied RGBA bytes, top row first, for a hand-packed atlas.
    public static func pixels(_ text: String, width: Int, height: Int, style: Style) -> [UInt8]? {
        guard let ctx = context(text, width: width, height: height, style: style), let data = ctx.data else { return nil }
        return [UInt8](UnsafeRawBufferPointer(start: data, count: width * height * 4))
    }

    private static func context(_ text: String, width: Int, height: Int, style: Style) -> CGContext? {
        guard width > 0, height > 0,
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        draw(text, in: ctx, rect: CGRect(x: 0, y: 0, width: width, height: height), style: style)
        return ctx
    }
}
