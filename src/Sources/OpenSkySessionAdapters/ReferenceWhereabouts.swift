// Where a reference that a condition names is now, loaded or not
// (docs/skyrim/scripting/condition-functions-unloaded.md#where-the-actor-is).

import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPerceptionInterface
import OpenSkyPlayer
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

@MainActor
struct ReferenceWhereabouts {
    let game: any RuntimeStateConditionReadsHost
    let core: RuntimeStateCoreAdapter

    /// Nil when nothing places the reference, or when its worldspace is not known.
    func standing(of key: ReferenceKey) -> ReferenceStanding? {
        let streamer = game.streamer
        if key == .player {
            return game.gameSession.flatMap { session in
                space(at: streamer.currentCellLocation, worldspace: streamer.residentWorldspace)
                    .map {
                        ReferenceStanding(
                            position: session.walkController.feetPosition, space: $0
                        )
                    }
            }
        }
        guard let now = game.scripts.bridge?.placement(of: key) else { return nil }
        let space = space(at: now.location, worldspace: now.worldspace)
        let isDeleted = now.state.deletion.isDeleted
        guard space != nil || isDeleted else { return nil }
        let isLoaded = streamer.referenceEntry(key: key) != nil
        return ReferenceStanding(
            position: streamer.npcTransform(for: key)?.position
                ?? now.state.transform.position,
            space: isDeleted ? nil : space,
            isUnloadedActor: !isLoaded && UnloadedActor(key: key, streamer: streamer) != nil
        )
    }

    /// Nil for a reference that a loaded cell holds.
    func unloadedPlace(of key: ReferenceKey) -> UnloadedPlace? {
        guard
            key != .player, game.streamer.referenceEntry(key: key) == nil,
            let records = game.streamer.placedRecords,
            let now = game.scripts.bridge?.placement(of: key)
        else { return nil }
        switch now.location {
        case let .interior(cell)?:
            let place = records.locationKey(at: .interior(cell), worldspace: nil)
            return UnloadedPlace(
                interior: cell, worldspace: nil, location: place.flatMap(core.location(of:))
            )
        case .exterior?:
            guard let world = now.worldspace.flatMap(records.worldspace(editorID:)) else {
                return nil
            }
            let square = CellCoordinate(containing: now.state.transform.position)
            return UnloadedPlace(
                interior: nil, worldspace: world.formID,
                location: core.unloadedLocation(of: CellLocationKey(
                    location: .exterior(square), locationLink: nil,
                    encounterZone: world.encounterZone,
                    ownerPluginName: FormIDResolver.loadOrderSpaceName,
                    worldspace: world.formID
                ))
            )
        case nil:
            return nil
        }
    }

    private func space(
        at location: CellSceneLocation?, worldspace: String?
    ) -> ReferenceStanding.Space? {
        switch location {
        case let .interior(cell)?: .interior(cell)
        case .exterior?:
            worldspace.flatMap { game.streamer.placedRecords?.landWorldspace(of: $0) }
                .map { .land($0) }
        case nil: nil
        }
    }
}
