// The `Actor` natives: actor values and combat for scripts. `self` becomes a
// `ReferenceKey`; a headless runtime or an unknown actor fails with a reason,
// and the interpreter uses the declared default. `SetActorValue`,
// `ModActorValue`, and `ForceActorValue` live in `PapyrusNativeActorValues.swift`.
// `GetAV` and similar are Papyrus wrappers and need no registration.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyScriptingInterface

extension PapyrusNativeFunctions.ActorNatives {
    public static func installActor(into registry: inout PapyrusNativeRegistry) {
        installActorValueReads(into: &registry)
        installActorValueWrites(into: &registry)
        PapyrusNativeFunctions.ActorValuesNatives.installActorValueWriteNatives(into: &registry)
        installActorStatus(into: &registry)
        installActorCombat(into: &registry)
    }

    /// `StartCombat(Actor akTarget)` and `StopCombat()`
    /// (docs/skyrim/scripting/papyrus-actor-natives.md#startcombat). Only some refusals
    /// reach the script log.
    private static func installActorCombat(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "StartCombat"
        ) { call, context in
            guard let actor = actorTarget(call, context) else {
                return needsActor(call)
            }
            guard
                let handle = objectArgument(call, at: 0),
                let target = actor.world.referenceKey(for: handle)
            else {
                return objectError(call, "Cannot start combat with a None actor")
            }
            let actors = actor.world.roles.actors
            if let refusal = actors.startCombatRefusal(of: actor.key, against: target) {
                return objectError(call, refusal)
            }
            actors.startActorCombat(actor.key, target: target)
            return .returned(.none)
        })
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "StopCombat"
        ) { call, context in
            guard let actor = actorTarget(call, context) else {
                return needsActor(call)
            }
            actor.world.roles.actors.stopActorCombat(actor.key)
            return .returned(.none)
        })
    }

    /// `float GetActorValue(string)`, `float GetBaseActorValue(string)`, and
    /// `float GetActorValuePercentage(string)`, and `float GetActorValueMax(string)`
    /// (<https://www.creationkit.com/index.php?title=GetActorValue_-_Actor>). The
    /// base is the re-derived maximum; the percentage divides by the maximum.
    private static func installActorValueReads(into registry: inout PapyrusNativeRegistry) {
        let reads: [(String, @Sendable (PapyrusActorState, Int32) -> Float?)] = [
            ("GetActorValue", { state, index in state.value(at: index) }),
            ("GetBaseActorValue", { state, index in state.baseValue(at: index) }),
            ("GetActorValuePercentage", { state, index in state.fraction(at: index) }),
            // The value with every modifier and no damage.
            ("GetActorValueMax", { state, index in state.entry(at: index)?.undamagedValue })
        ]
        for (functionName, read) in reads {
            registry.register(PapyrusNativeFunction(
                scriptName: "Actor",
                functionName: functionName
            ) { call, context in
                guard let actor = actorTarget(call, context) else {
                    return needsActor(call)
                }
                guard let index = actorValueIndex(call, at: 0) else {
                    return unknownActorValue(call, at: 0)
                }
                guard let state = actor.world.roles.actors.actorState(for: actor.key) else {
                    return needsActor(call)
                }
                guard let value = read(state, index) else {
                    return unknownActorValue(call, at: 0)
                }
                return .returned(.float(value))
            })
        }
    }

    /// `DamageActorValue(string, float)` and `RestoreActorValue(string, float)`.
    /// Negative amounts act as positive, as the wiki says
    /// (<https://www.creationkit.com/index.php?title=DamageActorValue_-_Actor>). Damage
    /// to zero health becomes a death in the same call.
    private static func installActorValueWrites(into registry: inout PapyrusNativeRegistry) {
        let writes: [(
            String,
            @MainActor @Sendable (any PapyrusWorldBridge, Int32, Float, ReferenceKey) -> Void
        )] = [
            ("DamageActorValue", { world, index, amount, key in
                world.roles.actors.damageActorValue(at: index, by: amount, on: key)
            }),
            ("RestoreActorValue", { world, index, amount, key in
                _ = valuesRestoredDownwards.contains(index)
                    ? world.roles.actors.damageActorValue(at: index, by: amount, on: key)
                    : world.roles.actors.restoreActorValue(at: index, by: amount, on: key)
            })
        ]
        for (functionName, write) in writes {
            registry.register(PapyrusNativeFunction(
                scriptName: "Actor",
                functionName: functionName
            ) { call, context in
                guard let actor = actorTarget(call, context) else {
                    return needsActor(call)
                }
                guard let index = actorValueIndex(call, at: 0) else {
                    return unknownActorValue(call, at: 0)
                }
                if let refusal = behaviorValueRefusal(call, index: index) {
                    return refusal
                }
                guard let amount = float(call, at: 1), amount.isFinite else {
                    return failure(call, "\(functionName) needs a finite amount")
                }
                write(actor.world, index, abs(amount), actor.key)
                return .returned(.none)
            })
        }
    }

    /// `bool IsDead()`, `bool IsInCombat()`, `bool IsWeaponDrawn()`, and
    /// `Kill(Actor akKiller = None)`. `IsDead` reads the death latch.
    /// `IsInCombat` reads the behavior phase, so searching counts.
    /// `IsWeaponDrawn` fails with a reason for an actor nothing tracks a draw for. The
    /// killer may be `None` (<https://www.creationkit.com/index.php?title=Kill_-_Actor>).
    private static func installActorStatus(into registry: inout PapyrusNativeRegistry) {
        let flags: [(String, @Sendable (PapyrusActorState) -> Bool?)] = [
            ("IsDead", { $0.isDead }),
            ("IsInCombat", { $0.isInCombat }),
            ("IsWeaponDrawn", { $0.weaponDrawState?.isWeaponInHand })
        ]
        for (functionName, read) in flags {
            registry.register(PapyrusNativeFunction(
                scriptName: "Actor",
                functionName: functionName
            ) { call, context in
                guard
                    let actor = actorTarget(call, context),
                    let state = actor.world.roles.actors.actorState(for: actor.key)
                else {
                    return needsActor(call)
                }
                guard let value = read(state) else {
                    return failure(
                        call,
                        "\(functionName) needs an actor whose weapon state this "
                            + "session observes"
                    )
                }
                return .returned(.boolean(value))
            })
        }
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor",
            functionName: "Kill"
        ) { call, context in
            guard let actor = actorTarget(call, context) else {
                return needsActor(call)
            }
            let killer = objectArgument(call, at: 0)
                .flatMap { actor.world.referenceKey(for: $0) }
            return kill(call, actor.key, by: killer, in: actor.world.roles.actors)
        })
        // `KillSilent(Actor akKiller = None)` kills "without a kill event", `KillEssential`
        // also kills an essential actor, and `Resurrect()` brings the actor back
        // (Creation Kit wiki, Actor Script).
        withBridgeActor("KillSilent", into: &registry) { call, bridge, key in
            let killer = objectArgument(call, at: 0).flatMap(bridge.referenceKey(for:))
            return kill(call, key, by: killer, manner: .silent, in: bridge.actorValues)
        }
        withBridgeActor("KillEssential", into: &registry) { call, bridge, key in
            let killer = objectArgument(call, at: 0).flatMap(bridge.referenceKey(for:))
            bridge.actorValues.dropEssential(key)
            return kill(call, key, by: killer, in: bridge.actorValues)
        }
        withBridgeActor("Resurrect", into: &registry) { call, bridge, key in
            guard bridge.resurrectActor(key) else {
                return failure(call, "Resurrect needs an actor with actor values")
            }
            return .returned(.none)
        }
    }

    // MARK: - Shared

    private static func kill(
        _ call: PapyrusNativeCall, _ key: ReferenceKey, by killer: ReferenceKey?,
        manner: DeathManner = [], in actors: any PapyrusWorldActorBridge
    ) -> PapyrusNativeResult {
        guard !actors.isInvulnerable(key) else {
            return failure(call, "\(key) is invulnerable and cannot be killed.")
        }
        actors.killActor(key, killer: killer, manner: manner)
        return .returned(.none)
    }

    private static func withBridgeActor(
        _ name: String, into registry: inout PapyrusNativeRegistry,
        body: @escaping @MainActor (
            PapyrusNativeCall, PapyrusWorldStateBridge, ReferenceKey
        ) -> PapyrusNativeResult
    ) {
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor", functionName: name
        ) { call, context in
            guard
                let bridge = context.world as? PapyrusWorldStateBridge,
                let key = call.receiver.flatMap(bridge.referenceKey(for:))
            else { return needsActor(call) }
            return body(call, bridge, key)
        })
    }

    /// The vanilla actor-value index the string argument at `index` names, or nil
    /// when it is missing, not a string, or not the game's script name for a value.
    public static func actorValueIndex(_ call: PapyrusNativeCall, at index: Int) -> Int32? {
        guard let name = string(call, at: index) else { return nil }
        return ActorValueIdentity.index(scriptName: name)
    }

    /// The failure for a name that is not the game's script name for a value.
    public static func unknownActorValue(
        _ call: PapyrusNativeCall,
        at index: Int
    ) -> PapyrusNativeResult {
        let name = string(call, at: index) ?? "<missing>"
        return failure(call, "Actor value \"\(name)\" does not exist.")
    }
}
