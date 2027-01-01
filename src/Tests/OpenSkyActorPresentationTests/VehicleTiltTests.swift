// Riders and passengers keep their own level tilt: an NPC rider takes only its horse's
// heading, and a passenger that leaves a tilted cart stands upright. See
// docs/skyrim/actors/actor-tilt.md#riders-and-passengers.

@testable import OpenSkyActorPresentation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyWorldState
import simd
import Testing

struct VehicleTiltTests {
    private static let horse = ReferenceKey.plugin(name: "test.esm", objectID: 1)
    private static let cart = ReferenceKey.plugin(name: "test.esm", objectID: 2)
    private static let soldier = ReferenceKey.plugin(name: "test.esm", objectID: 3)

    /// A horse facing east with its nose 17 degrees up, as on a slope.
    private static let pitchedHorse = ReferenceTransformOverride(
        position: [100, 0, 0], rotation: [-0.3, 0, .pi / 2]
    )

    @Test func anNPCRiderTakesOnlyItsHorsesHeading() throws {
        var core = VehicleCore()
        core.seat(Self.soldier, on: Self.horse, bone: "SaddleBone")
        let poses = core.advance(
            base: { _ in Self.pitchedHorse }, bone: { _, _ in MatrixMath.translation([0, 0, 100]) }
        )
        let rider = try #require(poses[Self.soldier])
        #expect(abs(rider.rotation.x) < 1e-5)
        #expect(abs(rider.rotation.y) < 1e-5)
        #expect(abs(rider.rotation.z - .pi / 2) < 1e-4)
    }

    @Test func thePlayerRidesWithItsMountsTilt() throws {
        var core = VehicleCore()
        core.seat(.player, on: Self.horse, bone: "SaddleBone")
        let poses = core.advance(
            base: { _ in Self.pitchedHorse }, bone: { _, _ in MatrixMath.translation([0, 0, 100]) }
        )
        let rider = try #require(poses[.player])
        #expect(abs(rider.rotation.x - -0.3) < 1e-4)
        #expect(abs(rider.rotation.y) < 1e-4)
        #expect(abs(rider.rotation.z - .pi / 2) < 1e-4)
    }

    /// A dragon's saddle hangs from a neck bone, so it turns more than the dragon does.
    @Test func thePlayerTurnsWithTheSaddleAndAnNPCDoesNot() throws {
        var core = VehicleCore()
        core.seat(.player, on: Self.horse, bone: "SaddleBone")
        core.seat(Self.soldier, on: Self.horse, bone: "SaddleBone")
        let level = ReferenceTransformOverride(position: [100, 0, 0])
        let saddle = MatrixMath.actorPlacement(
            position: [0, 0, 100], rotation: [-0.5, 0, 0.2], scale: 1
        )
        let poses = core.advance(base: { _ in level }, bone: { _, _ in saddle })
        let player = try #require(poses[.player])
        #expect(simd_distance(player.rotation, [-0.5, 0, 0.2]) < 1e-4)
        #expect(simd_distance(player.position, [100, 0, 100]) < 1e-3)
        let soldier = try #require(poses[Self.soldier])
        #expect(simd_length(soldier.rotation) < 1e-4)
    }

    @Test func aRiderAndItsHorseAreActorsAndTheCartIsNot() {
        var core = VehicleCore()
        core.board(Self.soldier, on: Self.cart)
        core.seat(.player, on: Self.horse, bone: "SaddleBone")
        #expect(core.isActor(Self.soldier))
        #expect(core.isActor(.player))
        #expect(core.isActor(Self.horse))
        #expect(!core.isActor(Self.cart))
    }

    /// A seated passenger has the cart's pitch and roll; once it gets off it has none.
    @Test func aPassengerLeavingATiltedCartStandsUpright() {
        let seat = ReferenceTransformOverride(position: [0, 0, 50], rotation: [0.2, -0.1, 1])
        let body = VehicleRiderBody(position: [40, 0, 0], forward: nil)
        let standing = VehicleCore.standingPose(seat: seat, body: body, ground: { _ in 0 })
        #expect(standing.rotation == SIMD3(0, 0, 1))
        #expect(VehicleCore.upright(seat).rotation == SIMD3(0, 0, 1))
    }
}
