// A held beam spell, such as Lightning Bolt, shows a new bolt from the hand every relaunch
// interval (docs/skyrim/magic/lightning-beams.md).

import OpenSkyCombatInterface
import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagic
import OpenSkyMagicInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import simd

extension MagicHeldMagicAdapter {
    /// Launches the beams each concentrating hand and each scripted cast is due, and forgets
    /// those that ended.
    func launchHeldBeams(_ hands: [ConcentratingHand], scripted: [ScriptedChannel] = []) {
        let beams = HeldBeams(owner: self)
        let held = Set(hands.map(beams.slot) + scripted.map(beams.slot))
        state.beamLaunches = state.beamLaunches.filter { held.contains($0.key) }
        for hand in hands {
            beams.launchIfDue(hand)
        }
        for channel in scripted {
            beams.launchIfDue(channel)
        }
    }

    func handPosition(_ hand: ConcentratingHand) -> SIMD3<Float>? {
        if let node = game.effectsWorld.effectBones(of: hand.caster)[hand.hand.magicNode] {
            return SIMD3(node.columns.3.x, node.columns.3.y, node.columns.3.z)
        }
        return aimRay(of: hand.caster)?.origin
    }
}

extension MagicHeldMagicAdapter {
    /// Shows a new bolt from a concentrating hand each time its beam is due.
    struct HeldBeams {
        let owner: MagicHeldMagicAdapter

        func slot(_ hand: ConcentratingHand) -> CastingLightSlot {
            CastingLightSlot(caster: hand.caster, hand: hand.hand)
        }

        func slot(_ channel: ScriptedChannel) -> CastingLightSlot {
            CastingLightSlot(caster: channel.source, hand: .right, isScripted: true)
        }

        func launchIfDue(_ hand: ConcentratingHand) {
            guard
                let profile = dueBeam(
                    of: hand.spell.payload(caster: hand.caster), held: hand.held,
                    in: slot(hand)
                ),
                let origin = owner.handPosition(hand)
            else { return }
            var payload = hand.spell.payload(caster: hand.caster)
            payload.hand = hand.hand
            let aim = owner.spellDelivery.handAim(within: profile.range, of: payload)
            show(
                profile, in: slot(hand), over: BeamLine(
                    origin: origin, end: aim.impactPoint ?? aim.position,
                    direction: owner.aimRay(of: hand.caster)?.direction
                )
            )
        }

        func launchIfDue(_ channel: ScriptedChannel) {
            let scripted = owner.spellDelivery.scripted
            guard
                let profile = dueBeam(
                    of: channel.payload, held: channel.held, in: slot(channel)
                ),
                let origin = scripted.castingPoint(of: channel.source)
            else { return }
            let aim = scripted.aim(
                from: channel.source, toward: channel.target, within: profile.range
            )
            show(
                profile, in: slot(channel),
                over: BeamLine(origin: origin, end: aim.impactPoint ?? aim.position)
            )
        }

        /// The beam `payload` launches, when a new bolt of it is due. Notes the launch.
        private func dueBeam(
            of payload: SpellPayload, held: Float, in slot: CastingLightSlot
        ) -> ProjectileProfile? {
            guard
                let profile = owner.spellDelivery.launchProfile(of: payload),
                profile.kind == .beam, profile.visuals.model != nil
            else { return nil }
            let due = LightningBeam.launches(
                held: held, relaunch: profile.visuals.relaunchInterval
            )
            guard due > owner.state.beamLaunches[slot, default: 0] else { return nil }
            owner.state.beamLaunches[slot] = due
            return profile
        }

        private func show(
            _ profile: ProjectileProfile, in slot: CastingLightSlot, over line: BeamLine
        ) {
            let game = owner.game
            let toward = line.end - line.origin
            let length = simd_length(toward)
            guard length > 0, let model = profile.visuals.model else { return }
            game.magic.touchRunes(RuneTouch(from: line.origin, to: line.end))
            game.effectsWorld.effects.showBeam(LightningBeam(
                model: model,
                light: game.effectsWorld.effects.records.resolve(
                    profile.visuals.light, fromPlugin: game.combat.explosions.itemPlugin
                ),
                caster: slot.caster, node: slot.hand.magicNode, origin: line.origin,
                direction: line.direction ?? toward / length,
                length: length,
                fullTime: LightningBeam.heldFullTime(relaunch: profile.visuals.relaunchInterval),
                fade: profile.visuals.fadeDuration
            ))
        }
    }
}

/// Where a bolt starts and ends. Without a direction it points at its end.
private struct BeamLine {
    let origin: SIMD3<Float>
    let end: SIMD3<Float>
    var direction: SIMD3<Float>?
}
