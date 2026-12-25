// The faction and relationship Papyrus natives. A call that cannot be answered
// fails with a reason, and the interpreter returns the declared default.
// `AddToFaction` is not native in `Actor.pex`; it is registered as that same body.
// The natives left out, and why, are in docs/opensky/scripting/papyrus-actor-natives.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyScriptingInterface

extension PapyrusNativeFunctions.FactionNatives {
    public static func installFaction(into registry: inout PapyrusNativeRegistry) {
        installFactionMemberships(into: &registry)
        installFactionRanks(into: &registry)
        installFactionBulkChanges(into: &registry)
        installRelationshipRanks(into: &registry)
        installSocialReads(into: &registry)
    }

    /// Joining and leaving.
    private static func installFactionMemberships(into registry: inout PapyrusNativeRegistry) {
        // "Adds the Actor to a specified faction at rank 0." —
        // `Function AddToFaction(Faction akFaction)`
        // (<https://ck.uesp.net/wiki/AddToFaction_-_Actor>)
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "AddToFaction"
        ) { call, context in
            memberFactionTarget(call, context) { actor, faction in
                guard actor.world.roles.factions.addToFaction(actor.key, faction: faction) != nil
                else {
                    return needsFactionRuntime(call)
                }
                return .returned(.none)
            }
        })

        // "Removes this actor from the specified faction." —
        // `Function RemoveFromFaction(Faction akFaction) native`
        // (<https://ck.uesp.net/wiki/RemoveFromFaction_-_Actor>)
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "RemoveFromFaction"
        ) { call, context in
            memberFactionTarget(call, context) { actor, faction in
                guard
                    let bridge = actor.world as? PapyrusWorldStateBridge,
                    bridge.factions.dismiss(actor.key, from: faction) != nil
                else {
                    return needsFactionRuntime(call)
                }
                return .returned(.none)
            }
        })
    }

    /// Reading and writing a rank.
    private static func installFactionRanks(into registry: inout PapyrusNativeRegistry) {
        // "Returns whether this actor is a member of the specified faction or
        // not." — `bool Function IsInFaction(Faction akFaction) native`
        // (<https://ck.uesp.net/wiki/IsInFaction_-_Actor>)
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "IsInFaction"
        ) { call, context in
            memberFactionTarget(call, context) { actor, faction in
                guard
                    let member = actor.world.roles.factions
                        .isInFaction(actor.key, faction: faction)
                else {
                    return needsFactionRuntime(call)
                }
                return .returned(.boolean(member))
            }
        })

        // "-2 if the Actor is not in the faction. -1 if the Actor is in the faction,
        // with a rank set to -1." (<https://ck.uesp.net/wiki/GetFactionRank_-_Actor>)
        // The -2 is applied here, so the condition function of the same name can
        // still answer the -1 its own page documents. The player also gets it from a
        // faction that expelled the player.
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "GetFactionRank"
        ) { call, context in
            memberFactionTarget(call, context) { actor, faction in
                guard let rank = actor.world.roles.factions.factionRank(of: actor.key, in: faction)
                else {
                    return needsFactionRuntime(call)
                }
                if actor.key == .player, isPlayerExpelled(from: faction, context) {
                    return .returned(.integer(-2))
                }
                return .returned(.integer(rank.map(Int32.init) ?? -2))
            }
        })

        // "Sets this actor's rank in the specified faction. Adds the actor to the
        // faction if necessary." —
        // `Function SetFactionRank(Faction akFaction, int aiRank) native`
        // (<https://ck.uesp.net/wiki/SetFactionRank_-_Actor>). The page gives the
        // "valid range is -128 to 127", which is the `SNAM` rank byte, so a value
        // outside it is a refusal rather than a wrap.
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "SetFactionRank"
        ) { call, context in
            memberFactionTarget(call, context) { actor, faction in
                guard
                    let raw = integer(call, at: 1),
                    let rank = Int8(exactly: raw)
                else {
                    return failure(call, "SetFactionRank needs a rank in -128...127")
                }
                guard
                    actor.world.roles.factions
                        .setFactionRank(rank, of: actor.key, in: faction) != nil
                else {
                    return needsFactionRuntime(call)
                }
                return .returned(.none)
            }
        })
    }

    /// `ModFactionRank(Faction akFaction, int aiMod)` and `RemoveFromAllFactions()`
    /// (<https://ck.uesp.net/wiki/RemoveFromAllFactions_-_Actor>).
    private static func installFactionBulkChanges(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "ModFactionRank"
        ) { call, context in
            memberFactionTarget(call, context) { actor, faction in
                guard let delta = integer(call, at: 1) else {
                    return failure(call, "ModFactionRank needs an integer change")
                }
                guard
                    actor.world.roles.factions
                        .modFactionRank(delta, of: actor.key, in: faction) != nil
                else {
                    return needsFactionRuntime(call)
                }
                return .returned(.none)
            }
        })
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "RemoveFromAllFactions"
        ) { call, context in
            guard
                let bridge = context.world as? PapyrusWorldStateBridge,
                let receiver = call.receiver,
                let actor = bridge.referenceKey(for: receiver)
            else { return needsActor(call) }
            guard bridge.factions.removeFromAllFactions(actor) != nil else {
                return needsFactionRuntime(call)
            }
            return .returned(.none)
        })
    }

    /// The two `Actor` relationship accessors.
    private static func installRelationshipRanks(into registry: inout PapyrusNativeRegistry) {
        // "Gets the relationship rank between this actor and another ... 4: Lover
        // ... -4: Archnemesis" (<https://ck.uesp.net/wiki/GetRelationshipRank_-_Actor>)
        // Rank 0 means that nothing is stored, so a pair without a rank answers 0.
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "GetRelationshipRank"
        ) { call, context in
            actorPair(call, context) { actor, other in
                guard
                    let stored = actor.world.roles.factions.relationshipRank(
                        of: actor.key,
                        toward: other
                    )
                else {
                    return failure(
                        call,
                        "GetRelationshipRank needs a session with a relationship runtime"
                    )
                }
                return .returned(.integer(stored.map(Int32.init) ?? 0))
            }
        })

        // "Sets the relationship rank between this actor and another." —
        // `Function SetRelationshipRank(Actor akOther, int aiRank) native`
        // (<https://ck.uesp.net/wiki/SetRelationshipRank_-_Actor>). A value outside
        // -4...4 becomes 0.
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "SetRelationshipRank"
        ) { call, context in
            actorPair(call, context) { actor, other in
                guard let raw = integer(call, at: 1) else {
                    return failure(call, "SetRelationshipRank needs a rank")
                }
                let rank = (-4 ... 4).contains(raw) ? Int8(raw) : 0
                guard
                    actor.world.roles.factions.setRelationshipRank(
                        rank, of: actor.key, toward: other
                    ) != nil
                else {
                    return failure(
                        call,
                        "SetRelationshipRank needs a session with a relationship runtime"
                    )
                }
                return .returned(.none)
            }
        })
    }

    /// The two pair reads: what two actors' factions make of each other, and what
    /// two factions make of each other.
    private static func installSocialReads(into registry: inout PapyrusNativeRegistry) {
        // "Get the faction-based reaction between this actor and another ... 0:
        // Neutral, 1: Enemy, 2: Ally, 3: Friend" —
        // `int Function GetFactionReaction(Actor akOther) native`
        // (<https://ck.uesp.net/wiki/GetFactionReaction_-_Actor>)
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "GetFactionReaction"
        ) { call, context in
            actorPair(call, context) { actor, other in
                guard
                    let reaction = actor.world.roles.factions.factionReaction(
                        of: actor.key,
                        toward: other
                    )
                else {
                    return needsFactionRuntime(call)
                }
                return .returned(.integer(Int32(reaction)))
            }
        })

        // `bool Function IsHostileToActor(Actor akActor) native`, read from the
        // install's compiled `Actor.pex` by `PapyrusNativeSignatureRealDataTests`,
        // because no wiki page exists. It asks the same hostility precedence list
        // the combat loop uses.
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "IsHostileToActor"
        ) { call, context in
            actorPair(call, context) { actor, other in
                guard let hostile = actor.world.roles.factions.isHostile(actor.key, toward: other)
                else {
                    return needsFactionRuntime(call)
                }
                return .returned(.boolean(hostile))
            }
        })

        // "Int GetReaction(Faction akOther): Gets this faction's reaction towards
        // the other faction." (<https://ck.uesp.net/wiki/Faction_Script>)
        // The receiver resolves as in `PapyrusNativeCrime.factionTarget`.
        registry.register(PapyrusNativeFunction(
            scriptName: "Faction",
            functionName: "GetReaction"
        ) { call, context in
            guard let target = worldTarget(call, context) else {
                return noObject(call, "GetReaction needs a world runtime and a faction receiver")
            }
            guard
                let handle = objectArgument(call, at: 0),
                let other = target.world.referenceKey(for: handle)
            else {
                return failure(call, "GetReaction needs a faction argument")
            }
            guard
                let reaction = target.world.roles.factions.factionRelation(
                    of: target.key,
                    toward: other
                )
            else {
                return needsFactionRuntime(call)
            }
            return .returned(.integer(Int32(reaction)))
        })
    }

    // MARK: - Shared

    /// An `Actor` faction native: resolve the receiver and the FACT argument,
    /// then run `body`.
    private static func memberFactionTarget(
        _ call: PapyrusNativeCall,
        _ context: PapyrusNativeContext,
        body: ((world: any PapyrusWorldBridge, key: ReferenceKey), ReferenceKey)
            -> PapyrusNativeResult
    ) -> PapyrusNativeResult {
        guard let actor = actorTarget(call, context) else {
            return needsActor(call)
        }
        guard
            let handle = objectArgument(call, at: 0),
            let faction = actor.world.referenceKey(for: handle)
        else {
            return failure(
                call,
                noneTexts[call.functionName] ?? "\(call.functionName) needs a faction argument"
            )
        }
        return body(actor, faction)
    }

    /// The script log of the game for a `None` argument
    /// (docs/skyrim/scripting/papyrus-faction-natives.md).
    private static let noneTexts = [
        "ModFactionRank": "Cannot modify the faction rank with a None faction",
        "SetFactionRank": "Cannot set the faction rank with a None faction",
        "GetFactionRank": "Cannot get the faction rank with a None faction",
        "SetRelationshipRank": "Cannot set relationship rank with a None actor",
        "GetRelationshipRank": "Cannot determine relationship rank with a None actor"
    ]

    private static func isPlayerExpelled(
        from faction: ReferenceKey, _ context: PapyrusNativeContext
    ) -> Bool {
        let state = (context.world as? PapyrusWorldStateBridge)?.scriptedState(of: faction)
        return state?.flag(ScriptedStateName.playerExpelled) == true
    }

    /// An `Actor` native about a second actor: resolve the receiver and the
    /// `Actor` argument, then run `body`.
    private static func actorPair(
        _ call: PapyrusNativeCall,
        _ context: PapyrusNativeContext,
        body: ((world: any PapyrusWorldBridge, key: ReferenceKey), ReferenceKey)
            -> PapyrusNativeResult
    ) -> PapyrusNativeResult {
        guard let actor = actorTarget(call, context) else {
            return needsActor(call)
        }
        guard
            let handle = objectArgument(call, at: 0),
            let other = actor.world.referenceKey(for: handle)
        else {
            return failure(
                call, noneTexts[call.functionName] ?? "\(call.functionName) needs an actor argument"
            )
        }
        return body(actor, other)
    }

    /// The single failure every faction native returns for a session that runs
    /// no faction runtime.
    private static func needsFactionRuntime(_ call: PapyrusNativeCall) -> PapyrusNativeResult {
        failure(call, "\(call.functionName) needs a session with a faction runtime")
    }
}
