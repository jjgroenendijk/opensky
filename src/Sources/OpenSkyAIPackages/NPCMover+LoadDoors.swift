// A walker at a load door of its path: it stands at the door until its door trip moves it to
// the arrival marker. See docs/skyrim/ai/npc-door-travel.md#at-the-door.

public import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

extension NPCMover {
    /// The next load door on the path; nil for a walker whose doors take no time.
    var loadDoorApproach: NPCLoadDoorApproach? {
        guard
            waitsAtLoadDoors, state == .moving, hop == nil,
            let crossing = path.doorCrossings.first(where: { $0.waypointIndex >= waypointIndex }),
            path.waypoints.indices.contains(crossing.waypointIndex)
        else { return nil }
        let feet = controller.feetPosition
        let line = [feet] + path.waypoints[waypointIndex ... crossing.waypointIndex]
        let length = zip(line, line.dropFirst()).reduce(Float(0)) { sum, leg in
            sum + simd_distance(SIMD2(leg.0.x, leg.0.y), SIMD2(leg.1.x, leg.1.y))
        }
        return NPCLoadDoorApproach(
            actor: actor, door: crossing.door, distance: length,
            separation: simd_distance(feet, path.waypoints[crossing.waypointIndex]),
            isAtDoor: isAtLoadDoor
        )
    }

    /// The walker reached a load door and waits for its trip.
    var isAtLoadDoor: Bool {
        waitsAtLoadDoors && path.waypoints.indices.contains(waypointIndex)
            && path.doorCrossings.contains { $0.waypointIndex == waypointIndex }
            && WalkReads(owner: self).isReached(path.waypoints[waypointIndex])
    }

    /// Goes through the next load door. A leader lands further, by `room`.
    mutating func passLoadDoor(
        room: NPCLeaderRoom?, clearTo: (SIMD3<Float>, SIMD3<Float>) -> NPCClearLine?,
        emissions: inout NPCMoverEmissions
    ) {
        guard let crossing = path.doorCrossings.first(where: { $0.waypointIndex >= waypointIndex })
        else { return }
        waypointIndex = crossing.waypointIndex
        cross(crossing, emissions: &emissions)
        if let room, !landOnPath(ahead: room.distance) {
            stand(at: room.point(from: controller.feetPosition, clearTo: clearTo))
        }
    }

    /// Puts the walker on the door's arrival point, the waypoint after the door.
    mutating func cross(_ crossing: NavigationDoorCrossing, emissions: inout NPCMoverEmissions) {
        emissions.doors.append((actor, crossing.door))
        if path.waypoints.indices.contains(waypointIndex + 1) {
            stand(at: path.waypoints[waypointIndex + 1])
            waypointIndex += 1
        }
        waypointIndex += 1
    }

    /// Moves the walker `ahead` units along its path. False when the path is too short. A path
    /// that takes another door before that leaves it on the arrival point.
    private mutating func landOnPath(ahead: Float) -> Bool {
        let nextDoor = path.doorCrossings.map(\.waypointIndex).filter { $0 >= waypointIndex }.min()
        let end = nextDoor ?? path.waypoints.count - 1
        guard waypointIndex <= end else { return false }
        var left = ahead
        var from = controller.feetPosition
        for index in waypointIndex ... end {
            let to = path.waypoints[index]
            let length = simd_distance(from, to)
            if left <= length, length > 0 {
                stand(at: from + (to - from) * (left / length))
                waypointIndex = index
                return true
            }
            left -= length
            from = to
        }
        return nextDoor != nil
    }

    private mutating func stand(at point: SIMD3<Float>) {
        controller.reset(cameraPosition: point + SIMD3(0, 0, capsule.eyeHeight))
    }
}

extension NPCMovementRuntime {
    /// Each walker that has a load door ahead, by actor.
    public func loadDoorApproaches() -> [NPCLoadDoorApproach] {
        movers.values.compactMap(\.loadDoorApproach).sorted { $0.actor < $1.actor }
    }

    /// Moves a walker through the load door it waits at. False when it no longer walks to it.
    @discardableResult
    public mutating func passLoadDoor(
        _ actor: ReferenceKey, door: FormID, room: NPCLeaderRoom?,
        clearTo: (SIMD3<Float>, SIMD3<Float>) -> NPCClearLine?
    ) -> Bool {
        guard var mover = movers[actor], mover.loadDoorApproach?.door == door else { return false }
        var emissions = NPCMoverEmissions()
        mover.passLoadDoor(room: room, clearTo: clearTo, emissions: &emissions)
        movers[actor] = mover
        publish(emissions, actor: actor)
        return true
    }
}
