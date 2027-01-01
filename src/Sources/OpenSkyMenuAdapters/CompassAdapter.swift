// Where the things the compass marks stand in this frame, and the points of the floating
// quest markers (docs/skyrim/ui/compass-markers.md).

import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
public import OpenSkyMenusInterface
import OpenSkyPlayer
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `CompassAdapter` reads from the session.
@MainActor
public protocol CompassHost: AnyObject, SendableMetatype {
    var combat: any CombatPort { get }
    var dialogueWorld: any DialogueWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var menuRecords: (any MenuRecordsPort)? { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

public final class CompassAdapter {
    /// What the marker stands above its point, for a door that leads somewhere and for
    /// everything else.
    static let doorLift: Float = 64
    static let lift: Float = 20

    private let game: any CompassHost
    private let quests: MapQuestsAdapter
    /// The centre of each target's model, read off the main actor.
    private var modelCentres: AssetLoader<String, SIMD3<Float>>?

    public init(game: some CompassHost & MapQuestsHost) {
        self.game = game
        quests = MapQuestsAdapter(game: game)
    }

    /// Nil before a session runs.
    public func frame(of targets: [QuestCompassTarget]) -> CompassFrame? {
        guard let player = game.gameSession?.walkController.feetPosition else { return nil }
        let settings = game.menuRecords?.menuRecords?.mapSettings ?? .vanilla
        return CompassFrame(
            player: player,
            quests: targets.map { target in
                CompassQuestPoint(
                    position: position(of: target.reference) ?? target.position,
                    isDoor: target.isDoor, floating: floatingPoint(of: target.reference)
                )
            },
            enemies: (game.combat.loop?.fighters(against: .player) ?? [])
                .compactMap(position(of:)),
            locationReach: settings.compassDistance, fadeDistance: settings.fadeStartDistance
        )
    }

    private func position(of key: ReferenceKey) -> SIMD3<Float>? {
        quests.currentPosition(of: key) ?? quests.unloadedPosition(of: key)
    }

    private func floatingPoint(of key: ReferenceKey) -> SIMD3<Float>? {
        guard let entry = game.streamer.referenceEntry(key: key) else { return nil }
        let leads = entry.placedReference?.teleportDestination != nil
        let point = entry.placedReference.map { middle(of: $0, key: key) }
            ?? game.dialogueWorld.dialogueAimPoint(of: key)
        return point.map { $0 + SIMD3(0, 0, leads ? Self.doorLift : Self.lift) }
    }

    /// The middle of the object's model, or of its record's box until the model is read.
    private func middle(of placed: PlacedReference, key: ReferenceKey) -> SIMD3<Float> {
        let moved = game.worldState.component(ReferenceTransformOverride.self, for: key)
        let placement = moved?.placement ?? placed.placement
        guard let centre = localCentre(ofBase: placed.base) else { return placement.position }
        let point = MatrixMath.placement(
            position: placement.position, rotation: placement.rotation,
            scale: moved?.scale ?? placed.scale
        ) * SIMD4(centre, 1)
        return SIMD3(point.x, point.y, point.z)
    }

    private func localCentre(ofBase base: FormID) -> SIMD3<Float>? {
        guard
            let keywords = game.menuRecords?.locationKeywords,
            let id = keywords.resolvedID(base, fromPlugin: FormIDResolver.loadOrderSpaceName)
        else { return nil }
        // The keyword store holds every other kind of base, but no `STAT`.
        let statics = game.menuRecords?.presentationRecords
        if
            let model = keywords.modelPath(of: id) ?? statics?.model(ofStatic: id),
            !model.isEmpty, let centre = centre(ofModel: model)
        {
            return centre
        }
        let box = keywords.bounds(of: id) ?? statics?.bounds(ofStatic: id)
        return box.flatMap { $0.isEmpty ? nil : $0.centre }
    }

    private func centre(ofModel path: String) -> SIMD3<Float>? {
        if modelCentres == nil, let files = game.menuRecords?.scriptFileSystem {
            modelCentres = AssetLoader { try Self.centre(ofMeshAt: $0, in: files) }
        }
        guard let modelCentres else { return nil }
        let key = ActorResourcePath.meshPath(path)
        modelCentres.prefetch(key)
        modelCentres.drain()
        return modelCentres.value(for: key)
    }

    nonisolated static func centre(
        ofMeshAt path: String, in files: any GameFileSource
    ) throws -> SIMD3<Float> {
        let model = try NIFFile(data: files.contents(forPath: path)).model()
        guard let bounds = ModelBounds.containing(model: model) else {
            throw AssetLoadFailure(reason: "\(path) has no vertices")
        }
        return bounds.centre
    }
}
