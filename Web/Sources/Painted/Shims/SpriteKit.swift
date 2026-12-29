// A stand-in for SpriteKit: a tree of nodes, drawn with the CGContext beside this. Only what the games use is here.

public enum SKTextureFilteringMode { case nearest, linear }
public final class SKTexture {
    let image: CGImage
    public var filteringMode = SKTextureFilteringMode.linear, usesMipmaps = false
    public init(cgImage: CGImage) { image = cgImage }
    public func size() -> CGSize { CGSize(width: image.width, height: image.height) }
}

open class SKNode {
    public var position = CGPoint.zero, zPosition: CGFloat = 0, isHidden = false, alpha: CGFloat = 1, xScale: CGFloat = 1, yScale: CGFloat = 1
    public private(set) var children: [SKNode] = []
    public private(set) weak var parent: SKNode?
    private var actions: [SKAction.Running] = []
    public init() {}
    public func setScale(_ s: CGFloat) { xScale = s; yScale = s }
    public func addChild(_ n: SKNode) { precondition(n.parent == nil, "it has a parent"); children.append(n); n.parent = self }
    public func removeAllChildren() { for c in children { c.parent = nil }; children = [] }
    public func removeFromParent() { parent?.children.removeAll { $0 === self }; parent = nil }
    public func run(_ a: SKAction) { actions.append(SKAction.Running(a)) }
    fileprivate func move(_ dt: Double) {
        if !actions.isEmpty { actions.removeAll { $0.move(self, dt) == nil ? false : true } }
        for c in children { c.move(dt) }
    }
    /// Draws the node alone, about its own origin, with y up.
    fileprivate func draw(_ c: CGContext) {}
}

/// Actions change a node evenly over their time, starting from how it is when they start.
public final class SKAction {
    fileprivate enum Kind { case change(Double, (SKNode) -> (SKNode, CGFloat) -> Void), group([SKAction]), sequence([SKAction]), remove }
    fileprivate let kind: Kind
    private init(_ k: Kind) { kind = k }
    public static func scale(to s: CGFloat, duration: Double) -> SKAction {
        SKAction(.change(duration) { n in let x = n.xScale, y = n.yScale; return { $0.xScale = x + (s - x) * $1; $0.yScale = y + (s - y) * $1 } })
    }
    public static func fadeOut(withDuration t: Double) -> SKAction { SKAction(.change(t) { n in let a = n.alpha; return { $0.alpha = a * (1 - $1) } }) }
    public static func move(to p: CGPoint, duration: Double) -> SKAction {
        SKAction(.change(duration) { n in let q = n.position; return { $0.position = CGPoint(x: q.x + (p.x - q.x) * $1, y: q.y + (p.y - q.y) * $1) } })
    }
    public static func group(_ a: [SKAction]) -> SKAction { SKAction(.group(a)) }
    public static func sequence(_ a: [SKAction]) -> SKAction { SKAction(.sequence(a)) }
    public static func removeFromParent() -> SKAction { SKAction(.remove) }

    fileprivate final class Running {
        let action: SKAction
        private var time = 0.0, change: ((SKNode, CGFloat) -> Void)?, parts: [Running]
        init(_ a: SKAction) {
            action = a
            switch a.kind {
            case .group(let p), .sequence(let p): parts = p.map(Running.init)
            default: parts = []
            }
        }
        /// The time left over once it has finished, or nil until then.
        func move(_ n: SKNode, _ dt: Double) -> Double? {
            switch action.kind {
            case .remove:
                n.removeFromParent()
                return dt
            case .change(let length, let start):
                if change == nil { change = start(n) }
                time += dt
                change?(n, length > 0 ? min(time / length, 1) : 1)
                return time >= length ? time - length : nil
            case .group:
                var least = dt
                parts.removeAll { if let left = $0.move(n, dt) { least = min(least, left); return true }; return false }
                return parts.isEmpty ? least : nil
            case .sequence:
                var left = dt
                while let p = parts.first {
                    guard let more = p.move(n, left) else { return nil }
                    left = more
                    parts.removeFirst()
                }
                return left
            }
        }
    }
}

public final class SKSpriteNode: SKNode {
    public var texture: SKTexture?, size = CGSize.zero, anchorPoint = CGPoint(x: 0.5, y: 0.5), color = NSColor.white
    public override init() { super.init() }
    public init(color: NSColor, size: CGSize) { super.init(); self.color = color; self.size = size }
    public init(texture: SKTexture?) { super.init(); self.texture = texture; size = texture?.size() ?? .zero }
    public init(texture: SKTexture?, size: CGSize) { super.init(); self.texture = texture; self.size = size }
    fileprivate override func draw(_ c: CGContext) {
        guard size.width > 0, size.height > 0 else { return }
        let r = CGRect(x: -anchorPoint.x * size.width, y: -anchorPoint.y * size.height, width: size.width, height: size.height)
        guard let texture else { c.setFillColor(color.cgColor); c.fill(r); return }
        c.interpolationQuality = texture.filteringMode == .nearest ? .none : .high
        c.draw(texture.image, in: r)
    }
}

public final class SKShapeNode: SKNode {
    public var path: CGPath?, fillColor = NSColor.clear, strokeColor = NSColor.white, lineWidth: CGFloat = 1
    public var lineCap = CGLineCap.butt, lineJoin = CGLineJoin.miter
    public init(path: CGPath) { super.init(); self.path = path }
    public convenience init(rect r: CGRect) { self.init(path: CGPath(rect: r, transform: nil)) }
    public convenience init(rect r: CGRect, cornerRadius k: CGFloat) { self.init(path: CGPath(roundedRect: r, cornerWidth: k, cornerHeight: k, transform: nil)) }
    public convenience init(rectOf s: CGSize) { self.init(rect: SKShapeNode.about(s)) }
    public convenience init(rectOf s: CGSize, cornerRadius k: CGFloat) { self.init(rect: SKShapeNode.about(s), cornerRadius: k) }
    public convenience init(ellipseOf s: CGSize) { self.init(path: CGPath(ellipseIn: SKShapeNode.about(s), transform: nil)) }
    public convenience init(circleOfRadius r: CGFloat) { self.init(ellipseOf: CGSize(width: 2 * r, height: 2 * r)) }
    private static func about(_ s: CGSize) -> CGRect { CGRect(x: -s.width / 2, y: -s.height / 2, width: s.width, height: s.height) }
    fileprivate override func draw(_ c: CGContext) {
        guard let path else { return }
        if fillColor.cgColor.a > 0 { c.setFillColor(fillColor.cgColor); c.beginPath(); c.addPath(path); c.fillPath() }
        if strokeColor.cgColor.a > 0, lineWidth > 0 {
            c.setStrokeColor(strokeColor.cgColor)
            c.setLineWidth(lineWidth)
            c.setLineCap(lineCap)
            c.setLineJoin(lineJoin)
            c.beginPath()
            c.addPath(path)
            c.strokePath()
        }
    }
}

public enum SKLabelHorizontalAlignmentMode { case center, left, right }
public enum SKLabelVerticalAlignmentMode { case baseline, center, top, bottom }
public final class SKLabelNode: SKNode {
    public var text: String?, fontSize: CGFloat = 32, fontColor: NSColor? = .white
    public var horizontalAlignmentMode = SKLabelHorizontalAlignmentMode.center, verticalAlignmentMode = SKLabelVerticalAlignmentMode.baseline
    private let name: String
    public init(fontNamed n: String) { name = n; super.init() }
    private var font: CTFont { CTFontCreateWithName(name, fontSize, nil) }
    private var width: CGFloat { (text ?? "").isEmpty ? 0 : font.face.width(text!) * fontSize }
    /// Where the label's own middle is above its baseline: capitals reach 0.729 of the size of Menlo.
    private static let middle = 0.3645
    /// A centred label has the middle of its ink in the middle, whatever spaces it starts or ends with.
    public var frame: CGRect {
        let w = width, ink = font.face.ink(text ?? "") ?? (0, 0)
        let left = horizontalAlignmentMode == .left ? 0 : horizontalAlignmentMode == .right ? -w : -(ink.left + ink.right) / 2 * fontSize
        return CGRect(x: position.x + left, y: position.y, width: w, height: fontSize)
    }
    fileprivate override func draw(_ c: CGContext) {
        guard let text, !text.isEmpty, let colour = fontColor else { return }
        c.setAllowsFontSmoothing(false)
        c.text(text, font, colour.cgColor, x: frame.minX - position.x, baseline: verticalAlignmentMode == .center ? -fontSize * SKLabelNode.middle : 0, nearest: true)
    }
}

public let kCIInputRadiusKey = "inputRadius"
public final class CIFilter { public init?(name: String, parameters: [String: Any]?) {} }
/// Blurs what is in it as TitleBackdrop does, which is the only filter there is.
public final class SKEffectNode: SKNode {
    public var filter: CIFilter?, shouldEnableEffects = true
}

public final class SKView {
    public let bounds: CGRect
    public init(frame: CGRect) { bounds = CGRect(origin: .zero, size: frame.size) }
}
public enum SKSceneScaleMode { case fill, aspectFill, aspectFit, resizeFill }
open class SKScene: SKNode {
    public var size: CGSize, scaleMode = SKSceneScaleMode.fill, backgroundColor = NSColor.black
    /// The view's size, for a scene that is fitted into it.
    public var webView = CGSize(width: 1024, height: 832)
    private var fit: (scale: CGFloat, x: CGFloat, y: CGFloat) {
        let k = min(webView.width / size.width, webView.height / size.height)
        return (k, (webView.width - size.width * k) / 2, (webView.height - size.height * k) / 2)
    }
    public init(size: CGSize) { self.size = size; super.init() }
    public required init?(coder: NSCoder) { nil }
    open func update(_ currentTime: TimeInterval) {}
    open func didMove(to view: SKView) {}
    /// Points in the view have y up, as they do on the Mac.
    public func convertPoint(fromView p: CGPoint) -> CGPoint { let f = fit; return CGPoint(x: (p.x - f.x) / f.scale, y: (p.y - f.y) / f.scale) }

    private var last: Double?
    /// One frame, in a view of this size, whose y runs down in c.
    public func webFrame(_ c: CGContext, _ view: CGSize) {
        webView = view
        let now = WebClock.now
        update(now)
        move(last.map { now - $0 } ?? 0)
        last = now
        webDraw(c, view)
    }
    public func webDraw(_ c: CGContext, _ view: CGSize) {
        webView = view
        let f = fit
        c.saveGState()
        c.translateBy(x: f.x, y: f.y + size.height * f.scale)
        c.scaleBy(x: f.scale, y: -f.scale)
        c.clip(to: CGRect(origin: .zero, size: size))
        c.setFillColor(backgroundColor.cgColor)
        c.fill(CGRect(origin: .zero, size: size))
        SKScene.draw(children, c, size)
        c.restoreGState()
    }

    private struct Item { let node: SKNode, z: CGFloat, x: CGFloat, y: CGFloat, sx: CGFloat, sy: CGFloat, alpha: CGFloat }
    /// Everything in the tree, the lowest z first, and those of the same z in the order of the tree.
    private static func draw(_ nodes: [SKNode], _ c: CGContext, _ size: CGSize) {
        var items: [Item] = []
        func gather(_ n: SKNode, _ p: Item) {
            if n.isHidden || n.alpha <= 0 { return }
            let i = Item(node: n, z: p.z + n.zPosition, x: p.x + n.position.x * p.sx, y: p.y + n.position.y * p.sy, sx: p.sx * n.xScale, sy: p.sy * n.yScale,
                         alpha: p.alpha * n.alpha)
            items.append(i)
            if let e = n as? SKEffectNode, e.shouldEnableEffects { return }
            for k in n.children { gather(k, i) }
        }
        let top = Item(node: SKNode(), z: 0, x: 0, y: 0, sx: 1, sy: 1, alpha: 1)
        for n in nodes { gather(n, top) }
        for (_, i) in items.enumerated().sorted(by: { $0.element.z != $1.element.z ? $0.element.z < $1.element.z : $0.offset < $1.offset }) {
            if i.node is SKEffectNode {
                guard (i.node as! SKEffectNode).shouldEnableEffects else { continue }
                let sheet = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                draw(i.node.children, sheet, size)
                c.saveGState()
                c.interpolationQuality = .high
                c.draw(sheet.makeImage(tent: 7)!, in: CGRect(x: i.x, y: i.y, width: size.width, height: size.height))
                c.restoreGState()
                continue
            }
            c.saveGState()
            c.translateBy(x: i.x, y: i.y)
            if i.sx != 1 || i.sy != 1 { c.scaleBy(x: i.sx, y: i.sy) }
            if i.alpha != 1 { c.setAlpha(i.alpha) }
            i.node.draw(c)
            c.restoreGState()
        }
    }
}
public final class NSCoder {}
