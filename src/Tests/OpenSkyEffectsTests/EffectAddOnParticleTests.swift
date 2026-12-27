// The particle systems born at the add-on nodes of an effect model. A playback holds Metal
// buffers, so the suite needs a device, of any family.

import Metal
@testable import OpenSkyEffects
import OpenSkyFormatsMesh
import OpenSkyRendering
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct EffectAddOnParticleTests {
    nonisolated private static let device = MTLCreateSystemDefaultDevice()

    private static func playback(_ name: String) throws -> ParticlePlayback {
        let device = try #require(device)
        let texture = try #require(device.makeTexture(descriptor: .texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false
        )))
        return try ParticlePlayback(
            device: device,
            definition: ParticleSystemDefinition(
                name: name, worldTransform: matrix_identity_float4x4, worldSpace: true,
                maxParticles: 4, emitters: [], modifiers: [], subtextureOffsets: [],
                shaderPropertyRef: -1, alphaPropertyRef: -1, effectShader: nil,
                alphaProperty: nil
            ),
            placementTransform: matrix_identity_float4x4, texture: texture, seed: 1
        )
    }

    private static func moved(_ offset: SIMD3<Float>) -> float4x4 {
        var out = matrix_identity_float4x4
        out.columns.3 = SIMD4(offset, 1)
        return out
    }

    /// The births move with the add-on node, and the model's own systems come first.
    @Test(.enabled(if: Self.device != nil))
    func theSystemsOfAnAddOnMoveWithItsNode() throws {
        let sparks = try Self.playback("Sparks")
        var node = NIFAddOnNode(
            name: "AddOnNode5", index: 5, transform: Self.moved(SIMD3(0, 10, 0)), flags: 0
        )
        node.nodeNames = ["addonnode5", "mover00"]
        let addOn = AddOnParticles(node: node, playbacks: [sparks])
        addOn.move(
            with: Self.moved(SIMD3(100, 0, 0)),
            nodeDeltas: ["mover00": Self.moved(SIMD3(0, 400, 0))]
        )
        #expect(sparks.simulator.placementTransform.columns.3 == SIMD4(100, 410, 0, 1))

        let effect = try EffectParticles(
            playbacks: [Self.playback("Flame")], addOns: [addOn],
            placement: matrix_identity_float4x4, settled: true
        )
        #expect(effect.all.map(\.name) == ["Flame", "Sparks"])
    }
}
