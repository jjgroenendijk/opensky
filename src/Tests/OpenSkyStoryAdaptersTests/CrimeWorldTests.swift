// The crime world runs crime commands and reads cells, items, and names from the ports.

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyCrime
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyStoryAdapters
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct CrimeWorldTests {
    private let host = StoryHost()
    private let adapter: CrimeWorldAdapter
    private static let faction = ReferenceKey.plugin(name: "base.esm", objectID: 0x30)
    private static let guardKey = ReferenceKey.plugin(name: "base.esm", objectID: 0x31)
    private static let cell = CellSceneLocation.interior(FormID(0x50))

    init() {
        adapter = CrimeWorldAdapter(game: host)
    }

    @Test func anEnemyMarkReachesTheScriptState() {
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.bridge = bridge
        adapter.run([.setPlayerEnemy(true, of: Self.faction)])
        #expect(bridge.setPlayerEnemyCalls.map(\.faction) == [Self.faction])
        #expect(bridge.setPlayerEnemyCalls.map(\.isEnemy) == [true])
    }

    @Test func aKillMoveIsReadFromTheCombat() {
        #expect(!adapter.isInKillMove(Self.guardKey))
        host.fakeCombat.isInKillMoveResult = true
        #expect(adapter.isInKillMove(Self.guardKey))
    }

    @Test func noticesStatsAndPickpocketsReachTheirPorts() {
        adapter.run([
            .showNotice("Caught"),
            .incrementStat("Bounties", by: 2),
            .settlePickpocketCatches(Self.faction, forgotten: true),
            .sayTopic("TRES", by: Self.guardKey),
            .stoleFromFaction(Self.faction, value: 10, witnessed: false)
        ])
        #expect(host.fakeHud.showNotificationCalls == ["Caught"])
        #expect(host.fakeWorldState.incrementMiscStatCalls.map(\.name) == ["Bounties"])
        #expect(host.fakeWorldState.incrementMiscStatCalls.map(\.amount) == [2])
        #expect(host.fakeInventoryWorld.settlePickpocketCatchesCalls
            .map(\.faction) == [Self.faction])
        #expect(host.fakeStoryWorld.sayTopicCalls.map(\.speaker) == [Self.guardKey])
        #expect(host.fakeStoryWorld.sayTopicCalls.map(\.lookAt) == [.player])
    }

    @Test func theStealthMeterLeavesOutTheFlaggedAndThePlayersCommanded() {
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.bridge = bridge
        #expect(!adapter.isOffStealthMeter(Self.guardKey))
        host.fakeMagic.commanded = [CommandedActor(
            actor: Self.guardKey, caster: .player, kind: .summoned, holder: .player, sequence: 1
        )]
        #expect(adapter.isOffStealthMeter(Self.guardKey))
        #expect(adapter.witnesses().isOffStealthMeter(Self.guardKey))
        host.fakeMagic.commanded = []
        bridge.isOffStealthMeterResult = true
        #expect(adapter.isOffStealthMeter(Self.guardKey))
    }

    /// `EnableAI(false)` silences a witness, whoever it likes.
    @Test func theFavourTermsReadTheWitness() {
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.actorFlagsResult = .unique
        bridge.relationshipRankResult = .some(.some(2))
        bridge.scriptedStateResult = ScriptedReferenceState(
            flags: [ScriptedStateName.aiDisabled: true]
        )
        host.fakeScripts.bridge = bridge
        var terms = CrimeFavourTerms(
            witnessIsUnique: true, rank: 2, speech: 0, targetFavourCost: 0
        )
        terms.witnessHasAI = false
        #expect(adapter.crimeFavourTerms(of: Self.guardKey, target: nil) == terms)
    }

    @Test func alarmAndFollowerReadsReachTheirPorts() {
        host.fakeActorWorld.isInCombatResult = true
        #expect(adapter.isInCombat(Self.guardKey))
        #expect(adapter.alarmReaction(of: Self.guardKey, toward: .player) == nil)
        #expect(adapter.playerFollowers().isEmpty)
        #expect(!adapter.parkFollower(Self.guardKey, at: Self.faction))
        #expect(adapter.distance(of: Self.guardKey, toMarker: Self.faction) == nil)
        #expect(adapter.crimeFavourTerms(of: Self.guardKey, target: nil) == nil)
        adapter.releaseFollower(Self.guardKey)
        #expect(host.fakePackages.resumeCalls == [Self.guardKey])
        #expect(!adapter.giveBack(FormID(0x10), count: 1, to: Self.guardKey))
        #expect(adapter.encounterZoneLink(of: Self.guardKey) == nil)
    }

    @Test func aGuardInCombatOrHeldByAScriptTakesNoCrime() {
        host.fakeWorldState.componentResult = ScriptedReferenceState()
        #expect(adapter.canTakeCrime(Self.guardKey))
        host.fakeWorldState.componentResult = ScriptedReferenceState(
            flags: [ScriptedStateName.unconscious: true]
        )
        #expect(!adapter.canTakeCrime(Self.guardKey))
        host.fakeWorldState.componentResult = ScriptedReferenceState(
            flags: [ScriptedStateName.restrained: true]
        )
        #expect(!adapter.canTakeCrime(Self.guardKey))
        host.fakeWorldState.componentResult = ScriptedReferenceState()
        host.fakeActorWorld.isInCombatResult = true
        #expect(!adapter.canTakeCrime(Self.guardKey))
    }

    @Test func onlyAnInterruptibleSceneLetsItsGuardTakeACrime() throws {
        host.fakeWorldState.componentResult = ScriptedReferenceState()
        for (flags, takes) in [(UInt32(0x10), true), (UInt32(0), false)] {
            let record = try Scene(record: ESMFixture.record(
                "SCEN", formID: 0x70, fields: [("FNAM", ESMFixture.u32(flags))]
            ))
            host.fakeScenes.sceneResult = FormID(0x70)
            host.fakeScenes.catalogValue = SceneCatalog(scenes: [
                CatalogScene(formID: FormID(0x70), key: Self.faction, scene: record)
            ])
            #expect(adapter.canTakeCrime(Self.guardKey) == takes)
        }
    }

    @Test func aRaisedStatOnlyGrows() {
        host.fakeWorldState.miscStatsValue = MiscStatsState(values: ["Days Jailed": 2])
        adapter.run([.raiseStat("Days Jailed", to: 5), .raiseStat("Days Jailed", to: 1)])
        #expect(host.fakeWorldState.incrementMiscStatCalls.map(\.amount) == [3])
    }

    @Test func aSetStatFollowsTheValueDown() {
        host.fakeWorldState.miscStatsValue = MiscStatsState(values: ["Whiterun Bounty": 7])
        adapter.run([.setStat("Whiterun Bounty", to: 2)])
        #expect(host.fakeWorldState.incrementMiscStatCalls.map(\.amount) == [-5])
    }

    @Test func cellsWithoutAResidentSceneHaveNoOwnerOrLink() {
        host.fakeStreamer.currentCellLocation = Self.cell
        #expect(adapter.currentCellLocation == Self.cell)
        #expect(adapter.cellOwnership(at: Self.cell) == nil)
        #expect(adapter.cellTrespassFlags(at: Self.cell) == CellTrespassFlags())
        #expect(adapter.cellLocationLink(at: Self.cell) == nil)
        #expect(adapter.encounterZoneLink(of: Self.guardKey) == nil)
        #expect(host.fakeStreamer.residents.residentSceneCalls == [Self.cell, Self.cell, Self.cell])
        #expect(adapter.references != nil)
    }

    /// An exterior cell's record and zone come from its loaded scene.
    @Test func aResidentSceneNamesItsRecordAndZone() {
        #expect(adapter.cellRecord(at: Self.cell) == nil)
        #expect(adapter.cellZoneLink(at: Self.cell) == nil)
        let scene = FakeCellScenePort()
        scene.referenceCell = ReferenceCell(cell: FormID(0x51), worldspace: FormID(0x3C))
        scene.encounterZone = FormID(0x60)
        scene.ownerPluginName = "base.esm"
        host.fakeStreamer.residents.residentSceneResult = scene
        #expect(adapter.cellRecord(at: Self.cell) == FormID(0x51))
        #expect(adapter.cellZoneLink(at: Self.cell)?.link == FormID(0x60))
        #expect(adapter.cellZoneLink(at: Self.cell)?.plugin == "base.esm")
    }

    @Test(arguments: [
        (InteractionAction.open, true), (.use, true), (.activate, true), (.take, false)
    ])
    func aDoorAnActivatorAndFurnitureTakeOnlyTheirOwnOwner(
        action: InteractionAction, expected: Bool
    ) throws {
        #expect(!adapter.takesOnlyOwnOwner(Self.faction))
        let id = FormID(0x30)
        let reference = try PlacedReference(record: ESMFixture.record(
            "REFR", formID: id.rawValue, fields: [
                ("NAME", ESMFixture.u32(0x70)), ("DATA", Data(count: 24))
            ]
        ))
        host.fakeStreamer.referenceEntryKeyResult = RuntimeReferenceEntry(
            key: Self.faction, formID: id, isPersistent: false, record: .reference(reference)
        )
        host.fakeStreamer.cellLocationResult = Self.cell
        let scene = FakeCellScenePort()
        scene.interactions = [id: PlacedInteraction(
            reference: id, base: FormID(0x70), position: .zero, name: "Thing",
            action: action, actionLabel: "Use", sounds: nil, lock: nil
        )]
        host.fakeStreamer.residents.residentSceneResult = scene
        #expect(adapter.takesOnlyOwnOwner(Self.faction) == expected)
        scene.encounterZone = FormID(0x60)
        scene.ownerPluginName = "base.esm"
        #expect(adapter.encounterZoneLink(of: Self.faction)?.link == FormID(0x60))
    }

    @Test func aScriptCanMakeAnActorUnconscious() {
        host.fakeWorldState.componentResult = ScriptedReferenceState()
        #expect(!adapter.isUnconscious(Self.guardKey))
        host.fakeWorldState.componentResult = ScriptedReferenceState(
            flags: [ScriptedStateName.unconscious: true]
        )
        #expect(adapter.isUnconscious(Self.guardKey))
    }

    @Test func aTeammateCarriesTheScriptsMark() {
        host.fakeWorldState.componentResult = ScriptedReferenceState()
        #expect(!adapter.isPlayerTeammate(Self.guardKey))
        host.fakeWorldState.componentResult = ScriptedReferenceState(
            flags: [ScriptedStateName.playerTeammate: true]
        )
        #expect(adapter.isPlayerTeammate(Self.guardKey))
    }

    @Test func itemsAndNamesComeFromTheirPorts() {
        host.fakeDialogueWorld.speakerLabelResult = "Guard"
        host.fakeInventory.readoutResult = []
        #expect(adapter.actorName(Self.guardKey) == "Guard")
        #expect(host.fakeDialogueWorld.speakerLabelCalls == [Self.guardKey])
        #expect(adapter.itemValue(of: FormID(0x40)) == 0)
        #expect(adapter.inventory == nil)
        #expect(adapter.crosshairInteraction == nil)
        #expect(adapter.stolenPlayerStacks().isEmpty)
        #expect(adapter.vendor(faction: Self.faction) == nil)
        #expect(adapter.vendor(of: Self.guardKey) == nil)
        #expect(adapter.targetOwnership() == nil)
        #expect(host.fakeInventory.itemPanels.targetOwnershipCallCount == 1)
    }

    @Test func witnessesNeedASession() {
        _ = adapter.witnesses()
        #expect(host.gameSession == nil)
    }

    @Test func factionCallsReachTheFactionPort() {
        host.fakeFactions.joinResult = true
        host.fakeFactions.leaveResult = true
        #expect(!adapter.hasFactionData)
        #expect(adapter.factionMemberships(of: Self.guardKey) == nil)
        #expect(adapter.socialProfile(of: Self.guardKey) == nil)
        #expect(adapter.joinFaction(Self.faction, actor: Self.guardKey, rank: 2))
        #expect(adapter.leaveFaction(Self.faction, actor: Self.guardKey))
        #expect(host.fakeFactions.membershipsCalls == [Self.guardKey])
        #expect(host.fakeFactions.joinCalls.map(\.rank) == [2])
        #expect(host.fakeFactions.leaveCalls.map(\.faction) == [Self.faction])
    }
}
