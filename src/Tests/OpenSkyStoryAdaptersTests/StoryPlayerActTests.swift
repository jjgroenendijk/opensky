// What the player does now enters the list of his acts, and the NPC that comments stands.
// docs/skyrim/dialogue/player-comments.md.

import Foundation
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyPerceptionInterface
@testable import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkySessionTesting
@testable import OpenSkyStoryAdapters
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct StoryPlayerActTests {
    private static let object = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let info = FormID(0x91)

    private let host = StoryHost()
    private let session = FakeGameSessionPort()
    private let talk: StoryAmbientTalkAdapter

    init() throws {
        talk = StoryWorldAdapter(
            game: host, stage: nil, now: { Date(timeIntervalSinceReferenceDate: 0) }
        ).ambientTalk
        host.gameSession = session
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        host.fakeStreamer.referenceEntryFormIDResult = try Self.entry()
        host.fakeDialogue.isSharedReadyResult = true
    }

    /// A reference 0x20 of the base 0x30.
    private static func entry() throws -> RuntimeReferenceEntry {
        let record = try CellSceneFixture().refrRecord(formID: 0x20, base: 0x30)
        return try RuntimeReferenceEntry(
            key: object, formID: FormID(0x20), isPersistent: true,
            record: .reference(PlacedReference(record: ESMFixture.parseRecord(record)))
        )
    }

    private static func target(_ action: InteractionAction) -> InteractionTarget {
        InteractionTarget(
            interaction: PlacedInteraction(
                reference: FormID(0x20), base: FormID(0x30), position: .zero, name: "",
                action: action, actionLabel: "", sounds: nil
            ),
            hitPosition: .zero, distance: 50
        )
    }

    private var newest: PlayerActs.Entry? {
        talk.acts.watchPlayer()
        return talk.state.playerActs.newest(now: talk.state.sceneSeconds)
    }

    @Test func aGrabStaysUntilThePlayerLetsGo() {
        #expect(newest == nil)
        host.fakePlayerGrab.grabReadout.held = 0x20
        #expect(newest?.act == .grab)
        #expect(newest?.object == Self.object)
        talk.state.advanceSceneTime(by: 30)
        #expect(newest?.act == .grab)
        host.fakePlayerGrab.grabReadout.held = nil
        #expect(newest == nil)
    }

    @Test func thePlayerStandsOnFurniture() throws {
        let file = try ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup(
                "FURN", contents: ESMFixture.record("FURN", formID: 0x30, data: Data())
            )
        )
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("base.esm", file)])
        )
        session.walkController.capsule = .standard
        host.fakeStreamer.collision.nearestCollisionHitResult = InteractionRayHit(
            reference: FormID(0x20), position: .zero, distance: 100
        )
        #expect(newest == nil, "in the air")
        session.walkController.groundNormal = SIMD3(0, 0, 1)
        #expect(newest?.act == .standOnFurniture)
        #expect(newest?.act == .standOnFurniture)
        #expect(host.fakeDialogue.notePlayerActCalls.count == 1, "recorded once")
        session.walkController.groundNormal = nil
        #expect(newest == nil)
    }

    @Test func theEndOfTheZoomRemovesItEarly() {
        let archery = FakeArcheryRuntimePort()
        var zoom = BowZoom()
        zoom.update(BowZoomInput(
            blockHeld: true, aiming: true, amount: 0.5, hasStamina: true
        ), dt: 1 / 60)
        archery.zoom = zoom
        host.fakeCombat.archery = archery
        #expect(newest?.act == .zoom)
        #expect(newest?.act == .zoom)
        #expect(host.fakeDialogue.notePlayerActCalls.count == 1, "recorded once")
        archery.zoom = BowZoom()
        #expect(newest == nil)
    }

    /// The zoom goes on, but its second ends.
    @Test func aLongZoomLeavesTheListAfterASecond() {
        let archery = FakeArcheryRuntimePort()
        var zoom = BowZoom()
        zoom.update(BowZoomInput(
            blockHeld: true, aiming: true, amount: 0.5, hasStamina: true
        ), dt: 1 / 60)
        archery.zoom = zoom
        host.fakeCombat.archery = archery
        #expect(newest?.act == .zoom)
        talk.state.advanceSceneTime(by: 1)
        #expect(newest == nil)
    }

    /// A push is recorded in every frame, but not on the object the player stands on.
    @Test func aPushIsRecordedWhileTheContactLasts() {
        host.fakeStreamer.dynamicBodiesValue?.lastPushed = Self.object
        #expect(newest?.act == .pushObject)
        talk.state.advanceSceneTime(by: 0.9)
        #expect(newest?.object == Self.object)
        #expect(host.fakeDialogue.notePlayerActCalls.count == 2)
        talk.state.advanceSceneTime(by: 0.9)
        session.walkController.capsule = .standard
        session.walkController.groundNormal = SIMD3(0, 0, 1)
        host.fakeStreamer.collision.nearestCollisionHitResult = InteractionRayHit(
            reference: FormID(0x20), position: .zero, distance: 100
        )
        #expect(newest?.act == .pushObject)
        #expect(host.fakeDialogue.notePlayerActCalls.count == 2)
    }

    @Test func aLockedObjectOfAnotherOwnerIsLookedAt() {
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.lockStateResult = ReferenceLockState(isLocked: true, level: 25, key: nil)
        host.fakeScripts.bridge = bridge
        host.fakeStreamer.interactionTarget = Self.target(.open)
        host.fakeCrime.ownershipVerdictResult = .unowned
        #expect(newest == nil)
        host.fakeCrime.ownershipVerdictResult = .forbidden(.actor(Self.object))
        #expect(newest?.act == .lookAtLocked)
        #expect(newest?.act == .lookAtLocked)
        #expect(host.fakeDialogue.notePlayerActCalls.count == 2, "recorded in every frame")
        #expect(talk.acts.isUnderCrosshair(Self.object))
        host.fakeStreamer.interactionTarget = nil
        #expect(!talk.acts.isUnderCrosshair(Self.object))
    }

    @Test func aSneakingPlayerLooksAtAnActor() {
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.object,
            feet: .zero
        )
        host.fakeStreamer.interactionTarget = Self.target(.talk)
        #expect(newest == nil)
        host.fakePlayer.isSneaking = true
        #expect(newest?.act == .lookAtActorSneaking)
    }

    @Test func theActorTheBowPointsAtCommentsThoughTheWaitRuns() throws {
        host.fakeDialogue.isSharedReadyResult = false
        let package = try PackageRuntimeFixture.package(id: 0x101, interruptFlags: 0x10)
        let packages = FakeActorPackageRuntimePort()
        packages.currentPackageResult = ResolvedPackage(
            package: package, templateChain: [], procedure: .sandbox, ridesHorse: false,
            definition: package, tree: PackageProcedureTree(single: .sandbox)
        )
        host.fakePackages.runtime = packages
        session.freeFlyCamera = FreeFlyCamera(position: .zero, yaw: 0, pitch: 0)
        host.fakeStreamer.collision.nearestCollisionHitResult = InteractionRayHit(
            reference: FormID(0x20), position: .zero, distance: 380
        )
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.object, feet: SIMD3(401, 0, 0)
        )
        talk.acts.notePlayerAct(.zoom, on: .player)
        talk.commentOnActs()
        #expect(host.fakeDialogue.commentOnPlayerCalls.isEmpty)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.object, feet: SIMD3(400, 0, 0)
        )
        talk.commentOnActs()
        #expect(host.fakeDialogue.commentOnPlayerCalls.map(\.speaker) == [Self.object])
    }
}

extension StoryPlayerActTests {
    /// An NPC near the player has a line for a shout.
    private func prepareComment(flags: UInt16 = 0) throws {
        let package = try PackageRuntimeFixture.package(id: 0x101, interruptFlags: 0x10)
        let packages = FakeActorPackageRuntimePort()
        packages.currentPackageResult = ResolvedPackage(
            package: package, templateChain: [], procedure: .sandbox, ridesHorse: false,
            definition: package, tree: PackageProcedureTree(single: .sandbox)
        )
        host.fakePackages.runtime = packages
        let perception = FakePerceptionRuntimePort()
        var pair = DetectionPairState(value: 1)
        pair.hasLineOfSight = true
        perception.stateResult = pair
        host.fakePerception.runtime = perception
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.object, feet: SIMD3(100, 0, 0))
        ]
        let records = DialogueFixture.topicRecord(
            formID: 0x92,
            fields: DialogueFixture.editorID("Shout") + DialogueFixture.topicData()
        ) + DialogueFixture.topicChildren(
            parent: 0x92,
            infos: DialogueFixture.infoRecord(
                formID: Self.info.rawValue,
                fields: DialogueFixture.infoData(flags: flags)
                    + DialogueFixture.response(number: 1)
            )
        )
        let runtime = FakeDialogueRuntimePort()
        runtime.dialogueValue = try DialogueStore(
            file: ESMFile(data: DialogueFixture.plugin(dialogueChildren: records)),
            pluginName: "Base.esm"
        )
        host.fakeDialogue.runtime = runtime
        host.fakeDialogue.speechTimersValue = SpeechTimerSettings()
        host.fakeDialogueWorld.headPositionResult = .zero
        host.fakeDialogue.standWithPlayerResult = [.letStand(Self.object)]
        host.fakeDialogue.endStayResult = [.endStanding(Self.object)]
        host.fakeDialogue.commentOnPlayerResult = AmbientLine(
            info: Self.info, speaker: Self.object, kind: .playerAction("SWMW")
        )
    }

    private func comment() {
        talk.acts.notePlayerAct(.swing, on: nil)
        talk.commentOnActs()
    }

    private var commands: [[DialogueCommand]] {
        host.fakeDialogueWorld.runCalls.filter { !$0.isEmpty }
    }

    @Test func theCommenterStandsUntilItsLineEnds() throws {
        try prepareComment()
        comment()
        #expect(commands == [[.stopActor(Self.object), .letStand(Self.object)]])
        talk.commentOnActs()
        #expect(commands.count == 1)
        talk.state.outsideLines = OutsideLines()
        talk.commentOnActs()
        #expect(commands.last == [.endStanding(Self.object)])
        #expect(host.fakeDialogue.endStayCalls == [Self.object])
    }

    @Test func aWalkerStopsForItsIdleAndGoesOnWhenTheLineAllowsIt() throws {
        try prepareComment(flags: 1 << 10)
        host.fakeStreamer.actors.npcMovement.pathAheadResult = (speed: 80, points: [])
        comment()
        #expect(commands == [[.stopActor(Self.object)], [.resumePackage(Self.object)]])
        #expect(host.fakeDialogue.standWithPlayerCalls.isEmpty)
    }

    @Test func anActorOfASceneDoesNotStand() throws {
        try prepareComment()
        host.fakeScenes.actorsInScenesResult = [Self.object]
        comment()
        #expect(commands.isEmpty)
    }
}
