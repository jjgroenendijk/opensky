// What stands around an actor, for the conditions that cast rays or read water:
// 332, 391, 515 to 518, 522, and 523.
// See docs/skyrim/scripting/condition-functions.md#free-room-and-kill-cameras.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
public import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRenderCore
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `RuntimeStateSurroundingsAdapter` reads from the session.
@MainActor
public protocol RuntimeStateSurroundingsHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var cinematicCamera: any CinematicCameraPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `RuntimeStateWorldAdapter`, over its own narrow host.
public struct RuntimeStateSurroundingsAdapter {
    public let game: any RuntimeStateSurroundingsHost

    public func addSeams(to context: inout ConditionContext) {
        context.setDeferred { [weak game] in
            ActorWaterResolution { [weak game] actor in
                game.flatMap { Self(game: $0).isInDangerousWater(actor) }
            }
        }
        context.setDeferred { [weak game] in
            var room = CameraRoomResolution()
            room.playerIsFirstPerson = game.flatMap { game in
                game.gameSession.map {
                    $0.movementMode == .walk && !game.cinematicCamera.isPlaying
                }
            }
            room.freeRoom = { [weak game] actor, side in
                game.flatMap { Self(game: $0).freeRoom(of: actor, on: side) }
            }
            room.targetVisibleRoom = { [weak game] actor, target, side in
                game.flatMap {
                    Self(game: $0).targetVisibleRoom(of: actor, seeing: target, on: side)
                }
            }
            return room
        }
    }

    func weatherResolution() -> WeatherConditionResolution {
        guard let session = game.gameSession else { return .empty }
        guard let weather = session.weather else {
            return WeatherConditionResolution(incoming: nil, windSpeed: nil)
        }
        let read = { (id: FormID) in ConditionWeather(id, record: weather.store.weather(id)) }
        return WeatherConditionResolution(
            incoming: weather.currentWeatherID.map(read),
            outgoing: weather.outgoingWeatherID.map(read),
            share: weather.transitionFraction, windSpeed: weather.windSpeed
        )
    }
}

extension RuntimeStateSurroundingsAdapter {
    private struct Stand {
        let feet: SIMD3<Float>
        let yaw: Float
        let height: Float

        var eye: SIMD3<Float> {
            feet + SIMD3(0, 0, CameraRoomRule.checkHeight)
        }
    }

    private func stand(of actor: ReferenceKey) -> Stand? {
        guard actor == .player else {
            return game.actorWorld.combatActor(key: actor).map {
                Stand(feet: $0.feet, yaw: $0.yaw, height: $0.capsule.height * $0.scale)
            }
        }
        return game.gameSession.map {
            Stand(
                feet: $0.walkController.feetPosition, yaw: $0.locomotion.status.yaw,
                height: $0.walkController.capsule.height
            )
        }
    }

    /// A dead or unloaded actor keeps its last "in water" mark; the water type is read now
    /// where its cell is loaded.
    private func isInDangerousWater(_ actor: ReferenceKey) -> Bool? {
        guard let session = game.gameSession else { return nil }
        let mark = session.motion.waterMarks[actor]
        guard let stand = stand(of: actor) else {
            return mark.map { $0.isWet && $0.isDangerousCell } ?? false
        }
        let water = game.streamer.collision.water(at: stand.feet)
        guard actor == .player || game.actorWorld.combatActor(key: actor)?.isDead != true else {
            return mark?.isWet == true && water?.isDangerousCell == true
        }
        return water?.endangers(feet: stand.feet.z, height: stand.height) ?? false
    }

    private func freeRoom(
        of actor: ReferenceKey, on side: CameraRoomResolution.Side
    ) -> Float? {
        stand(of: actor).map { stand in
            worldHit(
                from: stand.eye, along: CameraRoomRule.direction(of: side, yaw: stand.yaw),
                within: CameraRoomRule.rayLength
            ) ?? CameraRoomRule.noHit
        }
    }

    private func targetVisibleRoom(
        of actor: ReferenceKey, seeing target: ReferenceKey, on side: CameraRoomResolution.Side
    ) -> Float? {
        guard let stand = stand(of: actor) else { return nil }
        guard let goal = self.stand(of: target) else { return 0 }
        let others = game.actorWorld.combatActors().filter { $0.key != actor && $0.key != target }
        return CameraRoomRule.visibleRoom(
            from: stand.eye, to: goal.eye,
            along: CameraRoomRule.direction(of: side, yaw: stand.yaw)
        ) { spot, direction, length in
            CameraRoomRule.Look(
                world: worldHit(from: spot, along: direction, within: length),
                actor: others.compactMap {
                    Self.hit(on: $0, from: spot, along: direction, within: length)
                }.min()
            )
        }
    }

    private func worldHit(
        from origin: SIMD3<Float>, along direction: SIMD3<Float>, within reach: Float
    ) -> Float? {
        let collision = game.streamer.collision
        let object = InteractionRay(origin: origin, direction: direction, maximumDistance: reach)
            .flatMap { collision.nearestCollisionHit(ray: $0)?.distance }
        let land = TerrainRayMarch.firstHit(from: origin, along: direction, within: reach) {
            collision.sampleTerrain(at: $0)
        }?.distance
        return [object, land].compactMap(\.self).min()
    }

    /// Where the ray passes the actor's upright capsule, taken at its nearest point.
    private static func hit(
        on actor: CombatActorObservation, from origin: SIMD3<Float>,
        along direction: SIMD3<Float>, within reach: Float
    ) -> Float? {
        let offset = actor.feet - origin
        let flat = SIMD2(direction.x, direction.y)
        guard simd_length_squared(flat) > .ulpOfOne else { return nil }
        let travel = simd_dot(SIMD2(offset.x, offset.y), flat) / simd_length_squared(flat)
        guard travel > 0, travel < reach else { return nil }
        let miss = simd_distance(flat * travel, SIMD2(offset.x, offset.y))
        let height = direction.z * travel - offset.z
        let body = actor.capsule
        return miss <= body.radius * actor.scale && (0 ... body.height * actor.scale)
            .contains(height) ? travel : nil
    }
}
