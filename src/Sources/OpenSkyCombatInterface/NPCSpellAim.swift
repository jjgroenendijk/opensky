// What an NPC's aimed spell is aimed with. See docs/skyrim/combat/archery.md#the-aim.

public import OpenSkyGameData

nonisolated public struct NPCSpellAim: Equatable, Sendable {
    public let origin: SIMD3<Float>
    public let point: SIMD3<Float>
    /// The target's movement, units per second.
    public let velocity: SIMD3<Float>
    public let profile: ProjectileProfile
    /// Whether the caster's combat aim is a little off. A concentration spell and the shout
    /// of a package are not.
    public let isNoisy: Bool
    /// The ways from `point` to the other body points the noise may take.
    public var drifts: [SIMD3<Float>] = []

    public init(
        origin: SIMD3<Float>, point: SIMD3<Float>, velocity: SIMD3<Float>,
        profile: ProjectileProfile, isNoisy: Bool
    ) {
        self.origin = origin
        self.point = point
        self.velocity = velocity
        self.profile = profile
        self.isNoisy = isNoisy
    }
}
