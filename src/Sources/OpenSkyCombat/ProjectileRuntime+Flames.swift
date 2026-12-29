// One launch of a flame projectile: a few rays that hit at once, with no body in flight.
// See docs/skyrim/magic/flame-spells.md#launches.

public import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension ProjectileRuntime {
    /// How far behind the launch point an actor's rays start.
    static let flameStartBehind: Float = 64

    /// Casts one launch's `rays` and lands the flame on what they reach. The shown impact is
    /// the first ray's that hit a reference, so `rays` come in the game's order.
    /// - Returns: the shortest hit distance over the range, or 1 when nothing was hit.
    @discardableResult
    public func launchFlame(
        _ shot: ProjectileShot, from shooter: ProjectileShooter, rays: [SIMD3<Float>]
    ) -> Float {
        let range = shot.profile.range
        guard let world, range > 0 else { return 1 }
        let start = shooter.origin - shooter.aim * Self.flameStartBehind
        let targets = world.projectileTargets().filter {
            !world.flamePasses($0.key, from: shooter.key)
        }
        let hits = rays.compactMap { ray in
            let end = start + ray * range
            let hit = ProjectileImpactQuery.first(
                step: ProjectileStep(from: start, to: end, radius: 0),
                targets: targets, shooter: shooter.key,
                sweep: { world.sweepProjectile($0, meeting: shot.profile.solidLayers) }
            )
            world.touchRunes(RuneTouch(from: start, to: hit?.position ?? end))
            return hit
        }
        let flame = LiveProjectile(
            id: 0, shooter: shooter.key, profile: shot.profile, payload: shot.payload,
            launchPosition: shooter.origin, launchDirection: shooter.aim,
            location: shooter.location,
            state: ProjectileFlightState(position: shooter.origin, velocity: shooter.aim)
        )
        ProjectilePayloadLanding(
            world: world, areaSettings: areaSettings, impacts: impacts, explosions: explosions
        ).landFlame(flame, impacts: hits)
        flames.removeAll { $0.flame.shooter == shooter.key }
        flames.append((flame, 0))
        return min((hits.map(\.distance).min() ?? range) / range, 1)
    }
}

extension ProjectileRuntime {
    /// Forgets a flame once its next launch did not come.
    func ageFlames(by seconds: Float) {
        flames = flames.map { ($0.flame, $0.age + seconds) }
            .filter { $0.age <= $0.flame.profile.visuals.relaunchInterval }
    }
}

extension ProjectilePayloadLanding {
    /// Each actor and each object is hit once. Only one impact shows, and only its target
    /// hears of the hit.
    func landFlame(_ flame: LiveProjectile, impacts: [ProjectileImpact]) {
        guard
            let shown = impacts.first(where: { $0.isActor || $0.reference != nil })
            ?? impacts.first
        else { return }
        var actors: Set<ReferenceKey> = []
        var objects: Set<FormID> = []
        for impact in impacts {
            if let actor = impact.target {
                guard actors.insert(actor).inserted else { continue }
                applySpell(flame, impact: impact, sendsHitEvent: impact == shown)
            } else if let object = impact.reference, objects.insert(object).inserted {
                damageStruckObject(flame, impact: impact)
            }
        }
        playImpact(of: shown, projectile: flame)
    }
}
