public import OpenSkyFormatsCore

/// Which exterior cells draw in full detail and which wait for their distant ring,
/// for `state frame` (docs/skyrim/world/cell-streaming.md, "Distant LOD and coverage").
nonisolated public struct CellCoverageReadout: Equatable, Sendable {
    /// The grid's center cell.
    public var center: CellCoordinate
    /// The cells the grid wants.
    public var wantedCells: Set<CellCoordinate>
    /// The full cells on screen.
    public var drawnCells: Set<CellCoordinate>
    /// Built cells that wait off screen for a ring that leaves them out.
    public var waitingCells: Set<CellCoordinate>
    /// The center of the ring on screen; nil when no ring draws.
    public var ringCenter: CellCoordinate?
    /// A ring is being built.
    public var ringBuilding: Bool
    /// Rings swapped in since the session started.
    public var ringSwaps: Int
    /// The cell whose visibility data filtered the last ring asked for; nil when it drew
    /// every block (docs/skyrim/world/distant-lod.md#visibility-data).
    public var lodVisibilityCell: CellCoordinate?
    /// The distant LOD blocks of the ring on screen.
    public var distantLODBlocks = 0
    /// Why the visibility test is off this frame; nil while it is on.
    public var lodVisibilityOff: LODVisibilityOff?

    public init(
        center: CellCoordinate, wantedCells: Set<CellCoordinate>, drawnCells: Set<CellCoordinate>,
        waitingCells: Set<CellCoordinate>, ringCenter: CellCoordinate?, ringBuilding: Bool,
        ringSwaps: Int
    ) {
        self.center = center
        self.wantedCells = wantedCells
        self.drawnCells = drawnCells
        self.waitingCells = waitingCells
        self.ringCenter = ringCenter
        self.ringBuilding = ringBuilding
        self.ringSwaps = ringSwaps
    }

    /// The fewest rings from `cell` to a wanted cell that is not drawn; nil when every
    /// wanted cell draws. 1 means a neighbour of `cell` shows LOD.
    public func nearestMissing(from cell: CellCoordinate) -> Int? {
        wantedCells.subtracting(drawnCells).map { other in
            Int(max(abs(Int64(other.x) - Int64(cell.x)), abs(Int64(other.y) - Int64(cell.y))))
        }.min()
    }
}

/// Why a cell's visibility data does not filter the distant ring.
nonisolated public enum LODVisibilityOff: String, Equatable, Sendable {
    case interior
    case noCamera
    /// The camera is outside the grid's centre cell.
    case cameraOutsideCell
    /// The centre cell is not loaded, or has no `MHDT`.
    case noHeights
    /// The camera is more than 2048 units above the cell's highest point.
    case cameraAboveCell
}
