// The moving parts a stuck arrow follows, and the ray that passes through bodies.
// Rules: docs/skyrim/combat/projectiles.md#pick-up-bounce-and-stick-in-the-game.

@testable import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyPhysics
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct CellStreamerMovingPartTests {
    private static let gate = FormID(0x20)
    private static let platform = FormID(0x21)

    private static func moved(_ offset: SIMD3<Float>) -> float4x4 {
        MatrixMath.placement(position: offset, rotation: .zero, scale: 1)
    }

    private static func box(_ reference: FormID, at center: SIMD3<Float>) -> StaticCollisionShape {
        StaticCollisionShape.placed(
            reference: reference, transform: moved(center),
            geometry: .box(halfExtents: [5, 5, 5])
        )[0]
    }

    /// A gate at x 100 with one leaf, and two walls behind each other at x 300 and 400.
    /// `platformAt` adds a platform that a script can move.
    private static func streamer(platformAt place: SIMD3<Float>? = nil) -> CellStreamer {
        let platforms: [StaticCollisionShape] = place.map { place in
            var shape = box(platform, at: place)
            shape.keyframed = KeyframedBody(
                placement: matrix_identity_float4x4, maximumLinearSpeed: 200,
                maximumAngularSpeed: 10
            )
            // An invisible wall does not stop sight.
            var glass = box(FormID(0x22), at: [215, 0, 0])
            glass.layer = 27
            return [glass, shape]
        } ?? []
        let runner = ManualCellBuildRunner()
        let streamer = CellStreamerFixture.makeStreamer(runner: runner, radius: 0)
        let cell = CellStreamerFixture.coordinate(0, 0)
        var scene = CellStreamerFixture.cellScene(
            location: .exterior(cell),
            staticCollision: CellStreamerFixture.collisionSet(shapes: [
                box(FormID(0x30), at: [300, 0, 0]), box(FormID(0x31), at: [400, 0, 0])
            ] + platforms)
        )
        scene.doorCollision = [CellDoorCollision(
            reference: gate, placement: moved([100, 0, 0]), fixed: [box(gate, at: [50, 0, 0])],
            leaves: [[box(gate, at: [110, 0, 0])]]
        )]
        streamer.update(cameraPosition: CellStreamerFixture.center)
        runner.complete(cell, with: .success(scene))
        streamer.update(cameraPosition: CellStreamerFixture.center)
        return streamer
    }

    @Test func aPartIsFoundWhereItsLeafIsNow() {
        let streamer = Self.streamer()
        let collision = streamer.collision
        #expect(collision.movingPart(of: Self.gate, near: [110, 0, 6]) == 0)
        #expect(collision.movingPart(of: Self.gate, near: [50, 0, 6]) == nil)
        #expect(collision.movingPart(of: FormID(0x99), near: .zero) == nil)
        streamer.sequenceDoorLeaves[Self.gate.rawValue] = [Self.moved([0, 0, 40])]
        #expect(collision.movingPose(of: Self.gate, part: 0)?.columns.3 == SIMD4(100, 0, 40, 1))
        #expect(collision.movingPose(of: Self.gate, part: nil) == nil)
        #expect(collision.movingPose(of: FormID(0x99), part: 0) == nil)
    }

    @Test func theTrapBodiesOfAnObjectFollowItsAnimation() throws {
        let streamer = Self.streamer()
        let cell = CellStreamerFixture.coordinate(0, 0)
        var scene = try #require(streamer.composition.cells[cell])
        var blade = Self.trapBody(Self.gate, index: 3, at: [100, 0, 0])
        blade.leaf = 0
        scene.trapBodies = [blade, Self.trapBody(Self.platform, index: 1, at: [0, 0, 0])]
        streamer.composition.setCell(scene, at: cell)
        let collision = streamer.collision
        #expect(collision.trapReferences == [Self.gate, Self.platform])
        #expect(collision.trapBodies(of: Self.gate)[3]?.centerOfMass == [100, 0, 0])
        streamer.sequenceDoorLeaves[Self.gate.rawValue] = [Self.moved([0, 0, 40])]
        let moved = try #require(collision.trapBodies(of: Self.gate)[3])
        #expect(moved.centerOfMass == [100, 0, 40])
        #expect(moved.shapes.first?.shape.bounds.min == SIMD3(95, -5, 35))
        collision.setScriptedMoves([Self.platform: ScriptedCollisionMove(
            pose: Self.moved([0, 9, 0]), velocity: .zero, angularVelocity: .zero
        )])
        #expect(collision.trapBodies(of: Self.platform)[1]?.centerOfMass == [0, 9, 0])
        #expect(collision.trapBodies(of: FormID(0x99)).isEmpty)
    }

    private static func trapBody(
        _ reference: FormID, index: Int, at place: SIMD3<Float>
    ) -> CellTrapBody {
        CellTrapBody(
            reference: reference, index: index, targetBlock: 0, placement: moved(place),
            rigidPlacement: moved(place),
            built: TrapBody(
                shapes: [TrapBodyShape(shape: box(reference, at: place), material: 0)],
                centerOfMass: place, motionNumber: 4
            )
        )
    }

    @Test func aCartIsOneMovingPart() {
        let streamer = Self.streamer()
        streamer.npcMovementState.vehiclePoses[FormID(0x40)] = Self.moved([7, 8, 9])
        let pose = streamer.collision.movingPose(of: FormID(0x40), part: nil)
        #expect(pose?.columns.3 == SIMD4(7, 8, 9, 1))
    }

    /// A simulated cart's collision is where its bodies are, and only there.
    @Test func aTowedCartCollidesWhereItsBodiesAre() throws {
        let streamer = Self.streamer()
        let cell = CellStreamerFixture.coordinate(0, 0)
        var scene = try #require(streamer.composition.cells[cell])
        scene.vehicleCollision = [CellVehicleCollision(
            reference: FormID(0x40), placement: Self.moved([500, 0, 0]),
            shapes: [Self.box(FormID(0x40), at: [500, 0, 0])]
        )]
        streamer.composition.setCell(scene, at: cell)
        let everywhere = ModelBounds(min: [-900, -900, -900], max: [900, 900, 900])
        let collision = streamer.collision
        streamer.actors.setVehicleShapes(
            [Self.box(FormID(0x40), at: [600, 0, 0])], for: FormID(0x40)
        )
        #expect(collision.vehicleCollisionCandidates(overlapping: everywhere)
            .map(\.bounds.min.x) == [595])
        #expect(collision.vehicleCollisionCandidates(
            overlapping: everywhere, excluding: [0x40]
        ).isEmpty)
        streamer.actors.setVehicleShapes([], for: FormID(0x40))
        #expect(collision.vehicleCollisionCandidates(overlapping: everywhere)
            .map(\.bounds.min.x) == [495])
    }

    @Test func aRayPassesTheReferencesItIgnores() throws {
        let streamer = Self.streamer()
        let ray = try #require(InteractionRay(
            origin: [200, 0, 0], direction: [1, 0, 0], maximumDistance: 1000
        ))
        let collision = streamer.collision
        #expect(collision.nearestHitPastBodies(ray: ray, ignoring: [])?.reference == FormID(0x30))
        #expect(
            collision.nearestHitPastBodies(ray: ray, ignoring: [FormID(0x30)])?.reference
                == FormID(0x31)
        )
    }

    /// Sight stops at the first wall that is still in its place, and at a moved platform where
    /// the script has brought it.
    @Test func sightFollowsAScriptedMove() throws {
        let streamer = Self.streamer(platformAt: [250, 0, 0])
        let ray = try #require(InteractionRay(
            origin: [200, 0, 0], direction: [1, 0, 0], maximumDistance: 1000
        ))
        let collision = streamer.collision
        #expect(collision.sightHit(ray: ray)?.reference == Self.platform)
        collision.setScriptedMoves([Self.platform: ScriptedCollisionMove(
            pose: Self.moved([0, 0, 500]), velocity: .zero, angularVelocity: .zero
        )])
        #expect(collision.sightHit(ray: ray)?.reference == FormID(0x30))
        collision.setScriptedMoves([Self.platform: ScriptedCollisionMove(
            pose: Self.moved([-30, 0, 0]), velocity: .zero, angularVelocity: .zero
        )])
        #expect(collision.sightHit(ray: ray)?.distance == 15)
    }
}
