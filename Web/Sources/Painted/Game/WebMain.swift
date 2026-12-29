import AppleShims

@_extern(wasm, module: "env", name: "js_fullscreen") func js_fullscreen()

/// What the page asks of a game that paints its picture with Core Graphics. The game's own Join.swift has a class that does this,
/// and a makeGame() that makes one.
protocol PaintedGame: AnyObject {
    /// One frame, in a view of this size in points, with y down.
    func drawFrame(_ ctx: CGContext, _ size: CGSize)
    /// A key by its Mac key code. A game that wants repeats, or the characters typed, takes keyDown and keyUp instead.
    func key(_ code: UInt16, down: Bool)
    func keyDown(_ k: WebKey)
    func keyUp(_ k: WebKey)
    /// Text pasted into the page.
    func paste(_ s: String)
    func modifiers(shift: Bool, control: Bool)
    /// kind: 0 move, 1 down, 2 up, 3 left the page. p is in the view's points, y down.
    func mouse(_ kind: Int32, _ button: Int, _ p: CGPoint)
    /// A letter with Command or Ctrl. True if the game takes it, and the browser is not to.
    func command(_ letter: String) -> Bool
    /// The page has lost the keyboard.
    func leave()
    /// The page has gone to full screen, or come back.
    func fullscreen(_ on: Bool)
    /// How many of the number keys, counting from 1, are the game's own now and not function keys.
    var numberKeysInPlay: Int { get }
    /// 0 score, 1 lives, 2 wave, 3 enemies, 4 stage of the game (0 title, 1 playing, 2 initials, 3 over), 5 display (0 Hi-Res, 2 the
    /// original), 6 paused, 7 player x.
    func testState(_ which: Int32) -> Double
    /// A help or a hindrance for a test, whatever the game has.
    func testSet(_ which: Int32, _ value: Int)
}

/// What a game's NSEvent becomes: a key going down or up.
public struct WebKey {
    public var keyCode: UInt16, isARepeat = false, characters: String?, modifierFlags = NSEvent.ModifierFlags()
    public var charactersIgnoringModifiers: String? { characters }
}
extension PaintedGame {
    func key(_ code: UInt16, down: Bool) {}
    func keyDown(_ k: WebKey) { if !k.isARepeat { key(k.keyCode, down: true) } }
    func keyUp(_ k: WebKey) { key(k.keyCode, down: false) }
    func paste(_ s: String) {}
    func command(_ letter: String) -> Bool { false }
}

/// Keeps a value the Mac games share between threads. The page has only one. (AppleShims has the kind that keeps nothing.)
final class OSAllocatedUnfairLock<State> {
    private var state: State
    init(initialState: State) { state = initialState }
    func withLock<R>(_ body: (inout State) throws -> R) rethrows -> R { try body(&state) }
    func withLockIfAvailable<R>(_ body: (inout State) throws -> R) rethrows -> R? { try body(&state) }
}

nonisolated(unsafe) var game: PaintedGame!
nonisolated(unsafe) let canvas = CGContext()
nonisolated(unsafe) var viewHeight = 832.0
nonisolated(unsafe) var inbox = UnsafeMutableRawPointer.allocate(byteCount: 1 << 18, alignment: 16)

/// Memory for the page to leave things in: the list of files at the start, the controller's readings later.
@_expose(wasm, "inbox_address") @_cdecl("inbox_address")
public func inboxAddress() -> Int32 { wasmAddress(inbox) }

func inboxText(_ count: Int32) -> String { String(decoding: UnsafeRawBufferPointer(start: inbox, count: Int(count)), as: UTF8.self) }

@_expose(wasm, "game_start") @_cdecl("game_start")
public func gameStart(_ bytes: Int32) {
    WebFiles.open(inboxText(bytes))
    game = makeGame()
}

@_expose(wasm, "game_frame") @_cdecl("game_frame")
public func gameFrame(_ dt: Double, _ w: Double, _ h: Double, _ pw: Int32, _ ph: Int32) {
    WebClock.move(dt)
    viewHeight = h
    canvas.begin(scaleX: Double(pw) / max(1, w), scaleY: Double(ph) / max(1, h))
    game.drawFrame(canvas, CGSize(width: w, height: h))
    canvas.show()
    CHHapticEngine.webFrame(dt)
}

/// down: 0 up, 1 down, 2 still down and repeating.
@_expose(wasm, "game_key") @_cdecl("game_key")
public func gameKey(_ code: Int32, _ down: Int32, _ character: Int32) {
    var typed = character > 0 ? UnicodeScalar(UInt32(character)).map { String(Character($0)) } : nil
    if down == 1 { lastTyped = (code, typed) } else if lastTyped.0 == code { typed = lastTyped.1 }        // the page says which only once
    // The Mac gives these characters too
    typed = typed ?? [36: "\r", 76: "\r", 53: "\u{1B}", 51: "\u{7F}"][code]
    let k = WebKey(keyCode: UInt16(code), isARepeat: down == 2, characters: typed, modifierFlags: flags)
    if down == 0 { game.keyUp(k) } else { game.keyDown(k) }
}
nonisolated(unsafe) var lastTyped: (Int32, String?) = (-1, nil)
nonisolated(unsafe) var flags = NSEvent.ModifierFlags()

@_expose(wasm, "game_paste") @_cdecl("game_paste")
public func gamePaste(_ bytes: Int32) { game.paste(inboxText(bytes)) }

/// A letter with Command or Ctrl: the browser's, unless the game wants it.
@_expose(wasm, "game_command") @_cdecl("game_command")
public func gameCommand(_ character: Int32) -> Int32 {
    UnicodeScalar(UInt32(max(character, 0))).map { game.command(String(Character($0))) } == true ? 1 : 0
}

@_expose(wasm, "game_typing") @_cdecl("game_typing")
public func gameTyping() -> Int32 { Int32(game.numberKeysInPlay) }

@_expose(wasm, "game_modifiers") @_cdecl("game_modifiers")
public func gameModifiers(_ shift: Int32, _ control: Int32, _ capsLock: Int32) {
    flags = NSEvent.ModifierFlags().union(shift != 0 ? .shift : []).union(control != 0 ? .control : []).union(capsLock != 0 ? .capsLock : [])
    game.modifiers(shift: shift != 0, control: control != 0)
}

/// The page counts y up from the bottom, for the other games.
@_expose(wasm, "game_mouse") @_cdecl("game_mouse")
public func gameMouse(_ kind: Int32, _ button: Int32, _ x: Double, _ y: Double, _ delta: Double) {
    game.mouse(kind, Int(button), CGPoint(x: x, y: viewHeight - y))
}

@_expose(wasm, "game_leave") @_cdecl("game_leave")
public func gameLeave() { game.leave() }

@_expose(wasm, "game_fullscreen") @_cdecl("game_fullscreen")
public func gameFullscreen(_ on: Int32) { game.fullscreen(on != 0) }

@_expose(wasm, "pad_connect") @_cdecl("pad_connect")
public func padConnect(_ kind: Int32) { GCController.webConnect(kind: kind) }

/// 21 floats are in the inbox: 17 buttons and 4 axes.
@_expose(wasm, "pad_update") @_cdecl("pad_update")
public func padUpdate() {
    let v = UnsafeRawPointer(inbox).assumingMemoryBound(to: Float.self)
    GCController.webUpdate(v)
    GCExtendedGamepad.webSticks(v)
}

@_expose(wasm, "audio_render") @_cdecl("audio_render")
public func audioRender(_ frames: Int32) -> Int32 { wasmAddress(WebAudio.render(Int(frames))) }

@_expose(wasm, "test_state") @_cdecl("test_state")
public func testState(_ which: Int32) -> Double { game.testState(which) }

@_expose(wasm, "test_set") @_cdecl("test_set")
public func testSet(_ which: Int32, _ value: Int32) { game.testSet(which, Int(value)) }
