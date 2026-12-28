import AppleShims
import BBCFrame

@_extern(wasm, module: "env", name: "js_draw")
func js_draw(_ world: Int32, _ worldCount: Int32, _ hud: Int32, _ hudCount: Int32, _ overlay: Int32, _ overlayCount: Int32,
             _ more: Int32, _ moreCount: Int32, _ uniforms: Int32)

@_extern(wasm, module: "env", name: "js_field")
func js_field(_ pixels: Int32, _ width: Int32, _ height: Int32)

@_extern(wasm, module: "env", name: "js_screen")
func js_screen(_ pixels: Int32, _ width: Int32, _ height: Int32)

/// The artwork's layout, read from atlas.txt. The pixels go straight from the page to WebGL.
final class Atlas {
    private(set) var width = 1
    private(set) var height = 1
    private(set) var rects: [String: AtlasRect] = [:]
    private(set) var glyphs: [FontStyle: [Character: Glyph]] = [:]

    func rect(_ name: String) -> AtlasRect { rects[name] ?? rects["white"]! }

    init(text: String) {
        func place(_ f: ArraySlice<Substring>) -> AtlasRect {
            let n = f.map { Float($0)! }, W = Float(width), H = Float(height)
            return AtlasRect(uv: SIMD4(n[0] / W, n[1] / H, (n[0] + n[2]) / W, (n[1] + n[3]) / H),
                             pixelSize: CGSize(width: CGFloat(n[2]), height: CGFloat(n[3])))
        }
        for line in text.split(separator: "\n") {
            let f = line.split(separator: " ")
            switch f[0] {
            case "S":
                width = Int(f[1])!
                height = Int(f[2])!
            case "R": rects[String(f[1])] = place(f[2...])
            case "G":
                let r = place(f[6...])
                glyphs[FontStyle(rawValue: Int(f[1])!)!, default: [:]][Character(UnicodeScalar(UInt32(f[2])!)!)] =
                    Glyph(rect: r, advance: Double(f[3])!, cell: r.pixelSize, descentPad: Double(f[4])!, pad: Double(f[5])!)
            default: break
            }
        }
    }
}

/// True for a title page whose picture is blurred behind the lettering. Games that do this have a `soft` of their own in FrameData.
protocol MaybeSoft {}
extension MaybeSoft { var soft: Bool { false } }
extension FrameData: MaybeSoft {}

/// More that some games' pictures have. Those games have these of their own in FrameData, from their Join.swift.
protocol MaybeMore {}
extension MaybeMore {
    /// The play field in the picture (left, top, right, bottom, from 0 to 1), when the world must be drawn only inside it.
    var playField: SIMD4<Float> { .zero }
    /// Four more numbers for the final picture's shader.
    var twist: SIMD4<Float> { .zero }
    /// Sprites drawn over the lettering, in games whose lettering goes on the finished picture (`onTop` in look.js).
    var hudSprites: [SpriteInstance] { [] }
    /// A whole screen of pixels the game has drawn itself, shown instead of the backdrop and the world.
    var screen: (pixels: [UInt8], width: Int, height: Int)? { nil }
}
extension FrameData: MaybeMore {}

/// Hands each frame to the page, which draws it with WebGL (page/render.js).
final class Renderer {
    let atlas: Atlas
    private let maxInstances = 24_000
    private let terrainFloats = MemoryLayout<TerrainUniforms>.stride / 4
    private var uniforms: [Float]

    init(atlas: Atlas) {
        self.atlas = atlas
        uniforms = [Float](repeating: 0, count: 36 + terrainFloats)
    }

    func setEmptyField() {}

    /// The shape of the ground, for games whose backdrop needs it: four numbers for each pixel. The game's Join.swift calls this.
    func setField(_ pixels: [Float], width: Int, height: Int) {
        pixels.withUnsafeBytes { js_field(wasmAddress($0.baseAddress), Int32(width), Int32(height)) }
    }

    func render(_ frame: FrameData) {
        func put(_ v: SIMD4<Float>, _ i: Int) { for k in 0..<4 { uniforms[i + k] = v[k] } }
        put(frame.worldXform, 0)
        put(frame.hudXform, 4)
        put(frame.overlayXform, 8)
        put(frame.picturePx, 12)
        put(frame.composite.a, 16)
        put(frame.composite.flash, 20)
        put(frame.playField, 24)
        put(frame.twist, 28)
        uniforms[32] = frame.terrain == nil ? 0 : 1
        uniforms[33] = frame.soft ? TitleBackdrop.blur : 0
        let screen = frame.screen
        uniforms[34] = screen == nil ? 0 : 1
        if let s = screen {
            s.pixels.withUnsafeBytes { js_screen(wasmAddress($0.baseAddress), Int32(s.width), Int32(s.height)) }
        }
        if let t = frame.terrain {
            withUnsafeBytes(of: t) { raw in
                let f = raw.bindMemory(to: Float.self)
                for i in 0..<terrainFloats { uniforms[36 + i] = f[i] }
            }
        }
        let nw = min(frame.world.count, maxInstances)
        let nh = min(frame.hud.count, maxInstances - nw)
        let no = min(frame.overlay.count, maxInstances - nw - nh)
        let more = frame.hudSprites, nm = min(more.count, maxInstances - nw - nh - no)
        frame.world.withUnsafeBytes { w in
            frame.hud.withUnsafeBytes { h in
                frame.overlay.withUnsafeBytes { o in
                    more.withUnsafeBytes { m in
                        uniforms.withUnsafeBytes { u in
                            js_draw(wasmAddress(w.baseAddress), Int32(nw), wasmAddress(h.baseAddress), Int32(nh),
                                    wasmAddress(o.baseAddress), Int32(no), wasmAddress(m.baseAddress), Int32(nm), wasmAddress(u.baseAddress))
                        }
                    }
                }
            }
        }
    }
}
