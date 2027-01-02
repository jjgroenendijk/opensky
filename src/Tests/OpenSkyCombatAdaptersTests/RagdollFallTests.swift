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
        let idles = FakeIdlePort.standing()
        host.fakeIdleWorld.idles = idles
        adapter.run([.enterKnockdown(Self.actor)])
        #expect(idles.leaveFurnitureCalls.map(\.actor) == [Self.actor])
        #expect(idles.leaveFurnitureCalls.allSatisfy { $0.exit == .instant })
        #expect(idles.forgetFurnitureCalls == [Self.actor])
    }

    /// 30% of the base health, and no kneeling.
    @Test func aHelplessEssentialPlayerIsSpared() {
        host.fakeRagdoll.advancePlayerDeathResult = [.spareHealth]
        let values = playerValues(health: 0)
        values.baseValueResult = 200
        adapter.playerFall.advancePlayerDeath(delta: 1 / 60)
        #expect(values.setCalls.map(\.kind) == [.health])
        #expect(values.setCalls.map { $0.value.rounded() } == [60])
    }

    @Test func onlyThePlayerWhoIsDownRecovers() {
        _ = playerValues(health: -4)
        adapter.playerFall.advancePlayerDeath(delta: 0.5)
        #expect(host.fakeRagdoll.recoverHealthCalls.isEmpty)
        #expect(host.fakeRagdoll.advancePlayerDeathCalls.map(\.health.points) == [-4])
        host.fakeRagdoll.playerDeath.isBleedingOut = true
        adapter.playerFall.advancePlayerDeath(delta: 0.5)
        #expect(host.fakeRagdoll.recoverHealthCalls.count == 1)
    }

    /// The timer of an NPC gives all its health back and stops its fight.
    @Test func onlyATimerFillsTheHealth() {
        let values = playerValues(health: 1)
        values.maximumsResult = ActorValues(repeating: 120)
        adapter.run([.leaveBleedout(.player, fillsHealth: false)])
        #expect(values.setCalls.isEmpty)
        adapter.run([.leaveBleedout(.player, fillsHealth: true)])
        #expect(values.setCalls.map(\.value) == [120])
    }

    private func playerValues(health: Float) -> FakeActorValueRuntimePort {
        let values = FakeActorValueRuntimePort()
        values.currentResult = ActorValues(health: health, magicka: 0, stamina: 0)
        values.setResult = ActorValueState(current: ActorValues(repeating: 120))
        host.fakeActorValues.runtime = values
        host.fakeMapWorld.settingTextsResult = GameSettingTexts<PlayerDeathText>.vanilla
        return values
    }
}
