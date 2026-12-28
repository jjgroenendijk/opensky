// An actor that falls leaves its mount and its furniture, and walks on once it is up.

@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct RagdollFallTests {
    private let host = CombatHost()
    private var adapter: RagdollWorldAdapter {
        RagdollWorldAdapter(game: host)
    }

    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    @Test func anActorThatIsUpWalksOn() {
        adapter.run([.stands(Self.actor)])
        #expect(host.fakeStreamer.actors.raiseFallenActorCalls == [Self.actor])
    }

    @Test func aRiderThatFallsLeavesTheSaddleAtOnce() {
        adapter.leaveMount(Self.actor)
        let isAtOnce = host.fakeVehicleWorld.dismountCalls.allSatisfy(\.atOnce)
        #expect(isAtOnce)
        #expect(host.fakeVehicleWorld.dismountCalls.count == 1)
        #expect(host.fakeMountWorld.fallOffCallCount == 0)
        adapter.leaveMount(.player)
        #expect(host.fakeMountWorld.fallOffCallCount == 1)
    }

    @Test func aFallingActorLeavesItsFurnitureWithNoExitClip() {
        let idles = FakeIdlePort()
        host.fakeIdleWorld.idles = idles
        adapter.run([.enterKnockdown(Self.actor)])
        #expect(idles.leaveFurnitureCalls.map(\.actor) == [Self.actor])
        #expect(idles.leaveFurnitureCalls.allSatisfy { $0.exit == .instant })
        #expect(idles.forgetFurnitureCalls == [Self.actor])
    }
}
