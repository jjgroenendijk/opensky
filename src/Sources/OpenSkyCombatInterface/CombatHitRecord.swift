public import OpenSkyFormatsESM
import simd

nonisolated public enum CombatHitKind: String, Equatable, Sendable {
    case melee
    case ranged
    case spell
    /// A fall, a trap, an explosion, or another hit with no attack behind it.
    case other
}

nonisolated public struct CombatHitRecord: Equatable, Sendable {
    /// Health the hit took, after difficulty.
    public var damage: Float
    public var kind: CombatHitKind
    public var attacker: ReferenceKey?
    /// Where the hit came from, when no attacker stands there, such as a spell's impact.
    public var origin: SIMD3<Float>?
    /// Where the blow touched the target; nil when it is not known.
    public var point: SIMD3<Float>?
    /// The weapon that struck; nil for a fist, a spell, or a hit without a weapon.
    public var weapon: FormID?
    /// A block took away part of the damage.
    public var wasBlocked = false
    /// The blow was a bash with a shield or a weapon.
    public var isBash = false

    public init(
        damage: Float,
        kind: CombatHitKind,
        attacker: ReferenceKey? = nil,
        origin: SIMD3<Float>? = nil
    ) {
        self.damage = damage
        self.kind = kind
        self.attacker = attacker
        self.origin = origin
    }
}
