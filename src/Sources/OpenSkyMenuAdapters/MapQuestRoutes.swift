// Routes for quest markers: first over the navmesh route map, then over the teleport
// doors. The game plans a route again only after the player is moved or the target
// changes place, so a route is kept until then.
// See docs/formats/quest-records.md, objective targets.

import Foundation
import OpenSkyConditions
import OpenSkyFactionsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyNavigation
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// The door table and the routes planned since the player last changed place.
@MainActor
final class QuestRouteCache {
    struct Key: Hashable {
        let anchor: ReferenceKey
        let space: PlacedSpace
        /// The navmesh the target stands on, so a target that moves is routed again.
        let navmesh: FormID?
        let ignoresLocks: Bool
    }

    var doors: QuestRouteDoors?
    var worldspaces: WorldspaceTree?
    var doorRecords: [ReferenceKey: TeleportDoorRecord] = [:]
    var routes: [Key: QuestRoute] = [:]
    var playerSpace: PlacedSpace?
    var arrival: SIMD3<Float>?
    /// The route out to each map worldspace, planned since the player last changed place.
    var exits: [String: SIMD3<Float>?] = [:]

    init() {}
}

extension MapQuestsAdapter {
    /// The marker on the first door of the route, or on the target when the route takes
    /// no door. A loaded target stands in the player's space.
    func routed(_ marker: QuestTargetMarker, from player: SIMD3<Float>?) -> QuestTargetMarker? {
        guard let player, let playerSpace, let lookup = game.streamer.placedRecords else {
            return marker
        }
        let isLoaded = currentPosition(of: marker.anchor) != nil
        guard let space = isLoaded ? playerSpace : unloadedSpace(of: marker.anchor, lookup: lookup)
        else { return marker }
        forgetRoutesAfterAMove(playerSpace)
        let goal = QuestRoutePoint(space: space, position: marker.position)
        let key = QuestRouteCache.Key(
            anchor: marker.anchor, space: space, navmesh: navmesh(at: goal, lookup: lookup),
            ignoresLocks: marker.ignoresLocks
        )
        let route = routes.routes[key] ?? plan(
            from: QuestRoutePoint(space: playerSpace, position: player), to: goal,
            ignoresLocks: marker.ignoresLocks, lookup: lookup
        )
        routes.routes[key] = route
        switch route {
        case .direct:
            return marker
        case let .door(_, position, mapPosition):
            var routed = QuestTargetMarker(
                quest: marker.quest, objective: marker.objective, text: marker.text,
                anchor: marker.anchor, position: position
            )
            routed.isDoor = true
            routed.ignoresLocks = marker.ignoresLocks
            routed.mapPosition = mapPosition ?? marker.position
            return routed
        case .unreachable:
            return nil
        }
    }

    /// Where an unloaded persistent target stands: moved, or as the plugin placed it.
    func unloadedPosition(of key: ReferenceKey) -> SIMD3<Float>? {
        if let moved = game.worldState.component(ReferenceTransformOverride.self, for: key) {
            return moved.placement.position
        }
        let entry = game.streamer.placedRecords?.entry(for: key)
        return entry?.placedReference?.placement.position
            ?? entry?.placedActor?.placement.position
    }

    private var playerSpace: PlacedSpace? {
        let streamer = game.streamer
        guard streamer.isInterior else { return .world(streamer.worldspaceEditorID) }
        guard case let .interior(cell) = streamer.currentCellLocation else { return nil }
        return .interior(cell)
    }

    private func forgetRoutesAfterAMove(_ space: PlacedSpace) {
        let arrival = game.streamer.lastDoorArrival
        guard space != routes.playerSpace || arrival != routes.arrival else { return }
        routes.playerSpace = space
        routes.arrival = arrival
        routes.routes = [:]
        routes.exits = [:]
    }

    /// Where the player would appear on walking out into `worldspace`: the arrival point of
    /// the route's last door into it. Locks cost nothing more in this search.
    func exitArrival(into worldspace: String, from player: SIMD3<Float>) -> SIMD3<Float>? {
        guard let playerSpace, let lookup = game.streamer.placedRecords else { return nil }
        forgetRoutesAfterAMove(playerSpace)
        if let known = routes.exits[worldspace] {
            return known
        }
        let legs = planLegs(
            from: QuestRoutePoint(space: playerSpace, position: player),
            to: QuestRoutePoint(space: .world(worldspace), position: .zero),
            ignoresLocks: true, lookup: lookup
        ) ?? []
        let exit = legs.last { $0.into == .world(worldspace) }
        let arrival = exit.flatMap {
            (routes.doorRecords[$0.door] ?? lookup.teleportDoor($0.door))?
                .reference.teleportDestination?.placement.position
        }
        routes.exits[worldspace] = arrival
        return arrival
    }

    func unloadedSpace(of key: ReferenceKey, lookup: PlacedRecordLookup) -> PlacedSpace? {
        if let moved = game.worldState.component(ReferenceRelocation.self, for: key) {
            switch moved.location {
            case let .interior(cell): return .interior(cell)
            case .exterior: if let world = moved.worldspace {
                    return .world(world)
                }
            }
        }
        return lookup.placedSpace(of: key)
    }

    /// The navmesh route map first, where a door the player may not pass is refused;
    /// the door search only when that finds nothing.
    private func plan(
        from start: QuestRoutePoint, to goal: QuestRoutePoint,
        ignoresLocks: Bool, lookup: PlacedRecordLookup
    ) -> QuestRoute {
        let legs = planLegs(from: start, to: goal, ignoresLocks: ignoresLocks, lookup: lookup)
        let worlds = worldspaces(lookup: lookup)
        return QuestRoute(start: start.space, legs: legs, topParent: worlds.topParent(of:))
    }

    private func planLegs(
        from start: QuestRoutePoint, to goal: QuestRoutePoint,
        ignoresLocks: Bool, lookup: PlacedRecordLookup
    ) -> [QuestRouteLeg]? {
        let doors = doorTable(lookup: lookup)
        var check = DoorPassCheck(adapter: self, lookup: lookup)
        return navmeshLegs(from: start, to: goal, lookup: lookup, check: &check)
            ?? doors.legs(from: start, to: goal, ignoresLocks: ignoresLocks) { key in
                check.state(of: routes.doorRecords[key])
            }
    }

    private func navmeshLegs(
        from start: QuestRoutePoint, to goal: QuestRoutePoint,
        lookup: PlacedRecordLookup, check: inout DoorPassCheck
    ) -> [QuestRouteLeg]? {
        guard
            let map = game.streamer.navmeshRoutes,
            let first = navmesh(at: start, lookup: lookup),
            let last = navmesh(at: goal, lookup: lookup)
        else { return nil }
        let steps = map.route(
            from: NavigationRouteEnd(navmesh: first, point: start.position),
            to: NavigationRouteEnd(navmesh: last, point: goal.position)
        ) { door in
            guard
                let key = lookup.referenceKey(of: door), let record = routes.doorRecords[key],
                check.state(of: record).mayPass
            else { return nil }
            return record.isMinimalUse ? QuestRoute.extraDoorCost : 0
        }
        let worlds = worldspaces(lookup: lookup)
        return steps?.compactMap { step -> QuestRouteLeg? in
            guard
                let door = step.door, let position = map.doors[door]?.position,
                let key = lookup.referenceKey(of: door),
                let into = map.nodes[step.navmesh].flatMap({ space(of: $0.location, worlds) })
            else { return nil }
            return QuestRouteLeg(door: key, position: position, into: into)
        }
    }

    private func navmesh(at point: QuestRoutePoint, lookup: PlacedRecordLookup) -> FormID? {
        guard let map = game.streamer.navmeshRoutes else { return nil }
        switch point.space {
        case let .interior(cell):
            return map.navmesh(at: point.position, interior: cell)
        case let .world(world):
            return worldspaces(lookup: lookup).formID(of: world).flatMap {
                map.navmesh(at: point.position, world: $0)
            }
        }
    }

    private func space(of location: NavmeshLocation, _ worlds: WorldspaceTree) -> PlacedSpace? {
        switch location {
        case let .interior(cell): .interior(cell)
        case let .exterior(world, _, _): worlds.editorID(of: world).map { .world($0) }
        }
    }

    private func worldspaces(lookup: PlacedRecordLookup) -> WorldspaceTree {
        if let worlds = routes.worldspaces {
            return worlds
        }
        let worlds = lookup.worldspaceTree()
        routes.worldspaces = worlds
        return worlds
    }

    private func doorTable(lookup: PlacedRecordLookup) -> QuestRouteDoors {
        if let doors = routes.doors {
            return doors
        }
        let placements = game.menuRecords?.locationStore?.persistentPlacements ?? []
        let records = placements.compactMap { placement -> TeleportDoorRecord? in
            guard
                case let .reference(reference) = placement.record,
                reference.teleportDestination != nil
            else { return nil }
            return lookup.teleportDoor(placement.key)
        }
        routes.doorRecords = Dictionary(records.map { ($0.key, $0) }) { first, _ in first }
        let doors = QuestRouteDoors(records.map { record in
            QuestRouteDoor(
                key: record.key,
                place: QuestRoutePoint(
                    space: record.space, position: record.reference.placement.position
                ),
                destination: record.destination, isMinimalUse: record.isMinimalUse
            )
        })
        routes.doors = doors
        return doors
    }
}

extension MapQuestsAdapter {
    /// Whether the player may pass a door now: its owner, its lock, the player's keys and
    /// lockpicks. The player's items are read once per plan.
    @MainActor
    private struct DoorPassCheck {
        let adapter: MapQuestsAdapter
        let lookup: PlacedRecordLookup
        private var inventory: InventoryConditionResolution?
        private let factions: ActorFactionState?
        private let playerLevel: Int

        init(adapter: MapQuestsAdapter, lookup: PlacedRecordLookup) {
            self.adapter = adapter
            self.lookup = lookup
            factions = adapter.game.factions.memberships(of: .player)
            playerLevel = adapter.game.progression.leveling?.level ?? 1
        }

        mutating func state(of door: TeleportDoorRecord?) -> QuestRouteDoorState {
            guard let door else { return QuestRouteDoorState(isEnabled: false, mayPass: false) }
            let world = adapter.game.worldState
            var lock = ReferenceLockState.resolve(
                baseline: door.reference.lock,
                delta: world.component(ReferenceLockState.self, for: door.key)
            )
            if let stored = door.reference.lock, stored.level.rawValue == lock?.level {
                lock?.level = QuestRouteDoorState.lockLevel(
                    stored.level.rawValue, isLeveled: stored.isLeveled, playerLevel: playerLevel
                )
            }
            return QuestRouteDoorState(
                isEnabled: world.component(ReferenceEnableState.self, for: door.key)?.isEnabled
                    ?? !door.reference.isInitiallyDisabled,
                isInaccessible: door.reference.isInaccessible,
                isOwnedByPlayer: isOwnedByPlayer(door),
                lock: lock
            ) { item in
                switch item {
                case let .key(key): carried(key)
                case .lockpick: adapter.game.menuRecords?.lockpickItem.map { carried($0) } ?? false
                }
            }
        }

        /// The player owns the door or its cell, or is in the owning faction with the rank.
        private func isOwnedByPlayer(_ door: TeleportDoorRecord) -> Bool {
            guard let owner = lookup.owner(of: door) else { return false }
            if owner.isPlayer {
                return true
            }
            guard let rank = factions?.rank(in: owner.owner) else { return false }
            return Int32(rank) >= owner.requiredRank ?? 0
        }

        private mutating func carried(_ item: FormID) -> Bool {
            let items = inventory ?? adapter.game.runtimeState.conditionContext().inventory
            inventory = items
            return (items.count(of: item, in: .player) ?? 0) > 0
        }
    }
}
