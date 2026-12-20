// A `PGRE` trap rune as a cell hands it to the projectile runtime.
// See docs/skyrim/formats/hazards.md#phzd-and-pgre.

public import OpenSkyFormatsESM
public import OpenSkyGameData

/// One placed trap rune: a lobber projectile that waits, armed, where the cell put it.
nonisolated public struct PlacedRuneSpec: Equatable, Sendable {
    /// The `PGRE` reference, which stands in as the rune's shooter.
    public let key: ReferenceKey
    public let profile: ProjectileProfile
    public let position: SIMD3<Float>
    /// `XOWN`, else the cell's owner, when that owner is a faction.
    public let ownerFaction: ReferenceKey?

    public init(
        key: ReferenceKey, profile: ProjectileProfile, position: SIMD3<Float>,
        ownerFaction: ReferenceKey?
    ) {
        self.key = key
        self.profile = profile
        self.position = position
        self.ownerFaction = ownerFaction
    }
}
