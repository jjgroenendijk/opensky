// Measures the local map's boxes when the player reaches a new interior or centre cell.

import OpenSkyCells
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkyTerrain
import OpenSkyWorldInterface

extension CellStreamer {
    /// Runs before the update moves the grid, and takes the cells that are in. A grid that
    /// loads from nothing is waited for, as behind the game's loading screen.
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
        gridWasResolved = gridWasResolved || coverage.nearGridResolved
        guard !areaBounds.isMeasured(place), gridWasResolved else { return }
        areaBounds.measure(place, cells: grid.desiredCells.compactMap { coordinate in
            (composition.cells[coordinate] ?? stagedCells[coordinate]).map { Self.measured($0) }
        })
    }

    private static func measured(_ scene: CellScene) -> LoadedAreaBounds.Cell {
        .init(
            land: scene.terrainHeightField.flatMap { $0.hasLandscape ? $0.bounds : nil },
            fixedBodies: scene.staticCollision.fixedBodyBounds
        )
    }
}
