// A sequence door: a gate whose one leaf rises 100 units in `Open` and falls in
// `Close`. Its rig, its motion and text keys, its coordinator, and its moving collision.

import Foundation
@testable import OpenSkyActorPresentation
@testable import OpenSkyCells
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
@testable public import OpenSkyObjectAnimation
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
private final class FakeDoorWorld: SequenceDoorWorld {
    var doors: [CellSequenceDoor] = []
    var wantsOpen = false

    func residentSequenceDoors() -> [CellSequenceDoor] {
        doors
    }

    func sequenceDoorWantsOpen(_: CellSequenceDoor) -> Bool {
        wantsOpen
    }
}

@MainActor
struct SequenceDoorTests {
    static func moved(_ offset: SIMD3<Float>) -> float4x4 {
        MatrixMath.placement(position: offset, rotation: .zero, scale: 1)
    }

    static func rig() throws -> SequenceDoorRig {
        let file = try NIFFile(data: SequenceDoorFixture.file())
        return try #require(try SequenceDoorRig(file: file))
    }

    @Test func theRigMovesTheLeafFromItsRest() throws {
        let rig = try Self.rig()
        #expect(rig.skeleton.boneNames == ["Leaf"])
        #expect(rig.leaf(ofBlock: 1) == 0)
        #expect(rig.leaf(ofBlock: 0) == nil)
        let closed = rig.leafTransforms(.close, at: rig.close.timing.stopTime)
        #expect(closed[0].columns.3 == SIMD4(10, 0, 0, 1))
        let open = rig.leafTransforms(.open, at: rig.open.timing.stopTime)
        #expect(open[0].columns.3 == SIMD4(10, 0, 100, 1))
        #expect(rig.leafDeltas(open)[0].columns.3 == SIMD4(0, 0, 100, 1))
    }

    @Test func aMeshWithoutBothSequencesIsNoDoor() throws {
        let file = try NIFFile(data: SequenceDoorFixture.file(withClose: false))
        #expect(try SequenceDoorRig(file: file) == nil)
    }

    @Test func theMotionOpensPassesItsKeysAndTurnsBack() throws {
        let rig = try Self.rig()
        var motion = SequenceDoorMotion(open: false, rig: rig)
        #expect(motion.phase == .closed)
        #expect(motion.step(wantsOpen: false, deltaTime: 1, rig: rig).isEmpty)
        #expect(motion.step(wantsOpen: true, deltaTime: 0.5, rig: rig)
            == ["start", "Sound: GateOpen"])
        #expect(motion.phase == .opening)
        #expect(motion.phase.openStateCode == 2)
        #expect(motion.step(wantsOpen: true, deltaTime: 1, rig: rig) == ["end"])
        #expect(motion.phase == .open)
        #expect(motion.phase.openStateCode == 1)

        _ = motion.step(wantsOpen: false, deltaTime: 0.25, rig: rig)
        #expect(motion.phase == .closing)
        #expect(motion.phase.openStateCode == 4)
        _ = motion.step(wantsOpen: true, deltaTime: 0, rig: rig)
        #expect(motion.phase == .opening)
        #expect(abs(motion.time - 0.75) < 0.0001, "turned back 25% from open")
    }

    @Test func theCoordinatorPosesKeepsMotionAcrossARebuildAndDropsADepartedDoor() throws {
        let rig = try Self.rig()
        let world = FakeDoorWorld()
        let first = CellSequenceDoor(
            reference: 0x20, rig: rig, pose: SkinnedPoseBuffer()
        )
        world.doors = [first]
        let doors = SequenceDoorCoordinator(world: world)
        #expect(doors.sync().isEmpty)
        _ = doors.tick(deltaTime: 0)
        #expect(first.pose.bones.first?.translation == SIMD3(10, 0, 0))
        #expect(doors.openStateCode(of: 0x20) == 3)

        world.wantsOpen = true
        #expect(doors.openStateCode(of: 0x20) == 2, "a move asked for reads as started")
        let opening = doors.tick(deltaTime: 0.5)
        #expect(opening.prefix(2) == [
            .textKey("start", reference: 0x20), .textKey("Sound: GateOpen", reference: 0x20)
        ])
        guard case let .setLeaves(leaves, 0x20)? = opening.last else {
            Issue.record("no leaves for the moving door")
            return
        }
        #expect(leaves?.first?.columns.3 == SIMD4(0, 0, 50, 1))

        let rebuilt = CellSequenceDoor(
            reference: 0x20, rig: rig, pose: SkinnedPoseBuffer()
        )
        world.doors = [rebuilt]
        #expect(doors.sync().isEmpty)
        _ = doors.tick(deltaTime: 1)
        #expect(doors.openStateCode(of: 0x20) == 1, "a rebuilt door keeps its open phase")
        #expect(rebuilt.pose.bones.first?.translation == SIMD3(10, 0, 100))

        world.doors = []
        #expect(doors.sync() == [.setLeaves(nil, reference: 0x20)])
        #expect(doors.openStateCode(of: 0x20) == nil)
    }

    private static func loadDoor(
        _ world: FakeDoorWorld, openCycle: ControllerCycle = .clamp
    ) throws -> SequenceDoorCoordinator {
        let file = try NIFFile(data: SequenceDoorFixture.file(openCycle: openCycle))
        let rig = try #require(try SequenceDoorRig(file: file))
        world.doors = [
            CellSequenceDoor(reference: 0x20, rig: rig, pose: SkinnedPoseBuffer(), kind: .loadDoor),
            CellSequenceDoor(reference: 0x21, rig: rig, pose: SkinnedPoseBuffer())
        ]
        let doors = SequenceDoorCoordinator(world: world)
        _ = doors.sync()
        return doors
    }

    private static func isLoadDoorNews(_ command: SequenceDoorCommand) -> Bool {
        switch command {
        case .loadDoorOpened, .loadDoorLeft, .textKey: true
        case .setLeaves: false
        }
    }

    @Test func aUsedLoadDoorReportsTheEndOfOpenAndClosesAgain() throws {
        let world = FakeDoorWorld()
        let doors = try Self.loadDoor(world)
        #expect(!doors.swingOpen(0x21), "not a load door")
        #expect(!doors.swingOpen(0x22), "not resident")
        #expect(doors.swingOpen(0x20))
        #expect(doors.isLoadDoorMoving(0x20))
        #expect(doors.openStateCode(of: 0x20) == 2)
        #expect(!doors.tick(deltaTime: 0.5).contains(where: Self.isLoadDoorNews))
        #expect(doors.tick(deltaTime: 0.5).filter(Self.isLoadDoorNews)
            == [.loadDoorOpened(reference: 0x20)])
        #expect(doors.openStateCode(of: 0x20) == 4)
        #expect(!doors.tick(deltaTime: 0.5).contains(where: Self.isLoadDoorNews))
        #expect(doors.isLoadDoorMoving(0x20))
        _ = doors.tick(deltaTime: 0.5)
        #expect(!doors.isLoadDoorMoving(0x20))
        #expect(doors.openStateCode(of: 0x20) == 3)
    }

    /// A script opened it, or it was placed open: nothing fades when it closes.
    @Test func anOpenLoadDoorOnlyClosesAndPlaysItsOwnSounds() throws {
        let world = FakeDoorWorld()
        world.wantsOpen = true
        let doors = try Self.loadDoor(world)
        #expect(doors.openStateCode(of: 0x20) == 1)
        #expect(!doors.isLoadDoorMoving(0x20))
        world.wantsOpen = false
        #expect(doors.isLoadDoorMoving(0x20))
        #expect(!doors.isLoadDoorMoving(0x21), "not a load door")
        let commands = doors.tick(deltaTime: 0.5) + doors.tick(deltaTime: 0.5)
        #expect(!commands.contains(.loadDoorOpened(reference: 0x20)))
        #expect(doors.openStateCode(of: 0x20) == 3)
        #expect(!doors.isLoadDoorMoving(0x20))
    }

    @Test func aLoopingOpenSequenceNeverEnds() throws {
        let world = FakeDoorWorld()
        let doors = try Self.loadDoor(world, openCycle: .loop)
        #expect(doors.swingOpen(0x20))
        for _ in 0 ..< 10 {
            #expect(!doors.tick(deltaTime: 0.75).contains(where: Self.isLoadDoorNews))
        }
        #expect(doors.openStateCode(of: 0x20) == 2)
    }

    @Test func aLoadDoorThatLeavesWhileItOpensSaysSo() throws {
        let world = FakeDoorWorld()
        let doors = try Self.loadDoor(world)
        #expect(doors.swingOpen(0x20))
        world.doors = []
        #expect(doors.sync().filter(Self.isLoadDoorNews) == [.loadDoorLeft(reference: 0x20)])
        #expect(!doors.isLoadDoorMoving(0x20))
    }

    @Test func doorsThatHoldStillDoNotDelayTheFade() throws {
        let world = FakeDoorWorld()
        let doors = try Self.loadDoor(world)
        doors.isEnabled = false
        #expect(!doors.swingOpen(0x20))
    }

    /// A door flags the navmesh once it starts to open; a closed door and a door with no
    /// obstacle flag nothing.
    @Test func onlyADoorThatIsNotClosedIsAnObstacle() throws {
        let rig = try Self.rig()
        var door = CellSequenceDoor(reference: 0x20, rig: rig, pose: SkinnedPoseBuffer())
        let obstacle = NavigationDoorObstacle(
            door: FormID(0x20), bounds: ObjectBounds(minimum: .zero, maximum: SIMD3(1, 1, 1)),
            transform: matrix_identity_float4x4, isMinimalUse: false
        )
        door.obstacle = obstacle
        let plain = CellSequenceDoor(reference: 0x21, rig: rig, pose: SkinnedPoseBuffer())
        let world = FakeDoorWorld()
        world.doors = [door, plain]
        let doors = SequenceDoorCoordinator(world: world)
        _ = doors.sync()
        _ = doors.tick(deltaTime: 0)
        let open = {
            CellSequenceDoor.openObstacles(of: [door, plain]) { doors.openStateCode(of: $0) }
        }
        #expect(open().isEmpty)
        world.wantsOpen = true
        #expect(open() == [obstacle])
    }

    @Test func theLeafCollisionMovesAndTheFrameStays() {
        let placement = MatrixMath.placement(position: [1000, 0, 0], rotation: .zero, scale: 1)
        func box(at center: SIMD3<Float>) -> StaticCollisionShape {
            StaticCollisionShape.placed(
                reference: FormID(0x20),
                transform: placement * Self.moved(center),
                geometry: .box(halfExtents: [5, 5, 5])
            )[0]
        }
        let door = CellDoorCollision(
            reference: FormID(0x20), placement: placement,
            fixed: [box(at: [-50, 0, 0])], leaves: [[box(at: [10, 0, 0])]]
        )
        let everywhere = ModelBounds(
            min: SIMD3(repeating: -10000), max: SIMD3(repeating: 10000)
        )
        let raised = door.shapes(
            leafDeltas: [Self.moved([0, 0, 100])], overlapping: everywhere
        )
        #expect(raised.map(\.transform.columns.3) == [
            SIMD4(950, 0, 0, 1), SIMD4(1010, 0, 100, 1)
        ])
        let atRest = ModelBounds(min: [1000, -10, -10], max: [1020, 10, 10])
        #expect(door.shapes(leafDeltas: [Self.moved([0, 0, 100])], overlapping: atRest)
            .isEmpty)
        #expect(door.shapes(leafDeltas: nil, overlapping: atRest).count == 1)
    }

    /// The child attached while the bone stood at 100, so at 130 it has moved 30.
    @Test func anAttachedChildMovesByItsOwnMoveAndNotByTheBones() throws {
        let placement = MatrixMath.placement(position: [1000, 0, 0], rotation: .zero, scale: 1)
        func box(_ reference: UInt32) -> StaticCollisionShape {
            StaticCollisionShape.placed(
                reference: FormID(reference), transform: placement,
                geometry: .box(halfExtents: [5, 5, 5])
            )[0]
        }
        let file = try NIFFile(data: NIFFixture.file(
            blocks: [.init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(nameIndex: 0), children: []
            ))],
            strings: ["REF_ATTACH_NODE"]
        ))
        let object = try CellDoorCollision(
            reference: FormID(0x20), placement: placement, fixed: [], leaves: [[box(0x20)]],
            children: [(FormID(0x21), [box(0x21)])],
            movingParts: MovingPartRig(file: file, boneNames: ["REF_ATTACH_NODE"])
        )
        let deltas = object.leafDeltas(bones: [Self.moved([0, 0, 130])]) {
            $0 == 0x21 ? Self.moved([0, 0, 30]) : nil
        }
        let everywhere = ModelBounds(
            min: SIMD3(repeating: -10000), max: SIMD3(repeating: 10000)
        )
        let shapes = object.shapes(leafDeltas: deltas, overlapping: everywhere)
        #expect(shapes.map(\.transform.columns.3.z) == [130, 30])
        #expect(object.leafDeltas(bones: nil) { _ in nil } == nil)
    }

    @Test func aLeafObstacleMovesWithItsLeafAndAFrameObstacleStays() {
        let placement = MatrixMath.placement(position: [1000, 0, 0], rotation: .zero, scale: 1)
        let bounds = ModelBounds(min: [-5, -5, -5], max: [5, 5, 5])
        func piece(at center: SIMD3<Float>) -> NavigationObstaclePiece {
            NavigationObstaclePiece(
                reference: FormID(0x20), bounds: bounds, transform: placement * Self.moved(center)
            )
        }
        var door = CellDoorCollision(
            reference: FormID(0x20), placement: placement, fixed: [], leaves: [[]]
        )
        door.obstacles = [(piece(at: [-50, 0, 0]), nil), (piece(at: [10, 0, 0]), 0)]
        let raised = door.obstaclePieces(leafDeltas: [Self.moved([0, 0, 100])])
        #expect(raised.map(\.transform.columns.3) == [
            SIMD4(950, 0, 0, 1), SIMD4(1010, 0, 100, 1)
        ])
        #expect(door.obstaclePieces(leafDeltas: nil).map(\.transform.columns.3) == [
            SIMD4(950, 0, 0, 1), SIMD4(1010, 0, 0, 1)
        ])
    }
}
