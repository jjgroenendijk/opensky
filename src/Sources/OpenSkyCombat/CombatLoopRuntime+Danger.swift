// A fighter watches the threats round it, and stands still for one or steps aside.
// See docs/skyrim/ai/danger-avoidance.md#dodging.

import OpenSkyCombatInterface
import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

extension CombatLoopRuntime {
    public func isDodging(_ key: ReferenceKey) -> Bool {
        dodges[key]?.isSidestepping ?? false
    }

    /// Moves one actor out of the way of a danger.
    struct DodgeSteps {
        let owner: CombatLoopRuntime
        let world: any CombatLoopWorld
        let actor: CombatActorObservation
        let target: ReferenceKey
    }
}

extension CombatLoopRuntime.DodgeSteps {
    /// A place ahead further away than this counts only when the way there is free.
    private static let freeShift: Float = 32
    /// A straight way that ends this near its goal is free.
    private static let freeMargin: Float = 0.5

    private var key: ReferenceKey {
        actor.key
    }

    private var now: Double {
        owner.stepSeconds
    }

    private var radius: Float {
        world.combatHalfSide(of: key) ?? actor.capsule.radius * actor.scale
    }

    private var isStaggered: Bool {
        owner.machines[key]?.phase == .staggered
    }

    private var isOnFoot: Bool {
        !world.combatFlies(key) || owner.machines[key]?.machine.flight.stage == .ground
    }

    /// True while the actor dodges, so nothing else moves it. `startsMove` says that its
    /// movement loop begins a walk in this step.
    func advance(startsMove: Bool) -> Bool {
        var state = owner.dodges[key] ?? CombatDodgeState()
        defer { owner.dodges[key] = state }
        switch state.task {
        case .watching:
            guard !startsMove, !isStaggered, isOnFoot, world.combatMovesSideways(key) else {
                return false
            }
            return look(&state)
        case let .standing(stand):
            keepMoves(stand.moves)
            guard isStaggered || now >= stand.until else { return true }
            state.task = .watching
            goOn(stand)
            return !isStaggered
        case .sidestep:
            keepMoves(nil)
            let step = CombatLoopRuntime.fixedStepSeconds
            let left = owner.dangerWatches[key]?.dodgeSeconds ?? 0
            owner.dangerWatches[key]?.dodgeSeconds = max(0, left - step)
            guard isStaggered || world.combatPathPoint(of: key) == nil else { return true }
            state.task = .watching
            endSidestep()
            return false
        }
    }

    /// Ends a dodge that another walk replaced.
    func forget() {
        owner.dodges[key]?.task = .watching
        owner.dangerWatches[key]?.dodgeSeconds = 0
    }

    // MARK: - The list

    private func look(_ state: inout CombatDodgeState) -> Bool {
        let threats = owner.threats(in: world)
        guard state.looks(at: threats, now: now) else { return false }
        state.lookedAt = now
        state.known = Set(threats.map(\.id))
        let rule = CombatDodgeRule(
            threats: threats,
            body: DangerBody(
                key: key, feet: actor.feet, yaw: actor.yaw, radius: radius,
                height: actor.capsule.height * actor.scale
            ),
            health: threats.isEmpty ? 0 : world.combatHealth(of: key),
            settings: owner.tuning.danger
        )
        let path = threats.isEmpty ? [] : world.combatPathAhead(of: key)
        let list = threats.isEmpty ? [] : rule.listed(on: track(along: path))
        let score = rule.score(of: list)
        owner.dangerWatches[key, default: CombatDangerWatch()].score = score
        let fresh = list.filter { !state.listed.contains($0.id) }
        state.listed = Set(list.map(\.id))
        guard rolls(for: fresh.count), score > 0 else { return false }
        if let goal = path.last, rule.isSafeStanding {
            state.task = .standing(stand(before: goal))
            return true
        }
        guard
            let threat = list.first, rule.hasTime(first: score, isMoving: !path.isEmpty),
            sidestep(threat, first: score, rule: rule)
        else { return false }
        state.task = .sidestep
        return true
    }

    /// Where the actor will be over the time of the list.
    private func track(along path: [SIMD3<Float>]) -> DangerTrack {
        let seconds = DangerSettings.listSeconds
        let velocity = owner.combatVelocity(of: key)
        let track = path.isEmpty
            ? DangerTrack.moving(from: actor.feet, velocity: velocity, seconds: seconds)
            : .path(
                from: actor.feet, through: path, speed: simd_length(velocity), seconds: seconds
            )
        guard
            let end = track.end, simd_distance(end, actor.feet) > Self.freeShift,
            world.combatStraightWay(from: actor.feet, to: end, radius: radius) != .free
        else { return track }
        return .standing(at: actor.feet, seconds: seconds)
    }

    /// One roll for each new threat, with the chance of the fighter's style.
    private func rolls(for count: Int) -> Bool {
        let style = world.combatStyle(of: key)?.avoidThreatChance
            ?? CombatStyleTuning.neutral.avoidThreatChance
        let chance = owner.tuning.danger.chance(style: style) * 100
        var passes = false
        for _ in 0 ..< count where Float(owner.dangerRandom.percent()) < chance {
            passes = true
        }
        return passes
    }

    // MARK: - Standing still

    private func stand(before goal: SIMD3<Float>) -> CombatDodgeState.Stand {
        let speed = simd_length(owner.combatVelocity(of: key))
        let speeds = world.combatWalkRunSpeeds(of: key)?.scaled(by: actor.scale)
        world.stopCombatMovement(of: key)
        owner.dangerWatches[key]?.standCount += 1
        return CombatDodgeState.Stand(
            until: now + DangerSettings.standSeconds, goal: goal,
            pace: speeds.map { CombatPace(level: $0.level(of: speed)) } ?? .run,
            moves: owner.machines[key]?.machine.moves ?? CombatMoveLoop()
        )
    }

    private func goOn(_ stand: CombatDodgeState.Stand) {
        var walk = CombatWalk(to: stand.goal, pace: stand.pace)
        walk.area = owner.pathArea(of: actor)
        walk.tolerance = CombatPathTolerance.distance(radius: actor.capsule.radius * actor.scale)
        _ = world.walkCombatActor(key, walk)
    }

    private func keepMoves(_ moves: CombatMoveLoop?) {
        owner.keepingPlayerGroup {
            owner.updateBehavior(of: key) { machine in
                if let moves {
                    machine.moves = moves
                } else {
                    machine.moves.reset()
                }
            }
        }
    }

    // MARK: - Stepping aside

    private func sidestep(
        _ threat: DangerThreat, first: Float, rule: CombatDodgeRule
    ) -> Bool {
        let speeds = (world.combatSideRunSpeeds(of: key) ?? .unknown).scaled(by: actor.scale)
        let coin = owner.dangerRandom.percent() < 50
        let ways = rule.ways(from: threat, speeds: speeds, coin: coin)
        guard
            let way = rule.choice(of: ways, first: first, isFree: isFree),
            world.walkCombatActor(key, CombatWalk(to: way.end, pace: .run))
        else { return false }
        world.faceCombatWalk(of: key, on: threat.position)
        owner.walkGoals[key] = way.end
        owner.places[target]?.free(key)
        keepMoves(nil)
        var watch = owner.dangerWatches[key] ?? CombatDangerWatch()
        watch.dodge = DangerDodge(point: way.end, seconds: way.seconds, threat: threat.id)
        watch.dodgeSeconds = way.seconds
        watch.dodgeCount += 1
        owner.dangerWatches[key] = watch
        return true
    }

    private func isFree(_ way: CombatDodgeRule.Way) -> Bool {
        guard
            world.combatStraightWay(from: actor.feet, to: way.end, radius: radius) == .free
        else { return false }
        let seconds = way.bystanderSeconds(buffer: owner.tuning.danger.bufferDistance)
        let end = CombatStraightWalk.end(
            from: actor.feet, to: way.end, radius: radius,
            others: Array(owner.bystanders(besides: key, after: seconds, world: world).values)
        )
        return simd_distance(end, way.end) <= Self.freeMargin
    }

    /// The path of the sidestep replaced any run away, so a fleeing actor looks for a new one.
    private func endSidestep() {
        owner.dangerWatches[key]?.dodgeSeconds = 0
        owner.walkGoals[key] = nil
        world.faceCombatWalk(of: key, on: nil)
        if case .run = owner.escapes[key]?.task {
            owner.escapes[key]?.task = .choose
        }
    }
}

extension CombatLoopRuntime {
    private func threats(in world: any CombatLoopWorld) -> [DangerThreat] {
        if let list = threatList, list.step == stepSeconds {
            return list.threats
        }
        let threats = world.combatDangerThreats()
        threatList = CombatThreatList(step: stepSeconds, threats: threats)
        return threats
    }
}
