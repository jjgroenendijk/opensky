// `Actor.StartSneaking()` (<https://ck.uesp.net/wiki/StartSneaking_-_Actor>): the actor
// enters sneak, or leaves it when it already sneaks. An NPC takes the stance of its package
// back about one frame later (docs/skyrim/scripting/papyrus-actor-natives.md#startsneaking).

import Foundation
import OpenSkyFormatsESM
import OpenSkyScriptingInterface

extension PapyrusNativeFunctions.SneakNatives {
    static func installSneak(into registry: inout PapyrusNativeRegistry) {
        scriptState("Actor", "StartSneaking", into: &registry) { call, bridge, key in
            guard key == .player else {
                if bridge.scriptedState(of: key).flag(ScriptedStateName.unconscious) != true {
                    bridge.gameNatives.toggleActorSneak?(key)
                }
                return .returned(.none)
            }
            guard let toggleSneaking = bridge.natives.player.togglePlayerSneaking else {
                return failure(call, "StartSneaking needs the player controller")
            }
            toggleSneaking()
            return .returned(.none)
        }
    }
}
