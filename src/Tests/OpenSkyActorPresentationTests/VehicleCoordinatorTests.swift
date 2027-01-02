// The vehicle shell returns the poses it solved as commands: a rider placed on its
// carrier each frame, a rest pose when it leaves, and one clear after the last link.
// Each way a link ends has a test: `SetVehicle(None)`, `SetVehicle(self)`, `ExitCartEnd`,
// and a horse rider's package ending.

@testable import OpenSkyActorPresentation
import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
private final class FakeVehicleWorld: VehicleWorld {
    var poses: [ReferenceKey: ReferenceTransformOverride] = [:]

    func vehiclePose(of key: ReferenceKey) -> ReferenceTransformOverride? {
        poses[key]
    }

    var formIDs: [ReferenceKey: UInt32] = [:]

    func vehicleFormID(of key: ReferenceKey) -> UInt32? {
        formIDs[key]
    }

    var bones: [String: SIMD3<Float>] = [:]

    func vehicleBone(of _: ReferenceKey, named bone: String) -> float4x4? {
        bones[bone].map(CartRigFixture.horseBone)
    }

    func vehicleBoneForward(of _: ReferenceKey, named _: String) -> SIMD3<Float>? {
        nil
    }

    var floor: Float?

    func vehicleGround(at _: SIMD3<Float>, excluding _: Set<ReferenceKey>) -> Float? {
        floor
    }

    var rig: CartRigDefinition?

    func cartRig(of _: ReferenceKey) -> CartRigDefinition? {
        rig
    }

    func cartStepWorld(excluding _: Set<ReferenceKey>) -> DynamicStepWorld {
        DynamicStepWorld(staticCandidates: DynamicBodyScene.query([DynamicBodyScene.floor()]))
    }

    var clipPlace: float4x4?

    func vehicleClipPlace(of _: ReferenceKey, on _: ReferenceKey) -> float4x4? {
        clipPlace
    }

    var travel: VehicleRiderTravel?

    func vehicleRiderTravel(of _: ReferenceKey) -> VehicleRiderTravel? {
        travel
    }
}

@MainActor
struct VehicleCoordinatorTests {
    private let cart = ReferenceKey.plugin(name: "test.esp", objectID: 0x20)

    @Test func aLoadedSaveNamesThePlayersLastMount() {
        let vehicles = VehicleCoordinator(world: FakeVehicleWorld())
        vehicles.resumeLastMount(cart)
        #expect(vehicles.playersLastMount == cart)
        vehicles.resumeLastMount(nil)
        #expect(vehicles.playersLastMount == nil)
    }

    @Test func aBoardedPlayerIsPlacedOnTheCarrier() throws {
        let world = FakeVehicleWorld()
        world.poses[cart] = ReferenceTransformOverride(position: SIMD3(10, 0, 0))
        let vehicles = VehicleCoordinator(world: world)
        #expect(vehicles.board(.player, on: cart))

        let commands = vehicles.advance()

        let seat = try #require(vehicles.lastPoses[.player])
        #expect(seat.position == SIMD3(10, 0, 0))
        #expect(commands == [
            .placePlayer(seat),
            .publishVehiclePoses([:]),
            .publishCarriedPoses([:]),
            .publishLinks([.player: []])
        ])
    }

    /// A towed cart stands still until its model has loaded, then its bodies move with the horse.
    @Test func aTowedCartMovesOnceItsModelHasLoaded() throws {
        let world = FakeVehicleWorld()
        let horse = ReferenceKey.plugin(name: "test.esp", objectID: 0x21)
        world.formIDs[cart] = 0x20
        world.poses = [
            cart: ReferenceTransformOverride(position: .zero),
            horse: ReferenceTransformOverride(position: SIMD3(-30, 300, 0))
        ]
        world.bones = ["HorseSpine2": SIMD3(0, 10, 110)]
        let vehicles = VehicleCoordinator(world: world)
        let hitched = ReferenceTransformOverride(position: SIMD3(0, 200, 0))
        #expect(vehicles.tow(cart, by: horse) == [.carrierHitched(horse, at: hitched)])

        world.poses[horse] = ReferenceTransformOverride(position: SIMD3(0, 230, 0))
        _ = vehicles.advance(dt: 1.0 / 60)
        #expect(vehicles.lastPoses[cart]?.position == .zero)
        #expect(vehicles.cartShapes(of: cart).isEmpty)

        world.rig = CartRigFixture.definition()
        var commands: [VehicleCommand] = []
        for _ in 0 ..< 120 {
            commands = vehicles.advance(dt: 1.0 / 60)
        }
        #expect(try #require(vehicles.lastPoses[cart]).position.y > 15)
        #expect(vehicles.cartShapes(of: cart).count == 6)
        #expect(commands.contains { command in
            guard case let .movePartsOfCart(key, moves) = command else { return false }
            return key == cart && moves.count == 5
        })

        #expect(!commands.contains(.hangHarness(horse, bones: [:])), "this cart has no shafts")

        _ = vehicles.detach(cart)
        #expect(vehicles.cartShapes(of: cart).isEmpty)
    }

    /// A passenger `SetVehicle` seats draws at scale 1, so the renderer is told which.
    @Test func aBoardedPassengerIsPublishedUnscaled() {
        let world = FakeVehicleWorld()
        let passenger = ReferenceKey.plugin(name: "test.esp", objectID: 0x30)
        world.poses[cart] = ReferenceTransformOverride(position: SIMD3(10, 0, 0))
        world.formIDs[passenger] = 0x30
        let vehicles = VehicleCoordinator(world: world)
        vehicles.board(passenger, on: cart)

        let commands = vehicles.advance()

        #expect(commands.contains(.publishVehiclePoses(
            [
                0x30: VehicleCore
                    .matrix(world.poses[cart] ?? ReferenceTransformOverride(position: .zero))
            ],
            unscaled: [0x30]
        )))
    }

    /// A rider on a horse that faces east. The clip ends with the body 112 units to the left
    /// of the horse and 4 ahead.
    @Test func aRiderGetsOffWhereItsBodyIsAndFalls() throws {
        let world = FakeVehicleWorld()
        world.poses[cart] = ReferenceTransformOverride(
            position: SIMD3(10, 0, 50), rotation: SIMD3(0, 0, .pi / 2)
        )
        world.bones = ["SaddleBone": SIMD3(0, 0, 130)]
        let vehicles = VehicleCoordinator(world: world)
        #expect(vehicles.getOff(rider).isEmpty, "it rides nothing")
        #expect(vehicles.seat(rider, on: cart, bone: "SaddleBone"))
        _ = vehicles.advance()
        #expect(vehicles.lastPoses[rider]?.position.z == 180)

        vehicles.followClip(rider, on: cart)
        _ = vehicles.advance()
        #expect(vehicles.lastPoses[rider]?.position.z == 180, "it waits in the saddle")
        #expect(vehicles.core.mounts == [rider: cart], "it still rides during the clip")

        world.clipPlace = MatrixMath.translation(SIMD3(-60, 4, 60))
        _ = vehicles.advance()
        // The clip runs from where the horse stood at its start, wherever the horse goes.
        world.poses[cart] = ReferenceTransformOverride(position: SIMD3(500, 0, 50))
        world.clipPlace = MatrixMath.translation(SIMD3(-112, 3, 0))
        _ = vehicles.advance()
        let end = try #require(vehicles.lastPoses[rider])
        #expect(simd_distance(end.position, SIMD3(13, 112, 50)) < 0.01)
        world.clipPlace = nil
        _ = vehicles.advance()
        #expect(vehicles.lastPoses[rider] == end)

        world.bones[VehicleCore.bodyBone] = SIMD3(0, 1, 64)
        let commands = vehicles.getOff(rider)
        guard case let .followerRests(follower, pose)? = commands.first else {
            Issue.record("the rider rests nowhere")
            return
        }
        #expect(follower == rider)
        #expect(simd_distance(pose.position, SIMD3(14, 112, 50)) < 0.01)
        #expect(abs(pose.rotation.z - .pi / 2) < 0.001)
        #expect(vehicles.core.links.isEmpty)
        #expect(vehicles.advance().contains(.followerFalls(rider)))
    }

    /// Off at once, the body is still over the saddle. Ground above the rider holds it up.
    @Test func aRiderOffAtOnceStandsAtTheSaddle() {
        let world = FakeVehicleWorld()
        world.poses[cart] = ReferenceTransformOverride(position: SIMD3(10, 0, 50))
        world.bones = ["SaddleBone": SIMD3(0, 0, 130)]
        let vehicles = VehicleCoordinator(world: world)
        vehicles.seat(rider, on: cart, bone: "SaddleBone")
        _ = vehicles.advance()
        world.floor = 200
        #expect(vehicles.getOff(rider) == [
            .followerRests(rider, at: ReferenceTransformOverride(position: SIMD3(10, 0, 200)))
        ])
    }

    @Test func leavingRestsTheRiderAndTheNextFrameClearsOnce() throws {
        let world = FakeVehicleWorld()
        world.poses[cart] = ReferenceTransformOverride(position: SIMD3(10, 0, 0))
        let vehicles = VehicleCoordinator(world: world)
        vehicles.board(.player, on: cart)
        _ = vehicles.advance()
        let seat = try #require(vehicles.lastPoses[.player])

        #expect(vehicles.detach(.player) == [.followerRests(.player, at: seat)])
        #expect(vehicles.detach(.player).isEmpty)
        #expect(vehicles.advance() == [
            .publishVehiclePoses([:]), .publishCarriedPoses([:]), .publishLinks([:])
        ])
        #expect(vehicles.advance().isEmpty)
    }

    private let rider = ReferenceKey.plugin(name: "test.esp", objectID: 0x21)

    /// A rider seated on the cart, with the pose it had in its last frame there.
    private func seatedRider() throws -> (VehicleCoordinator, ReferenceTransformOverride) {
        let world = FakeVehicleWorld()
        world.poses[cart] = ReferenceTransformOverride(position: SIMD3(10, 0, 0))
        let vehicles = VehicleCoordinator(world: world)
        #expect(vehicles.setVehicle(rider, vehicle: cart).isEmpty)
        _ = vehicles.advance()
        return try (vehicles, #require(vehicles.lastPoses[rider]))
    }

    /// A reset ends every link without resting anyone, and the next frame clears once.
    @Test func aResetEndsEveryLinkWithoutARest() {
        let world = FakeVehicleWorld()
        world.poses[cart] = ReferenceTransformOverride(position: SIMD3(10, 0, 0))
        let vehicles = VehicleCoordinator(world: world)
        vehicles.board(.player, on: cart)
        _ = vehicles.advance()

        vehicles.reset()

        #expect(vehicles.core.links.isEmpty)
        #expect(vehicles.lastPoses.isEmpty)
        #expect(vehicles.advance() == [
            .publishVehiclePoses([:]), .publishCarriedPoses([:]), .publishLinks([:])
        ])
        #expect(vehicles.advance().isEmpty)
    }

    @Test func setVehicleNoneTakesTheRiderOff() throws {
        let (vehicles, seat) = try seatedRider()
        #expect(vehicles.setVehicle(rider, vehicle: nil) == [.followerRests(rider, at: seat)])
        #expect(vehicles.core.links[rider] == nil)
    }

    @Test func setVehicleOnItselfTakesTheRiderOff() throws {
        let (vehicles, seat) = try seatedRider()
        #expect(vehicles.setVehicle(rider, vehicle: rider) == [.followerRests(rider, at: seat)])
        #expect(vehicles.core.links[rider] == nil)
    }

    @Test func theCartExitEndTakesTheRiderOff() throws {
        let (vehicles, seat) = try seatedRider()
        #expect(vehicles.animationEvent("ExitCartBegin", from: rider).isEmpty)
        #expect(vehicles.core.links[rider]?.carrier == cart)
        #expect(vehicles.animationEvent("exitcartend", from: rider) == [.followerRests(
            rider,
            at: seat
        )])
        #expect(vehicles.core.links[rider] == nil)
    }

    /// After `ExitCartBegin` the exit clip's travel carries the passenger off backwards from
    /// its seat, turned by the clip's yaw, and it rests where the travel ended.
    @Test func theExitTravelCarriesThePassengerOff() throws {
        let world = FakeVehicleWorld()
        world.poses[cart] = ReferenceTransformOverride(position: SIMD3(10, 0, 0))
        let vehicles = VehicleCoordinator(world: world)
        #expect(vehicles.setVehicle(rider, vehicle: cart).isEmpty)
        _ = vehicles.advance()
        #expect(vehicles.animationEvent("ExitCartBegin", from: rider).isEmpty)
        world.travel = VehicleRiderTravel(offset: SIMD3(0, -300, 0), yaw: .pi)
        _ = vehicles.advance()
        let pose = try #require(vehicles.lastPoses[rider])
        #expect(simd_distance(pose.position, SIMD3(10, -300, 0)) < 0.01)
        #expect(abs(pose.rotation.z + .pi) < 0.0001)
        world.poses[cart] = ReferenceTransformOverride(position: SIMD3(500, 0, 0))
        _ = vehicles.advance()
        let held = try #require(vehicles.lastPoses[rider])
        #expect(simd_distance(held.position, SIMD3(10, -300, 0)) < 0.01)
        #expect(vehicles.animationEvent("ExitCartEnd", from: rider) == [.followerRests(
            rider,
            at: held
        )])
    }

    /// Neither exit event places the passenger: it falls from where its clip left it, on the
    /// frame after (docs/skyrim/world/vehicles.md).
    @Test(arguments: [true, false])
    func thePassengerFallsOnTheFrameAfterItsExit(anotherRiderStays: Bool) throws {
        let world = FakeVehicleWorld()
        world.poses[cart] = ReferenceTransformOverride(position: SIMD3(0, 0, 40))
        world.floor = 0
        let vehicles = VehicleCoordinator(world: world)
        #expect(vehicles.setVehicle(rider, vehicle: cart).isEmpty)
        if anotherRiderStays {
            vehicles.board(.player, on: cart)
        }
        _ = vehicles.advance()
        #expect(vehicles.animationEvent("ExitCartBegin", from: rider).isEmpty)
        world.travel = VehicleRiderTravel(offset: SIMD3(0, -300, -2), yaw: 0)
        _ = vehicles.advance()
        let pose = try #require(vehicles.lastPoses[rider])
        #expect(simd_distance(pose.position, SIMD3(0, -300, 38)) < 0.01)
        #expect(vehicles.animationEvent("ExitCartEnd", from: rider)
            == [.followerRests(rider, at: pose)])
        #expect(vehicles.advance().last == .followerFalls(rider))
        #expect(!vehicles.advance().contains(.followerFalls(rider)))
    }

    /// The seated yaw offset ends with the exit, so the view faces the way the clip turned
    /// the body. `SetVehicle(None)` has no exit clip and turns nothing.
    @Test func theExitTurnsThePlayersViewWithItsBody() throws {
        let world = FakeVehicleWorld()
        world.poses[cart] = ReferenceTransformOverride(position: .zero)
        let vehicles = VehicleCoordinator(world: world)
        vehicles.board(.player, on: cart)
        _ = vehicles.advance()
        _ = vehicles.animationEvent("ExitCartBegin", from: .player)
        world.travel = VehicleRiderTravel(offset: SIMD3(0, -300, -2), yaw: 3)
        _ = vehicles.advance()
        let pose = try #require(vehicles.lastPoses[.player])
        #expect(vehicles.animationEvent("ExitCartEnd", from: .player)
            == [.followerRests(.player, at: pose), .turnPlayerView(heading: -3)])
        #expect(!vehicles.advance().contains(.followerFalls(.player)))
    }

    @Test func theCartExitEndOfAnActorOnNoVehicleDoesNothing() {
        let vehicles = VehicleCoordinator(world: FakeVehicleWorld())
        #expect(vehicles.animationEvent("ExitCartEnd", from: rider).isEmpty)
    }

    /// The AI drops a horse rider when its package ends, through `detach`.
    @Test func aPackageEndTakesTheHorseRiderOff() throws {
        let world = FakeVehicleWorld()
        world.poses[cart] = ReferenceTransformOverride(position: SIMD3(0, 5, 0))
        let vehicles = VehicleCoordinator(world: world)
        #expect(vehicles.seat(rider, on: cart, bone: "SaddleBone"))
        _ = vehicles.advance()
        let saddle = try #require(vehicles.lastPoses[rider])
        #expect(vehicles.detach(rider) == [.followerRests(rider, at: saddle)])
        #expect(vehicles.core.mounts.isEmpty)
    }
}
