// WorldAudioSoundDirector coverage over the offline-render engine: interaction
// SFX, the readout force-trigger, and resolve failures. Ambience-bed behavior
// lives in WorldAudioDirectorAmbienceTests. Fixtures come from
// WorldAudioDirectorFixture — synthetic plugins and a stubbed file loader, no
// real audio device and no VFS. See docs/skyrim/audio/world-sfx.md.

@testable import OpenSkyAudio
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
@testable import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct WorldAudioSoundDirectorTests {
    private typealias Fixture = WorldAudioDirectorFixture

    @Test func handleInteractionPlaysActivationSound() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeDirector(
            engine: engine,
            soundStore: Fixture.makeSoundStore(
                soundID: 0xAAA, descriptorID: 0xBBB, tracks: ["fx/door.xwm"]
            )
        )

        director.handleInteraction(Fixture.makeInteractionEvent(
            sounds: ModelBase.Sounds(activation: FormID(0xAAA), close: nil, loop: nil)
        ))

        #expect(engine.sources.count == 1)
        #expect(engine.sources.first?.category == .effects)
        #expect(engine.sources.first?.loops == false, "a one-shot effect must not loop")
        #expect(director.lastSFXDescription == "sound\\fx\\door.xwm")
        #expect(director.lastSFXError == nil)
    }

    @Test func anActorLoopStartsFollowsItsActorAndStops() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeDirector(
            engine: engine,
            soundStore: Fixture.makeSoundStore(
                soundID: 0xAAA, descriptorID: 0xBBB, tracks: ["fx/breath.xwm"], loops: true,
                editorID: "NPCBreath"
            )
        )
        let sounds = ActorSounds(types: [ActorSoundType(
            type: ActorSoundKind.consciousLoop.rawValue, entries: [.init(sound: FormID(0xBBB))]
        )])
        let actor = ReferenceKey.generated(1)
        let near = ActorSoundSource(key: actor, position: .zero, sounds: sounds, isConscious: true)
        director.updateActorLoops([near], listener: .zero)
        #expect(director.actorLoops.count == 1)
        var moved = near
        moved.position = SIMD3(10, 0, 0)
        director.updateActorLoops([moved], listener: .zero)
        #expect(director.actorLoops.values.first == SIMD3(10, 0, 0))
        director.updateActorLoops([], listener: .zero)
        #expect(director.actorLoops.isEmpty)
    }

    @Test func handleInteractionNoOpWithoutSounds() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeDirector(engine: engine, soundStore: nil)

        director.handleInteraction(Fixture.makeInteractionEvent(sounds: nil))

        #expect(engine.sources.isEmpty)
    }

    @Test func handleInteractionUsesAuthoredDescriptorCategory() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeDirector(
            engine: engine,
            soundStore: Fixture.makeSoundStore(
                soundID: 0xAAA,
                descriptorID: 0xBBB,
                tracks: ["fx/step.xwm"],
                category: .footsteps
            )
        )

        director.handleInteraction(Fixture.makeInteractionEvent(
            sounds: ModelBase.Sounds(activation: FormID(0xAAA), close: nil, loop: nil)
        ))

        #expect(engine.sources.first?.category == .footsteps)
    }

    @Test func handleInteractionNoOpWhenSfxDisabled() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeDirector(
            engine: engine,
            soundStore: Fixture.makeSoundStore(
                soundID: 0xAAA, descriptorID: 0xBBB, tracks: ["fx/door.xwm"]
            )
        )
        director.sfxEnabled = false

        director.handleInteraction(Fixture.makeInteractionEvent(
            sounds: ModelBase.Sounds(activation: FormID(0xAAA), close: nil, loop: nil)
        ))

        #expect(engine.sources.isEmpty)
    }

    @Test func interactionMotionLoopsUntilCloseSound() throws {
        let (engine, director) = try doorLoopSetup()
        let interaction = Self.doorLoopInteraction

        director.handleInteractionAnimation(InteractionAnimationEvent(
            interaction: interaction, phase: .motionStarted
        ))

        #expect(engine.sources.count == 1)
        #expect(engine.sources.first?.loops == true)
        #expect(engine.sources.first?.name == "sound\\fx\\dor\\doorloop.xwm")

        director.handleInteractionAnimation(InteractionAnimationEvent(
            interaction: interaction, phase: .closed
        ))

        #expect(engine.sources.count == 1)
        #expect(engine.sources.first?.loops == false)
        #expect(engine.sources.first?.name == "sound\\fx\\dor\\doorclose.xwm")
        #expect(director.lastSFXDescription == "sound\\fx\\dor\\doorclose.xwm")
    }

    @Test func cancelledInteractionMotionStopsLoopWithoutCloseSound() throws {
        let (engine, director) = try doorLoopSetup()
        let interaction = Self.doorLoopInteraction
        director.handleInteractionAnimation(InteractionAnimationEvent(
            interaction: interaction, phase: .motionStarted
        ))

        director.handleInteractionAnimation(InteractionAnimationEvent(
            interaction: interaction, phase: .cancelled
        ))

        #expect(engine.sources.isEmpty)
        #expect(director.lastSFXDescription == "sound\\fx\\dor\\doorloop.xwm")
    }

    @Test func containerCloseUsesTheSharedAnimationEventPath() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeDirector(
            engine: engine,
            soundStore: TransitionAudioFixture.makeSoundStore(descriptors: [
                (0xAAA, "sound\\fx\\obj\\containerclose.xwm")
            ])
        )
        let interaction = Fixture.makeInteractionEvent(
            sounds: ModelBase.Sounds(
                activation: nil, close: FormID(0xAAA), loop: nil
            ),
            action: .search
        ).target.interaction

        director.handleInteractionAnimation(InteractionAnimationEvent(
            interaction: interaction, phase: .closed
        ))

        #expect(engine.sources.first?.name == "sound\\fx\\obj\\containerclose.xwm")
        #expect(engine.sources.first?.loops == false)
    }

    @Test func forcePlaySoundTriggersResolvedSFX() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeDirector(
            engine: engine,
            soundStore: Fixture.makeSoundStore(
                soundID: 0xAAA, descriptorID: 0xBBB, tracks: ["fx/boom.xwm"]
            )
        )

        director.forcePlaySound(formID: FormID(0xAAA), position: SIMD3<Float>(0, 100, 0))

        #expect(engine.sources.count == 1)
        #expect(director.lastSFXDescription == "sound\\fx\\boom.xwm")
    }

    @Test func anInterfaceSoundHasNoPlaceInTheWorld() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeDirector(
            engine: engine,
            soundStore: Fixture.makeSoundStore(
                soundID: 0xAAA, descriptorID: 0xBBB, tracks: ["fx/refused.xwm"]
            )
        )
        director.playInterfaceSound(formID: FormID(0xAAA))
        #expect(engine.sources.map(\.name) == ["sound\\fx\\refused.xwm"])
    }

    @Test func resolveSoundFailureRecordsError() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeDirector(engine: engine, soundStore: nil)

        director.forcePlaySound(formID: FormID(0xAAA), position: .zero)

        #expect(engine.sources.isEmpty)
        #expect(director.lastSFXError != nil)
    }

    /// A door whose motion loops `doorloop.xwm` and whose close plays
    /// `doorclose.xwm`.
    private func doorLoopSetup() throws -> (WorldAudioEngine, WorldAudioSoundDirector) {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeDirector(
            engine: engine,
            soundStore: TransitionAudioFixture.makeSoundStore(descriptors: [
                (0xAAA, "sound\\fx\\dor\\doorloop.xwm"),
                (0xBBB, "sound\\fx\\dor\\doorclose.xwm")
            ])
        )
        return (engine, director)
    }

    private static let doorLoopInteraction = Fixture.makeInteractionEvent(
        sounds: ModelBase.Sounds(activation: nil, close: FormID(0xBBB), loop: FormID(0xAAA))
    ).target.interaction
}
