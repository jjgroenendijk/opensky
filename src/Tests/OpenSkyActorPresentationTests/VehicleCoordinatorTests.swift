// The vehicle shell returns the poses it solved as commands: a rider placed on its
// carrier each frame, a rest pose when it leaves, and one clear after the last link.
// Each way a link ends has a test: `SetVehicle(None)`, `SetVehicle(self)`, `ExitCartEnd`,
// and a horse rider's package ending.

@testable import OpenSkyActorPresentation
@testable import OpenSkyFormatsESM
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

    func vehicleBone(of _: ReferenceKey, named _: String) -> SIMD3<Float>? {
        nil
    }

    func vehicleBoneForward(of _: ReferenceKey, named _: String) -> SIMD3<Float>? {
        nil
    }

    var floor: Float?

    func vehicleGround(at _: SIMD3<Float>, excluding _: Set<ReferenceKey>) -> Float? {
        floor
    }

    func vehicleWheels(of _: ReferenceKey) -> [SIMD2<Float>]? {
        nil
    }

    func vehicleWheelBumps(of _: ReferenceKey) -> [VehicleWheelBump] {
        []
    }

    var travel: VehicleRiderTravel?

    func vehicleRiderTravel(of _: ReferenceKey) -> VehicleRiderTravel? {
        travel
    }
}

@MainActor
struct VehicleCoordinatorTests {
    private let cart = ReferenceKey.plugin(name: "test.esp", objectID: 0x20)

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

    /// Between the exit events nothing holds the passenger to the ground; once the exit
    /// ends, it drops onto the floor below the cart bed (docs/skyrim/world/vehicles.md).
    @Test func theExitHasNoGroundTestAndEndsOnTheFloor() throws {
        let world = FakeVehicleWorld()
        world.poses[cart] = ReferenceTransformOverride(position: SIMD3(0, 0, 40))
        world.floor = 0
        let vehicles = VehicleCoordinator(world: world)
        #expect(vehicles.setVehicle(rider, vehicle: cart).isEmpty)
        _ = vehicles.advance()
        #expect(vehicles.animationEvent("ExitCartBegin", from: rider).isEmpty)
        world.travel = VehicleRiderTravel(offset: SIMD3(0, -300, -2), yaw: 0)
        _ = vehicles.advance()
        let pose = try #require(vehicles.lastPoses[rider])
        #expect(simd_distance(pose.position, SIMD3(0, -300, 38)) < 0.01)
        let landed = ReferenceTransformOverride(
            position: SIMD3(0, -300, 0), rotation: pose.rotation, scale: pose.scale
        )
        #expect(vehicles.animationEvent("ExitCartEnd", from: rider) == [.followerRests(
            rider,
            at: landed
        )])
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
