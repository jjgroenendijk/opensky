// The crime actors and jail parts move, stop, and read actors, and guard each jail step.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyCrime
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyStoryAdapters
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct CrimeActorsJailTests {
    private let host = StoryHost()
    private let adapter: CrimeWorldAdapter
    private static let alive = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let dead = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)
    private static let marker = ReferenceKey.plugin(name: "base.esm", objectID: 0x60)

    init() {
        adapter = CrimeWorldAdapter(game: host)
    }

    @Test func onlyLivingActorsAreObservers() {
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.alive, feet: .zero),
            CombatActorObservation(key: Self.dead, feet: .zero, isDead: true)
        ]
        #expect(adapter.livingActors().map(\.key) == [Self.alive])
        #expect(adapter.actorsDetectingPlayer().isEmpty)
    }

    @Test func deathComesFromTheWorldState() {
        host.fakeWorldState.componentResult = ActorDeathState(isDead: true)
        #expect(adapter.isDead(Self.dead))
        #expect(host.fakeWorldState.componentCalls == [Self.dead])
    }

    @Test func movesStopsAndPackagesReachTheirPorts() {
        host.fakeStreamer.actors.moveActorResult = .started
        #expect(adapter.moveActor(Self.alive, to: .zero) == "started")
        adapter.stopActor(Self.alive)
        adapter.suspendPackage(for: Self.alive)
        adapter.resumePackage(for: Self.alive)
        #expect(host.fakeStreamer.actors.stopActorCalls == [Self.alive])
        #expect(host.fakePackages.suspendCalls == [Self.alive])
        #expect(host.fakePackages.resumeCalls == [Self.alive])
    }

    @Test func dialogueReadsAndBeginsThroughTheMenu() {
        host.fakeDialogueMenu.isOpen = true
        host.fakeDialogue.lastOutcome = "won"
        #expect(adapter.isDialogueOpen)
        #expect(adapter.lastDialogueOutcome == "won")
        adapter.beginDialogue(with: Self.alive)
        #expect(host.fakeDialogueMenu.beginCalls == [Self.alive])
    }

    @Test func withoutASessionTheJailClockIsMissing() {
        #expect(adapter.gameSeconds == nil)
        #expect(adapter.hourOfDay == nil)
        #expect(adapter.playerFeet == nil)
        adapter.passGameTime(days: 3)
        #expect(!adapter.movePlayer(toMarker: Self.marker))
        #expect(host.fakeMenuWorld.movePlayerCalls.isEmpty)
    }

    @Test func aJailMarkerOutsideTheLoadedCellsIsReachedByLoadingItsArea() throws {
        let marker = ReferenceKey.plugin(name: "dragonborn.esm", objectID: 0x60)
        #expect(!adapter.movePlayer(toMarker: marker), "no plugin places it")
        #expect(host.fakeMountWorld.leaveMountForArrestCallCount == 0)
        let id = FormID(0x0400_0060)
        let reference = try PlacedReference(record: ESMFixture.record(
            "REFR", formID: id.rawValue, fields: [
                ("NAME", ESMFixture.u32(0x70)), ("DATA", Data(count: 24))
            ]
        ))
        host.fakeStreamer.pluginPlacementResult = PluginPlacement(
            entry: RuntimeReferenceEntry(
                key: marker, formID: id, isPersistent: true, record: .reference(reference)
            ),
            home: .interior(FormID(0x0400_0061))
        )
        #expect(adapter.movePlayer(toMarker: marker))
        #expect(host.fakeMenuWorld.movePlayerCalls.map(\.target) == [marker])
        #expect(host.fakeMountWorld.leaveMountForArrestCallCount == 1)
    }

    @Test func jailDoorsNeedAPlacedMarker() {
        #expect(!adapter.enterJail(through: Self.marker))
        #expect(!adapter.leaveJail(to: Self.marker))
        #expect(host.fakeStreamer.requestDoorTransitionCalls.isEmpty)
        #expect(adapter.wearJailOutfit(FormID(0x70)).isEmpty)
    }

    /// Each stay gives the clothes again: they are no outfit of the player.
    @Test func everyStayGivesTheJailClothes() throws {
        let tunic: UInt32 = 0x71
        let outfit = FormID(0x70)
        let tunicData = ESMFixture.field("EDID", ESMFixture.zstring("PrisonerTunic"))
            + ESMFixture.field("DATA", InventoryFixture.valueWeightData(value: 1, weight: 1))
        var pieces = Data()
        pieces.appendUInt32(tunic)
        let plugin = ESMFixture.tes4()
            + ESMFixture.topGroup("ARMO", contents: ESMFixture.record(
                "ARMO", formID: tunic, data: tunicData
            ))
            + ESMFixture.topGroup("OTFT", contents: ESMFixture.record(
                "OTFT", formID: outfit.rawValue, data: ESMFixture.field("INAM", pieces)
            ))
        let inventory = FakeInventoryRuntimePort()
        inventory.baselinesValue = try InventoryBaselineResolver.build(
            from: ESMFile(data: plugin)
        )
        inventory.rollResult = LeveledListRoller().roll(forActor: FormID(0x7))
        inventory.addResult = .empty
        let runtime = FakeWorldItemRuntimePort()
        runtime.inventory = inventory
        host.fakeInventory.runtime = runtime
        for _ in 0 ..< 2 {
            #expect(adapter.wearJailOutfit(outfit) == [FormID(tunic)])
        }
        #expect(inventory.addCalls.map(\.count) == [1, 1])
        #expect(host.fakeInventoryWorld.equipItemCalls.map(\.item) == [
            FormID(tunic), FormID(tunic)
        ])
        #expect(host.fakeInventoryWorld.setOutfitCalls.isEmpty)
    }

    @Test func jailProgressAndLockpicksComeFromTheirPorts() {
        host.fakeProgression.loseJailProgressResult = [1, 2]
        #expect(adapter.loseJailProgress(ofSkills: 4) == 2)
        #expect(host.fakeProgression.loseJailProgressCalls == [4])
        #expect(adapter.lockpickItem == nil)
        host.fakeInventory.scriptItems.questItems = [FormID(0x71)]
        #expect(adapter.questItems == [FormID(0x71)])
    }

    @Test func fightsFlightsAndMarksReachTheirPorts() {
        #expect(adapter.playerCombatTargets().isEmpty)
        let loop = FakeCombatLoopRuntimePort()
        loop.combatTargetsResult = [Self.dead, Self.alive]
        host.fakeCombat.loop = loop
        #expect(adapter.playerCombatTargets() == [Self.alive, Self.dead])
        adapter.startFlight(of: Self.alive, from: .player)
        #expect(host.fakePackages.startFlightCalls.map(\.actor) == [Self.alive])
        #expect(!adapter.isAmmunition(FormID(0x90)), "no item records")
        #expect(!adapter.isAttackedOnSight(Self.alive))
        var state = ScriptedReferenceState()
        state.setFlag(ScriptedStateName.attackedOnSight, true)
        host.fakeWorldState.componentResult = state
        #expect(adapter.isAttackedOnSight(Self.alive))
    }
}
