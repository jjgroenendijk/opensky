// A dying actor is stopped, and an actor that is a ragdoll stands where its body is
// (docs/skyrim/physics/ragdoll.md#where-a-ragdoll-is).

@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsESM
@testable import OpenSkyPhysics
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct RagdollFollowingAdapterTests {
    private let host = CombatHost()
    private var adapter: RagdollWorldAdapter {
        RagdollWorldAdapter(game: host)
    }

    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    @Test func aDyingActorIsHaltedOnceAndDriftsWhereItFaces() {
        let actors = host.fakeStreamer.actors
        actors.npcTransformResult = ReferenceTransformOverride(
            position: .zero, rotation: SIMD3(0, 0, .pi / 2)
        )
        let direction = adapter.haltDying(Self.actor)
        #expect(simd_distance(direction, SIMD3(1, 0, 0)) < 0.001)
        #expect(actors.takeRiddenActorCalls == [Self.actor])
        #expect(actors.releaseRiddenActorCalls.isEmpty, "a vehicle carries it")
    }

    @Test func theActorIsPutWhereItsBodyIs() {
        let place = RagdollBodyPlace(position: SIMD3(1, 2, 3), heading: 0.5, isAtRest: true)
        adapter.run([.followBody(Self.actor, place)])
        let call = host.fakeStreamer.actors.followBodyCalls.first
        #expect(call?.actor == Self.actor)
        #expect(call?.position == SIMD3(1, 2, 3))
        #expect(call?.heading == 0.5)
        #expect(call?.isAtRest == true)
    }

    @Test func corpsesSettleOnlyInTheTickTheLooseBodiesDo() {
        let runtime = FakeRagdollRuntimePort()
        host.fakeRagdoll.runtime = runtime
        let adapter = adapter
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        adapter.settleArrivedRagdolls()
        #expect(runtime.settleCallCount == 0)
        host.fakeStreamer.dynamicBodies.arrival = .settled
        adapter.settleArrivedRagdolls()
        #expect(runtime.settleCallCount == 1)
    }

    @Test func anActorThatAWalkMovedIsLetGoAgain() {
        let actors = host.fakeStreamer.actors
        actors.takeRiddenActorResult = NPCRiddenHold(
            actor: Self.actor, formID: FormID(0x20),
            placement: PlacedReference.Placement(position: .zero, rotation: .zero),
            scale: 1, feetPosition: .zero, yaw: 0
        )
        _ = adapter.haltDying(Self.actor)
        #expect(actors.releaseRiddenActorCalls == [Self.actor])
    }
}
