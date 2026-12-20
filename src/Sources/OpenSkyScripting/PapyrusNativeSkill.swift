// The skill natives: `Game.AdvanceSkill`, `IncrementSkill`, and `IncrementSkillBy`, on
// the player only (<https://ck.uesp.net/wiki/AdvanceSkill_-_Game>).
// `AdvanceSkill` passes skill use, which the AVIF multipliers convert;
// `IncrementSkill` passes one whole point. Both run the same path as a landed hit.
// Documented in docs/skyrim/scripting/papyrus-activation.md and
// docs/skyrim/progression/skill-advancement.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyScriptingInterface

extension PapyrusNativeFunctions.SkillNatives {
    public static func installSkill(into registry: inout PapyrusNativeRegistry) {
        // "Function AdvanceSkill(string asSkillName, float afMagnitude) native
        // global". The page requires a positive magnitude; a zero or negative
        // one is refused here rather than quietly treated as a use, which is
        // what the runtime does with an empty amount anyway.
        registry.register(PapyrusNativeFunction(
            scriptName: "Game",
            functionName: "AdvanceSkill"
        ) { call, context in
            skillCall(call, context) { world, index in
                guard
                    let magnitude = float(call, at: 1),
                    magnitude > 0
                else {
                    return failure(call, "AdvanceSkill needs a positive magnitude")
                }
                guard world.roles.actors.advancePlayerSkill(.advance, at: index, by: magnitude)
                else {
                    return needsProgression(call)
                }
                return .returned(.none)
            }
        })

        // "Function IncrementSkill(string asSkillName) native global".
        registry.register(PapyrusNativeFunction(
            scriptName: "Game",
            functionName: "IncrementSkill"
        ) { call, context in
            skillCall(call, context) { world, index in
                guard world.roles.actors.advancePlayerSkill(.increment, at: index, by: 1) else {
                    return needsProgression(call)
                }
                return .returned(.none)
            }
        })

        // "Function IncrementSkillBy(string asSkillName, int aiCount) native global":
        // `aiCount` whole points, one at a time, so each passes the level-up check. A skill
        // tops out at 100, so more than 100 steps change nothing.
        registry.register(PapyrusNativeFunction(
            scriptName: "Game",
            functionName: "IncrementSkillBy"
        ) { call, context in
            skillCall(call, context) { world, index in
                guard let count = integer(call, at: 1), count >= 0 else {
                    return failure(call, "IncrementSkillBy needs a count of zero or more")
                }
                for _ in 0 ..< min(count, 100) {
                    guard world.roles.actors.advancePlayerSkill(.increment, at: index, by: 1) else {
                        return needsProgression(call)
                    }
                }
                return .returned(.none)
            }
        })
    }

    /// The one failure both natives return when the session runs no
    /// progression: nothing advanced, and saying so is better than a script
    /// that believes it taught the player something.
    private static func needsProgression(_ call: PapyrusNativeCall) -> PapyrusNativeResult {
        failure(call, "\(call.functionName) needs a session with skill advancement")
    }

    /// Resolves the world and the skill name. Names use the record vocabulary
    /// Papyrus speaks, so `"Marksman"` means `Archery`
    /// (`ActorValueIdentity.recordNameAliases`). A name outside the eighteen
    /// skills is refused.
    private static func skillCall(
        _ call: PapyrusNativeCall,
        _ context: PapyrusNativeContext,
        body: (any PapyrusWorldBridge, Int32) -> PapyrusNativeResult
    ) -> PapyrusNativeResult {
        guard let world = context.world else {
            return failure(call, "\(call.functionName) needs a world runtime")
        }
        guard
            let name = string(call, at: 0),
            let index = ActorValueIdentity.index(scriptName: name),
            ActorValueIdentity.isSkill(index: index)
        else {
            return failure(call, "\(call.functionName) needs a skill name")
        }
        return body(world, index)
    }
}
