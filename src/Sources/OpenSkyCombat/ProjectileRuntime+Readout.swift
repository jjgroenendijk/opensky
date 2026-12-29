// The aim of an NPC's spell, and what `state projectiles` shows of the runtime.
// A satellite of `ProjectileRuntime`.

import Foundation
public import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension ProjectileRuntime {
    /// The launch direction of an NPC's aimed spell, or nil when its `PROJ` keeps the
    /// caster's own aim. See docs/skyrim/combat/archery.md#the-aim.
    public func npcSpellAim(_ aim: NPCSpellAim) -> SIMD3<Float>? {
        let profile = aim.profile
        guard profile.correctsCombatAim else { return nil }
        // A beam or a flame arrives at once.
        let isInstant = profile.kind == .beam || profile.kind == .flame
        let gravity = isInstant ? 0 : profile.aimGravity
        let led = isInstant ? aim.point : NPCArcheryAim.lead(
            from: aim.origin, to: aim.point, velocity: aim.velocity, speed: profile.speed,
            gravity: gravity
        )
        let point = NPCArcheryAim.noisy(
            led, random: &spellAimRandom,
            variance: NPCArcheryAim.spellAimVariance(concentration: !aim.isNoisy),
            drifts: aim.drifts
        )
        return NPCArcheryAim.ballistic(
            from: aim.origin, to: point, speed: profile.speed, gravity: gravity
        )
    }
}

extension ProjectileRuntime {
    /// The shots in the air, the arrows standing, and the newest landings.
    var readout: ProjectileReadout {
        ReadoutBuilder(owner: self).readout
    }
}

extension ProjectileRuntime {
    /// Builds the projectile readout.
    struct ReadoutBuilder {
        let owner: ProjectileRuntime

        var readout: ProjectileReadout {
            var readout = ProjectileReadout()
            readout.inFlight = owner.live.count
            readout.stuck = owner.stuck.filter { $0.arrow.bounceVelocity == nil }
                .compactMap(\.key)
            readout.bounced = owner.stuck.filter { $0.arrow.bounceVelocity != nil }
                .compactMap(\.key)
            readout.hung = owner.hung.compactMap { projectile in
                guard case let .node(node, actor, _) = projectile.place else { return nil }
                return HungProjectileRow(actor: actor, node: node, age: projectile.age)
            }
            readout.placedRunes = owner.live.filter(\.isPlaced).map {
                PlacedRuneRow(key: $0.shooter, position: $0.position, burning: $0.fuse.isBurning)
            }
            readout.landings = owner.trace.map { entry in
                var landing = ProjectileReadout.Landing(
                    outcome: entry.outcome.rawValue, position: entry.endPosition
                )
                landing.target = entry.target
                landing.material = entry.material
                landing.stuck = entry.stuck
                landing.bounced = entry.bounced
                landing.damage = entry.appliedDamage
                landing.spellTargets = entry.spellHit?.targetCount
                landing.spellEntries = entry.spellHit?.entryCount
                landing.spellRefusals = entry.spellHit?.refusals.count
                landing.spellMagnitudes = entry.spellHit?.adjustments
                    .map { $0.baseMagnitude * $0.multiplier } ?? []
                landing.spellLanded = entry.spellHit?.landedCount
                landing.spellSkipped = entry.spellHit?.skippedCount
                landing.spellHealthTaken = entry.spellHit?.healthTaken
                landing.spellOutcomes = entry.spellHit?.entryOutcomes ?? []
                return landing
            }
            return readout
        }
    }
}
