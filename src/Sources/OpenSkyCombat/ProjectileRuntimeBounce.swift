// An arrow that lands on a material that does not hold arrows, or that a shield
// deflects, bounces: it leaves along its flight reflected about the surface, at a
// tenth of the `PROJ` speed, and does not stick. A satellite of `ProjectileRuntime`.
// See docs/skyrim/combat/projectiles.md#pick-up-bounce-and-stick-in-the-game.

import Foundation
public import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension ProjectileLandings {
    /// The impact on the body of the actor that the arrow's line meets first. With none, the
    /// contact with the capsule stays (docs/skyrim/combat/projectiles.md#an-arrow-on-a-shield).
    func onBody(_ impact: ProjectileImpact, of projectile: LiveProjectile) -> ProjectileImpact {
        let velocity = projectile.state.velocity
        guard
            projectile.payload.arrow != nil, let target = impact.target,
            simd_length(velocity) > 0, simd_length(velocity).isFinite
        else { return impact }
        let along = simd_normalize(velocity)
        let line = RaySegment(
            origin: impact.position - along * Self.bodyLineReach, direction: along,
            maximumDistance: 2 * Self.bodyLineReach
        )
        return owner.world?.bodyStrike(on: target, along: line).map(impact.moved) ?? impact
    }

    /// How far the line reaches before and past the contact with the capsule.
    static let bodyLineReach: Float = 256

    /// Whether a landed arrow bounces instead of sticking. On a shield, its deflection and
    /// the material of its body decide; else the `IPCT` result, when it names one. An arrow
    /// that could not hurt its actor bounces too.
    func bounces(
        _ projectile: LiveProjectile, at impact: ProjectileImpact,
        landing: ProjectilePayloadLanding.Report
    ) -> Bool {
        guard projectile.payload.arrow != nil else { return false }
        if let shield = impact.shield, !landing.destroys {
            return landing.blow?.isDeflected == true
                || !owner.arrows.holds(material: shield.material)
        }
        switch landing.impactResult {
        case 1, 3, 4: return false
        case 2: return true
        default: break
        }
        guard impact.isActor else { return !owner.arrows.holds(material: impact.material) }
        return landing.keptArrow == nil
    }

    /// Sends the arrow on along its reflected flight. It lands again later, harmless.
    func bounce(_ projectile: LiveProjectile, off impact: ProjectileImpact) {
        let direction = Self.reflected(projectile.state.velocity, about: impact.normal)
        var bounced = projectile
        bounced.hasBounced = true
        bounced.bouncedOff = impact.target
        let share = owner.arrows.bounceSpeedShare
            .isFinite ? max(0, owner.arrows.bounceSpeedShare) : 0
        let speed = simd_length(projectile.state.velocity) > 0 ? share : 0
        var state = ProjectileFlight.launch(
            from: impact.position + direction * Self.bounceClearance,
            along: direction, profile: projectile.profile, speedScale: speed
        )
        state.travelled = projectile.state.travelled
        state.age = projectile.state.age
        bounced.state = state
        owner.pendingBounces.append(bounced)
    }

    /// A bounced arrow's next landing: it lies where it came down, and an actor it
    /// falls on keeps nothing.
    func settle(_ projectile: LiveProjectile, at impact: ProjectileImpact) -> ProjectileTrace {
        let lies = !impact.isActor && stick(projectile, at: impact, lying: true)
        return owner.record(
            projectile, outcome: impact.isActor ? .hitActor : .hitStatic,
            at: impact.position, impact: impact, stuck: lies
        )
    }

    /// How far off the surface a bounce starts, so its first step does not touch it again.
    static let bounceClearance: Float = 1

    /// `velocity`'s direction mirrored about `normal`; straight back without one.
    static func reflected(_ velocity: SIMD3<Float>, about normal: SIMD3<Float>?) -> SIMD3<Float> {
        let length = simd_length(velocity)
        guard length > 0, length.isFinite else { return SIMD3(0, 0, 1) }
        let direction = velocity / length
        guard let normal, simd_length(normal) > 0 else { return -direction }
        let unit = simd_normalize(normal)
        return direction - 2 * simd_dot(direction, unit) * unit
    }
}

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
        BounceReadout(owner: self).readout
    }
}

extension ProjectileRuntime {
    /// Builds the projectile readout.
    struct BounceReadout {
        let owner: ProjectileRuntime

        var readout: ProjectileReadout {
            var readout = ProjectileReadout()
            readout.inFlight = owner.live.count
            readout.bouncing = owner.live.count(where: \.hasBounced)
            readout.stuck = owner.stuck.compactMap(\.key)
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
