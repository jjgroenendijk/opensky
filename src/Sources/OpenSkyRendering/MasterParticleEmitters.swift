import simd

/// How the emitters of a shared `ADDN` master particle system split its births.
/// See docs/skyrim/formats/visual-effects.md#addn.
nonisolated public enum MasterParticleEmitters {
    /// The positions a master system keeps active when its file sets no other number.
    public static let activeLimit = 20

    /// One particle system of the frame. `group` is nil for a system of its own.
    public struct Emitter: Sendable {
        public var group: UInt32?
        public var position: SIMD3<Float>
        /// The most positions that emit in one step; nil for no such limit.
        public var stepLimit: Int?
        public var live = 0
        /// The particles the whole group may have; nil for no such limit.
        public var capacity: Int?

        public init(group: UInt32?, position: SIMD3<Float>, stepLimit: Int? = nil) {
            self.group = group
            self.position = position
            self.stepLimit = stepLimit
        }
    }

    /// The share of its own births each emitter gives this step. An emitter without a group
    /// gives all. In a group over its step limit, only the ones nearest the viewer emit.
    public static func shares(_ emitters: [Emitter], viewer: SIMD3<Float>) -> [Float] {
        var shares = [Float](repeating: 1, count: emitters.count)
        let grouped = emitters.indices.filter { emitters[$0].group != nil }
        for (_, members) in Dictionary(grouping: grouped, by: { emitters[$0].group }) {
            let isFull = emitters[members[0]].capacity.map { capacity in
                members.reduce(0) { $0 + emitters[$1].live } >= capacity
            } ?? false
            let active = min(members.count, activeLimit)
            let limit = min(max(emitters[members[0]].stepLimit ?? active, 0), active)
            let nearest = members.sorted {
                let left = simd_distance_squared(emitters[$0].position, viewer)
                let right = simd_distance_squared(emitters[$1].position, viewer)
                return left == right ? $0 < $1 : left < right
            }
            let share = isFull ? 0 : Float(limit) / Float(active)
            for (rank, index) in nearest.enumerated() {
                shares[index] = rank < limit ? share : 0
            }
        }
        return shares
    }
}
