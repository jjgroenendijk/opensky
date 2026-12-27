// The add-on nodes of an effect model give births where the node is now.

@testable import OpenSkyEffects
import OpenSkyFormatsMesh
import OpenSkyRendering
import simd
import Testing

struct EffectAddOnTests {
    private static func moved(_ offset: SIMD3<Float>) -> float4x4 {
        var out = matrix_identity_float4x4
        out.columns.3 = SIMD4(offset, 1)
        return out
    }

    /// The nearest node above that a sequence moves carries the add-on node along.
    @Test func theBirthsFollowTheNodeAndTheModel() {
        var node = NIFAddOnNode(
            name: "AddOnNode5", index: 5, transform: Self.moved(SIMD3(0, 10, 0)), flags: 0
        )
        node.nodeNames = ["addonnode5", "mover00"]
        let model = Self.moved(SIMD3(100, 0, 0))
        let still = MountedParticles.place(of: node, in: model, nodeDeltas: [:])
        #expect(still.columns.3 == SIMD4(100, 10, 0, 1))
        let along = MountedParticles.place(
            of: node, in: model,
            nodeDeltas: ["mover00": Self.moved(SIMD3(0, 400, 0)), "other": Self.moved(.one)]
        )
        #expect(along.columns.3 == SIMD4(100, 410, 0, 1))
    }

    /// Only a projectile model asks its flags, and hit art never feeds.
    @Test func aModelFeedsNothingUnlessItsKindSaysSo() {
        let model = VisualEffectModel(
            path: "hit.nif", transform: matrix_identity_float4x4, instanceID: 1
        )
        #expect(model.addOns == .never)
    }
}
