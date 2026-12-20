import simd

/// Picks which emitters of a shared `ADDN` master particle system emit this frame.
/// See docs/skyrim/formats/visual-effects.md#addn.
nonisolated public enum MasterParticleEmitters {
    /// The game keeps at most this many emitter positions active, from one shared pool.
    public static let activeLimit = 20

    /// The indices of the emitters that stay quiet: every grouped emitter past the
    /// `limit` nearest the viewer. Ungrouped emitters (nil group) always emit.
    public static func quiet(
        groups: [UInt32?],
        positions: [SIMD3<Float>],
        viewer: SIMD3<Float>,
        limit: Int = activeLimit
    ) -> Set<Int> {
        let grouped = groups.indices.filter { groups[$0] != nil }
        guard grouped.count > limit else { return [] }
        let nearest = grouped.sorted {
            let left = simd_distance_squared(positions[$0], viewer)
            let right = simd_distance_squared(positions[$1], viewer)
            return left == right ? $0 < $1 : left < right
        }
        return Set(nearest.dropFirst(max(limit, 0)))
    }
}
