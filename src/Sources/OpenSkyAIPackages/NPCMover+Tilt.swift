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
            tiltHoldSeconds = GroundTilt.holdSeconds
            tilt.approachFar(
                far,
                frontBack: speeds.tiltsFrontBack,
                leftRight: speeds.tiltsLeftRight
            )
            return
        }
        guard tiltHoldSeconds > 0 else { return }
        tilt.approach(tiltTarget(world: world), frameTime: frameTime)
    }

    /// Wanting to move, moving, or turning restarts the hold; else it counts down.
    mutating func noteTiltHold(frameTime: Float) {
        let forward = SIMD2(cos(yaw), sin(yaw))
        let turned = tiltForward.map { previous in
            let change = abs(forward - previous)
            return max(change.x, change.y) > GroundTilt.turnThreshold
        } ?? false
        tiltForward = forward
        let seconds = max(frameTime, .ulpOfOne)
        let wanted = lastStep.map { simd_length($0.wanted) / seconds } ?? 0
        let moved = lastStep.map { simd_length(SIMD2($0.moved.x, $0.moved.y)) } ?? 0
        if wanted > GroundTilt.wantedSpeedThreshold || moved > 0 || turned {
            tiltHoldSeconds = GroundTilt.holdSeconds
        } else {
            tiltHoldSeconds = max(tiltHoldSeconds - max(frameTime, 0), 0)
        }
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
        if let longBody, let world {
            return GroundTilt.target(
                probes: probeHeights(longBody, world: world), span: 2 * longBody.bodyHalfLength,
                frontBack: speeds.tiltsFrontBack, leftRight: speeds.tiltsLeftRight
            )
        }
        guard let normal = controller.groundNormal else { return GroundTilt() }
        return GroundTilt.target(
            normal: normal, yaw: yaw, frontBack: speeds.tiltsFrontBack,
            leftRight: speeds.tiltsLeftRight
        )
    }

    /// The ground under the four probes, half a body segment ahead, behind, left, and
    /// right, turned and tilted with the body. A step contact sets the nearer front or back
    /// probe and the nearer left or right one. Each other probe casts a ray from
    /// `probeRise × scale` above it, `probeDepth` down, that sees the world, loose bodies,
    /// and other characters; a miss gives the ray's end.
    func probeHeights(_ longBody: LongBodyShape, world: NPCMovementWorld) -> LongBodyProbeHeights {
        let feet = controller.feetPosition
        let axes = GroundTilt.bodyAxes(yaw: yaw, tilt: tilt)
        let query = NPCAvoidance.solidBodies(
            neighbours, feetHeight: feet.z, query: world.collisionQuery(for: actor)
        )
        let collider = CapsuleWorldCollider(capsule: capsule)
        let rise = GroundTilt.probeRise * scale
        func height(_ axis: SIMD3<Float>) -> Float {
            let probe = feet + axis * longBody.bodyHalfLength
            let top = probe.z + rise
            let bottom = top - GroundTilt.probeDepth
            let spot = SIMD2(probe.x, probe.y)
            let terrain = world.sampleGround(spot)?.height
            let support = collider.stepSupport(
                at: spot, minimumHeight: bottom, maximumHeight: top, query: query
            )?.height
            return [terrain, support].compactMap(\.self)
                .filter { $0 <= top && $0 >= bottom }.max() ?? bottom
        }
        var heights = LongBodyProbeHeights(
            front: height(axes.forward), back: height(-axes.forward),
            left: height(-axes.right), right: height(axes.right)
        )
        if let contact = controller.stepContact {
            heights.setStep(contact, feet: feet, axes: axes)
        }
        return heights
    }
}
