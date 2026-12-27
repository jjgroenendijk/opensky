// Gravity, drag, wind, and the scale of the system, as the game applies them
// (docs/skyrim/rendering/particle-motion.md).

@testable import OpenSkyFormatsMesh
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import simd
import Testing

struct ParticleForceTests {
    private static let axes = [SIMD3<Float>(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)]

    /// The worked example of the page: the large smoke ends at 282 units a second.
    @Test func theLargeSmokeReachesItsEndSpeed() {
        let wind = SIMD3<Float>(0.773, 0.053, 0.633)
        for scale in [Float(1), 2] {
            let field = ParticleForceField(
                modifiers: [Self.modifier(.gravity(Self.gravity(axis: wind, strength: 423)))]
                    + Self.axes.map { Self.modifier(.drag(Self.drag(axis: $0, percentage: 0.08))) },
                modelTransform: float4x4(diagonal: SIMD4(scale, scale, scale, 1))
            )
            var random = ParticleRandom(seed: 1)
            var particle = Self.particle()
            for _ in 0 ..< 4800 {
                _ = field.move(&particle, deltaTime: 1 / 1200, random: &random)
            }
            #expect(abs(simd_length(particle.velocity) - 282 * scale) < 2 * scale)
            #expect(abs(particle.velocity.z - 178 * scale) < 2 * scale)
        }
    }

    @Test func aDragSlowsOnlyItsAxisAndEndsAtTheFalloff() {
        var drag = Self.drag(axis: SIMD3(1, 0, 0), percentage: 0.5)
        let velocity = SIMD3<Float>(10, 10, 0)
        #expect(simd_distance(
            drag.slowed(velocity, at: .zero, deltaTime: 1 / 30), SIMD3(5, 10, 0)
        ) < 1e-4)
        drag.range = 10
        drag.rangeFalloff = 30
        func speed(at distance: Float) -> Float {
            drag.slowed(velocity, at: SIMD3(0, distance, 0), deltaTime: 1 / 30).x
        }
        #expect(abs(speed(at: 10) - 5) < 1e-4)
        #expect(abs(speed(at: 20) - 7.5) < 1e-4)
        #expect(speed(at: 30) == 10)
        #expect(drag.scaled(by: 2).rangeFalloff == 60)
    }

    @Test func gravityFadesByItsDecay() {
        var gravity = Self.gravity(axis: SIMD3(0, 0, 1), strength: 10)
        #expect(gravity.acceleration(at: SIMD3(5, 0, 0)) == SIMD3(0, 0, 16))
        gravity.decay = 0.1
        #expect(abs(gravity.acceleration(at: SIMD3(5, 0, -10)).z - 16 * exp(-1)) < 1e-4)
        gravity.force = .spherical
        #expect(abs(gravity.acceleration(at: SIMD3(10, 0, 0)).x + 16 * exp(-1)) < 1e-4)
        gravity.turbulence = 1
        #expect(gravity.acceleration(at: SIMD3(10, 0, 0)).x == 0, "along the axis with both")
        #expect(gravity.turbulencePush == 500)
        gravity.hasObject = false
        #expect(gravity.acceleration(at: SIMD3(10, 0, 0)) == .zero)
        #expect(gravity.turbulencePush == 0)
    }

    /// Wind at angle 0 blows rain to +X and pushes particles to +Y at 100 units a second
    /// squared for each unit of strength.
    @Test func windPushesAQuarterTurnFromTheRain() {
        let wind = WindState(direction: SIMD2(1, 0), speed: 0.5, meanderRange: 0)
        var turned = float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1)))
        turned.columns.3 = SIMD4(5, 0, 0, 1)
        for (worldSpace, expected) in [(true, SIMD3<Float>(0, 10, 0)), (false, SIMD3(-10, 0, 0))] {
            var simulator = ParticleSimulator(
                definition: Self.definition(
                    modifiers: [Self.modifier(.wind(strength: 2))], worldSpace: worldSpace
                ),
                placementTransform: turned, seed: 1
            )
            simulator.particles = [Self.particle()]
            simulator.advance(deltaTime: 0.1, wind: wind, emissionScale: 1)
            #expect(simd_distance(simulator.particles[0].velocity, expected) < 1e-3)
        }
    }

    @Test func aWorldAlignedAxisTurnsOnlyWithALocalSystem() {
        var gravity = Self.gravity(axis: SIMD3(1, 0, 0), strength: 10)
        gravity.worldAligned = true
        let turned = float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1)))
        for (worldSpace, expected) in [(true, SIMD3<Float>(16, 0, 0)), (false, SIMD3(0, 16, 0))] {
            let field = ParticleForceField(
                modifiers: [Self.modifier(.gravity(gravity))], modelTransform: turned,
                worldSpace: worldSpace
            )
            var random = ParticleRandom(seed: 1)
            var particle = Self.particle()
            _ = field.move(&particle, deltaTime: 1, random: &random)
            #expect(simd_distance(particle.velocity, expected) < 1e-3)
        }
    }

    @Test func aSpinTakesAllWholeTurnsOff() {
        #expect(abs(ParticleSpin.advanced(6, by: 9) - (15 - 4 * .pi)) < 1e-4)
        #expect(ParticleSpin.advanced(31, by: 1) == 0)
        #expect(ParticleSpin.advanced(-8, by: 0) == -8)
    }

    private static func modifier(_ kind: ParticleModifier.Kind) -> ParticleModifier {
        ParticleModifier(name: nil, order: 0, active: true, kind: kind)
    }

    private static func gravity(axis: SIMD3<Float>, strength: Float) -> ParticleGravity {
        ParticleGravity(position: .zero, axis: axis, decay: 0, strength: strength, force: .planar)
    }

    private static func drag(axis: SIMD3<Float>, percentage: Float) -> ParticleDrag {
        ParticleDrag(
            position: .zero, axis: axis, percentage: percentage, range: .greatestFiniteMagnitude,
            rangeFalloff: .greatestFiniteMagnitude
        )
    }

    private static func particle() -> SimulatedParticle {
        SimulatedParticle(
            position: .zero, velocity: .zero, initialColor: .one, color: .one, initialRadius: 1,
            radius: 1, age: 0, lifetime: 100, atlasIndex: 0
        )
    }

    private static func definition(
        modifiers: [ParticleModifier], worldSpace: Bool
    ) -> ParticleSystemDefinition {
        ParticleSystemDefinition(
            name: "Forces", worldTransform: matrix_identity_float4x4, worldSpace: worldSpace,
            maxParticles: 4, emitters: [], modifiers: modifiers, subtextureOffsets: [],
            shaderPropertyRef: -1, alphaPropertyRef: -1, effectShader: nil, alphaProperty: nil
        )
    }
}
