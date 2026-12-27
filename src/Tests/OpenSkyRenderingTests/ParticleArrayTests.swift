// Particle arrays: births on source lines, and the walk over a target's nodes.
// Rules: docs/skyrim/formats/art-objects.md#particle-arrays.

import OpenSkyEngineTesting
import OpenSkyFormatsMesh
import OpenSkyRenderCore
@testable import OpenSkyRendering
import simd
import Testing

struct ParticleArrayTests {
    @Test func aParticleIsBornOnAnOwnSourceLine() {
        var simulator = simulator(segments: [
            ParticleArraySegment(parent: SIMD3(0, 0, 0), source: SIMD3(0, 0, 10))
        ])
        advance(&simulator)
        #expect(!simulator.particles.isEmpty)
        for particle in simulator.particles {
            #expect(abs(particle.position.x - 100) < 1e-3)
            #expect(particle.position.y == 0)
            #expect((0 ... 10).contains(particle.position.z))
        }
    }

    @Test func targetLinesAreInWorldSpace() {
        var simulator = simulator(segments: [])
        simulator.arrayTargets = [
            ParticleArraySegment(parent: SIMD3(5, 5, 5), source: SIMD3(5, 5, 5))
        ]
        advance(&simulator)
        #expect(!simulator.particles.isEmpty)
        for particle in simulator.particles {
            #expect(simd_distance(particle.position, SIMD3(5, 5, 5)) < 1e-3)
        }
    }

    @Test func withNoSourceAParticleStartsAtTheOrigin() {
        var simulator = simulator(segments: [])
        advance(&simulator)
        #expect(!simulator.particles.isEmpty)
        for particle in simulator.particles {
            #expect(simd_distance(particle.position, SIMD3(100, 0, 0)) < 1e-3)
        }
    }

    @Test func theWalkSkipsExcludedNodesButVisitsTheirChildren() {
        // root(0) -> hand(1) -> node1(2) -> finger(3); root -> foot(4)
        let nodes = ParticleArrayNodes(
            names: ["Root", "Hand", "Node1", "Finger", "Foot"],
            parents: [-1, 0, 1, 2, 0],
            positions: [.zero, SIMD3(1, 0, 0), SIMD3(2, 0, 0), SIMD3(3, 0, 0), SIMD3(0, 0, -1)]
        )
        let walk = ParticleArrayWalk(excluded: ["Node1", " Node2"], emitterObjects: ["Foot"])
        #expect(walk.segments(of: nodes, from: 1) == [
            ParticleArraySegment(parent: SIMD3(0, 0, 0), source: SIMD3(1, 0, 0)),
            ParticleArraySegment(parent: SIMD3(2, 0, 0), source: SIMD3(3, 0, 0))
        ])
        #expect(walk.segments(of: nodes, from: nil).first
            == ParticleArraySegment(parent: .zero, source: .zero))
        #expect(walk.segments(of: nodes, from: nil).count == 3)
        #expect(nodes.index(of: "hand") == 1)
    }

    @Test func bonesInRigSpaceBecomeWorldNodes() {
        var bone = matrix_identity_float4x4
        bone.columns.3 = SIMD4(0, 0, 2, 1)
        var toWorld = matrix_identity_float4x4
        toWorld.columns.3 = SIMD4(10, 0, 0, 1)
        let segments = ParticleBoneSegments(
            matrices: [matrix_identity_float4x4, bone], parents: [-1, 0], toWorld: toWorld,
            names: ["Root", "Spine"]
        )
        #expect(segments.nodes?.positions == [SIMD3(10, 0, 0), SIMD3(10, 0, 2)])
        #expect(segments.nodes?.parents == [-1, 0])
    }

    private func advance(_ simulator: inout ParticleSimulator) {
        for _ in 0 ..< 10 {
            simulator.advance(deltaTime: 0.05, wind: .calm, emissionScale: 1)
        }
    }

    private func simulator(segments: [ParticleArraySegment]) -> ParticleSimulator {
        var placement = matrix_identity_float4x4
        placement.columns.3 = SIMD4(100, 0, 0, 1)
        let definition = ParticleSystemDefinition(
            name: "Synthetic array",
            worldTransform: matrix_identity_float4x4,
            worldSpace: true,
            maxParticles: 16,
            emitters: [ParticleEmitter(
                name: "Array", order: 0, active: true, speed: 0, speedVariation: 0,
                declination: 0, declinationVariation: 0, planarAngle: 0, planarAngleVariation: 0,
                initialColor: SIMD4(repeating: 1), initialRadius: 1, radiusVariation: 0,
                lifeSpan: 2, lifeSpanVariation: 0,
                shape: .array(ParticleArraySource(segments: segments))
            )],
            modifiers: [],
            subtextureOffsets: [],
            shaderPropertyRef: -1,
            alphaPropertyRef: -1,
            effectShader: nil,
            alphaProperty: nil,
            controllers: .steady(births: 6)
        )
        return ParticleSimulator(definition: definition, placementTransform: placement, seed: 5)
    }
}
