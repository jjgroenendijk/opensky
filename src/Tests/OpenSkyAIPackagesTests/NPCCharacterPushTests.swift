// A walker pushes the standing character it walks into, a quarter of its walk speed away
// from it, unless that character's race resists pushes (docs/skyrim/physics/character-contacts.md).

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NPCCharacterPushTests {
    private let walker = ReferenceKey.plugin(name: "push.esm", objectID: 1)
    private let bystander = ReferenceKey.plugin(name: "push.esm", objectID: 2)

    private func pushes(pushable: Bool) -> [NPCCharacterPush] {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(0, 0, 0), SIMD3(200, 0, 0)], target: SIMD3(200, 0, 0)
        )
        var runtime = NPCMovementRuntime()
        _ = runtime.start(NPCMovementRuntimeTests.start(actor: walker, path: path))
        var world = NPCMovementRuntimeTests
            .world(repath: { NPCMovementRuntimeTests.straightPath($0) })
        let standing = NPCNeighbour(key: bystander, position: SIMD2(60, 0), radius: 20, speed: 0)
        world.standingActors = { [standing] }
        world.isPushable = { _ in pushable }
        var pushes: [NPCCharacterPush] = []
        for _ in 0 ..< 30 {
            runtime.advance(by: 0.1, world: world)
            pushes += runtime.takeCharacterPushes()
        }
        return pushes
    }

    @Test func aWalkerPushesTheCharacterInItsWayAwayFromItself() throws {
        let push = try #require(pushes(pushable: true).first { $0.actor == bystander })
        #expect(push.velocity.x > 0)
    }

    @Test func aCharacterWhoseRaceResistsIsNotPushed() {
        #expect(pushes(pushable: false).isEmpty)
    }
}
