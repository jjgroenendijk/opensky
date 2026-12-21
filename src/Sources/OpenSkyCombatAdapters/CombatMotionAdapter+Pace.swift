// How a combat pace becomes a move order, and the speeds that place it on its scale.
// See docs/skyrim/combat/approach.md#speed.

public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkySessionInterface
import simd

extension CombatMotionAdapter {
    @discardableResult
    public func repaceActor(
        _ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace
    ) -> Bool {
        game.streamer.actors.repaceActor(Self.request(key, to: point, pace: pace))
    }

    /// The movement type's speeds with the actor's own adjustments, as its mover takes them.
    public func walkRunSpeeds(of key: ReferenceKey) -> CombatWalkRunSpeeds? {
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
