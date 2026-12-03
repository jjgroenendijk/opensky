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

    public init(game: any MapQuestsHost, routes: QuestRouteCache = QuestRouteCache()) {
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
    public func questTargets(from player: SIMD3<Float>?) -> [QuestTargetMarker] {
        guard let runtime = game.journal.runtime else { return [] }
        let requests = runtime.trackedQuests().flatMap { quest in
            guard let state = attempt({ try runtime.state(of: quest.formID) }) else {
                return [QuestTargetRequest]()
            }
            return QuestTargetResolver.requests(
                quest: quest, state: state, showsMisc: runtime.showsMiscObjectives,
                text: { [self] in game.mapWorld.text($0.displayText) ?? "Objective \($0.index)" },
                conditionsPass: questTargetCheck(quest: quest.formID, runtime: runtime)
            )
        }
        let markers = QuestTargetResolver.resolve(
            requests,
            alias: { quest, alias in
                runtime.aliasReference(alias: UInt32(bitPattern: alias), in: quest)
            },
            place: { key in
                (currentPosition(of: key) ?? unloadedPosition(of: key))
                    .map { .placed(position: $0, cell: nil) }
            }
        )
        return markers.compactMap { routed($0, from: player) }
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
