// When a projectile's PROJ alternate trigger sets off its explosion in the air: by
// timer or by proximity. A satellite of `ProjectileRuntime`.
// See docs/skyrim/formats/explosions.md.

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension ProjectileAreaHits {
    /// `fMineExteriorRadiusMult`: a mine outdoors reaches this much farther.
    static let exteriorMineReach: Float = 1.6

    /// The contact an alternate trigger makes at the projectile's position, or nil. A
    /// proximity shot starts its fuse when a hostile living actor comes near, and goes
    /// off when the fuse burns out.
    func alternateDetonation(
        of projectile: inout LiveProjectile, dt: Float
    ) -> ProjectileImpact? {
        let profile = projectile.profile
        if owner.triggeredRunes.contains(projectile.id) {
            return ProjectileImpact(
                distance: 0, position: projectile.position, target: nil, reference: nil
            )
        }
        guard profile.explosion != nil || profile.explosionRecord != nil else { return nil }
        let timerFired = profile.explosionTimer > 0 && projectile.state.age >= profile
            .explosionTimer
        let reach = profile.explosionProximity
            * (owner.world?.projectileIsOutdoors == true ? Self.exteriorMineReach : 1)
        if reach > 0, !projectile.fuse.isBurning, let world = owner.world {
            let candidates = projectile.isPlaced
                ? world.placedMineTriggers(sparing: projectile.ownerFaction)
                : world.mineTriggers(for: projectile.shooter)
            let near = MineTriggerOrder.order(
                candidates.filter { $0.key != projectile.shooter },
                around: projectile.position, within: reach,
                ignoresPlayer: projectile.fuse.ignoresPlayer
            )
            for key in near where !projectile.fuse.isBurning {
                projectile.fuse.notice(key, playerRoll: world.playerSetsOffMine)
            }
        }
        let burnedOut = projectile.fuse.burn(dt)
        guard timerFired || burnedOut else { return nil }
        return ProjectileImpact(
            distance: 0, position: projectile.position, target: nil, reference: nil
        )
    }
}

/// Who a mine tests, in order: the actors within reach by 3D distance, nearest first, and
/// the player last, so the player is tested only when no other actor set it off.
nonisolated enum MineTriggerOrder {
    static func order(
        _ candidates: [MeleeTarget], around position: SIMD3<Float>, within reach: Float,
        ignoresPlayer: Bool
    ) -> [ReferenceKey] {
        let near = candidates
            .filter { !(ignoresPlayer && $0.key == .player) }
            .map { (key: $0.key, distance: simd_distance($0.feet, position)) }
            .filter { $0.distance <= reach }
            .sorted { ($0.distance, $0.key) < ($1.distance, $1.key) }
            .map(\.key)
        return near.filter { $0 != .player } + near.filter { $0 == .player }
    }
}
