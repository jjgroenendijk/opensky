// What the engine records on a form as it happens, for the conditions that ask later:
// who killed an actor, friendly hits by the player, and the last actor that attacked
// the player. See docs/skyrim/scripting/condition-functions-world.md#recorded-events.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension PapyrusWorldStateBridge.RecordReads {
    /// `IsKiller` reads the link on the victim. A death with no known killer clears it.
    /// The hour lets the boss check age the death.
    public func recordKill(victim: ReferenceKey, killer: ReferenceKey?) {
        bridge.updateScriptedState(of: victim) {
            $0.setForm(ScriptedStateName.killer, killer)
            $0.setValue(ScriptedStateName.deathHour, wholeGameHour.map(Float.init))
        }
    }

    private var wholeGameHour: Int? {
        bridge.natives.session.clockSource?().map {
            Int(($0.totalGameSeconds / GameClock.secondsPerHour).rounded(.down))
        }
    }

    /// After a boss died, the boss check runs on its editor location when that is not
    /// cleared. Another actor's death runs no check
    /// (docs/skyrim/quests/cleared-locations.md#checking-a-location).
    public func checkLocation(afterDeathOf victim: ReferenceKey) {
        guard
            let (location, store) = locationOfBoss(victim),
            !isCleared(location)
        else { return }
        checkLocation(location, store: store, dead: victim)
    }

    /// After a boss came back to life, by a resurrect or a reset, the boss check runs on its
    /// editor location when that is cleared, so the boss can turn it back.
    public func checkLocation(afterRevivalOf actor: ReferenceKey) {
        guard
            let (location, store) = locationOfBoss(actor),
            isCleared(location)
        else { return }
        checkLocation(location, store: store, dead: nil)
    }

    /// The answer a quest's location fill gets: the boss check with the game hour as its
    /// stamp, run once for each location and game hour.
    public func isClearedThisHour(_ location: ResolvedFormID) -> Bool {
        if
            let hour = wholeGameHour, bridge.runState.clearCheckHours[location] != hour,
            let store = bridge.natives.session.conditionData?().locations
        {
            bridge.runState.clearCheckHours[location] = hour
            checkLocation(location, store: store, dead: nil, stamp: hour)
        }
        return isCleared(location)
    }

    /// The editor location of an actor with the Boss type; nil for any other actor.
    private func locationOfBoss(
        _ actor: ReferenceKey
    ) -> (location: ResolvedFormID, store: LocationStore)? {
        guard
            let data = bridge.natives.session.conditionData?(),
            let store = data.locations, !store.locations(withBoss: actor).isEmpty,
            let location = data.editorLocation(of: actor)
        else { return nil }
        return (location, store)
    }

    private func isCleared(_ location: ResolvedFormID) -> Bool {
        bridge.scriptedState(of: ReferenceKey(resolved: location))
            .flag(ScriptedStateName.cleared) == true
    }

    private func checkLocation(
        _ location: ResolvedFormID, store: LocationStore, dead victim: ReferenceKey?,
        stamp: Int? = nil
    ) {
        let isEnabled = bridge.natives.actor.isBossEnabled
        let world = bridge.worldState
        let wasCleared = isCleared(location)
        guard
            let cleared = store.clearedState(of: location, boss: { boss in
                guard isEnabled?(boss) ?? true else { return .disabled }
                let dead = boss == victim
                    || world.component(ActorDeathState.self, for: boss)?.isDead == true
                guard dead else { return .alive }
                let hour = bridge.scriptedState(of: boss).value(ScriptedStateName.deathHour)
                return .afterDeath(at: hour.map(Int.init), stamp: stamp, isCleared: wasCleared)
            })
        else { return }
        setLocationCleared(
            ReferenceKey(resolved: location), cleared, isClearable: store.isClearable(location)
        )
    }

    /// The flags of a check's answer. Turning cleared sets ever cleared, and for a
    /// clearable location counts the statistic and plays the cleared music, with no HUD
    /// text (docs/skyrim/quests/cleared-locations.md#turning-cleared).
    func setLocationCleared(_ location: ReferenceKey, _ cleared: Bool, isClearable: Bool) {
        let wasCleared = bridge.scriptedState(of: location).flag(ScriptedStateName.cleared)
            == true
        guard wasCleared != cleared else { return }
        bridge.updateScriptedState(of: location) {
            $0.setFlag(ScriptedStateName.cleared, cleared)
            if cleared {
                $0.setFlag(ScriptedStateName.everCleared, true)
            }
        }
        guard cleared, isClearable else { return }
        bridge.worldState.incrementMiscStat("Dungeons Cleared")
        bridge.ports.presenter?.postWorldNotice(.locationCleared)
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
