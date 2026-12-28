// A fighter that walks one way and faces another: it steps back or sideways with its face on
// its target. See docs/skyrim/combat/movement.md#the-tests-of-every-move.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

extension NPCMover {
    /// Whether the walker keeps its face on a point this step.
    var isFacedWalk: Bool {
        facePoint != nil && !isSwimming
    }

    /// `heading` as the body sees it: x to the right and y forward.
    func local(_ heading: SIMD2<Float>) -> SIMD2<Float> {
        SIMD2(
            heading.x * sinf(yaw) - heading.y * cosf(yaw),
            heading.x * cosf(yaw) + heading.y * sinf(yaw)
        )
    }

    /// `speed`, a speed straight ahead, for a step along `heading` from the yaw the walker
    /// has: each direction has its own walk and run speed.
    func directed(_ speed: Float, along heading: SIMD2<Float>, gait: LocomotionGait) -> Float {
        guard let speeds = movementSpeeds.speeds, gait != .sprint else { return speed }
        let local = local(heading)
        let blend = walkRunBlend.map { min(max($0, 0), 1) } ?? (gait == .run ? 1 : 0)
        func mixed(_ local: SIMD2<Float>) -> Float {
            let walk = speeds.speed(along: local, running: false)
            return walk + (speeds.speed(along: local, running: true) - walk) * blend
        }
        let ahead = mixed(SIMD2(0, 1))
        return ahead > 0 ? speed * mixed(local) / ahead : speed
    }

    /// The step of a walker that faces `facePoint`: `planned` with its yaw turned to the point
    /// and its speed fitted to the direction of the path.
    mutating func facedStep(
        speed: Float, gait: LocomotionGait, pathYaw: Float, frameTime: Float
    ) -> NPCMoverStepPlan {
        let heading = SIMD2(cosf(pathYaw), sinf(pathYaw))
        facedHeading = heading
        startTurn = .done
        let feet = controller.feetPosition
        var wanted = yaw
        if let facePoint, facePoint.x != feet.x || facePoint.y != feet.y {
            wanted = atan2f(facePoint.y - feet.y, facePoint.x - feet.x)
        }
        let speed = directed(speed, along: heading, gait: gait)
        guard let ramp = currentRamp else {
            raceRamp.speed = speed
            let turned = NPCYawMath.turn(
                from: yaw, to: wanted, maximum: movingTurnRate(gait: gait) * max(frameTime, 0)
            )
            return NPCMoverStepPlan(speed: speed, gait: gait, yaw: turned)
        }
        let step = rampedStep(
            target: (speed, wanted), ramp: ramp, gait: gait, frameTime: frameTime
        )
        return NPCMoverStepPlan(speed: step.speed, gait: gait, yaw: step.yaw)
    }
}
