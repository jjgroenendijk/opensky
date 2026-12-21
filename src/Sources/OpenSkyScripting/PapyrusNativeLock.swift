// Lock natives of the `ObjectReference` family. They read and write the same
// `ReferenceLockState` the use-key gate checks. See docs/skyrim/world/locks.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension PapyrusNativeFunctions.LockNatives {
    /// The level a `Lock()` gives a reference that has no XLOC. OpenSky's choice:
    /// no source says what the game uses, so the easiest band.
    static let defaultLockLevel: UInt8 = 1

    public static func installLock(into registry: inout PapyrusNativeRegistry) {
        installLockWrites(into: &registry)
        installLockReads(into: &registry)
    }

    /// `Lock(bool abLock = true, bool abAsOwner = false)` and `SetLockLevel(int)`.
    /// A lock as the owner is kept for the cell lock lists.
    private static func installLockWrites(into registry: inout PapyrusNativeRegistry) {
        register("Lock", into: &registry) { call, target in
            let locked = boolean(call, at: 0, default: true)
            let present = target.world.lockState(for: target.key)
            if present != nil || locked {
                var state = present ?? ReferenceLockState(
                    isLocked: false, level: defaultLockLevel, key: nil
                )
                state.isLocked = locked
                if locked {
                    close(target.key, in: target.world)
                }
                target.world.write(state.erased, for: target.key)
            }
            if boolean(call, at: 1, default: false) {
                (target.world as? PapyrusWorldStateBridge)?.gameNatives.ownerLocks.append(
                    PapyrusOwnerLock(reference: target.key, isLocked: locked)
                )
            }
            return .returned(.none)
        }
        register("SetLockLevel", into: &registry) { call, target in
            guard let level = integer(call, at: 0) else {
                return failure(call, "SetLockLevel needs an int level")
            }
            var state = target.world.lockState(for: target.key)
                ?? ReferenceLockState(isLocked: false, level: defaultLockLevel, key: nil)
            state.level = UInt8(clamping: level)
            target.world.write(state.erased, for: target.key)
            return .returned(.none)
        }
    }

    /// `bool IsLocked()`, `int GetLockLevel()`, and `Key GetKey()`. A reference with no
    /// lock is unlocked, at level 0, with no key.
    private static func installLockReads(into registry: inout PapyrusNativeRegistry) {
        register("IsLocked", into: &registry) { _, target in
            .returned(.boolean(target.world.lockState(for: target.key)?.isLocked ?? false))
        }
        register("GetLockLevel", into: &registry) { _, target in
            .returned(.integer(Int32(shownLevel(of: target.key, in: target.world))))
        }
        register("GetKey", into: &registry) { _, target in
            guard
                let key = target.world.lockState(for: target.key)?.key,
                let keyKey = target.world.referenceKey(forFormID: key),
                let handle = target.world.objectHandle(for: keyKey)
            else { return .returned(.none) }
            return .returned(.object(handle))
        }
    }

    /// The level the player sees, so a leveled lock answers its scaled one.
    private static func shownLevel(
        of key: ReferenceKey,
        in world: any PapyrusWorldBridge
    ) -> UInt8 {
        guard let state = world.lockState(for: key) else { return 0 }
        guard let bridge = world as? PapyrusWorldStateBridge else { return state.level }
        return LeveledLockRule.shownLevel(
            of: state, baseline: bridge.placedReference(for: key)?.lock
        ) { bridge.natives.session.lockEncounterLevel?(key) ?? 1 }
    }

    /// A lock shuts an open door first.
    private static func close(_ key: ReferenceKey, in world: any PapyrusWorldBridge) {
        guard var activation = world.referenceState(for: key)?.activation, activation.isOpen
        else { return }
        activation.isOpen = false
        world.write(activation.erased, for: key)
    }

    private static func register(
        _ functionName: String,
        into registry: inout PapyrusNativeRegistry,
        body: @escaping @MainActor (
            PapyrusNativeCall, (world: any PapyrusWorldBridge, key: ReferenceKey)
        ) -> PapyrusNativeResult
    ) {
        registry.register(PapyrusNativeFunction(
            scriptName: "ObjectReference",
            functionName: functionName
        ) { call, context in
            guard let target = worldTarget(call, context) else {
                return needsWorld(call)
            }
            return body(call, target)
        })
    }
}
