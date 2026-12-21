import BBCAppShell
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
}
