// AVAudioPlayer, for games that play sounds made beforehand; and the little of Dispatch that games use.

/// One sound. All that are playing are mixed for the page by the source at the end.
public final class AVAudioPlayer {
    private let samples: [Float]        // left and right in turn
    private let frames: Int
    public var numberOfLoops = 0
    public var volume: Float = 1 { didSet { if !fading { target = volume; step = 0 } } }
    public private(set) var isPlaying = false
    private var at = 0, target: Float = 1, step: Float = 0, fading = false
    private nonisolated(unsafe) static var playing: [AVAudioPlayer] = []
    private nonisolated(unsafe) static var source: AVAudioSourceNode?

    /// A WAV file of whole 16-bit samples, at the rate that look.js asks the page for.
    public init(data: Bytes) throws {
        let b = data.bytes
        func word(_ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
        func long(_ i: Int) -> Int { word(i) | word(i + 2) << 16 }
        guard b.count > 44 else { throw WebFileError() }
        WebAudio.rate = Double(long(24))
        var i = 12, channels = 1, out: [Float] = []
        while i + 8 <= b.count {
            let n = long(i + 4)
            if b[i] == 0x66 { channels = word(i + 10) }        // "fmt "
            if b[i] == 0x64 {                                  // "data"
                out.reserveCapacity(n)
                for k in stride(from: i + 8, to: min(i + 8 + n, b.count) - 1, by: 2) {
                    let v = Float(Int16(truncatingIfNeeded: word(k))) / 32768
                    out.append(v)
                    if channels == 1 { out.append(v) }
                }
            }
            i += 8 + n + n % 2
        }
        samples = out
        frames = out.count / 2
        if AVAudioPlayer.source == nil {
            AVAudioPlayer.source = AVAudioSourceNode { _, _, n, list in
                let l = UnsafeMutableAudioBufferListPointer(list)
                guard let a = l[0].mData?.assumingMemoryBound(to: Float.self), let b = l[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
                for p in AVAudioPlayer.playing { p.mix(a, b, Int(n)) }
                AVAudioPlayer.playing.removeAll { !$0.isPlaying }
                return noErr
            }
        }
    }
    public var currentTime: TimeInterval {
        get { Double(at) / WebAudio.rate }
        set { at = min(max(Int(newValue * WebAudio.rate), 0), frames) }
    }
    public func prepareToPlay() {}
    @discardableResult public func play() -> Bool {
        if !isPlaying { isPlaying = true; if !AVAudioPlayer.playing.contains(where: { $0 === self }) { AVAudioPlayer.playing.append(self) } }
        return true
    }
    public func stop() { isPlaying = false }
    public func setVolume(_ v: Float, fadeDuration s: TimeInterval) {
        target = v
        step = (v - volume) / Float(max(s * WebAudio.rate, 1))
    }
    private func mix(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        var v = volume, loops = numberOfLoops
        for i in 0..<n where isPlaying {
            if at >= frames {
                at = 0
                if loops == 0 || frames == 0 { isPlaying = false; break }
                loops -= 1
            }
            if v != target { v += step; if step == 0 || (step > 0) == (v > target) { v = target } }
            l[i] += samples[at * 2] * v
            r[i] += samples[at * 2 + 1] * v
            at += 1
        }
        if numberOfLoops > 0 { numberOfLoops = max(loops, 0) }
        fading = true
        volume = v
        fading = false
    }
}
extension WebAudio { nonisolated(unsafe) static var rate = 44100.0 }

public final class AVAudioOutputNode: AVAudioNode { public func outputFormat(forBus: Int) -> (sampleRate: Double, channelCount: UInt32) { (0, 2) } }
extension AVAudioEngine { public var outputNode: AVAudioOutputNode { AVAudioOutputNode() } }

public struct DispatchTime {
    let after: Double
    public static func now() -> DispatchTime { DispatchTime(after: 0) }
    public static func + (t: DispatchTime, s: Double) -> DispatchTime { DispatchTime(after: t.after + s) }
}
/// The page has drawn a frame before the game starts another, so there is never anything to wait for.
public final class DispatchSemaphore { public init(value: Int) {}; public func wait() {}; public func signal() {} }
public struct os_unfair_lock { public init() {} }
public typealias os_unfair_lock_s = os_unfair_lock
public func os_unfair_lock_lock(_: inout os_unfair_lock) {}
public func os_unfair_lock_unlock(_: inout os_unfair_lock) {}
public typealias CFTimeInterval = Double

/// Everything happens on the page's one thread, in turn.
public final class DispatchQueue {
    public enum QoS { case userInitiated, userInteractive, utility, background }
    public nonisolated(unsafe) static let main = DispatchQueue()
    public static func global(qos: QoS = .utility) -> DispatchQueue { main }
    public func async(_ does: @escaping () -> Void) { does() }
    public func asyncAfter(deadline t: DispatchTime, _ does: @escaping () -> Void) { WebClock.after(t.after, does) }
    public static func concurrentPerform(iterations n: Int, execute: (Int) -> Void) { for i in 0..<n { execute(i) } }
}
