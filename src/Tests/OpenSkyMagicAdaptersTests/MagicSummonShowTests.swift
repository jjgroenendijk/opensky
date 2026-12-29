// How a summon comes and goes through the session's ports, and what a save keeps of it
// (docs/skyrim/magic/archetypes.md#the-start-of-a-summon).

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagic
import OpenSkyMagicAdapters
import OpenSkyMagicInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct MagicSummonShowTests {
    private static let creature = ReferenceKey.generated(9)
    private static let plugin = "base.esm"

    private let host = MagicHost()
    private let world: any MagicWorld

    init() throws {
        let file = try ESMFixture.plugin(records: [
            ESMFixture.record("ARTO", formID: 0x50, data: Data())
        ])
        host.fakeEffects.recordsValue = EffectRecordStore(plugins: [(Self.plugin, file)])
        host.fakeEffectsWorld.effects = host.fakeEffects
        world = MagicWorldAdapter(game: host)
    }

    /// Reads back the state that the adapter wrote last.
    private func reload(_ holder: ReferenceKey) throws {
        let written = try #require(host.fakeWorldState.setCalls.last)
        host.fakeWorldState.componentResult = written.component as? ScriptedReferenceState
        host.fakeWorldState.sortedDirtyKeysResult = [holder]
    }

    @Test func aPortalIsAnEffectAtThePlace() {
        host.fakeEffects.attachResult = 7
        let art = SummonPortalArt(art: FormID(0x50), plugin: Self.plugin)
        #expect(world.openSummonPortal(art, at: .one) == 7)
        host.fakeEffects.hasSentResult = true
        #expect(world.summonPortalEvents(7)
            == SummonPortalEvents(placesActor: true, hasEnded: true))
        #expect(host.fakeEffects.hasSentCalls.map(\.event) == ["PlaceActor", "EndAnim"])
        world.skipSummonPortal(7, by: 2)
        world.closeSummonPortal(7)
        #expect(host.fakeEffects.skipCalls.map(\.seconds) == [2])
        #expect(host.fakeEffects.endEffectCalls == [7])
    }

    @Test func aSaveKeepsAnOpenPortal() throws {
        let portal = KeptSummonPortal(holder: .player, sequence: 12, spot: SIMD3(1, 2, 3))
        #expect(world.savedPortals().isEmpty)
        world.keepPortal(portal, isOpen: true)
        try reload(.player)
        #expect(world.savedPortals() == [portal])
        world.keepPortal(portal, isOpen: false)
        try reload(.player)
        #expect(world.savedPortals().isEmpty)
    }

    /// A sequence number is too large for one stored value, so two hold it.
    @Test func aSaveKeepsTheBondOfACreature() throws {
        let bond = CommandedActor(
            actor: Self.creature, caster: .player, kind: .reanimated, holder: .player,
            sequence: (3 << 24) + 5
        )
        world.keepBond(bond)
        try reload(Self.creature)
        #expect(world.savedBonds() == [bond])
        let loop = FakeCombatLoopRuntimePort()
        host.fakeCombat.loop = loop
        world.rejoin(bond)
        #expect(loop.commandCalls.map(\.isRaised) == [true])
        world.releaseCommandedActor(bond)
        try reload(Self.creature)
        #expect(world.savedBonds().isEmpty)
    }

    @Test func theArrivalClipWaitsForTheGraph() {
        host.fakeActorGraphs.isStartingResult = true
        #expect(world.startSummonClip(of: Self.creature) == nil)
        host.fakeActorGraphs.isStartingResult = false
        host.fakeActorGraphs.raiseResult = true
        host.fakeActorGraphs.handledResult = true
        #expect(world.startSummonClip(of: Self.creature) == true)
        #expect(world.tookSummonClip(Self.creature) == true)
        #expect(host.fakeActorGraphs.raiseCalls.map(\.event) == ["summonStart"])
    }

    @Test func aSummonThatIsNotLoadedDoesNotDie() {
        #expect(!world.endSummon(Self.creature))
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.creature, feet: .zero
        )
        #expect(world.endSummon(Self.creature))
    }

    @Test func theSpotOfASummonNeedsACaster() {
        #expect(world.summonSpot(FormID(0x30), at: .point(.one), for: Self.creature) == nil)
    }
}
