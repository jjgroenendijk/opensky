// A fighter looks for a better weapon, walks to it, and takes it
// (docs/skyrim/combat/weapon-pickup.md).

import OpenSkyActorsInterface
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyMagicInterface
public import OpenSkyPhysics
import simd

extension CombatLoopRuntime {
    struct WeaponPickups {
        let owner: CombatLoopRuntime
        let world: any CombatLoopWorld
        let actor: CombatActorObservation
        let target: MeleeTarget

        /// The fighter stands this much from what it takes, beside the two radii.
        static let nearEnough: Float = 48
        /// The path goes round this much more than the body of the target.
        static let targetMargin: Float = 256
        /// The path may lead this much further from the fighter than it looks.
        static let wayMargin: Float = 384
        /// The path ends when the fighter faces what it takes this well.
        static let facingTolerance: Float = 5 * .pi / 180
    }

    /// The weapon of `key` fell out of its hand.
    public func noteDisarm(of key: ReferenceKey) {
        pickups[key, default: CombatPickupState()].noteDisarm()
    }

    public func pickedUpItem(by key: ReferenceKey) -> CombatPickupReadout? {
        guard let run = pickups[key]?.run else { return nil }
        return CombatPickupReadout(
            reference: run.goal.reference, item: run.goal.item, stage: run.stage.name
        )
    }
}

extension CombatLoopRuntime.WeaponPickups {
    private var calls: any CombatPickupWorld {
        world.combatPickups
    }

    private var radius: Float {
        actor.capsule.radius * actor.scale
    }

    func advance() {
        var state = owner.pickups[actor.key] ?? CombatPickupState()
        state.sinceDisarm += CombatLoopRuntime.fixedStepSeconds
        if let run = state.run {
            advance(run, of: &state)
        } else {
            search(&state)
        }
        owner.pickups[actor.key] = state
    }

    // MARK: - The search

    private func search(_ state: inout CombatPickupState) {
        state.untilSearch -= CombatLoopRuntime.fixedStepSeconds
        guard state.untilSearch <= 0, let current = owner.weaponChoices[actor.key]?.bestPlainAttack
        else { return }
        guard let found = best(over: current, facts: facts(state)) else {
            state.untilSearch = CombatPickupState.retrySeconds
            return
        }
        var run = CombatPickupRun(CombatPickupGoal(found))
        run.searchDistance = facts(state).greatestDistance
        run.arrows = found.arrows.map(CombatPickupGoal.init)
        state.run = run
        advance(run, of: &state)
    }

    private func facts(_ state: CombatPickupState) -> WeaponSearchFacts {
        var facts = WeaponSearchFacts()
        facts.secondsSinceDisarm = state.sinceDisarm
        facts.holdsSomething = world.combatWeapon(of: actor.key).handType != .handToHand
            || world.combatLeftWeapon(of: actor.key) != nil
            || world.combatLeftHandItem(of: actor.key) != nil
        facts.targetDistance = simd_distance(actor.feet, target.feet)
        facts.targetIsUnreachable = owner
            .unreachableDistance(of: actor.key, toward: target.key) != nil
        facts.heldReach = CombatLoopRuntime.WeaponReadiness(owner: owner)
            .targetRange(of: actor.key, world: world) ?? 0
        return facts
    }

    private func best(over current: Float, facts: WeaponSearchFacts) -> CombatWeaponPlace? {
        guard
            facts.mayLook, owner.machines[actor.key]?.phase != .fleeing,
            calls.mayPickUp(actor.key)
        else { return nil }
        let area = owner.areaSphere(of: actor.key)
        let reach = facts.greatestDistance
        let candidates = calls.found(by: actor, within: reach, against: target.key)
            .filter { found in
                WeaponPickup.isInReach(
                    found.place.point, of: actor.feet, target: target.feet, within: reach
                ) && area?.holds(found.place.point) != false
                    && !(facts.targetIsUnreachable && found.isMelee)
            }
            .compactMap { found in
                score(of: found).map { (place: found.place, score: $0) }
            }
            .filter { WeaponPickup.isWorthIt($0.score, over: current) }
        return WeaponPickup.chosen(scores: candidates.map(\.score)) {
            calls.walkLength(
                of: actor.key, way(to: CombatPickupGoal(candidates[$0].place), within: reach)
            )
        }.map { candidates[$0].place }
    }

    /// The score without the terms for the distance and for an item in hand.
    private func score(of found: CombatFoundWeapon) -> Float? {
        let style = owner.styleTuning(of: actor.key) ?? .neutral
        let readiness = CombatLoopRuntime.WeaponReadiness(owner: owner)
        let entries: [CombatEquipmentEntry]
        switch found.gear {
        case let .weapon(weapon):
            entries = CombatEquipmentList.entries(
                of: CombatEquipmentFacts(weapons: [weapon]), style: style, flees: false,
                measures: CombatEquipmentMeasures(
                    reach: { readiness.reach(of: $0, actor: actor) },
                    shot: { readiness.range(of: $0, held: actor) }
                )
            )
        case let .staff(staff):
            guard WeaponPickup.hasCharge(found.place.charge, cost: staff.cost) else { return nil }
            entries = CombatMagicList.entries(of: staff, style: style)
        }
        return entries.filter { $0.itemClass == .attack }.map(\.score).max()
            .map { WeaponPickup.score($0, of: found) }
    }

    // MARK: - The pick-up

    private func advance(_ run: CombatPickupRun, of state: inout CombatPickupState) {
        let step = CombatLoopRuntime.fixedStepSeconds
        switch run.stage {
        case .start:
            start(run, of: &state)
        case .walk:
            walk(run, of: &state)
        case .arrival:
            arrive(run, of: &state)
        case .putAway:
            guard calls.isThere(run.goal) else { return fail(&state) }
            if isAway {
                state.run?.stage = .pause(CombatPickupState.pauseSeconds)
            }
        case let .pause(left):
            state.run?.stage = .pause(left - step)
            if left <= step {
                play(run, of: &state)
            }
        case let .clip(takesIn, endsIn):
            state.run?.stage = .clip(takesIn: takesIn.map { $0 - step }, endsIn: endsIn - step)
            if let takesIn, takesIn <= step {
                take(run, of: &state)
            } else if takesIn == nil, endsIn <= step {
                finish(run, of: &state)
            }
        }
    }

    private var isSwinging: Bool {
        owner.swings.graphSwings.contains(actor.key)
            || owner.machines[actor.key]?.phase == .windup
            && !world.combatWeapon(of: actor.key).handType.isRanged
    }

    private var isAway: Bool {
        owner.drawState(of: actor.key) == .sheathed
    }

    private func isNear(_ goal: CombatPickupGoal) -> Bool {
        simd_distance(actor.feet, goal.point) <= Self.nearEnough + radius + goal.radius
    }

    private func start(_ run: CombatPickupRun, of state: inout CombatPickupState) {
        guard !isNear(run.goal) else { return stop(run, of: &state) }
        let walk = way(to: run.goal, within: run.isArrows ? nil : run.searchDistance)
        guard world.walkCombatActor(actor.key, walk) else { return fail(&state) }
        world.faceCombatWalk(of: actor.key, on: nil)
        owner.walkGoals[actor.key] = walk.goal
        state.run?.stage = .walk
    }

    private func walk(_ run: CombatPickupRun, of state: inout CombatPickupState) {
        if isNear(run.goal) {
            stop(run, of: &state)
        } else if world.combatPathPoint(of: actor.key) == nil {
            // A dodge or a fall ended the walk, so it asks for a new path.
            start(run, of: &state)
        }
    }

    /// The way to a weapon found within `reach` keeps off the target. The way to arrows has no
    /// reach and no closed ground.
    private func way(to goal: CombatPickupGoal, within reach: Float?) -> CombatWalk {
        var walk = CombatWalk(to: goal.point, pace: .run)
        walk.tolerance = Self.nearEnough + radius + goal.radius
        walk.area = owner.pathArea(of: actor)
        if let reach {
            walk.searchLimit = reach + Self.wayMargin
            walk.avoids = [
                .closed(round: target.feet, radius: Self.targetMargin + target.capsule.radius)
            ]
        }
        return walk
    }

    private func stop(_ run: CombatPickupRun, of state: inout CombatPickupState) {
        world.stopCombatMovement(of: actor.key)
        owner.walkGoals[actor.key] = nil
        guard calls.isThere(run.goal) else { return fail(&state) }
        state.run?.stage = .arrival
        arrive(run, of: &state)
    }

    /// A swing and a shout end by themselves. A guard, a held shot, and a spell stop at once.
    private func arrive(_ run: CombatPickupRun, of state: inout CombatPickupState) {
        let strikes = CombatLoopRuntime.BehaviorStrikes(owner: owner)
        let turn = strikes.facingError(of: actor, toward: run.goal.point)
        if abs(turn) > Self.facingTolerance {
            world.turnCombatActor(actor.key, toward: run.goal.point)
            return
        }
        guard !isSwinging else { return }
        owner.stopCasts(of: actor.key)
        owner.dropGraphSwing(of: actor.key)
        owner.updateBehavior(of: actor.key) { $0.endAction() }
        state.run?.stage = .putAway
    }

    private func play(_ run: CombatPickupRun, of state: inout CombatPickupState) {
        guard calls.isThere(run.goal) else { return fail(&state) }
        let least = CombatPickupState.takeSeconds
        switch calls.play(run.goal, by: actor.key) {
        case .loading:
            state.run?.stage = .pause(0)
        case let .playing(takesAt, seconds):
            state.run?.stage = .clip(takesIn: takesAt ?? least, endsIn: seconds)
        case .none:
            state.run?.stage = .clip(takesIn: least, endsIn: 0)
        }
    }

    private func take(_ run: CombatPickupRun, of state: inout CombatPickupState) {
        let isTeammate = world.combatIsTeammate(actor.key)
        switch calls.take(run.goal, by: actor.key, asTeammate: isTeammate) {
        case .gone:
            return fail(&state)
        case .refused:
            state.run?.arrows = nil
        case .taken:
            if run.goal.isOnGround, !run.isArrows, !isTeammate {
                owner.equipBestWeapon(of: actor.key)
            }
            owner.weaponChoices[actor.key]?.noteNewItem()
        }
        guard case let .clip(_, endsIn) = state.run?.stage else { return }
        state.run?.stage = .clip(takesIn: nil, endsIn: endsIn)
    }

    /// Arrows that are gone at the start are skipped.
    private func finish(_ run: CombatPickupRun, of state: inout CombatPickupState) {
        guard let arrows = state.run?.arrows, calls.isThere(arrows) else {
            return state.end(succeeded: true)
        }
        var next = CombatPickupRun(arrows)
        next.isArrows = true
        state.run = next
    }

    private func fail(_ state: inout CombatPickupState) {
        state.end(succeeded: false)
    }
}
