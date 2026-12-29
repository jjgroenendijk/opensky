// The bodies a touch spell of the player or an NPC can reach
// (docs/skyrim/magic/spell-delivery.md#touch).

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics

extension CombatMeleeWorldPart {
    func touchOrder(of caster: ReferenceKey) -> [ReferenceKey] {
        let world = shared.world
        guard caster == .player else {
            guard
                let actor = world.residentActors().first(where: { $0.key == caster }),
                let unarmed = actor.unarmedReach
            else { return [] }
            return SpellTouch(
                body: body(of: actor), facing: actor.yaw, reach: unarmed * actor.scale,
                touchesDead: false
            )
            .order(actorBodies() + [playerBody])
        }
        let player = shared.meleeAttacker
        guard let unarmed = player.unarmedReach else { return [] }
        let mount = world.playerMount
        let locked = world.playerLockedTarget
        return SpellTouch(
            body: playerBody, facing: player.facing, reach: unarmed * player.scale,
            touchesDead: true
        )
        .order(actorBodies().filter { $0.key != mount && (locked == nil || $0.key == locked) })
    }

    private var playerBody: MeleeTarget {
        let player = meleeAttacker
        var body = MeleeTarget(key: player.key, feet: player.feet, capsule: player.capsule)
        body.bodyRadius = player.bodyRadius
        return body
    }

    private func actorBodies() -> [MeleeTarget] {
        shared.world.residentActors().map(body)
    }

    private func body(of actor: CombatActorObservation) -> MeleeTarget {
        var body = MeleeTarget(key: actor.key, feet: actor.feet, capsule: actor.capsule)
        body.bodyRadius = bodyRadius(of: actor.key, scale: actor.scale)
        body.isDead = actor.isDead
        return body
    }
}
