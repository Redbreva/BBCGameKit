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
    public func createEngine(withLocality: Locality) -> CHHapticEngine? { CHHapticEngine() }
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
    public static func controllers() -> [GCController] { connected.map { [$0] } ?? [] }
    public static var current: GCController? { connected }
    public static func startWirelessControllerDiscovery(completionHandler: (() -> Void)?) {}

    init(name: String, pad: GCExtendedGamepad) { vendorName = name; extendedGamepad = pad; physicalInputProfile = pad }

    /// kind: 0 none, 1 PlayStation, 2 Xbox, 3 other.
    public static func webConnect(kind: Int32) {
        switch kind {
        case 0: connected = nil
        case 1: connected = GCController(name: "DualSense", pad: GCDualSenseGamepad())
        case 2: connected = GCController(name: "Xbox", pad: GCXboxGamepad())
        default: connected = GCController(name: "Controller", pad: GCExtendedGamepad())
        }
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
public struct CHHapticDynamicParameter { public init(parameterID: CHHapticDynamicID, value: Float, relativeTime: TimeInterval) {} }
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
    init(_ p: CHHapticPattern) { pattern = p }
    public func start(atTime: TimeInterval) throws {
        let strong = pattern.events.map { $0.value(.hapticIntensity) * (1 - 0.6 * $0.value(.hapticSharpness)) }.max() ?? 0
        let weak = pattern.events.map { $0.value(.hapticIntensity) * $0.value(.hapticSharpness) }.max() ?? 0
        let end = pattern.events.map { $0.time + max(0.04, $0.duration) }.max() ?? 0
        js_rumble(min(1, strong), min(1, weak), Float(end * 1000))
    }
}
/// The games' continuous engine rumble, which the web version leaves out.
public final class CHHapticAdvancedPatternPlayer: CHHapticPatternPlayer {
    public var loopEnabled = false
    override public func start(atTime: TimeInterval) throws {}
    public func sendParameters(_: [CHHapticDynamicParameter], atTime: TimeInterval) throws {}
}
public final class CHHapticEngine {
    public var isAutoShutdownEnabled = false
    public var resetHandler: () -> Void = {}
    public func start() throws {}
    public func stop(completionHandler: ((Error?) -> Void)? = nil) {}
    public func makePlayer(with p: CHHapticPattern) throws -> CHHapticPatternPlayer { CHHapticPatternPlayer(p) }
    public func makeAdvancedPlayer(with p: CHHapticPattern) throws -> CHHapticAdvancedPatternPlayer { CHHapticAdvancedPatternPlayer(p) }
}
