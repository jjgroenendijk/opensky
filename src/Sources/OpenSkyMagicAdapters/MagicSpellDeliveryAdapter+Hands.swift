// What a cast from a hand reaches without a projectile: a held ray, a Target Actor spell, and
// a touch (docs/skyrim/magic/spell-delivery.md#target-actor).

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagic
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension MagicSpellDeliveryAdapter {
    var handAiming: HandAiming {
        HandAiming(owner: self)
    }

    struct HandAiming {
        let owner: MagicSpellDeliveryAdapter
    }
}

extension MagicSpellDeliveryAdapter.HandAiming {
    private var game: any MagicSpellDeliveryHost {
        owner.game
    }

    /// The player's ray starts at the node of the casting hand and follows the character.
    func aim(
        within range: Float, of payload: SpellPayload, landsAtFeet: Bool
    ) -> SpellAim {
        guard payload.caster == .player else {
            return owner.aimedSpellTarget(within: range, for: payload.caster)
        }
        guard let shooter = owner.spellShooter(of: payload, from: .player) else { return .none }
        return MagicSpellDeliveryAdapter.Aiming(owner: owner).ray(
            from: shooter.origin,
            reaching: ProjectileFlight.normalized(shooter.aim) * owner.castReach(within: range),
            by: .player, landsAtFeet: landsAtFeet
        )
    }

    /// An NPC that raises a corpse casts straight at it.
    func targetActorAim(within range: Float, of payload: SpellPayload) -> SpellAim {
        let named = payload.caster == .player
            ? crosshairActor : game.combat.loop?.corpseToRaise(by: payload.caster)
        guard let named, let body = body(of: named) else {
            return aim(within: range, of: payload, landsAtFeet: false)
        }
        var aim = SpellAim(
            target: named, position: body.centre, candidates: owner.spellHitCandidates()
        )
        aim.hitSomething = true
        aim.impactPoint = body.centre
        return aim
    }

    func touchTarget(of caster: ReferenceKey) -> ReferenceKey? {
        let order = game.combat.touchOrder(of: caster)
        guard caster == .player else { return order.first }
        return order.first { game.aiWorld.hasClearLine(from: .player, toBodyOf: $0) }
    }

    func chainEffects(of payload: SpellPayload) -> Set<FormID> {
        let records = game.effects.records
        return Set(payload.effectExplosions.filter { link in
            records.resolve(link.explosion, fromPlugin: link.plugin)
                .flatMap(game.combat.explosions.spec(for:))?.isChain == true
        }.map(\.effect))
    }

    /// The actor the activation finds.
    private var crosshairActor: ReferenceKey? {
        guard
            let reference = game.streamer.interactionTarget?.interaction.reference,
            let entry = game.streamer.referenceEntry(formID: reference), entry.placedActor != nil
        else { return nil }
        return entry.key
    }

    private func body(of key: ReferenceKey) -> MeleeTarget? {
        game.combat.projectileTargets().first { $0.key == key }
    }
}
