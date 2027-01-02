// Trap contact events: `OnTrapHitStart`, `OnTrapHit`, and `OnTrapHitStop` on the trap's
// own scripts (<https://ck.uesp.net/wiki/OnTrapHitStart_-_ObjectReference>).

import Foundation
import OpenSkyFormatsESM
import OpenSkyScriptingInterface

extension PapyrusWorldRuntime.ScriptEvents {
    /// Whether a script on `trap` listens for any trap event, so other objects skip contact.
    public func handlesTrapHits(on trap: ReferenceKey) -> Bool {
        let names = [
            PapyrusEngineEvents.onTrapHitStart, PapyrusEngineEvents.onTrapHit,
            PapyrusEngineEvents.onTrapHitStop
        ]
        return world.instanceKeys(on: trap).contains { key in
            names.contains { handlesEvent($0, key: key) }
        }
    }

    /// `OnTrapHitStart` or `OnTrapHit`, whose arguments are the same.
    @discardableResult
    public func queueTrapHit(_ hit: PapyrusTrapHit, on trap: ReferenceKey) -> Int {
        let event = hit.moment == .start
            ? PapyrusEngineEvents.onTrapHitStart : PapyrusEngineEvents.onTrapHit
        return queueActorEvent(event, on: trap, arguments: [
            .object(world.objectHandle(for: hit.target)),
            .float(hit.velocity.x), .float(hit.velocity.y), .float(hit.velocity.z),
            .float(hit.position.x), .float(hit.position.y), .float(hit.position.z),
            .integer(hit.material), .boolean(hit.isInitial), .integer(hit.motionType)
        ])
    }

    /// `OnTrapHitStop(ObjectReference akTarget)`.
    @discardableResult
    public func queueTrapHitStop(target: ReferenceKey, on trap: ReferenceKey) -> Int {
        queueActorEvent(
            PapyrusEngineEvents.onTrapHitStop, on: trap,
            arguments: [.object(world.objectHandle(for: target))]
        )
    }
}
