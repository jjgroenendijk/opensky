// `PlayGamebryoAnimation` plays a named sequence of a placed mesh over its own controllers
// (docs/engine/papyrus-world-reads.md#playgamebryoanimation).

import OpenSkyActorPresentation
import OpenSkyFormatsAnimation
import OpenSkyFormatsMesh
@testable import OpenSkyObjectAnimation
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
private final class OneMeshWorld: NodeControllerWorld {
    var meshes: [CellNodeAnimation] = []
    var nodeControllerViewer: NIFBillboard.Viewer?

    func residentNodeAnimations() -> [CellNodeAnimation] {
        meshes
    }
}

@MainActor
struct NodeControllerScriptedSequenceTests {
    /// The wheel mesh, with a sequence "Lift" that holds the wheel at z 8.
    private func coordinator() throws -> (NodeControllerCoordinator, SkinnedPoseBuffer) {
        let file = try NodeControllerCoordinatorTests.file(flags: 0xC)
        let lift = NIFSequence(
            name: "Lift",
            timing: ControllerTiming(
                cycle: .clamp,
                frequency: 1,
                phase: 0,
                startTime: 0,
                stopTime: 1
            ),
            textKeys: [],
            tracks: [NIFSequenceTrack(target: .node("Wheel"), channel: .transform(
                NIFTransformChannel(translation: [0, 0, 8], rotation: nil, scale: nil, keys: nil)
            ))]
        )
        let rig = try #require(NodeControllerRig(
            animation: NIFNodeAnimationDecoder.animation(of: file), sequences: [lift]
        ))
        let world = OneMeshWorld()
        let pose = SkinnedPoseBuffer()
        world.meshes = [CellNodeAnimation(
            reference: 0x10, rig: rig, pose: pose, placement: matrix_identity_float4x4
        )]
        let nodes = NodeControllerCoordinator(world: world)
        nodes.sync()
        return (nodes, pose)
    }

    @Test func aPlayedSequencePosesItsNodesOverTheControllers() throws {
        let (nodes, pose) = try coordinator()
        #expect(nodes.playGamebryoSequence("lift", on: 0x10, startOver: true, easeIn: 0) == .played)
        nodes.tick(deltaTime: 0.5)
        let bone = try #require(pose.snapshot.bones.first)
        #expect(simd_distance(bone.translation, [0, 0, 8]) < 1e-4)
        #expect(nodes.scriptedSequence(of: 0x10) == "Lift")
    }

    @Test func anEaseInBlendsTheSequenceIn() throws {
        let (nodes, pose) = try coordinator()
        _ = nodes.playGamebryoSequence("Lift", on: 0x10, startOver: true, easeIn: 1)
        nodes.tick(deltaTime: 0.5)
        let bone = try #require(pose.snapshot.bones.first)
        #expect(simd_distance(bone.translation, [2.5, 0, 4]) < 1e-4)
    }

    @Test func aMissingMeshOrSequenceSaysWhy() throws {
        let (nodes, _) = try coordinator()
        #expect(nodes.playGamebryoSequence("Lift", on: 0x99, startOver: true, easeIn: 0)
            == .noController)
        #expect(nodes.playGamebryoSequence("Spin", on: 0x10, startOver: true, easeIn: 0)
            == .noSequence)
    }
}
