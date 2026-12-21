// The combat loop world's steps: blows, dangers, temperament, and the fight's transients.

import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension CombatLoopWorldPart {
    /// Applies blows, reads dangers and temperament, and trims the fight's transients.
    struct CombatSteps {
        unowned let owner: CombatLoopWorldPart
        var shared: CombatShared {
            owner.shared
        }

        @discardableResult
        func applyCombatBlow(_ amount: Float, to key: ReferenceKey, blow: CombatBlow) -> Bool {
            let damage = shared.damage
            let severs = blow.kind == .power && damage.canSever(
                handType: blow.handType,
                attacker: blow.attacker
            )
            return damage.applyHealthDamage(
                amount, to: key, attacker: blow.attacker, kind: .melee, canSever: severs,
                weapon: blow.weapon
            )
        }

        func combatTemperament(
            of key: ReferenceKey, toward target: ReferenceKey
        ) -> CombatTemperament? {
            ActorReads(owner: owner).combatTemperament(of: key, toward: target)
        }

        func combatAwareness(
            of observer: ReferenceKey, toward target: ReferenceKey
        ) -> CombatAwareness {
            ActorReads(owner: owner).combatAwareness(of: observer, toward: target)
        }

        func combatDangerThreats() -> [DangerThreat] {
            guard
                let projectiles = shared.archery?.projectiles,
                let explosions = projectiles.explosions
            else { return [] }
            return projectiles.live.compactMap { shot in
                guard let spec = explosions.spec(itemLink: shot.profile.explosion)
                else { return nil }
                return DangerRule.threat(
                    id: shot.id, source: shot.shooter,
                    motion: (shot.position, shot.state.velocity),
                    explosion: (spec.damage, spec.radius)
                )
            }
        }

        var combatTransients: CombatTransientCounts {
            var counts = shared.world.movement.bodyTransients
            counts.liveProjectiles = shared.archery?.projectiles.live.count ?? 0
            counts.stuckProjectiles = shared.archery?.projectiles.stuck.count ?? 0
            return counts
        }

        @discardableResult
        func trimCombatTransients(to limits: CombatTransientLimits) -> CombatTransientCounts {
            var removed = CombatTransientCounts()
            if let projectiles = shared.archery?.projectiles {
                removed.liveProjectiles = ProjectileLandings(owner: projectiles)
                    .trimLive(to: limits.liveProjectiles)
                removed.stuckProjectiles = ProjectileLandings(owner: projectiles)
                    .trimStuck(to: limits.stuckProjectiles)
            }
            let bodies = shared.world.movement.trimBodyTransients(to: limits)
            removed.activeRagdolls = bodies.activeRagdolls
            removed.awakeBodies = bodies.awakeBodies
            return removed
        }

        func despawnCombatTransients() {
            shared.archery?.projectiles.despawnAll()
            shared.pendingCommands.append(.resetRagdolls)
        }

        func setCombatMusicActive(_ active: Bool) {
            shared.pendingCommands.append(.setCombatMusic(active: active))
        }

        func makeRuntime(_ data: CombatSessionData) -> CombatLoopRuntime {
            let runtime = CombatLoopRuntime(settings: data.combat, world: owner)
            runtime.tuning.skillUses = data.skillUses
            runtime.tuning.staggers = data.staggers
            runtime.tuning.danger = data.danger
            runtime.friendlyFire = CombatLoopRuntime.FriendlyFire(settings: data.friendlyFire)
            runtime.combatAI = data.combatAI
            runtime.tuning.powerAttacks = data.powerAttacks
            runtime.applyingGameSettings = shared.appliesCombatGameSettings
            return runtime
        }

        func combatCrimeStanding(
            of actor: ReferenceKey, judgedBy helper: ReferenceKey
        ) -> CombatCrimeStanding {
            ActorReads(owner: owner).combatCrimeStanding(of: actor, judgedBy: helper)
        }
    }
}
