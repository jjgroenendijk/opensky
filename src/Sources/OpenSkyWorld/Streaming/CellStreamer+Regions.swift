// The regions the player stands in, for conditions that ask about them.

import OpenSkyCells
public import OpenSkyFormatsESM
import OpenSkyTerrain

extension CellStreamer {
    /// The REGN records over the exterior cell at the grid centre; empty indoors.
    public var playerRegions: [FormID] {
        guard interiorScene == nil else { return [] }
        return composition.cells[grid.center]?.regions ?? []
    }

    /// The `FULL` names of the player's cell and its worldspace.
    public var playerCellNames: (cell: LString?, world: LString?) {
        let scene = interiorScene ?? composition.cells[grid.center]
        return (scene?.cellName, scene?.worldspaceName)
    }
}
