// The actor graph, animation event, idle, and object animation worlds forward to their ports.

import Foundation
import OpenSkyActorAdapters
@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyConditions
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct ActorGraphIdleTests {
    private let host = ActorHost()
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    @Test func graphReadsGoThroughTheGraphPort() {
        let graphs = ActorGraphWorldAdapter(game: host, stage: nil)
        host.fakeActorGraphs.variableResolutionResult = .empty
        _ = graphs.graphVariableResolution()
        graphs.animationWaitFinished(token: 4, fired: true)
        #expect(host.fakeActorGraphs.variableResolutionCalls.count == 1)
        #expect(host.fakeObjectAnimationWorld.answerWaitCalls.map(\.token) == [4])
        #expect(graphs.actorGraphViewer == nil)
        // An actor that is not placed has no base whose embedded weapons could be pruned.
        graphs.actorLoadedWithoutGraph(Self.actor) { _ in false }
        #expect(host.fakeInventory.runtime == nil)
    }

    /// A placed object answers from its own graph, and a name that is not placed has none.
    @Test func anObjectAnswersGraphVariablesFromItsOwnGraph() throws {
        let graphs = ActorGraphWorldAdapter(game: host, stage: nil)
        host.fakeActorGraphs.variableResolutionResult = .empty
        let resolution = graphs.graphVariableResolution()
        let objects = host.fakeObjectBehaviors
        host.fakeObjectAnimationWorld.objects = objects
        objects.variableResult = .real(2.5)
        #expect(resolution.float("fOpen", of: Self.actor) == 0)
        #expect(objects.variableCalls.isEmpty)
        host.fakeStreamer.referenceEntryKeyResult = try FakeRuntimeStateWorld
            .referenceEntry(objectID: 0x20)
        #expect(resolution.float("fOpen", of: Self.actor) == 2.5)
        objects.variableResult = .int(3)
        #expect(resolution.int("iState", of: Self.actor) == 3)
        #expect(objects.variableCalls.map(\.reference) == [0x20, 0x20])
    }

    @Test func thePlayersGraphFollowsTheView() {
        let session = FakeGameSessionPort()
        let bridge = FakeLocomotionBridgePort()
        session.locomotion = bridge
        let body = BehaviorFixture.instance(root: nil, table: BehaviorObjectTable())
        let arms = BehaviorFixture.instance(root: nil, table: BehaviorObjectTable())
        bridge.graph = body
        session.movementModeValue = .walk
        #expect(session.viewedPlayerGraph === body, "no arms yet")
        bridge.firstPersonGraph = arms
        #expect(session.viewedPlayerGraph === arms)
        session.movementModeValue = .thirdPerson
        #expect(session.viewedPlayerGraph === body)
    }

    /// No combat actor means no graph candidate; root motion moves a standing actor.
    @Test func graphCandidatesAndRootMotionUseTheWorld() {
        let graphs = ActorGraphWorldAdapter(game: host, stage: nil)
        #expect(graphs.actorGraphCandidates().isEmpty)
        host.fakeDragonFlight.phaseResult = .grounded
        let idles = FakeIdlePort.standing()
        idles.furnitureResolutionValue = FurnitureConditionResolution(uses: [:], isAvailable: true)
        host.fakeIdleWorld.idles = idles
        graphs.applyRootMotion(
            ActorRootMotionStep(displacement: SIMD2(1, 0), headingTurn: 0), to: Self.actor
        )
        #expect(host.fakeStreamer.actors.moveStandingActorCalls.count == 1)
    }

    @Test func theObjectEventsOfAGraphReachTheIdles() {
        let idles = FakeIdlePort.standing()
        host.fakeIdleWorld.idles = idles
        ActorGraphWorldAdapter(game: host, stage: nil)
            .actorGraphSentObjectEvents(["AnimObjLoad.TestAxe"], from: Self.actor)
        #expect(idles.hearObjectEventsCalls.map(\.events) == [["AnimObjLoad.TestAxe"]])
        #expect(idles.hearObjectEventsCalls.map(\.actor) == [Self.actor])
    }

    @Test func onlyAPlacedActorGetsProps() throws {
        let idles = IdleWorldAdapter(game: host, stage: nil)
        let axe = ActorPropAttachment(modelPath: "testaxe.nif", bone: "Hand")
        idles.setProps([axe], on: Self.actor)
        #expect(host.fakeStreamer.setActorPropsCalls.isEmpty)
        host.fakeStreamer.referenceEntryKeyResult = try PackageRuntimeFixture
            .residentActor(0x20, base: 0x700)
        idles.setProps([axe], on: Self.actor)
        #expect(host.fakeStreamer.setActorPropsCalls.map(\.props) == [[axe]])
        #expect(host.fakeStreamer.setActorPropsCalls.map(\.actor) == [FormID(0x20)])
    }

    @Test func animationEventsReachCameraHeadAndEffectGraphs() {
        let events = AnimationEventWorldAdapter(game: host, stage: nil)
        events.shakeCamera(from: .one, strength: 2)
        events.setHeadTracking(true, for: Self.actor)
        events.sendEffectGraphEvent("FootLeft", from: Self.actor)
        events.sendScriptAnimationEvent("Hit", from: Self.actor)
        #expect(host.fakeCinematicCamera.startShakeCalls.map(\.strength) == [2])
        #expect(host.fakeHeadTracking.setHeadTrackingCalls.map(\.actor) == [Self.actor])
        #expect(host.fakeEffectGraphs.deliverCalls.map(\.event) == ["FootLeft"])
        #expect(events.playAnimationSound(
            editorID: "NPCFoot", source: Self.actor, node: nil, at: .zero
        ))
        events.stopAnimationSound(editorID: "NPCFoot", source: Self.actor)
        events.releaseAnimationSound(editorID: "NPCFoot", source: Self.actor)
        #expect(!events.playSoundType(2, source: Self.actor, at: .zero), "no sound director")
        events.endAnimationSounds(source: Self.actor)
    }

    /// The events of an actor that uses a furniture reach that furniture's own graph, as the
    /// Helgen tower wall hears the perched dragon's `Open`. An actor with no use reaches none.
    @Test func anActorsEventsReachTheGraphOfTheFurnitureItUses() throws {
        let events = AnimationEventWorldAdapter(game: host, stage: nil)
        let idles = FakeIdlePort.standing()
        host.fakeIdleWorld.idles = idles
        let perch = ReferenceKey.plugin(name: "base.esm", objectID: 0x6CF54)
        let use = FurnitureUse(sitState: .sitting, animationType: 0, entry: 0, furniture: perch)
        idles.furnitureResolution = FurnitureConditionResolution(
            uses: [Self.actor: use], isAvailable: true
        )
        let record = try PlacedReference(record: ESMFixture.parseRecord(ESMFixture.record(
            "REFR", formID: 0x6CF54,
            data: ESMFixture.field("NAME", Data(count: 4))
                + ESMFixture.field("DATA", Data(count: 24))
        )))
        host.fakeStreamer.referenceEntryKeyResult = RuntimeReferenceEntry(
            key: perch, formID: FormID(0x6CF54), isPersistent: false, record: .reference(record)
        )
        events.sendFurnitureGraphEvent("Open", from: Self.actor)
        idles.furnitureResolution = FurnitureConditionResolution(isAvailable: true)
        events.sendFurnitureGraphEvent("Reset", from: Self.actor)
        #expect(host.fakeObjectBehaviors.sendCalls.map(\.event) == ["Open"])
        #expect(host.fakeObjectBehaviors.sendCalls.map(\.reference) == [0x6CF54])
    }

    /// A draw plays NAM9; a swing starts the NAM7 loop with TNAM; the end of the attack
    /// stops the loop. No session means no sound.
    @Test func weaponEventsPlayTheHeldWeaponsSounds() throws {
        let events = AnimationEventWorldAdapter(game: host, stage: nil)
        #expect(!events.playWeaponSound(.draw, source: Self.actor, at: .zero))
        let sword = FormID(0x300)
        let file = try ESMFixture.plugin(records: [ESMFixture.record(
            "WEAP", formID: sword.rawValue,
            data: ESMFixture.field("DATA", InventoryFixture.weaponData(
                value: 10, weight: 5, damage: 7
            )) + InventoryFixture.formIDField("NAM9", 0x61)
                + InventoryFixture.formIDField("NAM7", 0x64)
                + InventoryFixture.formIDField("TNAM", 0x63)
        )])
        host.fakeCombat.items = ItemDefinitionStore(file: file)
        host.fakeInventory.scriptItems.scriptEquippedWeaponResult = .some(sword)
        let session = FakeGameSessionPort()
        let director = FakeWorldAudioSoundDirectorPort()
        director.playSoundResult = true
        session.soundDirector = director
        host.gameSession = session
        #expect(events.playWeaponSound(.draw, source: Self.actor, at: .zero))
        #expect(events.playWeaponSound(.swing(leftHand: false), source: Self.actor, at: .zero))
        #expect(events.playWeaponSound(.attackEnd, source: Self.actor, at: .zero))
        #expect(!events.playWeaponSound(.sheathe, source: Self.actor, at: .zero))
        #expect(director.playSoundCalls.map(\.formID) == [FormID(0x61), FormID(0x64), FormID(0x63)])
        #expect(director.stopSoundCalls.map(\.formID) == [FormID(0x64)])
    }

    @Test func theClothWorldFindsNoCapeWithoutAScene() {
        let cloth = ClothWorldAdapter(game: host, stage: nil, isEnabled: false)
        #expect(cloth.clothPlaybacks.isEmpty)
        cloth.coordinator.tick(deltaTime: 0.016)
        #expect(!cloth.coordinator.readout.isEnabled)
        #expect(cloth.coordinator.readout.capes.isEmpty)
    }

    @Test func idleCallsReachVehiclesAndTheStreamer() throws {
        let idles = IdleWorldAdapter(game: host, stage: nil)
        host.fakeStreamer.actors.moveActorResult = .started
        host.fakeWorldState.nextJournalSequence = 7
        idles.idleAnimationEvent("SitDown", on: Self.actor)
        #expect(idles.walkActor(Self.actor, to: .one, heading: .pi / 2, within: 50) == .started)
        #expect(idles.idleStateSequence == 7)
        #expect(host.fakeVehicleWorld.handleIdleAnimationEventCalls.map(\.name) == ["SitDown"])
        let walk = try #require(host.fakeStreamer.actors.moveActorCalls.first)
        #expect(walk.actor == Self.actor && walk.goalRadius == .units(50) && walk.asksFacing)
        #expect(walk.limits.endsExactly)
        #expect(try simd_distance(#require(walk.limits.goalFacing), SIMD2(1, 0)) < 0.001)
        #expect(idles.idleAnimationTime == nil)
    }

    /// The trigger that leaves a seated actor's graph is the graph's get-up event, and
    /// an exit response frees the furniture.
    @Test func theFurnitureExitTriggerAsksForTheGetUpResponse() {
        let idles = IdleWorldAdapter(game: host, stage: nil)
        idles.idleAnimationEvent("idlefurnitureexit", on: Self.actor)
        #expect(host.fakeIdles.respondToFurnitureEventCalls.map(\.name) == ["IdleChairGetUp"])
        #expect(host.fakeFurniture.freeByGraphCalls.isEmpty, "no response frees nothing")
        host.fakeIdles.respondToFurnitureEventResult = .enterChair
        idles.handleFurnitureEvent("idleChairSitting", from: Self.actor)
        #expect(host.fakeFurniture.freeByGraphCalls.isEmpty, "sitting down frees nothing")
        host.fakeIdles.respondToFurnitureEventResult = .exitChair
        idles.handleFurnitureEvent("idleChairGetUp", from: Self.actor)
        #expect(host.fakeFurniture.freeByGraphCalls == [Self.actor])
    }

    @Test func aTurnGoesThroughTheStreamer() {
        let idles = IdleWorldAdapter(game: host, stage: nil)
        host.fakeStreamer.actors.turnActorResult = 0.5
        #expect(idles.turnActor(Self.actor, toHeading: 1, within: 0.1) == 0.5)
        #expect(host.fakeStreamer.actors.turnActorCalls.map(\.actor) == [Self.actor])
        #expect(idles.synchronizedMark(of: .player) == nil)
        #expect(idles.synchronizedMark(of: Self.actor) == nil)
    }

    /// A pair's end clears the unflagged tilt of an NPC only; a graph flag reads the graph.
    @Test func aPairsEndClearsAnNPCsTiltAndAFlagReadsTheGraph() throws {
        let idles = IdleWorldAdapter(game: host, stage: nil)
        idles.endPairedTilt(of: .player)
        idles.endPairedTilt(of: Self.actor)
        #expect(host.fakeStreamer.actors.adjustTiltCalls.map(\.actor) == [Self.actor])
        #expect(host.fakeStreamer.actors.adjustTiltCalls.first?.clearingUnflagged == true)
        let graphs = try #require(host.fakeActorGraphWorld.graphs as? FakeActorGraphPort)
        #expect(!idles.idleGraphFlag("bForceIdleStop", on: Self.actor))
        graphs.variableResult = .bool(true)
        #expect(idles.idleGraphFlag("bForceIdleStop", on: Self.actor))
        #expect(idles.idleRealSeconds == nil)
        idles.killHeldActor(Self.actor, killer: .player)
    }

    @Test func anActorWithoutARunningGraphRunsNoGraphOfItsOwn() throws {
        let idles = IdleWorldAdapter(game: host, stage: nil)
        let graphs = try #require(host.fakeActorGraphWorld.graphs as? FakeActorGraphPort)
        #expect(!idles.runsOwnGraph(Self.actor))
        #expect(graphs.instanceCalls == [Self.actor])
    }

    /// A cart's rider has no graph, so its exit idle must not wait for one.
    @Test func onlyAnActorThatCanRunAGraphHasOneStarting() throws {
        let idles = IdleWorldAdapter(game: host, stage: nil)
        let graphs = try #require(host.fakeActorGraphWorld.graphs as? FakeActorGraphPort)
        graphs.isStartingResult = true
        host.fakeActorGraphWorld.canRunGraphResult = false
        #expect(!idles.isGraphStarting(Self.actor))
        host.fakeActorGraphWorld.canRunGraphResult = true
        #expect(idles.isGraphStarting(Self.actor))
        #expect(!idles.isGraphStarting(.player))
        graphs.isStartingResult = false
        #expect(!idles.isGraphStarting(Self.actor))
    }

    /// An NPC's graph is asked whether it takes a pair's end; with no session the player's
    /// graph takes nothing.
    @Test func aPairEndIsAskedOfTheGraph() throws {
        let idles = IdleWorldAdapter(game: host, stage: nil)
        let graphs = try #require(host.fakeActorGraphWorld.graphs as? FakeActorGraphPort)
        graphs.wouldTakeResult = true
        #expect(!idles.idleEventWouldBeTaken("PairEnd", on: .player))
        #expect(idles.idleEventWouldBeTaken("PairEnd", on: Self.actor))
        #expect(graphs.wouldTakeCalls.map(\.actor) == [Self.actor])
        idles.holdSynchronizedClips(true, of: Self.actor)
        idles.holdSynchronizedClips(true, of: .player)
        idles.cancelKillCam()
        #expect(host.fakeCombat.clearPlayerAttackStateCallCount == 1)
    }

    @Test func anObjectEventFallsBackToTheActorGraph() throws {
        let objects = ObjectAnimationWorldAdapter(game: host, stage: nil)
        let graphs = try #require(host.fakeActorGraphWorld.graphs as? FakeActorGraphPort)
        graphs.raiseResult = true
        #expect(objects.playAnimation("Open", on: Self.actor))
        #expect(graphs.raiseCalls.map(\.event) == ["Open"])
        host.fakeEffectGraphs.deliverResult = true
        #expect(objects.playSubGraphAnimation("Glow", on: Self.actor))
        #expect(objects.residentAnimatedObjects().isEmpty)
        #expect(objects.residentSequenceDoors().isEmpty)
        #expect(objects.residentNodeAnimations().isEmpty)
        #expect(objects.nodeControllerViewer == nil)
    }
}
