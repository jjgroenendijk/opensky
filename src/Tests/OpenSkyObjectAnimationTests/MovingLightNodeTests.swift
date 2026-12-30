// The `AttachLight` node of an animated mesh tells the light where it is.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
@testable import OpenSkyObjectAnimation
import OpenSkyRenderCore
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
struct MovingLightNodeTests {
    /// A root moved by (0, 0, 7) with the children "Arm" and "Rest". The controller of "Arm"
    /// slides it from x 0 to x 10 in a second. `light` names the child of "Arm" at y 3.
    private static func rig(arm: String = "Arm", light: String, rest: String = "Rest") throws
        -> NodeControllerRig
    {
        typealias Block = NIFFixture.Block
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            Block("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(nameIndex: 0, translation: [0, 0, 7]),
                children: [1, 6]
            )),
            Block("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(nameIndex: 1, controllerRef: 2), children: [5]
            )),
            Block("NiTransformController", NIFBlockFixture.transformController(
                flags: 0xC, interpolator: 3
            )),
            Block("NiTransformInterpolator", NIFFixture.transformInterpolator(data: 4)),
            Block("NiTransformData", NIFFixture.transformData(
                rotations: [], translations: [(0, .zero), (1, [10, 0, 0])]
            )),
            Block("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(nameIndex: 2, translation: [0, 3, 0])
            )),
            Block("NiNode", NIFFixture.niNode(prefix: NIFFixture.avObjectPrefix(nameIndex: 3)))
        ], strings: ["Root", arm, light, rest]))
        return try #require(try NodeControllerRig(file: file))
    }

    /// The controller may sit on the light's node or on one above it.
    @Test(arguments: [("Arm", "attachlight", Float(3)), ("AttachLight", "Lamp", 0)])
    func theLightFollowsItsNode(arm: String, light: String, side: Float) throws {
        let world = FakeNodeWorld()
        let mesh = try CellNodeAnimation(
            reference: 0x10, rig: Self.rig(arm: arm, light: light), pose: SkinnedPoseBuffer(),
            placement: MatrixMath.translation([100, 0, 0])
        )
        world.meshes = [mesh]
        let mount = try #require(mesh.lightMount)
        #expect(mount.node == nil)
        let nodes = NodeControllerCoordinator(world: world)
        nodes.sync()
        nodes.tick(deltaTime: 0.5)
        let place = try #require(mount.node?.columns.3)
        #expect(simd_distance(place, SIMD4(105, side, 0, 1)) < 1e-3)
    }

    @Test func aNodeThatStandsStillNeedsNoMount() throws {
        #expect(try Self.rig(light: "Lamp", rest: "AttachLight").lightNode == nil)
        #expect(try Self.rig(light: "Lamp").lightNode == nil)
    }
}
