// A rune is a projectile on a trigger collision layer. A cone or a spell projectile that
// touches it detonates it on its own next update, and a placed rune gets an `OnHit`.
// See docs/skyrim/magic/spell-delivery.md#cones-and-walls.

import OpenSkyCombatInterface
import OpenSkyGameData

extension ProjectileAreaHits {
    func triggerRunes(by projectile: LiveProjectile, sphere: ConeSphere) {
        for rune in owner.live where rune.profile.isOnTriggerLayer && rune.id != projectile.id {
            guard
                sphere.contact(withSphere: rune.position, radius: rune.profile.collisionRadius)
                != nil,
                owner.triggeredRunes.insert(rune.id).inserted
            else { continue }
            // A cast rune has no reference for a script to sit on.
            if rune.isPlaced {
                ConeEffects(owner: owner).sendHit(of: projectile, to: rune.shooter)
            }
        }
    }
}
