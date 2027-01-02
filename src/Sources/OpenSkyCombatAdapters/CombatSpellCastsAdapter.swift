import OpenSkyActorsInterface
import OpenSkyCombat
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyMagicInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface

/// What `CombatSpellCastsAdapter` reads from the session.
@MainActor
public protocol CombatSpellCastsHost: AnyObject, SendableMetatype {
    var actorGraphWorld: any ActorGraphWorldPort { get }
    var actorValues: any ActorValuePort { get }
    var actorWorld: any ActorWorldPort { get }
    var aiWorld: any AIWorldPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var magic: any MagicPort { get }
    var magicWorld: any MagicWorldPort { get }
    var messages: any MessageCoordinatorPort { get }
    var ragdoll: any RagdollPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `CombatWorldAdapter`, over its own narrow host.
public struct CombatSpellCastsAdapter {
    public let game: any CombatSpellCastsHost
}

extension CombatSpellCastsAdapter {
    /// `spell` when its type is Disease. The id is in the load-order space.
    public func disease(_ spell: FormID) -> ReferenceKey? {
        guard
            let resolved = game.magic.caster?.spellbook.spells
                .resolve(spell, fromPlugin: FormIDResolver.loadOrderSpaceName),
            resolved.spellType == .disease
        else { return nil }
        return resolved.key
    }

    /// Gives `key` the disease. The player also gets the notice and the statistic.
    /// See docs/skyrim/magic/diseases.md#contracting-it.
    @discardableResult
    public func contractDisease(_ disease: ReferenceKey, on key: ReferenceKey) -> Bool {
        guard
            let caster = game.magic.caster,
            let holder = game.actorWorld.actorValueHolder(for: key),
            game.magic.carriedSpells.contract(disease, on: holder)
        else { return false }
        if key == .player, let spell = caster.spellbook.spells.spell(key: disease) {
            game.messages.postWorldNotice(.diseaseContracted(name: spell.displayName))
            game.worldState.incrementMiscStat("Diseases Contracted")
        }
        return true
    }

    public func spellLaunch(of spell: ReferenceKey, by key: ReferenceKey) -> SpellLaunch? {
        guard let runtime = game.magic.caster else { return nil }
        let staff = game.actorWorld.actorValueHolder(for: key).flatMap { holder in
            SpellHand.allCases.compactMap { runtime.heldStaff(of: holder, in: $0)?.spell }
                .first { $0.key == spell }
        }
        let cast = staff ?? runtime.spellbook.spells.spell(key: spell)
        return cast.flatMap { game.magicWorld.spellLaunch(of: $0.payload(caster: key)) }
    }
}
