// The bridge's first-person half: a second graph over `_1stperson`, stepped with the
// same inputs through the fan-out in `write` and `raise`. The instances share no state
// (`LocomotionBridgeFirstPersonTests`). Only the perspective variables differ, seeded at attach
// and reset (docs/skyrim/animation/behavior-state-machines.md, "Transition conditions").

public import OpenSkyBehavior
import OpenSkyFormatsAnimation
import OpenSkyWorldInterface
import simd

nonisolated extension LocomotionBridge {
    /// Tells each attached graph which perspective it is. Idempotent, so
    /// calling it from both `init` and `reset` costs one write each.
    public func seedPerspectiveVariables() {
        for (instance, isFirstPerson) in [(graph, false), (firstPersonGraph, true)] {
            _ = instance?.setVariable(
                .bool(isFirstPerson), named: LocomotionGraphNames.isFirstPerson
            )
            _ = instance?.setVariable(
                .int(isFirstPerson ? 1 : 0), named: LocomotionGraphNames.firstPersonInt
            )
            _ = instance?.setVariable(
                .real(isFirstPerson ? 1 : 0), named: LocomotionGraphNames.firstPersonReal
            )
        }
    }

    /// One variable write, mirrored onto the first-person graph.
    public func writeToFirstPersonGraph(_ value: BehaviorVariableValue, to name: String) {
        guard let firstPersonGraph else { return }
        if firstPersonGraph.setVariable(value, named: name) {
            updateStatus { $0.noteFirstPersonVariableWritten(name) }
        } else {
            updateStatus { $0.noteFirstPersonVariableMissing(name) }
        }
    }

    /// One edge event, mirrored onto the first-person graph.
    public func raiseOnFirstPersonGraph(_ name: String) {
        guard let firstPersonGraph else { return }
        if firstPersonGraph.raiseEvent(named: name) {
            updateStatus { $0.noteFirstPersonEventRaised(name) }
        } else {
            updateStatus { $0.noteFirstPersonEventMissing(name) }
        }
    }

    /// Steps the first-person graph and publishes its pose. Its root motion is
    /// read and dropped: movement authority belongs to the third-person graph
    /// and the character controller alone.
    func advanceFirstPersonGraph(deltaTime: Float) {
        guard let firstPersonGraph else { return }
        let result = firstPersonGraph.update(deltaTime: deltaTime)
        updateStatus { $0.noteFirstPersonGraphUpdate(events: result.firedEvents) }
        noteCameraEvents(result.firedEvents.compactMap(\.name))
        if !result.bones.isEmpty {
            firstPersonPose.publish(result.bones)
        }
    }
}

nonisolated extension LocomotionBridge {
    func noteCameraEvents(_ names: [String]) {
        cameraEvents += graphEvents.changes.engineEvents(names)
            .filter { SeatedLook.isCameraEvent($0) || ThirdPersonFraming.isFramingEvent($0) }
    }

    /// The camera's events since the last call, each graph's once.
    public func drainCameraEvents() -> [String] {
        defer { cameraEvents = [] }
        return cameraEvents
    }
}
