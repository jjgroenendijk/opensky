// How a tree's leaves and bones move, from its TREE `CNAM`.
// See docs/skyrim/world/trees.md#the-games-tree-motion.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyRenderCore
import simd

/// `DrawUniforms.treeBoneAmplitude`, `treeBoneFrequency`, and the xyz of `treeBoneShare` of
/// one draw.
nonisolated public struct TreeBoneUniforms: Equatable, Sendable {
    public static let still = Self(amplitude: .zero, frequency: .zero, center: .zero)

    public var amplitude: SIMD4<Float>
    public var frequency: SIMD4<Float>
    public var center: SIMD3<Float>
    /// See `TreeMotion.ignoresFadeOptions`.
    public var ignoresFadeOptions = false

    public init(amplitude: SIMD4<Float>, frequency: SIMD4<Float>, center: SIMD3<Float>) {
        self.amplitude = amplitude
        self.frequency = frequency
        self.center = center
    }

    /// `treeBoneShare`, with the level of detail per unit of distance in w: the frame's
    /// `detailPerUnit`, or a fixed one.
    func share(detailPerUnit: Float) -> SIMD4<Float> {
        SIMD4(
            center,
            ignoresFadeOptions ? ReferenceFadeDistances.fixedDetailPerUnit : detailPerUnit
        )
    }
}

nonisolated public struct TreeMotion: Equatable, Sendable {
    public var leafAmplitude: Float
    public var leafFrequency: Float
    /// Front, back, and side amplitude of the bones, in radians.
    public var boneAmplitude: SIMD3<Float>
    /// Front, back, and side frequency of the bones.
    public var boneFrequency: SIMD3<Float>
    /// The centre of the tree's world bounds in the frame of the mesh that is drawn.
    public var boundsCenter = SIMD3<Float>.zero
    /// A tree marked visible when distant: neither an option nor the field of view changes
    /// where its bones stop.
    public var ignoresFadeOptions = false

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
        boneAmplitude = data.boneAmplitude
        boneFrequency = data.boneFrequency
    }

    /// The bone motion of a draw whose tree lists `movingBones` bones. A tree whose
    /// amplitudes are all 0 keeps its bones still.
    public static func boneUniforms(_ motion: TreeMotion?, movingBones: Int) -> TreeBoneUniforms {
        guard movingBones > 0, let motion, motion.boneAmplitude != .zero else { return .still }
        var bones = TreeBoneUniforms(
            amplitude: SIMD4(motion.boneAmplitude, Float(movingBones)),
            frequency: SIMD4(motion.boneFrequency, 0),
            center: motion.boundsCenter
        )
        bones.ignoresFadeOptions = motion.ignoresFadeOptions
        return bones
    }

    /// The motion for a mesh placed by `modelMatrix` in a tree with world bounds `bounds`.
    func centred(on bounds: ModelBounds?, modelMatrix: float4x4) -> TreeMotion {
        guard let bounds else { return self }
        let center = modelMatrix.inverse * SIMD4(bounds.centre, 1)
        guard center.x.isFinite, center.y.isFinite, center.z.isFinite else { return self }
        var motion = self
        motion.boundsCenter = SIMD3(center.x, center.y, center.z)
        return motion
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
