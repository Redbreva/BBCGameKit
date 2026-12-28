import AppKit

// Packs what a painted game needs into the two files the page loads: atlas.txt (a list) and atlas.raw (one block, stored as if it
// were a picture, because that is what the page unpacks). In the block are the game's files, as they are, and its lettering.
//   Exporter <build folder> <game's folder> <file or folder>... -- <font>...
let args = Array(CommandLine.arguments.dropFirst())
let out = URL(fileURLWithPath: args[0]), home = URL(fileURLWithPath: args[1])
let split = args.firstIndex(of: "--")!
var block = Data(), lines: [String] = []

func put(_ d: Data) -> Int {
    let at = block.count
    block.append(d)
    block.append(Data(count: (16 - block.count % 16) % 16))
    return at
}

for name in args[2..<split] {
    var folder: ObjCBool = false
    let u = home.appendingPathComponent(name)
    guard FileManager.default.fileExists(atPath: u.path, isDirectory: &folder) else { fatalError("no \(name)") }
    let names = folder.boolValue
        ? try FileManager.default.subpathsOfDirectory(atPath: u.path).sorted().filter { !$0.hasPrefix(".") && !$0.contains("/.") }.map { name + "/" + $0 }
        : [name]
    for n in names {
        guard let d = try? Data(contentsOf: home.appendingPathComponent(n)) else { continue }        // a folder inside
        lines.append("F \(put(d)) \(d.count) \(n)")
    }
}

// Each font's letters, large, in a grid of cells: how much of each pixel is covered. Then the same again with every stroke thicker,
// covering 40% more, from which the page mixes the thickening that macOS gives small letters.
for name in args[(split + 1)...] {
    let em: CGFloat = 96, w = 96, h = 144, left = 16, base = 112, columns = 16, first = 32, count = 95
    let weights: [String: NSFont.Weight] = ["Regular": .regular, "Bold": .bold]
    let font = name.hasPrefix("MonospacedSystem-") ? NSFont.monospacedSystemFont(ofSize: em, weight: weights[String(name.split(separator: "-")[1])]!)
        : NSFont(name: name, size: em)!
    let rows = (count + columns - 1) / columns, W = w * columns, H = h * rows
    func letters(_ stroke: Double) -> [UInt8] {
      var pixels = [UInt8](repeating: 0, count: W * H)
      pixels.withUnsafeMutableBytes { p in
        let c = CGContext(data: p.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W, space: CGColorSpaceCreateDeviceGray(),
                          bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        c.setAllowsFontSmoothing(false)
        for i in 0..<count {
            let s = NSAttributedString(string: String(UnicodeScalar(first + i)!), attributes: [.font: font, .foregroundColor: NSColor.white, .strokeWidth: -stroke])
            c.textPosition = CGPoint(x: i % columns * w + left, y: H - (i / columns * h + base))
            CTLineDraw(CTLineCreateWithAttributedString(s), c)
        }
      }
      return pixels
    }
    func ink(_ p: [UInt8]) -> Double { p.reduce(0) { $0 + Double($1) } }
    let plain = letters(0)
    var thin = 0.0, thick = 20.0        // a stroke round each letter, in hundredths of the font's size
    for _ in 0..<12 {
        let middle = (thin + thick) / 2
        if ink(letters(middle)) < ink(plain) * 1.4 { thin = middle } else { thick = middle }
    }
    lines.append("M \(name) \(font.maximumAdvancement.width / em) \(font.ascender / em) \(-font.descender / em) "
        + "\(Int(em)) \(w) \(h) \(left) \(base) \(columns) \(first) \(count) \(put(Data(plain + letters(thick))))")
}

let W = 1024, H = (block.count + W * 4 - 1) / (W * 4)
block.append(Data(count: W * H * 4 - block.count))
lines.insert("S \(W) \(H)", at: 0)
try lines.joined(separator: "\n").write(to: out.appendingPathComponent("atlas.txt"), atomically: true, encoding: .utf8)
let b = [UInt8](block)
var raw = [UInt8](repeating: 0, count: b.count)
for c in 0..<4 {
    for y in 0..<H {
        var last: UInt8 = 0
        for x in 0..<W {
            let v = b[(y * W + x) * 4 + c]
            raw[c * W * H + y * W + x] = v &- last
            last = v
        }
    }
}
try Data(raw).write(to: out.appendingPathComponent("atlas.raw"))
print("\(lines.count) lines, \(block.count) bytes")
