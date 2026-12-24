// The box a `BSMultiBoundNode` puts around the shapes below it
// (docs/skyrim/formats/nif.md#multi-bounds).

public import simd

nonisolated public struct MeshMultiBound: Equatable, Sendable {
    /// The node in the space of the model.
    public let node: float4x4
    /// In the node's space.
    public let center: SIMD3<Float>
    public let halfSize: SIMD3<Float>

    public init(node: float4x4, center: SIMD3<Float>, halfSize: SIMD3<Float>) {
        self.node = node
        self.center = center
        self.halfSize = halfSize
    }

    /// The box in the world. The game moves and scales it with the node, but turns it only by
    /// steps of 90 degrees.
    public func box(placedBy placement: float4x4) -> ModelBounds {
        let world = placement * node
        let centre = world * SIMD4(center, 1)
        let columns = [world.columns.0, world.columns.1, world.columns.2]
            .map { SIMD3($0.x, $0.y, $0.z) }
        let scale = simd_length(columns[0])
        var half = halfSize * scale
        let axes = columns.map { simd_abs($0 / max(scale, .leastNormalMagnitude)) }
        if axes.allSatisfy({ $0.max() > Self.wholeAxis }) {
            half = axes[0] * half.x + axes[1] * half.y + axes[2] * half.z
        }
        let point = SIMD3(centre.x, centre.y, centre.z)
        return ModelBounds(min: point - half, max: point + half)
    }

    /// An axis this close to a world axis is on it; the rest is rounding.
    private static let wholeAxis: Float = 1 - 1e-5
}
