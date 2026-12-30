// The depth view behind the game's `bUsePrecipitationOcclusion`: it looks along the
// direction the rain falls and keeps the nearest surface to its eye over each spot
// (docs/skyrim/sky/precipitation.md#the-view).

public import simd

nonisolated public struct PrecipitationOcclusionView: Equatable, Sendable {
    /// The view's own axes: across, up, and along the fall.
    public let axes: float3x3
    /// The eye measured along the three axes, on the view's grid.
    public let eye: SIMD3<Float>
    /// The side of the square the view covers: the box size of the record.
    public let side: Float

    private static let nearPlane: Float = 1
    private static let stepsPerSide: Float = 128

    /// `velocity` is the wind and the fall speed; one near zero looks straight down.
    public init(
        camera: SIMD3<Float>, forward: SIMD3<Float>, velocity: SIMD3<Float>, side: Float
    ) {
        let fall = Self.direction(of: velocity)
        let sideways = simd_cross(fall, SIMD3(0, 1, 0))
        let across = simd_length(sideways) > 1e-5
            ? simd_normalize(sideways) : SIMD3<Float>(1, 0, 0)
        axes = float3x3(columns: (across, simd_normalize(simd_cross(across, fall)), fall))
        self.side = side
        let step = side / Self.stepsPerSide
        let place = camera + forward * (side / 2) - fall * (side * 2)
        eye = (axes.transpose * place / step).rounded(.down) * step
    }

    static func direction(of velocity: SIMD3<Float>) -> SIMD3<Float> {
        let size = simd_reduce_add(simd_abs(velocity))
        return size.isFinite && size >= 0.001 ? simd_normalize(velocity) : SIMD3(0, 0, -1)
    }

    /// World to clip space: depth 0 at the near plane and 1 at four sides from the eye.
    public var matrix: float4x4 {
        let depth = 1 / (side * 4 - Self.nearPlane)
        let scale = SIMD3(2 / side, 2 / side, depth)
        let turn = axes.transpose
        let offset = -(eye + SIMD3(0, 0, Self.nearPlane)) * scale
        return float4x4(columns: (
            SIMD4(turn.columns.0 * scale, 0), SIMD4(turn.columns.1 * scale, 0),
            SIMD4(turn.columns.2 * scale, 0), SIMD4(offset, 1)
        ))
    }
}
