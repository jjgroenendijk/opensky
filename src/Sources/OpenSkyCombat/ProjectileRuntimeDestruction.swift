// Explosions that break a destructible projectile in flight, such as a spit with one
// 0 percent stage that bursts. A satellite of `ProjectileRuntime`.
// See docs/skyrim/scripting/papyrus-destruction.md, section "Projectiles".

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import simd

/// One explosion's destruction damage, before falloff.
nonisolated struct ProjectileBlast: Equatable, Sendable {
    let position: SIMD3<Float>
    let radius: Float
    let damage: Float
}

extension ProjectileRuntime {
    /// Applies the blasts since the last update to each destructible projectile in reach,
    /// as external damage times falloff. A stage that disables or destroys removes the
    /// projectile first; then each passed stage sets off its explosion and debris there.
    func applyPendingBlasts() -> [ProjectileTrace] {
        guard !pendingBlasts.isEmpty else { return [] }
        let blasts = pendingBlasts
        pendingBlasts = []
        var finished: [ProjectileTrace] = []
        var broken: [(LiveProjectile, [Destructible.Stage])] = []
        live = live.compactMap { projectile in
            var projectile = projectile
            let passed = Self.blastStages(blasts, on: &projectile)
            if !passed.isEmpty {
                broken.append((projectile, passed))
            }
            let removes = passed.contains {
                $0.flags & (DestructionProgress.disable | DestructionProgress.destroy) != 0
            }
            guard removes else { return projectile }
            finished.append(
                record(projectile, outcome: .destroyed, at: projectile.position, impact: nil)
            )
            return nil
        }
        for (projectile, stages) in broken {
            for stage in stages {
                setOff(stage, of: projectile)
            }
        }
        return finished
    }

    /// The stages `blasts` move `projectile` through, in order.
    static func blastStages(
        _ blasts: [ProjectileBlast], on projectile: inout LiveProjectile
    ) -> [Destructible.Stage] {
        guard let data = projectile.profile.destruction else { return [] }
        var passed: [Destructible.Stage] = []
        for blast in blasts {
            let amount = ExplosionFalloff.damage(
                blast.damage, radius: blast.radius,
                distance: simd_distance(projectile.position, blast.position)
            )
            guard amount > 0 else { continue }
            passed += projectile.destruction.apply(damage: amount, to: data, forced: false)
        }
        return passed
    }

    private func setOff(_ stage: Destructible.Stage, of projectile: LiveProjectile) {
        guard let explosions else { return }
        let position = projectile.position
        if let spec = explosions.spec(itemLink: stage.explosion) {
            var origin = ExplosionOrigin(
                shooter: projectile.shooter, location: projectile.location,
                rotation: projectile.modelRotation,
                cause: explosions.world?.objectCause(of: projectile.shooter)
            )
            origin.weapon = projectile.payload.arrow?.weapon
            explosions.detonate(spec, at: position, cause: .projectile, origin: origin)
        }
        if
            stage.debrisCount > 0,
            let debris = explosions.records.resolve(stage.debris, fromPlugin: explosions.itemPlugin)
        {
            explosions.throwDebris(debris, at: position, scale: 1, count: Int(stage.debrisCount))
        }
    }
}
