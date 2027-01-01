// The ground of an exterior cell that may not be loaded: its land, or its water where that is
// higher. See docs/skyrim/ai/npc-door-travel.md#the-point-of-an-in-cell-location.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyRenderCore

nonisolated extension PlacedRecordLookup {
    /// The height below which nothing stands at `point` of the exterior CELL `formID`: the
    /// higher of its land and its water. Nil for an interior and where the cell has neither.
    public func groundHeight(inCell formID: FormID, at point: SIMD2<Float>) -> Float? {
        guard
            let cell = cellRecord(formID), cell.grid != nil,
            let world = worldFormID(holding: formID), let worldspace = worldspaceRecord(world)
        else { return nil }
        let source = landSource(of: worldspace)
        let water: Float? = switch cell.waterHeight {
        case .noWater: nil
        case let .height(height): height
        case nil: source.defaultWaterHeight
        }
        return [
            landHeight(of: cell, in: worldspace, source: source, at: point),
            cell.flags.contains(.hasWater) ? water : nil
        ].compactMap(\.self).filter(\.isFinite).max()
    }

    /// Whether two worldspaces are one land: the same one, or a child that uses its parent's.
    public func sharesLand(_ first: String, _ second: String) -> Bool {
        if first.lowercased() == second.lowercased() {
            return true
        }
        guard let own = landWorldspace(of: first) else { return false }
        return own == landWorldspace(of: second)
    }

    /// The worldspace whose land the worldspace `editorID` has: itself, or a parent.
    public func landWorldspace(of editorID: String) -> FormID? {
        worldspace(editorID: editorID).map { landSource(of: $0).formID }
    }

    /// The cell's own LAND, else the LAND of the same square in the world it takes its land
    /// from, else that world's default height.
    private func landHeight(
        of cell: Cell, in worldspace: Worldspace, source: Worldspace, at point: SIMD2<Float>
    ) -> Float? {
        guard let grid = cell.grid, !worldspace.flags.contains(.noLandscape) else { return nil }
        let square = CellCoordinate(x: grid.x, y: grid.y)
        var heights = index.landHeights(ofCell: cell.formID, in: worldspace.formID, at: square)
        if
            heights == nil, source.formID != worldspace.formID,
            let shared = index.gridCell(ofWorld: source.formID, at: square)
        {
            heights = index.landHeights(ofCell: shared.formID, in: source.formID, at: square)
        }
        guard let heights else { return source.defaultLandHeight }
        // A quad the cell hides still gives its height.
        return TerrainHeightField(coordinate: square, heights: heights)?.sample(at: point)?.height
    }

    /// The world that holds `worldspace`'s land data: itself, or a parent it takes it from.
    private func landSource(of worldspace: Worldspace) -> Worldspace {
        var parents: [UInt32: Worldspace] = [:]
        var next = worldspace.parent
        while let id = next, parents[id.rawValue] == nil, let parent = worldspaceRecord(id) {
            parents[id.rawValue] = parent
            next = parent.parent
        }
        return worldspace.source(of: .useLandData, in: parents)
    }
}
