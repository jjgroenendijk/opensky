// The name of the place a reference or a point is in, from the map names of the regions
// (docs/skyrim/formats/weather.md#regn).

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension MapSiteReads {
    /// Nil for a reference that is in no known cell.
    func placeName(of reference: ReferenceKey) -> String? {
        let streamer = game.streamer
        if let cell = streamer.cellLocation(of: reference) {
            return placeName(inLoaded: cell)
        }
        return streamer.pluginPlacement(of: reference).flatMap(placeName(notLoaded:))
    }

    func placeName(notLoaded placed: PluginPlacement) -> String? {
        let records = game.streamer.placedRecords
        switch placed.home {
        case let .interior(cell):
            return name(
                of: .loadedCell(
                    regions: [], name: text(records?.name(ofCell: cell))
                ),
                in: nil
            )
        case .exterior:
            let entry = placed.entry
            let world = placed.worldspace.flatMap { records?.worldspace(editorID: $0) }
            return (entry.placedReference?.placement ?? entry.placedActor?.placement)
                .map { placeName(at: $0.position, in: world) }
        }
    }

    private func placeName(inLoaded cell: CellSceneLocation) -> String {
        switch cell {
        case .interior:
            let scene = game.streamer.interiorScene
            return name(of: .loadedCell(regions: [], name: text(scene?.cellName)), in: nil)
        case let .exterior(square):
            let scene = game.streamer.composition.cells[square]
            return name(
                of: .loadedCell(regions: [], name: scene?.placeName), in: scene?.worldspaceName
            )
        }
    }

    /// The name where no cell is loaded.
    func placeName(at position: SIMD3<Float>, in worldspace: Worldspace?) -> String {
        let store = game.gameSession?.weather?.store
        let world = worldspace?.editorID.flatMap { store?.worldspaceByEditorID[$0] }
        let regions = world.map { world in
            store?.mapCandidates(
                store?.mapRegions(at: SIMD2(position.x, position.y), worldspace: FormID(world))
                    ?? [], text: { [weak self] in self?.text($0) }
            ) ?? []
        } ?? []
        return name(of: .point(regions: regions), in: worldspace?.name)
    }

    private func name(of source: RegionPlaceName.Source, in world: LString?) -> String {
        RegionPlaceName.name(
            of: source, worldName: text(world),
            wilderness: game.menuRecords.map {
                SaveTexts.resolve(store: $0.gameSettings) { [weak self] in self?.text($0) }
            }?.wilderness ?? RegionPlaceName.wilderness
        )
    }
}
