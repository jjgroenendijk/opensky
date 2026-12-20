// The local map's fog: which 256-unit squares the player has seen. Outdoors a unit is
// a cell; indoors it is a 4096-unit block offset by 2048. See
// docs/skyrim/ui/local-map.md#fog.

import Foundation
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState
import simd

/// One unit of 16 by 16 fog squares: an exterior cell, or one block of an interior.
nonisolated public struct LocalMapFogUnit: Hashable, Sendable {
    public let cell: CellSceneLocation
    /// The interior block, each axis from -128 to 127; zero outdoors.
    public let block: SIMD2<Int8>

    public init(cell: CellSceneLocation, block: SIMD2<Int8> = .zero) {
        self.cell = cell
        self.block = block
    }

    /// The world point of the unit's south-west corner.
    public var origin: SIMD2<Float> {
        switch cell {
        case let .exterior(coordinate):
            SIMD2(Float(coordinate.x), Float(coordinate.y)) * LocalMapFogState.unitSize
        case .interior:
            SIMD2(Float(block.x), Float(block.y)) * LocalMapFogState.unitSize
                + LocalMapFogState.interiorBlockOffset
        }
    }
}

/// The squares the player has seen, one bit per square, 16 by 16 per unit, row by row
/// from the south-west corner. An exterior cell seen enough is kept as one mark.
nonisolated public struct LocalMapFogState: WorldStateComponent, Sendable {
    public static let side = 16
    public static let squareSize: Float = 256
    public static let unitSize: Float = 4096
    public static let interiorBlockOffset: Float = 2048
    /// `fSeenDataUpdateRadius`: a square shows once the player is this close to its corner.
    public static let revealRadius: Float = 1024
    /// `iNumBitsForFullySeen`: an exterior cell with this many squares seen is fully seen.
    public static let fullySeenCount = 248
    public static let blockRange = -128 ... 127

    public var squares: [LocalMapFogUnit: SIMD4<UInt64>]
    public var fullySeen: Set<CellCoordinate>

    public static var componentKind: WorldStateComponentKind {
        .localMapFog
    }

    public init(
        squares: [LocalMapFogUnit: SIMD4<UInt64>] = [:], fullySeen: Set<CellCoordinate> = []
    ) {
        self.squares = squares
        self.fullySeen = fullySeen
    }

    public func isSeen(_ unit: LocalMapFogUnit, column: Int, row: Int) -> Bool {
        if case let .exterior(coordinate) = unit.cell, fullySeen.contains(coordinate) {
            return true
        }
        guard let index = Self.index(column: column, row: row) else { return false }
        let words = squares[unit] ?? .zero
        return words[index >> 6] & (1 << UInt64(index & 63)) != 0
    }

    /// Squares seen in `unit`: all of them for a fully seen cell.
    public func seenCount(_ unit: LocalMapFogUnit) -> Int {
        if case let .exterior(coordinate) = unit.cell, fullySeen.contains(coordinate) {
            return Self.side * Self.side
        }
        let words = squares[unit] ?? .zero
        return (0 ..< 4).reduce(0) { $0 + words[$1].nonzeroBitCount }
    }

    /// Whether the square holding a world point is seen, for the fog drawing.
    public func isSeen(at point: SIMD2<Float>, interior: FormID?) -> Bool {
        let unit = Self.unit(at: point, interior: interior)
        let square = ((point - unit.origin) / Self.squareSize).rounded(.down)
        return isSeen(unit, column: Int(square.x), row: Int(square.y))
    }

    /// Reveals every square of `unit` whose south-west corner lies within the reveal
    /// radius of `point`. True when anything changed.
    @discardableResult
    public mutating func reveal(_ unit: LocalMapFogUnit, around point: SIMD2<Float>) -> Bool {
        if case let .exterior(coordinate) = unit.cell, fullySeen.contains(coordinate) {
            return false
        }
        var words = squares[unit] ?? .zero
        let before = words
        let origin = unit.origin
        let limit = Self.revealRadius * Self.revealRadius
        for row in 0 ..< Self.side {
            for column in 0 ..< Self.side {
                let corner = origin + SIMD2(Float(column), Float(row)) * Self.squareSize
                guard simd_distance_squared(corner, point) <= limit else { continue }
                let index = row * Self.side + column
                words[index >> 6] |= 1 << UInt64(index & 63)
            }
        }
        guard words != before else { return false }
        squares[unit] = words
        if case let .exterior(coordinate) = unit.cell, seenCount(unit) >= Self.fullySeenCount {
            squares[unit] = nil
            fullySeen.insert(coordinate)
        }
        return true
    }

    /// The unit that holds a world point: the exterior cell, or the interior's block.
    public static func unit(at point: SIMD2<Float>, interior: FormID?) -> LocalMapFogUnit {
        guard let interior else {
            let cell = (point / unitSize).rounded(.down)
            return LocalMapFogUnit(
                cell: .exterior(CellCoordinate(x: Int32(cell.x), y: Int32(cell.y)))
            )
        }
        let block = ((point - interiorBlockOffset) / unitSize).rounded(.down)
        let clamp = { (value: Float) in
            Int8(min(max(value, Float(blockRange.lowerBound)), Float(blockRange.upperBound)))
        }
        return LocalMapFogUnit(
            cell: .interior(interior),
            block: SIMD2(clamp(block.x), clamp(block.y))
        )
    }

    static func index(column: Int, row: Int) -> Int? {
        guard (0 ..< side).contains(column), (0 ..< side).contains(row) else { return nil }
        return row * side + column
    }
}

/// When and where the fog is revealed as the player walks.
nonisolated public enum LocalMapFogRule {
    /// The player's position snapped to the square grid; the check runs when it changes.
    public static func snapped(_ point: SIMD2<Float>) -> SIMD2<Int32> {
        let cell = (point / LocalMapFogState.squareSize).rounded(.down)
        return SIMD2(Int32(cell.x), Int32(cell.y))
    }

    /// The units the check visits: the player's own and the neighbours whose edge lies
    /// within the reveal radius, at most 4. Indoors with a turned north it visits all 3
    /// by 3 blocks around the player.
    public static func units(
        around point: SIMD2<Float>, interior: FormID?, turnedNorth: Bool
    ) -> [LocalMapFogUnit] {
        let home = LocalMapFogState.unit(at: point, interior: interior)
        let local = point - home.origin
        let radius = LocalMapFogState.revealRadius
        let size = LocalMapFogState.unitSize
        let stepX = local.x < radius ? -1 : local.x > size - radius ? 1 : 0
        let stepY = local.y < radius ? -1 : local.y > size - radius ? 1 : 0
        var steps: [SIMD2<Int>] = [.zero]
        if interior != nil, turnedNorth {
            steps = (-1 ... 1).flatMap { y in (-1 ... 1).map { SIMD2($0, y) } }
        } else {
            if stepX != 0 { steps.append(SIMD2(stepX, 0)) }
            if stepY != 0 { steps.append(SIMD2(0, stepY)) }
            if stepX != 0, stepY != 0 { steps.append(SIMD2(stepX, stepY)) }
        }
        return steps.compactMap { neighbour(of: home, step: $0) }
    }

    private static func neighbour(of unit: LocalMapFogUnit, step: SIMD2<Int>) -> LocalMapFogUnit? {
        switch unit.cell {
        case let .exterior(coordinate):
            return LocalMapFogUnit(cell: .exterior(CellCoordinate(
                x: coordinate.x + Int32(step.x), y: coordinate.y + Int32(step.y)
            )))
        case .interior:
            let block = SIMD2(Int(unit.block.x), Int(unit.block.y)) &+ step
            let range = LocalMapFogState.blockRange
            guard range.contains(block.x), range.contains(block.y) else { return nil }
            return LocalMapFogUnit(cell: unit.cell, block: SIMD2(Int8(block.x), Int8(block.y)))
        }
    }
}
