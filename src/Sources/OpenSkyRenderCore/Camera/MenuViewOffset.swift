// A turn and a wider view that an open menu adds to the player's camera, as the Tween
// menu does. See docs/skyrim/ui/tween-menu.md#camera.

/// Added to the player's view pose and field of view each frame; zero leaves them.
nonisolated public struct MenuViewOffset: Equatable, Sendable {
    public var yaw: Float
    public var pitch: Float
    /// Added to the game's field of view number.
    public var fieldOfViewDegrees: Float

    public static let none = MenuViewOffset()

    public init(yaw: Float = 0, pitch: Float = 0, fieldOfViewDegrees: Float = 0) {
        self.yaw = yaw
        self.pitch = pitch
        self.fieldOfViewDegrees = fieldOfViewDegrees
    }
}
