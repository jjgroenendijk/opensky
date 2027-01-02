import AVFoundation
import Foundation

// The audio world reads the mix and the listener; the runtime state world reads clocks and facts.

import OpenSkyActorsInterface
import OpenSkyAudio
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyRenderCore
import OpenSkySaveInterface
import OpenSkySessionAdapters
import OpenSkySessionTesting
import OpenSkyWorldConditionFunctions
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct AudioRuntimeStateTests {
    private let host = SessionHost()
    private static let speaker = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    @Test func theMixFollowsMenusLoadingAndDialogue() {
        let audio = AudioWorldAdapter(game: host, stage: nil)
        host.fakeMenuMode.isWorldSimPaused = true
        host.fakeLoadingScreens.isCovering = true
        host.fakeDialogueMenu.isOpen = true
        let inputs = audio.mix.soundMixInputs()
        #expect(inputs.menuMode)
        #expect(inputs.loading)
        #expect(inputs.dialogue)
        #expect(!inputs.statsMenu)
    }

    @Test func onlyTheOpenSpeakerIsTheConversationSpeaker() {
        let audio = AudioWorldAdapter(game: host, stage: nil)
        host.fakeDialogueMenu.speakerOrTarget = Self.speaker
        #expect(!audio.mix.isConversationSpeaker(Self.speaker))
        host.fakeDialogueMenu.isOpen = true
        #expect(audio.mix.isConversationSpeaker(Self.speaker))
    }

    @Test func noConditionsAlwaysPassForThePlayer() {
        let audio = AudioWorldAdapter(game: host, stage: nil)
        host.fakeRuntimeState.conditionContextResult = ConditionContext()
        #expect(audio.mix.playerConditionsPass([]))
        #expect(host.fakeRuntimeState.conditionContextCalls.count == 1)
    }

    @Test func withoutASessionTheListenerStandsAtTheOrigin() {
        let audio = AudioWorldAdapter(game: host, stage: nil)
        host.fakeDialogueWorld.headPositionResult = .one
        #expect(audio.listener.audioListenerPose.position == .zero)
        #expect(audio.listener.audioListenerPose.yaw == 0)
        #expect(audio.listener.playerFootstepArmatures == nil)
        #expect(audio.listener.playerGait == nil)
        #expect(audio.listener.playerFeetPosition == nil)
        #expect(audio.listener.audioAnimationTime == 0)
        #expect(audio.listener.lipSyncTarget() == nil)
        #expect(audio.listener.speakerHeadPosition(of: Self.speaker) == .one)
        #expect(audio.listener.isActorSpeaker(.player))
        #expect(!audio.listener.isActorSpeaker(Self.speaker), "nothing is loaded")
        #expect(!audio.isActorSpeaker(Self.speaker))
        #expect(audio.audioWorldData == nil)
        #expect(audio.audioFileSystem == nil)
    }

    @Test func theFootstepSetsComeFromThePlayersBody() {
        let audio = AudioWorldAdapter(game: host, stage: nil)
        let session = FakeGameSessionPort()
        host.gameSession = session
        #expect(audio.playerFootstepArmatures == nil, "no body yet")
        let body = FakePlayerBodyPort()
        body.footstepArmatures = [FormID(0x901), FormID(0x900)]
        session.rigs.playerBody = body
        #expect(audio.playerFootstepArmatures == [FormID(0x901), FormID(0x900)])
    }

    /// A moved actor is where it walked to, and a thing is where it was placed.
    @Test func aSpeakersFeetAreAtItsPlace() throws {
        let audio = AudioWorldAdapter(game: host, stage: nil)
        #expect(audio.speakerFeetPosition(of: .player) == nil)
        #expect(audio.speakerFeetPosition(of: Self.speaker) == nil)
        let data = ESMFixture.field("NAME", ESMFixture.u32(0x30))
            + ESMFixture.field("DATA", ESMFixture.f32(1, 2, 3, 0, 0, 0))
        let thing = try PlacedReference(record: ESMFixture.parseRecord(
            ESMFixture.record("REFR", formID: 0x20, data: data)
        ))
        host.fakeStreamer.referenceEntryKeyResult = Self.entry(.reference(thing))
        #expect(audio.speakerFeetPosition(of: Self.speaker) == SIMD3(1, 2, 3))
        let actor = try PlacedActor(record: ESMFixture.parseRecord(
            ESMFixture.record("ACHR", formID: 0x20, data: data)
        ))
        host.fakeStreamer.referenceEntryKeyResult = Self.entry(.actor(actor))
        #expect(audio.speakerFeetPosition(of: Self.speaker) == SIMD3(1, 2, 3))
        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(
            position: SIMD3(7, 8, 9)
        )
        #expect(audio.speakerFeetPosition(of: Self.speaker) == SIMD3(7, 8, 9))
    }

    private static func entry(_ record: RuntimeReferenceRecord) -> RuntimeReferenceEntry {
        RuntimeReferenceEntry(
            key: speaker, formID: FormID(0x20), isPersistent: true, record: record
        )
    }

    @Test func withoutASessionTheClockReadsAreEmpty() {
        let world = RuntimeStateWorldAdapter(
            game: host,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        let clock = world.sessionClock
        #expect(clock.referenceEntry(formID: FormID(0x40)) == nil)
        #expect(host.fakeStreamer.referenceEntryFormIDCalls == [FormID(0x40)])
        #expect(clock.crosshairReference == nil)
        #expect(clock.gameClock == nil)
        #expect(clock.timescale == nil)
        #expect(clock.projectTimeGlobal(.gameHour, value: 3) == nil)
        #expect(clock.musicStore == nil)
        #expect(clock.globalStore == nil)
        #expect(clock.playerPlace() == nil)
        clock.setTimeOfDay(5)
    }

    /// A save keeps both zooms and the target offset of the third-person camera.
    @Test func thePlayersPlaceHoldsTheZoom() {
        let session = FakeGameSessionPort()
        session.movementModeValue = .walk
        session.freeFlyCameraValue = FreeFlyCamera(position: .zero, yaw: 0.5, pitch: 0)
        let motion = FakeSessionMotionPort()
        motion.thirdPersonTargetZoom = 0.4
        motion.thirdPersonSavedZoom = 0.6
        motion.thirdPersonOffset = SIMD3(12, -60, 8)
        motion.thirdPersonTargetOffset = SIMD3(0, -100, 20)
        motion.freeTurn = .afterRide
        motion.ownCamera = session.freeFlyCameraValue
        session.freeFlyCameraValue?.yaw = 2
        session.motion = motion
        host.gameSession = session
        host.fakeStreamer.currentCellLocation = .interior(FormID(0x50))
        let world = RuntimeStateWorldAdapter(
            game: host, now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        let place = world.sessionClock.playerPlace()
        #expect(place?.zoom == SaveCameraZoom(
            target: 0.4, saved: 0.6, offset: SIMD3(0, -100, 20), freeTurn: SIMD2(-0.32, 0)
        ))
        #expect(place?.yaw == 0.5, "the player's heading, not the picture's")
    }

    @Test func withoutActorValuesTheActorsAreEmpty() {
        let world = RuntimeStateWorldAdapter(
            game: host,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        _ = world.actorResolution()
        #expect(host.fakeActorWorld.combatActorsCallCount == 0)
        let key = CellLocationKey(
            location: .interior(FormID(0x50)), locationLink: nil, ownerPluginName: nil,
            worldspace: nil
        )
        #expect(world.location(of: key) == nil)
        #expect(world.locationMusicType(of: key) == nil)
    }

    @Test func withoutAnInventoryTheInventoryFactsAreEmpty() {
        let world = RuntimeStateWorldAdapter(
            game: host,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        #expect(world.inventoryFacts.inventoryResolution(context: ConditionContext()) == nil)
        #expect(world.inventoryFacts.playerIsOverEncumbered() == nil)
        var state = ActorConditionState(current: .zero, maximums: .zero)
        world.inventoryFacts.playerTraits.fill(&state)
        #expect(state.isSneaking == nil)
    }

    @Test func mountSeamsReadTheVehicleAndFlightPorts() {
        let world = RuntimeStateWorldAdapter(
            game: host,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        var context = ConditionContext()
        world.referenceMotion.addMountSeams(to: &context)
        #expect(context.mounts.canFlyHere)
        #expect(context.mounts.crashLandRequests.isEmpty)
    }

    @Test func withoutSoundRecordsTheEngineKeepsItsMix() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2))
        let engine = WorldAudioEngine(manualRenderingFormat: format)
        let audio = AudioWorldAdapter(game: host, stage: nil)
        audio.applySoundMix(to: engine)
        #expect(engine.soundMix == nil)
        #expect(audio.footstepStore == nil)
    }

    @Test func theFightsOfTheLoopFillTheActorStates() {
        let world = RuntimeStateWorldAdapter(
            game: host, now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        let values = FakeActorValueRuntimePort()
        let full = ActorValues(repeating: 100)
        values.baselineResult = ActorValueBaseline(
            maximums: full, regenPercentPerSecond: ActorValues(repeating: 0)
        )
        values.baselines = ActorValueBaselineResolver(resolver: ActorValueResolver(
            templates: ActorTemplateResolver(actors: [:], leveledActors: [:]), races: [:]
        ))
        values.currentResult = full
        values.maximumsResult = full
        host.fakeActorValues.runtime = values
        let knockdowns = FakeKnockdownTrackerPort()
        knockdowns.knockedStateResult = .standing
        host.fakeRagdoll.knockdowns = knockdowns
        let loop = FakeCombatLoopRuntimePort()
        loop.activityResult = .fighting
        loop.combatTargetResult = Self.speaker
        host.fakeCombat.loop = loop
        #expect(world.actorResolution().combatTarget(of: .player) == Self.speaker)
    }
}
