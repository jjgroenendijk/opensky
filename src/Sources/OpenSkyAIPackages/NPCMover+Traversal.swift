// The parts of a mover's step that leave plain walking: the gait and speed plan,
// swimming, ledge hops, gliding without ground, and the cell hand-off.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

struct NPCMoverStepPlan {
    let speed: Float
    let gait: LocomotionGait
    let yaw: Float
}

extension NPCMover {
    /// Water deep enough to swim, with the player's enter and exit depths, so an actor
    /// does not flicker between swimming and wading at the edge.
    /// The surface to swim against, or nil to walk (`SwimRule.swims`).
    func swimSurface(_ water: WaterReading?) -> Float? {
        SwimSurface(owner: self).swimSurface(water)
    }

    /// Near on the ground, and within one capsule height up or down. A patrol marker
    /// can float above the ground, and a waypoint on the floor above is not reached.
    func isReached(_ waypoint: SIMD3<Float>) -> Bool {
        let feet = controller.feetPosition
        let flatFeet = SIMD2(feet.x, feet.y)
        let flatWaypoint = SIMD2(waypoint.x, waypoint.y)
        // A swimmer floats over a waypoint on the bed below it.
        guard isSwimming || abs(feet.z - waypoint.z) <= capsule.height else { return false }
        return simd_distance(flatFeet, flatWaypoint) <= NPCMover.waypointTolerance
            || NPCAvoidance.isTaken(
                flatWaypoint, from: flatFeet,
                within: (capsule.radius, NPCMover.waypointTolerance),
                neighbours: neighbours
            )
    }

    /// Moves the actor along its ledge arc. The controller restarts at the landing.
    mutating func continueHop(frameTime: Float) {
        guard var current = hop else { return }
        current.advance(by: frameTime)
        controller.reset(cameraPosition: current.feetPosition + SIMD3(0, 0, capsule.eyeHeight))
        hop = current.isFinished ? nil : current
    }

    /// Without loaded ground there is nothing to stand on, so the actor slides along
    /// its path line instead of falling, as an actor out of the loaded area does.
    mutating func glide(toward waypoint: SIMD3<Float>, distance: Float) {
        let feet = controller.feetPosition
        let remaining = waypoint - feet
        let horizontal = simd_length(SIMD2(remaining.x, remaining.y))
        let fraction = horizontal > 0 ? min(1, distance / horizontal) : 1
        let moved = feet + remaining * fraction
        controller.reset(cameraPosition: moved + SIMD3(0, 0, capsule.eyeHeight))
    }

    /// A movement type's speeds grow with the actor's scale, its height, and its speed
    /// multiplier; worn weight then slows a run, but never below the walk.
    func speed(of gait: LocomotionGait) -> Float {
        let speeds = movementSpeeds.speeds
        let walk = speeds?.forwardWalk ?? configuration.walkSpeed.value
        let base = switch gait {
        case .swim: configuration.swimSpeed.value
        case .run: speeds?.forwardRun ?? configuration.runSpeed.value
        case .sprint: configuration.sprintSpeed.value
        case .sneak: configuration.sneakSpeed.value
        case .walk: walk
        }
        let size = scale * heightScale
        let factor = (size > 0 && size.isFinite ? size : 1) * movementSpeeds.multiplier
        guard gait == .run || gait == .sprint else { return base * factor }
        return movementSpeeds.run(base * factor, walk: walk * factor)
    }

    /// The movement type's rotate in place speeds, blended as the speed is; a swim, or an
    /// actor without speeds, keeps the default rate.
    func movingTurnRate(gait: LocomotionGait) -> Float {
        guard !isSwimming, let speeds = movementSpeeds.speeds else { return turnRate }
        let running = gait == .run || gait == .sprint
        let blend = walkRunBlend ?? (running ? 1 : 0)
        let rate = speeds.turnRate(walkRunBlend: movementSpeeds.canRun ? blend : 0)
        return rate > 0 && rate.isFinite ? rate : turnRate
    }

    mutating func stepPlan(frameTime: Float) -> NPCMoverStepPlan {
        let waypoint = path.waypoints[waypointIndex]
        let delta = SIMD2(
            waypoint.x - controller.feetPosition.x,
            waypoint.y - controller.feetPosition.y
        )
        let distance = simd_length(delta)
        let byLeg: LocomotionGait = distance > NPCMover.runDistance ? .run : .walk
        var nextGait = isSwimming ? .swim : preferredGait ?? byLeg
        if !movementSpeeds.canRun, nextGait == .run || nextGait == .sprint {
            nextGait = .walk
        }
        var speed = speed(of: nextGait)
        if let walkRunBlend, !isSwimming, movementSpeeds.canRun {
            let walk = self.speed(of: .walk)
            speed = walk + (self.speed(of: .run) - walk) * walkRunBlend
        }
        if
            let runSlowdown, nextGait == .run || nextGait == .sprint,
            waypointIndex == path.waypoints.count - 1
        {
            speed *= runSlowdown.runSpeedScale(
                remaining: distance, slowingDistance: NPCMover.runDistance
            )
        }
        let targetYaw = distance > 0 ? atan2f(delta.y, delta.x) : yaw
        guard let ramp = movementSpeeds.ramp, !isSwimming else {
            rampedSpeed = speed
            let turnedYaw = NPCYawMath.turn(
                from: yaw,
                to: targetYaw,
                maximum: movingTurnRate(gait: nextGait) * max(frameTime, 0)
            )
            return NPCMoverStepPlan(speed: speed, gait: nextGait, yaw: turnedYaw)
        }
        let step = rampedStep(
            target: (speed, targetYaw), ramp: ramp, gait: nextGait, frameTime: frameTime
        )
        return NPCMoverStepPlan(speed: step.speed, gait: nextGait, yaw: step.yaw)
    }

    /// The race's ramps: the heading turns with the angle controller, and the speed
    /// follows the velocity step toward the target velocity.
    mutating func rampedStep(
        target: (speed: Float, yaw: Float), ramp: MovementRamp, gait: LocomotionGait,
        frameTime: Float
    ) -> (speed: Float, yaw: Float) {
        let deltaTime = max(frameTime, 0)
        let maximumRate = movingTurnRate(gait: gait)
        let turn = turnController.step(
            error: remainder(target.yaw - yaw, 2 * Float.pi), maximumRate: maximumRate,
            acceleration: AngleController.acceleration(
                rate: turnController.rate, turnRate: maximumRate,
                time: ramp.angularAccelerationTime
            ),
            deltaTime: deltaTime
        )
        let heading = remainder(yaw + turn, 2 * Float.pi)
        let reference = max(speed(of: .run), rampedSpeed)
        let limits = VelocityRamp.Limits.race(
            accelerationTime: ramp.accelerationTime, decelerationTime: ramp.decelerationTime,
            reference: reference, turnRate: maximumRate
        )
        let velocity = VelocityRamp.step(
            velocity: SIMD2(cos(yaw), sin(yaw)) * rampedSpeed,
            wanted: SIMD2(cos(heading), sin(heading)) * target.speed,
            limits: limits, deltaTime: deltaTime
        )
        rampedSpeed = simd_length(velocity)
        return (rampedSpeed, heading)
    }

    mutating func startHopIfLedge() {
        guard
            path.ledgeCrossings.contains(where: { $0.waypointIndex == waypointIndex }),
            path.waypoints.indices.contains(waypointIndex + 1)
        else { return }
        hop = NPCLedgeHop(
            from: controller.feetPosition,
            landing: path.waypoints[waypointIndex + 1],
            speed: configuration.runSpeed.value
        )
    }

    /// Travel between cell lookups. Near the target every step looks, so the arrival
    /// write names the cell the actor ends in.
    static let cellCheckSpacing: Float = 32

    mutating func collectCellHandoff(
        world: NPCMovementWorld,
        into emissions: inout NPCMoverEmissions
    ) {
        let feet = controller.feetPosition
        if
            let checked = cellCheckedAt,
            simd_distance(checked, feet) < Self.cellCheckSpacing,
            simd_distance(path.target, feet) > Self.cellCheckSpacing
        {
            return
        }
        cellCheckedAt = feet
        let next = world.cellAt(feet)
        guard let previous = currentCell else {
            currentCell = next
            return
        }
        guard let next, previous != next else { return }
        currentCell = next
        emissions.persistence.append(persistence(reason: .cellHandoff))
    }
}

extension NPCMover {
    /// Finds the water surface a swimming actor follows.
    struct SwimSurface {
        let owner: NPCMover

        func swimSurface(_ water: WaterReading?) -> Float? {
            let capsule = owner.capsule
            guard let surface = water?.surface, surface.isFinite else { return nil }
            let contact = SwimContact(
                submersion: SwimRule.submersion(
                    surface: surface, feetHeight: owner.controller.feetPosition.z,
                    bodyHeight: capsule.height
                ),
                wasSwimming: owner.isSwimming,
                hasGroundBelow: owner.controller.isGrounded,
                isRising: owner.controller.verticalVelocity > 0
            )
            return SwimRule.swims(contact) ? surface : nil
        }
    }
}
