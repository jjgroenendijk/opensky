// The sounds the director keeps in line with the world each frame: placed references'
// sounds, the water ambience, and the player's drowning. See docs/skyrim/formats/lighting.md,
// docs/skyrim/formats/water.md#water-sound, and docs/skyrim/world/walk-mode.md#drowning.

@testable import OpenSkyAudio
@testable import OpenSkyFormatsESM
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import simd
import Testing

@MainActor
struct WorldAudioFrameSoundsTests {
    private typealias Fixture = WorldAudioDirectorFixture

    /// A light's sound starts once where the light stands and fades out when the light
    /// goes (docs/skyrim/formats/lighting.md).
    @Test func aPlacedSoundStartsOnceAndFadesOutWhenItsLightGoes() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeDirector(
            engine: engine,
            soundStore: Fixture.makeSoundStore(
                soundID: 0xAAA, descriptorID: 0xBBB, tracks: ["fx/fire.xwm"], loops: true
            )
        )
        let light = PlacedSoundSource(
            key: .generated(1), sound: FormID(0xBBB), position: SIMD3(5, 0, 0)
        )
        director.updatePlacedSounds([light])
        director.updatePlacedSounds([light])
        #expect(director.placedSounds == [.generated(1): FormID(0xBBB)])
        #expect(engine.sources.count == 1)
        #expect(engine.sources.first?.loops == true)
        director.updatePlacedSounds([])
        #expect(director.placedSounds.isEmpty)
    }

    /// A projectile's flight sound starts once, follows it, and ends with it: an arrow's
    /// stops, another projectile's loop plays out (docs/skyrim/formats/projectiles.md).
    @Test func aFlightSoundFollowsItsProjectileAndEndsWithIt() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeDirector(
            engine: engine,
            soundStore: Fixture.makeSoundStore(
                soundID: 0xAAA, descriptorID: 0xBBB, tracks: ["fx/whoosh.xwm"], loops: true
            )
        )
        func flying(_ id: Int, at x: Float, arrow: Bool) -> ProjectileSoundSource {
            ProjectileSoundSource(
                id: id, sound: FormID(0xBBB), position: SIMD3(x, 0, 0), firedByPlayer: false,
                isArrow: arrow
            )
        }
        director.updateProjectileSounds([flying(1, at: 0, arrow: true)], listener: .zero)
        director.updateProjectileSounds([flying(1, at: 40, arrow: true)], listener: .zero)
        #expect(engine.sources.count == 1)
        #expect(director.projectileSounds[1]?.previous == SIMD3(40, 0, 0))
        director.updateProjectileSounds([], listener: .zero)
        #expect(director.projectileSounds.isEmpty)
        #expect(engine.sources.isEmpty)

        director.updateProjectileSounds([flying(2, at: 0, arrow: false)], listener: .zero)
        director.updateProjectileSounds([], listener: .zero)
        #expect(engine.sources.first?.released == true)
    }

    /// A sound reaches as far as its output model's maximum distance; one with no model
    /// has no reach, so the water sound samples nothing for it.
    @Test func aSoundWithoutAnOutputModelHasNoReach() throws {
        let engine = try Fixture.makeRunningEngine()
        let store = Fixture.makeSoundStore(
            soundID: 0xAAA, descriptorID: 0xBBB, tracks: ["fx/river.xwm"], outputModel: 0xDDD
        )
        let director = Fixture.makeDirector(engine: engine, soundStore: store)
        let descriptor = try #require(store.descriptor(FormID(0xBBB)))
        #expect(descriptor.outputModel == FormID(0xDDD))
        #expect(director.soundRadius(descriptor) == nil)
    }

    /// The water sound plays one copy at its share of 16 wet points, and fades out
    /// indoors (docs/skyrim/formats/water.md#water-sound).
    @Test func theWaterSoundFollowsTheWetPointsAndFadesOutIndoors() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeDirector(
            engine: engine,
            soundStore: Fixture.makeSoundStore(
                soundID: 0xAAA, descriptorID: 0xBBB, tracks: ["fx/river.xwm"], loops: true
            )
        )
        director.soundRadius = { _ in 4000 }
        var frame = WaterSoundFrame(
            listener: .zero, isExterior: true, water: (FormID(0xBBB), false),
            wetGround: { _ in 0 }
        )
        // The grid's first points lie outside the reach; a full pass finds wet ones.
        for _ in 0 ..< 64 {
            director.updateWaterSound(frame, deltaTime: 1 / 60)
        }
        let ids = director.waterSourceIDs
        #expect(ids.count == 1)
        for _ in 0 ..< 300 {
            director.updateWaterSound(frame, deltaTime: 1 / 60)
        }
        #expect(director.waterSourceIDs == ids)
        frame.isExterior = false
        director.updateWaterSound(frame, deltaTime: 1 / 60)
        #expect(director.waterSourceIDs.isEmpty)
    }

    /// A new drowning clip starts only once the last one ended, and only at 0 breath
    /// (docs/skyrim/world/walk-mode.md#drowning).
    @Test func theDrowningClipsPlayOneAfterAnother() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeDirector(
            engine: engine,
            soundStore: Fixture.makeSoundStore(
                soundID: 0xAAA, descriptorID: 0xBBB, tracks: ["fx/drown.xwm"],
                editorID: "NPCHumanDrowning"
            )
        )
        director.updateDrowningSound(drowning: true, at: .zero)
        director.updateDrowningSound(drowning: true, at: SIMD3(0, 0, 10))
        #expect(engine.sources.count == 1)
        let first = try #require(engine.sources.first?.id)
        engine.stopSource(id: first)
        director.updateDrowningSound(drowning: false, at: .zero)
        #expect(engine.sources.isEmpty)
        director.updateDrowningSound(drowning: true, at: .zero)
        #expect(engine.sources.count == 1)
        #expect(engine.sources.first?.id != first)
    }
}
