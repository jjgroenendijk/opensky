// The colour over a particle's life and the fade by its distance to the camera
// (docs/skyrim/rendering/particle-motion.md, docs/skyrim/rendering/particles.md).

@testable import OpenSkyFormatsMesh
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct ParticleLookTests {
    private static let colours = [
        SIMD4<Float>(1, 0, 0, 0.05), SIMD4(0, 1, 0, 0.95), SIMD4(0, 0, 1, 0.05)
    ]

    /// The large smoke: a fade in of 0.06, a fade out of 0.25.
    @Test func theAlphaFollowsOnlyTheFades() {
        let ramp = Self.ramp(fades: SIMD2(0.06, 0.25), stops: SIMD4(0.2, 0.6, 0.7, 1))
        let alphas = [0, 0.03, 0.1, 0.25, 0.5, 1].map { ramp.colour(at: $0).w }
        for (alpha, expected) in zip(alphas, [0.05, 0.5, 0.95, 0.95, 0.65, 0.05] as [Float]) {
            #expect(abs(alpha - expected) < 1e-4)
        }
        let steady = Self.ramp(fades: .zero, stops: SIMD4(0.2, 0.6, 0.7, 1))
        #expect(steady.colour(at: 0).w == 0.95 && steady.colour(at: 1).w == 0.95)
    }

    @Test func theColourRunsThroughItsStops() {
        let ramp = Self.ramp(fades: .zero, stops: SIMD4(0.2, 0.6, 0.7, 0.9))
        let colours = [0.1, 0.4, 0.65, 0.8, 0.95].map { ramp.colour(at: $0) }
        let expected: [SIMD3<Float>] = [
            SIMD3(1, 0, 0), SIMD3(0.5, 0.5, 0), SIMD3(0, 1, 0), SIMD3(0, 0.5, 0.5), SIMD3(0, 0, 1)
        ]
        for (colour, expected) in zip(colours, expected) {
            #expect(simd_distance(SIMD3(colour.x, colour.y, colour.z), expected) < 1e-4)
        }
        let equal = Self.ramp(fades: .zero, stops: SIMD4(0.3, 0.3, 0.6, 0.6))
        #expect([0.1, 0.5, 0.9].allSatisfy { equal.colour(at: $0).y == 1 })
    }

    @Test func aSmokePuffAtTheCameraFades() {
        var definition = Self.definition
        #expect(definition.cameraAlpha(at: 5000) == 1)
        definition.cameraFade = SIMD4(0, 0, 128, 40)
        #expect(definition.cameraAlpha(at: 5000) == 1)
        #expect(abs(definition.cameraAlpha(at: 84) - 0.5) < 1e-4)
        #expect(definition.cameraAlpha(at: 40) == 0)
        definition.cameraFade = SIMD4(2000, 1000, 0, 100)
        #expect(definition.cameraAlpha(at: 1500) == 0.5)
        #expect(definition.cameraAlpha(at: 2500) == 0)
        #expect(definition.cameraAlpha(at: 99) == 0)
        #expect(definition.cameraAlpha(at: 101) == 1)
    }

    private static func ramp(fades: SIMD2<Float>, stops: SIMD4<Float>) -> ParticleColourRamp {
        ParticleColourRamp(fades: fades, stops: stops, colours: colours)
    }

    private static let definition = ParticleSystemDefinition(
        name: "Look", worldTransform: matrix_identity_float4x4, worldSpace: true,
        maxParticles: 4, emitters: [], modifiers: [], subtextureOffsets: [],
        shaderPropertyRef: -1, alphaPropertyRef: -1, effectShader: nil, alphaProperty: nil
    )
}
