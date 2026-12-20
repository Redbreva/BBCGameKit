#!/usr/bin/env swift
// Reframe a static PNG icon onto the standard 1024x1024 Redbreva macOS squircle with drop shadow.
// Usage: swift Tools/reframe_icon.swift <input.png> <output.png> [cropInsetFraction]

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count >= 3 else {
    fputs("Usage: swift reframe_icon.swift <input.png> <output.png> [cropInsetFraction]\n", stderr)
    exit(1)
}

let inURL = URL(fileURLWithPath: args[1])
let outURL = URL(fileURLWithPath: args[2])
let cropFrac = args.count >= 4 ? (Double(args[3]).map { CGFloat(max(0, min(0.45, $0))) } ?? 0) : 0

guard let src = CGImageSourceCreateWithURL(inURL as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
    fputs("Failed to load \(inURL.path)\n", stderr)
    exit(2)
}

let full = CGRect(x: 0, y: 0, width: image.width, height: image.height)
let cropped: CGImage
if cropFrac > 0 {
    cropped = image.cropping(to: full.insetBy(dx: floor(full.width * cropFrac), dy: floor(full.height * cropFrac))) ?? image
} else {
    cropped = image
}

let size = 1024
let inset: CGFloat = 100
let rect = CGRect(x: inset, y: inset, width: CGFloat(size) - inset * 2, height: CGFloat(size) - inset * 2)
let path = CGPath(roundedRect: rect, cornerWidth: 185, cornerHeight: 185, transform: nil)

guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
      let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                          space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    fputs("Failed to create CGContext\n", stderr)
    exit(3)
}

ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.48))
ctx.setFillColor(CGColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1.0))
ctx.addPath(path)
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(path)
ctx.clip()
let iw = CGFloat(cropped.width), ih = CGFloat(cropped.height)
let scale = max(rect.width / iw, rect.height / ih)
let dw = iw * scale, dh = ih * scale
ctx.interpolationQuality = .high
ctx.draw(cropped, in: CGRect(x: rect.midX - dw * 0.5, y: rect.midY - dh * 0.5, width: dw, height: dh))
ctx.restoreGState()

guard let outImg = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fputs("Failed to encode \(outURL.path)\n", stderr)
    exit(4)
}
CGImageDestinationAddImage(dest, outImg, nil)
guard CGImageDestinationFinalize(dest) else {
    fputs("Failed to write \(outURL.path)\n", stderr)
    exit(5)
}
print("Reframed \(inURL.lastPathComponent) -> \(outURL.path) (cropInset=\(cropFrac))")
