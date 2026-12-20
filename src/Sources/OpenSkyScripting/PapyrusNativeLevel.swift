// The character-level natives: `Actor.GetLevel`, the vanilla `Game.AddPerkPoints`
// that the Dragonborn altar calls, and the SKSE perk-point functions. A session with
// no progression is a failure with a reason.
//
// Documented in docs/skyrim/scripting/papyrus-vm.md and
// docs/skyrim/progression/character-leveling.md.

import Foundation
import OpenSkyScriptingInterface

extension PapyrusNativeFunctions.LevelNatives {
    public static func installLevel(into registry: inout PapyrusNativeRegistry) {
        // "Gets the actor's current level." — "int Function GetLevel() native"
        // (<https://www.creationkit.com/index.php?title=GetLevel_-_Actor>)
        // An NPC answers its derived level, the player answers its character
        // level, and both come from the one baseline every other actor-value
        // read already goes through.
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "GetLevel"
        ) { call, context in
            guard
                let actor = actorTarget(call, context),
                let state = actor.world.roles.actors.actorState(for: actor.key)
            else {
                return needsActor(call)
            }
            return .returned(.integer(Int32(clamping: state.level)))
        })

        // "Returns the number of perk points available to the player. (This
        // function requires SKSE)" — "Int Function GetPerkPoints() native"
        // (<https://ck.uesp.net/wiki/GetPerkPoints_-_Game>)
        registry.register(PapyrusNativeFunction(
            scriptName: "Game",
            functionName: "GetPerkPoints"
        ) { call, context in
            guard
                let world = context.world,
                let points = world.roles.actors.playerPerkPoints()
            else {
                return needsProgress(call)
            }
            return .returned(.integer(Int32(clamping: points)))
        })

        // "Modifies the number of perk points available to the player by the
        // specified amount. (This function requires SKSE)" — "Function
        // ModPerkPoints(Int PerkPoints) native", and "Final values can not
        // exceed 255" (<https://ck.uesp.net/wiki/ModPerkPoints_-_Game>), which
        // is the clamp `PlayerProgressState` applies.
        registry.register(PapyrusNativeFunction(
            scriptName: "Game",
            functionName: "ModPerkPoints"
        ) { call, context in
            guard let delta = integer(call, at: 0) else {
                return failure(call, "ModPerkPoints needs a perk-point count")
            }
            guard
                let world = context.world,
                world.roles.actors.modifyPlayerPerkPoints(by: Int(delta)) != nil
            else {
                return needsProgress(call)
            }
            return .returned(.none)
        })
        installAddPerkPoints(into: &registry)
        installSetPerkPoints(into: &registry)
    }

    /// `Game.AddPerkPoints(aiPerkPoints)`, declared native in the install's `Game.pex`.
    /// `DLC2MiraakAltarScript` refunds a cleared tree with it. "Negative values are
    /// ignored" (<https://ck.uesp.net/wiki/AddPerkPoints_-_Game>).
    static func installAddPerkPoints(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "Game",
            functionName: "AddPerkPoints"
        ) { call, context in
            guard let delta = integer(call, at: 0) else {
                return failure(call, "AddPerkPoints needs a perk-point count")
            }
            guard
                let world = context.world,
                world.roles.actors.modifyPlayerPerkPoints(by: Int(max(0, delta))) != nil
            else {
                return needsProgress(call)
            }
            return .returned(.none)
        })
    }

    /// SKSE `Game.SetPerkPoints(PerkPoints)`: "Negative values give the Player 255 Perk
    /// Points" (<https://ck.uesp.net/wiki/SetPerkPoints_-_Game>).
    static func installSetPerkPoints(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "Game",
            functionName: "SetPerkPoints"
        ) { call, context in
            guard let wanted = integer(call, at: 0) else {
                return failure(call, "SetPerkPoints needs a perk-point count")
            }
            let target = wanted < 0 ? Self.perkPointCap : Int(wanted)
            guard
                let world = context.world,
                let current = world.roles.actors.playerPerkPoints(),
                world.roles.actors.modifyPlayerPerkPoints(by: target - current) != nil
            else {
                return needsProgress(call)
            }
            return .returned(.none)
        })
    }

    /// The pool's ceiling, which `PlayerProgressState` also clamps to.
    static let perkPointCap = 255

    /// The one failure the perk-point natives return when the session runs
    /// no character leveling: nothing was read or written, and saying so is
    /// better than a script that believes it granted a perk point.
    private static func needsProgress(_ call: PapyrusNativeCall) -> PapyrusNativeResult {
        failure(call, "\(call.functionName) needs a session with character leveling")
    }
}
