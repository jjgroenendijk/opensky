// The writes that reach every attached graph: one place per variable and per event, so
// both graphs always see the same input. Status changes go through `updateStatus`,
// because `status` is settable only in the class's own file.

import Foundation
public import OpenSkyBehavior
public import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

nonisolated extension LocomotionBridge {
    /// Writes one variable to every attached graph, recording whether each one
    /// declared it. A name the graph does not carry is reported rather than
    /// dropped, which is how a graph that spells something differently becomes
    /// visible.
    public func write(_ value: BehaviorVariableValue, to name: String) {
        writeToFirstPersonGraph(value, to: name)
        guard let graph else { return }
        if graph.setVariable(value, named: name) {
            updateStatus { $0.noteVariableWritten(name) }
        } else {
            updateStatus { $0.noteVariableMissing(name) }
        }
    }

    /// A pausing menu that still animates the player, the race menu, steps the graphs on
    /// the real frame time with the look target. Nothing moves the capsule.
    public func advanceInPausedMenu(deltaTime: Float) {
        guard deltaTime > 0 else { return }
        write(.bool(actorState.headTracking), to: ActorStateGraphNames.headTracking)
        write(
            .quad(SIMD4(actorState.lookTargetOverride ?? actorState.lookTarget, 0)),
            to: ActorStateGraphNames.targetLocation
        )
        _ = advanceGraph(deltaTime: deltaTime)
    }

    public func realVariable(named name: String) -> Float? {
        guard case let .real(value) = graph?.variable(named: name) else { return nil }
        return value
    }

    /// Raises one event on every attached graph, on the same terms. The dev
    /// control in `LocomotionBridgeDevControls.swift` raises through this path
    /// too, so an event fired by agent control is indistinguishable from one
    /// the player produced.
    public func raise(_ name: String) {
        raiseOnFirstPersonGraph(name)
        guard let graph else { return }
        if graph.raiseEvent(named: name) {
            updateStatus { $0.noteEventRaised(name) }
        } else {
            updateStatus { $0.noteEventMissing(name) }
        }
    }
}

nonisolated extension LocomotionBridge {
    /// The player's identity, the step, and its placement. Placement turns Havok's
    /// model forward (+Y) onto OpenSky's yaw, which counts from +X.
    func writeCharacterVariables(state: LocomotionStepState) {
        write(.bool(isPlayerGraph), to: LocomotionGraphNames.isPlayer)
        write(.int(isPlayerGraph ? 1 : 0), to: LocomotionGraphNames.isPlayerInt)
        write(.bool(!isPlayerGraph), to: LocomotionGraphNames.isNPC)
        write(.real(state.dt), to: LocomotionGraphNames.timeDelta)
        write(.real(state.verticalVelocity), to: LocomotionGraphNames.velocityZ)
        let context = BehaviorCharacterContext(
            worldPosition: state.feetPosition,
            worldRotation: simd_quatf(angle: state.yaw - .pi / 2, axis: SIMD3(0, 0, 1)),
            footIk: footIk
        )
        graph?.characterContext = context
        firstPersonGraph?.characterContext = context
    }
}

nonisolated extension LocomotionBridge {
    /// The blend `hkbRigidBodyRagdollControlsModifier` asks for, or nil when no graph has
    /// run one. Read off the instance, so it cannot go stale.
    var ragdollBlendDuration: Float? {
        graph?.physics.ragdollBlendDuration
    }

    /// The ragdoll modifier output of the last graph update.
    public var ragdollGraphControls: RagdollGraphControls {
        RagdollGraphControls(
            blendDuration: graph?.physics.ragdollBlendDuration,
            powered: graph?.physics.poweredRagdollControls,
            contactEvent: graph?.physics.ragdollContactEvent
        )
    }
}
