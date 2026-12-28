/// The buttons under a controller's two sticks, which the shared part has no place for. The browser's numbers for them are 10 and 11.
extension GCExtendedGamepad {
    private nonisolated(unsafe) static let sticks = (left: GCControllerButtonInput(), right: GCControllerButtonInput())
    private nonisolated(unsafe) static let home = GCControllerButtonInput()
    public static func webSticks(_ v: UnsafePointer<Float>) { sticks.left.value = v[10]; sticks.right.value = v[11]; home.value = v[16] }
    public var leftThumbstickButton: GCControllerButtonInput? { GCExtendedGamepad.sticks.left }
    public var rightThumbstickButton: GCControllerButtonInput? { GCExtendedGamepad.sticks.right }
    public var buttonHome: GCControllerButtonInput? { GCExtendedGamepad.home }
    /// The rest by name, such as "Button Share". Browsers have no standard numbers for them.
    public var buttons: [String: GCControllerButtonInput] { [:] }
}
/// A browser's rumble never stops by itself.
extension CHHapticEngine {
    public var stoppedHandler: (Int) -> Void { get { { _ in } } set {} }
}
