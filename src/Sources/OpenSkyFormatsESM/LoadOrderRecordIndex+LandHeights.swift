// The LAND heights of one exterior cell, read without building the cell, for a place in a
// cell that is not loaded. See docs/skyrim/formats/land.md.

public import OpenSkyFormatsCore

nonisolated extension LoadOrderRecordIndex {
    /// The heights of the last plugin's LAND in `cell`, which sits at `grid` in `world`; nil
    /// when the cell has none, or when that LAND holds no heights.
    public func landHeights(
        ofCell cell: FormID, in world: FormID, at grid: CellCoordinate
    ) -> [Float]? {
        // A block label is only a hint, so a cell its label does not lead to gets a full search.
        guard
            let found = land(ofCell: cell, in: world, at: grid, byLabel: true)
            ?? land(ofCell: cell, in: world, at: grid, byLabel: false),
            !found.record.isDeleted,
            let land = attempt({ try found.decode(Land.init(record:)) }),
            land.flags.contains(.heightsAndNormals)
        else { return nil }
        return land.heightField?.heights
    }

    private func land(
        ofCell cell: FormID, in world: FormID, at grid: CellCoordinate, byLabel: Bool
    ) -> LoadOrderRecord? {
        for plugin in plugins.reversed() {
            for children in plugin.worldChildren(of: world) {
                if
                    let record = plugin.land(
                        ofCell: cell, in: children, at: byLabel ? grid : nil
                    )
                {
                    return LoadOrderRecord(record: record, plugin: plugin)
                }
            }
        }
        return nil
    }
}

nonisolated extension LoadOrderPlugin {
    /// This plugin's groups of cells of `world`.
    func worldChildren(of world: FormID) -> [ESMGroup] {
        guard let top = file.topGroup(of: "WRLD") else { return [] }
        var skipped = SkippedRecords()
        return skipped.children(of: top).compactMap { child in
            guard
                case let .group(group) = child, group.kind == .worldChildren,
                let label = group.parentFormID, translation(FormID(stored: label)) == world
            else { return nil }
            return group
        }
    }

    /// The LAND under `cell` somewhere in `group`; only the blocks that cover `grid`, if given.
    fileprivate func land(
        ofCell cell: FormID, in group: ESMGroup, at grid: CellCoordinate?
    ) -> ESMRecord? {
        var skipped = SkippedRecords()
        for child in skipped.children(of: group) {
            switch child {
            case let .record(record)
                where record.type == "LAND" && group.kind == .cellTemporaryChildren:
                return record
            case let .group(block) where block.isExterior:
                guard grid.map({ block.holds($0) }) ?? true else { continue }
                if let land = land(ofCell: cell, in: block, at: grid) {
                    return land
                }
            case let .group(children) where children.isOfCell:
                guard
                    let label = children.parentFormID,
                    translation(FormID(stored: label)) == cell
                else { continue }
                if let land = land(ofCell: cell, in: children, at: grid) {
                    return land
                }
            default:
                continue
            }
        }
        return nil
    }
}

nonisolated extension ESMGroup {
    fileprivate var isOfCell: Bool {
        kind == .cellChildren || kind == .cellTemporaryChildren
    }
}
