// Ambience-bed behavior of WorldAudioSoundDirector over the offline-render
// engine: bed start and swap on context change, the audio toggle
// retiring and restarting the bed live, looping bed sources, and the readout
// telling the truth about what is playing. See docs/skyrim/audio/world-sfx.md.

import AVFAudio
@testable import OpenSkyAudio
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyWorld
import OpenSkyWorldFixtures
import Testing

@MainActor
struct WorldAudioDirectorAmbienceTests {
    private typealias Fixture = WorldAudioDirectorFixture

    @Test func handleAmbienceRoutesNonPositionallyThroughTheCategorySubmix() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeAmbienceDirector(engine: engine)

        Fixture.enter(Fixture.regionContext, director)

        let source = try #require(engine.sources.first)
        #expect(engine.sources.count == 1)
        #expect(source.category == .effects)
        #expect(source.routing == .nonPositional)
        #expect(source.worldPosition == .zero)
        #expect(source.gain == 1)
        let mixer = try #require(engine.categoryMixers[.effects])
        let destinations = engine.engine.outputConnectionPoints(for: source.node, outputBus: 0)
        #expect(destinations.contains { $0.node === mixer })
    }

    /// Ambience has no world position, so a distant listener cell must not retire
    /// or attenuate the bed. Calls the purge, not `tick`: the fixture stream cannot
    /// decode, so `tick` may also retire it as finished, depending on queue timing.
    @Test func ambienceSurvivesListenerCellMovement() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeAmbienceDirector(engine: engine)

        Fixture.enter(Fixture.regionContext, director)
        let sourceID = try #require(engine.sources.first?.id)
        // The loop fades in over 6 s.
        engine.advanceFades(deltaTime: 6)

        engine.updateListener(
            worldPosition: SIMD3<Float>(1_000_000, 1_000_000, 0), yaw: 0, pitch: 0
        )
        engine.purgeSources(
            fartherThan: WorldAudioEngine.defaultCellPurgeRadius,
            fromCell: CellCoordinate(x: 250, y: 250)
        )

        let source = try #require(engine.sources.first { $0.id == sourceID })
        #expect(source.routing == .nonPositional)
        #expect(engine.effectiveGain(of: source) == 1)
    }

    @Test func handleAmbienceRetiresPreviousBedOnContextChange() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeAmbienceDirector(engine: engine)

        Fixture.enter(Fixture.regionContext, director)
        #expect(engine.sources.count == 1)

        // Same context: no-op (the resolved bed did not change).
        Fixture.enter(Fixture.regionContext, director)
        #expect(engine.sources.count == 1)

        // Empty context: retires the previous bed.
        Fixture.enter(AmbienceContext.empty, director)
        engine.advanceFades(deltaTime: 0.3)
        #expect(engine.sources.isEmpty)
    }

    @Test func handleAmbienceNoOpWhenDisabled() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeAmbienceDirector(engine: engine)
        director.ambienceEnabled = false

        Fixture.enter(Fixture.regionContext, director)

        #expect(engine.sources.isEmpty)
    }

    /// The readout checkbox must retire the playing bed the moment it is
    /// unticked, and restart it when it is ticked again.
    @Test func ambienceToggleRetiresAndRestartsBed() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeAmbienceDirector(engine: engine)

        Fixture.enter(Fixture.regionContext, director)
        #expect(engine.sources.count == 1)
        #expect(director.currentAmbienceDescription != "none")

        director.ambienceEnabled = false
        #expect(engine.sources.isEmpty, "unticking must retire the playing bed")
        #expect(director.currentAmbienceDescription == "none")

        director.ambienceEnabled = true
        director.tickAmbience(deltaTime: 0)
        #expect(engine.sources.count == 1, "re-ticking must restart the bed")
        #expect(engine.sources.first?.category == .effects)
        #expect(director.currentAmbienceDescription != "none")
    }

    /// A context that arrives while ambience is off is remembered, so enabling
    /// starts that bed without waiting for the center cell to change.
    @Test func ambienceEnabledAfterContextStartsRememberedBed() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeAmbienceDirector(engine: engine)
        director.ambienceEnabled = false

        Fixture.enter(Fixture.regionContext, director)
        #expect(engine.sources.isEmpty)
        #expect(director.currentAmbienceDescription == "none")

        director.ambienceEnabled = true
        director.tickAmbience(deltaTime: 0)
        #expect(engine.sources.count == 1)
        #expect(director.currentAmbienceDescription != "none")
    }

    /// Bed sources start as loops, so the streamer rewinds at end of file
    /// instead of the engine retiring the bed after a single pass.
    @Test func ambienceSourcesAreStartedAsLoops() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeAmbienceDirector(engine: engine)

        Fixture.enter(Fixture.regionContext, director)

        let source = try #require(engine.sources.first)
        #expect(source.loops, "an ambience bed must be a looping source")
    }

    /// `WorldAudioEngine.stopSource(id:)` selectivity: retiring the bed leaves
    /// a concurrent one-shot effect playing.
    @Test func retiringAmbienceLeavesOneShotSFXAlive() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeAmbienceDirector(engine: engine)

        Fixture.enter(Fixture.regionContext, director)
        director.handleInteraction(Fixture.makeInteractionEvent(
            sounds: ModelBase.Sounds(activation: FormID(0xAAA), close: nil, loop: nil)
        ))
        #expect(engine.sources.count == 2)

        director.ambienceEnabled = false

        #expect(engine.sources.map(\.category) == [.effects])
        #expect(director.currentAmbienceDescription == "none")
    }

    /// Chance 0.999 starts in half of the checks, at a place around the listener.
    /// The file is mono, because a stereo file without an output model plays flat.
    @Test func aOneShotPlaysAtAPlace() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeDirector(
            engine: engine,
            soundStore: Fixture.makeSoundStore(
                soundID: 0xAAA, descriptorID: 0xBBB, tracks: ["ambient/bird.xwm"]
            ),
            weatherStore: Fixture.makeWeatherStore(regions: [
                Fixture.Region(id: 0x100, sounds: [
                    Fixture.Sound(sound: 0xAAA, flags: 0, chance: 0.999)
                ])
            ]),
            channelCount: 1
        )
        director.handleAmbienceContext(Fixture.regionContext)
        for _ in 0 ..< 20 where engine.sources.isEmpty {
            director.tickAmbience(deltaTime: 1)
        }
        let source = try #require(engine.sources.first)
        #expect(!source.loops)
        #expect(source.worldPosition.z == engine.listenerWorldPosition.z + 256)
    }

    /// The readout must not claim a bed the engine already retired on its own
    /// (FIFO eviction, cell purge, or a stream that ended).
    @Test func readoutReportsNoneAfterEngineRetiresTheBed() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeAmbienceDirector(engine: engine)

        Fixture.enter(Fixture.regionContext, director)
        #expect(director.currentAmbienceDescription != "none")

        engine.stopAllSources()

        #expect(director.currentAmbienceDescription == "none")
    }
}
