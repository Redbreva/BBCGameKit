import AppleShims

@_extern(wasm, module: "env", name: "js_fullscreen") func js_fullscreen()

/// What the page asks of a game that paints its picture with Core Graphics. The game's own Join.swift has a class that does this,
/// and a makeGame() that makes one.
protocol PaintedGame: AnyObject {
    /// One frame, in a view of this size in points, with y down.
    func drawFrame(_ ctx: CGContext, _ size: CGSize)
    /// A key by its Mac key code.
    func key(_ code: UInt16, down: Bool)
    func modifiers(shift: Bool, control: Bool)
    /// kind: 0 move, 1 down, 2 up, 3 left the page. p is in the view's points, y down.
    func mouse(_ kind: Int32, _ button: Int, _ p: CGPoint)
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

/// Keeps a value the Mac games share between threads. The page has only one. (AppleShims has the kind that keeps nothing.)
final class OSAllocatedUnfairLock<State> {
    private var state: State
    init(initialState: State) { state = initialState }
    func withLock<R>(_ body: (inout State) throws -> R) rethrows -> R { try body(&state) }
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
    WebClock.now += dt
    viewHeight = h
    canvas.begin(scaleX: Double(pw) / max(1, w), scaleY: Double(ph) / max(1, h))
    game.drawFrame(canvas, CGSize(width: w, height: h))
    canvas.show()
}

/// down: 0 up, 1 down, 2 still down and repeating.
@_expose(wasm, "game_key") @_cdecl("game_key")
public func gameKey(_ code: Int32, _ down: Int32, _ character: Int32) {
    if down != 2 { game.key(UInt16(code), down: down == 1) }
}

/// A letter with Command or Ctrl: the browser's.
@_expose(wasm, "game_command") @_cdecl("game_command")
public func gameCommand(_ character: Int32) -> Int32 { 0 }

@_expose(wasm, "game_typing") @_cdecl("game_typing")
public func gameTyping() -> Int32 { Int32(game.numberKeysInPlay) }

@_expose(wasm, "game_modifiers") @_cdecl("game_modifiers")
public func gameModifiers(_ shift: Int32, _ control: Int32, _ capsLock: Int32) { game.modifiers(shift: shift != 0, control: control != 0) }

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
public func padUpdate() { GCController.webUpdate(UnsafeRawPointer(inbox).assumingMemoryBound(to: Float.self)) }

@_expose(wasm, "audio_render") @_cdecl("audio_render")
public func audioRender(_ frames: Int32) -> Int32 { wasmAddress(WebAudio.render(Int(frames))) }

@_expose(wasm, "test_state") @_cdecl("test_state")
public func testState(_ which: Int32) -> Double { game.testState(which) }

@_expose(wasm, "test_set") @_cdecl("test_set")
public func testSet(_ which: Int32, _ value: Int32) { game.testSet(which, Int(value)) }
