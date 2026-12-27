// Emitters, forces, and colliders that stand at a node of their own, which an animation moves
// (docs/skyrim/rendering/particle-motion.md#start-place).

import OpenSkyEngineTesting
@testable import OpenSkyFormatsMesh
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import simd
import Testing

struct ParticleObjectMovementTests {
    private static let moved = ["emitgeo": Self.place(SIMD3(0, 500, 0), scale: 3)]

    private static func place(_ offset: SIMD3<Float>, scale: Float = 1) -> float4x4 {
        var matrix = float4x4(diagonal: SIMD4(scale, scale, scale, 1))
        matrix.columns.3 = SIMD4(offset, 1)
        return matrix
    }

    private static func births(
        _ shape: ParticleEmitter.Shape, nodes: [String] = [], speed: Float = 0,
        rest: float4x4 = matrix_identity_float4x4, ancestors: [String] = [],
        deltas: [String: float4x4] = moved
    ) -> [SimulatedParticle] {
        var emitter = ParticleEmitter(
            name: nil, order: 0, active: true, speed: speed, speedVariation: 0, declination: 0,
            declinationVariation: 0, planarAngle: 0, planarAngleVariation: 0, initialColor: .one,
            initialRadius: 3, radiusVariation: 0, lifeSpan: 5, lifeSpanVariation: 0, shape: shape
        )
        emitter.objectNodes = nodes
        var definition = ParticleSystemDefinition(
            name: nil, worldTransform: rest, worldSpace: true, maxParticles: 64,
            emitters: [emitter], modifiers: [], subtextureOffsets: [], shaderPropertyRef: -1,
            alphaPropertyRef: -1, effectShader: nil, alphaProperty: nil,
            controllers: .steady(births: 100)
        )
        definition.ancestorNodes = ancestors
        var simulator = ParticleSimulator(
            definition: definition, placementTransform: matrix_identity_float4x4, seed: 1
        )
        simulator.move(to: matrix_identity_float4x4, nodeDeltas: deltas)
        simulator.advance(deltaTime: 0.1, wind: .calm, emissionScale: 1)
        return simulator.particles
    }

    private static func source(
        velocity: MeshEmitterSource.Velocity, axis: SIMD3<Float> = .zero
    ) -> MeshEmitterSource {
        MeshEmitterSource(
            meshRefs: [], velocity: velocity, emitFrom: .faceCenter, emissionAxis: axis,
            parts: [MeshEmitterSource.Part(
                objectNodes: ["emitgeo:0", "emitgeo"],
                positions: [SIMD3(9, 0, 0), SIMD3(12, 0, 0), SIMD3(9, 0, 3)],
                triangles: [SIMD3(0, 2, 1)]
            )]
        )
    }

    /// The puffs of the dragon's fire: the node of the emitter shape moves and grows. The
    /// system itself has a scale of its own, which does not change the place.
    @Test func aMeshEmitterGivesBirthsOnItsMovedShape() throws {
        let births = Self.births(
            .mesh(Self.source(velocity: .normals)), speed: 10,
            rest: float4x4(diagonal: SIMD4(0.5, 0.5, 0.5, 1))
        )
        let youngest = try #require(births.first)
        // The shape's centre (10, 0, 1) at rest scale 0.5, then three times as large.
        #expect(simd_distance(youngest.position, SIMD3(15, 500, 1.5)) < 1e-3)
        // The scale of the shape changes neither the speed nor the size.
        #expect(simd_distance(youngest.velocity, SIMD3(0, 5, 0)) < 1e-3)
        #expect(youngest.radius == 1.5)
    }

    @Test func theEmissionAxisTurnsWithTheShapeAndARandomOneDoesNot() throws {
        let turned = ["emitgeo": float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1)))]
        let axis = try #require(Self.births(
            .mesh(Self.source(velocity: .direction, axis: SIMD3(1, 0, 0))), speed: 10,
            deltas: turned
        ).first)
        #expect(simd_distance(axis.velocity, SIMD3(0, 10, 0)) < 1e-3)
        let random = Self.births(.mesh(Self.source(velocity: .random)), speed: 10)
        #expect(random.allSatisfy { abs(simd_length($0.velocity) - 10) < 1e-3 })
        #expect(Set(random.map(\.velocity)).count > 1)
    }

    /// The place counts from the rest of the object, whatever carries the system itself.
    @Test func aVolumeEmitterFollowsItsObjectAndNotTheSystem() {
        let births = Self.births(
            .sphere(radius: 0), nodes: ["emitgeo"], rest: Self.place(SIMD3(7, 0, 0)),
            ancestors: ["arm"],
            deltas: Self.moved.merging(["arm": Self.place(SIMD3(0, 0, 90))]) { $1 }
        )
        #expect(!births.isEmpty)
        #expect(births.allSatisfy { simd_distance($0.position, SIMD3(21, 500, 0)) < 1e-3 })
        // An emitter without an object of its own moves with the system.
        let own = Self.births(
            .sphere(radius: 0), ancestors: ["arm"], deltas: ["arm": Self.place(SIMD3(0, 0, 90))]
        )
        #expect(own.allSatisfy { simd_distance($0.position, SIMD3(0, 0, 90)) < 1e-3 })
    }

    /// A bomb moves with its object without its scale; a collider also grows with it.
    @Test func forcesAndCollidersStandAtTheirMovedObjects() {
        var bomb = ParticleModifier(name: nil, order: 0, active: true, kind: .bomb(ParticleBomb(
            position: .zero, axis: SIMD3(0, 0, 1), decay: 0, deltaV: 100, decayType: .none,
            symmetry: .spherical
        )))
        bomb.objectNodes = ["emitgeo"]
        func pushed(by modifiers: [ParticleModifier]) -> SIMD3<Float> {
            let field = ParticleForceField(
                modifiers: modifiers, modelTransform: matrix_identity_float4x4,
                movement: { ParticleSimulator.delta(of: $0, in: Self.moved) }
            )
            var particle = SimulatedParticle(
                position: SIMD3(0, 400, 0), velocity: .zero, initialColor: .one, color: .one,
                initialRadius: 1, radius: 1, age: 0, lifetime: 9, atlasIndex: 0
            )
            var random = ParticleRandom(seed: 1)
            _ = field.move(&particle, deltaTime: 0.1, random: &random)
            return particle.velocity
        }
        #expect(simd_distance(pushed(by: [bomb]), SIMD3(0, -10, 0)) < 1e-3)
        bomb.objectNodes = []
        #expect(simd_distance(pushed(by: [bomb]), SIMD3(0, 10, 0)) < 1e-3)

        var ball = ParticleCollider(
            bounce: 1, diesOnCollide: true, shape: .sphere(center: .zero, radius: 20)
        )
        ball.objectNodes = ["emitgeo"]
        let field = ParticleForceField(
            modifiers: [ParticleModifier(
                name: nil, order: 0, active: true, kind: .colliders([ball])
            )],
            modelTransform: matrix_identity_float4x4,
            movement: { ParticleSimulator.delta(of: $0, in: Self.moved) }
        )
        var particle = SimulatedParticle(
            position: SIMD3(0, 430, 0), velocity: SIMD3(0, 200, 0), initialColor: .one,
            color: .one, initialRadius: 1, radius: 1, age: 0, lifetime: 9, atlasIndex: 0
        )
        var random = ParticleRandom(seed: 1)
        // It reaches 450, inside the sphere of 60 around 500.
        #expect(!field.move(&particle, deltaTime: 0.1, random: &random))
    }
}
