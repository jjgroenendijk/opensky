// A walk on a road of stairs material: no stuck check until the walker touches something newer
// (docs/skyrim/ai/failed-paths.md#on-stairs-material).

@testable import OpenSkyAIPackages
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyNavigation
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct NPCStairsStuckTests {
    private static let actor = ReferenceKey.plugin(name: "helgen.esm", objectID: 1)
    private static let stairs = FormID(0x10)

    private static func start(isStatic: Bool = false) -> NPCMoveStart {
        var configuration = PlayerMovementConfiguration.synthetic
        configuration.stairMaterials = [stairs]
        var start = NPCMovementRuntimeTests.start(
            actor: actor, path: .straight(to: SIMD3(300, 0, 0)), configuration: configuration
        )
        start.gait = .walk
        start.followsStaticPath = isStatic
        return start
    }

    private static let metal = FormID(0x20)

    /// What stands across the road.
    private enum Block {
        /// The walker stands at it from the start, so the road is newer.
        case oldWall
        /// The walker comes to it on the road.
        case cart
    }

    /// A stairs road, with a metal body across it when there is one.
    private static func world(
        block: Block? = nil, road: FormID = stairs, walk: Float? = nil
    ) -> NPCMovementWorld {
        var shapes = [DynamicBodyScene.box(
            center: SIMD3(0, 0, -10), half: SIMD3(400, 400, 10), reference: FormID(1),
            material: road
        )]
        if let block {
            let gap: Float = block == .cart ? 30 : 1
            let body = DynamicBodyScene.box(
                center: SIMD3(PlayerCapsule.standard.radius + gap + 20, 0, 60),
                half: SIMD3(20, 200, 60), reference: FormID(2), material: metal
            )
            shapes.insert(body, at: block == .cart ? 1 : 0)
        }
        var world = NPCMovementRuntimeTests.world(
            collisionQuery: DynamicBodyScene.query(shapes)
        )
        if let walk {
            let usual = PlayerMovementConfiguration.synthetic.walkSpeed.value
            world.movementSpeeds = { _ in ActorMovementSpeeds(multiplier: walk / usual) }
        }
        return world
    }

    private static func outcomes(
        against block: Block
    ) -> [(actor: ReferenceKey, outcome: NPCPathOutcome)] {
        var runtime = NPCMovementRuntime()
        let started = runtime.start(start())
        #expect(started)
        for _ in 0 ..< 240 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 1.0 / 60, world: world(block: block))
        }
        return runtime.takePathOutcomes()
    }

    @Test func aCartEndsTheWalkOfAWalkerItHolds() throws {
        let outcome = try #require(Self.outcomes(against: .cart).first)
        guard case let .failed(failure) = outcome.outcome else {
            Issue.record("the walk did not fail: \(outcome)")
            return
        }
        #expect(failure.cause == .stuck)
    }

    @Test func aWalkerWithTheRoadLastNeverGivesUp() {
        #expect(Self.outcomes(against: .oldWall).isEmpty)
    }
}
