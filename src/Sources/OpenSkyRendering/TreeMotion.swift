// How a tree's leaves move, from its TREE `CNAM` leaf amplitude and frequency.
// See docs/rendering/trees.md#leaves.

public import OpenSkyFormatsESM

nonisolated public struct TreeMotion: Equatable, Sendable {
    public var leafAmplitude: Float
    public var leafFrequency: Float

    public init(leafAmplitude: Float, leafFrequency: Float) {
        self.leafAmplitude = leafAmplitude
        self.leafFrequency = leafFrequency
    }

    public init(_ data: ModelBaseDetails.TreeData) {
        func finite(_ value: Float) -> Float { value.isFinite ? value : 0 }
        leafAmplitude = finite(data.leafAmplitude)
        leafFrequency = finite(data.leafFrequency)
    }

    /// `DrawUniforms.windMotion` for one draw: x 1 when the leaves move by the tree's
    /// clock, z the leaf amplitude, w the leaf frequency. A wind-weighted shape without a
    /// TREE gets amplitude 1, frequency 1, and no clock: a fixed offset. w above 0 also
    /// tells the shader that the vertex alpha is a weight.
    public static func uniform(_ motion: TreeMotion?, windWeighted: Bool) -> SIMD4<Float> {
        guard windWeighted else { return .zero }
        guard let motion else { return SIMD4(0, 0, 1, 1) }
        return SIMD4(1, 0, motion.leafAmplitude, max(motion.leafFrequency, 1.0e-3))
    }
}
