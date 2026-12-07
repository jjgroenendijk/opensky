// `Actor` natives over the combat loop and the script state: `GetCombatState`,
// `GetCombatTarget`, `StopCombatAlarm`, `EnableAI`, and the reads OpenSky answers from
// what it does not simulate. Signatures are from <https://ck.uesp.net/wiki/Actor_Script>.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension PapyrusNativeFunctions.ActorStateNatives {
    static let aiDisabledName = ScriptedStateName.aiDisabled

    public static func installActorState(into registry: inout PapyrusNativeRegistry) {
        // `int GetCombatState()`: 0 not in combat, 1 in combat, 2 searching, which are
        // the raw values of `ActorCombatActivity`.
        scriptState("Actor", "GetCombatState", into: &registry) { call, bridge, key in
            guard let activity = bridge.combatEvents.combatActivity(of: key) else {
                return failure(call, "GetCombatState needs a combat runtime")
            }
            return .returned(.integer(Int32(activity.rawValue)))
        }
        // OpenSky's combat loop fights the player alone, so a fighting actor targets
        // the player, and the player targets the actor the loop picked.
        scriptState("Actor", "GetCombatTarget", into: &registry) { call, bridge, key in
            guard let activity = bridge.combatEvents.combatActivity(of: key) else {
                return failure(call, "GetCombatTarget needs a combat runtime")
            }
            guard
                activity != .notFighting,
                let target = bridge.natives.actor.combatRuntime?()?.combatTarget(of: key)
            else { return .returned(.none) }
            return .returned(handle(target, in: bridge))
        }
        // `StopCombatAlarm()` ends the actor's fight; OpenSky keeps no alarm apart from it.
        scriptState("Actor", "StopCombatAlarm", into: &registry) { _, bridge, key in
            bridge.stopActorCombat(key)
            return .returned(.none)
        }
        // `EnableAI(bool abEnable = true)` and `bool IsAIEnabled()`.
        scriptState("Actor", "EnableAI", into: &registry) { call, bridge, key in
            let enabled = boolean(call, at: 0, default: true)
            bridge.updateScriptedState(of: key) {
                $0.setFlag(aiDisabledName, enabled ? nil : true)
            }
            // An actor with no AI fights no more; the combat loop then leaves it out.
            if !enabled {
                bridge.stopActorCombat(key)
            }
            return .returned(.none)
        }
        scriptState("Actor", "IsAIEnabled", into: &registry) { _, bridge, key in
            .returned(.boolean(
                bridge.scriptedState(of: key)
                    .flag(aiDisabledName) != true
            ))
        }
        scriptState("Actor", "IsBleedingOut", into: &registry) { _, bridge, key in
            .returned(.boolean(
                bridge.scriptedState(of: key)
                    .flag(ScriptedStateName.bleedingOut) == true
            ))
        }
        // A summon or a raised corpse while its effect runs.
        scriptState("Actor", "IsCommandedActor", into: &registry) { _, bridge, key in
            .returned(.boolean(bridge.natives.magic.isCommandedActor?(key) ?? false))
        }
        // `AddAchievement(int)` writes the game's log line. OpenSky reports to no platform.
        registry.register(PapyrusNativeFunction(
            scriptName: "Game", functionName: "AddAchievement"
        ) { call, context in
            let id = integer(call, at: 0) ?? 0
            context.log.append("*Achievement \(id) awarded - a winnar is you!*")
            return .returned(.none)
        })
    }
}

extension PapyrusWorldStateBridge.CombatEvents {
    /// Nil without a combat runtime. A dead actor is not fighting.
    func combatActivity(of key: ReferenceKey) -> ActorCombatActivity? {
        guard let combat = bridge.natives.actor.combatRuntime?() else { return nil }
        guard bridge.worldState.component(ActorDeathState.self, for: key)?.isDead != true else {
            return .notFighting
        }
        return combat.activity(of: key)
    }
}
