// How each procedure kind starts, what it does on arrival, and how a follower reacts
// to where its target stands. Behaviour from the Creation Kit wiki procedure pages.

import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

nonisolated extension PackageProcedureMachine {
    /// What a kind does when its walk ends.
    enum Arrival: Equatable {
        case complete
        case nextPoint
        case eat
        case sit
        case idle(Float)
        /// Stay at the place until another package or a timer moves it on.
        case hold
        /// Do the kind's act at the place.
        case act
        /// Stand near the target until it moves away again.
        case follow
        /// Start the next sandbox activity.
        case sandbox
    }

    private static let arrivals: [PackageProcedureKind: Arrival] = [
        .travel: .complete, .hover: .complete, .useIdleMarker: .complete,
        .followTo: .complete, .escort: .hold, .flee: .complete,
        .patrol: .nextPoint, .orbit: .complete,
        .sleep: .sit, .eat: .eat, .sit: .sit,
        .wander: .idle(wanderIdleSeconds), .sandbox: .sandbox,
        .holdPosition: .hold, .guardArea: .hold, .flightGrab: .hold, .wait: .hold,
        .keepAnEyeOn: .hold,
        .activate: .act, .acquire: .act, .dialogueActivate: .act, .useWeapon: .act,
        .useMagic: .act, .shout: .act, .forceGreet: .hold, .say: .act,
        .follow: .follow
    ]

    /// Kinds that act at once, without a walk first.
    private static let actsInPlace: Set<PackageProcedureKind> = [
        .lockDoors, .unlockDoors, .find, .say, .shout
    ]

    /// Kinds that watch their target and move when it does.
    private static let watchers: Set<PackageProcedureKind> = [
        .follow, .followTo, .escort, .flee, .forceGreet, .guardArea,
        .dialogueActivate
    ]

    var watchesTarget: Bool {
        Self.watchers.contains(kind) && setup.watched != nil
    }

    mutating func start() -> [PackageProcedureCommand] {
        guard state == .ready || isSearching else { return [] }
        if case .unsupported = kind {
            state = .failed
            return []
        }
        if setup.lacksPlace || setup.lacksTarget {
            state = .failed
            return []
        }
        if kind == .activate || kind == .acquire, activationsLeft <= 0 {
            state = .complete
            return []
        }
        if Self.actsInPlace.contains(kind), let action = arrivalAction() {
            return act(action)
        }
        return startMoving()
    }

    private var isSearching: Bool {
        if case .searching = state {
            return true
        }
        return false
    }

    private mutating func startMoving() -> [PackageProcedureCommand] {
        switch kind {
        case .wander:
            return move(to: nextWanderPoint())
        case .sandbox:
            return startSandbox()
        case .keepAnEyeOn:
            return startWatching()
        case .acquire:
            return acquire(from: targetIndex)
        case .wait, .holdPosition:
            state = .waiting
            timer = kind == .wait && setup.seconds > 0 ? setup.seconds : nil
            return []
        case .follow, .forceGreet:
            // A follower or greeter waits for its first sense, which says where the target is.
            state = .waiting
            return []
        case .dialogueActivate where setup.watched != nil:
            state = .waiting
            return []
        case .flee where setup.flag:
            state = .waiting
            return []
        case .patrol where setup.staticPathing:
            return walkStaticPatrol()
        case .patrol where setup.walks:
            return move(to: patrolGoal)
        default:
            guard setup.walks else {
                state = .moving
                return handleArrival()
            }
            return move(to: goal)
        }
    }

    /// Where the walk of a walking kind goes: its target, else its place.
    var goal: SIMD3<Float> {
        destination ?? center
    }

    mutating func handleArrival() -> [PackageProcedureCommand] {
        switch Self.arrivals[kind] ?? .complete {
        case .complete:
            state = .complete
            return endTurn
        case .nextPoint:
            return nextPatrolPoint()
        case .eat:
            return startEating()
        case .sit:
            state = .seated
            return [.sit]
        case let .idle(seconds):
            state = .idleStop(secondsRemaining: seconds)
            return []
        case .hold, .follow:
            state = .waiting
            return []
        case .sandbox:
            return arriveInSandbox()
        case .act where kind == .activate || kind == .acquire:
            return arriveToActivate()
        case .act where kind == .useWeapon:
            return startBarrages()
        case .act:
            guard let action = arrivalAction() else {
                state = .failed
                return []
            }
            return act(action)
        }
    }

    /// A Travel turns its actor and does not wait for the turn.
    private var endTurn: [PackageProcedureCommand] {
        guard kind == .travel, let heading = placeReference?.endHeading else { return [] }
        return [.turn(toHeading: heading)]
    }

    /// The point the patrol walks to now: its first point, then each of `path` in turn.
    var patrolGoal: SIMD3<Float> {
        pathIndex > 0 && pathIndex <= path.count ? path[pathIndex - 1] : goal
    }

    /// One walk from where the actor stands through every marker. A repeatable patrol walks all
    /// of them again from the last one, and is never done.
    mutating func walkStaticPatrol() -> [PackageProcedureCommand] {
        state = .moving
        pathIndex = 0
        lastGoal = path.last ?? goal
        return [.moveAlong([goal] + path)]
    }

    private mutating func nextPatrolPoint() -> [PackageProcedureCommand] {
        if setup.staticPathing {
            guard repeats else {
                pathIndex = path.count
                state = .complete
                return []
            }
            return walkStaticPatrol()
        }
        guard goToNextStop() else {
            state = .complete
            return []
        }
        return [.move(to: patrolGoal)]
    }

    /// Turns a patrol to its next marker. False when it is done: a patrol that is not
    /// repeatable at its last marker, and one with a single marker. A repeatable patrol goes on
    /// at the marker its last one leads to, or walks an open chain there and back
    /// (docs/skyrim/ai/package-schedules.md#alias-packages).
    mutating func goToNextStop() -> Bool {
        if pathIndex >= path.count {
            guard repeats, !path.isEmpty else { return false }
            if let loop = setup.loopStop {
                pathIndex = loop
                return true
            }
            walksBack = true
        } else if pathIndex == 0 {
            walksBack = false
        }
        pathIndex += walksBack ? -1 : 1
        return true
    }

    /// The act a kind does at its place, or nil when it lacks the target it needs.
    private func arrivalAction() -> PackageAction? {
        let target = setup.targets.indices.contains(targetIndex) ? setup.targets[targetIndex] : nil
        switch kind {
        case .lockDoors, .unlockDoors:
            return .setDoorsLocked(
                kind == .lockDoors, warns: !setup.skipsWarning, center: center, radius: radius
            )
        case .find:
            return setup.selector.map {
                .find(
                    $0, center: center, radius: findRadius,
                    searchesOwnInventory: setup.searchesOwnInventory
                )
            }
        case .activate:
            return target.map(PackageAction.activate)
        case .dialogueActivate:
            return target.map { .talk(to: $0) }
        case .say:
            return .say(topic: setup.topic, to: target ?? setup.watched)
        default:
            return combatAction(target: target)
        }
    }

    /// A place at a reference with radius 0 uses the smallest radius of its kind.
    private var findRadius: Float {
        if setup.findsInWholeCell {
            return .infinity
        }
        return radius > 0 ? radius : setup.placeReference?.kind.smallestRadius ?? 0
    }

    private func combatAction(target: ReferenceKey?) -> PackageAction? {
        switch kind {
        case .useMagic: .cast(setup.selector, at: target)
        case .shout: .shout(setup.selector, at: target, options: ShoutPackageOptions(
                holdsWhenBlocked: setup.flag, justHeadtracks: setup.justHeadtracks
            ))
        default: nil
        }
    }

    mutating func handleSenses(_ senses: PackageSenses) -> [PackageProcedureCommand] {
        if kind == .guardArea {
            return guardArea(senses)
        }
        if kind == .keepAnEyeOn {
            return keepAnEye(
                on: senses.watchTargets, from: senses.actor, gait: senses.watchedGait
            )
        }
        guard let target = senses.watched else { return [] }
        let distance = simd_distance(senses.actor, target)
        switch kind {
        case .follow, .followTo:
            let goal = FollowSettings.spacedGoal(
                target, fellows: senses.fellows, spacing: senses.followerSpacing
            )
            return follow(goal, distance: distance, targetGait: senses.watchedGait)
        case .escort:
            return escort(from: senses.actor, distance: distance)
        case .flee where setup.flag:
            return flee(from: target, actor: senses.actor, distance: distance)
        case .forceGreet:
            return greet(target, actor: senses.actor)
        case .dialogueActivate:
            return walkUpToTalk(target, actor: senses.actor)
        default:
            return []
        }
    }

    /// Walks to the target, kept apart from the other followers, when it is farther than
    /// the maximum radius, and walks again once it moved on or changed gait. It sneaks
    /// while the target sneaks, and sprints while the target sprints or is far ahead.
    private mutating func follow(
        _ target: SIMD3<Float>, distance: Float, targetGait: LocomotionGait?
    ) -> [PackageProcedureCommand] {
        guard state == .waiting || state == .moving else { return [] }
        let gait = Self.followGait(distance: distance, targetGait: targetGait)
        let moved = lastGoal.map { simd_distance($0, target) > Self.followSlack } ?? true
        let repaced = state == .moving && gait != pace
        guard
            distance > max(setup.far, setup.near), state == .waiting || moved || repaced
        else { return [] }
        pace = gait
        return [.pace(gait)] + move(to: target)
    }

    mutating func handleWait(_ delta: Float) -> [PackageProcedureCommand] {
        if kind == .acquire {
            return acquire(from: targetIndex)
        }
        if kind == .escort, setup.watched == nil, walkSeconds >= Self.escortWalkSeconds {
            return move(to: goal)
        }
        guard let left = timer else { return [] }
        timer = left - delta
        if left - delta <= 0 {
            state = .complete
        }
        return []
    }

    static func followGait(distance: Float, targetGait: LocomotionGait?) -> LocomotionGait? {
        switch targetGait {
        case .sneak: .sneak
        case .sprint: .sprint
        default: distance > followSprintDistance ? .sprint : nil
        }
    }

    /// The escort stops while its charge is farther than the follow distance.
    private mutating func escort(
        from actor: SIMD3<Float>, distance: Float
    ) -> [PackageProcedureCommand] {
        if waitsForGoal, !isOutside(actor) {
            state = .complete
            return []
        }
        let limit = max(setup.far, Self.followSlack)
        if state == .moving, distance > limit {
            state = .waiting
            return [.stop]
        }
        if state == .waiting, distance <= limit, walkSeconds >= Self.escortWalkSeconds {
            return move(to: goal)
        }
        return []
    }

    /// Runs straight away from the threat and is done once it is `far` away.
    private mutating func flee(
        from threat: SIMD3<Float>, actor: SIMD3<Float>, distance: Float
    ) -> [PackageProcedureCommand] {
        let safe = max(setup.far, Self.followSlack)
        guard distance < safe else {
            state = .complete
            return [.stop]
        }
        guard state == .waiting else { return [] }
        var away = actor - threat
        away.z = 0
        let direction = simd_length(away) > 0 ? simd_normalize(away) : SIMD3(1, 0, 0)
        return move(to: actor + direction * safe)
    }

    /// Walks into its own place, waits there until the player is in the trigger place, and
    /// speaks from where it stands (docs/skyrim/ai/force-greet-procedure.md#the-step).
    private mutating func greet(
        _ player: SIMD3<Float>, actor: SIMD3<Float>
    ) -> [PackageProcedureCommand] {
        guard state == .waiting || state == .moving else { return [] }
        if let approach = setup.approach, let walk = walk(
            into: approach, player, from: actor, slack: Self.followSlack
        ) {
            return walk
        }
        let stop: [PackageProcedureCommand] = state == .moving ? [.stop] : []
        state = .waiting
        guard radius <= 0 || simd_distance(player, center) <= radius else { return stop }
        return stop + act(.forceGreet(topic: setup.greetingTopic))
    }

    /// Nil once the actor stands inside `place`, which moves with the player it is around.
    private mutating func walk(
        into place: PackagePlace, _ player: SIMD3<Float>, from actor: SIMD3<Float>, slack: Float
    ) -> [PackageProcedureCommand]? {
        let point = place.reference?.key == setup.watched ? player : place.point
        guard simd_distance(actor, point) > Float(place.radius) else { return nil }
        let moved = lastGoal.map { simd_distance($0, point) > slack } ?? true
        return moved || state == .waiting ? move(to: point) : []
    }

    /// DialogueActivate at the player: walks into the package's place, else to 128 units from
    /// the player, then talks
    /// (docs/skyrim/dialogue/random-conversations.md#the-player-as-target).
    private mutating func walkUpToTalk(
        _ player: SIMD3<Float>, actor: SIMD3<Float>
    ) -> [PackageProcedureCommand] {
        guard state == .waiting || state == .moving, let target = setup.watched else { return [] }
        let place = setup.approach ?? PackagePlace(
            point: player, radius: Self.talkRadius,
            reference: PackagePlaceReference(key: target, kind: .actor)
        )
        return walk(into: place, player, from: actor, slack: Self.talkRepathDistance)
            ?? act(.talk(to: target))
    }
}
