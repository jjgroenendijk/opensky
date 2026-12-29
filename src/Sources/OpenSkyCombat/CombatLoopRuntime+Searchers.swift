// The steps of one member of a searching group.
// See docs/skyrim/combat/search.md#what-each-member-does.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

extension CombatLoopRuntime {
    struct SearcherSteps {
        /// A place this far from the goals of all members is worth a walk.
        static let goalDistance: Float = 384
        /// The member looks for unseen parts only this near the centre of the area.
        static let mapDistance: Float = 8192
        static let strollDistance: Float = 512
        static let centreDistance: Float = 128
        /// A door this near is worth a look, along a path that stays within the limit.
        static let doorDistance: Float = 384
        static let doorPathLimit: Float = 512

        let owner: CombatLoopRuntime
        let world: any CombatLoopWorld
        let actor: CombatActorObservation
        let radius: Float
    }
}

extension CombatLoopRuntime.SearcherSteps {
    private var step: Float {
        CombatLoopRuntime.fixedStepSeconds
    }

    private var group: CombatGroup? {
        owner.groups.group(of: actor.key)
    }

    private var isWalking: Bool {
        world.combatPathPoint(of: actor.key) != nil
    }

    func advance() {
        guard let points = group?.searchPoints else { return }
        guard var searcher = owner.searchers[actor.key] else {
            owner.searchers[actor.key] = CombatSearcher(newestPoint: points.newestID)
            stop()
            return
        }
        if searcher.hearsOfNewPoint(points, seconds: step) {
            stop()
            comeBack(from: searcher.door)
            plan(&searcher)
        } else if finishes(&searcher) {
            goOn(&searcher)
        }
        owner.searchers[actor.key] = searcher
    }

    private func stop() {
        world.stopCombatMovement(of: actor.key)
        owner.walkGoals[actor.key] = nil
    }

    // MARK: - The task now

    /// One step of the task. True when it is over.
    private func finishes(_ searcher: inout CombatSearcher) -> Bool {
        switch searcher.task {
        case let .stand(seconds):
            searcher.task = .stand(seconds: seconds - step)
            return seconds <= step
        case let .turn(point):
            guard faces(point) else { return false }
            check(point)
            return true
        case let .walk(point, untilTest):
            return finishesWalk(to: point, untilTest: untilTest - step, &searcher)
        case let .look(tile, untilTest):
            return finishesLook(at: tile, untilTest: untilTest - step, &searcher)
        case .stroll:
            return !isWalking
        case let .door(look):
            return finishesDoor(look, &searcher)
        }
    }

    private func finishesWalk(
        to point: SIMD3<Float>, untilTest: Float, _ searcher: inout CombatSearcher
    ) -> Bool {
        let isTest = untilTest <= 0
        guard isWalking, !isTest || !mayCheck(point) else {
            stop()
            check(point)
            return true
        }
        searcher.task = .walk(
            toPoint: point, untilTest: isTest ? CombatSearcher.testSeconds.later : untilTest
        )
        return false
    }

    /// The walk may end early once some member has seen its goal.
    private func finishesLook(
        at tile: NavigationSearchTile, untilTest: Float, _ searcher: inout CombatSearcher
    ) -> Bool {
        guard isWalking else { return true }
        guard untilTest <= 0 else {
            searcher.task = .look(at: tile, untilTest: untilTest)
            return false
        }
        searcher.task = .look(at: tile, untilTest: CombatSearcher.testSeconds.later)
        let near = CombatSearcher.seenDistance(openEdges: tile.openEdges)
        guard
            group?.search?.map?.seen.contains(tile.id) == true,
            simd_distance(actor.feet, tile.centre) <= near
        else { return false }
        stop()
        return true
    }

    private func finishesDoor(
        _ look: CombatSearchDoorLook, _ searcher: inout CombatSearcher
    ) -> Bool {
        var look = look
        if let gone = look.goneSeconds {
            guard gone + step < CombatSearchDoorLook.goneSeconds else {
                comeBack(from: look)
                return true
            }
            look.goneSeconds = gone + step
        } else if look.isAtDoor {
            if faces(look.door.place) {
                look.goneSeconds = 0
                world.combatSearch.fadeOut(actor.key)
            }
        } else {
            look.isAtDoor = !isWalking
        }
        searcher.task = .door(look)
        return false
    }

    private func comeBack(from look: CombatSearchDoorLook?) {
        guard look?.goneSeconds != nil else { return }
        world.combatSearch.comeBack(actor.key)
    }

    /// Turns toward `point`. True once the actor faces it.
    private func faces(_ point: SIMD3<Float>) -> Bool {
        let error = CombatLoopRuntime.BehaviorStrikes(owner: owner)
            .facingError(of: actor, toward: point)
        guard abs(error) > CombatSearcher.turnTolerance else { return true }
        world.turnCombatActor(actor.key, toward: point)
        return false
    }

    private func mayCheck(_ point: SIMD3<Float>) -> Bool {
        simd_distance(point, actor.feet) <= CombatSearcher.checkDistance
            && world.combatSearch.hasClearWalk(from: point, to: actor.feet)
    }

    private func check(_ point: SIMD3<Float>) {
        guard let id = group?.id else { return }
        owner.groups[id]?.searchPoints.check(point)
    }

    // MARK: - The next task

    /// After a step that worked comes the look behind a door, or a look round.
    private func goOn(_ searcher: inout CombatSearcher) {
        guard searcher.looksRound else {
            plan(&searcher)
            return
        }
        searcher.looksRound = false
        if !looksBehindDoor(&searcher) {
            searcher.task = .stand(seconds: searcher.lookRoundSeconds)
        }
    }

    /// The first of the steps that works.
    private func plan(_ searcher: inout CombatSearcher) {
        searcher.looksRound = true
        let point = urgentPoint
        if let point, point.secondsLeft >= CombatSearcher.freshSeconds, goes(to: point, &searcher) {
            return
        }
        if looksAtUnseenPart(toward: point, &searcher) {
            return
        }
        if let point, goes(to: point, &searcher) {
            return
        }
        if !wanders(&searcher), !goesToCentre(&searcher) {
            searcher.task = .stand(seconds: CombatSearcher.idleSeconds)
        }
    }

    private var urgentPoint: CombatSearchPoint? {
        let area = owner.areaSphere(of: actor.key)
        return group?.searchPoints.byUrgency.first { area?.holds($0.place) ?? true }
    }

    private func goes(to point: CombatSearchPoint, _ searcher: inout CombatSearcher) -> Bool {
        if mayCheck(point.place) {
            searcher.task = .turn(toPoint: point.place)
        } else {
            guard
                let ground = world.combatSearch.ground(under: point.place),
                walks(to: ground, pace: CombatSearcher.pace(forPoint: point.secondsLeft))
            else { return false }
            searcher.task = .walk(
                toPoint: point.place, untilTest: CombatSearcher.testSeconds.first
            )
        }
        searcher.pointSeconds = point.secondsLeft
        return true
    }

    /// One member plans at a time, so the others go on with their next step.
    private func looksAtUnseenPart(
        toward point: CombatSearchPoint?, _ searcher: inout CombatSearcher
    ) -> Bool {
        guard
            owner.searchPlanStep != owner.stepSeconds, let map = group?.search?.map,
            simd_distance(actor.feet, map.area.centre) <= Self.mapDistance
        else { return false }
        owner.searchPlanStep = owner.stepSeconds
        let goals = (group?.members ?? []).filter { $0 != actor.key }
            .compactMap { owner.searchers[$0]?.goal }
        let parts = map.unseen.filter { tile in
            goals.allSatisfy { simd_distance($0, tile.centre) > Self.goalDistance }
        }
        var hunt = CombatSearchHunt()
        hunt.estimate = point.map { .toward($0.place) } ?? .none
        guard let part = found(hunt, among: parts), walks(to: part.centre, pace: .fastWalk) else {
            return false
        }
        searcher.task = .look(at: part, untilTest: CombatSearcher.testSeconds.later)
        return true
    }

    private func wanders(_ searcher: inout CombatSearcher) -> Bool {
        let reach = Self.strollDistance
        let offset = SIMD2(owner.unitRoll(), owner.unitRoll()) * (reach + reach) - reach
        let place = actor.feet + SIMD3(offset, 0)
        let tiles = group?.search?.map?.tiles.filter {
            simd_distance($0.centre, actor.feet) > reach
        }
        var hunt = CombatSearchHunt()
        hunt.estimate = .toward(place)
        hunt.takesNearest = true
        guard
            let goal = spot(hunt, among: tiles ?? []), walks(to: goal, pace: .fastWalk)
        else { return false }
        searcher.task = .stroll(to: goal)
        return true
    }

    private func goesToCentre(_ searcher: inout CombatSearcher) -> Bool {
        guard
            let centre = group?.search?.area?.centre,
            simd_distance(centre, actor.feet) > Self.centreDistance,
            walks(to: centre, pace: .fastWalk)
        else { return false }
        searcher.task = .stroll(to: centre)
        return true
    }

    private func looksBehindDoor(_ searcher: inout CombatSearcher) -> Bool {
        guard let id = group?.id, let search = group?.search, let area = search.area else {
            return false
        }
        let door = world.combatSearch.doors(for: actor.key)
            .filter {
                search.mayTry($0.key) && simd_distance($0.place, area.centre) <= area.radius
                    && simd_distance($0.place, actor.feet) <= Self.doorDistance
            }
            .min {
                simd_distance($0.place, actor.feet) < simd_distance($1.place, actor.feet)
            }
        guard let door else { return false }
        guard walks(to: door.standing, pace: .jog, limit: Self.doorPathLimit) else {
            owner.groups[id]?.search?.failedDoors[door.key, default: 0] += 1
            return false
        }
        owner.groups[id]?.search?.takenDoors.insert(door.key)
        searcher.task = .door(CombatSearchDoorLook(door: door))
        return true
    }

    // MARK: - Ways

    private func walks(
        to goal: SIMD3<Float>, pace: CombatPace, limit: Float? = nil
    ) -> Bool {
        var walk = CombatWalk(to: goal, pace: pace)
        walk.tolerance = CombatPathTolerance.distance(radius: radius)
        walk.area = owner.pathArea(of: actor)
        walk.searchLimit = limit
        guard world.walkCombatActor(actor.key, walk) else { return false }
        owner.walkGoals[actor.key] = goal
        world.faceCombatWalk(of: actor.key, on: nil)
        return true
    }

    private func found(
        _ hunt: CombatSearchHunt, among tiles: [NavigationSearchTile]
    ) -> NavigationSearchTile? {
        guard !tiles.isEmpty, let spot = spot(hunt, among: tiles) else { return nil }
        return tiles.first { $0.centre == spot }
    }

    private func spot(
        _ hunt: CombatSearchHunt, among tiles: [NavigationSearchTile]
    ) -> SIMD3<Float>? {
        var hunt = hunt
        hunt.area = owner.pathArea(of: actor)
        let centres = Set(tiles.map(\.centre))
        return world.combatSearch.spot(for: actor.key, hunt) { centres.contains($0) }
    }
}
