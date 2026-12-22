// Measures the local map's boxes when the player reaches a new interior or centre cell.

import OpenSkyCells
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkyTerrain
import OpenSkyWorldInterface

extension CellStreamer {
    /// An exterior waits for its whole grid, because its cells load one after another.
    func measureAreaBounds() {
        if let interiorScene {
            areaBounds.measure(
                .init(worldspace: nil, cell: interiorScene.location),
                cells: [Self.measured(interiorScene)]
            )
            return
        }
        let place = LoadedAreaBounds.Place(
            worldspace: worldspaceEditorID, cell: .exterior(grid.center)
        )
        guard !areaBounds.isMeasured(place), coverage.nearGridResolved else { return }
        areaBounds.measure(place, cells: grid.desiredCells.compactMap { coordinate in
            (composition.cells[coordinate] ?? stagedCells[coordinate]).map { Self.measured($0) }
        })
    }

    private static func measured(_ scene: CellScene) -> LoadedAreaBounds.Cell {
        .init(
            land: scene.terrainHeightField?.bounds,
            fixedBodies: scene.staticCollision.fixedBodyBounds
        )
    }
}
