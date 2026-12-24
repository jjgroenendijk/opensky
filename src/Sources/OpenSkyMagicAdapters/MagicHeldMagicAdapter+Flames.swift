// A held flame spell, such as Flames, damages the objects in it at every relaunch.
// See docs/skyrim/scripting/papyrus-destruction.md#held-flames.

import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagic
import OpenSkyMagicInterface
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import simd

extension MagicHeldMagicAdapter {
    /// Launches the flame of each concentrating hand that is due, and forgets the hands
    /// that let go.
    func launchHeldFlames(_ hands: [ConcentratingHand], delta: Float) {
        let held = Set(hands.map { CastingLightSlot(caster: $0.caster, hand: $0.hand) })
        state.flameTimers = state.flameTimers.filter { held.contains($0.key) }
        for hand in hands {
            HeldFlames(owner: self).launchIfDue(
                hand.spell.payload(caster: hand.caster), from: hand, delta: delta
            )
        }
    }

    /// Damages the objects a held flame reaches.
    struct HeldFlames {
        let owner: MagicHeldMagicAdapter

        func launchIfDue(_ payload: SpellPayload, from hand: ConcentratingHand, delta: Float) {
            guard
                payload.destructionDamage > 0,
                let profile = owner.spellDelivery.launchProfile(of: payload),
                profile.kind == .flame
            else { return }
            let slot = CastingLightSlot(caster: hand.caster, hand: hand.hand)
            guard
                HeldFlame.launches(
                    &owner.state.flameTimers[slot], by: delta,
                    interval: profile.visuals.relaunchInterval
                ),
                let origin = owner.handPosition(hand),
                let aim = owner.aimRay(of: hand.caster)?.direction,
                let bridge = owner.game.scripts.bridge
            else { return }
            let struck = objects(
                from: origin - aim * HeldFlame.startBehind, along: aim,
                range: profile.range, caster: hand.caster
            )
            let effects = owner.game.effectsWorld
            for key in Set(struck.compactMap { bridge.referenceKey(forFormID: $0) }).sorted() {
                _ = effects.applyDestructionDamage(
                    payload.destructionDamage, to: key, by: hand.caster
                )
            }
        }

        /// The object at the first hit of each ray. An actor stops a ray too.
        private func objects(
            from start: SIMD3<Float>, along aim: SIMD3<Float>, range: Float, caster: ReferenceKey
        ) -> [FormID] {
            let combat = owner.game.combat
            let targets = combat.projectileTargets()
            let turn = owner.state.flameRandom.unit() * HeldFlame.fullTurn
            return HeldFlame.directions(along: aim, turn: turn).compactMap { direction in
                ProjectileImpactQuery.first(
                    step: ProjectileStep(from: start, to: start + direction * range, radius: 0),
                    targets: targets, shooter: caster, sweep: { combat.sweepProjectile($0) }
                )?.reference
            }
        }
    }
}
