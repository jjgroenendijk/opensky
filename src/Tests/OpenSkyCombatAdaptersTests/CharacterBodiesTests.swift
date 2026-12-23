// The characters the player's walk meets, standing and seated.

import OpenSkyAIPackages
@testable import OpenSkyCombatAdapters
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkySessionTesting
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct CharacterBodiesTests {
    private let host = CombatHost()
    private let idles = FakeIdlePort()
    private var adapter: RagdollWorldAdapter {
        RagdollWorldAdapter(game: host)
    }

    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    init() {
        idles.seatedCollision = SeatedCollisionLedger()
        host.fakeIdleWorld.idles = idles
    }

    /// A standing actor is a wall round the feet; a race without hit bodies adds none.
    @Test func theWalkMeetsAStandingActorsController() {
        let standing = [NPCNeighbour(key: Self.actor, position: SIMD2(0, 0), radius: 20)]
        let movement = NPCMovementRuntime()
        func bodies(_ bounds: ModelBounds) -> [StaticCollisionShape] {
            adapter.characterBodies(standing: standing, overlapping: bounds) { excluded in
                movement.characterBodies(standing: standing, feetHeight: 0, excluding: excluded)
            }
        }
        #expect(!bodies(ModelBounds(min: SIMD3(-50, -50, 0), max: SIMD3(50, 50, 100))).isEmpty)
        #expect(bodies(ModelBounds(min: SIMD3(5000, 5000, 0), max: SIMD3(5100, 5100, 100)))
            .isEmpty)
    }

    /// A seated actor's controller is no wall, and its body moves to `BIPED_NO_CC`.
    @Test func theWalkMeetsTheBodyOfASeatedActor() {
        let standing = [NPCNeighbour(key: Self.actor, position: SIMD2(0, 0), radius: 20)]
        let bodies = RagdollWorldAdapter.HitBodies(owner: adapter)
        var excluded: Set<ReferenceKey> = []
        func walk() {
            _ = adapter.characterBodies(
                standing: standing,
                overlapping: ModelBounds(min: SIMD3(-50, -50, 0), max: SIMD3(50, 50, 100))
            ) {
                excluded = $0
                return []
            }
        }
        walk()
        #expect(excluded == [.player])
        #expect(bodies.collision(of: Self.actor).bodyLayer == ActorCollisionState.bipedLayer)

        idles.seatedCollision.note(Self.actor, from: .notSitting, to: .loading, furniture: nil)
        walk()
        #expect(excluded == [.player, Self.actor])
        #expect(bodies.collision(of: Self.actor).bodyLayer
            == ActorCollisionState.bipedNoControllerLayer)

        idles.seatedCollision.note(Self.actor, from: .sitting, to: .notSitting, furniture: nil)
        walk()
        #expect(excluded == [.player])
    }
}
