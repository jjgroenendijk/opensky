// The dangerous projectiles in flight
// (docs/skyrim/combat/npc-casting.md#a-dangerous-projectile).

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

        func isShotComing(at key: ReferenceKey) -> Bool {
            guard
                let projectiles = owner.shared.archery?.projectiles,
                let actor = owner.combatActor(key: key)
            else { return false }
            let body = CombatShotThreat.Body(
                key: key, feet: actor.feet, yaw: actor.yaw,
                radius: actor.capsule.radius * actor.scale,
                height: actor.capsule.height * actor.scale,
                velocity: owner.shared.loop?.combatVelocity(of: key) ?? .zero
            )
            return (projectiles.live + projectiles.flames.map(\.flame)).contains {
                threat(of: $0)?.threatens(body) == true
            }
        }

        /// Nil for a projectile that is never dangerous.
        private func threat(of shot: LiveProjectile) -> CombatShotThreat? {
            let profile = shot.profile
            guard
                profile.kind != .beam, !profile.isHitscan, !shot.hasBounced, !shot.isPlaced,
                profile.explosionTimer <= 0 || shot.state.age >= Self.thrownDelay,
                damage(of: shot) > 0
            else { return nil }
            let isFlame = profile.kind == .flame
            var threat = CombatShotThreat(
                shooter: shot.shooter, position: shot.position,
                velocity: isFlame
                    ? owner.shared.loop?.combatVelocity(of: shot.shooter) ?? .zero
                    : shot.state.velocity,
                radius: profile.isCone
                    ? profile.coneRadius(travelled: shot.state.travelled)
                    : profile.collisionRadius
            )
            if profile.isCone || isFlame {
                threat.growth = profile.coneRadius(travelled: 1) - profile.collisionRadius
            }
            if isFlame {
                threat.flame = shot.launchDirection * profile.range
            }
            return threat
        }

        /// The weapon's damage, the spell's on `Health`, and that of the impact explosion.
        private func damage(of shot: LiveProjectile) -> Float {
            let arrow = shot.payload.arrow
            return (arrow?.damage.applied ?? 0)
                + (arrow?.enchantment?.destructionDamage ?? 0)
                + (shot.payload.spell?.destructionDamage ?? 0)
                + (owner.shared.explosions.spec(of: shot.profile)?.damage ?? 0)
        }
    }
}
