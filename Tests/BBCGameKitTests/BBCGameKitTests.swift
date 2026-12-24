import BBCController
import BBCFrame
import CoreGraphics
import XCTest

private struct RecordingDrawer: BBCFrameDrawer {
    var rects: [(Float, Float, Float, Float, BBCRGBA)] = []
    var texts: [(String, Float, Float, Float, BBCRGBA)] = []

    mutating func bbcRect(x: Float, y: Float, w: Float, h: Float, color: BBCRGBA) {
        rects.append((x, y, w, h, color))
    }

    mutating func bbcCenteredText(_ text: String, x: Float, y: Float, size: Float, color: BBCRGBA) {
        texts.append((text, x, y, size, color))
    }
}

final class BBCGameKitTests: XCTestCase {
    private func makeDefaults(_ name: String) -> UserDefaults {
        let suite = "uk.co.redbreva.bbcgamekit.tests.\(name)"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return d
    }

    func testTwoModeCyclingRespectsControllerPresence() {
        var connected = false
        let monitor = BBCControllerMonitor(controllerPresenceProvider: { connected }, batteryProvider: { nil })
        let defaults = makeDefaults(#function)
        let session = BBCControllerSession(monitor: monitor, allowedModes: [.keys, .joystick], defaults: defaults)

        XCTAssertEqual(session.mode, .keys)
        XCTAssertFalse(session.canToggleF8)
        XCTAssertEqual(session.cycleMode(), .keys)

        connected = true
        XCTAssertTrue(session.canToggleF8)
        XCTAssertEqual(session.cycleMode(), .joystick)
        XCTAssertTrue(session.f8IsHighlighted)
        XCTAssertEqual(defaults.string(forKey: "controlMode"), "joystick")
        XCTAssertEqual(session.cycleMode(), .keys)
        XCTAssertFalse(session.f8IsHighlighted)
        XCTAssertEqual(defaults.string(forKey: "controlMode"), "keys")
    }

    func testThreeModeCyclingSkipsJoystickWhenDisconnected() {
        var connected = false
        let monitor = BBCControllerMonitor(controllerPresenceProvider: { connected }, batteryProvider: { nil })
        let defaults = makeDefaults(#function)
        let session = BBCControllerSession(monitor: monitor, allowedModes: [.keys, .mouse, .joystick], defaults: defaults)

        XCTAssertTrue(session.canToggleF8)
        XCTAssertEqual(session.cycleMode(), .mouse)
        XCTAssertEqual(session.cycleMode(), .keys)

        connected = true
        XCTAssertEqual(session.cycleMode(), .mouse)
        XCTAssertEqual(session.cycleMode(), .joystick)
        XCTAssertEqual(session.cycleMode(), .keys)
    }

    func testDisconnectAutoPausesPreservesPreferenceAndReconnectRestores() {
        var connected = true
        var bat: BBCControllerBattery? = BBCControllerBattery(percent: 60, isCharging: false)
        let monitor = BBCControllerMonitor(controllerPresenceProvider: { connected }, batteryProvider: { bat })
        let defaults = makeDefaults(#function)
        defaults.set("joystick", forKey: "controlMode")

        let session = BBCControllerSession(monitor: monitor, allowedModes: [.keys, .joystick], defaults: defaults)
        XCTAssertEqual(session.mode, .joystick)
        XCTAssertTrue(session.preferredJoystick)

        // Disconnect mid-game
        connected = false
        let dropped = session.tick(dt: 1.0 / 60.0, isPlaying: true, isPaused: false)
        XCTAssertTrue(dropped.modeChanged)
        XCTAssertTrue(dropped.shouldAutoPause)
        XCTAssertEqual(session.mode, .keys)
        XCTAssertEqual(session.pauseBanner, .disconnected)
        XCTAssertTrue(session.preferredJoystick)
        XCTAssertEqual(defaults.string(forKey: "controlMode"), "joystick")

        // Reconnect while paused (battery now low!)
        connected = true
        bat = BBCControllerBattery(percent: 10, isCharging: false)
        let back = session.tick(dt: 1.0 / 60.0, isPlaying: false, isPaused: true)
        XCTAssertTrue(back.modeChanged)
        XCTAssertTrue(back.didReconnect)
        XCTAssertEqual(session.mode, .joystick)
        XCTAssertEqual(session.pauseBanner, .reconnected)
        XCTAssertTrue(session.showLowBatteryBanner)
        XCTAssertEqual(session.lowBatteryToastPercent, 10)

        session.clearPauseBanner()
        XCTAssertEqual(session.pauseBanner, .none)
    }

    func testSelectsControllerOnConnect() {
        var connected = false
        let monitor = BBCControllerMonitor(controllerPresenceProvider: { connected }, batteryProvider: { nil })
        let defaults = makeDefaults(#function)
        func makeSession(_ on: Bool) -> BBCControllerSession {
            BBCControllerSession(monitor: monitor, defaults: defaults, selectsControllerOnConnect: on)
        }
        func tick(_ s: BBCControllerSession, playing: Bool = true) -> BBCControllerTickResult {
            s.tick(dt: 0.02, isPlaying: playing, isPaused: !playing)
        }

        // Off (the default): connecting changes nothing until F8
        let off = makeSession(false)
        connected = true
        XCTAssertFalse(tick(off).modeChanged)
        XCTAssertEqual(off.mode, .keys)

        // On: the first connection picks the controller, and isn't a reconnection
        connected = false
        let on = makeSession(true)
        XCTAssertFalse(tick(on).modeChanged)
        connected = true
        let first = tick(on)
        XCTAssertTrue(first.modeChanged)
        XCTAssertFalse(first.didReconnect)
        XCTAssertEqual(on.mode, .joystick)

        // A drop-out pauses, and coming back is a reconnection with its banner
        connected = false
        XCTAssertTrue(tick(on).shouldAutoPause)
        XCTAssertEqual(on.pauseBanner, .disconnected)
        connected = true
        let back = tick(on, playing: false)
        XCTAssertTrue(back.didReconnect && back.afterDropOut)
        XCTAssertEqual(on.pauseBanner, .reconnected)

        // Choosing keys while connected is respected
        on.selectMode(.keys)
        XCTAssertFalse(tick(on).modeChanged)
        XCTAssertEqual(on.mode, .keys)

        // Next run, the saved controller waking up after launch isn't "reconnected"
        on.selectMode(.joystick)
        connected = false
        let next = makeSession(true)
        _ = tick(next)
        connected = true
        let woke = tick(next)
        XCTAssertTrue(woke.didReconnect)
        XCTAssertFalse(woke.afterDropOut)
        XCTAssertEqual(next.mode, .joystick)
    }

    func testLowBatteryStartupPeriodicAndChargingDismissal() {
        let connected = true
        var bat: BBCControllerBattery? = BBCControllerBattery(percent: 20, isCharging: false)
        let monitor = BBCControllerMonitor(controllerPresenceProvider: { connected }, batteryProvider: { bat })
        let defaults = makeDefaults(#function)
        defaults.set("joystick", forKey: "controlMode")

        let session = BBCControllerSession(
            monitor: monitor,
            allowedModes: [.keys, .joystick],
            defaults: defaults,
            repeatInterval: 90.0,
            toastDuration: 4.5
        )
        // Startup trigger
        XCTAssertTrue(session.showLowBatteryBanner)
        XCTAssertEqual(session.lowBatteryToastPercent, 20)

        // Expires after 4.5s
        session.tick(dt: 5.0, isPlaying: true, isPaused: false)
        XCTAssertFalse(session.showLowBatteryBanner)

        // Does not re-trigger before 90s
        session.tick(dt: 60.0, isPlaying: true, isPaused: false)
        XCTAssertFalse(session.showLowBatteryBanner)

        // Re-triggers at >= 90s
        bat = BBCControllerBattery(percent: 10, isCharging: false)
        session.tick(dt: 30.0, isPlaying: true, isPaused: false)
        XCTAssertTrue(session.showLowBatteryBanner)
        XCTAssertEqual(session.lowBatteryToastPercent, 10)

        // Plugging in dismisses immediately
        bat = BBCControllerBattery(percent: 10, isCharging: true)
        session.tick(dt: 0.1, isPlaying: true, isPaused: false)
        XCTAssertFalse(session.showLowBatteryBanner)
        XCTAssertEqual(session.statusText(showNoController: false), "JOYSTICK (CHARGING 10%)")
    }

    func testStatusTextVariants() {
        var connected = false
        var bat: BBCControllerBattery? = nil
        let monitor = BBCControllerMonitor(controllerPresenceProvider: { connected }, batteryProvider: { bat })
        let defaults = makeDefaults(#function)
        let session = BBCControllerSession(monitor: monitor, allowedModes: [.keys, .joystick], defaults: defaults)

        XCTAssertEqual(session.statusText(showNoController: true), "KEYS (NO CONTROLLER)")
        XCTAssertEqual(session.statusText(showNoController: false), "KEYS")

        connected = true
        session.selectMode(.joystick)
        XCTAssertEqual(session.statusText(showNoController: true), "JOYSTICK")

        bat = BBCControllerBattery(percent: 80, isCharging: false)
        XCTAssertEqual(session.statusText(showNoController: false), "JOYSTICK (80%)")

        bat = BBCControllerBattery(percent: 90, isCharging: true)
        XCTAssertEqual(session.statusText(showNoController: false), "JOYSTICK (CHARGING 90%)")
    }

    func testFrameLayoutKeyStripAndOverlays() {
        let layout = FrameLayout.fit(CGSize(width: 1024, height: 832))
        XCTAssertEqual(layout.picture.width, 1024, accuracy: 0.1)
        XCTAssertEqual(layout.picture.height, 768, accuracy: 0.1)
        XCTAssertEqual(layout.strip.height, 64, accuracy: 0.1)

        let px = layout.picturePixels(viewSize: CGSize(width: 1024, height: 832), targetWidth: 2048, targetHeight: 1664)
        XCTAssertEqual(px.x, 0, accuracy: 0.1)
        XCTAssertEqual(px.y, 0, accuracy: 0.1)
        XCTAssertEqual(px.z, 2048, accuracy: 0.1)
        XCTAssertEqual(px.w, 1536, accuracy: 0.1)

        let f5Rect = KeyStrip.buttonRect(layout.strip, 4)
        let f5Center = CGPoint(x: f5Rect.midX, y: f5Rect.midY)
        XCTAssertEqual(KeyStrip.hit(layout.strip, f5Center), 4)
        XCTAssertEqual(KeyStrip.fKeyNumber(at: f5Center, in: layout.strip), 5)

        let endActive = StripKey.endGame(isActiveGame: true, state: .normal)
        XCTAssertEqual(endActive.title, "END GAME")
        XCTAssertEqual(endActive.status, "TITLE")
        let endTitle = StripKey.endGame(isActiveGame: false, state: .dim)
        XCTAssertEqual(endTitle.title, "TITLE")
        XCTAssertEqual(endTitle.status, "")

        var drawer = RecordingDrawer()
        KeyStrip.draw([endActive], into: &drawer, strip: layout.strip, hover: 0)
        XCTAssertFalse(drawer.rects.isEmpty)
        XCTAssertTrue(drawer.texts.contains { $0.0 == "END GAME" })

        var titleDrawer = RecordingDrawer()
        BBCTitle.draw("HI", into: &titleDrawer, cx: 512, cy: 500, width: 400, maxPixel: 8, rows: Array(repeating: BBCTitle.yellow, count: 8))
        XCTAssertFalse(titleDrawer.rects.isEmpty)

        var bannerDrawer = RecordingDrawer()
        BBCOverlay.drawLowBatteryBanner(percent: 15, time: 0.5, into: &bannerDrawer)
        XCTAssertEqual(bannerDrawer.rects.count, 2)
        XCTAssertTrue(bannerDrawer.texts.contains { $0.0 == "LOW CONTROLLER BATTERY: 15%" })

        var scaledBannerDrawer = RecordingDrawer()
        BBCOverlay.drawLowBatteryBanner(percent: 10, time: 0.5, viewWidth: 1280, viewHeight: 960, into: &scaledBannerDrawer)
        XCTAssertEqual(scaledBannerDrawer.rects.count, 2)
        XCTAssertTrue(scaledBannerDrawer.texts.contains { $0.0 == "LOW CONTROLLER BATTERY: 10%" })
    }

    func testTitlePanels() {
        XCTAssertEqual(TitlePanel.Style.standard(bbc: true), .solid)
        XCTAssertEqual(TitlePanel.Style.standard(bbc: false), .translucent)

        // One line of 20-point text 200 wide: padded all round, and centred
        var line = RecordingDrawer()
        TitlePanel.line(into: &line, cx: 512, y: 300, width: 200, size: 20, style: .translucent)
        XCTAssertEqual(line.rects.count, 1)
        XCTAssertEqual(line.rects[0].0, 398, accuracy: 0.01)
        XCTAssertEqual(line.rects[0].1, 287, accuracy: 0.01)
        XCTAssertEqual(line.rects[0].2, 228, accuracy: 0.01)
        XCTAssertEqual(line.rects[0].3, 37, accuracy: 0.01)
        XCTAssertEqual(line.rects[0].4.w, 0.7, accuracy: 0.001)

        // Three rows, twice the size
        var rows = RecordingDrawer()
        TitlePanel.rows(into: &rows, cx: 512, first: 400, last: 296, width: 536, scale: 2, style: .solid)
        XCTAssertEqual(rows.rects[0].1, 272, accuracy: 0.01)
        XCTAssertEqual(rows.rects[0].3, 176, accuracy: 0.01)

        // The panel covers every block of the title it goes behind
        var panel = RecordingDrawer(), title = RecordingDrawer()
        TitlePanel.bbcTitle("MONSTERS", into: &panel, cx: 512, cy: 520, width: 620, maxPixel: 13)
        BBCTitle.draw("MONSTERS", into: &title, cx: 512, cy: 520, width: 620, maxPixel: 13, rows: Array(repeating: BBCTitle.green, count: 8))
        let p = panel.rects[0]
        XCTAssertTrue(title.rects.allSatisfy { $0.0 > p.0 && $0.0 + $0.2 < p.0 + p.2 && $0.1 > p.1 && $0.1 + $0.3 < p.1 + p.3 })

        // Lines: four round a box, two on a banner, all inside its edges
        for (style, count) in [(TitlePanel.Style.bordered(BBCTitle.yellow), 5), (.ruled(top: BBCTitle.cyan, bottom: BBCTitle.red), 3)] {
            var box = RecordingDrawer()
            TitlePanel.box(into: &box, x: 10, y: 20, w: 300, h: 100, style: style)
            XCTAssertEqual(box.rects.count, count)
            XCTAssertTrue(box.rects.allSatisfy { $0.0 >= 10 && $0.0 + $0.2 <= 310 && $0.1 >= 20 && $0.1 + $0.3 <= 120 })
        }
    }

    func testStripPicture() throws {
        let strip = StripPicture()
        var look = StripLook(keys: [StripKey(label: "F1", title: "PLAY"), StripKey(label: "F2", title: "PAUSE", state: .dim)])
        let first = try XCTUnwrap(strip.image(look, width: 2048))
        XCTAssertEqual(first.width, 2048)
        XCTAssertEqual(first.height, 128)
        XCTAssertTrue(first === strip.image(look, width: 2048), "drawn again though nothing changed")
        look.hover = 0
        XCTAssertFalse(first === strip.image(look, width: 2048))

        // The middle of a red key's left edge is the library's own red
        let data = try XCTUnwrap(first.dataProvider?.data as Data?)
        let i = 64 * first.bytesPerRow + 28 * 4
        XCTAssertEqual(Int(data[i]), 186, accuracy: 2)
        XCTAssertEqual(Int(data[i + 1]), 36, accuracy: 2)
        XCTAssertEqual(Int(data[i + 2]), 22, accuracy: 2)
    }
}
