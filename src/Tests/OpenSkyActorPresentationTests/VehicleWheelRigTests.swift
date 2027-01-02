// The drawn parts of a cart: its wheel nodes and front bar, each moved with its body.

@testable import OpenSkyActorPresentation
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import simd
import Testing

struct VehicleWheelRigTests {
    private static func file(_ nodes: [(name: String, place: SIMD3<Float>)]) throws -> NIFFile {
        let children = nodes.indices.map { Int32($0 + 1) }
        return try NIFFile(data: NIFFixture.file(
            blocks: [.init("NiNode", NIFFixture.niNode(children: children))]
                + nodes.enumerated().map { index, node in
                    .init("NiNode", NIFFixture.niNode(prefix: NIFFixture.avObjectPrefix(
                        nameIndex: UInt32(index), translation: node.place
                    )))
                },
            strings: nodes.map(\.name)
        ))
    }

    @Test func aModelWithoutWheelsHasNoRig() throws {
        #expect(try VehicleWheelRig(file: Self.file([("FrontBar", [0, 0, 50])])) == nil)
    }

    @Test func theShaftsArePartOfTheRig() throws {
        let rig = try #require(try VehicleWheelRig(file: Self.file([
            ("FrontHorseCarriage01", [0, 69, 45]), ("FrontBar", [0, 0, 52]),
            ("WheelBackLeft", [-70, -215, 58])
        ])))
        #expect(rig.skeleton.boneNames == ["WheelBackLeft", "FrontBar", "FrontHorseCarriage01"])
    }

    @Test func anObjectWithJointsRigsItsMovingNodesOnly() throws {
        let file = try Self.file([("Bracket", [0, 0, 52]), ("Board", [0, 0, 20])])
        let rig = try #require(try VehicleWheelRig(file: file, nodes: ["board"]))
        #expect(rig.skeleton.boneNames == ["Board"])
        #expect(try VehicleWheelRig(file: file, nodes: ["lamp"]) == nil)
    }

    @Test func eachPartMovesWithItsBody() throws {
        let rig = try #require(try VehicleWheelRig(file: Self.file([
            ("FrontBar", [0, 0, 52]), ("WheelBackLeft", [-70, -215, 58])
        ])))
        #expect(rig.skeleton.boneNames == ["WheelBackLeft", "FrontBar"])
        let pose = rig.pose(["wheelbackleft": MatrixMath.translation([0, 5, 1])])
        #expect(pose.count == 2)
        #expect(simd_distance(pose[0].translation, [-70, -210, 59]) < 0.001)
        #expect(pose[1].translation == rig.skeleton.referencePose[1].translation)
    }
}
