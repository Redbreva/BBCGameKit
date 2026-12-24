import Accelerate
import CoreGraphics
import Foundation
import Metal
import MetalPerformanceShaders

/// The Hi-Res picture of the game behind a title page: a little faded and a little out of focus, so that the lettering
/// stands out from it. The BBC pictures stay as they are.
public enum TitleBackdrop {
    /// How far the picture is blurred, on one 1024 wide.
    public static let blur: Float = 1.6
    /// The black laid over the picture where colours are mixed as sRGB: Core Graphics and SpriteKit.
    public static let fade: Float = 0.42
    /// The same fade where they are mixed in linear light: the games' Metal renderers.
    public static let linearFade: Float = 1 - powf(1 - fade, 2.2)

    /// `image` slightly blurred, at up to 1024 pixels wide.
    public static func soften(_ image: CGImage) -> CGImage? {
        let w = min(image.width, 1024), h = max(1, image.height * w / max(image.width, 1))
        guard let ctx = context(w, h) else { return nil }
        ctx.interpolationQuality = .low   // the blur hides the difference, and this is much quicker
        ctx.setBlendMode(.copy)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return blurred(ctx)
    }

    /// What `draw` draws in a 1024 x 768 picture with y running down, slightly blurred.
    public static func picture(_ draw: (CGContext) -> Void) -> CGImage? {
        guard let ctx = context(1024, 768) else { return nil }
        ctx.translateBy(x: 0, y: 768)
        ctx.scaleBy(x: 1, y: -1)
        draw(ctx)
        return blurred(ctx)
    }

    private static func context(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }

    private static func blurred(_ ctx: CGContext) -> CGImage? {
        guard let out = context(ctx.width, ctx.height), let from = ctx.data, let to = out.data else { return nil }
        func buffer(_ data: UnsafeMutableRawPointer, _ c: CGContext) -> vImage_Buffer {
            vImage_Buffer(data: data, height: vImagePixelCount(c.height), width: vImagePixelCount(c.width), rowBytes: c.bytesPerRow)
        }
        var source = buffer(from, ctx), result = buffer(to, out)
        // A tent k pixels wide is as soft as a Gaussian of (k + 1) / 4.9, and k has to be odd
        let k = UInt32(max(1, blur * Float(ctx.width) / 1024 * 4.9 - 1)) | 1
        guard vImageTentConvolve_ARGB8888(&source, &result, nil, 0, 0, k, k, nil, vImage_Flags(kvImageEdgeExtend)) == kvImageNoError
        else { return ctx.makeImage() }
        return out.makeImage()
    }
}

/// The same blur for the games drawn with Metal. Keep one, and pass it the finished picture before the lettering is drawn.
public final class TitleBlur {
    private let device: MTLDevice
    private var filter: MPSImageGaussianBlur?
    private var result: MTLTexture?

    public init(device: MTLDevice) { self.device = device }

    /// The blurred copy, which can be drawn on; `source` itself if this Mac cannot make one.
    public func encode(_ source: MTLTexture, in commands: MTLCommandBuffer) -> MTLTexture {
        if result?.width != source.width || result?.height != source.height || result?.pixelFormat != source.pixelFormat {
            guard MPSSupportsMTLDevice(device) else { return source }
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: source.pixelFormat, width: source.width, height: source.height, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead, .shaderWrite]
            d.storageMode = .private
            result = device.makeTexture(descriptor: d)
            filter = MPSImageGaussianBlur(device: device, sigma: TitleBackdrop.blur * Float(source.width) / 1024)
            filter?.edgeMode = .clamp
        }
        guard let result, let filter else { return source }
        filter.encode(commandBuffer: commands, sourceTexture: source, destinationTexture: result)
        return result
    }
}
