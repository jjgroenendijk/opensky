// The actor-value write natives: `SetActorValue`, `ModActorValue` and
// `ForceActorValue`. Registration checks the arguments;
// `ActorValueRuntimeGeneral` decides what a slot means.
//
// Documented in docs/skyrim/progression/actor-value-store.md and
// docs/opensky/scripting/papyrus-actor-natives.md.

import Foundation
import OpenSkyScriptingInterface

extension PapyrusNativeFunctions.ActorValuesNatives {
    /// `SetActorValue`, `ModActorValue` and `ForceActorValue`, each `(string, float)`.
    /// `SetAV`, `ModAV` and `ForceAV` are Papyrus wrappers, so they need no entry.
    /// A negative amount passes through, unlike `DamageActorValue`: the wiki's
    /// `ModActorValue` example lowers health by -10
    /// (<https://ck.uesp.net/wiki/ModActorValue_-_Actor>).
    public static func installActorValueWriteNatives(into registry: inout PapyrusNativeRegistry) {
        for write in PapyrusActorValueWrite.allCases {
            registry.register(PapyrusNativeFunction(
                scriptName: "Actor",
                functionName: write.rawValue
            ) { call, context in
                guard let actor = actorTarget(call, context)
                else {
                    return needsActor(call)
                }
                guard let index = PapyrusNativeFunctions.ActorNatives.actorValueIndex(call, at: 0)
                else {
                    if write == .setBase, string(call, at: 0)?.isEmpty == true {
                        return failure(call, "Cannot SetActorValue with None ActorValue")
                    }
                    return PapyrusNativeFunctions.ActorNatives.unknownActorValue(call, at: 0)
                }
                guard let value = float(call, at: 1), value.isFinite else {
                    return failure(call, "\(write.rawValue) needs a finite value")
                }
                let refusal = write == .setBase
                    ? PapyrusNativeFunctions.ActorNatives.behaviorLevelRefusal(
                        call, index: index, value: value
                    )
                    : PapyrusNativeFunctions.ActorNatives.behaviorValueRefusal(call, index: index)
                if let refusal {
                    return refusal
                }
                guard
                    actor.world.roles.actors.writeActorValue(
                        write,
                        at: index,
                        to: value,
                        on: actor.key
                    ) != nil
                else {
                    return needsActor(call)
                }
                return .returned(.none)
            })
        }
    }
}

extension PapyrusNativeFunctions.ActorNatives {
    /// How many named levels each behaviour value has, by actor value index: Aggression,
    /// Confidence, Morality, Mood, and Assistance.
    nonisolated private static let behaviorLevelCounts: [Int32: Int] = [
        0: 4, 1: 5, 3: 4, 4: 9, 5: 3
    ]

    /// `ShoutRecoveryMult` and `MovementNoiseMult`: a restore lowers them.
    nonisolated static let valuesRestoredDownwards: Set<Int32> = [86, 92]

    /// The failure of a force, mod, damage, or restore call on a behaviour value, or nil.
    static func behaviorValueRefusal(
        _ call: PapyrusNativeCall, index: Int32
    ) -> PapyrusNativeResult? {
        guard behaviorLevelCounts[index] != nil else { return nil }
        let name = string(call, at: 0) ?? ""
        return failure(call, "Actor value \"\(name)\" cannot be modified in scripts.")
    }

    /// The failure of a set call that gives a behaviour value something other than one of
    /// its levels, or nil.
    static func behaviorLevelRefusal(
        _ call: PapyrusNativeCall, index: Int32, value: Float
    ) -> PapyrusNativeResult? {
        guard
            let count = behaviorLevelCounts[index],
            Int(exactly: value).map({ (0 ..< count).contains($0) }) != true else { return nil }
        let name = string(call, at: 0) ?? ""
        return failure(call, "\(value) is an illegal value for \"\(name)\"")
    }
}
