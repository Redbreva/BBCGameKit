import CoreHaptics
import Foundation
import GameController
import simd

/// Input device mode cycled by F8. Games pass only the modes they support into `BBCControllerSession`.
public enum BBCControlMode: String, CaseIterable, Sendable, Equatable {
    case keys, mouse, joystick

    public var title: String {
        switch self {
        case .keys: return "KEYS"
        case .mouse: return "MOUSE"
        case .joystick: return "JOYSTICK"
        }
    }
}

/// Battery reading from a connected controller. `isLow` is true only while discharging at <= 20%.
public struct BBCControllerBattery: Equatable, Sendable {
    public let percent: Int      // 0...100
    public let isCharging: Bool
    public var isLow: Bool { !isCharging && percent <= 20 }

    public init(percent: Int, isCharging: Bool) {
        self.percent = max(0, min(100, percent))
        self.isCharging = isCharging
    }
}

/// State for the Pause overlay when a controller drops out or reconnects mid-game.
public enum BBCControllerPauseBanner: Equatable, Sendable {
    case none
    case disconnected
    case reconnected
}

/// Returned by `BBCControllerSession.tick(...)` so games can react without owning timer or state logic.
public struct BBCControllerTickResult: Equatable, Sendable {
    public let modeChanged: Bool
    public let shouldAutoPause: Bool
    public let didReconnect: Bool
    /// With `didReconnect`: the controller was in use earlier in this run and dropped out, so "reconnected" is the right
    /// word. False when the player's usual controller connects for the first time, such as just after launch.
    public let afterDropOut: Bool

    public init(modeChanged: Bool = false, shouldAutoPause: Bool = false, didReconnect: Bool = false, afterDropOut: Bool = false) {
        self.modeChanged = modeChanged
        self.shouldAutoPause = shouldAutoPause
        self.didReconnect = didReconnect
        self.afterDropOut = afterDropOut
    }
}

/// Manages `GCController` discovery, stale-reference verification, battery readings, edge-triggered buttons,
/// light-bar colour caching, and `CoreHaptics` rumble/kick feedback.
public final class BBCControllerMonitor {
    public private(set) var controller: GCController?
    public private(set) var haptics: CHHapticEngine?

    private var prevButtons: [String: Bool] = [:]
    private var lastLight = SIMD3<Float>(-1, -1, -1)
    private var connectObserver: NSObjectProtocol?
    private var disconnectObserver: NSObjectProtocol?

    private let presenceProvider: (() -> Bool)?
    private let batteryProvider: (() -> BBCControllerBattery?)?

    /// Live hardware monitor backed by Apple's `GameController` and `CoreHaptics` frameworks.
    public init(startDiscovery: Bool = true) {
        self.presenceProvider = nil
        self.batteryProvider = nil
        connectObserver = NotificationCenter.default.addObserver(
            forName: .GCControllerDidConnect, object: nil, queue: .main
        ) { [weak self] _ in
            self?.refreshController()
        }
        disconnectObserver = NotificationCenter.default.addObserver(
            forName: .GCControllerDidDisconnect, object: nil, queue: .main
        ) { [weak self] _ in
            self?.refreshController()
        }
        GCController.shouldMonitorBackgroundEvents = false
        if startDiscovery {
            GCController.startWirelessControllerDiscovery(completionHandler: nil)
        }
        refreshController()
    }

    /// Testable initializer allowing deterministic unit tests without physical hardware.
    public init(
        controllerPresenceProvider: @escaping () -> Bool,
        batteryProvider: @escaping () -> BBCControllerBattery?
    ) {
        self.presenceProvider = controllerPresenceProvider
        self.batteryProvider = batteryProvider
    }

    deinit {
        if let connectObserver { NotificationCenter.default.removeObserver(connectObserver) }
        if let disconnectObserver { NotificationCenter.default.removeObserver(disconnectObserver) }
        haptics?.stop()
    }

    /// Verifies that the cached `GCController` is still in `GCController.controllers()` (guards against silent Bluetooth drops).
    public var hasController: Bool {
        if let presenceProvider {
            return presenceProvider()
        }
        if let c = controller {
            if !GCController.controllers().contains(where: { $0 === c }) {
                refreshController()
            }
        } else {
            refreshController()
        }
        return controller != nil
    }

    /// Returns the active controller's extended gamepad after verifying connection freshness.
    public var extendedGamepad: GCExtendedGamepad? {
        guard hasController else { return nil }
        return controller?.extendedGamepad
    }

    /// Returns the current battery status, or `nil` when disconnected or unsupported / `.unknown`.
    public var battery: BBCControllerBattery? {
        if let batteryProvider {
            return hasController ? batteryProvider() : nil
        }
        guard hasController, let bat = controller?.battery,
              bat.batteryState != .unknown, bat.batteryLevel >= 0 else {
            return nil
        }
        let pct = max(0, min(100, Int((bat.batteryLevel * 100.0).rounded())))
        let charging = (bat.batteryState == .charging || bat.batteryState == .full)
        return BBCControllerBattery(percent: pct, isCharging: charging)
    }

    /// Re-picks the best connected `extendedGamepad`, resets cached edges & light-bar state, and restarts haptics on change.
    public func refreshController() {
        guard presenceProvider == nil else { return }
        let pads = GCController.controllers().filter { $0.extendedGamepad != nil }
        let pick = GCController.current.flatMap { c in pads.contains(c) ? c : nil } ?? pads.first
        if pick !== controller {
            controller = pick
            prevButtons.removeAll()
            lastLight = SIMD3<Float>(-1, -1, -1)
            setupHaptics()
        }
    }

    private func setupHaptics() {
        haptics?.stop()
        haptics = nil
        guard let c = controller,
              let h = c.haptics?.createEngine(withLocality: .default)
                   ?? c.haptics?.createEngine(withLocality: .handles) else {
            return
        }
        h.isAutoShutdownEnabled = false
        h.resetHandler = { [weak h] in try? h?.start() }
        do {
            try h.start()
            haptics = h
        } catch {
            haptics = nil
        }
    }

    // MARK: Edge-Triggered Buttons

    public func edge(_ key: String, _ isPressed: Bool) -> Bool {
        let was = prevButtons[key] ?? false
        prevButtons[key] = isPressed
        return isPressed && !was
    }

    public func syncStandardEdges() {
        guard let pad = extendedGamepad else { return }
        prevButtons["a"] = pad.buttonA.isPressed
        prevButtons["b"] = pad.buttonB.isPressed
        prevButtons["menu"] = pad.buttonMenu.isPressed
        prevButtons["options"] = (pad.buttonOptions?.isPressed == true)
    }

    public func consumeStartEdge() -> Bool {
        guard let pad = extendedGamepad else { return false }
        return edge("a", pad.buttonA.isPressed)
    }

    public func consumeBackEdge() -> Bool {
        guard let pad = extendedGamepad else { return false }
        return edge("b", pad.buttonB.isPressed)
    }

    public func consumePauseEdge() -> Bool {
        guard let pad = extendedGamepad else { return false }
        let menu = edge("menu", pad.buttonMenu.isPressed)
        let options = edge("options", pad.buttonOptions?.isPressed == true)
        return menu || options
    }

    // MARK: Light Bar & CoreHaptics

    public func setLightColor(_ rgb: SIMD3<Float>, threshold: Float = 0.05) {
        guard hasController, let light = controller?.light else { return }
        if simd_distance(rgb, lastLight) > threshold {
            light.color = GCColor(red: rgb.x, green: rgb.y, blue: rgb.z)
            lastLight = rgb
        }
    }

    public func playKick(intensity: Float = 0.25, sharpness: Float = 0.8) {
        guard hasController, let h = haptics else { return }
        let event = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ],
            relativeTime: 0
        )
        if let pattern = try? CHHapticPattern(events: [event], parameters: []),
           let player = try? h.makePlayer(with: pattern) {
            try? player.start(atTime: CHHapticTimeImmediate)
        }
    }

    public func playRumble(
        impactIntensity: Float = 0.95,
        impactSharpness: Float = 0.85,
        continuousIntensity: Float = 0.72,
        continuousSharpness: Float = 0.30,
        duration: TimeInterval = 0.45,
        decayTail: Bool = false
    ) {
        guard hasController else { return }
        if haptics == nil { setupHaptics() }
        guard let h = haptics else { return }
        try? h.start()

        let impact = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: impactIntensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: impactSharpness),
            ],
            relativeTime: 0
        )
        let buzz = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: continuousIntensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: continuousSharpness),
            ],
            relativeTime: 0.04,
            duration: duration
        )

        let curves: [CHHapticParameterCurve]
        if decayTail {
            let end = 0.04 + duration
            curves = [
                CHHapticParameterCurve(
                    parameterID: .hapticIntensityControl,
                    controlPoints: [
                        CHHapticParameterCurve.ControlPoint(relativeTime: 0.04, value: 1.0),
                        CHHapticParameterCurve.ControlPoint(relativeTime: 0.04 + duration * 0.30, value: 0.75),
                        CHHapticParameterCurve.ControlPoint(relativeTime: 0.04 + duration * 0.73, value: 0.30),
                        CHHapticParameterCurve.ControlPoint(relativeTime: end, value: 0.0),
                    ],
                    relativeTime: 0
                )
            ]
        } else {
            curves = []
        }

        guard let pattern = try? CHHapticPattern(events: [impact, buzz], parameterCurves: curves),
              let player = try? h.makePlayer(with: pattern) else {
            return
        }
        try? player.start(atTime: CHHapticTimeImmediate)
    }
}

/// High-level controller state machine shared across all games:
/// - Keeps live `mode` separate from saved `preferredJoystick` (`UserDefaults`).
/// - Skips `.joystick` on F8 when no controller is connected.
/// - Auto-pauses active play on disconnect and auto-restores `.joystick` on reconnect.
/// - Drives periodic low-battery pop-up warnings (startup, F8, reconnect, and every `repeatInterval` seconds).
public final class BBCControllerSession {
    public let monitor: BBCControllerMonitor
    public let allowedModes: [BBCControlMode]
    public private(set) var mode: BBCControlMode
    public private(set) var preferredJoystick: Bool
    public private(set) var pauseBanner: BBCControllerPauseBanner = .none
    public private(set) var lowBatteryToastTimer: Double = 0
    public private(set) var lowBatteryToastPercent: Int = 0

    private let defaults: UserDefaults?
    private let defaultsKey: String
    private let repeatInterval: Double
    private let toastDuration: Double
    private var elapsed: Double = 0
    private var nextBatteryCheckAt: Double = 0
    private let selectsControllerOnConnect: Bool
    private var wasConnected = false
    private var droppedOut = false

    public var showLowBatteryBanner: Bool { lowBatteryToastTimer > 0 }
    public var isMouseActive: Bool { mode == .mouse }
    public var isJoystickActive: Bool { mode == .joystick }
    public var canToggleF8: Bool { allowedModes.contains(.mouse) || monitor.hasController }
    public var f8IsHighlighted: Bool { mode == .joystick }

    /// `selectsControllerOnConnect`: for games with no key to choose the controller; `tick` changes to `.joystick`
    /// whenever a controller connects. Leave it off where F8 chooses.
    public init(
        monitor: BBCControllerMonitor,
        allowedModes: [BBCControlMode] = [.keys, .joystick],
        defaults: UserDefaults? = .standard,
        defaultsKey: String = "controlMode",
        repeatInterval: Double = 90.0,
        toastDuration: Double = 4.5,
        selectsControllerOnConnect: Bool = false
    ) {
        let modes = allowedModes.isEmpty ? [.keys] : allowedModes
        self.monitor = monitor
        self.allowedModes = modes
        self.defaults = defaults
        self.defaultsKey = defaultsKey
        self.repeatInterval = repeatInterval
        self.toastDuration = toastDuration
        self.selectsControllerOnConnect = selectsControllerOnConnect

        let savedRaw = defaults?.string(forKey: defaultsKey)
        let saved = savedRaw.flatMap(BBCControlMode.init(rawValue:)).flatMap { modes.contains($0) ? $0 : nil } ?? modes[0]
        self.preferredJoystick = (saved == .joystick)
        if saved == .joystick && !monitor.hasController {
            self.mode = modes.contains(.keys) ? .keys : modes[0]
        } else {
            self.mode = saved
        }
        if self.mode == .joystick {
            checkBattery(force: true)
        }
    }

    /// Cycles F8 through `allowedModes`, skipping `.joystick` when no controller is connected.
    @discardableResult
    public func cycleMode() -> BBCControlMode {
        let selectable = allowedModes.filter { $0 != .joystick || monitor.hasController }
        guard !selectable.isEmpty else { return mode }
        let next: BBCControlMode
        if let idx = selectable.firstIndex(of: mode) {
            next = selectable[(idx + 1) % selectable.count]
        } else {
            next = selectable[0]
        }
        selectMode(next)
        return mode
    }

    /// Explicitly selects `newMode` (if allowed and available), persisting the user's preference.
    public func selectMode(_ newMode: BBCControlMode) {
        guard allowedModes.contains(newMode) else { return }
        if newMode == .joystick && !monitor.hasController { return }
        mode = newMode
        preferredJoystick = (newMode == .joystick)
        defaults?.set(newMode.rawValue, forKey: defaultsKey)
        pauseBanner = .none
        if newMode == .joystick {
            monitor.syncStandardEdges()
            checkBattery(force: true)
        } else {
            lowBatteryToastTimer = 0
        }
    }

    /// Advances disconnect/reconnect and low-battery monitoring once per frame.
    @discardableResult
    public func tick(
        dt: Double,
        isPlaying: Bool,
        isPaused: Bool,
        allowBatteryPopup: Bool = true
    ) -> BBCControllerTickResult {
        elapsed += max(0, dt)
        if lowBatteryToastTimer > 0 {
            lowBatteryToastTimer = max(0, lowBatteryToastTimer - max(0, dt))
        }

        var modeChanged = false
        var shouldAutoPause = false
        var didReconnect = false
        var afterDropOut = false
        let connected = monitor.hasController
        defer { wasConnected = connected }

        let fallbackMode: BBCControlMode = allowedModes.contains(.keys) ? .keys : allowedModes[0]

        if mode == .joystick && !connected {
            mode = fallbackMode
            droppedOut = true
            modeChanged = true
            lowBatteryToastTimer = 0
            if isPlaying {
                pauseBanner = .disconnected
                shouldAutoPause = true
                monitor.syncStandardEdges()
            }
        } else if preferredJoystick && mode != .joystick && allowedModes.contains(.joystick) && connected {
            mode = .joystick
            modeChanged = true
            didReconnect = true
            afterDropOut = droppedOut
            droppedOut = false
            monitor.syncStandardEdges()
            checkBattery(force: true)
            if isPaused && pauseBanner == .disconnected {
                pauseBanner = .reconnected
            }
        } else if selectsControllerOnConnect && connected && !wasConnected && mode != .joystick {
            selectMode(.joystick)
            modeChanged = mode == .joystick
        }

        if mode == .joystick && allowBatteryPopup {
            checkBattery(force: false)
        }

        return BBCControllerTickResult(
            modeChanged: modeChanged,
            shouldAutoPause: shouldAutoPause,
            didReconnect: didReconnect,
            afterDropOut: afterDropOut
        )
    }

    public func clearPauseBanner() {
        pauseBanner = .none
    }

    /// Always keeps `F8` strip key as the full mode word (`KEYS`/`MOUSE`/`JOYSTICK`);
    /// use this helper for roomy status lines on `F6` Controls and the `PAUSED` overlay.
    public func statusText(showNoController: Bool) -> String {
        if mode == .joystick, let bat = monitor.battery {
            return bat.isCharging
                ? "JOYSTICK (CHARGING \(bat.percent)%)"
                : "JOYSTICK (\(bat.percent)%)"
        }
        if showNoController && !monitor.hasController {
            return "\(mode.title) (NO CONTROLLER)"
        }
        return mode.title
    }

    private func checkBattery(force: Bool) {
        guard mode == .joystick else {
            lowBatteryToastTimer = 0
            return
        }
        if let bat = monitor.battery, bat.isLow {
            if force || elapsed >= nextBatteryCheckAt {
                lowBatteryToastPercent = bat.percent
                lowBatteryToastTimer = toastDuration
                nextBatteryCheckAt = elapsed + repeatInterval
            }
        } else {
            lowBatteryToastTimer = 0
            nextBatteryCheckAt = elapsed + 15.0
        }
    }
}
