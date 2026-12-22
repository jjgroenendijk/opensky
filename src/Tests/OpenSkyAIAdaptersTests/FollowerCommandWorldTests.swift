// The follower command world says favour lines and moves, holds, and releases followers.

import Foundation
import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct FollowerCommandWorldTests {
    private let host = AIHost()
    private let adapter: FollowerCommandWorldAdapter
    private static let follower = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    init() {
        adapter = FollowerCommandWorldAdapter(game: host, stage: nil)
    }

    @Test func aStartedFavourSaysItsLine() {
        host.fakeDialogue.favorLineResult = FormID(0x70)
        adapter.favorStateChanged(Self.follower, isDoingFavor: true)
        adapter.favorStateChanged(Self.follower, isDoingFavor: false)
        #expect(host.fakeDialogue.favorLineCalls.map(\.subtype) == ["SHOW", "FEXT"])
        #expect(host.fakeStoryWorld.sayCalls.map(\.id) == [FormID(0x70), FormID(0x70)])
        #expect(host.fakeFollowerCommands.favorStartedCalls == [Self.follower])
        #expect(host.fakeFollowerCommands.favorEndedCalls == [Self.follower])
    }

    /// Keyed furniture needs the follower to have its `KNAM` keyword and a free marker.
    @Test func aFollowerMayUseKeyedFurnitureOnlyWithTheKeyword() {
        let chair = ReferenceKey.plugin(name: "base.esm", objectID: 0x30)
        #expect(!adapter.followerMayUse(chair, follower: Self.follower), "no seats loaded")
        var seat = FurnitureSeat(
            position: .zero, heading: 0, animationType: 1, keyword: nil, entryPoints: 1
        )
        seat.rules.useKeyword = FormID(0x13794)
        host.fakeAiWorld.furnitureSeatsResult = [seat]
        #expect(!adapter.followerMayUse(chair, follower: Self.follower))
        host.fakeAiWorld.furnitureActorHasKeywordResult = true
        #expect(adapter.followerMayUse(chair, follower: Self.follower))
        host.fakeFurniture.isInUseResult = true
        #expect(!adapter.followerMayUse(chair, follower: Self.follower), "the seat is taken")
    }

    @Test func endingAFavourAnnouncesOnlyWhenAsked() {
        adapter.endFavor(Self.follower, announces: false)
        adapter.endFavor(Self.follower, announces: true)
        #expect(host.fakeDialogue.favorLineCalls.map(\.subtype) == ["FEXT"])
        #expect(host.fakeStoryWorld.sayCalls.isEmpty)
    }

    /// An assault on command is the follower's own crime, not the player's.
    @Test func aCommandedAttackIsTheFollowersAssault() {
        let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x40)
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.startActorCombatResult = true
        host.fakeScripts.bridge = bridge
        let task = FollowerCommandTask(
            action: .attack,
            target: FollowerCommandTarget(key: foe, kind: .actor, position: .zero),
            unlocks: false, crime: .violence
        )
        #expect(adapter.performFollowerTask(task, follower: Self.follower))
        #expect(host.fakeCrime.reportAssaultCalls.map(\.aggressor) == [Self.follower])
    }

    @Test func holdingTheUseKeyEntersCommandMode() {
        host.fakeFollowerCommands.advanceUseKeyResult = .hold(Self.follower)
        adapter.advanceUseKey(by: 1, isDown: true)
        #expect(host.fakeFollowerCommands.favorStartedCalls == [Self.follower])
        host.fakeFollowerCommands.advanceUseKeyResult = .tap(Self.follower)
        adapter.advanceUseKey(by: 1, isDown: false)
        #expect(host.fakeStreamer.residents.activateCalls.isEmpty)
    }

    @Test func theCrosshairStaysNormalUntilCommandModeRuns() {
        let texts = GameSettingTexts<FollowerCommandText>.vanilla
        #expect(adapter.crosshair(for: nil, texts: texts) == nil)
        host.fakeFollowerCommands.isChoosing = true
        host.fakeFollowerCommands.phaseValue = .choosing(follower: Self.follower)
        #expect(adapter.crosshair(for: nil, texts: texts) != nil)
        host.fakeFollowerCommands.isChoosing = false
        #expect(adapter.crosshair(for: nil, texts: texts)?.prompt == nil)
    }

    /// The words of a command show also on a target without a prompt of its own.
    @Test func aCommandGivesATargetWithoutAPromptItsWords() throws {
        let fields = ESMFixture.field("NAME", Data([0x40, 0, 0, 0]))
            + ESMFixture.field("DATA", Data(count: 24))
        let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x40)
        let entry = try RuntimeReferenceEntry(
            key: foe, formID: FormID(0x41), isPersistent: true,
            record: .actor(PlacedActor(record: ESMFixture.parseRecord(
                ESMFixture.record("ACHR", formID: 0x41, data: fields)
            )))
        )
        host.fakeStreamer.referenceEntryFormIDResult = entry
        host.fakeStreamer.referenceEntryKeyResult = entry
        host.fakeAiWorld.packageActorPositionResult = .one
        host.fakeAiWorld.packageActorActivityResult = .free
        host.fakeFollowerCommands.isChoosing = true
        host.fakeFollowerCommands.phaseValue = .choosing(follower: Self.follower)
        var interaction = PlacedInteraction(
            reference: FormID(0x41), base: FormID(0x40), position: .one, name: "Bandit",
            action: .talk, actionLabel: "Talk", sounds: nil
        )
        interaction.hidesPrompt = true
        let texts = GameSettingTexts<FollowerCommandText>.vanilla
        let shown = adapter.crosshair(
            for: InteractionTarget(interaction: interaction, hitPosition: .one, distance: 10),
            texts: texts
        )
        #expect(shown?.target?.interaction.actionLabel == texts[.attack])
        #expect(shown?.target?.interaction.hidesPrompt == false)
    }

    @Test func withoutATargetAPressIsNotTaken() {
        #expect(!adapter.takeActivation())
        #expect(adapter.pickReach == .normal)
    }

    /// Command mode reaches as far as it casts. Telekinesis only casts farther.
    @Test func thePickReachFollowsCommandModeAndTelekinesis() {
        host.fakeActorWorld.actorValueHolderResult = .player
        host.fakeMagic.holdSettingsValue = .vanilla
        let runtime = FakeActorValueRuntimePort()
        runtime.valueResult = 0
        host.fakeActorValues.runtime = runtime
        #expect(adapter.pickReach == .normal)
        runtime.valueResult = 1
        #expect(adapter.pickReach == InteractionReach(cast: 2100, limit: 180))
        #expect(runtime.valueCalls.first?.index == ActorValueIdentity.index(named: "Telekinesis"))
        host.fakeFollowerCommands.isChoosing = true
        host.fakeFollowerCommands.settingsValue = .vanilla
        let pick = FollowerCommandSettings.vanilla.pickDistance
        #expect(adapter.pickReach == InteractionReach(cast: pick, limit: pick))
    }

    @Test func followersMoveStopHoldAndRelease() {
        host.fakeAiWorld.movePackageActorResult = .started
        host.fakeAiWorld.packageActorPositionResult = .one
        #expect(adapter.moveFollower(Self.follower, to: .one) == .started)
        adapter.stopFollower(Self.follower)
        adapter.holdFollower(Self.follower)
        adapter.releaseFollower(Self.follower)
        #expect(adapter.followerCommandPosition(of: Self.follower) == .one)
        #expect(host.fakeAiWorld.stopPackageActorCalls == [Self.follower])
        #expect(host.fakePackages.holdCommandedCalls == [Self.follower])
        #expect(host.fakePackages.releaseCommandedCalls == [Self.follower])
    }

    @Test func withoutDataTheRulesUseTheirDefaults() {
        #expect(adapter.followerMorality(Self.follower) == FollowerCommandRules.lawfulMorality)
        #expect(adapter.followerCommandPlayerPosition == nil)
        _ = adapter.followerCommandSettings
        adapter.doors.bringFollowers(into: FakeCellScenePort())
    }

    /// A load door moves each teammate into the destination and rebuilds that cell, which
    /// an exterior the player returns to needs to draw them.
    @Test func aLoadDoorMovesTeammatesAndRebuildsTheDestination() {
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.bridge = bridge
        let session = FakeGameSessionPort()
        host.gameSession = session
        host.fakeWorldState.sortedDirtyKeysResult = [Self.follower]
        host.fakeWorldState.componentResult = ScriptedReferenceState(
            flags: [ScriptedStateName.playerTeammate: true]
        )
        host.fakeAiWorld.packageActorActivityResult = .free
        host.fakeFollowerCommands.phaseValue = .idle
        host.fakeStreamer.lastDoorArrival = SIMD3(100, 0, 0)
        let scene = FakeCellScenePort()
        let destination = CellSceneLocation.exterior(CellCoordinate(x: 6, y: -2))
        scene.location = destination
        adapter.doors.bringFollowers(into: scene)
        #expect(bridge.relocateKeyToCalls.map(\.key) == [Self.follower])
        let placed = host.fakeWorldState.setCalls.compactMap { call in
            (call.component as? ReferenceTransformOverride).map { ($0.position, call.cell) }
        }
        #expect(placed.map(\.0) == [SIMD3(164, 0, 0)])
        #expect(placed.map(\.1) == [destination])
        let actors = host.fakeStreamer.actors
        #expect(actors.stopActorCalls == [Self.follower])
        #expect(actors.restActorCalls.map(\.transform.position) == [SIMD3(164, 0, 0)])
        #expect(host.fakeStreamer.requestRebuildCalls == [destination])
    }

    @Test func anUnknownTargetCannotBeCommanded() {
        #expect(adapter.commandTarget(Self.follower) == nil)
        #expect(host.fakeStreamer.referenceEntryKeyCalls == [Self.follower])
    }
}
