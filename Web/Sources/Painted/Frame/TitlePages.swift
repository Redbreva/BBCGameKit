import AppleShims

// The parts of BBCFrame that work on pictures. The page does the blurring, and the title's lettering is drawn on the Mac when the game is
// built (Export.swift in the game's Web folder).

extension TitleBackdrop {
    /// A picture slightly blurred, at up to 1024 pixels wide.
    public static func soften(_ image: CGImage) -> CGImage? {
        let w = min(image.width, 1024), h = max(1, image.height * w / max(image.width, 1))
        guard let ctx = sheet(w, h) else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.webImage(tent: tent(w))
    }
    /// What draw draws in a 1024 x 768 picture with y running down, slightly blurred.
    public static func picture(_ draw: (CGContext) -> Void) -> CGImage? {
        guard let ctx = sheet(1024, 768) else { return nil }
        ctx.translateBy(x: 0, y: 768)
        ctx.scaleBy(x: 1, y: -1)
        draw(ctx)
        return ctx.webImage(tent: tent(1024))
    }
    private static func tent(_ width: Int) -> Int { Int(max(1, blur * Float(width) / 1024 * 4.9 - 1)) | 1 }
    private static func sheet(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)
    }
}

public enum TitleLogo {
    public struct Style {
        public init(fade: [(at: CGFloat, color: CGColor)], glow: CGColor, edge: CGColor = .black, fontName: String = "", spacing: CGFloat = 0) {}
    }
    /// The one the Mac drew.
    public static func image(_ text: String, width: Int, height: Int, style: Style) -> CGImage? {
        NSImage(contentsOf: URL(fileURLWithPath: "logo.png"))?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
}
