// The ground tilt of a race with the tilt flags: the target from the ground normal or a
// long body's probe rays, the blend towards it, and the 5-second hold
// (docs/skyrim/actors/actor-tilt.md).

import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyWorldInterface
import simd

extension NPCMover {
    /// Leans the body towards this update's target: at once the first time, then
    /// `min(1, 10 × frameTime)` of the way. Only while the hold runs.
    mutating func updateTilt(frameTime: Float, world: NPCMovementWorld?) {
        let speeds = movementSpeeds
        guard speeds.tiltsFrontBack || speeds.tiltsLeftRight || tilt != GroundTilt() else {
            return
        }
        noteTiltHold(frameTime: frameTime)
        guard tiltHoldSeconds > 0 || !hasTilted else { return }
        let target = tiltTarget(world: world)
        if hasTilted {
            tilt.approach(target, frameTime: frameTime)
        } else {
            tilt = target
            hasTilted = true
        }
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

    private func tiltTarget(world: NPCMovementWorld?) -> GroundTilt {
        let speeds = movementSpeeds
        if let longBody, let world {
            return GroundTilt.target(
                probes: probeHeights(longBody, world: world), span: 2 * longBody.endOffset,
                frontBack: speeds.tiltsFrontBack, leftRight: speeds.tiltsLeftRight
            )
        }
        guard let normal = controller.groundNormal else { return GroundTilt() }
        return GroundTilt.target(
            normal: normal, yaw: yaw, frontBack: speeds.tiltsFrontBack,
            leftRight: speeds.tiltsLeftRight
        )
    }

    /// The ground under the four probes at the end-sphere centres, ahead, behind, left, and
    /// right. Each ray starts `probeRise × scale` above the feet and looks `probeDepth` down;
    /// a miss gives the ray's end.
    func probeHeights(_ longBody: LongBodyShape, world: NPCMovementWorld) -> LongBodyProbeHeights {
        let feet = controller.feetPosition
        let forward = SIMD2(cos(yaw), sin(yaw)) * longBody.endOffset
        let right = SIMD2(forward.y, -forward.x)
        let top = feet.z + GroundTilt.probeRise * scale
        let bottom = top - GroundTilt.probeDepth
        let query = world.collisionQuery(for: actor)
        let collider = CapsuleWorldCollider(capsule: capsule)
        func height(_ offset: SIMD2<Float>) -> Float {
            let spot = SIMD2(feet.x, feet.y) + offset
            let terrain = world.sampleGround(spot)?.height
            let support = collider.stepSupport(
                at: spot, minimumHeight: bottom, maximumHeight: top, query: query
            )?.height
            return [terrain, support].compactMap(\.self)
                .filter { $0 <= top && $0 >= bottom }.max() ?? bottom
        }
        return LongBodyProbeHeights(
            front: height(forward), back: height(-forward),
            left: height(-right), right: height(right)
        )
    }
}
