// The race menu's head look: the mouse or the stick moves the player's look target while
// the character cannot turn (docs/skyrim/ui/race-menu.md, "The player while the menu is open").

import Foundation
import simd

nonisolated public struct RaceMenuHeadLook: Equatable, Sendable {
    /// A press right of this part of the screen width starts a mouse look.
    static let pressRegion: Float = 0.45
    /// Mouse units for the whole range of each value.
    static let mouseRange = SIMD2<Float>(600, 300)
    static let maxYaw: Float = 120 * .pi / 180
    static let maxPitch: Float = 30 * .pi / 180
    /// How far from the eye the look target sits.
    public static let targetDistance: Float = 50
    /// Below this length the stick counts as centred.
    static let stickDeadZone: Float = 0.1

    /// Left-right and up-down, each -1...1.
    public private(set) var value = SIMD2<Float>.zero
    public private(set) var isDragging = false

    public init() {}

    /// `fraction` is the press point's x over the screen width.
    public mutating func press(atFraction fraction: Float) {
        isDragging = fraction > Self.pressRegion
    }

    public mutating func release() {
        isDragging = false
    }

    /// Pointer motion in view points; positive y is down.
    public mutating func drag(deltaX: Float, deltaY: Float) {
        guard isDragging else { return }
        value = Self.clamped(value + SIMD2(-deltaX, -deltaY) / Self.mouseRange)
    }

    /// The stick's value this frame; positive y is up. A centred stick keeps the last
    /// value, so the mouse look is not undone by an idle gamepad.
    public mutating func stick(_ stick: SIMD2<Float>) {
        guard simd_length_squared(stick) > Self.stickDeadZone * Self.stickDeadZone else { return }
        value = Self.clamped(stick)
    }

    /// The turn from the model facing, in radians; positive yaw turns left, seen from above.
    public var yaw: Float {
        -value.x * Self.maxYaw
    }

    public var pitch: Float {
        value.y * Self.maxPitch
    }

    /// The world point the head turns to. `facingYaw` counts from +X, counter-clockwise.
    public func target(eye: SIMD3<Float>, facingYaw: Float) -> SIMD3<Float> {
        let heading = facingYaw + yaw
        let direction = SIMD3(
            cos(heading) * cos(pitch), sin(heading) * cos(pitch), sin(pitch)
        )
        return eye + direction * Self.targetDistance
    }

    private static func clamped(_ value: SIMD2<Float>) -> SIMD2<Float> {
        simd_clamp(value, SIMD2(repeating: -1), SIMD2(repeating: 1))
    }
}
