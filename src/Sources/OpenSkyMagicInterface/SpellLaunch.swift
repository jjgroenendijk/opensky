public import OpenSkyGameData

/// The projectile an actor's spell would launch now, for a test of its line of fire.
nonisolated public struct SpellLaunch: Equatable, Sendable {
    public let origin: SIMD3<Float>
    public let profile: ProjectileProfile
    /// The larger of the explosion's radius and the largest spell area, world units.
    public let blastRadius: Float

    public init(origin: SIMD3<Float>, profile: ProjectileProfile, blastRadius: Float) {
        self.origin = origin
        self.profile = profile
        self.blastRadius = blastRadius
    }
}
