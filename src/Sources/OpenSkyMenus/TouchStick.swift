// The round touch stick under the left thumb. It starts where the thumb lands
// (docs/opensky/ui/touch-controls.md).

import simd

nonisolated public struct TouchStick: Equatable, Sendable {
    /// The points from the middle to full speed.
    public static let radius: Float = 56
    /// A thumb that rests this near the middle does not move the player.
    static let deadZone: Float = 0.15

    public private(set) var centre: SIMD2<Float>
    /// The knob from the centre, in points, never outside the ring.
    public private(set) var knob: SIMD2<Float> = .zero

    public init(centre: SIMD2<Float>) {
        self.centre = centre
    }

    /// Past the ring the whole stick follows the thumb, so turning round stays short.
    public mutating func move(to point: SIMD2<Float>) {
        let offset = point - centre
        let length = simd_length(offset)
        guard length > Self.radius else {
            knob = offset
            return
        }
        knob = offset / length * Self.radius
        centre = point - knob
    }

    /// x to the right and y forward, each -1 to 1. It grows from zero at the dead zone.
    public var value: SIMD2<Float> {
        let length = simd_length(knob) / Self.radius
        guard length > Self.deadZone else { return .zero }
        let strength = min((length - Self.deadZone) / (1 - Self.deadZone), 1)
        return SIMD2(knob.x, -knob.y) / (length * Self.radius) * strength
    }
}
