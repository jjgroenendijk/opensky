// A skinned shape's bound is its bones' own spheres placed by the posed bones, as the game
// builds it (docs/skyrim/rendering/actor-culling.md), so a seat idle that moves the body carries
// the bound with it.

@testable import OpenSkyFormatsCore
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct SkinningPaletteBoundTests {
    /// `NPC COM` of the cart seat A idle, in the rider's root frame
    /// (docs/skyrim/world/vehicles.md).
    private static let seat = SIMD3<Float>(-33.5, -199.6, 138.8)

    /// Two bones at the root in the bind pose; the second sits 60 units up its own axis.
    private static func palette(spheres: [SIMD4<Float>]) -> SkinningPalette {
        SkinningPalette(
            boneNames: ["NPC Root [Root]", "NPC COM [COM ]"],
            rootParentToSkin: matrix_identity_float4x4,
            skinToBoneMatrices: [
                matrix_identity_float4x4,
                MatrixMath.translation(SIMD3(0, 0, -60))
            ],
            bindPoseMatrices: [matrix_identity_float4x4, matrix_identity_float4x4],
            boneSpheres: spheres
        )
    }

    private static func near(_ lhs: BoundingSphere, _ rhs: BoundingSphere) -> Bool {
        simd_distance(lhs.center, rhs.center) < 1e-3 && abs(lhs.radius - rhs.radius) < 1e-3
    }

    /// The tree bone motion turns each bone about where it sits in the bind pose.
    @Test
    func theBindPivotsSitOnTheBones() {
        let pivots = Self.palette(spheres: []).bindBonePivots
        #expect(pivots == [.zero, SIMD3(0, 0, 60)])
    }

    @Test
    func theBindPoseBoundSitsOnTheBones() throws {
        let palette = Self.palette(spheres: [SIMD4(0, 0, 0, 10), SIMD4(0, 0, 0, 30)])
        let bound = try #require(palette.bound(of: palette.bindPoseMatrices))
        let expected = BoundingSphere(center: .zero, radius: 10)
            .merged(with: BoundingSphere(center: SIMD3(0, 0, 60), radius: 30))

        #expect(Self.near(bound, expected))
    }

    @Test
    func aSeatIdleCarriesTheBoundToTheSeat() throws {
        let palette = Self.palette(spheres: [SIMD4(0, 0, 0, 10), SIMD4(0, 0, 0, 30)])
        let bones = SkeletonBoneIndex(names: ["NPC Root [Root]", "NPC COM [COM ]"])
        let pose = SkeletonPose(
            bones: bones, matrices: [matrix_identity_float4x4, MatrixMath.translation(Self.seat)]
        )
        var matrices: [float4x4] = []
        _ = palette.pose(pose, through: palette.skeletonIndices(in: bones), into: &matrices)
        let bound = try #require(palette.bound(of: matrices))

        let root = BoundingSphere(center: .zero, radius: 10)
        let body = BoundingSphere(center: Self.seat, radius: 30)
        #expect(Self.near(bound, root.merged(with: body)))
    }

    @Test
    func aSkinWithoutBoneSpheresHasNoBound() {
        let palette = Self.palette(spheres: [])
        #expect(palette.bound(of: palette.bindPoseMatrices) == nil)
    }
}
