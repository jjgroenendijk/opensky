// The `OnHit` of a spell entry that reached an actor
// (docs/skyrim/magic/spell-hit-events.md#the-effect-event). It tells only the scripts: the
// fight hears of the spell on its own.

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension MagicSpellDeliveryAdapter {
    var hitReports: MagicHitReports {
        MagicHitReports(game: game)
    }
}

struct MagicHitReports {
    let game: any MagicSpellDeliveryHost

    func reportEffectHit(_ hit: EffectHitNote) {
        guard !haveOneBase(hit.caster, hit.target) else { return }
        var event = ScriptHitEvent(
            target: hit.target, aggressor: hit.caster, source: hit.weapon,
            projectile: hit.projectile
        )
        event.magicSource = hit.source
        game.scripts.runtime?.queueOnHit(event)
    }

    /// Two actors of the same base record never tell each other's scripts.
    private func haveOneBase(_ caster: ReferenceKey, _ target: ReferenceKey) -> Bool {
        guard caster != target else { return true }
        guard let base = base(of: caster) else { return false }
        return base == self.base(of: target)
    }

    private func base(of key: ReferenceKey) -> FormID? {
        game.streamer.referenceEntry(key: key)?.placedActor?.base
    }
}
