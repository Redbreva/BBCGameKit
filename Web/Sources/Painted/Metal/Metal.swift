// A stand-in for Metal, for painted games that draw part of their picture in 3D with it, hand it back as a CGImage, and paint that.
// What a command buffer is told is written down as a list, which the page draws with WebGL (painted/metal.js). The shaders are the
// game's own, put into WebGL's language by hand in its Web folder (shaders.js), under the same names. Only what the games call is here.

public enum MTLPixelFormat: Int32, Sendable {
    case rgba8Unorm, rgba8Unorm_srgb, depth32Float
    /// The game never sees which way round the page keeps them.
    public static let bgra8Unorm_srgb = MTLPixelFormat.rgba8Unorm_srgb
}
public enum MTLCompareFunction: Int32, Sendable { case never, less, equal, lessEqual, greater, notEqual, greaterEqual, always }
public enum MTLStorageMode: Sendable { case shared, `private`, memoryless }
public struct MTLResourceOptions: Sendable { public static let storageModeShared = MTLResourceOptions() }
public enum MTLTextureType: Sendable { case type2D, type2DMultisample }
public enum MTLLoadAction: Sendable { case dontCare, load, clear }
public enum MTLStoreAction: Sendable { case dontCare, store, multisampleResolve }
public enum MTLPrimitiveType: Sendable { case triangle }
public enum MTLIndexType: Sendable { case uint32 }
public enum MTLDepthClipMode: Sendable { case clip, clamp }
/// Their numbers are WebGL's.
public enum MTLBlendFactor: Int32, Sendable { case zero = 0, one = 1, sourceAlpha = 0x302, oneMinusSourceAlpha = 0x303 }
public enum MTLBlendOperation: Sendable { case add }
public enum MTLSamplerMinMagFilter: Sendable { case nearest, linear }
public enum MTLSamplerAddressMode: Sendable { case clampToEdge }
public enum MTLGPUFamily: Sendable { case apple1 }
public enum MTLCommandBufferStatus: Sendable { case notEnqueued, completed }
public struct MTLOrigin: Sendable { public init() {} }
public struct MTLSize: Sendable { public init(width: Int, height: Int, depth: Int) {} }
public struct MTLRegion: Sendable { let width: Int, height: Int }
/// The games always fill the whole of a texture.
public func MTLRegionMake2D(_: Int, _: Int, _ w: Int, _ h: Int) -> MTLRegion { MTLRegion(width: w, height: h) }
public struct MTLViewport: Sendable {
    let x: Double, y: Double, w: Double, h: Double
    public init(originX: Double, originY: Double, width: Double, height: Double, znear: Double, zfar: Double) { x = originX; y = originY; w = width; h = height }
}
public struct MTLScissorRect: Sendable {
    let x: Int, y: Int, w: Int, h: Int
    public init(x: Int, y: Int, width: Int, height: Int) { self.x = x; self.y = y; w = width; h = height }
}
public struct MTLTextureUsage: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let shaderRead = MTLTextureUsage(rawValue: 1), renderTarget = MTLTextureUsage(rawValue: 4)
}

private func bits(_ v: Float) -> Int32 { Int32(bitPattern: v.bitPattern) }

// MARK: Things made once

/// Memory the page copies the first time it is used. One made with no contents is for the game to write in, and the page looks at it afresh
/// each time; or, if it is large, only ever to be given a picture, which stays on the page, so it has no memory.
public final class MTLBuffer: Held {
    public let length: Int
    let rewritten: Bool
    private let memory: UnsafeMutableRawPointer
    init(_ bytes: UnsafeRawPointer?, _ n: Int) {
        length = n
        rewritten = bytes == nil
        memory = UnsafeMutableRawPointer.allocate(byteCount: bytes == nil && n > 1 << 20 ? 1 : max(n, 1), alignment: 16)
        if let bytes { memory.copyMemory(from: bytes, byteCount: n) }
    }
    deinit { memory.deallocate(); pictures[memory] = nil }
    public func contents() -> UnsafeMutableRawPointer { memory }
    var list: [Int32] { [id, wasmAddress(memory), Int32(length)] }
}
/// What has been copied to buffers, by where they are.
private nonisolated(unsafe) var pictures: [UnsafeMutableRawPointer: Held] = [:]

public final class MTLTextureDescriptor {
    public var pixelFormat = MTLPixelFormat.rgba8Unorm, width = 1, height = 1, textureType = MTLTextureType.type2D, sampleCount = 1, mipmapLevelCount = 1
    public var usage: MTLTextureUsage = .shaderRead, storageMode = MTLStorageMode.shared
    public static func texture2DDescriptor(pixelFormat: MTLPixelFormat, width: Int, height: Int, mipmapped: Bool) -> MTLTextureDescriptor {
        let d = MTLTextureDescriptor()
        (d.pixelFormat, d.width, d.height) = (pixelFormat, width, height)
        return d
    }
}
public final class MTLTexture: Held {
    public let width: Int, height: Int
    private let format: MTLPixelFormat, samples: Int, levels: Int
    private var picture: Int32 = 0, keeps: Held?
    /// What it is to be filled with before it is next drawn from: a picture, or a copy of the game's own memory.
    fileprivate enum Fill { case picture, memory(MTLBuffer) }
    fileprivate var fill: Fill?
    init(_ d: MTLTextureDescriptor) { width = d.width; height = d.height; format = d.pixelFormat; samples = d.sampleCount; levels = d.mipmapLevelCount }
    /// Fills it with a picture the page has unpacked, and its smaller copies with that made smaller. The game's own way goes through its memory.
    public func webFill(_ i: CGImage) { picture = i.id; keeps = i.held; fill = .picture }
    public func replace(region r: MTLRegion, mipmapLevel: Int, withBytes b: UnsafeRawPointer, bytesPerRow n: Int) { fill = .memory(MTLBuffer(b, n * r.height)) }
    static let none = [Int32](repeating: 0, count: 7)
    var list: [Int32] { [id, format.rawValue, Int32(width), Int32(height), Int32(samples), picture, Int32(levels)] }
}

public final class MTLDepthStencilDescriptor {
    public var depthCompareFunction = MTLCompareFunction.always, isDepthWriteEnabled = false
    public init() {}
}
public final class MTLDepthStencilState {
    let list: [Int32]
    init(_ d: MTLDepthStencilDescriptor) { list = [d.depthCompareFunction.rawValue, d.isDepthWriteEnabled ? 1 : 0] }
}

public final class MTLSamplerDescriptor {
    public var minFilter = MTLSamplerMinMagFilter.nearest, magFilter = MTLSamplerMinMagFilter.nearest
    public var sAddressMode = MTLSamplerAddressMode.clampToEdge, tAddressMode = MTLSamplerAddressMode.clampToEdge
    public init() {}
}
public final class MTLSamplerState { let smooth: Bool; init(_ d: MTLSamplerDescriptor) { smooth = d.minFilter == .linear } }

public final class MTLFunction { let name: String; init(_ n: String) { name = n } }
public final class MTLLibrary { public func makeFunction(name: String) -> MTLFunction? { MTLFunction(name) } }
/// The games draw on one picture at a time. On the Mac these may be nil, but never are.
public struct MTLAttachments<A> { let one: A; public subscript(_: Int) -> A! { one } }
public final class MTLRenderPipelineColorAttachmentDescriptor {
    public var pixelFormat = MTLPixelFormat.rgba8Unorm, isBlendingEnabled = false, sourceRGBBlendFactor = MTLBlendFactor.one, destinationRGBBlendFactor = MTLBlendFactor.zero
    public var sourceAlphaBlendFactor = MTLBlendFactor.one, destinationAlphaBlendFactor = MTLBlendFactor.zero
    public var rgbBlendOperation = MTLBlendOperation.add, alphaBlendOperation = MTLBlendOperation.add
}
public final class MTLRenderPipelineDescriptor {
    public var vertexFunction: MTLFunction?, fragmentFunction: MTLFunction?, depthAttachmentPixelFormat = MTLPixelFormat.depth32Float, rasterSampleCount = 1
    public let colorAttachments = MTLAttachments(one: MTLRenderPipelineColorAttachmentDescriptor())
    public init() {}
}
public final class MTLRenderPipelineState: Held {
    private let name: [Int32]
    init(_ d: MTLRenderPipelineDescriptor) {
        let c = d.colorAttachments[0]!, blend = [c.sourceRGBBlendFactor, c.destinationRGBBlendFactor, c.sourceAlphaBlendFactor, c.destinationAlphaBlendFactor]
        name = ("\(d.vertexFunction?.name ?? "") \(d.fragmentFunction?.name ?? "")" + (c.isBlendingEnabled ? blend.map { " \($0.rawValue)" }.joined() : "")).utf8.map { Int32($0) }
    }
    var list: [Int32] { [id, Int32(name.count)] + name }
}

public func MTLCreateSystemDefaultDevice() -> MTLDevice? {
    var able: Int32 = 0
    withUnsafeMutableBytes(of: &able) { js_draw(wasmAddress($0.baseAddress), 1, 0, 0, 0, 0, 0, 0, 3) }
    return able == 1 ? MTLDevice() : nil
}
public final class MTLDevice {
    public func supportsFamily(_: MTLGPUFamily) -> Bool { false }
    public func makeCommandQueue() -> MTLCommandQueue? { MTLCommandQueue() }
    public func makeBuffer(bytes: UnsafeRawPointer, length: Int) -> MTLBuffer? { MTLBuffer(bytes, length) }
    public func makeBuffer(length: Int, options: MTLResourceOptions) -> MTLBuffer? { MTLBuffer(nil, length) }
    public func makeTexture(descriptor d: MTLTextureDescriptor) -> MTLTexture? { MTLTexture(d) }
    public func makeDepthStencilState(descriptor d: MTLDepthStencilDescriptor) -> MTLDepthStencilState? { MTLDepthStencilState(d) }
    public func makeSamplerState(descriptor d: MTLSamplerDescriptor) -> MTLSamplerState? { MTLSamplerState(d) }
    public func makeLibrary(source: String, options: Int?) throws -> MTLLibrary { MTLLibrary() }
    public func makeRenderPipelineState(descriptor d: MTLRenderPipelineDescriptor) throws -> MTLRenderPipelineState { MTLRenderPipelineState(d) }
}
public final class MTLCommandQueue { public func makeCommandBuffer() -> MTLCommandBuffer? { MTLCommandBuffer() } }

// MARK: Drawing

public final class MTLRenderPassAttachmentDescriptor {
    public var texture: MTLTexture?, resolveTexture: MTLTexture?, loadAction = MTLLoadAction.dontCare, storeAction = MTLStoreAction.dontCare, clearDepth = 1.0
    public var clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
}
public final class MTLRenderPassDescriptor {
    public let colorAttachments = MTLAttachments(one: MTLRenderPassAttachmentDescriptor()), depthAttachment: MTLRenderPassAttachmentDescriptor! = MTLRenderPassAttachmentDescriptor()
    public init() {}
}

public final class MTLCommandBuffer {
    // The numbers of the commands are those in painted/metal.js.
    var list: [Int32] = [], kept: [Held] = [], small: [UInt8] = []
    public private(set) var status = MTLCommandBufferStatus.notEnqueued

    func use(_ t: MTLTexture?) -> [Int32] {
        guard let t else { return MTLTexture.none }
        kept.append(t)
        return t.list
    }
    func use(_ b: MTLBuffer) -> [Int32] { kept.append(b); return b.list }

    public func makeRenderCommandEncoder(descriptor d: MTLRenderPassDescriptor) -> MTLRenderCommandEncoder? {
        let c = d.colorAttachments[0]!, z = d.depthAttachment!
        list += [1] + use(c.texture) + use(c.resolveTexture) + use(z.texture)
        list += [c.loadAction == .clear ? 1 : 0, z.loadAction == .clear ? 1 : 0, bits(Float(z.clearDepth))]
        list += [c.clearColor.red, c.clearColor.green, c.clearColor.blue, c.clearColor.alpha].map { bits(Float($0)) }
        return MTLRenderCommandEncoder(self)
    }
    public func makeBlitCommandEncoder() -> MTLBlitCommandEncoder? { MTLBlitCommandEncoder(self) }
    /// The page draws it when it next draws anything, before whatever is painted with it.
    public func commit() {
        let numbers = small.withUnsafeBytes { MTLBuffer($0.baseAddress, $0.count) }
        CGContext.sheets += [33, Int32(list.count + 3)] + numbers.list + list
        CGContext.sheetsKept += kept + [numbers]
        status = .completed
        for d in done { d(self) }
        done = []
    }
    private var done: [(MTLCommandBuffer) -> Void] = []
    public func addCompletedHandler(_ d: @escaping (MTLCommandBuffer) -> Void) { done.append(d) }
    public func waitUntilCompleted() {}
}

public final class MTLRenderCommandEncoder {
    private let to: MTLCommandBuffer
    init(_ b: MTLCommandBuffer) { to = b }
    public func setRenderPipelineState(_ p: MTLRenderPipelineState) { to.list += [2] + p.list }
    public func setDepthStencilState(_ s: MTLDepthStencilState?) { to.list += [3] + (s?.list ?? [7, 0]) }
    /// WebGL cuts off what is nearer or further than a picture's depth, and has no other way. So must the game's scene fit.
    public func setDepthClipMode(_: MTLDepthClipMode) {}
    public func setDepthBias(_ b: Float, slopeScale: Float, clamp: Float) { to.list += [4, bits(b), bits(slopeScale), bits(clamp)] }
    /// A few numbers for the shaders, which go together in one block at the start of the list. Each starts at a multiple of 256 bytes.
    private func bytes(_ p: UnsafeRawPointer, _ n: Int, _ index: Int) {
        to.list += [5, Int32(index), Int32(to.small.count), Int32((n + 15) / 16 * 16)]
        to.small.append(contentsOf: UnsafeRawBufferPointer(start: p, count: n))
        to.small.append(contentsOf: [UInt8](repeating: 0, count: (256 - n % 256) % 256))
    }
    /// The two kinds of shader share what they are given: the games give both the same thing under the same number.
    public func setVertexBytes(_ p: UnsafeRawPointer, length: Int, index: Int) { bytes(p, length, index) }
    public func setFragmentBytes(_ p: UnsafeRawPointer, length: Int, index: Int) { bytes(p, length, index) }
    public func setVertexBuffer(_ b: MTLBuffer, offset: Int, index: Int) {
        let l = to.use(b)
        to.list += b.rewritten ? [15, l[1] + Int32(offset)] : [6] + l + [Int32(offset)]
    }
    /// These count from the top of the picture.
    public func setViewport(_ v: MTLViewport) { to.list += [17] + [v.x, v.y, v.w, v.h].map { Int32($0.rounded()) } }
    public func setScissorRect(_ r: MTLScissorRect) { to.list += [18, Int32(r.x), Int32(r.y), Int32(r.w), Int32(r.h)] }
    /// Without one, a texture is smooth if it was filled with a picture.
    public func setFragmentSamplerState(_ s: MTLSamplerState?, index: Int) { to.list += [13, Int32(index), s.map { $0.smooth ? 2 : 1 } ?? 0] }
    public func setFragmentBuffer(_ b: MTLBuffer, offset: Int, index: Int) { to.list += [7, Int32(index)] + to.use(b) }
    public func setFragmentTexture(_ t: MTLTexture?, index: Int) {
        switch t?.fill {
        case .picture: to.list += [14] + to.use(t) + [0, 0]
        case .memory(let b): to.list += [14] + to.use(t) + to.use(b)[1...]
        case nil: break
        }
        t?.fill = nil
        to.list += [8, Int32(index)] + to.use(t)
    }
    public func drawPrimitives(type: MTLPrimitiveType, vertexStart: Int, vertexCount: Int) { to.list += [9, Int32(vertexStart), Int32(vertexCount)] }
    /// Each of the things drawn has a vertex of its own numbers, from a buffer that the game rewrites.
    public func drawPrimitives(type: MTLPrimitiveType, vertexStart: Int, vertexCount: Int, instanceCount: Int, baseInstance: Int = 0) {
        to.list += [16, Int32(vertexStart), Int32(vertexCount), Int32(instanceCount), Int32(baseInstance)]
    }
    public func drawIndexedPrimitives(type: MTLPrimitiveType, indexCount: Int, indexType: MTLIndexType, indexBuffer: MTLBuffer, indexBufferOffset: Int,
                                      instanceCount: Int = 1, baseVertex: Int = 0, baseInstance: Int = 0) {
        to.list += [10] + to.use(indexBuffer) + [Int32(indexCount), Int32(indexBufferOffset), Int32(baseVertex)]
    }
    public func endEncoding() { to.list.append(11) }
}

public final class MTLBlitCommandEncoder {
    private let to: MTLCommandBuffer
    init(_ b: MTLCommandBuffer) { to = b }
    /// The whole of a picture, into a buffer that will become a CGImage.
    public func copy(from t: MTLTexture, sourceSlice: Int, sourceLevel: Int, sourceOrigin: MTLOrigin, sourceSize: MTLSize, to b: MTLBuffer, destinationOffset: Int,
                     destinationBytesPerRow: Int, destinationBytesPerImage: Int) {
        let p = Held()
        pictures[b.contents()] = p
        to.kept.append(p)
        to.list += [12, p.id] + to.use(t)
    }
    public func endEncoding() {}
}

extension CGDataProvider {
    /// Keeps hold of a picture until nothing uses it, then lets the game have its buffer back.
    private final class Lent: Held {
        let of: Held, done: () -> Void
        init(_ h: Held, _ d: @escaping () -> Void) { of = h; done = d }
        deinit { done() }
    }
    public convenience init?(dataInfo: UnsafeMutableRawPointer?, data: UnsafeRawPointer, size: Int,
                             releaseData: @escaping (UnsafeMutableRawPointer?, UnsafeRawPointer, Int) -> Void) {
        guard let p = pictures[UnsafeMutableRawPointer(mutating: data)] else { return nil }
        self.init(p.id, heldBy: Lent(p) { releaseData(dataInfo, data, size) })
    }
}

/// What went wrong, after the words rather than among them.
public func NSLog(_ s: String, _ what: Any) { NSLog("\(s) \(what)") }

// MARK: simd

public func simd_normalize(_ v: SIMD3<Float>) -> SIMD3<Float> { v / simd_length(v) }
public func simd_dot(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { a.x * b.x + a.y * b.y + a.z * b.z }
public func simd_cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
    SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}
public func simd_length(_ v: SIMD2<Double>) -> Double { (v.x * v.x + v.y * v.y).squareRoot() }
public func simd_length(_ v: SIMD3<Double>) -> Double { simd_dot(v, v).squareRoot() }
public func simd_distance(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { simd_length(a - b) }
public func simd_normalize(_ v: SIMD3<Double>) -> SIMD3<Double> { v / simd_length(v) }
public func simd_dot(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
public func simd_cross(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> {
    SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}
public func simd_min(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> { SIMD3(min(a.x, b.x), min(a.y, b.y), min(a.z, b.z)) }
public func simd_max(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> { SIMD3(max(a.x, b.x), max(a.y, b.y), max(a.z, b.z)) }
public struct simd_float4x4 {
    public var columns = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
    public init() {}
    public init(rows r: [SIMD4<Float>]) {
        func column(_ i: Int) -> SIMD4<Float> { SIMD4(r[0][i], r[1][i], r[2][i], r[3][i]) }
        columns = (column(0), column(1), column(2), column(3))
    }
}
