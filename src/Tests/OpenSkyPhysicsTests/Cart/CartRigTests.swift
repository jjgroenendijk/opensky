// A towed cart as physics bodies: it rolls after its horse, steers by its front bar, and is
// pressed against what blocks it (docs/skyrim/world/cart-tow-rig.md).

import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyPhysics
import simd
import Testing

struct CartRigTests {
    private static let frame: Float = 1.0 / 60
    /// The bone's height, 9 units above the shaft tip, as in the horse's bind pose.
    private static let spineHeight: Float = 110.7
    private static var flat: DynamicStepWorld {
        DynamicStepWorld(
            staticCandidates: DynamicBodyScene.query([DynamicBodyScene.floor(extent: 4000)])
        )
    }

    private static func rig(at root: float4x4 = matrix_identity_float4x4) throws -> CartRig {
        try CartRig(
            #require(CartRigFixture.definition()),
            as: CartRigIdentity(key: .generated(1), reference: FormID(0x50)), at: root
        )
    }

    private static func spine(_ place: SIMD2<Float>, height: Float = spineHeight) -> float4x4 {
        CartRigFixture.horseBone(at: SIMD3(place, height))
    }

    private static func place(_ rig: CartRig) -> SIMD3<Float> {
        SIMD3(rig.root.columns.3.x, rig.root.columns.3.y, rig.root.columns.3.z)
    }

    private static func up(_ rig: CartRig) -> Float {
        rig.root.columns.2.z
    }

    /// Walks the horse along `path`, one step a call, and returns the last place.
    private static func walk(
        _ rig: inout CartRig, steps: Int, world: DynamicStepWorld = flat,
        path: (Float) -> SIMD2<Float>
    ) {
        for step in 1 ... steps {
            rig.advance(by: frame, spine: spine(path(Float(step) * frame)), world: world)
        }
    }

    @Test func aModelWithoutATurntableIsNoCart() {
        #expect(CartRigDefinition(model: CartRigFixture.model(hasTurntable: false)) == nil)
    }

    @Test func theTetherChangesTheMassAndKeepsTheInertia() throws {
        let cart = try #require(CartRigFixture.definition())
        #expect(cart.bodies.count == 6)
        #expect(cart.bodies.allSatisfy { $0.mass == 130 && !$0.mayRest })
        #expect(cart.names[cart.frontBar] == "frontbar")
        #expect(cart.bodies.indices.filter(cart.isWheel).count == 4)
        for index in cart.bodies.indices where cart.isWheel(index) {
            #expect(cart.bodies[index].friction == 100)
        }
        #expect(cart.bodies[cart.carriage].friction == 0.5)
        let tip = cart.bodies[cart.frontBar].centerOfMass + cart.shaftTip
        #expect(simd_distance(tip, SIMD3(0, 210, 101.7)) < 0.01)
    }

    @Test func aStandingCartStaysOnItsWheels() throws {
        var rig = try Self.rig()
        Self.walk(&rig, steps: 180) { _ in SIMD2(0, 210) }
        #expect(simd_distance(Self.place(rig), .zero) < 4)
        #expect(Self.up(rig) > 0.999)
    }

    @Test func theCartRollsAfterItsHorse() throws {
        var rig = try Self.rig()
        let speed: Float = 150
        Self.walk(&rig, steps: 300) { SIMD2(0, 210 + $0 * speed) }
        let travelled = speed * 300 * Self.frame
        let place = Self.place(rig)
        #expect(abs(place.y - travelled) < 15)
        #expect(abs(place.x) < 5)
        #expect(abs(place.z) < 5)
        #expect(Self.up(rig) > 0.99)
        // A wheel that rolled is turned about its own axle, and stays on it.
        let wheel = try #require(rig.partMoves["wheelbackleft"])
        let hub = SIMD4<Float>(-72, -215, 55.4, 1)
        #expect(simd_distance(wheel * hub, hub) < 3)
        let turned = wheel.columns.1.y
        let expected = cos(place.y / 55.4)
        #expect(abs(turned - expected) < 0.5)
    }

    @Test func theFrontBarSteersIntoATurnAndStopsAtItsLimit() throws {
        var rig = try Self.rig()
        var steered: Float = 0
        for step in 1 ... 240 {
            let angle = Float(step) * Self.frame * 0.5
            let place = SIMD2<Float>(300 - 300 * cos(angle), 210 + 300 * sin(angle))
            rig.advance(by: Self.frame, spine: Self.spine(place), world: Self.flat)
            let bar = try #require(rig.partMoves["frontbar"])
            steered = max(steered, abs(atan2(bar.columns.0.y, bar.columns.0.x)))
        }
        #expect(steered > 0.1)
        #expect(steered < 45 * .pi / 180)
        #expect(Self.place(rig).x > 20)
    }

    @Test func theShaftsPointBelowTheBoneOfTheHorse() throws {
        var cart = try #require(CartRigFixture.definition())
        let node = MatrixMath.translation(SIMD3(0, 69.4, 45.6))
        cart.shafts = CartShafts(bar: MatrixMath.translation(SIMD3(0, 0, 52.7)), shafts: node)
        var rig = CartRig(
            cart, as: CartRigIdentity(key: .generated(1), reference: FormID(0x50)),
            at: matrix_identity_float4x4
        )
        let bone = Self.spine(SIMD2(30, 210))
        rig.advance(by: Self.frame, spine: bone, world: Self.flat)
        let shafts = try rig.root * #require(rig.partMoves[CartShafts.nodeName]) * node
        let place = SIMD3(shafts.columns.3.x, shafts.columns.3.y, shafts.columns.3.z)
        let forward = SIMD3(shafts.columns.1.x, shafts.columns.1.y, shafts.columns.1.z)
        let aim = simd_normalize(SIMD3(30, 210, Self.spineHeight - 20) - place)
        #expect(simd_dot(forward, aim) > 0.999)
    }

    @Test func theShaftsFollowTheFrontBarWithoutAHorse() throws {
        var cart = try #require(CartRigFixture.definition())
        cart.shafts = CartShafts(
            bar: MatrixMath.translation(SIMD3(0, 0, 52.7)),
            shafts: MatrixMath.translation(SIMD3(0, 69.4, 45.6))
        )
        let rig = CartRig(
            cart, as: CartRigIdentity(key: .generated(1), reference: FormID(0x50)),
            at: matrix_identity_float4x4
        )
        let moves = rig.partMoves
        #expect(moves[CartShafts.nodeName] == moves["frontbar"])
        let left = try #require(rig.harnessPlaces["HarnessLeftBone"]).columns.3
        #expect(simd_distance(left, SIMD4(-50, 232.4, 58.6, 1)) < 0.001)
    }

    @Test func aWallHoldsTheCartWhileTheHorseWalksOn() throws {
        var rig = try Self.rig()
        let world = DynamicStepWorld(staticCandidates: DynamicBodyScene.query([
            DynamicBodyScene.floor(extent: 4000),
            DynamicBodyScene.box(center: SIMD3(0, 250, 60), half: SIMD3(200, 20, 60))
        ]))
        Self.walk(&rig, steps: 60, world: world) { SIMD2(0, 210 + $0 * 60) }
        #expect(Self.place(rig).y < 60)
        Self.walk(&rig, steps: 180, world: world) { SIMD2(0, 270 + $0 * 60) }
        let held = rig.root
        #expect(Self.place(rig).y < 230)
        #expect(held.columns.3.x.isFinite && held.columns.3.z.isFinite)
    }

    @Test func aCartThatLeansTooFarIsTurnedBack() throws {
        let leaning = MatrixMath.placement(
            position: SIMD3(0, 0, 200), rotation: SIMD3(0, 55 * .pi / 180, 0), scale: 1
        )
        var rig = try Self.rig(at: leaning)
        let before = Self.up(rig)
        for _ in 0 ..< 10 {
            rig.advance(by: Self.frame, spine: nil, world: DynamicStepWorld())
        }
        #expect(Self.up(rig) > before)
    }

    @Test func aFrameLongerThanThreeStepsRunsThree() throws {
        var (long, short) = try (Self.rig(), Self.rig())
        let empty = DynamicStepWorld()
        long.advance(by: 1, spine: nil, world: empty)
        for _ in 0 ..< 3 {
            short.advance(by: Self.frame, spine: nil, world: empty)
        }
        #expect(abs(Self.place(long).z - Self.place(short).z) < 0.01)
        let fallen = Self.place(long).z
        #expect(fallen < 0)
        long.advance(by: 0, spine: nil, world: empty)
        long.advance(by: 0.001, spine: nil, world: empty)
        #expect(Self.place(long).z == fallen, "a short frame runs no step and carries over")
    }

    @Test func theCollisionFollowsTheBodies() throws {
        let away = MatrixMath.translation(SIMD3(500, 0, 0))
        let shapes = try Self.rig(at: away).placedShapes
        #expect(shapes.count == 6)
        #expect(shapes.allSatisfy { $0.reference == FormID(0x50) && $0.bounds.min.x > 400 })
    }
}

/// The joint that lets the shaft tip slide along a line.
struct SlideJointTests {
    private static func pair(offset: SIMD3<Float>) -> [DynamicBody] {
        var anchor = RagdollFixture.bone(center: .zero, mass: 1e12)
        anchor.putToRest()
        return [anchor, RagdollFixture.bone(center: offset)]
    }

    private static let joint = RagdollJointDefinition(
        bodyA: 0, bodyB: 1,
        frameA: RagdollJointFrame(
            pivot: .zero, primaryAxis: SIMD3(0, 0, 1), secondaryAxis: SIMD3(1, 0, 0)
        ),
        frameB: .pivot(.zero), limits: .slide(reach: 50)
    )

    private static func run(_ bodies: inout [DynamicBody], steps: Int) {
        var scratch = DynamicContactScratch()
        for _ in 0 ..< steps {
            bodies[0].putToRest()
            DynamicBodySolver.step(
                bodies: &bodies, world: DynamicStepWorld(), dt: 1.0 / 60, joints: [joint],
                scratch: &scratch
            )
        }
    }

    @Test func theTipFallsAlongTheLineToItsStop() {
        var bodies = Self.pair(offset: .zero)
        Self.run(&bodies, steps: 10)
        #expect(bodies[1].position.z < -5)
        Self.run(&bodies, steps: 120)
        #expect(abs(bodies[1].position.z + 50) < 3)
    }

    @Test func theTipDoesNotLeaveTheLine() {
        var bodies = Self.pair(offset: .zero)
        bodies[1].linearVelocity = SIMD3(300, 0, 0)
        Self.run(&bodies, steps: 30)
        #expect(simd_length(SIMD2(bodies[1].position.x, bodies[1].position.y)) < 2)
    }
}
