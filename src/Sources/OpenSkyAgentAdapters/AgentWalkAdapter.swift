// The game side of `input walk`: the player's pose and a navmesh route.

import Foundation
import OpenSkyAgentControl
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// Part of `AgentWorldAdapter`: it reads only what `AgentActorsHost` offers.
struct AgentWalkAdapter {
    let hub: AgentHub
    let game: any AgentActorsHost
}

extension AgentWalkAdapter: AgentWalkWorld {
    func walkerPose() throws(AgentFailure) -> AgentWalkerPose {
        guard let session = game.gameSession else { throw hub.notReady() }
        return AgentWalkerPose(
            feet: session.walkController.feetPosition,
            yawDegrees: MatrixMath.signedDegrees(fromRadians: session.freeFlyCamera.yaw)
        )
    }

    /// A route the navmesh cannot give becomes a straight line, so a walk across a
    /// gap in the loaded navmesh still moves.
    func walkRoute(
        to target: AgentWalkTarget, from feet: SIMD3<Float>
    ) throws(AgentFailure) -> AgentWalkRoute {
        let goal = try walkGoal(target)
        var query = NavigationPathQuery(start: feet, target: goal)
        query.goalRadius = WalkGoal.radius
        switch game.streamer.findPath(query) {
        case let .path(path):
            var points = path.waypoints
            if points.last.map({ simd_distance($0, goal) > 1 }) ?? true {
                points.append(goal)
            }
            return AgentWalkRoute(waypoints: points, onNavmesh: true)
        case .miss:
            return AgentWalkRoute(waypoints: [goal], onNavmesh: false)
        }
    }

    private func walkGoal(_ target: AgentWalkTarget) throws(AgentFailure) -> SIMD3<Float> {
        switch target {
        case let .point(point):
            return point
        case let .reference(text):
            let reference = try hub.resolveReference(text)
            if let actor = game.actorWorld.combatActor(key: reference.key) {
                return actor.feet
            }
            let entry = game.streamer.referenceEntry(key: reference.key)
            guard
                let position = entry?.placedReference?.placement.position
                ?? entry?.placedActor?.placement.position
            else { throw AgentFailure(.notFound, "input.walk: the reference is not loaded") }
            return position
        }
    }
}

/// A path that ends this close to the goal is good enough; the last straight step
/// covers the rest.
private enum WalkGoal {
    static let radius: Float = 64
}
