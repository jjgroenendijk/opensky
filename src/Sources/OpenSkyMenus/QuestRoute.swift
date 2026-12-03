// The route a quest marker follows from the player to a target: a cheapest path over
// the teleport doors. Pure: the door table and each door's state are passed in.
// See docs/formats/quest-records.md, objective targets.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyInventoryInterface
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// A route walks freely inside one space, so a point is a space and a position.
nonisolated public struct QuestRoutePoint: Equatable, Sendable {
    public let space: PlacedSpace
    public let position: SIMD3<Float>

    public init(space: PlacedSpace, position: SIMD3<Float>) {
        self.space = space
        self.position = position
    }
}

/// A teleport door and the door it leads to.
nonisolated public struct QuestRouteDoor: Equatable, Sendable {
    public let key: ReferenceKey
    public let place: QuestRoutePoint
    public let destination: ReferenceKey
    /// `DOOR FNAM 0x08`.
    public let isMinimalUse: Bool

    public init(
        key: ReferenceKey, place: QuestRoutePoint, destination: ReferenceKey, isMinimalUse: Bool
    ) {
        self.key = key
        self.place = place
        self.destination = destination
        self.isMinimalUse = isMinimalUse
    }
}

/// What a door is now: disabled doors are skipped; a door the player may not pass
/// costs more unless the target ignores locks.
nonisolated public struct QuestRouteDoorState: Equatable, Sendable {
    public let isEnabled: Bool
    public let mayPass: Bool

    public init(isEnabled: Bool, mayPass: Bool) {
        self.isEnabled = isEnabled
        self.mayPass = mayPass
    }

    /// The player may pass an enabled, accessible door that is unlocked, whose key the
    /// player carries, or whose lock is pickable while the player carries a lockpick.
    public init(
        isEnabled: Bool,
        isInaccessible: Bool,
        lock: ReferenceLockState?,
        carries: (QuestRouteItem) -> Bool
    ) {
        self.isEnabled = isEnabled
        guard isEnabled, !isInaccessible else {
            mayPass = false
            return
        }
        guard let lock, lock.isLocked else {
            mayPass = true
            return
        }
        if let key = lock.key, carries(.key(key)) {
            mayPass = true
        } else {
            mayPass = LockDifficulty(level: lock.level).isPickable && carries(.lockpick)
        }
    }
}

/// What opens a locked door.
nonisolated public enum QuestRouteItem: Equatable, Sendable {
    case key(FormID)
    case lockpick
}

/// Every teleport door of the load order, grouped by the space it stands in.
nonisolated public struct QuestRouteDoors: Sendable {
    let bySpace: [PlacedSpace: [QuestRouteDoor]]
    let byKey: [ReferenceKey: QuestRouteDoor]

    public init(_ doors: [QuestRouteDoor]) {
        bySpace = Dictionary(grouping: doors, by: \.place.space)
        byKey = Dictionary(doors.map { ($0.key, $0) }) { first, _ in first }
    }

    /// The route from `start` to `goal`. `state` says what each door is now.
    public func route(
        from start: QuestRoutePoint,
        to goal: QuestRoutePoint,
        ignoresLocks: Bool,
        state: (ReferenceKey) -> QuestRouteDoorState
    ) -> QuestRoute {
        QuestRoute.plan(from: start, to: goal, doors: self) { door in
            QuestRoute.cost(of: door, state: state(door.key), ignoresLocks: ignoresLocks)
        }
    }
}

nonisolated public enum QuestRoute: Equatable, Sendable {
    /// The target is in the player's space.
    case direct
    /// The first door of the route, where the compass points.
    case door(ReferenceKey, position: SIMD3<Float>)
    case unreachable

    /// `fMinimalUsePathingCost`: added for a Minimal Use door, and for a door the
    /// player may not pass when the target does not ignore locks.
    public static let extraDoorCost: Float = 409_600

    /// Dijkstra over doors. A node is a door taken; its cost is the walk so far, and
    /// the walk goes on from the door it leads to.
    static func plan(
        from start: QuestRoutePoint,
        to goal: QuestRoutePoint,
        doors: QuestRouteDoors,
        cost: (QuestRouteDoor) -> Float?
    ) -> QuestRoute {
        if start.space == goal.space {
            return .direct
        }
        var search = Search(doors: doors, goal: goal)
        search.expand(from: start, cost: 0, first: nil, doorCost: cost)
        while let node = search.next() {
            guard let landing = doors.byKey[node.door.destination] else { continue }
            search.expand(
                from: landing.place, cost: node.cost, first: node.first, doorCost: cost
            )
        }
        return search.best.map { .door($0.key, position: $0.place.position) } ?? .unreachable
    }

    /// Nil for a door the route may not use.
    static func cost(
        of door: QuestRouteDoor, state: QuestRouteDoorState, ignoresLocks: Bool
    ) -> Float? {
        guard state.isEnabled else { return nil }
        var cost: Float = 0
        if !state.mayPass, !ignoresLocks {
            cost += extraDoorCost
        }
        if door.isMinimalUse {
            cost += extraDoorCost
        }
        return cost
    }
}

nonisolated private struct Search {
    struct Node {
        let door: QuestRouteDoor
        let cost: Float
        let first: QuestRouteDoor
    }

    let doors: QuestRouteDoors
    let goal: QuestRoutePoint
    private var open: [ReferenceKey: Node] = [:]
    private var closed: Set<ReferenceKey> = []
    private var bestCost = Float.infinity
    private(set) var best: QuestRouteDoor?

    init(doors: QuestRouteDoors, goal: QuestRoutePoint) {
        self.doors = doors
        self.goal = goal
    }

    /// The open node with the lowest cost, while it can still beat the best route.
    mutating func next() -> Node? {
        guard
            let node = open.values.min(by: { $0.cost < $1.cost }), node.cost < bestCost
        else { return nil }
        open[node.door.key] = nil
        closed.insert(node.door.key)
        return node
    }

    mutating func expand(
        from point: QuestRoutePoint,
        cost: Float,
        first: QuestRouteDoor?,
        doorCost: (QuestRouteDoor) -> Float?
    ) {
        if point.space == goal.space {
            let total = cost + simd_distance(point.position, goal.position)
            if total < bestCost, let first {
                bestCost = total
                best = first
            }
        }
        for door in doors.bySpace[point.space] ?? [] where !closed.contains(door.key) {
            guard let extra = doorCost(door) else { continue }
            let total = cost + simd_distance(point.position, door.place.position) + extra
            if total < open[door.key]?.cost ?? .infinity {
                open[door.key] = Node(door: door, cost: total, first: first ?? door)
            }
        }
    }
}
