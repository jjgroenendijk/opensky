// The walks of the loaded actors while time passes at once
// (docs/skyrim/actors/unloaded-actors.md#time-skips).

public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What a walk met in a skip, in order: its load doors, then the cell it ended in.
public struct NPCSkippedWalk {
    public let actor: ReferenceKey
    public let doors: [FormID]
    /// Set when the walk ended in another cell of the same space.
    public let handoff: NPCMovementPersistence?
}

extension NPCMover {
    /// Goes on along the path for `seconds`, from point to point, with no collision and no
    /// turning. A load door is used at once. The walk stops on the last point.
    mutating func skip(
        seconds: Float, cellAt: (SIMD3<Float>) -> CellSceneLocation?
    ) -> NPCSkippedWalk {
        hop = nil
        var emissions = NPCMoverEmissions()
        var left = max(speed(of: gait), 0) * max(seconds, 0)
        while left > 0, path.waypoints.indices.contains(waypointIndex) {
            let feet = controller.feetPosition
            let next = path.waypoints[waypointIndex]
            let leg = simd_distance(feet, next)
            let way = SIMD2(next.x - feet.x, next.y - feet.y)
            if simd_length(way) > 0 {
                yaw = atan2(way.y, way.x)
            }
            guard leg <= left else {
                stand(at: simd_mix(feet, next, SIMD3(repeating: left / leg)))
                break
            }
            left -= leg
            stand(at: next)
            let crossing = path.doorCrossings.first { $0.waypointIndex == waypointIndex }
            if let crossing {
                cross(crossing, emissions: &emissions)
            } else {
                waypointIndex += 1
            }
        }
        let doors = emissions.doors.map(\.reference)
        let cell = doors.isEmpty ? cellAt(controller.feetPosition) : nil
        let isElsewhere = cell != nil && currentCell != nil && cell != currentCell
        currentCell = cell ?? currentCell
        return NPCSkippedWalk(
            actor: actor, doors: doors,
            handoff: isElsewhere ? persistence(reason: .cellHandoff) : nil
        )
    }
}

extension NPCMovementRuntime {
    /// Walks every walker on for `seconds`. The caller tells the session what each one met.
    public mutating func skipWalks(
        seconds: Float, cellAt: (SIMD3<Float>) -> CellSceneLocation?
    ) -> [NPCSkippedWalk] {
        var skipped: [NPCSkippedWalk] = []
        for key in movers.keys.sorted() {
            guard var mover = movers[key] else { continue }
            skipped.append(mover.skip(seconds: seconds, cellAt: cellAt))
            movers[key] = mover
        }
        return skipped
    }
}
