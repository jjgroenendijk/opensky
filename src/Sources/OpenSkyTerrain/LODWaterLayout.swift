// Where distant water goes: the LOD area of the worldspace, less a hole over the loaded
// cells, which draw their own water, and less the blocks the player's cell cannot see
// (docs/skyrim/world/distant-lod.md#visibility-data).

public import OpenSkyFormatsCore
public import OpenSkyFormatsMesh

nonisolated public enum LODWaterLayout {
    /// A block of cells: the south-west cell and the size in cells.
    public struct Rectangle: Equatable, Sendable {
        public let origin: CellCoordinate
        public let width: Int32
        public let height: Int32

        public init(origin: CellCoordinate, width: Int32, height: Int32) {
            self.origin = origin
            self.width = width
            self.height = height
        }

        func contains(_ cell: CellCoordinate) -> Bool {
            cell.x >= origin.x && cell.x < origin.x + width
                && cell.y >= origin.y && cell.y < origin.y + height
        }

        /// The rectangle cut in blocks of `level` cells a side; none for a level of 0.
        func blocks(level: Int32) -> [Rectangle] {
            guard level > 0 else { return [] }
            return (0 ..< height / level).flatMap { row in
                (0 ..< width / level).map { column in
                    let corner = CellCoordinate(
                        x: origin.x + column * level, y: origin.y + row * level
                    )
                    return Rectangle(origin: corner, width: level, height: level)
                }
            }
        }

        var cells: [CellCoordinate] {
            (origin.y ..< origin.y + height).flatMap { y in
                (origin.x ..< origin.x + width).map { CellCoordinate(x: $0, y: y) }
            }
        }
    }

    /// `area` is the whole LOD area; the hole is the bounding box of `hidden` inside it. The
    /// `unseen` cells are left out too. Each rectangle is a run of cells in one row, grown over
    /// the rows above that hold the same run.
    public static func rectangles(
        area: Rectangle, hidden: Set<CellCoordinate>, unseen: Set<CellCoordinate> = []
    ) -> [Rectangle] {
        let hole = hole(of: hidden, in: area)
        var closed: [Rectangle] = []
        var open: [Rectangle] = []
        for y in area.origin.y ..< area.origin.y + area.height {
            var next: [Rectangle] = []
            for run in runs(y: y, area: area, hole: hole, unseen: unseen) {
                if
                    let index = open.firstIndex(where: {
                        $0.origin.x == run.origin.x && $0.width == run.width
                    })
                {
                    let below = open.remove(at: index)
                    next.append(Rectangle(
                        origin: below.origin, width: below.width, height: below.height + 1
                    ))
                } else {
                    next.append(run)
                }
            }
            closed += open
            open = next
        }
        return closed + open
    }

    /// The cells whose water the player's cell cannot see: those of a node the tree walk does
    /// not reach. Water past the drawn blocks belongs to a block of the highest level.
    public static func unseenCells(
        blocks: [DistantLODBlock], settings: LODSettings, visibility: LODCellVisibility
    ) -> Set<CellCoordinate> {
        var unseen: Set<CellCoordinate> = []
        for block in blocks
            where block.kind == .terrain
            && !visibility.draws(level: block.level, blockOrigin: block.origin, isLand: false)
        {
            unseen.formUnion(block.cells)
        }
        let area = Rectangle(
            origin: settings.origin, width: settings.stride, height: settings.stride
        )
        for block in area.blocks(level: settings.levels.last ?? 0)
            where !visibility.draws(level: block.width, blockOrigin: block.origin, isLand: false)
        {
            unseen.formUnion(block.cells)
        }
        return unseen
    }

    /// The bounding box of the hidden cells inside the area; empty when there is none.
    private static func hole(of hidden: Set<CellCoordinate>, in area: Rectangle) -> Rectangle {
        let inside = hidden.filter(area.contains)
        guard
            let minX = inside.map(\.x).min(), let maxX = inside.map(\.x).max(),
            let minY = inside.map(\.y).min(), let maxY = inside.map(\.y).max()
        else { return Rectangle(origin: area.origin, width: 0, height: 0) }
        return Rectangle(
            origin: CellCoordinate(x: minX, y: minY), width: maxX - minX + 1,
            height: maxY - minY + 1
        )
    }

    /// The runs of drawn cells in row `y`, west to east, each one cell high.
    private static func runs(
        y: Int32, area: Rectangle, hole: Rectangle, unseen: Set<CellCoordinate>
    ) -> [Rectangle] {
        var runs: [Rectangle] = []
        var start: Int32?
        let end = area.origin.x + area.width
        for x in area.origin.x ... end {
            let cell = CellCoordinate(x: x, y: y)
            if x < end, !hole.contains(cell), !unseen.contains(cell) {
                start = start ?? x
            } else if let first = start {
                runs.append(Rectangle(
                    origin: CellCoordinate(x: first, y: y), width: x - first, height: 1
                ))
                start = nil
            }
        }
        return runs
    }
}
