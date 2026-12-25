// A ridden dragon: the rider does not steer it, but locks or switches a target, orders
// the attack, and orders the landing. The orders live in `RiddenDragonOrders`; the
// flight in the mount drive. See docs/skyrim/world/dragon-riding.md.

import Foundation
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
            (input.jump, input.jumpHeld), isToggle: lockIsToggle
        ) { world?.lockCandidates() ?? [] }
        dragonOrders.landTimer = max(0, dragonOrders.landTimer - input.dt)
        var commands = advanceTravel(drive, deltaTime: input.dt)
        let mayFight = dragonOrders.travel == nil && world?.riddenMountMayStartCombat() == true
        if let last = dragonOrders.lastSneak, last != input.sneak {
            commands += orderAttack(drive, mayFight: mayFight)
        }
        dragonOrders.lastSneak = input.sneak
        if let locked = dragonOrders.lockedTarget, world?.livingActorFeet(locked) == nil {
            // A fight goes on to the next enemy, as the combat group's own target choice.
            if dragonOrders.isAttacking, mayFight, let enemy = world?.enemyCandidates().first {
                dragonOrders.startFight(with: enemy)
            } else {
                dragonOrders.passLock { world?.livingActorFeet($0) != nil }
            }
        }
        if mayFight, dragonOrders.lockedTarget == nil, let enemy = world?.enemyCandidates().first {
            dragonOrders.startFight(with: enemy)
        }
        let target = dragonOrders.lockedTarget.flatMap { world?.livingActorFeet($0) }
        let home = dragonOrders.home ?? drive.transform.feet
        let step = drive.fly(
            toward: dragonOrders.goal(home: home, target: target), deltaTime: input.dt,
            world: stepWorld
        )
        let pose = drive.transform
        commands += [
            .steerMount(drive.mount, feet: pose.feet, yaw: pose.yaw, tilt: nil),
            .reportMountEvents(drive.mount, step.graph)
        ]
        // The landing is the start of the dismount, so its place is not tested again.
        if step.flight.contains(.landed), dragonOrders.landingRequested {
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
        let breath = dragonOrders.advanceBreath(
            from: (pose.feet, pose.yaw), at: target, fired: fired, deltaTime: input.dt
        )
        switch breath {
        case .inhale: drive.raiseGraphEvent(DragonFlightGraphNames.breathStart)
        case .exhale: drive.raiseGraphEvent(DragonFlightGraphNames.breathRelease)
        case .fire:
            if let locked = dragonOrders.lockedTarget {
                commands.append(.dragonBreath(drive.mount, at: locked))
            }
        case nil: break
        }
        return commands
    }

    /// The attack order (a sneak change). It ends a fast travel. Turning the attack on
    /// asks the start-combat check: the dragon accepts the target, or rejects it.
    private func orderAttack(_ drive: PlayerMountDrive, mayFight: Bool) -> [MountCommand] {
        let travelling = dragonOrders.travel != nil
        dragonOrders.travel = nil
        guard !dragonOrders.isAttacking else {
            _ = dragonOrders.toggleAttack()
            return []
        }
        guard dragonOrders.lockedTarget != nil else { return [] }
        let fights = mayFight || world?.riddenMountMayStartCombat() == true
        guard fights else { return [.sayLine(drive.mount, RiddenDragonLine.rejectTarget)] }
        // A target accepted during a trip calls a landing off silently.
        if travelling {
            dragonOrders.landingRequested = false
        }
        _ = dragonOrders.toggleAttack()
        return [.sayLine(drive.mount, RiddenDragonLine.acceptTarget)]
    }

    /// One step of a fast travel. Resetting the dragon's AI ends its fight; the arrival
    /// leaves it circling the destination.
    private func advanceTravel(_ drive: PlayerMountDrive, deltaTime: Float) -> [MountCommand] {
        guard var travel = dragonOrders.travel else { return [] }
        let result = travel.step(deltaTime: deltaTime, reads: travelReads(drive))
        dragonOrders.travel = travel
        switch result {
        case .going:
            return []
        case .resetAI:
            dragonOrders.unlock()
            dragonOrders.landingRequested = false
            return [.endMountCombat(drive.mount)]
        case .arrived:
            // The end of a trip calls a landing off silently.
            dragonOrders.travel = nil
            dragonOrders.landingRequested = false
            dragonOrders.home = travel.destination
            return [.sayLine(drive.mount, RiddenDragonLine.destinationReached)]
        }
    }

    private func travelReads(_ drive: PlayerMountDrive) -> RiddenTravelReads {
        world?.riddenTravelReads()
            ?? RiddenTravelReads(player: drive.transform.feet, waitMarker: nil, queuedLoads: 0)
    }

    /// A world-map fast travel while riding a dragon in the air: the dragon flies there.
    /// - Returns: false when the player rides no flying dragon, so the teleport runs.
    public func flyToMarker(_ destination: SIMD3<Float>) -> Bool {
        guard
            let drive, drive.kind == .dragon, phase == .riding,
            drive.flight?.phase.isFlying == true
        else { return false }
        dragonOrders.travel = RiddenDragonTravel(
            destination: destination, home: dragonOrders.home ?? drive.transform.feet,
            reads: travelReads(drive)
        )
        return true
    }

    /// Switch Target, the hotkeys 1 (back) and 2 (forward) while a dragon flies.
    /// - Returns: false when the player rides no dragon, so the hotkey uses its favourite.
    public func switchDragonTarget(forward: Bool) -> Bool {
        guard let drive, drive.kind == .dragon, phase == .riding else { return false }
        _ = dragonOrders.switchTarget(among: world?.switchCandidates() ?? [], forward: forward)
        return true
    }

    /// The land order, or calling it off. Both wait while the land timer runs, and only
    /// calling it off starts the timer. A dragon in its approach clip lands anyway.
    func orderLanding(_ drive: PlayerMountDrive) -> [MountCommand] {
        guard dragonOrders.landTimer == 0 else { return [] }
        guard dragonOrders.landingRequested else {
            guard drive.flight?.phase.isFlying == true else { return [] }
            guard world?.allowsFlyingMountLandingRequests() ?? true else {
                return [.notify(settings.cannotLandMessage)]
            }
            guard hasRoomToGetOff(drive) else { return [.refuseDismount] }
            dragonOrders.landingRequested = true
            dragonOrders.travel = nil
            return [
                .notify(settings.landingMessage), .sayLine(drive.mount, RiddenDragonLine.land)
            ]
        }
        guard drive.flight?.isApproaching != true else { return [] }
        dragonOrders.landingRequested = false
        dragonOrders.landTimer = RiddenDragonOrders.landTimerSeconds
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
