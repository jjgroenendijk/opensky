// A ridden dragon: the rider does not steer it, but locks or switches a target, orders
// the attack, and orders the landing. The orders live in `RiddenDragonOrders`; the
// flight in the mount drive. See docs/skyrim/world/dragon-riding.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyWorldInterface
import simd

extension MountCoordinator {
    /// One step of a seated rider on a dragon: jump locks, a sneak change attacks, and
    /// the dragon flies to what the orders ask.
    func advanceDragon(
        _ drive: PlayerMountDrive, input: CameraInput, world stepWorld: MountStepWorld
    ) -> [MountCommand] {
        let foundCandidate = dragonOrders.takeLockButton(
            (input.jump, input.jumpHeld), isToggle: lockIsToggle, isValid: canLock
        ) { world?.lockCandidates() ?? [] }
        dragonOrders.landTimer = max(0, dragonOrders.landTimer - input.dt)
        var commands: [MountCommand] = []
        if let last = dragonOrders.lastSneak, last != input.sneak {
            commands += orderAttack(drive)
        }
        dragonOrders.lastSneak = input.sneak
        commands += advanceTravel(drive, deltaTime: input.dt)
        chooseTarget()
        let target = dragonOrders.lockedTarget.flatMap { world?.livingActorFeet($0) }
        let step = flyDragon(drive, target: target, deltaTime: input.dt, world: stepWorld)
        let pose = drive.transform
        commands += [
            .steerMount(drive.mount, feet: pose.feet, yaw: pose.yaw, tilt: nil),
            .reportMountEvents(drive.mount, step.graph)
        ]
        // The landing is the start of the dismount, so its place is not tested again.
        if step.flight.contains(.landed), dragonOrders.isLanding {
            return commands + beginDismount(drive)
        }
        if !foundCandidate {
            commands += [
                .notify(settings.noLockTargetMessage),
                .sayLine(drive.mount, RiddenDragonLine.noTarget)
            ]
        }
        let fired = step.graph.contains {
            world?.mountEngineEvent($0, from: drive.mount)?
                .caseInsensitiveCompare(DragonFlightGraphNames.breathFire) == .orderedSame
        }
        return commands + breathe(drive, at: target, fired: fired, deltaTime: input.dt)
    }

    /// Flies one step. A new course plans a new path, and each lap round the orbit marker
    /// draws the radius of the next one.
    private func flyDragon(
        _ drive: PlayerMountDrive, target: SIMD3<Float>?, deltaTime: Float,
        world stepWorld: MountStepWorld
    ) -> (graph: [String], flight: [DragonFlightEvent]) {
        let course = dragonOrders.course
        if dragonOrders.lastCourse != course {
            dragonOrders.lastCourse = course
            drive.startNewFlightPath()
        }
        drive.flightSettings.isWalkGait = course != .attack
        let goal = dragonOrders.goal(orbitMarker: drive.transform.feet, target: target)
        let reads = travelReads(drive)
        let limit = dragonOrders.isPinned(reads) ? reads.speedCap : nil
        let step = drive.fly(
            toward: goal, deltaTime: deltaTime, world: stepWorld, speedLimit: limit
        )
        if drive.flight?.hasFlownLap == true {
            drawCircleRadius()
        }
        return step
    }

    func drawCircleRadius() {
        let radii = RiddenDragonOrders.circleRadii
        dragonOrders.circleRadius = radii.lowerBound
            + dragonRandom.unitFloat() * (radii.upperBound - radii.lowerBound)
    }

    /// A dead target passes the lock on. The dragon fights an enemy on its own, and a fight goes
    /// on to the next enemy, as the combat group's own target choice.
    private func chooseTarget() {
        let mayFight = !dragonOrders.travel.isFlightMarked && !dragonOrders.isLanding
            && world?.riddenMountMayStartCombat() == true
        if let locked = dragonOrders.lockedTarget, !canLock(locked) {
            if dragonOrders.isAttacking, mayFight, let enemy = world?.enemyCandidates().first {
                dragonOrders.startFight(with: enemy)
            } else {
                dragonOrders.passLock(isValid: canLock)
            }
        }
        if mayFight, dragonOrders.lockedTarget == nil, let enemy = world?.enemyCandidates().first {
            dragonOrders.startFight(with: enemy)
        }
    }

    private func canLock(_ key: ReferenceKey) -> Bool {
        world?.canLock(key) == true
    }

    private func breathe(
        _ drive: PlayerMountDrive, at target: SIMD3<Float>?, fired: Bool, deltaTime: Float
    ) -> [MountCommand] {
        let pose = drive.transform
        let breath = dragonOrders.advanceBreath(
            from: (pose.feet, pose.yaw), at: target, fired: fired, deltaTime: deltaTime
        )
        switch breath {
        case .inhale: drive.raiseGraphEvent(DragonFlightGraphNames.breathStart)
        case .exhale: drive.raiseGraphEvent(DragonFlightGraphNames.breathRelease)
        case .fire:
            if let locked = dragonOrders.lockedTarget {
                return [.dragonBreath(drive.mount, at: locked)]
            }
        case nil: break
        }
        return []
    }

    /// The attack order (a sneak change). Turning the attack on ends a flight and asks the
    /// start-combat check: the dragon accepts the target, or rejects it.
    private func orderAttack(_ drive: PlayerMountDrive) -> [MountCommand] {
        guard !dragonOrders.isAttacking else {
            _ = dragonOrders.toggleAttack()
            return []
        }
        guard dragonOrders.lockedTarget != nil else { return [] }
        dragonOrders.travel.clearFlight()
        guard !dragonOrders.isLanding, world?.riddenMountMayStartCombat() == true else {
            return [.sayLine(drive.mount, RiddenDragonLine.rejectTarget)]
        }
        _ = dragonOrders.toggleAttack()
        return [.sayLine(drive.mount, RiddenDragonLine.acceptTarget)]
    }

    /// Moves the travel point, carries out the order that waited, and gives the orders the
    /// game gives by itself.
    private func advanceTravel(_ drive: PlayerMountDrive, deltaTime: Float) -> [MountCommand] {
        let reads = travelReads(drive)
        let centre = dragonOrders.orbitMarker ?? drive.transform.feet
        let isLoaded = world?.isCellLoaded(at: centre) ?? true
        let goal = travelGoal(drive, reads: reads, loadedCentre: isLoaded ? centre : nil)
        let order = dragonOrders.travel.step(
            deltaTime: max(deltaTime, 0), reads: reads, goal: goal
        )
        if order == .land {
            return carryOutLanding(drive)
        }
        guard
            drive.flight?.phase == .cruising, !dragonOrders.isLanding,
            dragonOrders.travel.waiting == nil
        else { return [] }
        if dragonOrders.travel.isFlightMarked {
            if isLoaded, !dragonOrders.isAttacking {
                dragonOrders.travel.endFlight(at: centre)
            }
            return []
        }
        if !isLoaded, !dragonOrders.isAttacking {
            dragonOrders.travel.give(.flight, player: reads.player)
            return []
        }
        let distance = RiddenDragonTravel.flatDistance(reads.player, dragonOrders.travel.point)
        guard
            distance > RiddenDragonTravel.returnDistance,
            !dragonOrders.isAttacking || isTargetFlying
        else { return [] }
        dragonOrders.travel.give(.returnToPoint, player: reads.player)
        return endCombat(drive)
    }

    /// Where the travel point goes without an order
    /// (docs/skyrim/world/dragon-riding.md#waiting-orders-and-the-travel-point).
    private func travelGoal(
        _ drive: PlayerMountDrive, reads: RiddenTravelReads, loadedCentre: SIMD3<Float>?
    ) -> RiddenTravelGoal {
        guard !dragonOrders.isPinned(reads) else { return .pinned }
        guard drive.flight?.phase.isFlying == true else { return .toward(reads.player) }
        switch dragonOrders.course {
        case .circle: return .toward(loadedCentre ?? reads.player)
        case .attack where !isTargetFlying:
            let target = dragonOrders.lockedTarget.flatMap { world?.livingActorFeet($0) }
            return .toward(target ?? reads.player)
        // Read only in the step that carries the order out: the dragon flies to the marker.
        case .patrol: return .pinned
        case .attack, .flight, .landing: return .toward(reads.player)
        }
    }

    private var isTargetFlying: Bool {
        dragonOrders.lockedTarget.map { world?.isActorFlying($0) == true } ?? false
    }

    private func endCombat(_ drive: PlayerMountDrive) -> [MountCommand] {
        guard dragonOrders.isAttacking else { return [] }
        dragonOrders.stopAttack()
        return [.endMountCombat(drive.mount)]
    }

    /// The place beside the dragon in the air is tested now, and not at the landing.
    private func carryOutLanding(_ drive: PlayerMountDrive) -> [MountCommand] {
        guard drive.flight?.phase.isFlying == true else { return [] }
        guard hasRoomToGetOff(drive) else { return [.refuseDismount] }
        dragonOrders.isLanding = true
        return endCombat(drive)
    }

    private func travelReads(_ drive: PlayerMountDrive) -> RiddenTravelReads {
        world?.riddenTravelReads()
            ?? RiddenTravelReads(player: drive.transform.feet, queuedLoads: 0, isInjured: false)
    }

    /// Switch Target, the hotkeys 1 (back) and 2 (forward) while a dragon flies.
    /// - Returns: false when the player rides no dragon, so the hotkey uses its favourite.
    public func switchDragonTarget(forward: Bool) -> Bool {
        guard let drive, drive.kind == .dragon, phase == .riding else { return false }
        _ = dragonOrders.switchTarget(forward: forward, isValid: canLock)
        return true
    }

    /// The land order, or calling it off. Both are ignored while the land timer runs, and only
    /// calling it off starts the timer. A dragon in its approach clip lands anyway.
    func orderLanding(_ drive: PlayerMountDrive) -> [MountCommand] {
        guard dragonOrders.landTimer == 0 else { return [] }
        let player = travelReads(drive).player
        guard dragonOrders.landingRequested else {
            guard drive.flight?.phase.isFlying == true else { return [] }
            guard world?.allowsFlyingMountLandingRequests() ?? true else {
                return [.notify(settings.cannotLandMessage)]
            }
            dragonOrders.travel.give(.land, player: player)
            return [
                .notify(settings.landingMessage), .sayLine(drive.mount, RiddenDragonLine.land)
            ] + endCombat(drive)
        }
        guard drive.flight?.isApproaching != true else { return [] }
        dragonOrders.isLanding = false
        dragonOrders.landTimer = RiddenDragonOrders.landTimerSeconds
        // The dragon flies on by itself, round the ground under it.
        let feet = drive.transform.feet
        dragonOrders.orbitMarker = SIMD3(feet.x, feet.y, drive.flight?.lastGround ?? feet.z)
        dragonOrders.travel.clear()
        dragonOrders.travel.give(.flight, player: player)
        return [
            .notify(settings.cancelLandingMessage),
            .sayLine(drive.mount, RiddenDragonLine.cancelLand)
        ]
    }
}

extension MountCoordinator {
    /// A forced order for the ridden dragon, as agent control sends it: any landing order
    /// asks for the rider's landing, take-off calls it off so the dragon flies again.
    public func orderDragon(_ order: DragonFlightOrder) -> [MountCommand] {
        guard let drive, drive.kind == .dragon, phase == .riding else { return [] }
        let wantsLanding = order != .takeOff
        guard dragonOrders.landingRequested != wantsLanding else { return [] }
        return orderLanding(drive)
    }
}
