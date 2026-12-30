// The damage a projectile gives a destructible object that it strikes.
// See docs/skyrim/scripting/papyrus-destruction.md#spell-projectiles.

public import OpenSkyFormatsESM
internal import OpenSkyGameData

nonisolated public struct ObjectHealthDamage: Equatable, Sendable {
    public struct Part: Equatable, Sendable {
        public let amount: Float
        /// The conditions of the magic effect record, not those of the spell's entry.
        public let conditions: ConditionList
    }

    /// The damage of the weapon that shot the projectile.
    public var own: Float
    public private(set) var parts: [Part]

    public init(own: Float = 0) {
        self.own = own
        parts = []
    }

    /// The hostile and detrimental effects on `Health`, as the record writes them.
    init(of effects: [ResolvedSpellEffect]) {
        self.init(effects.map { (magnitude: $0.item.magnitude, effect: $0.effect) })
    }

    init(_ effects: [(magnitude: Float, effect: ResolvedMagicEffect?)]) {
        own = 0
        parts = effects.compactMap { magnitude, effect in
            guard let effect = effect?.effect else { return nil }
            let amount = magnitude * Self.share(of: effect.data)
            return amount == 0 ? nil : Part(amount: amount, conditions: effect.conditions)
        }
    }

    /// The effects whose conditions `holds` accepts.
    public func effectTotal(where holds: (ConditionList) -> Bool) -> Float {
        parts.reduce(0) { sum, part in
            part.conditions.conditions.isEmpty || holds(part.conditions) ? sum + part.amount : sum
        }
    }

    /// The larger of the projectile's own damage and its effects.
    public func total(where holds: (ConditionList) -> Bool) -> Float {
        max(own, effectTotal(where: holds))
    }

    /// 1 for `Health` as the first value, plus the weight when `Health` is the second one.
    private static func share(of data: MagicEffectData?) -> Float {
        guard
            let data, data.flags.isSuperset(of: [.hostile, .detrimental]),
            !data.flags.contains(.noMagnitude)
        else { return 0 }
        let health = ActorValueIdentity.index(named: "Health")
        return (data.relatedActorValue == health ? 1 : 0)
            + (data.secondActorValue == health ? data.secondActorValueWeight : 0)
    }
}
