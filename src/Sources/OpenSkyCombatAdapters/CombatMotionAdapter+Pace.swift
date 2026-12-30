// How a combat pace becomes a move order, and the speeds that place it on its scale.
// See docs/skyrim/combat/approach.md#speed.

public import OpenSkyCombat
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkySessionInterface
import OpenSkyWorldInterface
import simd

extension CombatMotionAdapter {
    @discardableResult
    public func repaceActor(
        _ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace
    ) -> Bool {
        game.streamer.actors.repaceActor(Self.request(key, to: point, pace: pace))
    }

    @discardableResult
    public func moveActor(
        _ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace?, within tolerance: Float
    ) -> Bool {
        var request = pace.map { Self.request(key, to: point, pace: $0) }
            ?? ActorMoveRequest(key, to: point)
        request.isCombat = true
        request.endTolerance = tolerance
        return start(request)
    }

    public func walkActor(_ key: ReferenceKey, _ walk: CombatWalk) -> Bool {
        var request = walk.pace.map { Self.request(key, to: walk.goal, pace: $0) }
            ?? ActorMoveRequest(key, to: walk.goal)
        request.isCombat = true
        request.endTolerance = walk.tolerance
        request.limits = walk.limits
        return start(request)
    }

    public func straightWay(
        from start: SIMD3<Float>, to goal: SIMD3<Float>, radius: Float
    ) -> CombatStraightWay {
        switch game.streamer.actors.npcStraightWay(from: start, to: goal, radius: radius) {
        case .free: .free
        case let .stopped(end): .stopped(at: end)
        case .refused: .refused
        }
    }

    public func firstReached(of key: ReferenceKey, among goals: [SIMD3<Float>]) -> Int? {
        game.streamer.actors.npcFirstReached(of: key, among: goals, avoiding: [])
    }

    public func spot(
        for key: ReferenceKey, _ search: CombatSpotSearch, where accepts: (SIMD3<Float>) -> Bool
    ) -> SIMD3<Float>? {
        var walk = search.walk(to: search.target)
        walk.area = search.area
        let ways = NavigationSpotSearch(zones: walk.limits.zones, rules: walk.limits.combat)
        return game.streamer.actors.npcFirstSpot(for: key, search: ways) {
            search.accepts($0) && accepts($0)
        }
    }

    public func faceWalk(of key: ReferenceKey, on point: SIMD3<Float>?) {
        game.streamer.actors.faceNPCWalk(of: key, on: point)
    }

    /// An actor without a movement type strafes.
    public func movesSideways(_ key: ReferenceKey) -> Bool {
        game.streamer.actors.npcMovementSpeeds?(key).speeds?.movesSideways ?? true
    }

    public func pathPoint(of key: ReferenceKey) -> SIMD3<Float>? {
        game.streamer.actors.npcPathPoint(of: key)
    }

    public func pathAhead(of key: ReferenceKey) -> [SIMD3<Float>] {
        game.streamer.actors.npcPathAhead(of: key)
    }

    /// An animal that has no speed to a side takes its forward run.
    public func sideRunSpeeds(of key: ReferenceKey) -> CombatSideSpeeds? {
        guard
            let movement = game.streamer.actors.npcMovementSpeeds?(key),
            let speeds = movement.speeds
        else { return nil }
        let factor = movement.multiplier * (game.streamer.actors.npcHeightScale?(key) ?? 1)
        func run(_ run: Float, walk: Float) -> Float {
            guard run > 0 else {
                return movement.run(
                    speeds.forwardRun * factor, walk: speeds.forwardWalk * factor
                )
            }
            return movement.run(run * factor, walk: walk * factor)
        }
        return CombatSideSpeeds(
            left: run(speeds.leftRun, walk: speeds.leftWalk),
            right: run(speeds.rightRun, walk: speeds.rightWalk)
        )
    }

    public func pathEnd(of key: ReferenceKey, to point: SIMD3<Float>) -> SIMD3<Float>? {
        game.streamer.actors.npcCombatPathEnd(of: key, to: point)
    }

    public func actionEvent(_ name: String, of key: ReferenceKey) -> String? {
        impactEffects.game.idleWorld.idles.actionEvent(name, for: key)
    }

    public func standsOnNavmesh(_ key: ReferenceKey) -> Bool {
        game.streamer.actors.npcStandsOnNavmesh(key)
    }

    /// The movement type's speeds with the actor's own adjustments, as its mover takes them.
    public func walkRunSpeeds(of key: ReferenceKey) -> CombatWalkRunSpeeds? {
        guard key != .player else {
            return (game.gameSession?.locomotion.walkRunSpeeds).map {
                CombatWalkRunSpeeds(walk: $0.walk, run: $0.run)
            }
        }
        guard
            let movement = game.streamer.actors.npcMovementSpeeds?(key),
            let speeds = movement.speeds
        else { return nil }
        let factor = movement.multiplier * (game.streamer.actors.npcHeightScale?(key) ?? 1)
        let walk = speeds.forwardWalk * factor
        return CombatWalkRunSpeeds(
            walk: walk, run: movement.run(speeds.forwardRun * factor, walk: walk)
        )
    }

    /// A walker that something holds in place has no speed.
    public func presentSpeed(of key: ReferenceKey) -> Float {
        guard key != .player else {
            return (game.gameSession?.locomotion.status.horizontalVelocity).map(simd_length) ?? 0
        }
        let mover = game.streamer.actors.npcMovementReadouts().first { $0.actor == key }
        guard
            let mover, mover.state == .moving, let step = mover.lastStep,
            simd_length(SIMD2(step.moved.x, step.moved.y)) > 0
        else { return 0 }
        return step.speed
    }

    /// A whole level needs no blend: the gait alone gives the walk, run, or sprint speed.
    static func request(
        _ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace
    ) -> ActorMoveRequest {
        var request = ActorMoveRequest(key, to: point)
        if pace.sprints {
            request.gait = .sprint
        } else {
            request.gait = pace.runs ? .run : .walk
            let isWhole = pace.level == CombatPace.walk.level || pace.level == CombatPace.run.level
            request.walkRunBlend = isWhole ? nil : pace.walkRunBlend
        }
        request.isCombat = true
        request.brakesHard = pace.brakesHard
        return request
    }
}

nonisolated extension CombatWalk {
    /// What the walk adds to the rules of every walk.
    var limits: WalkLimits {
        var limits = WalkLimits()
        limits.via = via
        limits.zones = avoids.map(\.avoided)
        limits.combat.searchLimit = searchLimit
        limits.combat.area = area.map { .init(centre: $0.centre, radius: $0.radius) }
        limits.combat.skipsStraightLine = skipsStraightLine
        limits.combat.keepsPathPoints = keepsPathPoints
        limits.combat.asksAgain = asksAgain
        return limits
    }
}

nonisolated extension CombatWalk.Zone {
    /// The zone as a path search takes it.
    var avoided: NavigationAvoidZone {
        var avoided = NavigationAvoidZone(
            center: centre, radius: radius, cost: cost, isHard: isHard
        )
        avoided.isClosed = isClosed
        avoided.leavesRoomForWalker = leavesRoomForWalker
        return avoided
    }
}
