// Effect shader particles: the birth curve, the emitter blocks, the global density, the
// blend modes, and the holes slots (docs/skyrim/formats/effect-shaders.md).

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyRendering
import Testing

struct EffectShaderParticleTests {
    @Test func theBirthCurveRampsHoldsAndFallsToThePersistentCount() {
        let curve = ParticleBirthCurve(
            rampUp: 1, full: 2, rampDown: 1, fullCount: 100, persistentCount: 20
        )
        #expect(curve.count(at: 0.5) == 50)
        #expect(curve.count(at: 2) == 100)
        #expect(curve.count(at: 3.5) == 60)
        #expect(curve.count(at: 10) == 20)
    }

    /// 100 particles need two blocks of 78, and the target is capped by them.
    @Test func theEmittersAreBlocksOf78() throws {
        let look = try #require(EffectShaderParticleLook(shader: Self.shader(fullCount: 100)))
        #expect(look.emitterCount == 2)
        #expect(look.target(at: 1, density: 1) == 100)
        #expect(look.target(at: 1, density: 0.5) == 50)
    }

    @Test func noParticleTextureOrTheNoParticleFlagMeansNoParticles() throws {
        #expect(try EffectShaderParticleLook(shader: Self.shader(fullCount: 10, texture: nil))
            == nil)
        #expect(try EffectShaderParticleLook(
            shader: Self.shader(fullCount: 10, flags: 0x08)
        ) == nil)
    }

    /// 1000 live particles over a budget of 750 give (750 / 1000)^2.
    @Test func overTheBudgetTheDensityFalls() {
        #expect(VisualEffectRuntime.particleDensity(liveCount: 500) == 1)
        #expect(abs(VisualEffectRuntime.particleDensity(liveCount: 1000) - 0.5625) < 1e-6)
    }

    @Test func blendMembersPickAPipeline() {
        #expect(ParticleBlendMode(effectShaderSource: 5, destination: 2) == .additive)
        #expect(ParticleBlendMode(effectShaderSource: 2, destination: 2) == .additiveOne)
        #expect(ParticleBlendMode(effectShaderSource: 9, destination: 1) == .multiply)
        #expect(ParticleBlendMode(effectShaderSource: 5, destination: 6) == .alpha)
    }

    @Test func anEmitterBirthsAtTheSampledPoints() throws {
        let look = try #require(EffectShaderParticleLook(shader: Self.shader(fullCount: 10)))
        var emitter = EffectShaderParticleEmitter(look: look, seed: 7)
        let point = ParticleEmissionPoint(position: SIMD3(1, 2, 3), normal: SIMD3(0, 0, 1))
        emitter.advance(seconds: 0.1, effectAge: 1, density: 1) { _ in point }
        let particles = emitter.particles(windPoint: .zero)
        #expect(!particles.isEmpty)
        #expect(particles.count <= 10)
    }

    @Test func eachHolesTextureTakesOneOfFourSlots() {
        var draws: [MembraneDraw] = []
        for index in 0 ..< 6 {
            var draw = MembraneDraw(
                target: .actor(UInt32(index)), fill: .one, edge: .one, edgeFalloff: 1
            )
            draw.holesTexture = index == 1 ? "a.dds" : "hole\(index).dds"
            draw.alphaReference = 0.5
            draws.append(draw)
        }
        draws[1].holesTexture = "hole0.dds"
        let frame = MembraneHolesFrame(membranes: draws)
        #expect(frame.textures == ["hole0.dds", "hole2.dds", "hole3.dds", "hole4.dds"])
        #expect(frame.cuts.count == 5)
        #expect(frame.cuts[1].slot == 0)
    }

    private static func shader(
        fullCount: Float, texture: String? = "effects\\spark.dds", flags: UInt32 = 0
    ) throws -> EffectShader {
        var data = Data()
        for member in EffectShaderMember.allCases.prefix(100) {
            switch member {
            case .particleFullBirthRatio: data.appendFloat32(fullCount)
            case .particleFullBirthTime: data.appendFloat32(10)
            case .particleLifetime: data.appendFloat32(1)
            case .flags: data.appendUInt32(flags)
            default: data.appendUInt32(0)
            }
        }
        var fields: [(String, Data)] = [("DATA", data)]
        if let texture {
            fields.append(("ICO2", Data(texture.utf8) + Data([0])))
        }
        return try EffectShader(record: ESMFixture.record("EFSH", fields: fields))
    }
}
