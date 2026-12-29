// The `OnHit` a projectile sends to the first thing it hits
// (docs/skyrim/magic/spell-hit-events.md#the-projectile-event).

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface

nonisolated extension LiveProjectile {
    /// The default weapon of the `PROJ` is the source when it names one, else what was shot.
    func hitEvent(on target: ReferenceKey) -> ScriptHitEvent {
        var event = ScriptHitEvent(
            target: target, aggressor: shooter,
            source: profile.defaultWeapon ?? payload.arrow?.weapon,
            projectile: profile.projectile
        )
        event.magicSource = payload.spell?.spell
        event.isNonHostile = payload.spell?.isHostile == false
        return event
    }
}
