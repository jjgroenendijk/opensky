// A held beam spell, such as Lightning Bolt, shows a new bolt from the hand every relaunch
// interval (docs/engine/lightning-beams.md).

import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagic
import OpenSkyMagicInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import simd

extension MagicHeldMagicAdapter {
    /// Launches the beams each concentrating hand is due, and forgets the hands that let go.
    func launchHeldBeams() {
        let hands = game.magic.caster?.concentratingHands ?? []
        let held = Set(hands.map { CastingLightSlot(caster: $0.caster, hand: $0.hand) })
        state.beamLaunches = state.beamLaunches.filter { held.contains($0.key) }
        for hand in hands {
            launchBeamIfDue(hand)
        }
    }

    private func launchBeamIfDue(_ hand: ConcentratingHand) {
        let slot = CastingLightSlot(caster: hand.caster, hand: hand.hand)
        guard
            let profile = spellDelivery.launchProfile(of: hand.spell.payload(caster: hand.caster)),
            profile.kind == .beam,
            let model = profile.visuals.model
        else { return }
        let relaunch = profile.visuals.relaunchInterval
        let due = LightningBeam.launches(held: hand.held, relaunch: relaunch)
        guard due > state.beamLaunches[slot, default: 0] else { return }
        state.beamLaunches[slot] = due
        guard let origin = handPosition(hand) else { return }
        let aim = spellDelivery.aimedSpellTarget(
            within: profile.range, for: hand.caster, fromHand: true
        )
        let toward = aim.position - origin
        let length = simd_length(toward)
        guard length > 0 else { return }
        game.effectsWorld.effects.showBeam(LightningBeam(
            model: model,
            light: game.effectsWorld.effects.records.resolve(
                profile.visuals.light, fromPlugin: game.combat.explosions.itemPlugin
            ),
            caster: hand.caster, node: hand.hand.magicNode, origin: origin,
            direction: toward / length, length: length,
            fullTime: LightningBeam.heldFullTime(relaunch: relaunch),
            fade: profile.visuals.fadeDuration
        ))
    }

    private func handPosition(_ hand: ConcentratingHand) -> SIMD3<Float>? {
        if let node = game.effectsWorld.effectBones(of: hand.caster)[hand.hand.magicNode] {
            return SIMD3(node.columns.3.x, node.columns.3.y, node.columns.3.z)
        }
        return aimRay(of: hand.caster)?.origin
    }
}
