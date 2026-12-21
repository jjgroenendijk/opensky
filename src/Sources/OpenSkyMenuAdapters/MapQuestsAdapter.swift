import Foundation
import OpenSkyActorsInterface
import OpenSkyCamera
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenus
public import OpenSkyMenusInterface
import OpenSkyNavigation
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyQuestsInterface
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `MapQuestsAdapter` reads from the session.
@MainActor
public protocol MapQuestsHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var mapWorld: any MapWorldPort { get }
    var journal: any JournalPort { get }
    var runtimeState: any RuntimeStatePort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
    var menuRecords: (any MenuRecordsPort)? { get }
    var factions: any FactionPort { get }
    var progression: any ProgressionPort { get }
}

/// Part of `MapWorldAdapter`, over its own narrow host.
public struct MapQuestsAdapter {
    let game: any MapQuestsHost
    let routes: QuestRouteCache

    init(game: any MapQuestsHost, routes: QuestRouteCache = QuestRouteCache()) {
        self.game = game
        self.routes = routes
    }
}

extension MapQuestsAdapter {
    /// Displayed, unfinished objectives of every tracked quest, without routes.
    public var questTargets: [QuestTargetMarker] {
        questTargets(from: nil)
    }

    /// Each target in another space is routed from `player` and points at the route's
    /// first door.
    func questTargets(from player: SIMD3<Float>?) -> [QuestTargetMarker] {
        QuestTargets(owner: self).questTargets(from: player)
    }

    /// Where a loaded object or actor stands now: moved, or as the plugin placed it.
    func currentPosition(of key: ReferenceKey) -> SIMD3<Float>? {
        let streamer = game.streamer
        guard let entry = streamer.referenceEntry(key: key) else {
            return nil
        }
        let moved = streamer.npcTransform(for: key)
            ?? game.worldState.component(ReferenceTransformOverride.self, for: key)
        return moved?.position
            ?? entry.placedReference?.placement.position
            ?? entry.placedActor?.placement.position
    }

    private func questTargetCheck(
        quest: FormID, runtime: any QuestRuntimePort
    ) -> (Quest.Target) -> Bool {
        var context = game.runtimeState.conditionContext()
        context.formIDTranslation = runtime.quests.translation(of: quest)
        let evaluator = ConditionEvaluator(context: context)
        return { target in
            QuestTargetResolver.conditionsPass(target, quest: quest, evaluator: evaluator) {
                runtime.aliasReference(alias: UInt32(bitPattern: $0), in: quest)
            }
        }
    }
}

extension MapQuestsAdapter {
    /// Finds the quest targets and the routes to them.
    struct QuestTargets {
        let owner: MapQuestsAdapter
    }
}

extension MapQuestsAdapter.QuestTargets {
    /// Each target in another space is routed from `player` and points at the route's
    /// first door.
    func questTargets(from player: SIMD3<Float>?) -> [QuestTargetMarker] {
        guard let runtime = owner.game.journal.runtime else { return [] }
        let requests = runtime.trackedQuests().flatMap { quest in
            guard let state = attempt({ try runtime.state(of: quest.formID) }) else {
                return [QuestTargetRequest]()
            }
            return QuestTargetResolver.requests(
                quest: quest, state: state, showsMisc: runtime.showsMiscObjectives,
                text: { [self] in
                    owner.game.mapWorld.text($0.displayText) ?? "Objective \($0.index)"
                },
                conditionsPass: owner.questTargetCheck(quest: quest.formID, runtime: runtime)
            )
        }
        let markers = QuestTargetResolver.resolve(
            requests,
            alias: { quest, alias in
                runtime.aliasReference(alias: UInt32(bitPattern: alias), in: quest)
            },
            place: { key in
                (owner.currentPosition(of: key) ?? owner.unloadedPosition(of: key))
                    .map { .placed(position: $0, cell: nil) }
            }
        )
        return markers.compactMap { owner.routed($0, from: player) }
    }

    func navmeshLegs(
        from start: QuestRoutePoint, to goal: QuestRoutePoint,
        lookup: PlacedRecordLookup, check: inout MapQuestsAdapter.DoorPassCheck
    ) -> [QuestRouteLeg]? {
        guard
            let map = owner.game.streamer.navmeshRoutes,
            let first = owner.navmesh(at: start, lookup: lookup),
            let last = owner.navmesh(at: goal, lookup: lookup)
        else { return nil }
        let steps = map.route(
            from: NavigationRouteEnd(navmesh: first, point: start.position),
            to: NavigationRouteEnd(navmesh: last, point: goal.position)
        ) { door in
            guard
                let key = lookup.referenceKey(of: door), let record = owner.routes.doorRecords[key],
                check.state(of: record).mayPass
            else { return nil }
            return record.isMinimalUse ? QuestRoute.extraDoorCost : 0
        }
        let worlds = owner.worldspaces(lookup: lookup)
        return steps?.compactMap { step -> QuestRouteLeg? in
            guard
                let door = step.door, let position = map.doors[door]?.position,
                let key = lookup.referenceKey(of: door),
                let into = map.nodes[step.navmesh].flatMap({ owner.space(of: $0.location, worlds) })
            else { return nil }
            return QuestRouteLeg(door: key, position: position, into: into)
        }
    }

    func doorTable(lookup: PlacedRecordLookup) -> QuestRouteDoors {
        if let doors = owner.routes.doors {
            return doors
        }
        let placements = owner.game.menuRecords?.locationStore?.persistentPlacements ?? []
        let records = placements.compactMap { placement -> TeleportDoorRecord? in
            guard
                case let .reference(reference) = placement.record,
                reference.teleportDestination != nil
            else { return nil }
            return lookup.teleportDoor(placement.key)
        }
        owner.routes.doorRecords = Dictionary(records.map { ($0.key, $0) }) { first, _ in first }
        let doors = QuestRouteDoors(records.map { record in
            QuestRouteDoor(
                key: record.key,
                place: QuestRoutePoint(
                    space: record.space, position: record.reference.placement.position
                ),
                destination: record.destination, isMinimalUse: record.isMinimalUse
            )
        })
        owner.routes.doors = doors
        return doors
    }
}
