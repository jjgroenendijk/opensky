// The threats among the projectiles in flight and the objects about to explode
// (docs/skyrim/ai/danger-avoidance.md#what-counts-as-a-threat).

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension CombatLoopWorldPart {
    @MainActor
    struct ShotThreats {
        /// A thrown object that explodes on a timer counts from this age.
        static let thrownDelay: Float = 0.5

        unowned let owner: CombatLoopWorldPart

        func all() -> [DangerThreat] {
            shots() + owner.shared.world.movement.objectThreats()
        }

        /// Whether a fighter raises its ward for a shot
        /// (docs/skyrim/combat/npc-casting.md#a-dangerous-projectile).
        func isShotComing(at key: ReferenceKey) -> Bool {
            guard let actor = owner.combatActor(key: key) else { return false }
            let body = DangerBody(
                key: key, feet: actor.feet, yaw: actor.yaw,
                radius: actor.capsule.radius * actor.scale,
                height: actor.capsule.height * actor.scale
            )
            let track = DangerTrack.moving(
                from: actor.feet, velocity: owner.shared.loop?.combatVelocity(of: key) ?? .zero,
                seconds: DangerSettings.listSeconds
            )
            return shots().contains {
                !$0.isBeam && $0.isNoticed(by: body) && $0.hits(body, on: track)
            }
        }

        private func shots() -> [DangerThreat] {
            guard let projectiles = owner.shared.archery?.projectiles else { return [] }
            return (projectiles.live + projectiles.flames.map(\.flame)).compactMap(threat)
        }

        /// Nil for a projectile that is never dangerous.
        private func threat(of shot: LiveProjectile) -> DangerThreat? {
            let profile = shot.profile
            let damage = damage(of: shot)
            guard
                !profile.isHitscan, !shot.isPlaced,
                profile.explosionTimer <= 0 || shot.state.age >= Self.thrownDelay,
                damage > 0
            else { return nil }
            let stands = profile.kind == .flame || profile.kind == .beam
            var threat = DangerThreat(
                id: profile.kind == .flame ? .flame(shot.shooter) : .shot(shot.id),
                source: shot.shooter, position: shot.position,
                velocity: stands
                    ? owner.shared.loop?.combatVelocity(of: shot.shooter) ?? .zero
                    : shot.state.velocity,
                damage: damage, radius: profile.collisionRadius
            )
            if profile.isCone || profile.kind == .flame {
                threat.growth = profile.coneRadius(travelled: 1) - profile.collisionRadius
            }
            if profile.isCone {
                threat.radius = profile.coneRadius(travelled: shot.state.travelled)
                    + DangerThreat.slack
            }
            if stands {
                threat.reach = shot.launchDirection * profile.range
            }
            threat.isBeam = profile.kind == .beam
            return threat
        }

        /// The weapon's damage, the spell's on `Health`, and that of the impact explosion.
        /// The conditions of an effect have no subject and no target here.
        private func damage(of shot: LiveProjectile) -> Float {
            let damage = shot.payload.destructionDamage
            let magic = owner.shared.world.magic
            return damage.own
                + damage.effectTotal { magic.holds($0, subject: nil, target: nil) }
                + (owner.shared.explosions.spec(of: shot.profile)?.damage ?? 0)
        }
    }
}
