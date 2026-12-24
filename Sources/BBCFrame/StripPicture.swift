// The function-key strip as a Core Graphics picture, for games that have no Metal SpriteBatch, so its
// lettering is the same in every game.

import CoreGraphics
import CoreText
import Foundation

/// What the strip shows: its twelve keys, and the one under the mouse (or just pressed).
public struct StripLook: Equatable, Sendable {
    public var keys: [StripKey]
    /// 0-based, as from `KeyStrip.hit`.
    public var hover: Int?

    public init(keys: [StripKey] = [], hover: Int? = nil) {
        self.keys = keys
        self.hover = hover
    }
}

/// Lets `KeyStrip` draw into a Core Graphics context.
private struct StripPainter: BBCFrameDrawer {
    let ctx: CGContext

    /// The library's colours are linear light; the picture is sRGB.
    private func cgColor(_ c: BBCRGBA) -> CGColor {
        func srgb(_ v: Float) -> CGFloat { CGFloat(v <= 0.0031308 ? v * 12.92 : 1.055 * powf(v, 1 / 2.4) - 0.055) }
        return CGColor(srgbRed: srgb(c.x), green: srgb(c.y), blue: srgb(c.z), alpha: CGFloat(c.w))
    }

    mutating func bbcRect(x: Float, y: Float, w: Float, h: Float, color: BBCRGBA) {
        ctx.setFillColor(cgColor(color))
        ctx.fill(CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(w), height: CGFloat(h)))
    }

    /// Centred on x, with its baseline at y, in the font the other games' strips use.
    mutating func bbcCenteredText(_ text: String, x: Float, y: Float, size: Float, color: BBCRGBA) {
        let font = CTFontCreateWithName("Menlo-Bold" as CFString, CGFloat(size), nil)
        let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: cgColor(color)] as CFDictionary
        guard let string = CFAttributedStringCreate(nil, text as CFString, attributes) else { return }
        let line = CTLineCreateWithAttributedString(string)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        ctx.textPosition = CGPoint(x: CGFloat(x) - width / 2, y: CGFloat(y))
        CTLineDraw(line, ctx)
    }
}

/// The strip as a picture, drawn again only when what it shows or its size changes.
public final class StripPicture {
    private var shown: StripLook?
    private var picture: CGImage?

    public init() {}

    /// `width` pixels wide (the strip's width in the window's own pixels, for sharp lettering) and a sixteenth of that high.
    public func image(_ look: StripLook, width: Int) -> CGImage? {
        let w = max(width, 16), h = max(Int((Double(w) / 16).rounded()), 1)
        if look == shown, let picture, picture.width == w { return picture }
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setAllowsFontSmoothing(false)
        var painter = StripPainter(ctx: ctx)
        KeyStrip.draw(look.keys, into: &painter, strip: CGRect(x: 0, y: 0, width: w, height: h), hover: look.hover)
        shown = look
        picture = ctx.makeImage()
        return picture
    }
}
