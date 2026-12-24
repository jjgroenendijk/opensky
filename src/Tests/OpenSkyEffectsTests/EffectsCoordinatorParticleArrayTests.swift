// The target nodes a particle array on an effect takes
// (docs/skyrim/formats/art-objects.md#particle-arrays).

import Foundation
@testable import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
@testable import OpenSkyRendering
import simd
import Testing

/// An actor whose skeleton is Root -> Hand -> MagicNode, and Root -> Foot.
private final class SkeletonWorld: EffectsWorld {
    var effectCamera: VisualEffectRuntime.CameraPose? {
        nil
    }

    func effectTransform(of _: ReferenceKey) -> float4x4? {
        matrix_identity_float4x4
    }

    func membraneTarget(of _: ReferenceKey) -> MembraneTarget? {
        nil
    }

    func detonateEffectExplosion(_: ReferenceKey, at _: SIMD3<Float>) {}

    func effectBoneSegments(of _: ReferenceKey) -> ParticleBoneSegments? {
        let matrices = [SIMD3<Float>(0, 0, 0), SIMD3(1, 0, 0), SIMD3(2, 0, 0), SIMD3(0, 0, -1)]
            .map { point in
                var matrix = matrix_identity_float4x4
                matrix.columns.3 = SIMD4(point, 1)
                return matrix
            }
        return ParticleBoneSegments(
            matrices: matrices, parents: [-1, 0, 1, 0], toWorld: matrix_identity_float4x4,
            names: ["Root", "Hand", "MagicNode", "Foot"]
        )
    }

    func beamAim(of _: ReferenceKey) -> SIMD3<Float>? {
        nil
    }
}

@MainActor
struct EffectsCoordinatorParticleArrayTests {
    private static let actor = ReferenceKey.plugin(name: "Skyrim.esm", objectID: 0x14)

    @Test func castingArtWalksFromTheHandBone() {
        let world = SkeletonWorld()
        let segments = EffectsCoordinator.arrayTargets(
            of: .node(Self.actor, "MagicNode"), walk: ParticleArrayWalk(excluded: []), world: world
        )
        #expect(segments.map(\.source) == [SIMD3(1, 0, 0), SIMD3(2, 0, 0)])
    }

    @Test func artOnTheActorWalksEveryNode() {
        let world = SkeletonWorld()
        let walk = ParticleArrayWalk(excluded: ["Foot"])
        #expect(EffectsCoordinator.arrayTargets(of: .actor(Self.actor), walk: walk, world: world)
            .count == 3)
        #expect(EffectsCoordinator.arrayTargets(
            of: .node(Self.actor, "Missing"), walk: walk, world: world
        ).isEmpty)
        #expect(EffectsCoordinator.arrayTargets(of: .point(.zero), walk: walk, world: world)
            .isEmpty)
        #expect(EffectsCoordinator.arrayTargets(of: .weapon(Self.actor), walk: walk, world: nil)
            .isEmpty)
    }

    @Test func theCoordinatorKeepsTheExcludeList() {
        let effects = EffectsCoordinator()
        var settings = ParticleArraySettings()
        settings.excludedNodes = ["Node1"]
        effects.particleArraySettings = settings
        #expect(effects.particleArraySettings.excludedNodes == ["Node1"])
    }

    @Test func aCarriedLightHasNoNodesWithoutMeshes() {
        #expect(EffectsCoordinator().lightNodes(ofModel: "torch.nif") == nil)
    }
}
