// An actor that falls leaves its mount and its furniture, and walks on once it is up.

import OpenSkyActorsInterface
import OpenSkyCombat
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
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

    @Test func anEssentialPlayerGetsUpWithFullHealth() {
        host.fakeRagdoll.advancePlayerDeathResult = [.leaveBleedout(restoreHealth: true)]
        let values = FakeActorValueRuntimePort()
        values.fractionsResult = ActorValues(repeating: 0)
        values.maximumsResult = ActorValues(repeating: 120)
        values.restoreKindByOnResult = ActorValueState(current: ActorValues(repeating: 120))
        host.fakeActorValues.runtime = values
        host.fakeMapWorld.settingTextsResult = GameSettingTexts<PlayerDeathText>.vanilla
        adapter.playerFall.advancePlayerDeath(delta: 1 / 60)
        #expect(values.restoreKindByOnCalls.map(\.kind) == [.health])
        #expect(values.restoreKindByOnCalls.map(\.amount) == [120])
    }
}
