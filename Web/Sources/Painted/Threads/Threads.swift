// A stand-in for Foundation's Thread, for a game whose loop runs on a thread of its own and sleeps between frames (THREAD=yes in its
// game.sh). A web page has one thread, which must not sleep. So when the game sleeps, binaryen's asyncify lifts everything the game is in the
// middle of off the stack, and the page gets on with other things; when it is time to wake, it is all put back. painted/render.js does that.

/// Asks the page to stop the thread here for now. When the time has come already, that is only if the thread has been running for a while.
@_extern(wasm, module: "env", name: "js_wait") func js_wait(_ already: Int32)

public final class Thread {
    private let block: () -> Void
    public var qualityOfService = DispatchQueue.QoS.utility, stackSize = 1 << 20
    public init(block: @escaping () -> Void) { self.block = block }

    private nonisolated(unsafe) static var only: Thread?
    private nonisolated(unsafe) static var wake = 0.0
    /// Where its stack starts (it grows down), and where what is lifted off the stack goes.
    private nonisolated(unsafe) static var places: [Int32] = []

    /// It first runs when webRun is next called.
    public func start() {
        guard Thread.only == nil else { fatalError("one thread at a time") }
        let stack = UnsafeMutableRawPointer.allocate(byteCount: stackSize, alignment: 16), size = 1 << 20
        let lifted = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        Thread.places = [wasmAddress(stack + stackSize), wasmAddress(lifted), wasmAddress(lifted + size)]
        Thread.wake = WebClock.now
        Thread.only = self
    }
    public static func sleep(forTimeInterval s: Double) {
        wake = WebClock.now + max(s, 0)
        js_wait(s <= 0 ? 1 : 0)
    }
    /// For the game to call in each of the page's frames: carries on with the thread, if it is time to.
    public static func webRun() {
        guard only != nil, WebClock.now >= wake else { return }
        places.withUnsafeBytes { js_draw(wasmAddress($0.baseAddress), 3, 0, 0, 0, 0, 0, 0, 4) }
    }
    fileprivate static func body() {
        only?.block()
        only = nil
    }
}

@_expose(wasm, "thread_body") @_cdecl("thread_body")
public func threadBody() { Thread.body() }

public func CFAbsoluteTimeGetCurrent() -> Double { WebClock.now }
