import Foundation

// Draws the game's texture atlas with the Mac game's own code and saves it for the web build:
// atlas.txt (where each sprite and letter is) and atlas.raw (the pixels, one colour channel at a
// time, each byte stored as the change from the one before it so that gzip packs it well).
let out = URL(fileURLWithPath: CommandLine.arguments[1])
let atlas = Atlas.build()
let W = atlas.width

func box(_ r: AtlasRect) -> (Int, Int, Int, Int) {
    (Int((r.uv.x * Float(W)).rounded()), Int((r.uv.y * Float(atlas.height)).rounded()), Int(r.pixelSize.width), Int(r.pixelSize.height))
}

var lines: [String] = []
var bottom = 0
for (name, r) in atlas.rects.sorted(by: { $0.key < $1.key }) {
    let b = box(r)
    bottom = max(bottom, b.1 + b.3)
    lines.append("R \(name) \(b.0) \(b.1) \(b.2) \(b.3)")
}
for style in FontStyle.allCases {
    for (ch, g) in atlas.glyphs[style]!.sorted(by: { $0.key < $1.key }) {
        let b = box(g.rect)
        bottom = max(bottom, b.1 + b.3)
        lines.append("G \(style.rawValue) \(ch.unicodeScalars.first!.value) \(g.advance) \(g.descentPad) \(g.pad) \(b.0) \(b.1) \(b.2) \(b.3)")
    }
}
let H = min(atlas.height, (bottom + 4 + 63) / 64 * 64)
lines.insert("S \(W) \(H)", at: 0)
try lines.joined(separator: "\n").write(to: out.appendingPathComponent("atlas.txt"), atomically: true, encoding: .utf8)

var raw = [UInt8](repeating: 0, count: W * H * 4)
for c in 0..<4 {
    for y in 0..<H {
        var last: UInt8 = 0
        for x in 0..<W {
            let v = atlas.pixels[(y * W + x) * 4 + c]
            raw[c * W * H + y * W + x] = v &- last
            last = v
        }
    }
}
try Data(raw).write(to: out.appendingPathComponent("atlas.raw"))
print("atlas \(W) x \(H), \(atlas.rects.count) sprites")
