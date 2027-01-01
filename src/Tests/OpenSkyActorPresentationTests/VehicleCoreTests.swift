// The vehicle rules: a follower keeps its offset to the carrier, a towed cart
// trails its horse, chains compose, and a link that would make a loop is refused.

@testable import OpenSkyActorPresentation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyWorldState
import simd
import Testing

struct VehicleCoreTests {
    private static let horse = ReferenceKey.plugin(name: "test.esm", objectID: 1)
    private static let cart = ReferenceKey.plugin(name: "test.esm", objectID: 2)

    private static func near(_ lhs: SIMD3<Float>, _ rhs: SIMD3<Float>) -> Bool {
        simd_length(lhs - rhs) < 0.01
    }

    @Test func aFollowerKeepsItsOffsetWhenTheCarrierMoves() throws {
        var core = VehicleCore()
        core.attach(
            Self.cart, to: Self.horse,
            followerPose: ReferenceTransformOverride(position: [0, -200, 0]),
            carrierPose: ReferenceTransformOverride(position: .zero)
        )
        let poses = core.advance(base: { _ in ReferenceTransformOverride(position: [100, 50, 10]) })
        let cart = try #require(poses[Self.cart])
        #expect(Self.near(cart.position, [100, -150, 10]))
    }

    @Test func aFollowerTurnsWithTheCarrier() throws {
        var core = VehicleCore()
        core.attach(
            Self.cart, to: Self.horse,
            followerPose: ReferenceTransformOverride(position: [0, -200, 0]),
            carrierPose: ReferenceTransformOverride(position: .zero)
        )
        let turned = ReferenceTransformOverride(position: .zero, rotation: [0, 0, .pi / 2])
        let poses = core.advance(base: { _ in turned })
        let cart = try #require(poses[Self.cart])
        #expect(Self.near(cart.position, [200, 0, 0]) || Self.near(cart.position, [-200, 0, 0]))
        #expect(abs(abs(cart.rotation.z) - .pi / 2) < 0.01)
    }

    /// Only the `SetVehicle` link counts as the player's vehicle link; a saddle does not.
    @Test func onlyBoardingMakesAVehicleLink() {
        var core = VehicleCore()
        core.board(.player, on: Self.cart)
        #expect(core.boardedRiders == [.player])
        core.detach(.player)
        #expect(core.boardedRiders.isEmpty)
        core.board(.player, on: Self.cart)
        core.attach(
            .player, to: Self.horse,
            followerPose: ReferenceTransformOverride(position: .zero),
            carrierPose: ReferenceTransformOverride(position: .zero)
        )
        #expect(core.boardedRiders.isEmpty)
    }

    @Test func aRiderOnACartFollowsTheHorse() throws {
        var core = VehicleCore()
        let origin = ReferenceTransformOverride(position: .zero)
        core.attach(Self.cart, to: Self.horse, followerPose: origin, carrierPose: origin)
        core.attach(
            .player, to: Self.cart,
            followerPose: ReferenceTransformOverride(position: [0, 0, 50]), carrierPose: origin
        )
        let moved = ReferenceTransformOverride(position: [10, 0, 0])
        let poses = core.advance(base: { $0 == Self.horse ? moved : nil })
        let rider = try #require(poses[.player])
        #expect(Self.near(rider.position, [10, 0, 50]))
    }

    @Test func aLoopIsRefused() {
        var core = VehicleCore()
        let origin = ReferenceTransformOverride(position: .zero)
        let attached = core.attach(
            Self.cart,
            to: Self.horse,
            followerPose: origin,
            carrierPose: origin
        )
        let looped = core.attach(
            Self.horse,
            to: Self.cart,
            followerPose: origin,
            carrierPose: origin
        )
        let toItself = core.attach(
            Self.cart,
            to: Self.cart,
            followerPose: origin,
            carrierPose: origin
        )
        #expect(attached)
        #expect(!looped)
        #expect(!toItself)
        core.detach(Self.cart)
        #expect(core.links.isEmpty)
    }

    @Test func aRiderBoardsOnTheVehicleRoot() throws {
        var core = VehicleCore()
        core.board(.player, on: Self.cart)
        let poses = core.advance(base: { _ in ReferenceTransformOverride(position: [100, 50, 10]) })
        #expect(try Self.near(#require(poses[.player]).position, [100, 50, 10]))
    }

    @Test func aRiderSitsOnTheLiveSaddleBone() throws {
        var core = VehicleCore()
        core.seat(.player, on: Self.horse, bone: "SaddleBone")
        var saddle = SIMD3<Float>(0, 10, 120)
        let horse = ReferenceTransformOverride(position: [100, 0, 0])
        var poses = core.advance(
            base: { _ in horse }, bone: { _, _ in MatrixMath.translation(saddle) }
        )
        #expect(try Self.near(#require(poses[.player]).position, [100, 10, 120]))
        saddle.z = 125
        poses = core.advance(
            base: { _ in horse }, bone: { _, _ in MatrixMath.translation(saddle) }
        )
        #expect(try Self.near(#require(poses[.player]).position, [100, 10, 125]))
    }

    @Test func onlyASaddleSeatIsAMount() {
        var core = VehicleCore()
        core.seat(.player, on: Self.horse, bone: "SaddleBone")
        let passenger = ReferenceKey.plugin(name: "test.esm", objectID: 3)
        core.board(passenger, on: Self.cart)
        #expect(core.mounts == [.player: Self.horse])
    }

    /// `SetVehicle` sets a rider's root scale to 1; the player keeps its own.
    @Test func aBoardedRiderDrawsUnscaledUntilItGetsOff() {
        var core = VehicleCore()
        let passenger = ReferenceKey.plugin(name: "test.esm", objectID: 3)
        core.board(passenger, on: Self.cart)
        core.board(.player, on: Self.cart)
        core.seat(
            ReferenceKey.plugin(name: "test.esm", objectID: 4),
            on: Self.horse,
            bone: "SaddleBone"
        )
        #expect(core.unscaledRiders == [passenger])

        core.detach(passenger)
        #expect(core.unscaledRiders.isEmpty)
    }

    /// A cart 200 units behind its horse, on flat ground at height 0.
    private static func towedCart() -> VehicleCore {
        var core = VehicleCore()
        core.tow(
            Self.cart, by: Self.horse,
            followerPose: ReferenceTransformOverride(position: [0, -200, 0]),
            carrierPose: ReferenceTransformOverride(position: .zero),
            ground: { _ in 0 }
        )
        return core
    }

    @Test func aTowedCartTrailsItsHorseAtTheSameDistance() throws {
        var core = Self.towedCart()
        let ahead = ReferenceTransformOverride(position: [0, 100, 0])
        let poses = core.advance(base: { _ in ahead }, ground: { _ in 0 })
        #expect(try Self.near(#require(poses[Self.cart]).position, [0, -100, 0]))
    }

    @Test func aTowedCartDoesNotSwingWhenTheHorseTurnsInPlace() throws {
        var core = Self.towedCart()
        let turned = ReferenceTransformOverride(position: .zero, rotation: [0, 0, .pi / 4])
        let poses = core.advance(base: { _ in turned }, ground: { _ in 0 })
        #expect(try Self.near(#require(poses[Self.cart]).position, [0, -200, 0]))
    }

    @Test func aTowedCartTurnsToFaceItsHorse() throws {
        var core = Self.towedCart()
        let side = ReferenceTransformOverride(position: [200, -200, 0])
        let cart = try #require(
            core.advance(base: { _ in side }, ground: { _ in 0 })[Self.cart]
        )
        #expect(Self.near(cart.position, [0, -200, 0]))
        // Clockwise yaw: a quarter turn faces +X.
        #expect(abs(cart.rotation.z - .pi / 2) < 0.01)
    }

    @Test func aCartPlacedOffItsHorsesLineTurnsToFaceIt() throws {
        var core = VehicleCore()
        core.tow(
            Self.cart, by: Self.horse,
            followerPose: ReferenceTransformOverride(position: [0, -200, 0]),
            carrierPose: ReferenceTransformOverride(position: [-36, 0, 0]),
            ground: { _ in 0 }
        )
        let ahead = ReferenceTransformOverride(position: [0, 100, 0])
        let cart = try #require(core.advance(base: { _ in ahead }, ground: { _ in 0 })[Self.cart])
        let toHorse = ahead.position - cart.position
        #expect(abs(Self.yaw(cart.rotation.z) - atan2(toHorse.x, toHorse.y)) < 0.01)
    }

    /// `TetherToHorse` puts the horse 200 units out along the cart's +Y, facing its way.
    @Test func aHitchedHorseStandsAheadOfItsCart() {
        let cart = ReferenceTransformOverride(position: [10, 20, 5], rotation: [0, 0, .pi / 2])
        let horse = ReferenceTransformOverride(position: [-36, 300, 7], rotation: [0, 0, 1])
        let hitched = VehicleCore.hitchedPose(of: horse, ahead: cart)
        #expect(Self.near(hitched.position, [210, 20, 7]))
        #expect(abs(hitched.rotation.z - .pi / 2) < 0.0001)
    }

    /// A yaw in -pi...pi, so two headings compare.
    private static func yaw(_ angle: Float) -> Float {
        atan2(sin(angle), cos(angle))
    }

    @Test func aTowedCartSitsOnTheGroundAndTilts() throws {
        var core = Self.towedCart()
        let ahead = ReferenceTransformOverride(position: [0, 100, 50])
        let slope: (SIMD3<Float>) -> Float? = { $0.y / 4 }
        let cart = try #require(core.advance(base: { _ in ahead }, ground: slope)[Self.cart])
        #expect(Self.near(cart.position, [0, -100, -25]))
        #expect(abs(abs(cart.rotation.x) - atan2(50, 200)) < 0.01)
    }

    @Test func aCartPlacedAboveTheGroundRestsOnIt() throws {
        var core = VehicleCore()
        core.tow(
            Self.cart, by: Self.horse,
            followerPose: ReferenceTransformOverride(position: [0, -200, 11.5]),
            carrierPose: ReferenceTransformOverride(position: .zero),
            ground: { _ in 0 }
        )
        let ahead = ReferenceTransformOverride(position: [0, 100, 0])
        let cart = try #require(core.advance(base: { _ in ahead }, ground: { _ in 0 })[Self.cart])
        #expect(Self.near(cart.position, [0, -100, 0]))
    }

    @Test func aRoofAboveTheCartIsNotItsGround() throws {
        var core = Self.towedCart()
        let ahead = ReferenceTransformOverride(position: [0, 100, 0])
        let roofed: (SIMD3<Float>) -> Float? = { $0.z >= 500 ? 500 : 0 }
        let cart = try #require(core.advance(base: { _ in ahead }, ground: roofed)[Self.cart])
        #expect(Self.near(cart.position, [0, -100, 0]))
    }

    @Test func aRiderOnATowedCartFollowsTheCart() throws {
        var core = Self.towedCart()
        core.board(.player, on: Self.cart)
        let ahead = ReferenceTransformOverride(position: [0, 100, 0])
        let poses = core.advance(base: { $0 == Self.horse ? ahead : nil }, ground: { _ in 0 })
        #expect(try Self.near(#require(poses[.player]).position, [0, -100, 0]))
    }

    /// A cart rider that got off stands where its exit clip left its body, on the ground.
    @Test func anExitedRiderStandsWhereItsBodyEnded() {
        let seat = ReferenceTransformOverride(position: [100, 0, 50])
        let body = VehicleRiderBody(position: [30, 60, 90])
        let standing = VehicleCore.standingPose(seat: seat, body: body) { _ in 10 }
        #expect(Self.near(standing.position, [130, 60, 10]))

        let turned = ReferenceTransformOverride(position: [100, 0, 50], rotation: [0, 0, .pi])
        let behind = VehicleCore.standingPose(seat: turned, body: body) { _ in nil }
        #expect(Self.near(behind.position, [70, -60, 50]))
        #expect(behind.rotation == turned.rotation)

        let facingRight = VehicleRiderBody(position: [30, 60, 90], forward: [1, 0, 0])
        let turnedOff = VehicleCore.standingPose(seat: seat, body: facingRight) { _ in nil }
        #expect(abs(turnedOff.rotation.z - .pi / 2) < 0.0001, "it faces the way its body turned")
    }

    /// The cart's horse and riders walk through the cart; a mounted escort does not.
    @Test func onlyACartsOwnGroupIgnoresVehicleCollision() {
        var core = Self.towedCart()
        let driver = ReferenceKey.plugin(name: "test.esm", objectID: 3)
        let escortHorse = ReferenceKey.plugin(name: "test.esm", objectID: 4)
        let escort = ReferenceKey.plugin(name: "test.esm", objectID: 5)
        core.board(driver, on: Self.cart)
        core.seat(escort, on: escortHorse, bone: "SaddleBone")
        #expect(core.cartGroups == [Self.cart, Self.horse, driver, escort])
        #expect(core.ownCarts[Self.horse] == [Self.cart])
        #expect(core.ownCarts[driver] == [Self.cart])
        #expect(core.ownCarts[escort]?.isEmpty == true)
    }
}
