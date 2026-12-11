// How a tree's leaves and bones move, from its TREE `CNAM`.
// See docs/rendering/trees.md#the-games-tree-motion.

public import OpenSkyFormatsESM

nonisolated public struct TreeMotion: Equatable, Sendable {
    public var leafAmplitude: Float
    public var leafFrequency: Float
    /// Front, back, and side amplitude of the bones, in radians.
    public var boneAmplitude: SIMD3<Float>
    /// Front, back, and side frequency of the bones.
    public var boneFrequency: SIMD3<Float>

    public init(
        leafAmplitude: Float, leafFrequency: Float,
        boneAmplitude: SIMD3<Float> = .zero, boneFrequency: SIMD3<Float> = .zero
    ) {
        self.leafAmplitude = leafAmplitude
        self.leafFrequency = leafFrequency
        self.boneAmplitude = boneAmplitude
        self.boneFrequency = boneFrequency
    }

    public init(_ data: ModelBaseDetails.TreeData) {
        func finite(_ value: Float) -> Float { value.isFinite ? value : 0 }
        leafAmplitude = finite(data.leafAmplitude)
        leafFrequency = finite(data.leafFrequency)
        boneAmplitude = SIMD3(
            finite(data.frontAmplitude), finite(data.backAmplitude), finite(data.sideAmplitude)
        )
        boneFrequency = SIMD3(
            finite(data.frontFrequency), finite(data.backFrequency), finite(data.sideFrequency)
        )
    }

    /// `DrawUniforms.treeBoneAmplitude` and `treeBoneFrequency` for a skinned draw: w 1
    /// when the bones move. A tree whose amplitudes are all 0 keeps its bones still.
    public static func boneUniforms(
        _ motion: TreeMotion?, skinned: Bool
    ) -> (amplitude: SIMD4<Float>, frequency: SIMD4<Float>) {
        guard skinned, let motion, motion.boneAmplitude != .zero else { return (.zero, .zero) }
        return (SIMD4(motion.boneAmplitude, 1), SIMD4(motion.boneFrequency, 0))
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
