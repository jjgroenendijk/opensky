// The cut box of one obstacle body: its fully turned corners, boxed in a frame that turns
// about z only. An obstacle reference's body takes the minimum size test first
// (docs/skyrim/formats/navmesh.md#obstacle-references).

import OpenSkyFormatsCore
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

nonisolated extension NavigationDoorSlab {
    /// The minimum obstacle height and width, in game units.
    static let minimumHeight: Float = 48
    static let minimumWidth: Float = 16

    /// The game's size test on the body's world box. The last step reads "below" where
    /// the one before reads "at least"; the game does this, so OpenSky does too.
    static func isObstacle(size: SIMD3<Float>) -> Bool {
        if size.z >= 2 * minimumHeight {
            return true
        }
        if size.z < minimumHeight {
            return false
        }
        return size.x >= minimumWidth || size.y < minimumWidth
    }

    /// How close past a cell border a corner is pushed, and how far, in game units.
    static let borderReach: Float = 15
    static let borderPush: Float = 30
    static let cellSize: Float = 4096

    /// A door's body takes no size test.
    init(doorPiece piece: NavigationObstaclePiece, isExterior: Bool) {
        self.init(
            corners: Self.corners(
                from: piece.bounds.min, to: piece.bounds.max, turnedBy: piece.transform
            ),
            transform: piece.transform, isExterior: isExterior
        )
    }

    /// Nil when the body fails the size test.
    init?(piece: NavigationObstaclePiece, isExterior: Bool) {
        let corners = Self.corners(
            from: piece.bounds.min, to: piece.bounds.max, turnedBy: piece.transform
        )
        let low = corners.reduce(SIMD3(repeating: Float.infinity)) { simd_min($0, $1) }
        let high = corners.reduce(SIMD3(repeating: -Float.infinity)) { simd_max($0, $1) }
        guard Self.isObstacle(size: high - low) else { return nil }
        self.init(corners: corners, transform: piece.transform, isExterior: isExterior)
    }

    private init(corners: [SIMD3<Float>], transform: simd_float4x4, isExterior: Bool) {
        let corners = isExterior ? corners.map(Self.pushedOffBorder) : corners
        let facing = Self.facing(of: transform)
        let axes = [facing, SIMD3(-facing.y, facing.x, 0), SIMD3<Float>(0, 0, 1)]
        var center = SIMD3<Float>()
        var halves: [Float] = []
        for axis in axes {
            let along = corners.map { simd_dot($0, axis) }
            let minimum = along.min() ?? 0
            let maximum = along.max() ?? 0
            center += axis * (minimum + maximum) / 2
            halves.append((maximum - minimum) / 2)
        }
        self.init(center: center, axes: axes, halves: halves)
    }

    /// The body axis after its most vertical one, laid flat: the frame's facing.
    static func facing(of transform: simd_float4x4) -> SIMD3<Float> {
        let columns = [transform.columns.0, transform.columns.1, transform.columns.2]
            .map { SIMD3($0.x, $0.y, $0.z) }
        let vertical = columns.indices.max { abs(columns[$0].z) < abs(columns[$1].z) } ?? 2
        let next = columns[(vertical + 1) % 3]
        let flat = SIMD3(next.x, next.y, 0)
        return simd_length(flat) > 0 ? simd_normalize(flat) : SIMD3(1, 0, 0)
    }

    /// Outdoors x and y each move 30 units up when the remainder by the cell size, with its
    /// sign, is less than 15 from 0: 4100 becomes 4130, 4090 stays, and -4100 becomes -4070.
    static func pushedOffBorder(_ corner: SIMD3<Float>) -> SIMD3<Float> {
        func pushed(_ value: Float) -> Float {
            abs(value.truncatingRemainder(dividingBy: cellSize)) < borderReach
                ? value + borderPush : value
        }
        return SIMD3(pushed(corner.x), pushed(corner.y), corner.z)
    }

    private static func corners(
        from low: SIMD3<Float>, to high: SIMD3<Float>, turnedBy transform: simd_float4x4
    ) -> [SIMD3<Float>] {
        (0 ..< 8).map { index in
            let world = transform * SIMD4(
                index & 1 == 0 ? low.x : high.x,
                index & 2 == 0 ? low.y : high.y,
                index & 4 == 0 ? low.z : high.z,
                1
            )
            return SIMD3(world.x, world.y, world.z)
        }
    }
}
