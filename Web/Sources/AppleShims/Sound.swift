// The games make their own sound in an AVAudioSourceNode. Here the page asks that node for samples.

public final class AVAudioFormat { public init?(standardFormatWithSampleRate: Double, channels: UInt32) {} }
public struct AudioTimeStamp {}
public struct ObjCBool {}
public struct AudioBuffer { public var mData: UnsafeMutableRawPointer? }
public struct AudioBufferList {
    var left: AudioBuffer, right: AudioBuffer
    public var mBuffers: AudioBuffer { left }
}
extension UnsafeMutableBufferPointer {
    public init(_ b: AudioBuffer) { self.init(start: b.mData?.assumingMemoryBound(to: Element.self), count: b.mData == nil ? 0 : WebAudio.maxFrames) }
}

public struct UnsafeMutableAudioBufferListPointer {
    let p: UnsafeMutablePointer<AudioBufferList>
    public init(_ p: UnsafeMutablePointer<AudioBufferList>) { self.p = p }
    public var count: Int { 2 }
    public subscript(i: Int) -> AudioBuffer { i == 0 ? p.pointee.left : p.pointee.right }
}

open class AVAudioNode { public init() {} }

public final class AVAudioSourceNode: AVAudioNode {
    public typealias Block = (UnsafeMutablePointer<ObjCBool>?, UnsafePointer<AudioTimeStamp>?, UInt32, UnsafeMutablePointer<AudioBufferList>) -> OSStatus
    let block: Block
    public init(format: AVAudioFormat, renderBlock: @escaping Block) {
        block = renderBlock
        super.init()
        WebAudio.source = self
    }
    public convenience init(renderBlock: @escaping Block) {
        self.init(format: AVAudioFormat(standardFormatWithSampleRate: 0, channels: 2)!, renderBlock: renderBlock)
    }
}

public final class AVAudioUnitReverb: AVAudioNode {
    public enum Preset { case smallRoom, mediumRoom, mediumHall, largeHall, plate, cathedral }
    /// The page makes the reverb itself.
    public var wetDryMix: Float = 0
    public func loadFactoryPreset(_: Preset) {}
}
public final class AVAudioMixerNode: AVAudioNode { public var outputVolume: Float = 1 }

public final class AVAudioEngine {
    public let mainMixerNode = AVAudioMixerNode()
    public init() {}
    public func attach(_: AVAudioNode) {}
    public func connect(_: AVAudioNode, to: AVAudioNode, format: AVAudioFormat?) {}
    public private(set) var isRunning = false
    public func start() throws { isRunning = true }
    public func stop() { isRunning = false }
}

public enum WebAudio {
    nonisolated(unsafe) static var source: AVAudioSourceNode?
    public static let maxFrames = 2048
    nonisolated(unsafe) static let samples = UnsafeMutablePointer<Float>.allocate(capacity: maxFrames * 2)

    /// Makes the next samples, all of the left channel and then all of the right, and returns where they are.
    public static func render(_ frames: Int) -> UnsafeMutablePointer<Float> {
        let n = min(frames, maxFrames)
        samples.update(repeating: 0, count: n * 2)
        var list = AudioBufferList(left: AudioBuffer(mData: samples), right: AudioBuffer(mData: samples + n))
        _ = source?.block(nil, nil, UInt32(n), &list)
        return samples
    }
}
