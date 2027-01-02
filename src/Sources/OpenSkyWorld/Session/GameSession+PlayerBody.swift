// The session's half of the third-person body: attach, and place on the capsule each
// frame. The renderer's half is `RendererPlayerBody.swift`.

import Metal
import OpenSkyFormatsCore
public import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering

extension GameSession.RigSteps {
    /// Attaches the assembled body, sizing the draw rings for its groups and
    /// making its buffers resident. Replacing an attached body (a new equipped
    /// set) retires the old one's allocations the same way a scene swap does.
    public func setPlayerBody(_ body: PlayerBody?) throws {
        let retiring = session.rigs.playerBody?.residencyAllocations ?? []
        session.rigs.playerBody = body
        body?.hold(session.rigs.playerProps.body)
        updatePlayerBodyPose()
        try admitPlayerBody(retiring: retiring)
    }

    /// Shows the animation objects of the player's clip, such as a lute. Without room for
    /// them in the draw rings, the hands stay empty.
    public func setPlayerProps(_ held: PlayerHeldModels) {
        session.rigs.playerProps = held
        if let body = session.rigs.playerBody {
            let retiring = body.residencyAllocations
            body.hold(held.body)
            if attempt({ try admitPlayerBody(retiring: retiring) }) == nil {
                body.hold([])
            }
        }
        if let arms = session.rigs.playerFirstPersonRig {
            let retiring = arms.residencyAllocations
            arms.hold(held.arms)
            if attempt({ try admitFirstPersonRig(retiring: retiring) }) == nil {
                arms.hold([])
            }
        }
    }

    /// Makes room for the body as it is now, and lets go of what only the last one used.
    private func admitPlayerBody(retiring: [any MTLAllocation]) throws {
        let allocations = session.rigs.playerBody?.residencyAllocations ?? []
        if let body = session.rigs.playerBody {
            try session.renderer.growRingsForPlayerBody(body)
            session.renderer.residencySet.addAllocations(allocations)
            session.renderer.residencySet.commit()
        }
        retire(retiring, keeping: allocations)
    }

    func retire(_ allocations: [any MTLAllocation], keeping kept: [any MTLAllocation]) {
        let kept = Set(kept.map(ObjectIdentifier.init))
        session.renderer.retireAllocations(
            allocations.filter { !kept.contains(ObjectIdentifier($0)) }
        )
    }

    /// Moves the body onto the capsule and refreshes its palettes.
    ///
    /// Called once per input frame, after the controller has resolved this
    /// frame's position, so the body and the camera never disagree by a frame.
    /// In fly mode the body is left exactly where the player last stood: fly is
    /// a developer view of the same world, not a different world.
    public func updatePlayerBodyPose() {
        guard
            let playerBody = session.rigs.playerBody,
            session.movementMode.isPlayerControlled else { return }
        // A seat clip poses the body from the vehicle's root, as it does a rider's.
        if let playerSeat = session.motion.playerSeat {
            playerBody.place(at: playerSeat)
            return
        }
        playerBody.place(
            feetPosition: session.walkController.drawnFeetPosition,
            yaw: (session.motion.ownCamera ?? session.freeFlyCamera).yaw
        )
    }
}
