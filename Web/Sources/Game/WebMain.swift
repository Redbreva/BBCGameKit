import AppleShims
import BBCFrame

@_extern(wasm, module: "env", name: "js_fullscreen") func js_fullscreen()

/// What main.swift's window and view do on the Mac: pass events to the game and draw each frame.
/// The game's own Join.swift adds isTyping, testState and testSet.
final class WebGame: GameSceneHost {
    let input = InputManager()
    let audio = AudioEngine()
    let frame = FrameData()
    let renderer: Renderer
    let scene: GameScene
    var layout = FrameLayout.fit(CGSize(width: 1024.0, height: 832.0))

    init(atlasText: String) {
        renderer = Renderer(atlas: Atlas(text: atlasText))
        scene = GameScene(renderer: renderer, audio: audio, input: input)
        scene.restoreDisplayMode()
        scene.host = self
        audio.start()
    }

    func toggleFullscreen() { js_fullscreen() }
    func quitApp() {}

    func draw(dt: Double, size: CGSize, pixels: (w: Int, h: Int)) {
        layout = FrameLayout.fit(size)
        let perPoint = Double(pixels.h) / max(1, size.height)
        scene.stripRect = layout.strip
        scene.hostViewSize = size
        scene.update(dt: dt, viewPoints: layout.picture.size, pixelHeight: layout.picture.height * perPoint)
        show(size: size, pixels: pixels)
    }

    func show(size: CGSize, pixels: (w: Int, h: Int)) {
        scene.buildFrame(frame)
        frame.picturePx = layout.picturePixels(viewSize: size, targetWidth: pixels.w, targetHeight: pixels.h)
        renderer.render(frame)
    }

    /// kind: 0 move, 1 down, 2 up, 3 left the page. p is in the page's points, y up.
    func mouse(_ kind: Int32, _ button: Int, _ p: CGPoint, _ delta: Double) {
        let inPicture = CGPoint(x: p.x - layout.picture.minX, y: p.y - layout.picture.minY)
        switch kind {
        case 0:
            scene.stripHover = KeyStrip.hit(layout.strip, p)
            if !layout.strip.contains(p) { input.mouseMoved(to: inPicture, delta: delta) }
        case 1:
            if layout.strip.contains(p) {
                if button == 0, let f = KeyStrip.fKeyNumber(at: p, in: layout.strip) { scene.pressKey(f) }
                return
            }
            input.mouseMoved(to: inPicture, delta: 10)
            input.mouseButton(button, down: true)
        case 2: input.mouseButton(button, down: false)
        default: scene.stripHover = nil
        }
    }
}

/// How many number keys, counting from 1, a game uses in play. Games that use some have a `numberKeysInPlay` of their own in Join.swift.
protocol MaybeNumberKeys {}
extension MaybeNumberKeys { var numberKeysInPlay: Int { 0 } }
extension WebGame: MaybeNumberKeys {}

/// Keys held down long enough to repeat, and letters pressed with Command or Ctrl. Games that use them have their own in Join.swift.
protocol MaybeMoreKeys {}
extension MaybeMoreKeys {
    func keyRepeated(_ code: UInt16) {}
    /// True if the game has a use for it, which stops the browser having it too.
    func command(_ letter: Character) -> Bool { false }
}
extension WebGame: MaybeMoreKeys {}

nonisolated(unsafe) var game: WebGame!
nonisolated(unsafe) var inbox = UnsafeMutableRawPointer.allocate(byteCount: 1 << 18, alignment: 16)

/// Memory for the page to leave things in: the atlas text at the start, the controller's readings later.
@_expose(wasm, "inbox_address") @_cdecl("inbox_address")
public func inboxAddress() -> Int32 { wasmAddress(inbox) }

@_expose(wasm, "game_start") @_cdecl("game_start")
public func gameStart(_ atlasBytes: Int32) {
    let text = String(decoding: UnsafeRawBufferPointer(start: inbox, count: Int(atlasBytes)), as: UTF8.self)
    game = WebGame(atlasText: text)
}

@_expose(wasm, "game_frame") @_cdecl("game_frame")
public func gameFrame(_ dt: Double, _ w: Double, _ h: Double, _ pw: Int32, _ ph: Int32) {
    game.draw(dt: dt, size: CGSize(width: w, height: h), pixels: (Int(pw), Int(ph)))
    CHHapticEngine.webFrame(dt)
}

/// A key by its Mac key code, and the character it types (0 for none). down: 0 up, 1 down, 2 still down and repeating.
@_expose(wasm, "game_key") @_cdecl("game_key")
public func gameKey(_ code: Int32, _ down: Int32, _ character: Int32) {
    if down == 0 { game.input.keyUp(UInt16(code)); return }
    if down == 2 { game.keyRepeated(UInt16(code)); return }
    let text = character > 0 ? UnicodeScalar(UInt32(character)).map { String(Character($0)) } : nil
    game.input.keyDown(UInt16(code), characters: text)
}

@_expose(wasm, "game_command") @_cdecl("game_command")
public func gameCommand(_ character: Int32) -> Int32 {
    UnicodeScalar(UInt32(character)).map { game.command(Character($0)) } == true ? 1 : 0
}

/// How many of the number keys, counting from 1, are the game's own now and not function keys: all twelve while initials are typed.
@_expose(wasm, "game_typing") @_cdecl("game_typing")
public func gameTyping() -> Int32 { game.isTyping ? 12 : Int32(game.numberKeysInPlay) }

@_expose(wasm, "game_modifiers") @_cdecl("game_modifiers")
public func gameModifiers(_ shift: Int32, _ control: Int32, _ capsLock: Int32) {
    var f: NSEvent.ModifierFlags = []
    if shift != 0 { f.insert(.shift) }
    if control != 0 { f.insert(.control) }
    if capsLock != 0 { f.insert(.capsLock) }
    game.input.flagsChanged(f)
}

@_expose(wasm, "game_mouse") @_cdecl("game_mouse")
public func gameMouse(_ kind: Int32, _ button: Int32, _ x: Double, _ y: Double, _ delta: Double) {
    game.mouse(kind, Int(button), CGPoint(x: x, y: y), delta)
}

/// The page has lost the keyboard: pause, as the Mac game does when another app comes forward.
@_expose(wasm, "game_leave") @_cdecl("game_leave")
public func gameLeave() {
    game.scene.pauseIfPlaying()
    game.input.clearAll()
}

@_expose(wasm, "pad_connect") @_cdecl("pad_connect")
public func padConnect(_ kind: Int32) { GCController.webConnect(kind: kind) }

/// 21 floats are in the inbox: 17 buttons and 4 axes.
@_expose(wasm, "pad_update") @_cdecl("pad_update")
public func padUpdate() { GCController.webUpdate(UnsafeRawPointer(inbox).assumingMemoryBound(to: Float.self)) }

@_expose(wasm, "audio_render") @_cdecl("audio_render")
public func audioRender(_ frames: Int32) -> Int32 { wasmAddress(WebAudio.render(Int(frames))) }

// MARK: For the tests. Each game answers these in its own Join.swift.

/// 0 score, 1 lives, 2 wave, 3 enemies, 4 stage of the game (0 title, 1 playing, 2 initials, 3 over), 5 display (0 Hi-Res, 2 BBC), 6 paused, 7 player x.
@_expose(wasm, "test_state") @_cdecl("test_state")
public func testState(_ which: Int32) -> Double {
    which == 5 ? game.scene.displayMode == .modern ? 0 : 2 : game.testState(which)
}

/// A help or a hindrance for a test, whatever the game has.
@_expose(wasm, "test_set") @_cdecl("test_set")
public func testSet(_ which: Int32, _ value: Int32) { game.testSet(which, Int(value)) }
