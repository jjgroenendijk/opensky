// What a package's procedures ask for: walks, seats, stops, and acts the world
// answers. See docs/skyrim/ai/package-schedules.md.

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState

extension PackageCoordinator {
    /// The game runs up to 20 steps of a tree in one update
    /// (docs/skyrim/ai/package-schedules.md#travel-arrival).
    static let maxStepDepth = 20

    /// Feeds one event to one running procedure. A procedure that ends moves the tree on.
    /// A result deeper than `maxStepDepth` waits for the next tick.
    func step(_ actor: ReferenceKey, with event: PackageProcedureEvent, leaf: Int) {
        let depth = stepDepth[actor, default: 0]
        guard depth < Self.maxStepDepth else {
            heldSteps[actor, default: []].append((event, leaf))
            return
        }
        guard let before = executions[actor]?.isDone, var session = session(for: actor) else {
            return
        }
        stepDepth[actor] = depth + 1
        defer { stepDepth[actor] = depth == 0 ? nil : depth }
        // Most events move nothing, so they run in place: a copy costs the whole tree state.
        let movesOn = executions[actor]?.runner.take(event, leaf: leaf) ?? false
        let commands = movesOn
            ? changeTree(of: actor) { $0.moveOn(from: leaf, host: &session) }
            : executions[actor]?.runner.drain() ?? []
        apply(commands, actor: actor, endedBefore: before)
    }

    /// Senses then ticks every running procedure of the actor, in node order.
    func tick(_ actor: ReferenceKey, by delta: Float) {
        CommandSteps(host: self).tick(actor, by: delta)
    }

    func apply(_ commands: [PackageTreeCommand], actor: ReferenceKey, endedBefore: Bool) {
        CommandSteps(host: self).apply(commands, actor: actor, endedBefore: endedBefore)
    }

    /// Turns an actor at its seat to the seat's heading, and seats it once the turn left
    /// is inside the furniture angle. The entry clip starts with the seating.
    func turnToSeat(_ actor: ReferenceKey) {
        CommandSteps(host: self).turnToSeat(actor)
    }

    /// A walk to a seat that gave up inside the furniture radius has arrived.
    func reachedFurniture(_ actor: ReferenceKey) -> Bool {
        CommandSteps(host: self).reachedFurniture(actor)
    }

    /// A sandboxing actor that holds an idle marker uses it as its next activity.
    func arrivesAtIdleMarker(_ actor: ReferenceKey, leaf: Int) -> Bool {
        executions[actor]?.takesIdleMarkers(leaf) == true
            && world?.packageActorHoldsIdleMarker(actor) == true
    }
}

extension PackageCoordinator {
    /// Runs the package commands of one actor.
    struct CommandSteps {
        let host: PackageCoordinator

        func tick(_ actor: ReferenceKey, by delta: Float) {
            let world = host.world
            for held in host.heldSteps.removeValue(forKey: actor) ?? [] {
                host.step(actor, with: held.event, leaf: held.leaf)
            }
            host.turnToSeat(actor)
            guard
                let execution = host.executions[actor], let session = host.session(for: actor)
            else { return }
            let hours = world?.packageClock.map { $0.totalGameSeconds / GameClock.secondsPerHour }
            for leaf in execution.runner.runningNodes {
                if let pursuing = host.executions[actor]?.pursuingLeaf, pursuing != leaf {
                    continue
                }
                noteSpace(of: actor, leaf: leaf)
                let machine = host.executions[actor]?.runner.running[leaf]?.machine
                if let machine, let senses = senses(of: machine, actor: actor, session: session) {
                    host.step(actor, with: .sensed(senses), leaf: leaf)
                }
                if let machine {
                    followPlace(of: machine, actor: actor, leaf: leaf)
                }
                followTarget(of: machine, actor: actor, leaf: leaf)
                if
                    let live = host.executions[actor]?.runner.running[leaf]?.machine,
                    let feet = world?.packageActorPosition(actor), live.hasReachedArea(feet)
                {
                    host.step(actor, with: .arrived, leaf: leaf)
                }
                if let point = machine?.facingPoint, faces(point, actor: actor) {
                    host.step(actor, with: .faced, leaf: leaf)
                }
                if machine?.awaitsSeat == true {
                    hearOfSeat(actor, leaf: leaf)
                }
                let live = host.executions[actor]?.runner.running[leaf]?.machine
                if machine?.isSandbox == true || live?.isBlocked == true, let hours {
                    let feet = world?.packageActorPosition(actor)
                    host.step(actor, with: .clock(hours: hours, feet: feet), leaf: leaf)
                }
                if
                    let place = host.executions[actor]?.runner.running[leaf]?.machine.placeLeft,
                    let hold = world?.packagePlaceLeft(place, by: actor)
                {
                    host.step(actor, with: .placeLeft(hold), leaf: leaf)
                }
                // The idle runtime can give a marker after the walk ended.
                if
                    host.executions[actor]?.runner.running[leaf]?.machine.isWandering == true,
                    host.arrivesAtIdleMarker(actor, leaf: leaf)
                {
                    host.step(actor, with: .arrivedAtIdleMarker, leaf: leaf)
                }
                repeatLastStep(of: actor, leaf: leaf)
                host.step(actor, with: .tick(delta), leaf: leaf)
            }
        }

        /// The actor sits now, or something took it off before it did.
        private func hearOfSeat(_ actor: ReferenceKey, leaf: Int) {
            guard let world = host.world else { return }
            if world.packageActorIsSeated(actor) {
                host.step(actor, with: .seated, leaf: leaf)
            } else if
                host.seatTurns[actor] == nil, world.packageActorSeat(actor) == nil,
                !world.packageActorFlies(actor),
                let seat = host.executions[actor]?.seat(of: leaf)
            {
                let hold = world.packagePlaceLeft(.seat(seat), by: actor)
                host.step(actor, with: .seatLeft(hold), leaf: leaf)
            }
        }

        /// A step that succeeded and stays is tested against where its actor is now.
        private func repeatLastStep(of actor: ReferenceKey, leaf: Int) {
            guard
                let world = host.world, let execution = host.executions[actor],
                execution.runner.running[leaf]?.machine.isRepeated == true,
                let feet = world.packageActorPosition(actor)
            else { return }
            let sits = host.seatTurns[actor] != nil
                || world.packageActorSeat(actor) == execution.seat(of: leaf)
            host.step(actor, with: .repeated(feet: feet, sits: sits), leaf: leaf)
        }

        /// Whether the actor stands in the space of what the procedure walks to.
        private func noteSpace(of actor: ReferenceKey, leaf: Int) {
            guard
                let world = host.world,
                let machine = host.executions[actor]?.runner.running[leaf]?.machine
            else { return }
            let goal = machine.followedTarget ?? machine.placeReference?.key
            let isSetupPlace = machine.followedTarget == nil && machine.place.reference == nil
            let space = goal.flatMap(world.packageActorSpace)
                ?? (isSetupPlace ? machine.setup.placeSpace : nil)
            let isElsewhere = !SceneSpace.match(space, world.packageActorSpace(actor))
            guard machine.place.isElsewhere != isElsewhere else { return }
            host.executions[actor]?.runner.running[leaf]?.machine.place.isElsewhere = isElsewhere
        }

        private func followTarget(
            of machine: PackageProcedureMachine?, actor: ReferenceKey, leaf: Int
        ) {
            guard
                let target = machine?.followedTarget,
                let point = host.world?.packageActorPosition(target)
            else { return }
            host.step(actor, with: .targetMoved(point), leaf: leaf)
        }

        /// Turns the actor to the target of its Activate; true once it faces it.
        private func faces(_ point: SIMD3<Float>, actor: ReferenceKey) -> Bool {
            guard let world = host.world, let feet = world.packageActorPosition(actor)
            else { return true }
            let tolerance = PackageProcedureMachine.activateFacing
            let left = world.turnPackageActor(
                actor, toHeading: atan2f(point.x - feet.x, point.y - feet.y), within: tolerance
            )
            return left.map { abs($0) <= tolerance } ?? true
        }

        /// Tells the procedure where the reference of its place stands now.
        private func followPlace(
            of machine: PackageProcedureMachine, actor: ReferenceKey, leaf: Int
        ) {
            guard
                let world = host.world, let reference = machine.placeReference,
                let feet = world.packageActorPosition(actor)
            else { return }
            let live = world.packageActorPosition(reference.key)
            guard let point = live ?? unloadedPlace(of: machine, actor: actor) else {
                host.step(actor, with: .placeLost, leaf: leaf)
                return
            }
            guard machine.needsPlace(point) else { return }
            host.step(actor, with: .placed(point, actor: feet), leaf: leaf)
        }

        private func senses(
            of machine: PackageProcedureMachine, actor: ReferenceKey, session: PackageTreeSession
        ) -> PackageSenses? {
            if machine.kind == .guardArea {
                return guardSenses(of: actor, machine: machine, session: session)
            }
            if machine.kind == .keepAnEyeOn {
                return watchSenses(of: actor, machine: machine)
            }
            if machine.kind == .flightGrab {
                return grabSenses(of: actor, machine: machine)
            }
            guard
                machine.watchesTarget, let watched = machine.setup.watched,
                var senses = session.senses(watching: watched)
            else { return nil }
            if machine.follows {
                senses.fellows = host.fellowFollowers(of: watched, excluding: actor)
                senses.followerSpacing = host.settings.follow.spaceBetweenFollowers
            }
            return senses
        }

        /// The place whose reference is not loaded. A linked reference is read again from
        /// the link, and nil means it is gone. Any other place stays where it was.
        func unloadedPlace(
            of machine: PackageProcedureMachine, actor: ReferenceKey
        ) -> SIMD3<Float>? {
            guard machine.place.reference == nil, let link = machine.setup.linkedPlace
            else { return machine.center }
            return host.world?.packagePlace(
                of: link, actor: actor, aliasQuest: host.runtime?.holdingQuest(for: actor)
            )?.point
        }

        func apply(_ commands: [PackageTreeCommand], actor: ReferenceKey, endedBefore: Bool) {
            let world = host.world
            host.reportEnd(of: actor, endedBefore: endedBefore)
            endWeaponUse(of: actor)
            dropPursuit(of: actor)
            for tagged in commands {
                switch tagged.command {
                case .sit:
                    beginSeat(actor, leaf: tagged.leaf)
                case let .act(action):
                    if case let .useWeapon(use) = action {
                        host.weaponUses[actor] = use
                    }
                    let result = world?.packageAction(action, actor: actor) ?? .failed
                    host.step(actor, with: .acted(result), leaf: tagged.leaf)
                case let .playActivate(target):
                    world?.packageActorPlaysActivate(actor, at: target)
                case let .endActivity(activity):
                    if PackageProcedureMachine.isSeatActivity(activity) {
                        host.seatTurns[actor] = nil
                        let seat = host.executions[actor]?.seat
                        host.executions[actor]?.seat = nil
                        world?.unseatPackageActor(actor, from: seat)
                    }
                    world?.packageSandboxActivityEnded(activity, actor: actor)
                case .seekActivities, .seekNextPlace, .reserveSeat:
                    answerSandbox(tagged, actor: actor)
                case .pursue, .endPursuit:
                    answerPursuit(tagged, actor: actor)
                case .eat, .takeFood:
                    answerMeal(tagged, actor: actor)
                case .move, .moveAlong, .stop, .turn, .face, .pace:
                    applyMovement(tagged, actor: actor)
                }
            }
        }

        /// The world puts an end to an attack whose procedure is gone, whatever stopped it.
        private func endWeaponUse(of actor: ReferenceKey) {
            let runs = host.executions[actor]?.runner.running.values
                .contains { $0.leaf.kind == .useWeapon } == true
            guard !runs, let use = host.weaponUses.removeValue(forKey: actor) else { return }
            _ = host.world?.packageAction(.endWeaponUse(use), actor: actor)
        }

        private func beginSeat(_ actor: ReferenceKey, leaf: Int) {
            guard let seat = host.executions[actor]?.seat(of: leaf) else { return }
            host.executions[actor]?.seat = seat
            // A kept seat: a turn to the seat's heading would stand the graph up.
            guard host.world?.packageActorSeat(actor) != seat else { return }
            if host.instantEntries.actors.contains(actor) {
                host.world?.seatPackageActor(actor, in: seat, instantly: true)
                return
            }
            host.seatTurns[actor] = seat
            host.turnToSeat(actor)
        }

        func turnToSeat(_ actor: ReferenceKey) {
            let settings = host.settings
            let world = host.world
            guard let seat = host.seatTurns[actor] else { return }
            let arrival = settings.furnitureArrival
            let entry = host.movement.entry(of: actor, into: seat)
            let remaining = world?.turnPackageActor(
                actor, toHeading: entry?.pose.heading ?? seat.seat.heading,
                within: arrival.angleToleranceRadians
            )
            guard FurnitureArrival.mayEnter(remainingTurn: remaining, settings: arrival)
            else { return }
            host.seatTurns[actor] = nil
            world?.seatPackageActor(actor, in: seat, instantly: false)
        }

        func reachedFurniture(_ actor: ReferenceKey) -> Bool {
            let settings = host.settings
            let world = host.world
            guard
                let execution = host.executions[actor], let leaf = execution.runner.mover,
                let seat = execution.seat(of: leaf), let feet = world?.packageActorPosition(actor)
            else { return false }
            if let entry = host.movement.entry(of: actor, into: seat) {
                return FurnitureArrival.hasArrived(feet: feet, at: entry)
            }
            return FurnitureArrival.hasArrived(
                feet: feet, seat: seat.seat,
                askedRadius: execution.runner.running[leaf]?.setup.setup.radius ?? 0,
                settings: settings.furnitureArrival
            )
        }
    }
}

// MARK: - Movement, meals, and sandboxes

extension PackageCoordinator.CommandSteps {
    fileprivate func applyMovement(_ tagged: PackageTreeCommand, actor: ReferenceKey) {
        let movement = host.movement
        let world = host.world
        switch tagged.command {
        case let .move(point):
            // The idle runtime walks a sandboxing actor to its marker, so the
            // sandbox's own walk counts as done.
            if host.arrivesAtIdleMarker(actor, leaf: tagged.leaf) {
                host.step(actor, with: .arrivedAtIdleMarker, leaf: tagged.leaf)
            } else {
                movement.endPace(of: actor, besides: tagged.leaf)
                host.requestMove(actor, along: [point])
            }
        case let .moveAlong(points):
            movement.endPace(of: actor, besides: tagged.leaf)
            host.requestMove(actor, along: points)
        case .stop:
            movement.endWalk(of: actor)
            world?.stopPackageActor(host.mounts[actor] ?? actor)
        case let .turn(heading):
            movement.endWalk(of: actor)
            world?.stopPackageActor(actor)
            turn(actor, toHeading: heading)
        case let .face(heading):
            turn(actor, toHeading: heading)
        case let .pace(gait):
            movement.paces[actor] = gait.map { PackagePace(gait: $0, leaf: tagged.leaf) }
        default: break
        }
    }

    /// A rider does not turn at its place, and its mount does not either.
    private func turn(_ actor: ReferenceKey, toHeading heading: Float) {
        guard host.mounts[actor] == nil else { return }
        _ = host.world?.turnPackageActor(
            actor, toHeading: heading, within: PackageProcedureMachine.endHeadingTolerance
        )
    }

    fileprivate func answerMeal(_ tagged: PackageTreeCommand, actor: ReferenceKey) {
        let world = host.world
        if case let .eat(meal) = tagged.command {
            switch world?.packageActorEats(actor, meal) {
            case .noFood?: host.step(actor, with: .noFood, leaf: tagged.leaf)
            case .plays?: host.step(actor, with: .eats, leaf: tagged.leaf)
            case .waits?, nil: break
            }
        }
        if case let .takeFood(food) = tagged.command {
            switch world?.packageActorTakesFood(actor, food) {
            case .noFood?: host.step(actor, with: .noFood, leaf: tagged.leaf)
            case let .took(item)?: host.step(actor, with: .foodTaken(item), leaf: tagged.leaf)
            case .notYet?, nil: break
            }
        }
    }

    fileprivate func answerSandbox(_ tagged: PackageTreeCommand, actor: ReferenceKey) {
        let world = host.world
        if case let .seekActivities(request) = tagged.command {
            let offers = world?.packageSandboxOffers(for: actor, in: request) ?? []
            host.step(actor, with: .activitiesOffered(offers), leaf: tagged.leaf)
        }
        if case let .seekNextPlace(reference) = tagged.command {
            let next = world?.packageNextPlace(after: reference)
            host.step(actor, with: .nextPlaceFound(next), leaf: tagged.leaf)
        }
        if case let .reserveSeat(furniture, index) = tagged.command {
            let resumes = host.executions[actor]?.runner.running[tagged.leaf]?.machine.sandbox
                .resumes
            // After a load, another free place of the furniture serves as well.
            let seat = world?.packageSandboxSeat(for: actor, in: furniture, index: index)
                ?? resumes?.seat.flatMap {
                    world?.packageSeat(in: furniture, actor: actor, animation: $0.animation)
                }
            host.step(actor, with: .seatOffered(seat), leaf: tagged.leaf)
        }
    }
}
