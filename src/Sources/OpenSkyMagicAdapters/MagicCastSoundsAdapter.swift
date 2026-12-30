// What detection hears of a cast. See docs/skyrim/ai/detection-events.md#a-spell-cast.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyRendering
public import OpenSkySessionInterface
import OpenSkyWorldInterface

/// What `MagicCastSoundsAdapter` reads from the session.
@MainActor
public protocol MagicCastSoundsHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var magic: any MagicPort { get }
    var perception: any PerceptionPort { get }
    var perks: any PerkPort { get }
}

/// Part of `MagicWorldAdapter`, over its own narrow host.
struct MagicCastSoundsAdapter {
    let game: any MagicCastSoundsHost
    let state: MagicPartState

    /// One cast that starts now, at the feet of its caster.
    func noteCast(_ spell: ResolvedSpell, by caster: ReferenceKey) {
        guard
            let runtime = game.perception.runtime, let heard = spell.heardEffect?.effect.data,
            let feet = feet(of: caster), makesNoise(spell, by: caster)
        else { return }
        runtime.noteCast(by: caster, level: heard.castingSoundLevel, at: feet)
    }

    func noteCast(_ spell: ReferenceKey, by caster: ReferenceKey) {
        guard let spell = game.magic.caster?.spellbook.record(spell) else { return }
        noteCast(spell, by: caster)
    }

    /// An aimed concentration spell is heard again at each relaunch of its projectile. The
    /// start of the cast already made the first event.
    func noteHeldCasts(_ hands: [ConcentratingHand]) {
        let held = Set(hands.map { CastingLightSlot(caster: $0.caster, hand: $0.hand) })
        state.heardLaunches = state.heardLaunches.filter { held.contains($0.key) }
        for hand in hands where hand.spell.data?.delivery == .aimed {
            guard
                let link = hand.spell.heardEffect?.launch.projectile,
                let profile = game.combat.items?.projectileProfile(link)
            else { continue }
            let slot = CastingLightSlot(caster: hand.caster, hand: hand.hand)
            let due = LightningBeam.launches(
                held: hand.held, relaunch: profile.visuals.relaunchInterval
            )
            guard due > state.heardLaunches[slot, default: 1] else { continue }
            state.heardLaunches[slot] = due
            noteCast(hand.spell, by: hand.caster)
        }
    }

    private func feet(of caster: ReferenceKey) -> SIMD3<Float>? {
        caster == .player
            ? game.gameSession?.locomotion.status.feetPosition
            : game.actorWorld.combatActor(key: caster)?.feet
    }

    /// Mod Spell Casting Sound Event answers yes or no: any value but 0 leaves the full
    /// noise. The sound the player hears stays the same.
    private func makesNoise(_ spell: ResolvedSpell, by caster: ReferenceKey) -> Bool {
        guard let spells = game.magic.caster?.spellbook.spells else { return true }
        var seams = ConditionContext()
        seams[resolution: SpellEvaluationResolution.self] = SpellEvaluationResolution(spell: spell)
        let factor = game.perks.modified(
            1,
            at: .modSpellCastingSoundEvent,
            on: caster,
            subjects: { _ in
                PerkEvaluationSubjects(owner: caster)
                    .binding(.spell, to: spells.conditionSubject(of: spell))
            },
            seams: seams
        )
        return factor != 0
    }
}
