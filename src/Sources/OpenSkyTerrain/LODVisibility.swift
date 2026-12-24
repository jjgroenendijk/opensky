// A cell's visibility data (`TVDT`): one bit per node of the world's distant LOD tree. The
// player's cell and its 8 neighbours decide which LOD blocks draw. See
// docs/skyrim/world/distant-lod.md#visibility-data.

public import Foundation
public import OpenSkyFormatsCore
public import OpenSkyFormatsMesh

/// The node numbering of a world's distant LOD tree: one stride-wide root block, split into four
/// down to the lowest level, numbered in pre-order south-west, north-west, south-east, north-east.
nonisolated public struct LODVisibilityTree: Equatable, Sendable {
    public let origin: CellCoordinate
    public let stride: Int32
    public let minimumLevel: Int32

    public init(settings: LODSettings) {
        origin = settings.origin
        stride = settings.stride
        minimumLevel = settings.minimumLevel
    }

    /// How many nodes a block of `size` holds, itself included.
    func nodeCount(size: Int32) -> Int {
        size > minimumLevel ? 1 + 4 * nodeCount(size: size / 2) : 1
    }

    /// The numbers of the nodes from the root down to the block of `level` at `blockOrigin`,
    /// or nil for a block outside the tree or of a size the tree never reaches.
    public func path(level: Int32, blockOrigin: CellCoordinate) -> [Int]? {
        var size = stride
        var corner = origin
        var number = 0
        var path = [0]
        while size > level {
            guard size > minimumLevel else { return nil }
            let half = size / 2
            let east = blockOrigin.x >= corner.x + half
            let north = blockOrigin.y >= corner.y + half
            let child = (east ? 2 : 0) + (north ? 1 : 0)
            number += 1 + child * nodeCount(size: half)
            corner = CellCoordinate(
                x: corner.x + (east ? half : 0),
                y: corner.y + (north ? half : 0)
            )
            size = half
            path.append(number)
        }
        let inside = size == level && corner == blockOrigin
        return inside ? path : nil
    }
}

/// One cell's `TVDT` bits. A cell with no data sees every node.
nonisolated public struct LODVisibilityBits: Equatable, Sendable {
    let data: Data?

    public init(_ data: Data?) {
        self.data = data
    }

    public static let all = Self(nil)

    /// Bit `node` of 32-bit little-endian word `node / 32`; a bit past the end is not visible.
    public func sees(_ node: Int) -> Bool {
        guard let data else { return true }
        let byte = node / 8
        guard node >= 0, byte < data.count else { return false }
        return data[data.startIndex + byte] & (1 << UInt8(node % 8)) != 0
    }
}

/// Which distant LOD blocks draw from the player's cell. `nil` turns the test off.
nonisolated public struct LODCellVisibility: Equatable, Sendable {
    public let tree: LODVisibilityTree
    public let cell: CellCoordinate
    /// The player's own cell.
    public let own: LODVisibilityBits
    /// The 8 neighbours; a missing or not ready one sees everything.
    public let neighbours: [LODVisibilityBits]

    /// These nodes always show for a player's cell with x at most -9 and y at least 23.
    static let alwaysSeen: Set = [1581, 1582, 1586]

    public init(
        tree: LODVisibilityTree, cell: CellCoordinate, own: LODVisibilityBits,
        neighbours: [LODVisibilityBits]
    ) {
        self.tree = tree
        self.cell = cell
        self.own = own
        self.neighbours = neighbours
    }

    /// The neighbours of `cell` in the order the bits are taken; the caller looks each up.
    public static func neighbourCells(of cell: CellCoordinate) -> [CellCoordinate] {
        [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)].map {
            CellCoordinate(x: cell.x + Int32($0.0), y: cell.y + Int32($0.1))
        }
    }

    private func seen(_ node: Int, from bits: LODVisibilityBits) -> Bool {
        bits.sees(node) || (cell.x <= -9 && cell.y >= 23 && Self.alwaysSeen.contains(node))
    }

    /// Whether the tree walk reaches the node: every node on its path is seen from the player's
    /// cell or a neighbour.
    func visits(_ path: [Int]) -> Bool {
        path.allSatisfy { node in
            ([own] + neighbours).contains { seen(node, from: $0) }
        }
    }

    /// Whether a block draws. A land block also needs its bit in the player's own cell.
    public func draws(level: Int32, blockOrigin: CellCoordinate, isLand: Bool) -> Bool {
        guard let path = tree.path(level: level, blockOrigin: blockOrigin) else { return true }
        guard visits(path) else { return false }
        return !isLand || path.last.map { seen($0, from: own) } ?? true
    }

    func draws(_ block: DistantLODBlock) -> Bool {
        draws(level: block.level, blockOrigin: block.origin, isLand: block.kind == .terrain)
    }
}

/// The `TVDT` of the player's cell and its 8 neighbours, gathered where the cells are known. A
/// nil entry sees everything.
nonisolated public struct LODVisibilityInput: Equatable, Sendable {
    public let cell: CellCoordinate
    public let own: Data?
    /// In the order of `LODCellVisibility.neighbourCells(of:)`.
    public let neighbours: [Data?]

    public init(cell: CellCoordinate, own: Data?, neighbours: [Data?]) {
        self.cell = cell
        self.own = own
        self.neighbours = neighbours
    }
}

nonisolated extension LODCellVisibility {
    public init(settings: LODSettings, input: LODVisibilityInput) {
        self.init(
            tree: LODVisibilityTree(settings: settings), cell: input.cell,
            own: LODVisibilityBits(input.own),
            neighbours: input.neighbours.map(LODVisibilityBits.init)
        )
    }
}
