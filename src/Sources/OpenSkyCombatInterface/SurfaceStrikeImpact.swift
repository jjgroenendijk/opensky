// The impact of a melee weapon on a wall or an object
// (docs/skyrim/formats/footstep.md#a-melee-weapon-on-a-wall-or-an-object).

public import OpenSkyFormatsESM
import simd

nonisolated public struct SurfaceStrikeImpact: Equatable, Sendable {
    public let impact: Impact
    /// The struck surface's normal, toward the attacker.
    public let normal: SIMD3<Float>
    /// The default Unarmed weapon's set gave the impact, which then shows no particle.
    public let usesUnarmedSet: Bool

    public init(impact: Impact, normal: SIMD3<Float>, usesUnarmedSet: Bool) {
        self.impact = impact
        self.normal = normal
        self.usesUnarmedSet = usesUnarmedSet
    }

    /// Both sounds of the impact play, `SNAM` first.
    public var sounds: [FormID] {
        [impact.sound, impact.secondarySound].compactMap(\.self)
    }

    /// Whether a sound at `point` is near enough to `listener` to start: each axis alone stays
    /// under the sound's own maximum distance.
    public static func isHeard(
        at point: SIMD3<Float>, from listener: SIMD3<Float>, maximumDistance: Float
    ) -> Bool {
        simd_reduce_max(simd_abs(point - listener)) < maximumDistance
    }
}
