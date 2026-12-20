// CELL MHDT: the highest point of each 128 by 128 unit square of an exterior cell.
// Layout: docs/skyrim/formats/world-records.md#how-the-game-uses-the-cell-extras.

public import Foundation
import OpenSkyFormatsCore

nonisolated public struct CellMaxHeights: Equatable, Sendable {
    /// Squares along each side of the cell.
    public static let squaresPerSide = 32
    /// The edge of one square, in game units.
    public static let squareSize: Float = 128
    public let offset: Float
    /// One byte per square, x-major: the west column of squares first, each column south
    /// to north.
    let heights: Data

    public init(data: Data) throws {
        var reader = BinaryReader(data)
        offset = try reader.readFloat32()
        heights = try reader.read(count: Self.squaresPerSide * Self.squaresPerSide)
    }

    /// The square `column` squares east and `row` squares north of the cell's south-west
    /// corner; nil outside the cell.
    public func height(column: Int, row: Int) -> Float? {
        let side = Self.squaresPerSide
        guard (0 ..< side).contains(column), (0 ..< side).contains(row) else { return nil }
        let byte = heights[heights.startIndex + column * side + row]
        return offset + Float(byte) * Self.squareSize
    }

    /// The highest square of the cell.
    public var highest: Float {
        offset + Float(heights.max() ?? 0) * Self.squareSize
    }
}
