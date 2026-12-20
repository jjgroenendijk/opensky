// Range and lifetime limits and transient caps on projectiles, enforced by the combat loop. `live`
// and `stuck` are
// append-only, so index 0 is the oldest. Corpses and bodies are capped by their own
// registries (docs/skyrim/combat/loop.md).

import Foundation
import OpenSkyCombatInterface
import OpenSkyGameData
import OpenSkyPhysics

extension ProjectileLandings {
    /// Whether the projectile has run out of range or lifetime. Range is the shorter
    /// of the PROJ `range` and GMST `fVisibleNavmeshMoveDist`; past the latter a shot
    /// does no damage (UESP). A zero value bounds nothing.
    func expiry(of projectile: LiveProjectile) -> ProjectileOutcome? {
        guard !projectile.isPlaced else { return nil }
        let limits = [projectile.profile.range, owner.settings.visibleMoveDistance.value]
            .filter { $0 > 0 }
        if let range = limits.min(), projectile.state.travelled >= range {
            return .outOfRange
        }
        let lifetime = projectile.profile.lifetime
        if lifetime > 0, projectile.state.age >= lifetime {
            return .expired
        }
        return nil
    }

    /// Cancels the oldest projectiles until at most `limit` fly. Each is traced as
    /// `.cancelled`, so a capped shot stays visible. A placed rune does not count.
    /// Returns the count.
    @discardableResult
    func trimLive(to limit: Int) -> Int {
        let flying = owner.live.filter { !$0.isPlaced }
        let excess = flying.count - max(0, limit)
        guard excess > 0 else { return 0 }
        for projectile in flying.prefix(excess) {
            owner.record(projectile, outcome: .cancelled, at: projectile.position, impact: nil)
        }
        owner.removeOldestLive(excess)
        return excess
    }

    /// Pulls the oldest stuck arrows out of the world until at most `limit`
    /// remain standing. Oldest first for the same reason and with the same
    /// exactness: `stuck` is append-only.
    ///
    /// - Returns: how many were removed.
    @discardableResult
    func trimStuck(to limit: Int) -> Int {
        let excess = owner.stuck.count - max(0, limit)
        guard excess > 0 else { return 0 }
        owner.removeStuckArrows(Array(owner.stuck.indices.prefix(excess)))
        return excess
    }
}
