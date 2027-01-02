// Counts a kill in the player's statistics.

import OpenSkyActorsInterface
import OpenSkyCombat
public import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldState

/// What `KillCountAdapter` reads from the session.
@MainActor
public protocol KillCountHost: AnyObject, SendableMetatype {
    var combatRecords: (any CombatRecordsPort)? { get }
    var magicWorld: any MagicWorldPort { get }
    var scripts: any ScriptPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `RagdollWorldAdapter`, over its own narrow host.
struct KillCountAdapter {
    let game: any KillCountHost

    func countKill(of victim: ReferenceKey, holder: ActorValueHolder) {
        let magicWorld = game.magicWorld
        let bridge = game.scripts.bridge
        let bunnies = game.combatRecords?.miscStatSources.bunnyFaction
        let stats = KillStats.stats(
            hasKeyword: { magicWorld.actorHasKeyword($0, on: holder) },
            isBunny: bunnies.flatMap { bridge?.isInFaction(victim, faction: $0) } ?? false,
            inBeastForm: bridge?.scriptedState(of: .player)
                .flag(ScriptedStateName.beastForm) == true
        )
        for stat in stats {
            game.worldState.incrementMiscStat(stat)
        }
    }
}
