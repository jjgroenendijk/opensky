// The route a quest marker follows from the player to a target: a cheapest path over
// the teleport doors. Pure: the door table and each door's state are passed in.
// See docs/skyrim/formats/quest-records.md, objective targets.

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

    /// The player may pass an enabled, accessible door that the player or one of their
    /// factions owns, that is unlocked, whose key the player carries, or whose lock is
    /// pickable while the player carries a lockpick.
    public init(
        isEnabled: Bool,
        isInaccessible: Bool,
        isOwnedByPlayer: Bool = false,
        lock: ReferenceLockState?,
        carries: (QuestRouteItem) -> Bool
    ) {
        self.isEnabled = isEnabled
        guard isEnabled, !isInaccessible else {
            mayPass = false
            return
        }
        guard !isOwnedByPlayer, let lock, lock.isLocked else {
            mayPass = true
            return
        }
        if let key = lock.key, carries(.key(key)) {
            mayPass = true
        } else {
            mayPass = LockDifficulty(level: lock.level).isPickable && carries(.lockpick)
        }
    }

    /// `fLeveledLockMult`.
    public static let leveledLockMultiplier: Float = 1.5
    public static let leveledLockMaximum = 99

    /// A leveled lock's level: the stored level plus the player's level times
    /// `fLeveledLockMult`, at most 99. A lock that requires a key keeps 255.
    public static func lockLevel(_ level: UInt8, isLeveled: Bool, playerLevel: Int) -> UInt8 {
        guard isLeveled, level != LockLevel.requiresKey.rawValue else { return level }
        let raised = Float(level) + Float(max(0, playerLevel)) * leveledLockMultiplier
        return UInt8(min(Int(raised), leveledLockMaximum))
    }
}

/// One door of a route, and the space it leads into.
nonisolated public struct QuestRouteLeg: Equatable, Sendable {
    public let door: ReferenceKey
    public let position: SIMD3<Float>
    public let into: PlacedSpace

    public init(door: ReferenceKey, position: SIMD3<Float>, into: PlacedSpace) {
        self.door = door
        self.position = position
        self.into = into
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

    /// The doors of the route from `start` to `goal`: empty in one space, nil when no
    /// route joins them. `state` says what each door is now.
    public func legs(
        from start: QuestRoutePoint,
        to goal: QuestRoutePoint,
        ignoresLocks: Bool,
        state: (ReferenceKey) -> QuestRouteDoorState
    ) -> [QuestRouteLeg]? {
        QuestRoute.plan(from: start, to: goal, doors: self) { door in
            QuestRoute.cost(of: door, state: state(door.key), ignoresLocks: ignoresLocks)
        }
    }
}

nonisolated public enum QuestRoute: Equatable, Sendable {
    /// The target is in the player's space.
    case direct
    /// The first door of the route, where the compass points. `mapPosition` is where the
    /// world map shows an interior target: the door where the route leaves its last
    /// exterior space. Nil for an exterior target, which the map shows itself.
    case door(ReferenceKey, position: SIMD3<Float>, mapPosition: SIMD3<Float>?)
    case unreachable

    /// What the marker does for a route from `start` over `legs`. When the first and the
    /// last exterior worldspace of the route have different top parents, no marker shows.
    public init(start: PlacedSpace, legs: [QuestRouteLeg]?, topParent: (String) -> String) {
        guard let legs else {
            self = .unreachable
            return
        }
        guard let first = legs.first else {
            self = .direct
            return
        }
        let spaces = [start] + legs.map(\.into)
        let worlds = spaces.compactMap { space -> String? in
            if case let .world(world) = space {
                return world
            }
            return nil
        }
        if let one = worlds.first, let two = worlds.last, topParent(one) != topParent(two) {
            self = .unreachable
            return
        }
        var mapPosition: SIMD3<Float>?
        if case .interior = spaces.last {
            let exit = spaces.dropLast().lastIndex { space in
                if case .world = space {
                    return true
                }
                return false
            }
            mapPosition = exit.map { legs[$0].position }
        }
        self = .door(first.door, position: first.position, mapPosition: mapPosition)
    }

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
    ) -> [QuestRouteLeg]? {
        if start.space == goal.space {
            return []
        }
        var search = Search(doors: doors, goal: goal)
        search.expand(from: start, cost: 0, via: nil, doorCost: cost)
        while let node = search.next() {
            guard let landing = doors.byKey[node.door.destination] else { continue }
            search.expand(from: landing.place, cost: node.cost, via: node, doorCost: cost)
        }
        return search.legs()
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
        let previous: ReferenceKey?
    }

    let doors: QuestRouteDoors
    let goal: QuestRoutePoint
    private var open: [ReferenceKey: Node] = [:]
    private var taken: [ReferenceKey: Node] = [:]
    private var bestCost = Float.infinity
    private var best: Node?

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
        taken[node.door.key] = node
        return node
    }

    mutating func expand(
        from point: QuestRoutePoint,
        cost: Float,
        via: Node?,
        doorCost: (QuestRouteDoor) -> Float?
    ) {
        if point.space == goal.space {
            let total = cost + simd_distance(point.position, goal.position)
            if total < bestCost, let via {
                bestCost = total
                best = via
            }
        }
        for door in doors.bySpace[point.space] ?? [] where taken[door.key] == nil {
            guard let extra = doorCost(door) else { continue }
            let total = cost + simd_distance(point.position, door.place.position) + extra
            if total < open[door.key]?.cost ?? .infinity {
                open[door.key] = Node(door: door, cost: total, previous: via?.door.key)
            }
        }
    }

    /// The doors of the best route, first door first.
    func legs() -> [QuestRouteLeg]? {
        guard var node = best else { return nil }
        var legs: [QuestRouteLeg] = []
        while true {
            guard let landing = doors.byKey[node.door.destination] else { return nil }
            legs.append(QuestRouteLeg(
                door: node.door.key, position: node.door.place.position, into: landing.place.space
            ))
            guard let previous = node.previous, let earlier = taken[previous] else { break }
            node = earlier
        }
        return legs.reversed()
    }
}
