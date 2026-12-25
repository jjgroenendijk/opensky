// Core `ObjectReference` natives, the family that visibly changes the world.
// Each write goes through `PapyrusWorldBridge` into `WorldStateStore`, so the
// journal, the cell rebuild, and the save see it. A write works on a reference
// that is not resident. A read that needs the plugin baseline requires it.
//
// Documented in docs/skyrim/scripting/papyrus-activation.md, with the gaps against the game.

import Foundation
import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension PapyrusNativeFunctions.ObjectReferenceNatives {
    public static func installObjectReference(into registry: inout PapyrusNativeRegistry) {
        installEnableState(into: &registry)
        installDeletion(into: &registry)
        PapyrusNativeFunctions.ObjectReferenceMotionNatives.installPositionReads(into: &registry)
        PapyrusNativeFunctions.ObjectReferenceMotionNatives.installSetPosition(into: &registry)
        PapyrusNativeFunctions.ObjectReferenceLinksNatives.installActivate(into: &registry)
        PapyrusNativeFunctions.ObjectReferenceLinksNatives.installLinkedReference(into: &registry)
    }

    /// `Delete()` and `bool IsDeleted()`. The player cannot be deleted. Writes a
    /// `ReferenceDeletionState` delta at
    /// once, which the save keeps. It differs from the record header's deleted flag.
    /// One made in play is erased later, when nothing holds it.
    private static func installDeletion(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "ObjectReference",
            functionName: "Delete"
        ) { call, context in
            guard let target = worldTarget(call, context) else {
                return needsWorld(call)
            }
            guard target.key != target.world.playerKey else {
                return failure(call, "Cannot delete the player")
            }
            let bridge = target.world as? PapyrusWorldStateBridge
            if bridge?.natives.objectFade.fadesIn?(target.key) != nil {
                bridge?.cancelFade(of: target.key)
            }
            target.world.write(ReferenceDeletionState.deleted.erased, for: target.key)
            return .returned(.none)
        })
        registry.register(PapyrusNativeFunction(
            scriptName: "ObjectReference",
            functionName: "IsDeleted"
        ) { call, context in
            guard let target = worldTarget(call, context) else {
                return needsWorld(call)
            }
            guard let state = target.world.referenceState(for: target.key) else {
                return needsResidentReference(call)
            }
            return .returned(.boolean(state.deletion.isDeleted))
        })
    }
}
