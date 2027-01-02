// Each native the Script adapters fill reaches the session port that owns its answer.

import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRuntimeState
@testable import OpenSkyScriptAdapters
import OpenSkyScripting
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct ScriptNativesTests {
    private let host = ScriptHost()
    private let bridge = PapyrusWorldStateBridge(worldState: WorldStateStore())
    private var adapter: ScriptWorldAdapter {
        ScriptWorldAdapter(game: host, stage: nil)
    }

    private static let actor = ReferenceKey.generated(3)

    @Test func actorNativesAnswerFromTheirPorts() {
        host.fakeRuntimeStateWorld.conditionDataResult = .empty
        host.fakePerception.perceptionResolutionResult = PerceptionFixture.nobodyDetects
        host.fakeAIWorld.scriptLightLevelResult = 25
        host.fakePackages.templateResult = FormID(0x50)
        adapter.actorBindings.fillActorNatives(bridge: bridge)
        bridge.natives.crime.noteAttackSeen?(Self.actor)
        let natives = bridge.natives.actor
        #expect(natives.actorValueRuntime?() == nil)
        #expect(natives.ragdollRuntime?() == nil)
        #expect(natives.combatRuntime?() == nil)
        natives.endAlert?(Self.actor)
        #expect(host.fakeCrime.endAlertCalls == [Self.actor])
        natives.forgetSeenCrimes?(Self.actor)
        #expect(host.fakeCrime.forgetSeenCrimesCalls == [Self.actor])
        natives.stopPlayerRest?()
        #expect(host.fakeSleepWait.stopRestCallCount == 1)
        natives.forgetCrimes?(Self.actor)
        #expect(host.fakeCrime.forgetCrimesCalls == [Self.actor])
        #expect(natives.weaponDrawState?(Self.actor) == nil)
        #expect(natives.weaponDrawState?(.player) == nil)
        _ = bridge.natives.session.conditionData?()
        _ = bridge.natives.perception.detection?()
        #expect(bridge.natives.session.currentPackage?(Self.actor) == nil)
        #expect(bridge.natives.session.packageTemplate?(FormID(0x40)) == FormID(0x50))
        #expect(bridge.natives.perception.lightLevel?(.player) == 25)
        #expect(bridge.natives.perception.livePosition?(.player) == nil)
        #expect(bridge.natives.perception.livePosition?(Self.actor) == nil)
        let live = ReferenceTransformOverride(position: .one)
        host.fakeStreamer.actors.npcTransformResult = live
        #expect(bridge.natives.perception.liveTransform?(Self.actor) == live)
        #expect(host.fakeRuntimeStateWorld.conditionDataCallCount == 1)
        #expect(host.fakePerception.perceptionResolutionCallCount == 1)
        #expect(host.fakeActorWorld.combatActorCalls == [Self.actor])
    }

    @Test func perkNativesChangePerksAndSkills() {
        host.fakeFactionWorld.papyrusNativesResult = PapyrusFactionNatives()
        host.fakeActorWorld.actorValueHolderResult = .player
        host.fakePerks.addResult = true
        host.fakeProgression.incrementSkillResult = true
        host.fakeProgression.modifyPerkPointsResult = 2
        adapter.perkBindings.fillPerkNatives(bridge: bridge)
        let natives = bridge.natives.progression
        #expect(natives.mutatePerks?(.add, Self.actor, .player) == true)
        #expect(natives.mutatePerks?(.remove, Self.actor, .player) == false)
        #expect(natives.perkOwnership?(Self.actor) == nil)
        #expect(natives.advanceSkill?(.increment, 10, 1) == true)
        #expect(natives.modifyPerkPoints?(0) == 2)
        #expect(bridge.natives.crime.crimeReporter?() == nil)
        #expect(bridge.natives.crime.scriptAlarms?() == nil)
        #expect(bridge.natives.crime.showBarterMenu?(Self.actor) == nil)
        #expect(host.fakePerks.addCalls.count == 1)
        #expect(host.fakePerks.removeCalls.count == 1)
        #expect(host.fakeProgression.incrementSkillCalls == [10])
    }

    @Test func playerNativesReachMountSneakAndHUD() {
        host.fakeMountWorld.dismountResult = true
        adapter.fillPlayerNatives(bridge: bridge)
        #expect(bridge.natives.session.leveledEdits?() == nil)
        #expect(bridge.natives.player.dismount?(.player) == true)
        bridge.natives.player.togglePlayerSneaking?()
        bridge.natives.player.toggleMenus?()
        _ = bridge.natives.player.playersLastMount?()
        #expect(bridge.natives.player.isViewLocked?() == false)
        #expect(host.fakePlayer.isSneaking)
        #expect(host.fakeMountWorld.dismountCalls == [.player])
    }

    @Test func skyNativesNeedASession() {
        adapter.skyBindings.fillSky(bridge: bridge)
        #expect(bridge.natives.session.towardSun?() == nil)
        #expect(bridge.natives.session.playerView?() == nil)
        #expect(bridge.natives.session.skyMode?() == ScriptSkyBindingsAdapter.SkyMode.full)
        host.fakeStreamer.isInterior = true
        #expect(bridge.natives.session.skyMode?() == ScriptSkyBindingsAdapter.SkyMode.interior)
    }

    /// Without a session the clocks give nothing, and real time counts only the launch.
    @Test func sessionNativesReadTheHostsSession() {
        adapter.playerNatives.fillSessionNatives(bridge: bridge, placedRecords: nil)
        #expect(bridge.natives.session.clockSource?() == nil)
        #expect((bridge.natives.session.realTimeSource?() ?? -1) >= 0)
        #expect(bridge.natives.session.itemScripts?(Self.actor).isEmpty == true)
        #expect(bridge.natives.session.itemScripts?(Self.actor).isEmpty == true)
    }

    @Test func anActorSeesThroughPerception() {
        host.fakePerception.perceptionResolutionResult = PerceptionFixture.nobodyDetects
        ScriptLineOfSightNatives(nodes: adapter.nodeBindings).fill(bridge: bridge)
        #expect(bridge.natives.perception.lookAtTarget?(Self.actor, .player) == .unavailable)
        #expect(bridge.natives.perception.lookAtTarget?(.player, Self.actor) == .unavailable)
    }

    @Test func fogMassAndPosesNeedTheirWorlds() {
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        adapter.actorBindings.fillActorNatives(bridge: bridge)
        let natives = bridge.natives.session
        #expect(natives.cellFog?(FormID(0x20), .power(2)) == false)
        #expect(natives.havokMass?(Self.actor) == nil)
        natives.publishTranslationPoses?([:])
        adapter.nodeBindings.answerPathWaits()
        #expect(host.fakeStreamer.referenceEntryKeyCalls.isEmpty)
    }

    /// The player is left out, and so is an actor whose cell is not loaded.
    @Test func eachActorIsInTheLocationOfItsCell() {
        #expect(adapter.actorLocations().isEmpty)
        let location = ResolvedFormID(plugin: "base.esm", objectID: 0x60)
        host.fakeRuntimeStateWorld.locationResult = location
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: .player, feet: .zero),
            CombatActorObservation(key: Self.actor, feet: SIMD3(5000, 100, 0))
        ]
        host.fakeStreamer.currentCellLocation = .exterior(CellCoordinate(x: 0, y: 0))
        #expect(adapter.actorLocations().isEmpty)
        let scene = FakeCellScenePort()
        scene.locationKey = CellLocationKey(
            location: nil, locationLink: nil, ownerPluginName: nil, worldspace: nil
        )
        host.fakeStreamer.residents.residentSceneResult = scene
        #expect(adapter.actorLocations() == [Self.actor: location])
        #expect(host.fakeStreamer.residents.residentSceneCalls.last
            == .exterior(CellCoordinate(x: 1, y: 0)))
        host.fakeStreamer.currentCellLocation = .interior(FormID(0x51))
        #expect(adapter.actorLocations().count == 1)
        #expect(host.fakeStreamer.residents.residentSceneCalls.last == .interior(FormID(0x51)))
    }
}

extension ScriptNativesTests {
    /// A load places the player too, and that is no move.
    @Test func thePlacementsOfALoadDoNotCount() {
        #expect(adapter.playerPlacements == 0)
        let session = FakeGameSessionPort()
        session.playerPlacements = 5
        session.loadPlacements = 2
        host.gameSession = session
        #expect(adapter.playerPlacements == 3)
    }

    @Test func aCellAsksTheSessionForItsLocation() throws {
        let cell = CellSceneLocation.interior(FormID(0x1000))
        #expect(adapter.location(ofCell: cell, worldspace: nil) == nil)
        let plugin = try ESMFile(data: CellSceneFixture().doorPairPlugin())
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", plugin)])
        )
        let town = ResolvedFormID(plugin: "Skyrim.esm", objectID: 0x30)
        host.fakeRuntimeStateWorld.locationResult = town
        #expect(adapter.location(ofCell: cell, worldspace: nil) == .some(town))
    }
}
