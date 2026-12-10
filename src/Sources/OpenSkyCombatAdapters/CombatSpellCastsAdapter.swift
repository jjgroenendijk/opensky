import OpenSkyActorsInterface
import OpenSkyBehavior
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
    var magic: any MagicPort { get }
    var magicWorld: any MagicWorldPort { get }
    var messages: any MessageCoordinatorPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `CombatWorldAdapter`, over its own narrow host.
public struct CombatSpellCastsAdapter {
    public let game: any CombatSpellCastsHost
}

extension CombatSpellCastsAdapter {
    /// Vanilla NPCs cast from either hand. OpenSky picks the right one, which
    /// is a simplification, not an observation.
    public static let castHand = SpellHand.right

    /// The first of `spells` whose type is Disease. The ids are in the load-order space.
    public func disease(among spells: [FormID]) -> ReferenceKey? {
        guard let store = game.magic.caster?.spellbook.spells else { return nil }
        return spells.lazy
            .compactMap { store.resolve($0, fromPlugin: FormIDResolver.loadOrderSpaceName) }
            .first { $0.spellType == .disease }?.key
    }

    /// Gives `key` the disease. The player also gets the notice and the statistic.
    /// See docs/engine/diseases.md#contracting-it.
    @discardableResult
    public func contractDisease(_ disease: ReferenceKey, on key: ReferenceKey) -> Bool {
        guard
            let caster = game.magic.caster,
            let holder = game.actorWorld.actorValueHolder(for: key),
            caster.spellbook.learn(disease, on: holder)
        else { return false }
        if key == .player, let spell = caster.spellbook.spells.spell(key: disease) {
            game.messages.postWorldNotice(.diseaseContracted(name: spell.displayName))
            game.worldState.incrementMiscStat("Diseases Contracted")
        }
        return true
    }

    /// The combat AI casts only while the graph's `bVoiceReady` is true; a graph without it
    /// reads false. A body with no graph at all has nothing to read and may shout.
    @discardableResult
    public func shout(_ spell: ReferenceKey, by key: ReferenceKey) -> Bool {
        guard let holder = game.actorWorld.actorValueHolder(for: key) else { return false }
        if let graph = game.actorGraphWorld.graphInstance(of: key) {
            let ready = graph.variable(named: NPCVoiceGraphNames.voiceReady)
            guard ready.map({ $0.realValue != 0 }) == true else { return false }
        }
        return game.magic.shoutVoice.npcShout(spell, by: holder)
    }

    @discardableResult
    public func beginCast(_ spell: ReferenceKey, by key: ReferenceKey) -> Bool {
        guard
            let runtime = game.magic.caster,
            let holder = game.actorWorld.actorValueHolder(for: key)
        else { return false }
        // A held staff casts from the hand it is in; it is not a spell to ready.
        if runtime.heldStaff(of: holder)?.spell.key != spell {
            guard
                attempt({ try runtime.spellbook.equip(spell, in: Self.castHand, on: holder) })
                != nil
            else { return false }
        }
        return runtime.begin(Self.castHand, on: holder).failure == nil
    }

    /// A maintained cast under its SPIT minimum keeps running after release.
    /// An NPC has no button still held, so that cast is dropped instead.
    @discardableResult
    public func releaseCast(by key: ReferenceKey) -> Bool {
        guard
            let runtime = game.magic.caster,
            let holder = game.actorWorld.actorValueHolder(for: key)
        else { return false }
        let outcome = runtime.release(Self.castHand, on: holder)
        if runtime.phase(of: Self.castHand, on: key).isCasting {
            runtime.cancel(Self.castHand, on: holder)
        }
        return outcome.isFinished
    }

    public func cancelCast(by key: ReferenceKey) {
        guard
            let runtime = game.magic.caster,
            let holder = game.actorWorld.actorValueHolder(for: key)
        else { return }
        runtime.cancel(Self.castHand, on: holder)
    }

    /// A value modifier on Health that is not detrimental, such as Healing.
    private static func restoresHealth(_ effect: ResolvedSpellEffect) -> Bool {
        guard let data = effect.effect?.effect.data else { return false }
        return data.archetype == .valueModifier
            && data.relatedActorValue == ActorValueIdentity.index(named: "Health")
            && !data.flags.contains(.detrimental) && !data.flags.contains(.hostile)
    }
}

extension CombatSpellCastsAdapter {
    /// The spells and shouts an NPC can cast, for the combat loop.
    struct CastingFactsReads {
        let game: any CombatSpellCastsHost

        func castingFacts(of key: ReferenceKey) -> CombatCastingFacts? {
            guard
                let runtime = game.magic.caster,
                let values = game.actorValues.runtime,
                let holder = game.actorWorld.actorValueHolder(for: key)
            else { return nil }
            game.magic.itemUse.grantAuthoredSpells(to: holder)
            return CombatCastingFacts(
                magicka: values.current(of: holder).magicka,
                spells: runtime.spellbook.knownSpells(of: holder)
                    .map { candidate($0, runtime: runtime) }
                    + [staffCandidate(of: holder, runtime: runtime)].compactMap(\.self),
                shouts: CombatShoutChoice.allowsShouts(
                    recoveryLeft: game.magic.shoutVoice.npcVoiceCast(of: key)?.recoverySeconds ?? 0
                ) ? game.magic.shoutVoice.npcShouts(of: holder).compactMap(shoutOption) : []
            )
        }

        /// A shout as its strongest word with a spell. An NPC has no Shout Recovery Mult, so
        /// the word's own recovery time is the cooldown.
        private func shoutOption(_ shout: ResolvedShout) -> CombatSpellOption? {
            guard let word = shout.words.last(where: { $0.spell != nil }), let spell = word.spell
            else { return nil }
            return CombatSpellOption(
                spell: spell.key,
                cost: 0,
                range: game.magicWorld.castReach(within: spell.data?.range ?? 0),
                purpose: .shout,
                cooldownSeconds: game.magicWorld.shoutCooldown(
                    recovery: word.entry.recoveryTime, multiplier: 1
                )
            )
        }

        /// A held staff is an option while its charge is above one cast's cost
        /// (`fCombatInventoryResourceCurrentRequiredMult`, 1). Its cost is paid with
        /// charge, so the magicka test does not apply (docs/engine/combat-equipment.md).
        private func staffCandidate(
            of holder: ActorValueHolder, runtime: any CasterRuntimePort
        ) -> CombatSpellCandidate? {
            guard
                let staff = runtime.heldStaff(of: holder),
                staff.charge > Float(staff.spell.cost.cost)
            else { return nil }
            let candidate = candidate(staff.spell, runtime: runtime, paidWithCharge: true)
            return CombatSpellCandidate(
                option: candidate.option, isSpell: true, targetsSelf: candidate.targetsSelf,
                isDeliverable: candidate.isDeliverable, isHostile: candidate.isHostile,
                fitsHand: true, restoresHealth: candidate.restoresHealth
            )
        }

        private func candidate(
            _ spell: ResolvedSpell,
            runtime: any CasterRuntimePort,
            paidWithCharge: Bool = false
        ) -> CombatSpellCandidate {
            let delivery = spell.data?.delivery ?? .selfTarget
            var option = CombatSpellOption(
                spell: spell.key,
                cost: paidWithCharge ? 0 : Float(spell.cost.cost),
                range: game.magicWorld.castReach(within: spell.data?.range ?? 0),
                chargeSeconds: spell.chargeSeconds,
                isConcentration: spell.data?.castingType == .concentration
            )
            option.scriptDelay = spell.effects.compactMap(\.effect?.effect.data)
                .filter { $0.archetype == .script }.map(\.scriptAIDelay).max()
            option.score = NPCSpellRating.score(of: spell, range: option.range)
            return CombatSpellCandidate(
                option: option,
                isSpell: spell.spellType == .spell,
                targetsSelf: delivery == .selfTarget,
                isDeliverable: SpellDelivery.isImplemented(
                    delivery,
                    castingType: spell.data?.castingType
                ),
                isHostile: spell.effects.contains {
                    $0.effect?.effect.data?.flags.contains(.hostile) == true
                },
                fitsHand: runtime.spellbook
                    .occupancy(of: spell, in: CombatSpellCastsAdapter.castHand) != nil,
                restoresHealth: spell.effects
                    .contains(where: CombatSpellCastsAdapter.restoresHealth)
            )
        }
    }
}
