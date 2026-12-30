// The explosions that lie ahead of an object that took damage
// (docs/skyrim/ai/danger-avoidance.md#what-counts-as-a-threat).

public import OpenSkyFormatsESM

nonisolated public struct DestructionOutlook: Equatable, Sendable {
    /// A stage ahead that explodes, and the damage left to it.
    nonisolated public struct Blast: Equatable, Sendable {
        public let explosion: ReferenceKey
        public let damageLeft: Float

        public init(explosion: ReferenceKey, damageLeft: Float) {
            self.explosion = explosion
            self.damageLeft = damageLeft
        }
    }

    public let reference: ReferenceKey
    /// What the object deals to itself each second now.
    public let selfDamagePerSecond: Float
    /// The nearest stage first.
    public let blasts: [Blast]

    public init(reference: ReferenceKey, selfDamagePerSecond: Float, blasts: [Blast]) {
        self.reference = reference
        self.selfDamagePerSecond = selfDamagePerSecond
        self.blasts = blasts
    }
}
