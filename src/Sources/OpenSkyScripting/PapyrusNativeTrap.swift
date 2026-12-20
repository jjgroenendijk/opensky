// Natives the shipped trap and trigger scripts call, from the census over the
// install. Ones the engine can answer are real; shakes and sounds are
// traced stubs, so a trap script runs on instead of stopping. See docs/skyrim/physics/traps.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension PapyrusNativeFunctions.TrapNatives {
    public static func installTrap(into registry: inout PapyrusNativeRegistry) {
        installTrapReads(into: &registry)
        installTrapHit(into: &registry)
        PapyrusNativeFunctions.TrapWorldNatives.installTrapWorld(into: &registry)
        PapyrusNativeFunctions.TrapMotionNatives.installTrapMotion(into: &registry)
        PapyrusNativeFunctions.CasterCauseNatives.install(into: &registry)
        PapyrusNativeFunctions.DestructionNatives.installDestruction(into: &registry)
    }

    /// `int GetTriggerObjectCount()`, `Form GetBaseObject()`, `float GetAngleX()`,
    /// `GetAngleY()`, `GetAngleZ()`, `ObjectReference GetNthLinkedRef(int)`, `bool IsLockBroken()`,
    /// and `float Utility.GetCurrentRealTime()`.
    private static func installTrapReads(into registry: inout PapyrusNativeRegistry) {
        reference("GetTriggerObjectCount", into: &registry) { _, target in
            .returned(.integer(Int32(clamping: target.world.triggerObjectCount(for: target.key))))
        }
        reference("GetBaseObject", into: &registry) { _, target in
            guard
                let base = target.world.baseObject(of: target.key),
                let key = target.world.referenceKey(forFormID: base),
                let handle = target.world.objectHandle(for: key)
            else { return .returned(.none) }
            return .returned(.object(handle))
        }
        for (functionName, axis) in [("GetAngleX", 0), ("GetAngleY", 1), ("GetAngleZ", 2)] {
            reference(functionName, into: &registry) { call, target in
                guard let state = target.world.referenceState(for: target.key) else {
                    return PapyrusNativeFunctions.ObjectReferenceNatives
                        .needsResidentReference(call)
                }
                return .returned(.float(state.transform.rotation[axis] * 180 / .pi))
            }
        }
        reference("GetNthLinkedRef", into: &registry) { call, target in
            guard let count = integer(call, at: 0) else {
                return failure(call, "GetNthLinkedRef needs an int")
            }
            return .returned(nthLinkedReference(of: target.key, count: count, world: target.world))
        }
        // Matches the game: forcing a lock open is a Fallout feature (CK wiki,
        // "GetIsLockBroken"), so a failed pick costs only the pick and no lock breaks.
        reference("IsLockBroken", into: &registry) { _, _ in .returned(.boolean(false)) }
        registry.register(PapyrusNativeFunction(
            scriptName: "Utility",
            functionName: "GetCurrentRealTime"
        ) { call, context in
            guard
                let bridge = context.world as? PapyrusWorldStateBridge,
                let seconds = bridge.natives.session.realTimeSource?()
            else { return failure(call, "GetCurrentRealTime needs a real-time clock") }
            return .returned(.float(Float(seconds)))
        })
    }

    /// `GetNthLinkedRef(1)` is `GetLinkedRef()`; each step follows the untagged link.
    private static func nthLinkedReference(
        of key: ReferenceKey,
        count: Int32,
        world: any PapyrusWorldBridge
    ) -> PapyrusValue {
        var current = key
        for _ in 0 ..< max(count, 0) {
            guard
                let link = world.placedReference(for: current)?.linkedReference(),
                let next = world.referenceKey(forFormID: link)
            else { return .none }
            current = next
        }
        guard count > 0, let handle = world.objectHandle(for: current) else { return .none }
        return .object(handle)
    }

    /// `ProcessTrapHit(akTrap, afDamage, afPushback, ...)` on the actor hit: the
    /// damage comes off Health, the pushback knocks the actor back, and it staggers.
    private static func installTrapHit(into registry: inout PapyrusNativeRegistry) {
        reference("ProcessTrapHit", into: &registry) { call, target in
            guard let damage = float(call, at: 1), damage.isFinite else {
                return failure(call, "ProcessTrapHit needs a finite damage")
            }
            guard let health = ActorValueIdentity.index(named: "Health") else {
                return failure(call, "ProcessTrapHit has no Health actor value")
            }
            guard damage > 0 else { return .returned(.none) }
            guard
                target.world.roles.actors.damageActorValue(
                    at: Int32(health),
                    by: damage,
                    on: target.key
                ) != nil
            else {
                return failure(call, "ProcessTrapHit needs an actor receiver")
            }
            PapyrusNativeFunctions.TrapWorldNatives.pushBack(
                call,
                world: target.world,
                actor: target.key
            )
            PapyrusNativeFunctions.TrapWorldNatives.blameCause(
                call, world: target.world, actor: target.key, damage: damage
            )
            return .returned(.none)
        }
    }

    private static func reference(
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
