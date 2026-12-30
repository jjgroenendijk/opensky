// A placed mesh's free-running node controllers pose its own copy: the moved node is a
// bone, and the coordinator publishes it on the mesh's clock.

import OpenSkyActorPresentation
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
@testable import OpenSkyObjectAnimation
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
private final class FakeNodeWorld: NodeControllerWorld {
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
struct NodeControllerCoordinatorTests {
    /// A root with a "Wheel" child whose controller slides it from x 0 to x 10 in a second.
    static func file(flags: UInt16) throws -> NIFFile {
        typealias Block = NIFFixture.Block
        let wheel = NIFFixture.niNode(
            prefix: NIFFixture.avObjectPrefix(nameIndex: 1, controllerRef: 2), children: []
        )
        return try NIFFile(data: NIFFixture.file(blocks: [
            Block("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(nameIndex: 0), children: [1]
            )),
            Block("NiNode", wheel),
            Block("NiTransformController", NIFBlockFixture.transformController(
                flags: flags, interpolator: 3
            )),
            Block("NiTransformInterpolator", NIFFixture.transformInterpolator(data: 4)),
            Block("NiTransformData", NIFFixture.transformData(
                rotations: [], translations: [(0, .zero), (1, [10, 0, 0])]
            ))
        ], strings: ["Root", "Wheel"]))
    }

    @Test func theMovedNodeIsABoneThatTheCoordinatorPoses() throws {
        let rig = try #require(try NodeControllerRig(file: Self.file(flags: 0xC)))
        #expect(rig.skeleton.boneNames == ["Wheel"])
        let world = FakeNodeWorld()
        let pose = SkinnedPoseBuffer()
        world.meshes = [CellNodeAnimation(
            reference: 0x10, rig: rig, pose: pose, placement: matrix_identity_float4x4
        )]
        let nodes = NodeControllerCoordinator(world: world)
        nodes.sync()
        nodes.tick(deltaTime: 0.5)
        let bone = try #require(pose.snapshot.bones.first)
        #expect(abs(bone.translation.x - 5) < 1e-4)
        #expect(nodes.nodes(of: 0x10)?.first?.name == "Wheel")
        let posed = try #require(nodes.posedNode(of: 0x10, named: "wheel"))
        #expect(abs(posed.columns.3.x - 5) < 1e-4)
        #expect(nodes.posedNode(of: 0x10, named: "Missing") == nil)
        #expect(nodes.posedNode(of: 0x11, named: "Wheel") == nil)
    }

    @Test func aMovingPartIsFoundByItsNodeName() throws {
        let rig = try #require(try MovingPartRig(
            file: Self.file(flags: 0xC), boneNames: ["Wheel", "Gone"]
        ))
        #expect(rig.part(named: "WHEEL") == 0)
        #expect(rig.part(named: "Gone") == nil)
        #expect(rig.part(named: "Root") == nil)
    }

    @Test func aBillboardIsABoneThatTurnsToTheCamera() throws {
        var glow = NIFFixture.niNode(
            prefix: NIFFixture.avObjectPrefix(nameIndex: 1, translation: [0, 0, 50]),
            children: []
        )
        glow.appendUInt16(4)
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(nameIndex: 0), children: [1]
            )),
            .init("NiBillboardNode", glow)
        ], strings: ["Root", "Glow"]))
        let rig = try #require(try NodeControllerRig(file: file))
        #expect(rig.skeleton.boneNames == ["Glow"])
        let world = FakeNodeWorld()
        world.nodeControllerViewer = NIFBillboard.Viewer(
            eye: [100, 0, 50], forward: [-1, 0, 0], up: [0, 0, 1]
        )
        let pose = SkinnedPoseBuffer()
        world.meshes = [CellNodeAnimation(
            reference: 0x10, rig: rig, pose: pose,
            placement: MatrixMath.translation([0, 100, 0])
        )]
        let nodes = NodeControllerCoordinator(world: world)
        nodes.isEnabled = false
        nodes.sync()
        nodes.tick(deltaTime: 0.1)
        // The camera sits at mesh x 100, y -100, so +Z turns that way, also with the
        // "Animated objects" setting off.
        let bone = try #require(pose.snapshot.bones.first)
        let facing = bone.rotation.act([0, 0, 1])
        #expect(simd_length(facing - simd_normalize(SIMD3(1, -1, 0))) < 1e-4)
        #expect(nodes.nodes(of: 0x10)?.first?.controllers == ["NiBillboardNode mode 4"])
    }

    /// A root with billboard "Glow"; `nested` puts billboard "Inner" below it.
    static func billboardFile(nested: Bool) throws -> NIFFile {
        var glow = NIFFixture.niNode(
            prefix: NIFFixture.avObjectPrefix(nameIndex: 1), children: nested ? [2] : []
        )
        glow.appendUInt16(4)
        var inner = NIFFixture.niNode(prefix: NIFFixture.avObjectPrefix(nameIndex: 2))
        inner.appendUInt16(4)
        var blocks: [NIFFixture.Block] = [
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(nameIndex: 0), children: [1]
            )),
            .init("NiBillboardNode", glow)
        ]
        if nested {
            blocks.append(.init("NiBillboardNode", inner))
        }
        return try NIFFile(data: NIFFixture.file(
            blocks: blocks, strings: ["Root", "Glow", "Inner"]
        ))
    }

    @Test func aRigOfOnlyBillboardsLeavesTheTurnToTheVertexShader() throws {
        let rig = try #require(try NodeControllerRig(file: Self.billboardFile(nested: false)))
        #expect(rig.movesOnlyShaderBillboards(particleAncestors: [["root"]]))
        // A particle system below the billboard must move with it, so the CPU turns it.
        #expect(!rig.movesOnlyShaderBillboards(particleAncestors: [["glow", "root"]]))
        let nested = try #require(try NodeControllerRig(file: Self.billboardFile(nested: true)))
        #expect(!nested.movesOnlyShaderBillboards(particleAncestors: []))
        let wheel = try #require(try NodeControllerRig(file: Self.file(flags: 0xC)))
        #expect(!wheel.movesOnlyShaderBillboards(particleAncestors: []))
    }

    @Test func aMeshWithOnlyInactiveControllersGetsNoRig() throws {
        #expect(try NodeControllerRig(file: Self.file(flags: 0x4)) == nil)
    }

    @Test func aDepartedMeshStopsPlaying() throws {
        let rig = try #require(try NodeControllerRig(file: Self.file(flags: 0xC)))
        let world = FakeNodeWorld()
        world.meshes = [CellNodeAnimation(
            reference: 0x10, rig: rig, pose: SkinnedPoseBuffer(),
            placement: matrix_identity_float4x4
        )]
        let nodes = NodeControllerCoordinator(world: world)
        nodes.sync()
        world.meshes = []
        nodes.sync()
        #expect(nodes.references.isEmpty)
    }
}
