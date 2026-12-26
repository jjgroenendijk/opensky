// A cart shoves a standing actor ahead of it
// (docs/skyrim/physics/character-contacts.md#contact-with-other-moving-bodies).

@testable import OpenSkyAIPackages
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct NPCMakeWayTests {
    private static let actor = ReferenceKey.plugin(name: "helgen.esm", objectID: 1)
    private static let half = SIMD3<Float>(60, 40, 100)

    private static func cart(at x: Float) -> WalkController.CollisionQuery {
        DynamicBodyScene.query([DynamicBodyScene.box(center: SIMD3(x, 0, 100), half: half)])
    }

    private static func makeWay(
        _ runtime: inout NPCMovementRuntime, cartAt x: Float
    ) -> Bool {
        runtime.makeWay(
            NPCMovementRuntimeTests.face(actor: actor, target: .zero),
            shape: ActorBodyShape(halfExtents: nil, sizing: .creature, scale: 1),
            configuration: .synthetic, vehicles: cart(at: x)
        )
    }

    @Test func aRollingCartShovesAStandingActor() throws {
        var runtime = NPCMovementRuntime()
        let start = NPCMovementRuntimeTests.face(actor: Self.actor, target: .zero)
            .placement.position
        #expect(!Self.makeWay(&runtime, cartAt: start.x - 200), "the cart is far away")
        var cart = start.x - 100
        for _ in 0 ..< 120 {
            cart += 2
            _ = Self.makeWay(&runtime, cartAt: cart)
            runtime.advance(
                by: 1.0 / 60,
                world: NPCMovementRuntimeTests.world(collisionQuery: Self.cart(at: cart))
            )
        }
        let moved = try #require(runtime.transform(for: Self.actor)).position
        #expect(moved.x > cart + Self.half.x, "it is still ahead of the cart")
        #expect(moved.x < cart + Self.half.x + 60, "it only goes as far as the cart pushes it")
    }

    @Test func aRiddenActorIsNotShoved() {
        var runtime = NPCMovementRuntime()
        let start = NPCMovementRuntimeTests.face(actor: Self.actor, target: .zero)
        _ = runtime.takeRidden(start)
        #expect(!Self.makeWay(&runtime, cartAt: start.placement.position.x))
    }
}
