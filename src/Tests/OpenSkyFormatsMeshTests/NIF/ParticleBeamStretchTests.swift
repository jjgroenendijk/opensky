// The stretch of a beam's particle systems and the `BeamEnd` node it comes from
// (docs/skyrim/magic/lightning-beams.md).

@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct ParticleBeamStretchTests {
    private static func system(emitters: [ParticleEmitter] = []) -> ParticleSystemDefinition {
        var transform = matrix_identity_float4x4
        transform.columns.3 = SIMD4(5, 6, 7, 1)
        return ParticleSystemDefinition(
            name: "Strand", worldTransform: transform, worldSpace: false, maxParticles: 0,
            emitters: emitters, modifiers: [], subtextureOffsets: [], shaderPropertyRef: -1,
            alphaPropertyRef: -1, effectShader: nil, alphaProperty: nil
        )
    }

    private static func emitter(_ shape: ParticleEmitter.Shape) -> ParticleEmitter {
        ParticleEmitter(
            name: nil, order: 0, active: true, speed: 0, speedVariation: 0, declination: 0,
            declinationVariation: 0, planarAngle: 0, planarAngleVariation: 0,
            initialColor: SIMD4(1, 1, 1, 1), initialRadius: 1, radiusVariation: 0, lifeSpan: 1,
            lifeSpanVariation: 0, shape: shape
        )
    }

    @Test func onlyACylinderEmitterGrowsAndItsSystemStaysPut() {
        let system = Self.system(emitters: [
            Self.emitter(.cylinder(radius: 3, height: 10)), Self.emitter(.sphere(radius: 4))
        ])
        let stretched = system.stretched(by: 2.5)
        #expect(stretched.emitters.map(\.shape)
            == [.cylinder(radius: 3, height: 25), .sphere(radius: 4)])
        #expect(stretched.worldTransform == system.worldTransform)
        #expect(system.stretched(by: 1) == system)
        #expect(system.stretched(by: .nan) == system)
    }

    @Test func theBeamEndHeightIsReadFromTheModel() throws {
        let end = NIFFixture.niNode(prefix: NIFFixture.avObjectPrefix(
            nameIndex: 0, translation: SIMD3(0, 512, 0)
        ))
        let middle = NIFFixture.niNode(
            prefix: NIFFixture.avObjectPrefix(translation: SIMD3(0, 8, 0)), children: [2]
        )
        let file = try NIFFile(data: NIFFixture.file(
            blocks: [
                .init("NiNode", NIFFixture.niNode(children: [1])), .init("NiNode", middle),
                .init("NiNode", end)
            ],
            strings: ["BeamEnd"]
        ))
        #expect(try NIFEffectScene(file: file).beamEndY == 520)
        let bare = try NIFFile(data: NIFFixture.file(
            blocks: [.init("NiNode", NIFFixture.niNode())]
        ))
        #expect(try NIFEffectScene(file: bare).beamEndY == nil)
    }
}
