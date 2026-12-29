// The steps of a fighter that flees or hides.
// See docs/skyrim/combat/fleeing.md#the-flight-in-a-fight.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

extension CombatLoopRuntime {
    struct EscapeSteps {
        let owner: CombatLoopRuntime
        let world: any CombatLoopWorld
        let actor: CombatActorObservation
        let target: MeleeTarget
    }

    /// Whether `key` runs from its foes in a fight, here or behind a door.
    func fleesInFight(_ key: ReferenceKey) -> Bool {
        machines[key]?.phase == .fleeing || escapes[key]?.isAway == true
    }

    /// An actor that is behind a door keeps its group. It leaves once the group has no target.
    func settleAway(resident: Set<ReferenceKey>) {
        for (key, escape) in escapes.sorted(by: { $0.key < $1.key }) {
            guard !resident.contains(key) else {
                escapes[key]?.isAway = false
                continue
            }
            if case let .pass(door) = escape.task {
                escapes[key]?.isAway = true
                escapes[key]?.task = .choose
                fledDoors[key] = CombatFledDoor(door: door, time: stepSeconds)
            }
            guard escapes[key]?.isAway == true, groups.targets(of: key).isEmpty else { continue }
            retireBehavior(of: key)
        }
    }
}

extension CombatLoopRuntime.EscapeSteps {
    private var step: Float {
        CombatLoopRuntime.fixedStepSeconds
    }

    private var isWalking: Bool {
        world.combatPathPoint(of: actor.key) != nil
    }

    private var sizes: Float {
        world.combatBodyRadius(of: actor.key) + world.combatBodyRadius(of: target.key)
    }

    private var distance: Float {
        simd_distance(actor.feet, target.feet)
    }

    /// True when the actor flees or hides in this step, so nothing else moves it.
    func advance() -> Bool {
        let flees = owner.machines[actor.key]?.phase == .fleeing
        let known = owner.escapes[actor.key].flatMap { $0.flees == flees ? $0 : nil }
        guard flees || mustHide(isHiding: known != nil) else {
            end()
            return false
        }
        if known == nil {
            stop()
        }
        var escape = known ?? CombatEscape(flees: flees)
        if flees, escape.linesUp(by: step, unit: owner.unitRoll) {
            world.combatFlight.sayFleeLine(actor.key, to: target.key)
        }
        switch escape.task {
        case .choose: choose(&escape)
        case let .run(goal): follow(goal, &escape)
        case .pass:
            if !isWalking {
                hide(&escape)
            }
        case let .hide(hiding): stayHidden(hiding, &escape)
        }
        owner.escapes[actor.key] = escape
        return true
    }

    /// The fighter fights again.
    private func end() {
        guard owner.escapes[actor.key] != nil else { return }
        owner.escapes[actor.key] = nil
        stop()
    }

    private func stop() {
        world.stopCombatMovement(of: actor.key)
        owner.walkGoals[actor.key] = nil
        owner.places[target.key]?.free(actor.key)
    }

    // MARK: - The steps

    private func choose(_ escape: inout CombatEscape) {
        if let goal = firstGoal(flees: escape.flees) {
            escape.task = .run(goal)
        } else if !escape.flees || !raiseConfidence() {
            hide(&escape)
        }
    }

    /// The first step that works, with its walk started. A target in another place stops all.
    private func firstGoal(flees: Bool) -> CombatEscape.Goal? {
        guard !world.combatGroups.place(of: target.key, for: actor.key).isElsewhere else {
            return nil
        }
        guard flees else { return runFar(closed: true) }
        return runToAlly() ?? runToDoor() ?? runFar(closed: true) ?? runFar(closed: false)
    }

    private func runToAlly() -> CombatEscape.Goal? {
        let allies = world.combatActors().filter(isRefuge)
        let zones = zones(closed: true)
        guard
            let index = world.combatFlight.firstReached(
                of: actor.key, among: allies.map(\.feet), avoiding: zones
            ),
            allies.indices.contains(index)
        else { return nil }
        let ally = allies[index]
        guard walks(to: ally.feet, round: zones) else { return nil }
        return .ally(
            ally.feet,
            within: CombatEscape.allyReach + world.combatBodyRadius(of: actor.key)
                + world.combatBodyRadius(of: ally.key)
        )
    }

    private func isRefuge(_ ally: CombatActorObservation) -> Bool {
        guard
            ally.key != actor.key, ally.key != target.key, !ally.isDead,
            CombatEscape.allyDistances.contains(simd_distance(ally.feet, actor.feet)),
            simd_distance(ally.feet, target.feet) >= distance,
            world.combatConfidence(of: ally.key) ?? 0 > 0, !owner.fleesInFight(ally.key),
            !world.combatGroups.isInFlight(ally.key)
        else { return false }
        let steps = CombatLoopRuntime.GroupSteps(owner: owner, world: world)
        guard !steps.isHostile(ally.key, to: actor.key) else { return false }
        return steps.isHostile(ally.key, to: target.key)
            || CombatFightJoining(owner: owner).helps(ally.key, actor.key, world: world)
    }

    private func runToDoor() -> CombatEscape.Goal? {
        guard owner.unitRoll() < CombatEscape.doorChance else { return nil }
        let foes = owner.groups.targets(of: actor.key).compactMap(feet)
        let door = world.combatFlight.doors(for: actor.key)
            .filter { door in
                simd_distance(door.place, actor.feet) <= CombatEscape.doorDistance
                    && foes.allSatisfy {
                        simd_distance($0, door.place) > CombatEscape.doorFoeDistance
                    }
                    && owner.fledDoors[actor.key]?.bars(door.key, now: owner.stepSeconds) != true
            }
            .min {
                simd_distance($0.place, actor.feet) < simd_distance($1.place, actor.feet)
            }
        guard let door, walks(to: door.standing, round: zones(closed: true)) else { return nil }
        return .door(door)
    }

    private func runFar(closed: Bool) -> CombatEscape.Goal? {
        guard
            let estimate = CombatFarPlace.estimate(
                from: actor.feet, target: target.feet, isIndoors: world.combatSearch.isIndoors
            )
        else { return nil }
        var hunt = CombatSearchHunt()
        hunt.estimate = estimate
        hunt.takesNearest = true
        hunt.avoids = zones(closed: closed)
        // The area is off while it flees, and limits the goal of a fighter that does not.
        hunt.area = owner.pathArea(of: actor)
        let goal = world.combatSearch.spot(for: actor.key, hunt) { estimate.value(at: $0) <= 0 }
        guard let goal, walks(to: goal, round: hunt.avoids) else { return nil }
        return .farPlace
    }

    private func zones(closed: Bool) -> [CombatWalk.Zone] {
        owner.groups.targets(of: actor.key).compactMap { foe in
            guard
                let feet = feet(of: foe),
                simd_distance(feet, actor.feet) <= CombatFarPlace.foeDistance
            else { return nil }
            return CombatFarPlace.zone(
                round: feet, radius: world.combatBodyRadius(of: foe), isClosed: closed
            )
        }
    }

    private func feet(of foe: ReferenceKey) -> SIMD3<Float>? {
        CombatLoopRuntime.GroupSteps(owner: owner, world: world).feet(of: foe)
    }

    private func walks(to goal: SIMD3<Float>, round zones: [CombatWalk.Zone]) -> Bool {
        var walk = CombatWalk(to: goal, pace: .run)
        walk.avoids = zones
        walk.area = owner.pathArea(of: actor)
        walk.tolerance = CombatPathTolerance.distance(radius: actor.capsule.radius * actor.scale)
        guard world.walkCombatActor(actor.key, walk) else { return false }
        owner.walkGoals[actor.key] = goal
        world.faceCombatWalk(of: actor.key, on: nil)
        return true
    }

    // MARK: - The run

    private func follow(_ goal: CombatEscape.Goal, _ escape: inout CombatEscape) {
        switch goal {
        case let .ally(place, reach):
            if !isWalking || simd_distance(actor.feet, place) <= reach {
                hide(&escape)
            }
        case let .door(door):
            guard !isWalking else { return }
            if world.combatFlight.leave(actor.key, by: door) {
                escape.task = .pass(door.key)
            } else {
                hide(&escape)
            }
        case .farPlace:
            if !isWalking {
                hide(&escape)
            }
        }
    }

    // MARK: - Hiding

    private func hide(_ escape: inout CombatEscape) {
        stop()
        escape.task = .hide(CombatHiding(startedAt: owner.stepSeconds, yaw: actor.yaw))
    }

    private func stayHidden(_ hiding: CombatHiding, _ escape: inout CombatEscape) {
        var hiding = hiding
        guard hiding.advance(by: step), hiding.ends(facts) else {
            escape.task = .hide(hiding)
            face(hiding)
            return
        }
        escape.task = .choose
        if escape.flees {
            raiseConfidence()
        }
    }

    private var facts: CombatHiding.Facts {
        let ahead = CombatHiding.lookAheadSeconds
        let moved = (owner.archers.targetTracks[target.key]?.velocity ?? .zero) * ahead
        var facts = CombatHiding.Facts()
        facts.attackedAt = owner.nerves[actor.key]?.attackedAt
        facts.seesTarget = world.combatSees(target.key, from: actor.key, standingAt: actor.feet)
        facts.distance = distance
        facts.distanceSoon = simd_distance(actor.feet, target.feet + moved)
        facts.sizes = sizes
        return facts
    }

    /// It turns to its target, or back along its run while the group lost the target.
    private func face(_ hiding: CombatHiding) {
        let group = owner.groups.group(of: actor.key)
        let isLost = group.map {
            world.combatGroups.record(of: target.key, group: $0.id).phase == .lost
        } ?? false
        let back = SIMD3(-cosf(hiding.yaw), -sinf(hiding.yaw), 0)
        world.turnCombatActor(actor.key, toward: isLost ? actor.feet + back : target.feet)
    }

    /// An actor that cannot flee takes heart. A Cowardly one never does.
    @discardableResult
    private func raiseConfidence() -> Bool {
        owner.nerves[actor.key]?.raise() == true
    }

    // MARK: - Hiding without a flight

    private func mustHide(isHiding: Bool) -> Bool {
        guard owner.weaponChoices[actor.key]?.reachesTarget == false else { return false }
        var need = CombatHidingNeed()
        need.isHiding = isHiding
        need.secondsSinceAttack = owner.nerves[actor.key]?.attackedAt
            .map { owner.stepSeconds - $0 }
        need.targetRange = owner.weaponChoices[actor.key]?.sets?.targetRange ?? 0
        need.targetAngle = angleFromTarget
        need.distance = distance
        need.sizes = sizes
        return need.mustHide
    }

    private var angleFromTarget: Float {
        let player = world.combatPlayer
        let yaw = target.key == player.key ? player.facing
            : world.combatActor(key: target.key)?.yaw
        guard let yaw else { return .pi }
        let way = actor.feet - target.feet
        return abs(remainder(atan2f(way.y, way.x) - yaw, 2 * .pi))
    }
}
