// Effect shader particles inside the effect runtime: one emitter per live effect, birth
// points on bone segments, and animated texture cells (docs/skyrim/formats/effect-shaders.md).

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyRendering
import simd
import Testing

struct EffectShaderParticleRuntimeTests {
    private static let point = ParticleEmissionPoint(
        position: SIMD3(1, 2, 3),
        normal: SIMD3(0, 0, 1)
    )

    @Test func aLiveEffectWithParticlesBirthsAndDraws() throws {
        var runtime = VisualEffectRuntime()
        let attached = try runtime.attach(
            Self.spec(), to: .point(.zero), cause: .script, duration: nil
        )
        let id = try #require(attached)
        runtime.advanceParticles(0.1) { _ in { _ in Self.point } }
        #expect(runtime.liveParticleCount > 0)
        let draws = runtime.particleDraws { _ in SIMD3(0, 0, 0) }
        #expect(draws.count == 1)
        #expect(draws.first?.particles.count == runtime.liveParticleCount)
        #expect(id >= 0)
    }

    @Test func anAnchorWithoutBirthPointsBirthsNothing() throws {
        var runtime = VisualEffectRuntime()
        try runtime.attach(Self.spec(), to: .point(.zero), cause: .script, duration: nil)
        runtime.advanceParticles(0.1) { _ in nil }
        #expect(runtime.liveParticleCount == 0)
        #expect(runtime.particleDraws { _ in nil }.isEmpty)
    }

    @Test func aRemovedEffectLosesItsParticles() throws {
        var runtime = VisualEffectRuntime()
        try runtime.attach(Self.spec(), to: .point(.zero), cause: .weather, duration: nil)
        runtime.advanceParticles(0.1) { _ in { _ in Self.point } }
        #expect(runtime.liveParticleCount > 0)
        runtime.removeAll(cause: .weather)
        runtime.advanceParticles(0.1, otherLiveParticles: 2000) { _ in { _ in Self.point } }
        #expect(runtime.liveParticleCount == 0)
    }

    /// Two bones 10 units apart along z: a birth point lies on that segment and leaves
    /// at right angles to it.
    @Test func aBoneSegmentBirthPointLiesOnTheBoneAndLeavesSideways() throws {
        let root = matrix_identity_float4x4
        var child = matrix_identity_float4x4
        child.columns.3 = SIMD4(0, 0, 10, 1)
        var toWorld = matrix_identity_float4x4
        toWorld.columns.3 = SIMD4(100, 0, 0, 1)
        let bones = ParticleBoneSegments(
            matrices: [root, child],
            parents: [-1, 0],
            toWorld: toWorld
        )
        #expect(bones.segments.count == 2)
        var random = SplitMix64(seed: 3)
        for _ in 0 ..< 20 {
            let birth = try #require(bones.sample(&random))
            #expect(abs(birth.position.x - 100) < 1e-4)
            #expect(birth.position.z >= 0 && birth.position.z <= 10)
            #expect(abs(birth.normal.z) < 1e-4)
            #expect(abs(simd_length(birth.normal) - 1) < 1e-4)
        }
    }

    @Test func bonesInOnePlaceGiveNoBirthPoint() {
        let bones = ParticleBoneSegments(
            matrices: [matrix_identity_float4x4, matrix_identity_float4x4],
            parents: [-1, 0],
            toWorld: matrix_identity_float4x4
        )
        var random = SplitMix64(seed: 1)
        #expect(bones.segments.isEmpty)
        #expect(bones.sample(&random) == nil)
    }

    /// Flag 0x8000 reads the frame members; a 4 x 2 sheet keeps every cell inside it.
    @Test func aShaderWithoutAnimationHasNoFrames() {
        let frames = ParticleFrames()
        let members = [
            frames.start, frames.startVariation, frames.end, frames.loopStart,
            frames.loopStartVariation, frames.count, frames.countVariation
        ]
        #expect(members.allSatisfy { $0 == 0 })
    }

    @Test func animatedParticlesPickACellOfTheSheet() throws {
        let shader = try Self.shader(flags: 0x8000, frames: 8, textureCount: SIMD2(4, 2))
        let look = try #require(EffectShaderParticleLook(shader: shader))
        #expect(look.frames?.count == 8)
        #expect(look.textureCount == SIMD2(4, 2))
        var emitter = EffectShaderParticleEmitter(look: look, seed: 5)
        emitter.advance(seconds: 0.2, effectAge: 1, density: 1) { _ in Self.point }
        emitter.advance(seconds: 0.2, effectAge: 1.2, density: 1) { _ in Self.point }
        let particles = emitter.particles(windPoint: .zero)
        #expect(emitter.liveCount == particles.count)
        #expect(!particles.isEmpty)
        #expect(particles.allSatisfy { $0.cell.x < 4 && $0.cell.y < 2 })
    }

    private static func spec() throws -> VisualEffectSpec {
        var spec = VisualEffectSpec(name: "sparks", artModel: nil, membrane: nil)
        spec.particles = try EffectShaderParticleLook(shader: shader())
        return spec
    }

    private static func shader(
        flags: UInt32 = 0, frames: UInt32 = 0, textureCount: SIMD2<UInt32> = SIMD2(1, 1)
    ) throws -> EffectShader {
        var data = Data()
        for member in EffectShaderMember.allCases.prefix(100) {
            switch member {
            case .particleFullBirthRatio: data.appendFloat32(20)
            case .particleFullBirthTime: data.appendFloat32(10)
            case .particleLifetime: data.appendFloat32(1)
            case .flags: data.appendUInt32(flags)
            case .animatedFrameCount: data.appendUInt32(frames)
            case .animatedEndFrame: data.appendUInt32(frames)
            case .textureCountU: data.appendUInt32(textureCount.x)
            case .textureCountV: data.appendUInt32(textureCount.y)
            default: data.appendUInt32(0)
            }
        }
        return try EffectShader(record: ESMFixture.record("EFSH", fields: [
            ("DATA", data), ("ICO2", Data("effects\\spark.dds".utf8) + Data([0]))
        ]))
    }
}
