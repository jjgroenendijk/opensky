// What scripts and orders left on an actor or a faction that the faction rules read.

import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension FactionCoordinator {
    /// Whether a warning of `key` may start now. An order from the player or the package it
    /// runs switches the aggro radius off (docs/skyrim/ai/aggro-radius.md).
    public func aggroRadiusIsOn(of key: ReferenceKey) -> Bool {
        scripted(key)?.flag(ScriptedStateName.doingFavor) != true
            && !world.packageStopsWarnings(of: key)
    }

    /// The aggro radius part of `IsHostileToActor`, which tests no distance to the target.
    func warnsStrangers(_ key: ReferenceKey) -> Bool {
        guard
            let data = profile(of: key)?.aiData, data.usesAggroRadiusBehavior,
            (data.warnOrAttackDistance ?? 0) != 0 || (data.attackDistance ?? 0) != 0
        else { return false }
        return aggroRadiusIsOn(of: key)
    }

    func hasDealWithPlayer(_ key: ReferenceKey) -> Bool {
        scripted(key)?.deal(on: world.gameClock) != nil
    }

    func expelledPlayer(_ faction: ReferenceKey) -> Bool {
        scripted(faction)?.flag(ScriptedStateName.playerExpelled) == true
    }

    private func scripted(_ key: ReferenceKey) -> ScriptedReferenceState? {
        store.component(ScriptedReferenceState.self, for: key)
    }
}
