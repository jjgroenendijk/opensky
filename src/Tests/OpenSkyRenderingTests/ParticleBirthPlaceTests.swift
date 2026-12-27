// Where, how large, and how old a new particle is
// (docs/skyrim/rendering/particle-motion.md#start-place).

import OpenSkyEngineTesting
@testable import OpenSkyFormatsMesh
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import simd
import Testing

struct ParticleBirthPlaceTests {
    /// The emitter object moves the place and turns the direction; the reference scales the
    /// place, the speed, and the size.
    @Test func theEmitterObjectAndTheScalePlaceABirth() throws {
        var object = float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(0, 1, 0)))
        object.columns.3 = SIMD4(0, 0, 50, 1)
        var emitter = Self.emitter
        emitter.objectTransform = object
        var simulator = Self.simulator(emitter: emitter, scale: 2)
        simulator.advance(deltaTime: 0.1, wind: .calm, emissionScale: 1)
        let youngest = try #require(simulator.particles.first)
        #expect(simd_distance(youngest.position, SIMD3(0, 0, 100)) < 1e-3)
        #expect(simd_distance(youngest.velocity, SIMD3(20, 0, 0)) < 1e-3)
        #expect(youngest.radius == 6)
    }

    /// Births lie one rate interval apart in time.
    @Test func eachBirthMovesForItsOwnAge() {
        var simulator = Self.simulator(emitter: Self.emitter, scale: 1)
        simulator.advance(deltaTime: 0.1, wind: .calm, emissionScale: 1)
        #expect(simulator.particles.count == 3)
        for (index, particle) in simulator.particles.enumerated() {
            #expect(abs(particle.age - Float(index) / 30) < 1e-4)
            #expect(abs(particle.position.z - 10 * particle.age) < 1e-3)
        }
    }

    /// Without its node a system gives no births, and its living particles fly on.
    @Test func stoppedBirthsLetTheLivingParticlesGoOn() {
        var simulator = Self.simulator(emitter: Self.emitter, scale: 1)
        simulator.advance(deltaTime: 0.1, wind: .calm, emissionScale: 1)
        let count = simulator.particles.count
        let place = simulator.particles.first?.position.z ?? 0
        simulator.birthsStopped = true
        simulator.advance(deltaTime: 0.1, wind: .calm, emissionScale: 1)
        #expect(simulator.particles.count == count)
        #expect((simulator.particles.first?.position.z ?? 0) > place)
        for _ in 0 ..< 60 {
            simulator.advance(deltaTime: 0.1, wind: .calm, emissionScale: 1)
        }
        #expect(simulator.particles.isEmpty)
    }

    /// Halfway to the end distance of the modifier there are fewer and larger births.
    @Test func theDistanceThinsAndGrowsTheBirths() {
        let modifiers = [ParticleModifier(name: nil, order: 0, active: true, kind: .lod(
            beginDistance: 0.1, endDistance: 0.3, endEmitScale: 0.2, endSize: 2
        ))]
        let near = ParticleDistanceScale(modifiers: modifiers, detail: 0.05)
        #expect(near.births == 1 && near.size == 1)
        let half = ParticleDistanceScale(modifiers: modifiers, detail: 0.2)
        #expect(abs(half.births - 0.6) < 1e-4 && abs(half.size - 1.5) < 1e-4)
        let far = ParticleDistanceScale(modifiers: modifiers, detail: 9)
        #expect(abs(far.births - 0.2) < 1e-4 && far.size == 2)
        #expect(ParticleDistanceScale(modifiers: [], detail: 9) == ParticleDistanceScale())
    }

    private static let emitter = ParticleEmitter(
        name: "Births", order: 0, active: true, speed: 10, speedVariation: 0, declination: 0,
        declinationVariation: 0, planarAngle: 0, planarAngleVariation: 0, initialColor: .one,
        initialRadius: 3, radiusVariation: 0, lifeSpan: 5, lifeSpanVariation: 0,
        shape: .sphere(radius: 0)
    )

    private static func simulator(emitter: ParticleEmitter, scale: Float) -> ParticleSimulator {
        ParticleSimulator(
            definition: ParticleSystemDefinition(
                name: "Births", worldTransform: matrix_identity_float4x4, worldSpace: true,
                maxParticles: 64, emitters: [emitter], modifiers: [], subtextureOffsets: [],
                shaderPropertyRef: -1, alphaPropertyRef: -1, effectShader: nil, alphaProperty: nil,
                controllers: .steady(births: 30)
            ),
            placementTransform: float4x4(diagonal: SIMD4(scale, scale, scale, 1)), seed: 1
        )
    }
}
