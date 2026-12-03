// Routes for quest markers whose target stands in another space. The game plans a
// route again only after the player is moved, so a route is kept until then.
// See docs/formats/quest-records.md, objective targets.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// The door table and the routes planned since the player last changed place.
@MainActor
public final class QuestRouteCache {
    struct Key: Hashable {
        let anchor: ReferenceKey
        let space: PlacedSpace
        let ignoresLocks: Bool
    }

    var doors: QuestRouteDoors?
    var doorRecords: [ReferenceKey: TeleportDoorRecord] = [:]
    var routes: [Key: QuestRoute] = [:]
    var playerSpace: PlacedSpace?
    var arrival: SIMD3<Float>?

    public init() {}
}

extension MapQuestsAdapter {
    /// The marker on the first door of the route when the target is in another space.
    func routed(_ marker: QuestTargetMarker, from player: SIMD3<Float>?) -> QuestTargetMarker? {
        guard
            currentPosition(of: marker.anchor) == nil, let player,
            let playerSpace, let lookup = game.streamer.placedRecords,
            let space = unloadedSpace(of: marker.anchor, lookup: lookup)
        else { return marker }
        forgetRoutesAfterAMove(playerSpace)
        let key = QuestRouteCache.Key(
            anchor: marker.anchor, space: space, ignoresLocks: marker.ignoresLocks
        )
        let route = routes.routes[key] ?? plan(
            from: QuestRoutePoint(space: playerSpace, position: player),
            to: QuestRoutePoint(space: space, position: marker.position),
            ignoresLocks: marker.ignoresLocks, lookup: lookup
        )
        routes.routes[key] = route
        switch route {
        case .direct:
            return marker
        case let .door(_, position):
            var routed = QuestTargetMarker(
                quest: marker.quest, objective: marker.objective, text: marker.text,
                anchor: marker.anchor, position: position
            )
            routed.isDoor = true
            routed.ignoresLocks = marker.ignoresLocks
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

    private func plan(
        from start: QuestRoutePoint, to goal: QuestRoutePoint,
        ignoresLocks: Bool, lookup: PlacedRecordLookup
    ) -> QuestRoute {
        let doors = doorTable(lookup: lookup)
        var check = DoorPassCheck(adapter: self)
        return doors.route(from: start, to: goal, ignoresLocks: ignoresLocks) { key in
            check.state(of: routes.doorRecords[key])
        }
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

/// Whether the player may pass a door now: its lock, the player's keys and lockpicks.
/// The player's items are read once per plan.
@MainActor
private struct DoorPassCheck {
    let adapter: MapQuestsAdapter
    private var inventory: InventoryConditionResolution?

    init(adapter: MapQuestsAdapter) {
        self.adapter = adapter
    }

    mutating func state(of door: TeleportDoorRecord?) -> QuestRouteDoorState {
        guard let door else { return QuestRouteDoorState(isEnabled: false, mayPass: false) }
        let world = adapter.game.worldState
        return QuestRouteDoorState(
            isEnabled: world.component(ReferenceEnableState.self, for: door.key)?.isEnabled
                ?? !door.reference.isInitiallyDisabled,
            isInaccessible: door.reference.isInaccessible,
            lock: ReferenceLockState.resolve(
                baseline: door.reference.lock,
                delta: world.component(ReferenceLockState.self, for: door.key)
            )
        ) { item in
            switch item {
            case let .key(key): carried(key)
            case .lockpick: adapter.game.menuRecords?.lockpickItem.map { carried($0) } ?? false
            }
        }
    }

    private mutating func carried(_ item: FormID) -> Bool {
        let items = inventory ?? adapter.game.runtimeState.conditionContext().inventory
        inventory = items
        return (items.count(of: item, in: .player) ?? 0) > 0
    }
}
