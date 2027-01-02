// Which actors a dragon rider can lock, and their order.
// docs/skyrim/world/dragon-riding.md#the-target-lock.

import simd

nonisolated public enum MountTargeting {
    /// `fTargetLockXYRange`: candidates are gathered this far away, on the ground plane.
    public static let lockRange: Float = 7500

    /// The actors within the lock range of `centre` on the ground plane, nearest first with
    /// the height counted.
    public static func lockOrder<Key>(
        of actors: [(key: Key, feet: SIMD3<Float>)], around centre: SIMD3<Float>
    ) -> [Key] {
        actors
            .filter { actor in
                let offset = actor.feet - centre
                return simd_length(SIMD2(offset.x, offset.y)) <= lockRange
            }
            .map { (key: $0.key, distance: simd_distance($0.feet, centre)) }
            .sorted { $0.distance < $1.distance }
            .map(\.key)
    }
}
