// The run-time water cube map: each face's camera and the order the faces refresh in
// (docs/skyrim/rendering/water.md#the-run-time-cube-map).

import OpenSkyFormatsCore
public import simd

/// The six faces of a cube texture, in Metal's slice order +X, -X, +Y, -Y, +Z, -Z.
nonisolated public enum WaterCubeFaces: Sendable {
    public static let count = 6
    public static let size = 512

    /// The face's view direction and the world directions of its texture's right and
    /// up, so a lookup along a world direction finds what that direction shows.
    public struct Basis: Equatable, Sendable {
        public let forward: SIMD3<Float>
        public let right: SIMD3<Float>
        public let up: SIMD3<Float>
    }

    public static func basis(_ face: Int) -> Basis {
        switch face {
        case 0: Basis(forward: SIMD3(1, 0, 0), right: SIMD3(0, 0, -1), up: SIMD3(0, 1, 0))
        case 1: Basis(forward: SIMD3(-1, 0, 0), right: SIMD3(0, 0, 1), up: SIMD3(0, 1, 0))
        case 2: Basis(forward: SIMD3(0, 1, 0), right: SIMD3(1, 0, 0), up: SIMD3(0, 0, -1))
        case 3: Basis(forward: SIMD3(0, -1, 0), right: SIMD3(1, 0, 0), up: SIMD3(0, 0, 1))
        case 4: Basis(forward: SIMD3(0, 0, 1), right: SIMD3(1, 0, 0), up: SIMD3(0, 1, 0))
        default: Basis(forward: SIMD3(0, 0, -1), right: SIMD3(-1, 0, 0), up: SIMD3(0, 1, 0))
        }
    }

    /// A 90-degree square view of one face. The cube's axes are left-handed, so the
    /// projection mirrors x and the face's triangles wind the other way.
    public static func viewProjection(
        face: Int, eye: SIMD3<Float>, near: Float, far: Float
    ) -> float4x4 {
        let basis = basis(face)
        let view = MatrixMath.lookAt(eye: eye, target: eye + basis.forward, up: basis.up)
        var projection = MatrixMath.perspective(
            fovYRadians: .pi / 2, aspectRatio: 1, nearZ: near, farZ: far
        )
        projection.columns.0.x = -projection.columns.0.x
        return projection * view
    }
}

/// Which faces one refresh draws: faces k and 5 - k of the current order, so a full
/// cycle takes three refreshes. After each cycle the faces sort by when they were drawn.
nonisolated public struct WaterCubeSchedule: Equatable, Sendable {
    public private(set) var order = Array(0 ..< WaterCubeFaces.count)
    private var drawnAt = [UInt64](repeating: 0, count: WaterCubeFaces.count)
    private var step = 0
    private var clock: UInt64 = 0

    public init() {}

    /// The faces to draw now; all six when `allFaces`, as on the world map.
    public mutating func next(allFaces: Bool) -> [Int] {
        clock += 1
        if allFaces {
            for face in order {
                drawnAt[face] = clock
            }
            step = 0
            return order
        }
        let faces = [order[step], order[WaterCubeFaces.count - 1 - step]]
        for face in faces {
            drawnAt[face] = clock
        }
        step += 1
        if step == WaterCubeFaces.count / 2 {
            step = 0
            let times = drawnAt
            order = order.enumerated()
                .sorted { (times[$0.element], $0.offset) < (times[$1.element], $1.offset) }
                .map(\.element)
        }
        return faces
    }
}
