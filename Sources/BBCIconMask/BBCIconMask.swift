import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Single source of truth for the Redbreva macOS App Icon squircle geometry,
/// standard Big Sur–Tahoe inset padding, corner radius, and soft drop shadow.
public enum BBCIconMask {
    public static let canvasSize: Int = 1024
    public static let standardInset: CGFloat = 100
    public static let standardCornerRadius: CGFloat = 185
    public static let standardRect = CGRect(
        x: standardInset,
        y: standardInset,
        width: CGFloat(canvasSize) - standardInset * 2,
        height: CGFloat(canvasSize) - standardInset * 2
    )

    public static func squirclePath(
        in rect: CGRect = standardRect,
        cornerRadius: CGFloat = standardCornerRadius
    ) -> CGPath {
        CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    }

    /// Renders a `1024×1024` sRGB PNG wrapped in the standard padded macOS squircle and drop shadow.
    /// The `draw` closure receives the clipped `CGContext` and `standardRect` (`824×824` at `(100, 100)`).
    @discardableResult
    public static func render(
        to url: URL,
        backgroundColor: CGColor = CGColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1.0),
        rimColor: CGColor? = nil,
        rimWidth: CGFloat = 10,
        draw: (CGContext, CGRect) -> Void
    ) -> Bool {
        let size = canvasSize
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: size,
                  height: size,
                  bitsPerComponent: 8,
                  bytesPerRow: size * 4,
                  space: cs,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return false
        }

        ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

        let rect = standardRect
        let path = squirclePath(in: rect, cornerRadius: standardCornerRadius)

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -18),
            blur: 36,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.48)
        )
        ctx.setFillColor(backgroundColor)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        draw(ctx, rect)
        if let rimColor, rimWidth > 0 {
            ctx.setStrokeColor(rimColor)
            ctx.setLineWidth(rimWidth)
            ctx.addPath(path)
            ctx.strokePath()
        }
        ctx.restoreGState()

        guard let img = ctx.makeImage() else { return false }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return false
        }
        CGImageDestinationAddImage(dest, img, nil)
        return CGImageDestinationFinalize(dest)
    }

    /// Crops `cropInsetFraction` from each edge of `image` (to strip legacy border rings),
    /// aspect-fills it into `standardRect`, and writes a standard shadowed macOS squircle PNG.
    @discardableResult
    public static func renderImage(
        _ image: CGImage,
        to url: URL,
        cropInsetFraction: CGFloat = 0,
        backgroundColor: CGColor = CGColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1.0),
        rimColor: CGColor? = nil,
        rimWidth: CGFloat = 10
    ) -> Bool {
        let clamped = max(0, min(0.45, cropInsetFraction))
        let srcRect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let cropped: CGImage
        if clamped > 0 {
            let dx = floor(srcRect.width * clamped)
            let dy = floor(srcRect.height * clamped)
            cropped = image.cropping(to: srcRect.insetBy(dx: dx, dy: dy)) ?? image
        } else {
            cropped = image
        }

        return render(to: url, backgroundColor: backgroundColor, rimColor: rimColor, rimWidth: rimWidth) { ctx, rect in
            ctx.setFillColor(backgroundColor)
            ctx.fill(rect)
            let iw = CGFloat(cropped.width)
            let ih = CGFloat(cropped.height)
            guard iw > 0, ih > 0 else { return }
            let scale = max(rect.width / iw, rect.height / ih)
            let dw = iw * scale
            let dh = ih * scale
            let drawRect = CGRect(
                x: rect.midX - dw * 0.5,
                y: rect.midY - dh * 0.5,
                width: dw,
                height: dh
            )
            ctx.interpolationQuality = .high
            ctx.draw(cropped, in: drawRect)
        }
    }

    public static func loadImage(from data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    public static func loadImage(at url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }
}
