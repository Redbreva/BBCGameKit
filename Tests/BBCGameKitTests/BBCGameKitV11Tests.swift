import BBCAppShell
import BBCFrame
import BBCHighScores
import BBCIconMask
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest

final class BBCGameKitV11Tests: XCTestCase {
    func testHighScoreStoreSeedsQualifiesSortsCapsAndPersists() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bbcgamekit-hs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("scores.json")

        let seed = [
            BBCHighScoreEntry(name: "A&F", score: 1000),
            BBCHighScoreEntry(name: "BBC", score: 500),
        ]
        let store = BBCHighScoreStore(fileURL: file, maxEntries: 3, defaultHighest: 100, seed: seed)
        XCTAssertEqual(store.highest, 1000)
        XCTAssertTrue(store.qualifies(100))
        XCTAssertFalse(store.qualifies(0))

        XCTAssertEqual(store.insert(BBCHighScoreEntry(name: "MRK", score: 2500, level: 4)), 0)
        XCTAssertEqual(store.entries.count, 3)
        XCTAssertFalse(store.qualifies(500))
        XCTAssertTrue(store.qualifies(501))

        XCTAssertNil(store.insert(BBCHighScoreEntry(name: "LOW", score: 100)))
        XCTAssertEqual(store.entries.count, 3)

        let reloaded = BBCHighScoreStore<BBCHighScoreEntry>(fileURL: file, maxEntries: 3, seed: seed)
        XCTAssertEqual(reloaded.entries, store.entries)
        XCTAssertEqual(reloaded.highest, 2500)
    }

    func testHighScoreStoreInMemoryReloadAndPrettyPrint() throws {
        let seed = [
            BBCHighScoreEntry(name: "ACE", score: 1000),
            BBCHighScoreEntry(name: "BBC", score: 500),
        ]
        let memStore = BBCHighScoreStore<BBCHighScoreEntry>(fileURL: nil, maxEntries: 3, seed: seed)
        XCTAssertNil(memStore.fileURL)
        XCTAssertEqual(memStore.entries.count, 2)
        XCTAssertEqual(memStore.insert(BBCHighScoreEntry(name: "MAX", score: 2000)), 0)
        XCTAssertEqual(memStore.highest, 2000)
        memStore.save() // no-op when fileURL is nil
        memStore.reload()
        XCTAssertEqual(memStore.entries.count, 2)
        XCTAssertEqual(memStore.highest, 1000)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bbcgamekit-hs-pp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("scores.json")
        let diskStore = BBCHighScoreStore<BBCHighScoreEntry>(fileURL: file, maxEntries: 3, seed: seed, prettyPrint: true)
        diskStore.save()
        let text = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(text.contains("\n"))
        XCTAssertEqual(diskStore.insert(BBCHighScoreEntry(name: "TOP", score: 3000)), 0)
        diskStore.reload()
        XCTAssertEqual(diskStore.highest, 3000)
    }

    func testHighScoreSanitizeName() {
        XCTAssertEqual(BBCHighScoreStore<BBCHighScoreEntry>.sanitizeName("   "), "AAA")
        XCTAssertEqual(BBCHighScoreStore<BBCHighScoreEntry>.sanitizeName("ab", uppercase: true, padToLength: 3), "AB ")
        XCTAssertEqual(BBCHighScoreStore<BBCHighScoreEntry>.sanitizeName("ABCDEFGHIJKLMNO", maxLength: 6), "ABCDEF")
    }

    func testIconMaskWritesStandardSquircleAndCrop() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bbcgamekit-icon-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let out1 = dir.appendingPathComponent("icon1.png")
        let out2 = dir.appendingPathComponent("icon2.png")

        let ok1 = BBCIconMask.render(to: out1, rimColor: CGColor(red: 1, green: 0.8, blue: 0.2, alpha: 0.4)) { ctx, rect in
            ctx.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.9, alpha: 1.0))
            ctx.fill(rect)
        }
        XCTAssertTrue(ok1)

        guard let img1 = BBCIconMask.loadImage(at: out1) else {
            XCTFail("Expected output PNG")
            return
        }
        XCTAssertEqual(img1.width, 1024)
        XCTAssertEqual(img1.height, 1024)

        var px = [UInt8](repeating: 0, count: 1024 * 1024 * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: &px, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 1024 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            XCTFail("Could not inspect pixels")
            return
        }
        ctx.draw(img1, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
        // Corner pixel outside squircle & shadow must be transparent.
        XCTAssertEqual(px[(4 * 1024 + 4) * 4 + 3], 0)
        // Center pixel must be fully opaque.
        XCTAssertEqual(px[(512 * 1024 + 512) * 4 + 3], 255)

        let ok2 = BBCIconMask.renderImage(img1, to: out2, cropInsetFraction: 0.1)
        XCTAssertTrue(ok2)
        XCTAssertNotNil(BBCIconMask.loadImage(at: out2))
    }

    func testAppShellHandleStandardCLI() {
        var iconURL: URL?
        var snapURL: URL?
        XCTAssertFalse(BBCAppShell.handleStandardCLI(arguments: ["App"], onIcon: { iconURL = $0 }, onSnapshot: { snapURL = $0 }))
        XCTAssertNil(iconURL)
        XCTAssertNil(snapURL)

        XCTAssertTrue(BBCAppShell.handleStandardCLI(arguments: ["App", "--icon", "/tmp/a.png"], onIcon: { iconURL = $0 }))
        XCTAssertEqual(iconURL?.path, "/tmp/a.png")

        XCTAssertTrue(BBCAppShell.handleStandardCLI(arguments: ["App", "--snapshot", "/tmp/shots"], onSnapshot: { snapURL = $0 }))
        XCTAssertEqual(snapURL?.path, "/tmp/shots")
    }

    func testTitleLogoFillsItsPictureAndKeepsTheEdgesClear() throws {
        let style = TitleLogo.Style(fade: [(0, CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)), (1, CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))],
                                    glow: CGColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1))
        for text in ["SNAPPER", "STARSHIP COMMAND"] {
            let w = 600, h = 140
            let p = try XCTUnwrap(TitleLogo.pixels(text, width: w, height: h, style: style))
            XCTAssertEqual(p.count, w * h * 4)
            let solid = stride(from: 3, to: p.count, by: 4).filter { p[$0] == 255 }.count
            XCTAssertGreaterThan(solid, w * h / 8, text)
            // No letter runs off the picture
            for x in 0..<w { XCTAssertLessThan(p[x * 4 + 3], 128); XCTAssertLessThan(p[((h - 1) * w + x) * 4 + 3], 128) }
            for y in 0..<h { XCTAssertLessThan(p[y * w * 4 + 3], 128); XCTAssertLessThan(p[(y * w + w - 1) * 4 + 3], 128) }
        }
    }

    /// The page covers the picture where it should, both ways up, and an information page closes up to fit.
    func testPagePainterDrawsTheStandardPages() throws {
        let w = 512, h = 384
        func pixels(flipped: Bool, _ body: (inout PagePainter) -> Void) throws -> [UInt8] {
            let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            if flipped { ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: 1, y: -1) }
            PagePainter.draw(in: ctx, picture: CGRect(x: 0, y: 0, width: w, height: h), flipped: flipped, hires: false, body)
            return [UInt8](UnsafeRawBufferPointer(start: try XCTUnwrap(ctx.data), count: w * h * 4))
        }
        let title = TitlePage(title: "AVIATOR", titleRows: Array(repeating: BBCTitle.yellow, count: 8), tagline: "A TAGLINE",
                              rows: [.init("ACE", "1000"), .init("PILOT", "500")], hint: "F6 CONTROLS")
        let up = try pixels(flipped: false) { $0.draw(title, logo: nil, bright: true) }
        XCTAssertEqual(up, try pixels(flipped: true) { $0.draw(title, logo: nil, bright: true) })
        // The lettering is in the top half and nothing is drawn in the clear middle
        let yellow = stride(from: 0, to: w * h / 2 * 4, by: 4).filter { up[$0] > 250 && up[$0 + 1] > 250 && up[$0 + 2] < 5 }.count
        XCTAssertGreaterThan(yellow, 5000)
        XCTAssertEqual(up[((h - 180) * w + w / 2) * 4 + 3], 0)

        let long = InfoPage("CONTROLS", sections: [.init("KEYS", rows: (0..<40).map { .init("KEY \($0)", "DOES THIS") })], foot: "SPACE TO PLAY")
        let page = try pixels(flipped: false) { $0.draw(long) }
        // Between the last row and the foot
        for x in 0..<w { XCTAssertEqual(page[((h - 40) * w + x) * 4], 0) }
    }

    func testTitleBackdropSoftensAnEdgeAndKeepsFlatColour() throws {
        let picture = try XCTUnwrap(TitleBackdrop.picture { ctx in
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 512, y: 0, width: 512, height: 768))
        })
        XCTAssertEqual(picture.width, 1024)
        XCTAssertEqual(picture.height, 768)
        let data = try XCTUnwrap(picture.dataProvider?.data as Data?), row = 400 * picture.bytesPerRow
        func light(_ x: Int) -> Int { Int(data[row + x * 4]) }
        XCTAssertEqual(light(100), 0)
        XCTAssertEqual(light(900), 255)
        XCTAssertTrue((1...254).contains(light(511)), "the edge should be soft")
        XCTAssertEqual(light(500), 0, "but only a little")
    }
}
