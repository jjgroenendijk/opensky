// What the engine records on a form as it happens, for the conditions that ask later:
// who killed an actor, friendly hits by the player, and the last actor that attacked
// the player. See docs/engine/condition-functions-world.md#recorded-events.

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface

extension PapyrusWorldStateBridge.RecordReads {
    /// `IsKiller` reads the link on the victim. A death with no known killer clears it.
    public func recordKill(victim: ReferenceKey, killer: ReferenceKey?) {
        bridge.updateScriptedState(of: victim) {
            $0.setForm(ScriptedStateName.killer, killer)
        }
    }

    /// A location its bosses cleared: the flags, and for a clearable one the statistic
    /// and the notice with its music (docs/engine/cleared-locations.md#turning-cleared).
    public func markLocationCleared(_ location: ReferenceKey, isClearable: Bool) {
        guard
            bridge.scriptedState(of: location)
                .flag(ScriptedStateName.cleared) != true else { return }
        bridge.updateScriptedState(of: location) {
            $0.setFlag(ScriptedStateName.cleared, true)
            $0.setFlag(ScriptedStateName.everCleared, true)
        }
        guard isClearable else { return }
        bridge.worldState.incrementMiscStat("Dungeons Cleared")
        if let name = bridge.itemNoticeLines.formName(of: location) {
            bridge.ports.presenter?.postWorldNotice(.locationCleared(name: name))
        }
    }

    /// A blow by the player on an actor that was not hostile counts for `GetFriendHit`.
    /// A blow on the player names its aggressor for `IsLastHostileActor`.
    public func recordHit(_ hit: ScriptHitEvent, targetWasHostile: Bool) {
        if hit.aggressor == .player, hit.target != .player, !targetWasHostile {
            bridge.updateScriptedState(of: hit.target) { state in
                let hits = state.value(ScriptedStateName.friendHits) ?? 0
                state.setValue(ScriptedStateName.friendHits, hits + 1)
            }
        }
        if hit.target == .player, hit.aggressor != .player {
            bridge.updateScriptedState(of: .player) {
                $0.setForm(ScriptedStateName.lastHostileActor, hit.aggressor)
            }
        }
    }
}
