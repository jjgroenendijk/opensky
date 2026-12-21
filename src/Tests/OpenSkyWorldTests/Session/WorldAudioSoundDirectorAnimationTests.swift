// Sounds a clip annotation names by `SNDR` editor ID: a one-shot plays and is not
// tracked, a loop plays until the same source stops it.

@testable import OpenSkyAudio
@testable import OpenSkyFormatsESM
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import simd
import Testing

@MainActor
struct WorldAudioSoundDirectorAnimationTests {
    private typealias Fixture = WorldAudioDirectorFixture
    private let source = ReferenceKey.plugin(name: "test.esp", objectID: 0x10)

    private func director(
        engine: WorldAudioEngine, loops: Bool, channelCount: UInt16 = 2
    ) -> WorldAudioSoundDirector {
        Fixture.makeDirector(
            engine: engine,
            soundStore: Fixture.makeSoundStore(
                soundID: 0xAAA, descriptorID: 0xBBB, tracks: ["fx/clap.xwm"],
                loops: loops, editorID: "TestClap"
            ),
            channelCount: channelCount
        )
    }

    @Test func aOneShotPlaysByEditorIDInAnyCase() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = director(engine: engine, loops: false)
        #expect(director.playAnimationSound(
            editorID: "testclap", source: source, at: SIMD3(1, 0, 0)
        ))
        #expect(engine.sources.count == 1)
        #expect(engine.sources.first?.loops == false)
        #expect(director.animationLoopCount == 0)
    }

    /// A sound follows its node each frame; one with no position follows nothing.
    @Test func aSoundFollowsItsNodeUntilTheNodeIsGone() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = director(engine: engine, loops: false, channelCount: 1)
        director.playAnimationSound(
            editorID: "TestClap", source: source, node: "NPC Head [Head]", at: SIMD3(1, 0, 0)
        )
        director.playAnimationSound(editorID: "TestClap", source: source, node: "x", at: nil)
        #expect(director.animationSoundAnchors.count == 1)
        director
            .followAnimationSounds { _, node in node == "NPC Head [Head]" ? SIMD3(5, 6, 7) : nil }
        let followed = try #require(director.animationSoundAnchors.keys.first)
        #expect(engine.sources.first { $0.id == followed }?.worldPosition == SIMD3(5, 6, 7))
        director.followAnimationSounds { _, _ in nil }
        #expect(director.animationSoundAnchors.isEmpty)
    }

    /// An actor's fall into water plays its one-shot at the fall's volume.
    @Test func aSplashSoundPlaysByNameAndAnUnknownNameIsRefused() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = director(engine: engine, loops: false)
        #expect(director.playSplashSound(editorID: "TestClap", at: .zero, volume: 0.5))
        #expect(engine.sources.count == 1)
        #expect(!director.playSplashSound(editorID: "NoSuchSound", at: .zero, volume: 1))
        #expect(engine.sources.count == 1)
    }

    @Test func aLoopStopsWhenItsSourceStopsIt() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = director(engine: engine, loops: true)
        director.playAnimationSound(editorID: "TestClap", source: source, at: .zero)
        #expect(director.animationLoopCount == 1)
        #expect(engine.sources.first?.loops == true)

        let other = ReferenceKey.plugin(name: "test.esp", objectID: 0x11)
        director.stopAnimationSound(editorID: "TestClap", source: other)
        #expect(director.animationLoopCount == 1, "another source's stop leaves it")

        director.stopAnimationSound(editorID: "TESTCLAP", source: source)
        #expect(director.animationLoopCount == 0)
        #expect(engine.sources.isEmpty)
    }

    @Test func aSoundTypeEventPlaysTheActorsSoundOfThatType() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = director(engine: engine, loops: false)
        #expect(!director.playSoundType(2, actor: source, at: .zero), "no sounds known yet")
        let attack = ActorSoundType(type: 2, entries: [.init(sound: FormID(0xBBB), chance: 100)])
        director.actorSoundTypes[source] = ActorSounds(types: [attack])
        #expect(director.playSoundType(2, actor: source, at: .zero))
        #expect(engine.sources.count == 1)
        #expect(!director.playSoundType(3, actor: source, at: .zero), "no hit sound")
        #expect(!director.playSoundType(99, actor: source, at: .zero), "not a sound type")
    }

    @Test func soundAnimationEndStopsTheSourcesAnimationLoops() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = director(engine: engine, loops: true)
        director.playAnimationSound(editorID: "TestClap", source: source, at: .zero)
        #expect(director.animationLoopCount == 1)
        director.endAnimationSounds(source: ReferenceKey.plugin(name: "test.esp", objectID: 0x11))
        #expect(director.animationLoopCount == 1, "another source's end leaves it")
        director.endAnimationSounds(source: source)
        #expect(director.animationLoopCount == 0)
    }

    @Test func anUnknownEditorIDPlaysNothing() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = director(engine: engine, loops: false)
        #expect(!director.playAnimationSound(editorID: "TestOther", source: source, at: .zero))
        #expect(engine.sources.isEmpty)
        #expect(director.lastSFXError == "no sound named TestOther")
    }
}
