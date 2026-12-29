// The runtime's side of the movement loop: it tests the goal of each order against the
// navmesh, the fighter's area, and the other fighters, and starts the walk.
// See docs/skyrim/combat/movement.md#the-tests-of-every-move.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

extension CombatLoopRuntime {
    /// Carries out one fighter's movement step.
    struct FighterMoves {
        let owner: CombatLoopRuntime
        let world: any CombatLoopWorld
        let actor: CombatActorObservation
        let target: MeleeTarget
        let inputs: CombatBehaviorInputs

        /// The body of the target, and this much more, costs a flank's path more.
        static let zoneMargin: Float = 11
        static let zoneCost: Float = 24
        /// The approach costs more on the ground this much inside the goal distance.
        static let approachMargin: Float = 16
        /// A goal further away than this brings no such ground.
        static let approachReach: Float = 2048
    }
}

extension CombatLoopRuntime.FighterMoves {
    func carryOut(_ step: CombatMoveStep) {
        if step.freesPlace {
            free()
        }
        if step.booksHere, let arc = inputs.place.freeArc(
            at: inputs.bearing, distance: inputs.distance
        ) {
            book(arc)
        }
        if step.stops {
            world.stopCombatMovement(of: actor.key)
            owner.walkGoals[actor.key] = nil
        }
        if let order = step.order {
            start(order)
        } else if let pace = step.pace, let goal = owner.walkGoals[actor.key] {
            world.repaceCombatActor(actor.key, to: goal, pace: pace)
        }
        face()
    }

    private func start(_ order: CombatMoveOrder) {
        guard order.way != .stand else { return }
        let accepted = walks(order)
        if
            !accepted, order.kind != .advance, order.kind != .reposition,
            inputs.pathPoint != nil
        {
            world.stopCombatMovement(of: actor.key)
            owner.walkGoals[actor.key] = nil
        }
        // Only a target that no path reached before, or a fighter off the navmesh, is not
        // asked for again soon.
        let retries = owner.unreachables[actor.key] == nil && world.combatStandsOnNavmesh(actor.key)
        owner.keepingPlayerGroup {
            owner.updateBehavior(of: actor.key) {
                $0.noteMove(accepted: accepted, retries: retries)
            }
        }
    }

    /// A walking fighter keeps its face on its target or on its way; a standing one turns to
    /// its target.
    private func face() {
        guard let machine = owner.machines[actor.key]?.machine else { return }
        let faces = machine.facesTarget(inputs)
        if world.combatPathPoint(of: actor.key) != nil {
            world.faceCombatWalk(of: actor.key, on: faces ? target.feet : nil)
        } else if faces, !machine.phase.isMeleeAttack, !inputs.moves.clipDrives {
            world.turnCombatActor(actor.key, toward: target.feet)
        }
    }

    // MARK: - Places

    private func free() {
        owner.places[target.key]?.free(actor.key)
    }

    private func book(_ arc: CombatPlaceBook.Arc) {
        for key in owner.places.keys where key != target.key {
            owner.places[key]?.free(actor.key)
        }
        owner.places[target.key, default: CombatPlaceBook()].book(arc, for: actor.key)
    }

    // MARK: - Walks

    private func walks(_ order: CombatMoveOrder) -> Bool {
        switch order.way {
        case let .straight(points, leastLength):
            return points.contains { walkStraight(to: $0, leastLength: leastLength, order: order) }
        case let .place(distance):
            return walkToPlace(distance, order: order)
        case let .path(point):
            return pulled(point).map { walk(path(to: $0, order: order)) } ?? false
        case let .round(ways):
            return ways.contains { walkRound($0, order: order) }
        case var .spot(search):
            search.area = owner.pathArea(of: actor)
            let spot = world.combatSpot(for: actor.key, search) { point in
                isInArea(point) && (search.shotRange == nil || hasShot(from: point))
            }
            guard var walk = spot.map({ search.walk(to: $0, pace: order.pace) }) else {
                return false
            }
            walk.skipsStraightLine = order.kind == .flankDistant
            return self.walk(walk)
        case .stand:
            return true
        }
    }

    @discardableResult
    private func walk(_ walk: CombatWalk) -> Bool {
        var walk = walk
        walk.tolerance = CombatPathTolerance.distance(radius: inputs.actorRadius)
        walk.area = owner.pathArea(of: actor)
        guard world.walkCombatActor(actor.key, walk) else { return false }
        owner.walkGoals[actor.key] = walk.goal
        return true
    }

    private func path(to goal: SIMD3<Float>, order: CombatMoveOrder) -> CombatWalk {
        var walk = CombatWalk(to: goal, pace: order.pace)
        walk.asksAgain = order.asksAgain
        return walk
    }

    /// The path of an advance, a chase, or a flank, which never is a plain line.
    private func approach(to goal: SIMD3<Float>, order: CombatMoveOrder) -> CombatWalk {
        var walk = path(to: goal, order: order)
        walk.skipsStraightLine = true
        return walk
    }

    /// The ground nearer to the target than the goal costs more, for a fighter outside it.
    private func approachZone(
        to goal: SIMD3<Float>, distance: Float
    ) -> [CombatWalk.Zone] {
        guard
            simd_distance(goal, actor.feet) < Self.approachReach, inputs.distance3D > distance
        else { return [] }
        var zone = CombatWalk.Zone(
            centre: target.feet, radius: distance - Self.approachMargin, cost: 1
        )
        zone.leavesRoomForWalker = true
        return [zone]
    }

    private func walkStraight(
        to point: SIMD3<Float>, leastLength: Float?, order: CombatMoveOrder
    ) -> Bool {
        guard let goal = straightGoal(point, leastLength: leastLength) else { return false }
        if order.needsSight, inputs.moves.unseenSeconds == 0, !sees(from: goal) {
            return false
        }
        if order.kind == .stepAside, !hasShot(from: goal) {
            return false
        }
        var arc: CombatPlaceBook.Arc?
        if order.booksGoal {
            let offset = goal - target.feet
            arc = inputs.place.freeArc(
                at: atan2f(offset.y, offset.x), distance: simd_length(SIMD2(offset.x, offset.y))
            )
            guard arc != nil else { return false }
        }
        guard walk(CombatWalk(to: goal, pace: order.pace)) else { return false }
        arc.map(book)
        return true
    }

    /// Where a straight walk to `point` ends: at the edge of the area, before a wall, or
    /// before another actor. Nil when too little of it is left.
    private func straightGoal(_ point: SIMD3<Float>, leastLength: Float?) -> SIMD3<Float>? {
        guard var goal = pulled(point) else { return nil }
        switch world.combatStraightWay(from: actor.feet, to: goal, radius: inputs.actorRadius) {
        case .free: break
        case let .stopped(end): goal = end
        case .refused: return nil
        }
        goal = CombatStraightWalk.end(
            from: actor.feet, to: goal, radius: inputs.actorRadius,
            others: Array(owner.bystanders(
                besides: actor.key, after: CombatBehaviorInputs.predictSeconds, world: world
            ).values)
        )
        guard let leastLength else { return goal == point ? goal : nil }
        return flat(goal - actor.feet) >= leastLength ? goal : nil
    }

    private func walkToPlace(_ distance: Float, order: CombatMoveOrder) -> Bool {
        let head = approach(to: target.feet, order: order)
        guard inputs.distance <= CombatPlaceInputs.greatestDistance else {
            free()
            return pulled(head.goal).map { walk(approach(to: $0, order: order)) } ?? false
        }
        free()
        let places = inputs.place
            .places(from: inputs.bearing, away: inputs.distance, distance: distance)
            .compactMap { standing(on: $0, distance: distance) }
        guard !places.isEmpty else { return walk(head) }
        let nearest = places.first {
            world.combatStraightWay(
                from: actor.feet, to: $0.point, radius: inputs.actorRadius
            ) == .free
        }
        let chosen = nearest
            ?? world.combatFirstReached(of: actor.key, among: places.map(\.point))
            .map { places[$0] }
        guard let chosen else { return false }
        var way = approach(to: chosen.point, order: order)
        way.avoids = approachZone(to: chosen.point, distance: distance)
        guard walk(way) else { return false }
        book(inputs.place.booked(chosen.arc, standingOn: inputs.bearing))
        return true
    }

    /// The point of a place, moved in by a wall. Nil when the wall leaves too little room.
    private func standing(
        on arc: CombatPlaceBook.Arc, distance: Float
    ) -> (point: SIMD3<Float>, arc: CombatPlaceBook.Arc)? {
        let point = inputs.targetPoint(bearing: arc.centre, radius: distance)
        guard isInArea(point) else { return nil }
        guard
            case let .stopped(end) = world.combatStraightWay(
                from: target.feet, to: point, radius: 0
            )
        else { return (point, arc) }
        let left = flat(end - target.feet)
        guard
            left >= CombatPlaceInputs.wallShare * distance,
            let wider = inputs.place.freeArc(at: arc.centre, distance: left)
        else { return nil }
        return (end, wider)
    }

    private func walkRound(_ way: CombatFlankPath, order: CombatMoveOrder) -> Bool {
        guard isInArea(way.goal) else { return false }
        var walk = approach(to: way.goal, order: order)
        walk.via = way.via
        walk.keepsPathPoints = true
        var body = CombatWalk.Zone(
            centre: target.feet, radius: target.capsule.radius + Self.zoneMargin,
            cost: Self.zoneCost
        )
        body.isHard = true
        walk.avoids = approachZone(to: way.goal, distance: inputs.distances.reach) + [body]
        guard self.walk(walk) else { return false }
        book(way.arc)
        return true
    }

    // MARK: - Tests

    private func flat(_ way: SIMD3<Float>) -> Float {
        simd_length(SIMD2(way.x, way.y))
    }

    /// `goal`, or where the line to it leaves the fighter's area.
    private func pulled(_ goal: SIMD3<Float>) -> SIMD3<Float>? {
        CombatLoopRuntime.AreaHolding(owner: owner).goal(goal, of: actor.key, world: world)
    }

    private func isInArea(_ point: SIMD3<Float>) -> Bool {
        owner.areaSphere(of: actor.key)?.holds(point) ?? true
    }

    private func sees(from point: SIMD3<Float>) -> Bool {
        world.combatSees(target.key, from: actor.key, standingAt: point)
    }

    /// Whether the fighter has a clear shot at its target from `point`.
    private func hasShot(from point: SIMD3<Float>) -> Bool {
        guard
            let weapon = CombatLoopRuntime.BehaviorStrikes(owner: owner)
                .aimedWeapon(of: actor.key, world: world) else { return sees(from: point) }
        var line = CombatLoopRuntime.BehaviorStrikes(owner: owner)
            .fireLine(of: actor, at: target, weapon: weapon)
        line.shift = point - actor.feet
        return world.combatLineIsClear(line)
    }
}
