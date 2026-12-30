// `PlayGamebryoAnimation` plays a named sequence of a placed mesh over its own controllers
// (docs/skyrim/scripting/papyrus-world-reads.md#playgamebryoanimation).

import OpenSkyActorPresentation
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
@testable import OpenSkyObjectAnimation
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
private final class OneMeshWorld: NodeControllerWorld {
    var meshes: [CellNodeAnimation] = []
    var nodeControllerViewer: NIFBillboard.Viewer?
    var passedKeys: [(String, UInt32)] = []

    func residentNodeAnimations() -> [CellNodeAnimation] {
        meshes
    }

    func referenceKey(of reference: UInt32) -> ReferenceKey? {
        .generated(UInt64(reference))
    }

    func nodeSequencePassed(textKey name: String, reference: UInt32) {
        passedKeys.append((name, reference))
    }
}

@MainActor
struct NodeControllerScriptedSequenceTests {
    /// The wheel mesh, with a sequence "Lift" that holds the wheel at z 8.
    private func coordinator() throws -> (NodeControllerCoordinator, SkinnedPoseBuffer) {
        let fixture = try coordinatorAndWorld()
        return (fixture.nodes, fixture.pose)
    }

    private struct Fixture {
        let nodes: NodeControllerCoordinator
        let pose: SkinnedPoseBuffer
        let world: OneMeshWorld
    }

    private func coordinatorAndWorld() throws -> Fixture {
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
            textKeys: [NIFKey(time: 0.5, value: "Enum: HitShader")],
            tracks: [NIFSequenceTrack(target: .node("Wheel"), channel: .transform(
                NIFTransformChannel(translation: [0, 0, 8], rotation: nil, scale: nil, keys: nil)
            ))]
        )
        let hold = NIFSequence(name: "Hold", timing: lift.timing, textKeys: [], tracks: [])
        let rig = try #require(NodeControllerRig(
            animation: NIFNodeAnimationDecoder.animation(of: file), sequences: [lift, hold]
        ))
        let world = OneMeshWorld()
        let pose = SkinnedPoseBuffer()
        world.meshes = [CellNodeAnimation(
            reference: 0x10, rig: rig, pose: pose, placement: matrix_identity_float4x4
        )]
        let nodes = NodeControllerCoordinator(world: world)
        nodes.sync()
        return Fixture(nodes: nodes, pose: pose, world: world)
    }

    @Test func aStoppedSequenceStandsWhereItWouldWithoutTheStop() throws {
        let (nodes, _) = try coordinator()
        nodes.tick(deltaTime: 2)
        _ = nodes.playGamebryoSequence("Lift", on: 0x10, startOver: true, easeIn: 0)
        nodes.tick(deltaTime: 4)
        _ = nodes.playGamebryoSequence("Hold", on: 0x10, startOver: true, easeIn: 0)
        nodes.tick(deltaTime: 3)
        _ = nodes.playGamebryoSequence("Lift", on: 0x10, startOver: false, easeIn: 0)
        #expect(nodes.savedSequences().values.first == SavedObjectSequence(
            name: "Lift", seconds: 7
        ))
    }

    @Test func aSequenceThatNeverRanStartsAtItsFirstFrame() throws {
        let (nodes, _) = try coordinator()
        nodes.tick(deltaTime: 2)
        _ = nodes.playGamebryoSequence("Lift", on: 0x10, startOver: false, easeIn: 0)
        #expect(nodes.savedSequences().values.first?.seconds == 0)
    }

    @Test func aPlayedSequenceReportsEachTextKeyItPasses() throws {
        let fixture = try coordinatorAndWorld()
        let (nodes, world) = (fixture.nodes, fixture.world)
        _ = nodes.playGamebryoSequence("Lift", on: 0x10, startOver: true, easeIn: 0)
        nodes.tick(deltaTime: 0.25)
        #expect(world.passedKeys.isEmpty)
        nodes.tick(deltaTime: 0.5)
        #expect(world.passedKeys.map(\.0) == ["Enum: HitShader"])
        #expect(world.passedKeys.map(\.1) == [0x10])
        nodes.tick(deltaTime: 0.5)
        #expect(world.passedKeys.count == 1)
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

    /// The example of the page: the sequence goes on where the player left it.
    @Test func aSequenceGoesOnAfterItsCellWasUnloaded() throws {
        let fixture = try coordinatorAndWorld()
        let (nodes, world) = (fixture.nodes, fixture.world)
        let key = ReferenceKey.generated(0x10)
        _ = nodes.playGamebryoSequence("Lift", on: 0x10, startOver: true, easeIn: 2)
        nodes.tick(deltaTime: 0.25)
        let meshes = world.meshes
        world.meshes = []
        nodes.sync()
        nodes.tick(deltaTime: 60)
        let saved = SavedObjectSequence(name: "Lift", seconds: 0.25)
        #expect(nodes.savedSequences() == [key: saved])
        world.meshes = meshes
        nodes.sync()
        #expect(nodes.savedSequences() == [key: saved])
        nodes.tick(deltaTime: 0.25)
        let bone = try #require(fixture.pose.snapshot.bones.first)
        #expect(simd_distance(bone.translation, [0, 0, 8]) < 1e-4, "the ease-in is over")
    }

    @Test func aLoadStopsWhatPlaysAndGoesOnWithTheSave() throws {
        let (nodes, _) = try coordinator()
        let key = ReferenceKey.generated(0x10)
        _ = nodes.playGamebryoSequence("Lift", on: 0x10, startOver: true, easeIn: 0)
        nodes.restoreSequences([:])
        #expect(nodes.scriptedSequence(of: 0x10) == nil)
        nodes.restoreSequences([key: SavedObjectSequence(name: "Spin", seconds: 1)])
        #expect(nodes.savedSequences().isEmpty)
        let saved = [key: SavedObjectSequence(name: "Lift", seconds: 0.5)]
        nodes.restoreSequences(saved)
        #expect(nodes.savedSequences() == saved)
    }

    @Test func aMissingMeshOrSequenceSaysWhy() throws {
        let (nodes, _) = try coordinator()
        #expect(nodes.playGamebryoSequence("Lift", on: 0x99, startOver: true, easeIn: 0)
            == .noController)
        #expect(nodes.playGamebryoSequence("Spin", on: 0x10, startOver: true, easeIn: 0)
            == .noSequence)
    }
}
