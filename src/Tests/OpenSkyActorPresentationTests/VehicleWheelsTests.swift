// A towed cart rests on the ground under its wheels: all of them touch on a slope,
// a change of slope, or a side slope, and none sinks below the ground.

@testable import OpenSkyActorPresentation
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

struct VehicleWheelsTests {
    private static let horse = ReferenceKey.plugin(name: "test.esm", objectID: 1)
    private static let cart = ReferenceKey.plugin(name: "test.esm", objectID: 2)
    /// The prisoner carriage's layout: the front axle at the origin, the back one behind.
    private static let wheels: [SIMD2<Float>] = [[-73, 0], [74, 0], [-72, -215], [74, -215]]

    /// A cart 200 units behind its horse, after the horse walked 100 units on.
    private static func pulledCart(
        wheels: [SIMD2<Float>] = wheels, ground: @escaping (SIMD3<Float>) -> Float?
    ) throws -> float4x4 {
        var core = VehicleCore()
        core.tow(
            cart, by: horse,
            followerPose: ReferenceTransformOverride(position: [0, -200, 0]),
            carrierPose: ReferenceTransformOverride(position: .zero),
            ground: ground
        )
        core.setWheels(wheels, for: cart)
        let ahead = ReferenceTransformOverride(position: [0, 100, 0])
        let pose = try #require(core.advance(base: { _ in ahead }, ground: ground)[cart])
        return VehicleCore.matrix(pose)
    }

    /// How far each wheel's contact point is above the ground.
    private static func gaps(
        _ pose: float4x4, _ ground: (SIMD3<Float>) -> Float?
    ) -> [Float] {
        wheels.map { wheel in
            let contact = pose * SIMD4(wheel.x, wheel.y, 0, 1)
            return contact.z - (ground(SIMD3(contact.x, contact.y, 1000)) ?? 0)
        }
    }

    @Test func everyWheelTouchesAChangeOfSlope() throws {
        // Flat under the front axle, rising behind it.
        let ground: (SIMD3<Float>) -> Float? = { $0.y < -150 ? (-150 - $0.y) * 0.2 : 0 }
        let pose = try Self.pulledCart(ground: ground)
        for gap in Self.gaps(pose, ground) {
            #expect(abs(gap) < 1)
        }
    }

    @Test func everyWheelTouchesASideSlope() throws {
        let ground: (SIMD3<Float>) -> Float? = { $0.x * 0.1 }
        let pose = try Self.pulledCart(ground: ground)
        for gap in Self.gaps(pose, ground) {
            #expect(abs(gap) < 1)
        }
    }

    @Test func noWheelSinksIntoABump() throws {
        let ground: (SIMD3<Float>) -> Float? = { $0.x < 0 && $0.y < -250 ? 10 : 0 }
        let pose = try Self.pulledCart(ground: ground)
        for gap in Self.gaps(pose, ground) {
            #expect(gap > -0.01)
        }
    }

    @Test func aWheelPushedIntoAPostStaysOnTheRoad() throws {
        // A post 254 units tall stands where the back right wheel is. A probe from above
        // its top finds the top; a probe from below finds the road.
        let ground: (SIMD3<Float>) -> Float? = { probe in
            let inPost = abs(probe.x - 74) < 12 && abs(probe.y + 215) < 12
            return inPost && probe.z >= 254 ? 254 : 0
        }
        let level = (origin: SIMD2<Float>.zero, orientation: matrix_identity_float4x4)
        let unlimited = try #require(VehicleWheels.rest(
            on: Self.wheels, at: level, top: 300, ground: ground
        ))
        #expect(unlimited.up.z < 0.9, "from high enough, the wheel finds the post's top")
        let rest = try #require(VehicleWheels.rest(
            on: Self.wheels, at: level, top: 300, previous: (0, SIMD3(0, 0, 1)), ground: ground
        ))
        #expect(rest.up.z > 0.9999, "the cart stays level on the road")
        #expect(abs(rest.height) < 0.01)
    }

    @Test func wheelsOnOneLineFallBackToTheOrigin() throws {
        let pose = try Self.pulledCart(wheels: [[0, 0], [0, -215]], ground: { _ in 5 })
        #expect(abs(pose.columns.3.z - 5) < 0.01)
    }

    @Test func wheelContactsComeFromTheWheelNodes() throws {
        let file = try NIFFile(data: NIFFixture.file(
            blocks: [
                .init("NiNode", NIFFixture.niNode(children: [1, 2])),
                .init("NiNode", NIFFixture.niNode(
                    prefix: NIFFixture.avObjectPrefix(nameIndex: 0, translation: [0, 0, 50]),
                    children: [3]
                )),
                .init("NiNode", NIFFixture.niNode(
                    prefix: NIFFixture.avObjectPrefix(nameIndex: 1, translation: [-70, -215, 58])
                )),
                .init("NiNode", NIFFixture.niNode(
                    prefix: NIFFixture.avObjectPrefix(nameIndex: 2, translation: [80, 1, -4])
                ))
            ],
            strings: ["FrontBar", "WheelBackLeft", "WheelFrontRight"]
        ))
        #expect(try VehicleWheels.contacts(in: file) == [[-70, -215], [80, 1]])
        let set = try VehicleWheels.wheelSet(in: file)
        #expect(set.contacts == [[-70, -215], [80, 1]])
        #expect(set.bumps.isEmpty, "wheels without a hull roll round")
    }

    @Test func theCartCountsHowFarItRolled() {
        var core = VehicleCore()
        core.tow(
            Self.cart, by: Self.horse,
            followerPose: ReferenceTransformOverride(position: [0, -200, 0]),
            carrierPose: ReferenceTransformOverride(position: .zero)
        )
        let ahead = ReferenceTransformOverride(position: [0, 100, 0])
        _ = core.advance(base: { _ in ahead })
        guard case let .towed(tow)? = core.links[Self.cart]?.seat else {
            Issue.record("the cart is not towed")
            return
        }
        #expect(abs(tow.rolled - 100) < 0.01)
    }

    @Test func aWheelTurnsByTheArcItRolled() throws {
        let file = try NIFFile(data: NIFFixture.file(
            blocks: [
                .init("NiNode", NIFFixture.niNode(children: [1])),
                .init("NiNode", NIFFixture.niNode(
                    prefix: NIFFixture.avObjectPrefix(nameIndex: 0, translation: [-70, -215, 50])
                ))
            ],
            strings: ["WheelBackLeft"]
        ))
        let rig = try #require(try VehicleWheelRig(file: file))
        #expect(rig.skeleton.boneNames == ["WheelBackLeft"])
        var turns = VehicleWheelTurns()
        turns.rearRolled = .pi * 50 / 2
        let quarter = try #require(rig.pose(turns).first)
        #expect(quarter.translation == [-70, -215, 50])
        // Rolling forward along +Y carries the top of the wheel forward.
        let top = quarter.rotation.act(SIMD3(0, 0, 1))
        #expect(simd_length(top - SIMD3(0, 1, 0)) < 0.001)
    }

    @Test func aWheelRollsOnItsHullPlusTheShell() throws {
        // A 36-sided rim of corners 51.96 out, grown by a 3.5 shell, with its centre 0.36
        // off the hinge: the prisoner carriage's back wheel.
        let corner: Float = 51.96 + 3.5
        let hull = (0 ..< 36).flatMap { step -> [SIMD3<Float>] in
            let angle = Float(step) * .pi / 18
            let point = SIMD2(cos(angle), sin(angle)) * corner + SIMD2(0.36, 0)
            return [SIMD3(-5, point.x, 50 + point.y), SIMD3(5, point.x, 50 + point.y)]
        }
        let radius = try #require(VehicleWheels.rollingRadius(hull: hull, centre: [0, 0, 50]))
        #expect(abs(radius - 55.46) < 0.01)
        // One turn rolls about 348 units.
        #expect(abs(2 * .pi * radius - 348.5) < 0.2)
        #expect(VehicleWheels.rollingRadius(hull: [], centre: .zero) == nil)
    }

    @Test func aPolygonWheelDropsItsAxleBetweenCorners() {
        let wheel = VehicleWheelBump(radius: 55.46, offCentre: .zero)
        // A corner under the hinge: the axle is R(1 - cos 5°) lower than on a round wheel.
        #expect(abs(wheel.lift(rolled: 0) + 0.211) < 0.002)
        // Half a facet on, a corner points straight down.
        let halfFacet = 55.46 * Float.pi / 36
        #expect(abs(wheel.lift(rolled: halfFacet)) < 0.001)
        #expect(abs(wheel.lift(rolled: 2 * halfFacet) - wheel.lift(rolled: 0)) < 0.001)
    }

    @Test func anOffCentreHullLiftsTheAxleOnceATurn() {
        let wheel = VehicleWheelBump(radius: 50, offCentre: [0, 0.4], facets: 3600)
        #expect(abs(wheel.lift(rolled: 0) + 0.4) < 0.001, "the centre above the hinge drops it")
        #expect(abs(wheel.lift(rolled: .pi * 50) - 0.4) < 0.001, "half a turn on, it rises")
        #expect(abs(wheel.lift(rolled: 2 * .pi * 50) + 0.4) < 0.001)
    }

    @Test func aHullGivesItsWheelARadiusAndAnOffset() throws {
        let hull = (0 ..< 36).flatMap { step -> [SIMD3<Float>] in
            let angle = Float(step) * .pi / 18
            let point = SIMD2(cos(angle), sin(angle)) * 55 + SIMD2(0.36, 0)
            return [SIMD3(-5, point.x, 50 + point.y), SIMD3(5, point.x, 50 + point.y)]
        }
        let bump = try #require(VehicleWheels.bump(hull: hull, centre: [0, 0, 50]))
        #expect(simd_length(bump.offCentre - SIMD2(0.36, 0)) < 0.001)
        #expect(bump.facets == 36)
    }

    @Test func theCartsTiltTrailsTheGround() {
        let tilted = simd_normalize(SIMD3<Float>(0, 0.2, 1))
        #expect(VehicleCore.lagged(nil, toward: tilted, dt: 1 / 60) == tilted)
        let after = VehicleCore.lagged([0, 0, 1], toward: tilted, dt: VehicleCore.tiltLagSeconds)
        let share = after.y / tilted.y
        #expect(share > 0.6 && share < 0.66, "one lag time covers about 63 percent")
    }

    @Test func aCartPosesThroughItsOwnBuffer() throws {
        let file = try NIFFile(data: NIFFixture.file(
            blocks: [
                .init("NiNode", NIFFixture.niNode(children: [1])),
                .init("NiNode", NIFFixture.niNode(
                    prefix: NIFFixture.avObjectPrefix(nameIndex: 0, translation: [-70, -215, 50])
                ))
            ],
            strings: ["WheelBackLeft"]
        ))
        let rig = try #require(try VehicleWheelRig(file: file))
        let cart = CellAnimatedVehicle(reference: 0x700, rig: rig, pose: SkinnedPoseBuffer())
        cart.pose.publish(rig.pose(VehicleWheelTurns()))
        #expect(cart.reference == 0x700)
        #expect(cart.pose.bones.count == 1)
    }

    @Test func theFrontAxleSwivelsAndTheOuterWheelRollsFurther() {
        var core = VehicleCore()
        core.tow(
            Self.cart, by: Self.horse,
            followerPose: ReferenceTransformOverride(position: [0, -200, 0]),
            carrierPose: ReferenceTransformOverride(position: .zero)
        )
        core.setWheels([[-60, 0], [60, 0], [-60, -215], [60, -215]], for: Self.cart)
        for step in 1 ... 20 {
            let angle = Float(step) * 0.05
            let ahead = ReferenceTransformOverride(position: [
                sin(angle) * 400,
                cos(angle) * 400,
                0
            ])
            _ = core.advance(base: { _ in ahead })
        }
        guard case let .towed(tow)? = core.links[Self.cart]?.seat else {
            Issue.record("the cart is not towed")
            return
        }
        #expect(tow.turns.steer > 0.01, "turning right, the front axle points right of the body")
        #expect(abs(tow.turns.steer) <= VehicleCore.maximumSteer)
        let left = tow.turns.rolled(front: false, side: -60)
        let right = tow.turns.rolled(front: false, side: 60)
        #expect(left > right, "the outer wheel of a right turn rolls further")
    }

    @Test func aModelWithoutWheelsHasNoRig() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [.init(
            "NiNode",
            NIFFixture.niNode()
        )]))
        #expect(try VehicleWheelRig(file: file) == nil)
    }
}
