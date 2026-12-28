// The art `Spell.Preload` loads early
// (docs/skyrim/scripting/papyrus-spell-natives.md#preload).

public import OpenSkyFormatsESM
public import OpenSkyGameData

nonisolated public struct SpellPreloadArt: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// An `ARTO`, or an `RFCT` that names one.
        case effect
        case projectile
        case explosion
        /// The associated item of an effect that gives a weapon.
        case item
    }

    /// A record link, written in `plugin`.
    public struct Link: Equatable, Sendable {
        public let kind: Kind
        public let id: FormID
        public let plugin: String
    }

    public private(set) var links: [Link] = []

    /// The costliest effect counts; an aimed spell looks only at those with a projectile.
    public init(of spell: ResolvedSpell) {
        self.init(
            of: spell.effects, isAimed: spell.data?.delivery == .aimed,
            isCarried: spell.data?.type.isCarried == true
        )
    }

    init(of effects: [ResolvedSpellEffect], isAimed: Bool, isCarried: Bool) {
        let main = MainMagicEffect.index(of: effects, concentration: false) {
            !isAimed || $0.effect?.effect.data?.projectile != nil
        }.flatMap { effects[$0].effect }
        if let main, let data = main.effect.data {
            add(.effect, data.hitVisuals ?? data.hitEffectArt, main.sourcePlugin)
            guard !isCarried else { return }
            add(.effect, data.castingArt, main.sourcePlugin)
            let hasArea = effects.contains { $0.item.area > 0 }
            let dualPlugin = main.dualCastPlugin ?? main.sourcePlugin
            if isAimed {
                add(.projectile, data.projectile, main.sourcePlugin)
                add(.projectile, main.dualCastArt?.projectile, dualPlugin)
            }
            if hasArea {
                add(.explosion, data.explosion, main.sourcePlugin)
                add(.explosion, main.dualCastArt?.explosion, dualPlugin)
            }
            add(.effect, main.dualCastArt?.hitEffectArt, dualPlugin)
        }
        guard !isCarried else { return }
        for effect in effects.compactMap(\.effect) {
            guard effect.effect.data?.flags.contains(.singleInstance) == true else { continue }
            add(.item, effect.effect.data?.associatedItem, effect.sourcePlugin)
        }
    }

    private mutating func add(_ kind: Kind, _ id: FormID?, _ plugin: String) {
        guard let id, id.rawValue != 0 else { return }
        links.append(Link(kind: kind, id: id, plugin: plugin))
    }
}
