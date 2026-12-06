// A cone or flame projectile, such as Flames or Unrelenting Force: a sphere that grows as
// it flies and hits actors on every step. Every `fConeProjectileEnvironmentTimer` seconds
// it looks straight down to mark the ground or ripple the water, and flies on.
// See docs/engine/spell-delivery.md.

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension ProjectileRuntime {
    /// Runs the cone's ground clock, and tests the ground below it when it is due.
    func lookDown(_ projectile: inout LiveProjectile, dt: Float) {
        let mark = ConeGroundTest.advance(
            &projectile.coneClock, by: dt, settings: magicWorld
        ) ? groundMark(below: projectile) : nil
        switch mark {
        case let .ground(impact): playConeMark(impact, of: projectile)
        case let .ripple(position, size):
            explosions?.impulses?.world?.showWaterRipple(
                at: position, strength: ConeGroundTest.rippleStrength(size: size)
            )
        case nil: return
        }
    }

    /// The first actor the growing sphere touches on this step. A cone never stops at a wall.
    func coneImpact(
        of projectile: LiveProjectile, from previous: SIMD3<Float>, targets: [MeleeTarget]
    ) -> ProjectileImpact? {
        ProjectileImpactQuery.firstActor(
            along: ProjectileStep(
                from: previous, to: projectile.position,
                radius: projectile.profile.coneRadius(travelled: projectile.state.travelled)
            ),
            targets: targets,
            shooter: projectile.shooter
        )
    }

    private func groundMark(below projectile: LiveProjectile) -> ConeGroundMark? {
        guard let world else { return nil }
        let center = projectile.position
        let radius = projectile.profile.coneRadius(travelled: projectile.state.travelled)
        let length = ConeGroundTest.rayLength(settings: magicWorld, radius: radius)
        guard length > 0 else { return nil }
        let hit = world.sweepProjectile(
            ShapeSweepQuery.sphere(
                center: center, radius: 0, direction: SIMD3(0, 0, -1), maximumDistance: length
            )
        )
        let water = explosions?.impulses?.world?.waterHeight(at: SIMD2(center.x, center.y))
        return ConeGroundTest.mark(
            ConeLook(center: center, radius: radius),
            ground: hit.map {
                ConeGround(distance: $0.distance, reference: $0.reference, material: $0.material)
            },
            waterHeight: water, settings: magicWorld
        )
    }

    private func playConeMark(_ impact: ProjectileImpact, of projectile: LiveProjectile) {
        guard let world, let impacts else { return }
        let material = impact.material
        let resolved = projectile.payload.spell?.impactDataSet.flatMap {
            impacts.resolve(dataSet: $0, material: material)
        }
        guard var resolved else { return }
        resolved.surfaceNormal = impact.normal
        world.playProjectileImpact(resolved, at: impact.position)
    }
}

/// Where a cone looks down from, and its radius then.
nonisolated struct ConeLook {
    let center: SIMD3<Float>
    let radius: Float
}

/// The ground the downward ray hit.
nonisolated struct ConeGround {
    let distance: Float
    let reference: FormID?
    let material: FormID?
}

/// What one look below a cone found.
nonisolated enum ConeGroundMark: Equatable {
    /// Ground no farther than the water: the cone's impact plays there.
    case ground(ProjectileImpact)
    /// Water near under the cone: a ripple of `size` plays on the surface.
    case ripple(SIMD3<Float>, size: Float)
}

/// The pure half of the cone's ground test. See docs/engine/spell-delivery.md.
nonisolated enum ConeGroundTest {
    /// Havok units per world unit, for the cone radius the ray length and the ripple add.
    static let physicsUnitsPerWorldUnit: Float = 1 / 69.991_25
    /// The built-in factor of the ripple size.
    static let rippleScale: Float = 100

    /// Adds `dt` to the clock. When it reaches the timer, it goes back to 0 and the test runs.
    static func advance(_ clock: inout Float, by dt: Float, settings: MagicWorldSettings) -> Bool {
        clock += dt.isFinite ? max(dt, 0) : 0
        guard clock >= settings.coneEnvironmentTimer else { return false }
        clock = 0
        return true
    }

    /// The ray's length: the setting plus the radius in physics units.
    static func rayLength(settings: MagicWorldSettings, radius: Float) -> Float {
        max(settings.coneEnvironmentDistance, 0) + radius * physicsUnitsPerWorldUnit
    }

    /// The ground mark when the ray hit ground no farther than the water, else a ripple when
    /// the water surface is within the setting distance below the cone, else nothing.
    static func mark(
        _ look: ConeLook, ground: ConeGround?, waterHeight: Float?, settings: MagicWorldSettings
    ) -> ConeGroundMark? {
        let center = look.center
        let radius = look.radius
        let height = waterHeight.map { center.z - $0 }
        let waterNear = height.map { $0 >= 0 && $0 <= settings.coneEnvironmentDistance } ?? false
        if let ground, !waterNear || ground.distance <= height ?? .infinity {
            let point = center - SIMD3(0, 0, ground.distance)
            return .ground(ProjectileImpact(
                distance: ground.distance, position: point, target: nil,
                reference: ground.reference, material: ground.material, normal: SIMD3(0, 0, 1)
            ))
        }
        guard waterNear, let height, let waterHeight, settings.coneEnvironmentDistance > 0
        else { return nil }
        let size = height / settings.coneEnvironmentDistance * radius * physicsUnitsPerWorldUnit
            * rippleScale
        return .ripple(SIMD3(center.x, center.y, waterHeight), size: size)
    }

    /// The ring strength of a ripple of `size`; a full-size ring is strength 1.
    static func rippleStrength(size: Float) -> Float {
        size.isFinite ? min(max(size / rippleScale, 0), 1) : 0
    }
}
