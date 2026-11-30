// The Player & Locomotion and First person readouts. Without a renderer both
// report an "unavailable" snapshot.

import OpenSkyBehavior
import OpenSkyFormatsCore
import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyWorldInterface
import simd

extension PlayerCoordinator {
    var playerLocomotionSnapshot: PlayerLocomotionSnapshot {
        guard let world, let bridge = world.playerLocomotion else { return .unavailable }
        var snapshot = PlayerLocomotionSnapshot(
            rendererAvailable: true,
            status: bridge.status,
            bindings: PlayerCore.bindings(
                run: bridge.intent.run,
                sprint: input.isSprinting,
                sneak: input.isSneaking,
                airborne: !world.isPlayerGrounded
            ),
            activeStates: bridge.graph?.activeStates ?? [],
            firstPersonActiveStates: bridge.firstPersonGraph?.activeStates ?? [],
            variables: PlayerCore.variables(of: bridge.graph),
            forcedGait: bridge.forcedGait,
            tally: bridge.graph?.tally,
            bodyFailureReason: failureReason
        )
        snapshot.actorState = PlayerPanelReads.actorState(of: bridge)
        return snapshot
    }

    public var isSneaking: Bool {
        get { input.isSneaking }
        set {
            guard input.isSneaking != newValue else { return }
            input.toggleSneak()
        }
    }

    var forcedLocomotionGait: LocomotionGait? {
        get { world?.playerLocomotion?.forcedGait }
        set { world?.playerLocomotion?.forcedGait = newValue }
    }

    @discardableResult
    func raiseLocomotionEvent(named name: String) -> Bool {
        world?.playerLocomotion?.raiseGraphEvent(named: name) ?? false
    }

    /// The player's idles go to the live graph, as an NPC's would in the game.
    public func playIdle(named name: String, state: String?) {
        world?.playerLocomotion?.playIdle(name, state: state)
    }
}

extension PlayerCoordinator {
    public var firstPersonSnapshot: FirstPersonSnapshot {
        guard
            let world,
            let status = world.playerLocomotion?.status,
            world.firstPersonFOVYRadians != nil
        else { return .unavailable }
        let rig = world.playerFirstPersonRig
        return FirstPersonSnapshot(
            rendererAvailable: true,
            active: world.areFirstPersonArmsVisible,
            graphAttached: status.firstPersonGraphAvailable,
            rigAttached: rig != nil,
            failureReason: firstPersonFailureReason,
            armModelPaths: rig?.assembly.models.map(\.path) ?? [],
            droppedPieceCount: PlayerCore.droppedPieceCount(of: rig),
            graphUpdates: status.firstPersonGraphUpdates,
            missingVariables: status.firstPersonMissingVariables,
            missingEvents: status.firstPersonMissingEvents
        )
    }

    var firstPersonFOVYDegrees: Float {
        get {
            MatrixMath.degrees(
                fromRadians: world?.firstPersonFOVYRadians ?? FirstPersonCamera.defaultFOVYRadians
            )
        }
        set {
            world?.setFirstPersonFOVY(radians: MatrixMath.radians(fromDegrees: newValue))
        }
    }

    var firstPersonArmsEnabled: Bool {
        get { world?.firstPersonArmsEnabled ?? true }
        set { world?.setFirstPersonArmsEnabled(newValue) }
    }
}

/// Reads for the player panels that need the behavior graph's own names.
enum PlayerPanelReads {
    /// The player's actor state by name, as its graph holds it now.
    static func actorState(of bridge: LocomotionBridge) -> String? {
        bridge.graph?.variable(named: ActorStateGraphNames.state).map {
            ActorStateGraphCore.stateName(
                of: Int32(truncatingIfNeeded: $0.intValue), constants: bridge.actorStateConstants
            )
        }
    }
}
