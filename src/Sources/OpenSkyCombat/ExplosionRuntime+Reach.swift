// Which actors a blast reaches through its walls, and the health it takes off them.
// A satellite of `ExplosionRuntime`. See docs/skyrim/combat/explosions.md#damage.

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

extension ExplosionRuntime {
    /// The actors inside the radius that no wall shields. The distance counts from the
    /// actor's position. A player who made the blast is among them, an NPC is not. A wall
    /// shields nobody when the blast ignores line of sight. `OnHit` comes before the wall
    /// test, so an actor behind a wall gets it too.
    func reach(
        _ spec: ExplosionSpec, at position: SIMD3<Float>, origin: ExplosionOrigin
    ) -> (reached: [MeleeTarget], shielded: [ReferenceKey]) {
        guard let world else { return ([], []) }
        let notices = ExplosionNotices(world: world, spec: spec, origin: origin)
        let start = ExplosionSight.start(center: position, direction: origin.direction)
        var reached: [MeleeTarget] = []
        var shielded: [ReferenceKey] = []
        for target in world.explosionTargets() where !origin.spares(target.key) {
            let share = ExplosionFalloff.fraction(
                radius: spec.radius, distance: simd_distance(position, target.feet)
            )
            guard share > 0 else { continue }
            notices.reach(target.key)
            if !spec.ignoresLineOfSight {
                let centre = target.feet + SIMD3(0, 0, target.capsule.height / 2)
                let end = target.key == .player ? world.explosionViewer() ?? centre : centre
                let hit = world.explosionObstruction(from: start, to: end)
                if ExplosionSight.blocks(hitDistance: hit, direction: origin.direction) {
                    if target.key != origin.shooter {
                        shielded.append(target.key)
                    }
                    continue
                }
            }
            reached.append(target)
        }
        return (reached, shielded)
    }

    /// The blow on each reached actor but the shooter, then health scaled by the shooter's
    /// skill. The blow is reported for no damage too.
    func damage(
        _ spec: ExplosionSpec, reached: [MeleeTarget], at position: SIMD3<Float>,
        origin: ExplosionOrigin
    ) -> [ReferenceKey: Float] {
        guard spec.isHostile, let world else { return [:] }
        let notices = ExplosionNotices(world: world, spec: spec, origin: origin)
        let scale = ExplosionSkill.scale(skill: origin.skill, isPlayer: origin.shooter == .player)
        var damaged: [ReferenceKey: Float] = [:]
        for target in reached where target.key != origin.shooter {
            let amount = ExplosionFalloff.damage(
                spec.damage, radius: spec.radius, distance: simd_distance(position, target.feet)
            ) * scale
            projectiles?.world?.reportScriptHit(notices.blow(on: target.key, damage: amount))
            guard amount > 0 else { continue }
            if world.applyExplosionDamage(amount, to: target.key, from: origin.shooter) {
                damaged[target.key] = amount
                if let cause = origin.cause {
                    world.noteTrapHit(on: target.key, by: cause, damage: amount)
                }
                if let owner = origin.cause ?? origin.shooter {
                    world.noteExplosionSound(owner: owner, level: spec.soundLevel, at: target.feet)
                }
            }
        }
        return damaged
    }
}

/// What an explosion tells about the hits it lands: two `OnHit` events for an actor, one
/// for an object. See docs/skyrim/combat/explosions.md#the-onhit-events.
@MainActor
struct ExplosionNotices {
    /// The `WEAP` "Unarmed", the source of a blow without a weapon.
    static let unarmed = FormID(0x0000_01F4)

    let world: any ExplosionWorld
    let spec: ExplosionSpec
    let origin: ExplosionOrigin

    /// The first event names the cause.
    func reach(_ target: ReferenceKey) {
        world.queueExplosionHit(event(
            on: target, by: origin.cause ?? origin.shooter, source: origin.weapon ?? spec.form
        ))
    }

    /// The second event names the owner.
    func blow(on target: ReferenceKey, damage: Float) -> ScriptHitEvent {
        event(
            on: target, by: origin.shooter, source: origin.weapon ?? Self.unarmed, damage: damage
        )
    }

    func passCause(to object: ReferenceKey) {
        guard let cause = origin.cause ?? origin.shooter else { return }
        world.passExplosionCause(cause, to: object)
    }

    private func event(
        on target: ReferenceKey, by aggressor: ReferenceKey?, source: FormID?, damage: Float = 0
    ) -> ScriptHitEvent {
        var hit = ScriptHitEvent(
            target: target, aggressor: aggressor ?? target, source: source, damage: damage
        )
        hit.isFromNobody = aggressor == nil
        hit.isBlast = true
        return hit
    }
}
