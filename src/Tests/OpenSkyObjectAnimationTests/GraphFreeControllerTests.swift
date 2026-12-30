// A graph mesh still plays the node controllers that none of its sequences drives, on the
// game clock that all meshes share. Synthetic nodes only.

import OpenSkyActorPresentation
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
@testable import OpenSkyObjectAnimation
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
private final class LateMeshWorld: NodeControllerWorld {
    var meshes: [CellNodeAnimation] = []
    var nodeControllerViewer: NIFBillboard.Viewer?

    func residentNodeAnimations() -> [CellNodeAnimation] {
        meshes
    }

    func referenceKey(of reference: UInt32) -> ReferenceKey? {
        .generated(UInt64(reference))
    }

    func nodeSequencePassed(textKey _: String, reference _: UInt32) {}
}

@MainActor
struct GraphFreeControllerTests {
    /// The coordinator fixture: "Wheel" slides from x 0 to x 10 in a second.
    private static func animation() throws -> NIFNodeAnimation {
        try NIFNodeAnimationDecoder.animation(of: NodeControllerCoordinatorTests.file(flags: 0xC))
    }

    private static func sequence(moving node: String) -> NIFSequence {
        NIFSequence(
            name: "Open",
            timing: ControllerTiming(
                cycle: .clamp,
                frequency: 1,
                phase: 0,
                startTime: 0,
                stopTime: 1
            ),
            textKeys: [],
            tracks: [NIFSequenceTrack(
                target: .node(node),
                channel: .transform(NIFTransformChannel(
                    translation: SIMD3(0, 0, 3), rotation: nil, scale: nil, keys: nil
                ))
            )]
        )
    }

    private static func bone(_ translation: SIMD3<Float>) -> HKABonePose {
        HKABonePose(
            translation: translation, rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: [1, 1, 1]
        )
    }

    @Test func aControllerOnANodeNoSequenceMovesStillPlays() throws {
        let rig = try #require(NodeControllerRig(
            animation: Self.animation(), lagOnly: true, sequences: [Self.sequence(moving: "Root")]
        ))
        #expect(rig.freeControllerNodes == [1])
        #expect(Set(rig.boneNodes) == [0, 1])
        var animator = NIFNodeAnimator(animation: rig.animation)
        animator.step(deltaTime: 0.5)
        #expect(abs(animator.locals[1].translation.x - 5) < 1e-4)
    }

    @Test func aControllerOnANodeASequenceMovesIsLeftToTheGraph() throws {
        let rig = try #require(NodeControllerRig(
            animation: Self.animation(), lagOnly: true, sequences: [Self.sequence(moving: "wheel")]
        ))
        #expect(rig.animation.controllers.isEmpty)
        #expect(rig.freeControllerNodes.isEmpty)
        #expect(rig.boneNodes == [1])
    }

    @Test func theGraphPoseOfABoneWinsOverAFreeController() throws {
        let nodes = try #require(NodeControllerRig(animation: Self.animation(), lagOnly: true))
        let graph = HKASkeleton(
            name: nil,
            bones: ["Wheel"].map { HKABone(name: $0, lockTranslation: false) },
            parentIndices: [-1],
            referencePose: [Self.bone(.zero)]
        )
        let rig = try #require(EffectPoseRig(nodes: nodes, graph: graph))
        var animator = NIFNodeAnimator(animation: nodes.animation)
        animator.step(deltaTime: 0.5)
        let poses = rig.bonePoses(graph: [Self.bone([0, 7, 0])], animator: animator)
        #expect(simd_distance(poses[0].translation, [0, 7, 0]) < 1e-4)
    }

    @Test func aMeshThatLoadsLateStartsOnTheSharedClock() throws {
        let rig = try #require(NodeControllerRig(animation: Self.animation()))
        let world = LateMeshWorld()
        let nodes = NodeControllerCoordinator(world: world)
        nodes.tick(deltaTime: 0.75)
        let pose = SkinnedPoseBuffer()
        world.meshes = [CellNodeAnimation(
            reference: 0x20, rig: rig, pose: pose, placement: matrix_identity_float4x4
        )]
        nodes.sync()
        nodes.tick(deltaTime: 0.1)
        // The mesh is posed at 0.85 s on the shared clock, not at 0.1 s on a clock of its own.
        var reference = NIFNodeAnimator(animation: rig.animation)
        reference.step(deltaTime: 0.85)
        let bone = try #require(pose.snapshot.bones.first)
        #expect(abs(bone.translation.x - reference.locals[1].translation.x) < 1e-4)
        #expect(abs(bone.translation.x - 1) > 1e-2)
        #expect(abs(nodes.clock - 0.85) < 1e-5)
    }
}
