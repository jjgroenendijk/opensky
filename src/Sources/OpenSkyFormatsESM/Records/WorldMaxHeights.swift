// WRLD MHDT: the coarse maximum height of each 2048-unit quarter of every cell in its
// bounds. Layout: docs/skyrim/formats/world-records.md#how-the-game-uses-the-worldspace-extras.

public import Foundation
import OpenSkyFormatsCore

nonisolated public struct WorldMaxHeights: Equatable, Sendable {
    public let minCell: SIMD2<Int32>
    public let maxCell: SIMD2<Int32>
    /// Four bytes per cell, X-major: south-west, south-east, north-west, north-east.
    let quarters: Data

    static let cellSize: Float = 4096

    public init(data: Data) throws {
        var reader = BinaryReader(data)
        let bounds = try (0 ..< 4).map { _ in try Int32(Int16(bitPattern: reader.readUInt16())) }
        minCell = SIMD2(bounds[0], bounds[1])
        maxCell = SIMD2(bounds[2], bounds[3])
        quarters = try reader.read(count: reader.bytesRemaining)
    }

    /// Nil outside the bounds.
    public func height(at point: SIMD2<Float>) -> Float? {
        let cell = SIMD2(
            Int32((point.x / Self.cellSize).rounded(.down)),
            Int32((point.y / Self.cellSize).rounded(.down))
        )
        guard
            cell.x >= minCell.x, cell.x <= maxCell.x, cell.y >= minCell.y, cell.y <= maxCell.y
        else { return nil }
        let rows = Int(maxCell.y - minCell.y) + 1
        let index = Int(cell.x - minCell.x) * rows + Int(cell.y - minCell.y)
        let offset = 4 * index + Self.quarter(point.x) + 2 * Self.quarter(point.y)
        guard offset < quarters.count else { return nil }
        return Float(quarters[quarters.startIndex + offset]) * 256 - 16384
    }

    /// 0 for the west or south half of the cell, 1 for the other. The game measures from
    /// zero by magnitude, so a negative coordinate flips, which puts -4096 in the east half.
    static func quarter(_ coordinate: Float) -> Int {
        let half = Int(abs(coordinate).truncatingRemainder(dividingBy: cellSize) / (cellSize / 2))
        return coordinate < 0 ? 1 - half : half
    }
}
