// Reads of loaded world state: whether a cell is an interior (Creation Kit wiki
// "IsInterior - Cell"), who an actor talks to ("GetDialogueTarget - Actor"), and the gold
// an actor asks as a bribe, priced as `GetBribeSuccess` prices it, and a reference's size.

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension PapyrusNativeFunctions.WorldReadsNatives {
    static func installWorldReads(into registry: inout PapyrusNativeRegistry) {
        scriptState("Cell", "IsInterior", into: &registry) { call, bridge, key in
            guard
                let word = bridge.conditionTwins.loadOrderWord(of: key),
                let interior = bridge.natives.session.conditionData?()
                    .isInterior(cell: FormID(word))
            else { return failure(call, "IsInterior needs a loaded cell") }
            return .returned(.boolean(interior))
        }
        scriptState("Cell", "IsAttached", into: &registry) { call, bridge, key in
            guard
                let word = bridge.conditionTwins.loadOrderWord(of: key),
                let data = bridge.natives.session.conditionData?()
            else { return failure(call, "IsAttached needs a session with cells") }
            return .returned(.boolean(data.isAttached(cell: FormID(word))))
        }
        // The zone level of the reference's place, scaled by the difficulty.
        scriptState(
            "ObjectReference", "CalculateEncounterLevel", into: &registry
        ) { call, bridge, key in
            let difficulty = integer(call, at: 0) ?? 4
            guard let level = bridge.natives.session.encounterLevel?(key, difficulty) else {
                return failure(call, "CalculateEncounterLevel needs a session with leveled lists")
            }
            return .returned(.integer(level))
        }
        // The player's conversation comes first; the game returns None on the player.
        scriptState("Actor", "GetDialogueTarget", into: &registry) { call, bridge, key in
            guard
                let world = bridge.world,
                let evaluator = bridge.natives.session.conditionEvaluator?()
            else {
                return needsWorld(call)
            }
            guard key != .player else { return .returned(.none) }
            let target = evaluator.context.dialogue.speakerInDialogue == key
                ? .player : bridge.ports.story?.dialogueTarget(of: key)
            return .returned(target.map { .object(world.objectHandle(for: $0)) } ?? .none)
        }
        // The `OBND` box of the base along X, Y, and Z, times the reference's scale.
        for (name, axis) in [("GetWidth", 0), ("GetLength", 1), ("GetHeight", 2)] {
            scriptState("ObjectReference", name, into: &registry) { call, bridge, key in
                guard
                    case let .plugin(plugin, objectID) = bridge.formLists.resolvedBase(of: key),
                    let bounds = bridge.stores.keywordStore?.bounds(
                        of: ResolvedFormID(plugin: plugin, objectID: objectID)
                    )
                else { return failure(call, "\(name) needs a base form with bounds") }
                let size = Float(bounds.maximum[axis]) - Float(bounds.minimum[axis])
                let scale = bridge.referenceState(for: key)?.transform.scale ?? 1
                return .returned(.float(size * scale))
            }
        }
        installMassAndBribe(into: &registry)
    }

    private static func installMassAndBribe(into registry: inout PapyrusNativeRegistry) {
        // "The object has to be controlled by Havok ... or this function will always return 0."
        scriptState("ObjectReference", "GetMass", into: &registry) { call, bridge, key in
            guard let mass = bridge.natives.session.havokMass else {
                return failure(call, "GetMass needs the physics world")
            }
            return .returned(.float(mass(key) ?? 0))
        }
        scriptState("Actor", "GetBribeAmount", into: &registry) { call, bridge, key in
            let context = bridge.natives.session.conditionEvaluator?().context
            guard
                let context,
                let amount = context[resolution: SpeechCheckResolution.self]
                    .bribeAmount(of: key, actors: context.actors)
            else {
                return failure(call, "GetBribeAmount needs both actors' values and the settings")
            }
            return .returned(.integer(Int32(min(max(amount, 0), 1_000_000_000))))
        }
    }
}
