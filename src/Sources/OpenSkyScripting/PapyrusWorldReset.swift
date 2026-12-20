// Script side of a cell reset (<https://ck.uesp.net/wiki/OnReset_-_ObjectReference>):
// a reset reference starts with fresh script data, runs `OnInit` again, then `OnReset`.
// See docs/skyrim/world/cell-reset.md.

public import OpenSkyFormatsESM
import OpenSkyScriptingInterface

extension PapyrusWorldRuntime.Lifecycle {
    /// Before the cell's attach: drops the live instances on `references`, so the
    /// attach makes new ones, and lets each run `OnInit` again.
    public func prepareReset(of references: [ReferenceKey]) {
        for reference in references {
            for key in world.instanceKeys(on: reference) {
                retire(key)
                world.persistentKeys.remove(key)
            }
            world.firedOnInit = world.firedOnInit.filter { $0.reference != reference }
        }
    }

    /// After the cell's attach, so `OnReset` runs after `OnInit`. Returns the count.
    @discardableResult
    public func enqueueReset(of references: [ReferenceKey]) -> Int {
        var queued = 0
        for reference in references {
            for key in world.instanceKeys(on: reference)
                where world.scriptEvents.handlesEvent(PapyrusEngineEvents.onReset, key: key)
            {
                world.enqueue(PapyrusScriptEvent(
                    target: key, functionName: PapyrusEngineEvents.onReset, arguments: []
                ))
                queued += 1
            }
        }
        return queued
    }
}
