// Which explosion a spell's projectile carries, chosen when the spell is cast. See
// docs/skyrim/combat/explosions.md#a-spells-explosion.

public import OpenSkyFormatsESM
import OpenSkyGameData

/// The explosion of one cast: whose it is, how wide, and whether it hurts.
nonisolated public struct SpellExplosion: Equatable, Sendable {
    nonisolated public enum Source: Equatable, Sendable {
        /// The `PROJ` record's own explosion.
        case projectile
        /// The main effect's `MGEF` explosion, written in `plugin`; nil sets none off.
        case effect(FormID?, plugin: String)
    }

    public var source = Source.projectile
    /// The area of the costliest effect that has one, feet; nil keeps the `EXPL` radius.
    public var area: UInt32?
    /// False when that effect is not hostile: the explosion then does no damage.
    public var isHostile = true

    public init() {}

    /// The costliest Aimed effect picks the source by its area, and the costliest effect
    /// with an area gives the size.
    init(of effects: [ResolvedSpellEffect], concentration: Bool) {
        let aimed = MainMagicEffect.index(of: effects, concentration: false) {
            $0.effect?.effect.data?.delivery == .aimed
        }
        if let aimed, Self.area(of: effects[aimed]) > 0 {
            let main = MainMagicEffect.index(of: effects, concentration: concentration)
                .flatMap { effects[$0].effect }
            source = .effect(main?.effect.data?.explosion, plugin: main?.sourcePlugin ?? "")
        }
        let widest = MainMagicEffect.index(of: effects, concentration: false) {
            Self.area(of: $0) > 0
        }
        if let widest {
            area = Self.area(of: effects[widest])
            isHostile = effects[widest].effect?.effect.data?.flags.contains(.hostile) == true
        }
    }

    /// The area of one entry, which the `MGEF` No Area flag turns off.
    private static func area(of entry: ResolvedSpellEffect) -> UInt32 {
        entry.effect?.effect.data?.flags.contains(.noArea) == true ? 0 : entry.item.area
    }
}

/// A magic effect's explosion on an actor, as the effects world sets it off.
nonisolated public struct EffectExplosion: Equatable, Sendable {
    public let explosion: ReferenceKey
    public let actor: ReferenceKey
    public let caster: ReferenceKey
    /// World units; nil keeps the `EXPL` radius.
    public var radius: Float?
    public var isHostile = true
    /// The hand the spell left, whose casting node turns the explosion.
    public var hand: SpellHand?

    public init(explosion: ReferenceKey, actor: ReferenceKey, caster: ReferenceKey) {
        self.explosion = explosion
        self.actor = actor
        self.caster = caster
    }
}

/// The explosion the magic effect of one entry names, before its link is resolved.
nonisolated public struct SpellEffectExplosion: Equatable, Sendable {
    /// The entry's effect, as the spell names it.
    public let effect: FormID
    public let explosion: FormID
    /// The plugin `explosion` is relative to.
    public let plugin: String
}
