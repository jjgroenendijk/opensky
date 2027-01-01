// How fast the bodies of the fighters move and turn, and how the target of a shot moves
// during its flight. See docs/skyrim/combat/npc-aim.md#the-target-during-the-flight.

public import OpenSkyCombat
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import simd

/// What `CombatBodySpeedsAdapter` reads from the session.
@MainActor
public protocol CombatBodySpeedsHost: AnyObject, SendableMetatype {
    var dragonFlightWorld: any DragonFlightWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `CombatMotionAdapter`, over its own narrow host.
public struct CombatBodySpeedsAdapter {
    let game: any CombatBodySpeedsHost
}

extension CombatBodySpeedsAdapter {
    /// An animal that has no speed to a side takes its forward run.
    func sideRunSpeeds(of key: ReferenceKey) -> CombatSideSpeeds? {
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

    /// The movement type's speeds with the actor's own adjustments, as its mover takes them.
    func walkRunSpeeds(of key: ReferenceKey) -> CombatWalkRunSpeeds? {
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
    func presentSpeed(of key: ReferenceKey) -> Float {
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

    /// The faster of the two speeds on the spot, or the default of a walker without one.
    func turnSpeed(of key: ReferenceKey) -> Float {
        if let flight = game.dragonFlightWorld.flightMotion(of: key) {
            return flight.turnSpeed
        }
        let speeds = game.streamer.actors.npcMovementSpeeds?(key).speeds
        let own = speeds.map { max($0.rotateInPlaceWalk, $0.rotateInPlaceRun) } ?? 0
        return own > 0 ? own : game.streamer.actors.npcMovement.turnRate
    }

    func targetMotion(of key: ReferenceKey) -> TargetMotion {
        guard key != .player else {
            return TargetMotion(
                velocity: game.gameSession?.walkController.plannedVelocity ?? .zero
            )
        }
        if let flight = game.dragonFlightWorld.flightMotion(of: key) {
            return TargetMotion(
                velocity: flight.velocity, route: flight.path.map { .flight($0) },
                routeSpeed: simd_length(flight.velocity)
            )
        }
        if let body = game.streamer.dynamicBodies.body(for: key) {
            return TargetMotion(velocity: body.linearVelocity)
        }
        let speed = presentSpeed(of: key)
        var velocity = game.streamer.actors.npcMovement.plannedVelocity(of: key)
        if speed <= 0 {
            velocity = SIMD3(0, 0, velocity.z)
        }
        let points = game.streamer.actors.npcPathAhead(of: key)
        return TargetMotion(
            velocity: velocity, route: points.isEmpty ? nil : .walk(points), routeSpeed: speed
        )
    }
}

extension CombatMotionAdapter {
    public func sideRunSpeeds(of key: ReferenceKey) -> CombatSideSpeeds? {
        speeds.sideRunSpeeds(of: key)
    }

    public func walkRunSpeeds(of key: ReferenceKey) -> CombatWalkRunSpeeds? {
        speeds.walkRunSpeeds(of: key)
    }

    public func presentSpeed(of key: ReferenceKey) -> Float {
        speeds.presentSpeed(of: key)
    }

    public func turnSpeed(of key: ReferenceKey) -> Float {
        speeds.turnSpeed(of: key)
    }

    public func targetMotion(of key: ReferenceKey) -> TargetMotion {
        speeds.targetMotion(of: key)
    }

    public func straightPlace(
        from start: SIMD3<Float>, to goal: SIMD3<Float>, radius: Float
    ) -> SIMD3<Float>? {
        game.streamer.actors.npcStraightPlace(from: start, to: goal, radius: radius)
    }
}
