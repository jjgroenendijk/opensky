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
        WalkReads(owner: self).swimSurface(water)
    }

    /// Near on the ground, and within one capsule height up or down. A patrol marker
    /// can float above the ground, and a waypoint on the floor above is not reached.
    func isReached(_ waypoint: SIMD3<Float>) -> Bool {
        WalkReads(owner: self).isReached(waypoint)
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
        if let clipStep {
            return stand(at: feet + SIMD3(clipStep.x, clipStep.y, 0))
        }
        guard !followsStaticPath else { return stand(at: follower.point(after: distance)) }
        let remaining = waypoint - feet
        let horizontal = simd_length(SIMD2(remaining.x, remaining.y))
        let fraction = horizontal > 0 ? min(1, distance / horizontal) : 1
        let moved = feet + remaining * fraction
        controller.reset(cameraPosition: moved + SIMD3(0, 0, capsule.eyeHeight))
    }

    /// A movement type's speeds grow with the actor's scale, its height, and its speed
    /// multiplier; worn weight then slows a run, but never below the walk.
    func speed(of gait: LocomotionGait) -> Float {
        WalkReads(owner: self).speed(of: gait)
    }

    /// The movement type's rotate in place speeds, blended as the speed is; a swim, or an
    /// actor without speeds, keeps the default rate.
    func movingTurnRate(gait: LocomotionGait) -> Float {
        WalkReads(owner: self).movingTurnRate(gait: gait)
    }

    /// The gait and the speed the path asks for, before a bend or its end slows the walker.
    var askedPace: (gait: LocomotionGait, speed: Float) {
        let waypoint = path.waypoints[waypointIndex]
        let feet = controller.feetPosition
        let distance = simd_length(SIMD2(waypoint.x - feet.x, waypoint.y - feet.y))
        let byLeg: LocomotionGait = distance > NPCMover.runDistance ? .run : .walk
        var nextGait = isSwimming ? .swim : preferredGait ?? byLeg
        if !movementSpeeds.canRun, nextGait == .run || nextGait == .sprint {
            nextGait = .walk
        }
        var speed = speed(of: nextGait)
        if let walkRunBlend, walkRunBlend < 0, !isSwimming {
            speed = self.speed(of: .walk) * max(1 + walkRunBlend, 0)
        } else if let walkRunBlend, !isSwimming, movementSpeeds.canRun {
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
        return (nextGait, speed)
    }

    mutating func stepPlan(frameTime: Float) -> NPCMoverStepPlan {
        let waypoint = path.waypoints[waypointIndex]
        let delta = SIMD2(
            waypoint.x - controller.feetPosition.x,
            waypoint.y - controller.feetPosition.y
        )
        let distance = simd_length(delta)
        let nextGait = askedPace.gait
        var speed = askedPace.speed
        let fastest = self.speed(of: isSwimming ? nextGait : .run)
        speed = speedInBends(speedAtPathEnd(stairsSpeed(speed, atMost: fastest)))
        var targetYaw = distance > 0 && !brakesAtEnd ? atan2f(delta.y, delta.x) : yaw
        if let curveDirection, simd_length(curveDirection) > 0 {
            targetYaw = atan2f(curveDirection.y, curveDirection.x)
        }
        facedHeading = nil
        if isFacedWalk {
            return facedStep(
                speed: speed, gait: nextGait, pathYaw: targetYaw, frameTime: frameTime
            )
        }
        // A standing navmesh walker turns at any angle the turn would not already call done.
        let standing = raceRamp.speed <= NPCStartTurn.standingSpeed
        let gate = !followsStaticPath && standing ? NPCStartTurn.doneAngle : NPCStartTurn.startAngle
        if startTurn.holds(yaw: yaw, toward: targetYaw, startAngle: gate) {
            speed = 0
        }
        guard let ramp = currentRamp, !isSwimming else {
            raceRamp.speed = speed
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

    /// Steers the walker along the curve of its path. The points before the end of its stretch
    /// count as reached.
    mutating func followCurve() {
        // Past the end line the walker keeps its last direction.
        guard !brakesAtEnd, hop == nil else { return }
        let feet = controller.feetPosition
        follower.follow(feet, countsHeight: isSwimming, from: legStart, through: nextStop)
        curveDirection = follower.steer(from: feet)
        waypointIndex = max(waypointIndex, follower.stretch)
    }

    /// The race's ramps: the heading turns with the angle controller, and the speed
    /// follows the velocity step toward the target velocity.
    mutating func rampedStep(
        target: (speed: Float, yaw: Float), ramp: MovementRamp, gait: LocomotionGait,
        frameTime: Float
    ) -> (speed: Float, yaw: Float) {
        let turn = movingTurnRate(gait: gait)
        let typeTurn = isCombat ? movementSpeeds.speeds?.rotateInPlaceRun : nil
        return raceRamp.step(
            toward: target, from: yaw,
            ramp: (ramp, NPCRampRates(
                turn: turn, typeTurn: typeTurn ?? turn, run: speed(of: .run)
            )),
            frameTime: frameTime
        )
    }

    mutating func startHopIfLedge() {
        if let ledgeHop = WalkReads(owner: self).ledgeHop() {
            hop = ledgeHop
        }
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
    /// What the walker reads from its own state: the water to swim, the floor, the speeds,
    /// and whether a waypoint is reached.
    struct WalkReads {
        let owner: NPCMover

        /// The graph drive of a walker that moves at its gait and at `speed`.
        func walkingDrive(speed: Float) -> NPCLocomotionDriveUpdate {
            let way = owner.facedHeading.map { owner.local(owner.steeredHeading ?? $0) }
                ?? SIMD2(0, 1)
            return NPCLocomotionDriveUpdate(
                actor: owner.actor,
                intent: LocomotionIntent(
                    moveForward: way.y, moveRight: way.x, run: owner.gait == .run
                ),
                gait: owner.gait,
                groundMaterial: owner.controller.groundMaterial,
                footstepGait: footstepGait(owner.gait, speed: speed)
            )
        }

        private func footstepGait(_ gait: LocomotionGait, speed: Float) -> LocomotionGait {
            gait.footsteps(walkRunPlace: owner.movementSpeeds.walkRunPlace(
                of: SIMD2(0, speed), scale: size, defaultType: owner.configuration.walkingTypeSpeeds
            ))
        }

        /// The reference scale times the actor's height.
        private var size: Float {
            let size = owner.scale * owner.heightScale
            return size > 0 && size.isFinite ? size : 1
        }

        /// The graph drive of a walker that stopped.
        func stillDrive() -> NPCLocomotionDriveUpdate {
            NPCLocomotionDriveUpdate(
                actor: owner.actor, intent: .still, gait: .walk,
                footstepGait: footstepGait(.walk, speed: 0)
            )
        }

        var instanceDelta: float4x4 {
            NPCDrawDelta.from(
                drawn: owner.authoredPlacement, to: owner.drawnTransform, scale: owner.scale
            )
        }

        /// The hop over a ledge that starts at the current waypoint, or nil.
        func ledgeHop() -> NPCLedgeHop? {
            let path = owner.path
            let index = owner.waypointIndex
            guard
                path.ledgeCrossings.contains(where: { $0.waypointIndex == index }),
                path.waypoints.indices.contains(index + 1)
            else { return nil }
            return NPCLedgeHop(
                from: owner.controller.feetPosition,
                landing: path.waypoints[index + 1],
                speed: owner.configuration.runSpeed.value
            )
        }

        /// The request for a new path from where the walker stands to the same goal.
        func pathQuery(avoiding zones: [NavigationAvoidZone]) -> NavigationPathQuery {
            var query = NavigationPathQuery(
                start: owner.controller.feetPosition, target: owner.requestedGoal
            )
            query.setBody(
                radius: owner.avoidanceHalfSize.x, height: owner.capsule.height
            )
            query.opensDoors = owner.opensDoors
            query.avoidsPreferred = owner.avoidsRoads
            query.water = owner.water
            query.doors = owner.doors
            query.avoidZones = owner.limits.zones.map { $0.fitted(to: query.capsuleRadius) } + zones
            query.combat = owner.limits.combat
            query.allowsPartial = owner.limits.allowsPartial
            query.targetSpace = owner.targetSpace
            query.goalRadius = owner.goalRadius
            query.asksFacing = owner.asksFacing
            query.isCombat = owner.isCombat
            query.goalFacing = owner.limits.goalFacing
            query.flight = owner.limits.flight
            query.startHeading = SIMD2(cosf(owner.yaw), sinf(owner.yaw))
            query.turningRadius = turningRadius
            return query
        }

        /// The radius of the circle the walker turns on at its present speed.
        var turningRadius: Float {
            let rate = movingTurnRate(gait: owner.gait)
            return rate > 0 ? (owner.lastStep?.speed ?? 0) / rate : 0
        }

        /// Near on the ground, and within one capsule height up or down. A patrol marker
        /// can float above the ground, and a waypoint on the floor above is not reached.
        /// A static path's height comes from its markers, not the ground, so only its
        /// distance on the ground counts.
        func isReached(_ waypoint: SIMD3<Float>) -> Bool {
            let feet = owner.controller.feetPosition
            let flatFeet = SIMD2(feet.x, feet.y)
            let flatWaypoint = SIMD2(waypoint.x, waypoint.y)
            // A swimmer floats over a waypoint on the bed below it.
            guard
                owner.isSwimming || owner.followsStaticPath
                || abs(feet.z - waypoint.z) <= owner.capsule.height
            else { return false }
            if owner.limits.endsExactly, owner.waypointIndex == owner.path.waypoints.count - 1 {
                return isAtExactGoal(flatFeet, goal: flatWaypoint)
            }
            if let line = staticEndLine(at: waypoint) {
                return simd_dot(flatFeet - flatWaypoint, line) >= 0
                    || owner.raceRamp.speed < NPCPathEnd.endSpeed
                    && simd_distance(flatFeet, flatWaypoint) < NPCPathEnd.endDistance
            }
            return owner.follower.hasPassed(owner.waypointIndex)
                || simd_distance(flatFeet, flatWaypoint) <= NPCMover.waypointTolerance
                || NPCAvoidance.isTaken(
                    flatWaypoint, from: flatFeet,
                    within: (owner.capsule.radius, NPCMover.waypointTolerance),
                    neighbours: owner.neighbours
                )
        }

        /// A walk to an exact place ends there, or where it stopped inside the goal's radius
        /// (docs/skyrim/ai/path-animations.md#animation-at-the-end-of-a-path).
        private func isAtExactGoal(_ feet: SIMD2<Float>, goal: SIMD2<Float>) -> Bool {
            let distance = simd_distance(feet, goal)
            return owner.follower.hasPassed(owner.waypointIndex)
                || distance <= NPCPathEnd.endDistance
                || owner.raceRamp.speed < NPCPathEnd.endSpeed
                && distance < owner.goalRadius - NPCPathEnd.endDistance
        }

        /// A static path ends when the walker's centre reaches the line through its last
        /// point, across the last stretch: the stretch's unit direction, or nil for any
        /// other waypoint (docs/skyrim/ai/static-pathing-patrols.md#when-the-patrol-ends).
        func staticEndLine(at waypoint: SIMD3<Float>) -> SIMD2<Float>? {
            let points = owner.path.waypoints
            guard
                owner.followsStaticPath, let last = points.last, waypoint == last
            else { return nil }
            let before = points.count > 1
                ? points[points.count - 2] : owner.follower.stretches[0].start
            let stretch = SIMD2(last.x - before.x, last.y - before.y)
            return simd_length(stretch) > 1e-4 ? simd_normalize(stretch) : nil
        }

        /// A movement type's speeds grow with the actor's scale, its height, and its speed
        /// multiplier; worn weight then slows a run, but never below the walk.
        func speed(of gait: LocomotionGait) -> Float {
            let speeds = owner.movementSpeeds.speeds
            let walk = speeds?.forwardWalk ?? owner.configuration.walkSpeed.value
            let base = switch gait {
            case .swim: owner.configuration.swimSpeed.value
            case .run: speeds?.forwardRun ?? owner.configuration.runSpeed.value
            case .sprint: max(
                    owner.configuration.sprintSpeed.value, speeds?.forwardRun ?? 0
                )
            case .sneak: owner.configuration.sneakSpeed.value
            case .walk: walk
            }
            let factor = size * owner.movementSpeeds.multiplier
            guard gait == .run || gait == .sprint else { return base * factor }
            return owner.movementSpeeds.run(base * factor, walk: walk * factor)
        }

        /// The highest speed a weak current gives this walker.
        func currentSpeedLimit(isSwimming: Bool, gait: LocomotionGait) -> Float {
            owner.configuration.forwardRunSpeed(
                isSwimming: isSwimming, isSneaking: gait == .sneak,
                speeds: owner.movementSpeeds, scale: size
            )
        }

        /// The movement type's rotate in place speeds, blended as the speed is; a swim, or an
        /// actor without speeds, keeps the default rate.
        func movingTurnRate(gait: LocomotionGait) -> Float {
            guard
                !owner.isSwimming,
                let speeds = owner.movementSpeeds.speeds else { return owner.turnRate }
            if owner.isCombat, speeds.rotateInPlaceRun > 0 {
                return speeds.combatTurnRate
            }
            if let share = owner.walkRunBlend, share < 0 {
                return speeds.rotateInPlaceWalk * max(1 + share, 0)
            }
            let running = gait == .run || gait == .sprint
            let blend = owner.walkRunBlend ?? (running ? 1 : 0)
            let rate = speeds.turnRate(walkRunBlend: owner.movementSpeeds.canRun ? blend : 0)
            return rate > 0 && rate.isFinite ? rate : owner.turnRate
        }

        func swimSurface(_ water: WaterReading?) -> Float? {
            guard let surface = water?.surface, surface.isFinite else { return nil }
            let body = owner.movementSpeeds.swimBody
            let contact = SwimContact(
                submersion: submersion(under: surface),
                wasSwimming: body == .waterWalker
                    ? owner.controller.isCarriedByWater : owner.isSwimming,
                hasGroundBelow: owner.controller.isGrounded,
                riseSpeed: owner.controller.verticalVelocity
            )
            return SwimRule.swims(contact, body: body) ? surface : nil
        }

        /// Whether the actor swims against `surface` with a swim animation.
        func playsSwim(against surface: Float?) -> Bool {
            guard let surface else { return false }
            return SwimRule.playsSwim(
                submersion: submersion(under: surface), body: owner.movementSpeeds.swimBody
            )
        }

        private func submersion(under surface: Float) -> Float {
            SwimRule.submersion(
                surface: surface, feetHeight: owner.controller.feetPosition.z,
                bodyHeight: owner.capsule.height
            )
        }
    }
}

/// The turn in place at the start of each new path: a walker 15 degrees or more off its way,
/// or more than 5 when it stands on a navmesh path, turns without moving until within 5.
nonisolated enum NPCStartTurn: Equatable, Sendable {
    case unchecked
    case turning
    case done

    static let startAngle: Float = 15 * .pi / 180
    static let doneAngle: Float = 5 * .pi / 180
    /// At or below this speed a navmesh walker counts as standing.
    static let standingSpeed: Float = 5

    /// True while the walker must stand and turn this step. Within 5 degrees counts as done.
    mutating func holds(yaw: Float, toward target: Float, startAngle: Float = startAngle) -> Bool {
        let off = abs(remainder(target - yaw, 2 * .pi))
        let isDone = switch self {
        case .done: true
        case .unchecked: startAngle > Self.doneAngle ? off < startAngle : off <= Self.doneAngle
        case .turning: off <= Self.doneAngle
        }
        self = isDone ? .done : .turning
        return !isDone
    }
}
