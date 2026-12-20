// The cut box of one obstacle body: its fully turned corners, boxed in a frame that turns
// about z only, after the minimum size test (docs/skyrim/formats/navmesh.md#obstacle-references).

import OpenSkyFormatsCore
import OpenSkyPhysics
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

    /// Nil when the body fails the size test.
    init?(piece: NavigationObstaclePiece) {
        let corners = Self.corners(of: piece.bounds).map { corner in
            let world = piece.transform * SIMD4(corner, 1)
            return SIMD3(world.x, world.y, world.z)
        }
        let low = corners.reduce(SIMD3(repeating: Float.infinity)) { simd_min($0, $1) }
        let high = corners.reduce(SIMD3(repeating: -Float.infinity)) { simd_max($0, $1) }
        guard Self.isObstacle(size: high - low) else { return nil }
        let facing = Self.facing(of: piece.transform)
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

    private static func corners(of bounds: ModelBounds) -> [SIMD3<Float>] {
        (0 ..< 8).map { index in
            SIMD3(
                index & 1 == 0 ? bounds.min.x : bounds.max.x,
                index & 2 == 0 ? bounds.min.y : bounds.max.y,
                index & 4 == 0 ? bounds.min.z : bounds.max.z
            )
        }
    }
}
