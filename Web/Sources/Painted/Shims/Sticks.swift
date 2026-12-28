/// The buttons under a controller's two sticks, which the shared part has no place for. The browser's numbers for them are 10 and 11.
extension GCExtendedGamepad {
    private nonisolated(unsafe) static let sticks = (left: GCControllerButtonInput(), right: GCControllerButtonInput())
    public static func webSticks(_ v: UnsafePointer<Float>) { sticks.left.value = v[10]; sticks.right.value = v[11] }
    public var leftThumbstickButton: GCControllerButtonInput? { GCExtendedGamepad.sticks.left }
    public var rightThumbstickButton: GCControllerButtonInput? { GCExtendedGamepad.sticks.right }
}
