// Game controllers, fed by the browser's Gamepad API.

public class GCControllerButtonInput {
    public var value: Float = 0
    public var isPressed: Bool { value > 0.5 }
    public init() {}
}

public final class GCDualSenseAdaptiveTrigger: GCControllerButtonInput {
    public func setModeFeedbackWithStartPosition(_: Float, resistiveStrength: Float) {}
    // Browsers have no way to set the trigger's resistance.
    public func setModeWeaponWithStartPosition(_: Float, endPosition: Float, resistiveStrength: Float) {}
    public func setModeVibrationWithStartPosition(_: Float, amplitude: Float, frequency: Float) {}
    public func setModeOff() {}
}

public final class GCControllerAxisInput { public var value: Float = 0 }

public final class GCControllerDirectionPad {
    public let xAxis = GCControllerAxisInput(), yAxis = GCControllerAxisInput()
    public let up = GCControllerButtonInput(), down = GCControllerButtonInput()
    public let left = GCControllerButtonInput(), right = GCControllerButtonInput()
}

public class GCExtendedGamepad {
    public let leftThumbstick = GCControllerDirectionPad(), rightThumbstick = GCControllerDirectionPad(), dpad = GCControllerDirectionPad()
    public let buttonA = GCControllerButtonInput(), buttonB = GCControllerButtonInput()
    public let buttonX = GCControllerButtonInput(), buttonY = GCControllerButtonInput()
    public let buttonMenu = GCControllerButtonInput()
    public let buttonOptions: GCControllerButtonInput? = GCControllerButtonInput()
    public let leftShoulder = GCControllerButtonInput(), rightShoulder = GCControllerButtonInput()
    fileprivate let lt = GCDualSenseAdaptiveTrigger(), rt = GCDualSenseAdaptiveTrigger()
    public var leftTrigger: GCControllerButtonInput { lt }
    public var rightTrigger: GCControllerButtonInput { rt }

    /// The browser's standard layout: 17 buttons, then the four stick axes (y down).
    func update(_ v: UnsafePointer<Float>) {
        buttonA.value = v[0]; buttonB.value = v[1]; buttonX.value = v[2]; buttonY.value = v[3]
        leftShoulder.value = v[4]; rightShoulder.value = v[5]; lt.value = v[6]; rt.value = v[7]
        buttonOptions?.value = v[8]; buttonMenu.value = v[9]
        dpad.up.value = v[12]; dpad.down.value = v[13]; dpad.left.value = v[14]; dpad.right.value = v[15]
        dpad.xAxis.value = v[15] - v[14]; dpad.yAxis.value = v[12] - v[13]
        leftThumbstick.xAxis.value = v[17]; leftThumbstick.yAxis.value = -v[18]
        rightThumbstick.xAxis.value = v[19]; rightThumbstick.yAxis.value = -v[20]
    }
}
public final class GCDualSenseGamepad: GCExtendedGamepad {
    override public var leftTrigger: GCDualSenseAdaptiveTrigger { lt }
    override public var rightTrigger: GCDualSenseAdaptiveTrigger { rt }
}
public final class GCDualShockGamepad: GCExtendedGamepad {}
public final class GCXboxGamepad: GCExtendedGamepad {}

public struct GCColor { public init(red: Float, green: Float, blue: Float) {} }
public final class GCDeviceLight { public var color = GCColor(red: 0, green: 0, blue: 0) }
public final class GCDeviceBattery {
    public enum State { case unknown, discharging, charging, full }
    public var batteryLevel: Float = 0
    public var batteryState: State = .unknown
}
public final class GCDeviceHaptics {
    public enum Locality { case `default`, handles }
    /// -1 for the second controller, whose rumbles the page is asked for with their length below nothing.
    var way: Float = 1
    public func createEngine(withLocality: Locality) -> CHHapticEngine? {
        let e = CHHapticEngine()
        e.way = way
        return e
    }
}

public final class GCController: Equatable {
    public static func == (a: GCController, b: GCController) -> Bool { a === b }
    public let vendorName: String?
    public let extendedGamepad: GCExtendedGamepad?
    public let physicalInputProfile: GCExtendedGamepad
    public var productCategory: String { vendorName ?? "" }
    /// Browsers don't report a controller's battery or its light bar.
    public let battery: GCDeviceBattery? = nil
    public let light: GCDeviceLight? = nil
    public let haptics: GCDeviceHaptics? = GCDeviceHaptics()

    nonisolated(unsafe) static var connected: GCController?
    public nonisolated(unsafe) static var shouldMonitorBackgroundEvents = false
    /// A second player's, in games for two. The game's Join.swift has to ask the page for it: see readPad in page/game.js.
    nonisolated(unsafe) static var second: GCController?
    public static func controllers() -> [GCController] { [connected, second].compactMap { $0 } }
    public static var current: GCController? { connected }
    public static func startWirelessControllerDiscovery(completionHandler: (() -> Void)?) {}

    init(name: String, pad: GCExtendedGamepad) { vendorName = name; extendedGamepad = pad; physicalInputProfile = pad }

    /// kind: 0 none, 1 PlayStation, 2 Xbox, 3 other.
    private static func made(_ kind: Int32) -> GCController? {
        switch kind {
        case 0: return nil
        case 1: return GCController(name: "DualSense", pad: GCDualSenseGamepad())
        case 2: return GCController(name: "Xbox", pad: GCXboxGamepad())
        default: return GCController(name: "Controller", pad: GCExtendedGamepad())
        }
    }
    public static func webConnectSecond(kind: Int32) { second = made(kind); second?.haptics?.way = -1 }
    public static func webUpdateSecond(_ v: UnsafePointer<Float>) { second?.extendedGamepad?.update(v) }
    public static func webConnect(kind: Int32) {
        connected = made(kind)
        NotificationCenter.default.post(name: kind == 0 ? .GCControllerDidDisconnect : .GCControllerDidConnect)
    }
    public static func webUpdate(_ v: UnsafePointer<Float>) { connected?.extendedGamepad?.update(v) }
}

extension Notification.Name {
    public static let GCControllerDidConnect = Notification.Name("GCControllerDidConnect")
    public static let GCControllerDidDisconnect = Notification.Name("GCControllerDidDisconnect")
}

// MARK: Rumble

public let CHHapticTimeImmediate: TimeInterval = 0

public struct CHHapticEventParameter {
    public enum ID { case hapticIntensity, hapticSharpness }
    let id: ID, value: Float
    public init(parameterID: ID, value: Float) { id = parameterID; self.value = value }
}
public struct CHHapticEvent {
    public enum EventType { case hapticTransient, hapticContinuous }
    let type: EventType, parameters: [CHHapticEventParameter], time: Double, duration: Double
    public init(eventType: EventType, parameters: [CHHapticEventParameter], relativeTime: TimeInterval, duration: TimeInterval = 0) {
        type = eventType; self.parameters = parameters; time = relativeTime; self.duration = duration
    }
    func value(_ id: CHHapticEventParameter.ID) -> Float { parameters.first { $0.id == id }?.value ?? 0 }
}
public enum CHHapticDynamicID { case hapticIntensityControl, hapticSharpnessControl }
public struct CHHapticDynamicParameter {
    let id: CHHapticDynamicID, value: Float
    public init(parameterID: CHHapticDynamicID, value: Float, relativeTime: TimeInterval) { id = parameterID; self.value = value }
}
public struct CHHapticParameterCurve {
    public struct ControlPoint { public init(relativeTime: TimeInterval, value: Float) {} }
    public init(parameterID: CHHapticDynamicID, controlPoints: [ControlPoint], relativeTime: TimeInterval) {}
}
public final class CHHapticPattern {
    let events: [CHHapticEvent]
    public init(events: [CHHapticEvent], parameters: [CHHapticDynamicParameter]) throws { self.events = events }
    public init(events: [CHHapticEvent], parameterCurves: [CHHapticParameterCurve]) throws { self.events = events }
}
public class CHHapticPatternPlayer {
    let pattern: CHHapticPattern
    var way: Float = 1
    init(_ p: CHHapticPattern) { pattern = p }
    public func start(atTime: TimeInterval) throws {
        let strong = pattern.events.map { $0.value(.hapticIntensity) * (1 - 0.6 * $0.value(.hapticSharpness)) }.max() ?? 0
        let weak = pattern.events.map { $0.value(.hapticIntensity) * $0.value(.hapticSharpness) }.max() ?? 0
        let end = pattern.events.map { $0.time + max(0.04, $0.duration) }.max() ?? 0
        js_rumble(min(1, strong), min(1, weak), Float(end * 1000) * way)
        CHHapticEngine.busy[way] = CHHapticEngine.now + end
    }
}
/// A steady rumble whose strength the game changes as it goes. A browser can only be asked for one of a set length, each taking over from
/// the last, so it is asked for again before it has run out, and waits for any other rumble to end.
public final class CHHapticAdvancedPatternPlayer: CHHapticPatternPlayer {
    public var loopEnabled = false
    var level: Float = 1, ends = Double.infinity
    var engine: ObjectIdentifier?
    override public func start(atTime: TimeInterval) throws {
        ends = loopEnabled ? .infinity : CHHapticEngine.now + (pattern.events.map { $0.time + $0.duration }.max() ?? 0)
        if !CHHapticEngine.steady.contains(where: { $0 === self }) { CHHapticEngine.steady.append(self) }
    }
    public func stop(atTime: TimeInterval) throws { CHHapticEngine.steady.removeAll { $0 === self } }
    public func sendParameters(_ p: [CHHapticDynamicParameter], atTime: TimeInterval) throws {
        for p in p where p.id == .hapticIntensityControl { level = max(0, min(1, p.value)) }
    }
    func again() {
        guard let e = pattern.events.first(where: { $0.type == .hapticContinuous }) else { return }
        let strength = level * e.value(.hapticIntensity), sharp = e.value(.hapticSharpness)
        guard strength > 0.02, CHHapticEngine.now >= CHHapticEngine.busy[way] ?? 0 else { return }
        js_rumble(strength * (1 - 0.6 * sharp), strength * sharp, 250 * way)
        CHHapticEngine.busy[way] = CHHapticEngine.now + 0.1
    }
}
public final class CHHapticEngine {
    var way: Float = 1
    public var isAutoShutdownEnabled = false
    public var resetHandler: () -> Void = {}
    public func start() throws {}
    public func stop(completionHandler: ((Error?) -> Void)? = nil) { Self.steady.removeAll { $0.engine == ObjectIdentifier(self) } }
    public func makePlayer(with p: CHHapticPattern) throws -> CHHapticPatternPlayer {
        let player = CHHapticPatternPlayer(p)
        player.way = way
        return player
    }
    public func makeAdvancedPlayer(with p: CHHapticPattern) throws -> CHHapticAdvancedPatternPlayer {
        let player = CHHapticAdvancedPatternPlayer(p)
        player.way = way
        player.engine = ObjectIdentifier(self)
        return player
    }

    /// The steady rumbles being played, and when each controller (by its way) is next free for one.
    nonisolated(unsafe) static var steady: [CHHapticAdvancedPatternPlayer] = [], busy: [Float: Double] = [:], now = 0.0
    /// Once a frame.
    public static func webFrame(_ dt: Double) {
        now += dt
        steady.removeAll { $0.ends <= now }
        for p in steady { p.again() }
    }
}
