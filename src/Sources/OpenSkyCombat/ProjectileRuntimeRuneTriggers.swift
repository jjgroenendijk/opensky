// A rune is a projectile on a trigger collision layer. A cone or a spell projectile that
// touches it detonates it on its own next update, and a placed rune gets an `OnHit`.
// See docs/skyrim/magic/spell-delivery.md#cones-and-walls.

import OpenSkyCombatInterface
import OpenSkyGameData
import OpenSkyMagicInterface

extension ProjectileAreaHits {
    /// Placed runes are projectiles; cast runes wait in the magic of the session.
    func triggerRunes(by projectile: LiveProjectile, sphere: ConeSphere) {
        owner.world?.touchRunes(RuneTouch(
            from: sphere.from, to: sphere.to, radius: sphere.radius
        ))
        for rune in owner.live where rune.profile.isOnTriggerLayer && rune.id != projectile.id {
            guard
                sphere.contact(withSphere: rune.position, radius: rune.profile.collisionRadius)
                != nil,
                owner.triggeredRunes.insert(rune.id).inserted
            else { continue }
            if rune.isPlaced {
                ConeEffects(owner: owner).sendHit(of: projectile, to: rune.shooter)
            }
        }
    }
}
