// The ground tilt of a race with the tilt flags: the target from the ground normal or a
// long body's probe rays, the blend towards it, the 5-second hold, and the far rule
// (docs/skyrim/actors/actor-tilt.md).

import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyWorldInterface
import simd

extension NPCMover {
    /// Leans the body towards this update's target, `min(1, 10 × frameTime)` of the way,
    /// only while the hold runs. A far walker on the ground moves 30% of the way to the
    /// navmesh target at each update instead.
    mutating func updateTilt(frameTime: Float, world: NPCMovementWorld?) {
        let speeds = movementSpeeds
        guard speeds.tiltsFrontBack || speeds.tiltsLeftRight || tilt != GroundTilt() else {
            return
        }
        noteTiltHold(frameTime: frameTime)
        if let world, let far = farTiltTarget(world: world) {
            tiltHold.seconds = GroundTilt.holdSeconds
            tilt.approachFar(
                far,
                frontBack: speeds.tiltsFrontBack,
                leftRight: speeds.tiltsLeftRight
            )
            return
        }
        guard tiltHold.seconds > 0 else { return }
        controller.tilt = tilt
        tilt.approach(tiltTarget(world: world), frameTime: frameTime)
    }

    mutating func noteTiltHold(frameTime: Float) {
        let seconds = max(frameTime, .ulpOfOne)
        let wanted = lastStep.map { simd_length($0.wanted) / seconds } ?? 0
        let moved = lastStep.map { simd_length(SIMD2($0.moved.x, $0.moved.y)) } ?? 0
        tiltHold.note(yaw: yaw, wantedSpeed: wanted, isMoving: moved > 0, frameTime: frameTime)
    }

    /// The navmesh target of a walker on the ground that stands far from the viewer, nil
    /// for a near one or one off the navmesh.
    private func farTiltTarget(world: NPCMovementWorld) -> GroundTilt? {
        guard
            let viewer = world.viewer, controller.isGrounded, !isSwimming, hop == nil
        else { return nil }
        let feet = controller.feetPosition
        let seen = GroundTilt.isInView(feet, viewer: viewer, forward: world.viewerForward)
        guard
            GroundTilt.isFar(distance: simd_distance(feet, viewer), seen: seen),
            let normal = world.navmeshNormal(feet)
        else { return nil }
        let speeds = movementSpeeds
        return GroundTilt.target(
            normal: normal, yaw: yaw, frontBack: speeds.tiltsFrontBack,
            leftRight: speeds.tiltsLeftRight
        )
    }

    private func tiltTarget(world: NPCMovementWorld?) -> GroundTilt {
        let speeds = movementSpeeds
        let flags = GroundTiltFlags(
            frontBack: speeds.tiltsFrontBack, leftRight: speeds.tiltsLeftRight
        )
        guard let world, longBody != nil else {
            return controller.normalTilt(yaw: yaw, flags: flags)
        }
        return controller.groundTilt(
            yaw: yaw, flags: flags,
            probes: GroundTiltProbes(
                scale: scale, sampleGround: world.sampleGround,
                collisionQuery: probeQuery(world: world)
            )
        )
    }

    /// What a probe ray sees: the world, loose bodies, and other characters.
    func probeQuery(world: NPCMovementWorld) -> WalkController.CollisionQuery {
        NPCAvoidance.solidBodies(
            neighbours, feetHeight: controller.feetPosition.z,
            query: world.collisionQuery(for: actor)
        )
    }
}
