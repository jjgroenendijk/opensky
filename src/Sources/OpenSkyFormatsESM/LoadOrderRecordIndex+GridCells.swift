// The exterior CELL at one grid square, read without an index of the whole worldspace.
// The block labels are in docs/skyrim/formats/esm.md.

public import OpenSkyFormatsCore

nonisolated extension LoadOrderRecordIndex {
    /// The winning exterior CELL of `world` at `grid`; nil where no plugin has one. The
    /// worldspace's persistent CELL is never the answer.
    public func gridCell(ofWorld world: FormID, at grid: CellCoordinate) -> Cell? {
        // A block label is only a hint, so a cell its label does not lead to gets a full search.
        gridCell(ofWorld: world, at: grid, byLabel: true)
            ?? gridCell(ofWorld: world, at: grid, byLabel: false)
    }

    private func gridCell(ofWorld world: FormID, at grid: CellCoordinate, byLabel: Bool) -> Cell? {
        for plugin in plugins.reversed() {
            guard let top = plugin.file.topGroup(of: "WRLD") else { continue }
            var skipped = SkippedRecords()
            for case let .group(children) in skipped.children(of: top)
                where children.kind == .worldChildren
            {
                guard
                    let label = children.parentFormID,
                    plugin.translation(FormID(stored: label)) == world
                else { continue }
                if let cell = winningCell(at: grid, in: children, of: plugin, byLabel: byLabel) {
                    return cell
                }
            }
        }
        return nil
    }

    private func winningCell(
        at grid: CellCoordinate, in group: ESMGroup, of plugin: LoadOrderPlugin,
        byLabel: Bool
    ) -> Cell? {
        var skipped = SkippedRecords()
        for child in skipped.children(of: group) {
            switch child {
            case let .group(block) where block.isExterior && (!byLabel || block.holds(grid)):
                if let cell = winningCell(at: grid, in: block, of: plugin, byLabel: byLabel) {
                    return cell
                }
            case let .record(record)
                where record.type == "CELL" && group.isExterior:
                // A later plugin can move or delete the cell this plugin has here.
                guard
                    let winner = self.record(withFormID: plugin.formID(of: record)),
                    !winner.record.isDeleted,
                    let cell = attempt({
                        try winner.decode { try Cell(record: $0, localized: winner.localized) }
                    }),
                    let found = cell.grid, found.x == grid.x, found.y == grid.y
                else { continue }
                return cell
            default:
                continue
            }
        }
        return nil
    }
}

nonisolated extension ESMGroup {
    fileprivate var isExterior: Bool {
        kind == .exteriorCellBlock || kind == .exteriorCellSubBlock
    }

    /// Whether this exterior block of 32 by 32 cells, or sub-block of 8 by 8, covers `cell`.
    fileprivate func holds(_ cell: CellCoordinate) -> Bool {
        let shift: Int32
        switch kind {
        case .exteriorCellBlock: shift = 5
        case .exteriorCellSubBlock: shift = 3
        default: return false
        }
        guard let grid else { return false }
        return Int32(grid.x) == cell.x >> shift && Int32(grid.y) == cell.y >> shift
    }
}
