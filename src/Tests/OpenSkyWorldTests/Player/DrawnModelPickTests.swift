// The use key's exact test on placed objects: a wall piece whose collision also fills its doorway
// (docs/skyrim/world/activation-pick.md#which-shape-the-exact-test-meets).

import Metal
import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRendering
import OpenSkyTagsTesting
import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

private typealias Fixture = CellStreamerFixture

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct DrawnModelPickTests {
    nonisolated private static let device = MTLCreateSystemDefaultDevice()
    private static let wall: UInt32 = 0x31
    private static let door: UInt32 = 0x32
    private static let doorway = Fixture.center + SIMD3<Float>(30, 0, 0)

    /// A 20 unit box of the wall, drawn at `offset` from the doorway.
    private static func drawnWall(at offset: SIMD3<Float>) throws -> DrawnReference {
        let device = try #require(Self.device)
        let model = Model(
            meshes: [DemoScene.boxMesh(halfWidth: 10, halfDepth: 10, height: 20)],
            materials: [Material.fallback], skippedShapeCount: 0
        )
        let texture = try #require(device.makeTexture(descriptor: MTLTextureDescriptor()))
        return try DrawnReference(
            model: RenderModel(device: device, model: model) { _, _ in texture },
            transform: MatrixMath.translation(doorway + offset - SIMD3(0, 0, 10))
        )
    }

    /// A streamer whose wall collision fills the doorway in front of the door.
    private static func streamer(
        wall drawn: [DrawnReference]?, isMeshTree: Bool = false, isInterior: Bool = false,
        wallLayer: UInt8 = 1
    ) -> CellStreamer {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.update(cameraPosition: Fixture.center)
        var hull = Fixture.collisionShape(reference: wall, position: doorway)
        hull.layer = wallLayer
        hull.isMeshTree = isMeshTree
        let behind = doorway + SIMD3(20, 0, 0)
        let use = Fixture.interaction(reference: door, position: behind, action: .open)
        var scene = Fixture.cellScene(
            location: .exterior(Fixture.coordinate(0, 0)),
            interactions: [use.reference: use],
            staticCollision: Fixture.collisionSet(shapes: [
                hull, Fixture.collisionShape(reference: door, position: behind)
            ])
        )
        scene.drawnReferences = drawn.map { [wall: $0] } ?? [:]
        runner.complete(Fixture.coordinate(0, 0), with: .success(scene))
        if isInterior {
            streamer.interiorScene = scene
        }
        return streamer
    }

    private static func target(of streamer: CellStreamer) -> FormID? {
        streamer.update(
            cameraPosition: Fixture.center,
            interactionRay: Fixture.interactionRay(from: Fixture.center, to: doorway)
        )
        return streamer.interactionTarget?.interaction.reference
    }

    @Test(.enabled(if: Self.device != nil), arguments: [false, true])
    func theRayPassesThroughADoorwayThatIsNotDrawn(isInterior: Bool) throws {
        let beside = try Self.drawnWall(at: SIMD3(0, 40, 0))
        let streamer = Self.streamer(wall: [beside], isInterior: isInterior)
        #expect(Self.target(of: streamer) == FormID(Self.door))
    }

    @Test(.enabled(if: Self.device != nil))
    func aDrawnWallHidesTheDoor() throws {
        let streamer = try Self.streamer(wall: [Self.drawnWall(at: .zero)])
        #expect(Self.target(of: streamer) == nil)
    }

    /// A moved reference is tested where it is drawn now.
    @Test(.enabled(if: Self.device != nil))
    func theDrawnModelFollowsItsMove() throws {
        let streamer = try Self.streamer(wall: [Self.drawnWall(at: SIMD3(0, 40, 0))])
        streamer.drawnMove = {
            $0 == FormID(Self.wall) ? MatrixMath.translation(SIMD3(0, -40, 0)) : nil
        }
        #expect(Self.target(of: streamer) == nil)
    }

    /// The collision of a mesh tree, and of a reference without a known model, counts as it is.
    /// An object that draws nothing blocks nothing.
    @Test func theCollisionBlocksOnlyWhereItIsTested() {
        #expect(Self.target(of: Self.streamer(wall: [], isMeshTree: true)) == nil)
        #expect(Self.target(of: Self.streamer(wall: nil)) == nil)
        #expect(Self.target(of: Self.streamer(wall: [])) == FormID(Self.door))
    }

    /// A wall on a layer the pick does not meet hides nothing, also without a known model.
    @Test(arguments: [(UInt8(27), true), (12, true), (15, false), (1, false)])
    func aLayerThePickDoesNotMeetHidesNothing(layer: UInt8, isDoorFound: Bool) {
        let streamer = Self.streamer(wall: nil, wallLayer: layer)
        #expect((Self.target(of: streamer) == FormID(Self.door)) == isDoorFound)
    }

    /// A clickable box beside the line, which only the fuzzy test meets.
    @Test(arguments: [false, true])
    func aClickableBoxIsPickedBesideTheLine(isInterior: Bool) {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.update(cameraPosition: Fixture.center)
        let place = Self.doorway + SIMD3(0, 5, 0)
        let shelf = Fixture.interaction(reference: 0x40, position: place, action: .activate)
        var box = Fixture.collisionShape(reference: 0x40, position: place)
        box.layer = 15
        var scene = Fixture.cellScene(
            location: .exterior(Fixture.coordinate(0, 0)),
            interactions: [shelf.reference: shelf]
        )
        scene.pickVolumes = Fixture.collisionSet(shapes: [box])
        scene.drawnReferences = [0x40: []]
        runner.complete(Fixture.coordinate(0, 0), with: .success(scene))
        if isInterior {
            streamer.interiorScene = scene
        }
        #expect(Self.target(of: streamer) == FormID(0x40))
        #expect(streamer.collision.collisionCandidates(overlapping: box.bounds).isEmpty)
    }

    /// A box around the camera does not block the sight of the fuzzy test, which finds the door
    /// beside the line.
    @Test func aBoxAroundTheCameraHidesNothing() {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.update(cameraPosition: Fixture.center)
        let place = Self.doorway + SIMD3(0, 5, 0)
        let use = Fixture.interaction(reference: Self.door, position: place, action: .open)
        let extent = SIMD3<Float>(repeating: 12)
        var around = StaticCollisionShape(
            reference: FormID(Self.wall), transform: MatrixMath.translation(Fixture.center),
            geometry: .box(halfExtents: extent),
            bounds: ModelBounds(min: Fixture.center - extent, max: Fixture.center + extent)
        )
        around.layer = 1
        runner.complete(Fixture.coordinate(0, 0), with: .success(Fixture.cellScene(
            location: .exterior(Fixture.coordinate(0, 0)),
            interactions: [use.reference: use],
            staticCollision: Fixture.collisionSet(shapes: [
                around, Fixture.collisionShape(reference: Self.door, position: place)
            ])
        )))
        #expect(Self.target(of: streamer) == FormID(Self.door))
    }
}
