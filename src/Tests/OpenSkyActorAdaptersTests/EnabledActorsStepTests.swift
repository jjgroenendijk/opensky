// An actor that a script enables again starts anew, except the player and the player's mount.

@testable import OpenSkyActorAdapters
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct EnabledActorsStepTests {
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    private static let other = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)

    /// A first enable of a hidden reference does not count, and a last disable takes one off.
    private static func journal() -> WorldStateJournal {
        var journal = WorldStateJournal()
        func write(_ key: ReferenceKey, from old: ReferenceEnableState?, enabled: Bool) {
            let new = ReferenceEnableState(isEnabled: enabled)
            journal.record(
                key: key, kind: .enableState, change: (old?.erased, new.erased), cell: nil
            )
        }
        write(.plugin(name: "base.esm", objectID: 0x22), from: nil, enabled: true)
        for key in [ReferenceKey.player, actor, other] {
            write(key, from: nil, enabled: false)
            write(key, from: .disabled, enabled: true)
        }
        write(other, from: .enabled, enabled: false)
        return journal
    }

    private let host = ActorHost()
    private let step: EnabledActorsStep

    init() {
        host.fakeIdleWorld.idles = host.fakeIdles
        host.fakeStreamer.residents.residentActorPlacementResult = ResidentActorPlacement(
            base: FormID(0x30), cell: .interior(FormID(0x40))
        )
        host.fakeStreamer.awaitsRebuildResult = true
        host.fakeWorldState.journalEntriesResult = Self.journal().entries(since: 0)
        step = EnabledActorsStep(game: host)
        step.advance(by: 0.6)
        host.fakeWorldState.journalEntriesResult = []
    }

    @Test func anActorEnabledAgainStartsAnewOnceItsCellIsBuilt() {
        step.advance(by: 0.6)
        #expect(host.fakePackages.startAnewCalls.isEmpty, "its cell is not built yet")
        host.fakeStreamer.awaitsRebuildResult = false
        step.advance(by: 0.6)
        #expect(host.fakeDragonFlight.startAnewCalls == [Self.actor])
        #expect(host.fakeIdles.startAnewCalls == [Self.actor])
        #expect(host.fakeActorGraphs.startAnewCalls == [Self.actor])
        #expect(host.fakePackages.startAnewCalls == [Self.actor])
        step.advance(by: 0.6)
        #expect(host.fakePackages.startAnewCalls.count == 1, "each enable counts once")
    }

    @Test func anActorDisabledBeforeTheBuildIsLeftAlone() {
        var journal = WorldStateJournal()
        journal.record(
            key: Self.actor, kind: .enableState,
            change: (ReferenceEnableState.enabled.erased, ReferenceEnableState.disabled.erased),
            cell: nil
        )
        host.fakeWorldState.journalEntriesResult = journal.entries(since: 0)
        host.fakeStreamer.awaitsRebuildResult = false
        step.advance(by: 0.6)
        #expect(host.fakePackages.startAnewCalls.isEmpty)
    }

    @Test func anActorThatLeftWithItsCellIsForgotten() {
        let placement = host.fakeStreamer.residents.residentActorPlacementResult
        host.fakeStreamer.residents.residentActorPlacementResult = nil
        step.advance(by: 0.6)
        host.fakeStreamer.residents.residentActorPlacementResult = placement
        host.fakeStreamer.awaitsRebuildResult = false
        step.advance(by: 0.6)
        #expect(host.fakePackages.startAnewCalls.isEmpty)
    }

    /// A dragon starts anew at the end of its load, also when its cell is built earlier.
    @Test func aFlyerStartsAnewWhenItsLoadEnds() {
        host.fakeCombatWorld.actorFliesResult = true
        host.fakeStreamer.awaitsRebuildResult = false
        step.advance(by: 0.6)
        #expect(host.fakePackages.startAnewCalls.isEmpty, "it still loads")
        step.advance(by: 0.6)
        #expect(host.fakeDragonFlight.startAnewCalls == [Self.actor])
        #expect(host.fakePackages.startAnewCalls == [Self.actor])
    }

    @Test func aFlyerThatSitsOnItsPerchStaysThere() {
        host.fakeCombatWorld.actorFliesResult = true
        host.fakeDragonFlight.phaseResult = .perched
        step.advance(by: 2)
        #expect(host.fakeDragonFlight.startAnewCalls.isEmpty)
    }
}
