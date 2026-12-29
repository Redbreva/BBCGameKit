import AppKit

// Packs what a painted game needs into the two files the page loads: atlas.txt (a list) and atlas.raw (one block, stored as if it
// were a picture, because that is what the page unpacks). In the block are the game's files, as they are, and its lettering.
// The game's pictures go in a third, pictures.bin, for the browser to unpack.
//   Exporter <build folder> <game's folder> --files <file or folder>... --fonts <font>... --glyphs <font:size:shades>... --pictures <file or folder>...
// A file, folder or picture can be given another name: Resources=pictures.
let args = Array(CommandLine.arguments.dropFirst())
let out = URL(fileURLWithPath: args[0]), home = URL(fileURLWithPath: args[1])
func given(_ kind: String) -> [String] { Array(args.drop { $0 != "--" + kind }.dropFirst().prefix { !$0.hasPrefix("--") }) }
var block = Data(), lines: [String] = []

func put(_ d: Data) -> Int {
    let at = block.count
    block.append(d)
    block.append(Data(count: (16 - block.count % 16) % 16))
    return at
}

/// The files a name stands for: where each is, and what the game calls it.
func found(_ given: String) -> [(URL, String)] {
    let p = given.split(separator: "=").map(String.init), called = p.last!
    var folder: ObjCBool = false
    let u = p[0].hasPrefix("/") ? URL(fileURLWithPath: p[0]) : home.appendingPathComponent(p[0])
    guard FileManager.default.fileExists(atPath: u.path, isDirectory: &folder) else { fatalError("no \(p[0])") }
    guard folder.boolValue else { return [(u, called)] }
    return try! FileManager.default.subpathsOfDirectory(atPath: u.path).sorted().filter { !$0.hasPrefix(".") && !$0.contains("/.") }
        .map { (u.appendingPathComponent($0), called == "." ? $0 : called + "/" + $0) }
}
for name in given("files") {
    for (u, n) in found(name) {
        guard let d = try? Data(contentsOf: u) else { continue }        // a folder inside
        lines.append("F \(put(d)) \(d.count) \(n)")
    }
}

// Each font's letters, large, in a grid of cells: how much of each pixel is covered. Then the same again with every stroke thicker,
// covering 40% more, from which the page mixes the thickening that macOS gives small letters.
// Characters past the usual ones can follow the font's name and a colon. The system font has other shapes and distances at each size, so
// one with digits that line up is MonospacedDigitSystem-Bold@15, for that size and no other.
for entry in given("fonts") {
    let named = entry.split(separator: ":", maxSplits: 1).map(String.init), name = named[0], more = named.count > 1 ? Array(named[1].unicodeScalars) : []
    let sized = name.split(separator: "@").dropFirst().first.map { CGFloat(Double($0)!) }
    let em = sized.map { $0 * ($0 < 17 ? 4 : $0 < 24 ? 3 : 2) } ?? 96
    let weights: [String: NSFont.Weight] = ["Regular": .regular, "Semibold": .semibold, "Bold": .bold]
    func digits(_ size: CGFloat) -> NSFont {
        let f = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weights[String(name.split { "-@".contains($0) }[1])]!) as CTFont
        return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes(CTFontCopyFontDescriptor(f), [kCTFontOpticalSizeAttribute: sized!] as CFDictionary), size, nil) as NSFont
    }
    let font = sized != nil ? digits(em) : name.hasPrefix("MonospacedSystem-") ? NSFont.monospacedSystemFont(ofSize: em, weight: weights[String(name.split(separator: "-")[1])]!)
        : NSFont(name: name, size: em)!
    let measured = sized.map(digits) ?? font
    func width(_ s: String) -> Double { CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: measured])), nil, nil, nil) / measured.pointSize }
    // If its letters have widths of their own, only the space counts as a usual one.
    let even = width("i") == width("W"), usual = even ? 95 : 1, others = (even ? [] : (33..<127).map { UnicodeScalar($0)! }) + more
    let tall = Int(em) * 3 / 2, w = even ? 96 : tall, h = tall, left = Int(em) / 6, base = Int(em) * 7 / 6, columns = 16, first = 32
    let characters = (0..<usual).map { UnicodeScalar(first + $0)! } + others, count = characters.count
    let rows = (count + columns - 1) / columns, W = w * columns, H = h * rows
    func letters(_ stroke: Double) -> [UInt8] {
      var pixels = [UInt8](repeating: 0, count: W * H)
      pixels.withUnsafeMutableBytes { p in
        let c = CGContext(data: p.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W, space: CGColorSpaceCreateDeviceGray(),
                          bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        c.setAllowsFontSmoothing(false)
        c.setLineJoin(.round)        // or the sharp corners of an M grow spikes
        for i in 0..<count {
            let s = NSAttributedString(string: String(characters[i]), attributes: [.font: font, .foregroundColor: NSColor.white, .strokeWidth: -stroke])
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
    lines.append("M \(name) \(even ? font.maximumAdvancement.width / em : width(" ")) \(font.ascender / em) \(-font.descender / em) "
        + "\(Int(em)) \(w) \(h) \(left) \(base) \(columns) \(first) \(usual) \(put(Data(plain + letters(thick))))"
        + others.map { " \($0.value):\(width(String($0)))" }.joined())
    if even { continue }
    // And how much closer or further apart some pairs of them sit
    var pairs = ""
    for a in characters { for b in characters {
        let closer = width(String(a) + String(b)) - width(String(a)) - width(String(b))
        if abs(closer) > 1e-5 { pairs += String(format: " %d-%d:%.5f", a.value, b.value, closer) }
    } }
    if !pairs.isEmpty { lines.append("K \(name)" + pairs) }
}

// Letters with widths of their own, for a game that draws them into its own memory: the same as above, with how closely each pair of
// them sits, and how much thicker macOS makes them at each size, in five shades of ink from dark to bright, measured here.
//   font:size,size,...:other characters
for entry in given("glyphs") {
    let p = entry.split(separator: ":", maxSplits: 2).map(String.init), sizes = p[1].split(separator: ",").map { Double($0)! }
    let characters = (32..<127).map { UnicodeScalar($0)! } + (p.count > 2 ? Array(p[2].unicodeScalars) : [])
    let em: CGFloat = 96, w = 144, h = 144, left = 16, base = 112, columns = 16, rows = (characters.count + columns - 1) / columns, W = w * columns, H = h * rows
    // The system font has other shapes and distances at each size, so its come from the first of the sizes.
    let system = p[0] == "MonospacedDigitSystem-Bold", measured = system ? sizes[0] : 1000
    func font(_ size: Double) -> CTFont {
        guard system else { return CTFontCreateWithName(p[0] as CFString, size, nil) }
        let f = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .bold) as CTFont
        return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes(CTFontCopyFontDescriptor(f), [kCTFontOpticalSizeAttribute: sizes[0]] as CFDictionary), size, nil)
    }
    func line(_ s: String, _ f: CTFont, stroke: Double = 0) -> CTLine {
        CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, s as CFString, [kCTFontAttributeName: f, kCTForegroundColorFromContextAttributeName: kCFBooleanTrue!,
            kCTStrokeWidthAttributeName: -stroke] as CFDictionary))
    }
    let large = font(measured)
    func width(_ s: String) -> Double { CTLineGetTypographicBounds(line(s, large), nil, nil, nil) / measured }
    var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
    _ = CTLineGetTypographicBounds(line("A", large), &ascent, &descent, &leading)
    let strings = characters.map { String($0) }, widths = strings.map(width)
    var numbers = widths, pairs: [(Int, Double)] = []
    for (i, a) in strings.enumerated() {
        for (k, b) in strings.enumerated() {
            let closer = width(a + b) - widths[i] - widths[k]
            if abs(closer) > 1e-6 { pairs.append((i * strings.count + k, closer)) }
        }
    }
    numbers.append(Double(pairs.count))
    for (i, v) in pairs { numbers += [Double(i), v] }
    func paint(_ w: Int, _ h: Int, grey: Double = 1, smooth: Bool = false, _ draw: (CGContext) -> Void) -> [UInt8] {
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { b in
            let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.setAllowsFontSmoothing(smooth)
            c.setShouldSmoothFonts(smooth)
            c.setFillColor(red: grey, green: grey, blue: grey, alpha: 1)
            c.setStrokeColor(red: grey, green: grey, blue: grey, alpha: 1)
            draw(c)
        }
        return (0..<w * h).map { px[$0 * 4 + 3] }
    }
    func ink(_ p: [UInt8]) -> Double { p.reduce(0) { $0 + Double($1) } }
    func sheet(_ stroke: Double) -> [UInt8] {
        paint(W, H) { c in
            for (i, s) in strings.enumerated() {
                c.textPosition = CGPoint(x: i % columns * w + left, y: H - (i / columns * h + base))
                CTLineDraw(line(s, font(em), stroke: stroke), c)
            }
        }
    }
    let plain = sheet(0)
    var thin = 0.0, thick = 20.0
    for _ in 0..<12 { let middle = (thin + thick) / 2; if ink(sheet(middle)) < ink(plain) * 1.4 { thin = middle } else { thick = middle } }
    let sample = "Press SPACE BAR to play, Repton: 0123456789 Hamburgefonstiv"
    let mixes = sizes.map { size in
        "\(size):" + [0.04, 0.24, 0.46, 0.7, 1].map { light -> String in
            let grey = light <= 0.0031308 ? light * 12.92 : 1.055 * pow(light, 1 / 2.4) - 0.055, w = Int(width(sample) * size) + 40, h = Int(size * 2)
            func drawn(_ smooth: Bool) -> Double {
                ink(paint(w, h, grey: grey, smooth: smooth) { c in c.textPosition = CGPoint(x: 8, y: Int(size * 0.6)); CTLineDraw(line(sample, font(size)), c) })
            }
            return String(format: "%.4f", max(drawn(true) / drawn(false) - 1, 0) / 0.4)
        }.joined(separator: ",")
    }
    lines.append("G \(p[0]) \(ascent / measured) \(descent / measured) \(em) \(w) \(h) \(left) \(base) \(columns) "
        + "\(put(numbers.withUnsafeBytes { Data($0) } + Data(plain + sheet(thick)))) \(characters.map { String($0.value) }.joined(separator: ",")) " + mixes.joined(separator: " "))
}

// Pictures. The browser unpacks these itself: big ones with clear parts as a JPEG for the colours and a grey PNG for how solid each dot
// is, which come out much smaller, and the rest as PNG files. One that is a JPEG already stays as it is.
struct Packed: Encodable { var colours: [Int], solid: [Int]? = nil }
var packed: [Packed] = [], blobs = Data(), same: [Data: Packed] = [:]
func store(_ d: Data) -> [Int] { defer { blobs.append(d) }; return [blobs.count, d.count] }
func file(_ i: CGImage, _ kind: String, _ quality: Double = 1) -> Data {
    let d = NSMutableData(), to = CGImageDestinationCreateWithData(d, kind as CFString, 1, nil)!
    CGImageDestinationAddImage(to, i, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    CGImageDestinationFinalize(to)
    return d as Data
}
func image(_ px: [UInt8], _ w: Int, _ h: Int, channels: Int, _ info: CGImageAlphaInfo) -> CGImage {
    CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: channels * 8, bytesPerRow: w * channels,
            space: channels == 1 ? CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)! : CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: info.rawValue), provider: CGDataProvider(data: Data(px) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
}
for (u, n) in given("pictures").flatMap(found) where ["png", "jpg"].contains(u.pathExtension) {
    let whole = try Data(contentsOf: u)
    guard let from = CGImageSourceCreateWithURL(u as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(from, 0, nil) else { fatalError("can't read \(n)") }
    let w = i.width, h = i.height
    lines.append("I \(w) \(h) \(n)")
    if let p = same[whole] { packed.append(p); continue }
    if u.pathExtension == "jpg" { packed.append(Packed(colours: store(whole))); same[whole] = packed.last!; continue }
    // Its dots as red, green, blue and alpha, not multiplied by it
    var px = [UInt8](repeating: 0, count: w * h * 4)
    px.withUnsafeMutableBytes { b in
        CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    let solid = (0..<w * h).map { px[$0 * 4 + 3] }
    for k in 0..<w * h where solid[k] > 0 && solid[k] < 255 {
        for c in 0..<3 { px[k * 4 + c] = UInt8(min((Int(px[k * 4 + c]) * 255 + Int(solid[k]) / 2) / Int(solid[k]), 255)) }
    }
    var p = Packed(colours: [])
    let png = file(image(px, w, h, channels: 4, .last), "public.png")
    if w * h > 20000, solid.contains(where: { $0 < 255 }) {
        // The clear parts take the colours beside them, so that none of the JPEG's smudging shows at the edges
        var known = solid.map { $0 > 0 }, edge = (0..<w * h).filter { known[$0] }
        for _ in 0..<24 {
            var next: [Int: (Int, Int, Int, Int)] = [:]
            for k in edge {
                let x = k % w, y = k / w
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] where x + dx >= 0 && x + dx < w && y + dy >= 0 && y + dy < h {
                    let j = k + dx + dy * w
                    if known[j] { continue }
                    let t = next[j] ?? (0, 0, 0, 0)
                    next[j] = (t.0 + Int(px[k * 4]), t.1 + Int(px[k * 4 + 1]), t.2 + Int(px[k * 4 + 2]), t.3 + 1)
                }
            }
            for (j, t) in next { px[j * 4] = UInt8(t.0 / t.3); px[j * 4 + 1] = UInt8(t.1 / t.3); px[j * 4 + 2] = UInt8(t.2 / t.3); known[j] = true }
            edge = next.keys.sorted()
        }
        let mask = file(image(solid, w, h, channels: 1, .none), "public.png")
        // A picture that is hard to pack is worth a little more smudging
        for quality in [0.9, 0.8, 0.7] where p.colours.isEmpty {
            let jpeg = file(image(px, w, h, channels: 4, .noneSkipLast), "public.jpeg", quality)
            if jpeg.count + mask.count < png.count * 2 / 3 { p = Packed(colours: store(jpeg), solid: store(mask)) }
        }
    }
    if p.colours.isEmpty { p.colours = store(png.count < whole.count ? png : whole) }
    packed.append(p)
    same[whole] = p
}
try? FileManager.default.removeItem(at: out.appendingPathComponent("pictures.bin"))
if !packed.isEmpty {
    let list = try JSONEncoder().encode(packed)
    var n = UInt32(list.count).littleEndian
    try (Data(bytes: &n, count: 4) + list + blobs).write(to: out.appendingPathComponent("pictures.bin"))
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
print("\(lines.count) lines, \(block.count) bytes, \(blobs.count) bytes of pictures")
